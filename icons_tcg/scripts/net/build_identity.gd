## LAN identity metadata. OS/architecture are informational; declared gameplay capabilities gate
## standard-rules compatibility independently of the optional build-version consent flow.
extends RefCounted

const STANDARD_REQUIRED_CAPABILITIES: Array[String] = [
	"icons_tcg.graveyard_actions.v1",
	"icons_tcg.raise_icons.v1",
	"icons_tcg.specialized_actions.v1",
	"icons_tcg.regrowth_exact.v1",
]

static func local_info(mod_identity: Dictionary = {}) -> Dictionary:
	# Report the running binary's architecture, including when it runs under emulation.
	var info: Dictionary = normalize({"build_os": OS.get_name(), "build_arch": Engine.get_architecture_name()})
	if mod_identity.is_empty():
		info["capabilities"] = STANDARD_REQUIRED_CAPABILITIES.duplicate()
	return info


static func normalize(info: Dictionary) -> Dictionary:
	var os_name: String = str(info.get("build_os", "")).strip_edges()
	var arch: String = str(info.get("build_arch", "")).strip_edges().to_lower()
	if os_name not in ["Windows", "macOS", "Linux", "Android", "iOS", "Web", "FreeBSD", "NetBSD", "OpenBSD", "BSD"]:
		os_name = ""
	match arch:
		"x86_64", "amd64": arch = "amd64"
		"x86_32", "x86", "i386", "i686": arch = "x86"
		"aarch64", "arm64": arch = "arm64"
		"arm32", "armv7", "armv7a", "arm": arch = "arm32"
		"riscv64", "rv64": arch = "riscv64"
		"wasm32", "wasm64", "ppc64", "loongarch64": pass
		_: arch = ""
	return {"build_os": os_name, "build_arch": arch}


static func label(info: Dictionary) -> String:
	var platform: Dictionary = normalize(info)
	var os_name: String = platform["build_os"]
	var arch: String = platform["build_arch"]
	return "%s · %s" % [os_name if not os_name.is_empty() else "Unknown OS",
		arch if not arch.is_empty() else "Unknown architecture"]


## Optional ruleset identity. Empty fields represent the standard game and remain absent on wire.
static func mod_info(info: Dictionary) -> Dictionary:
	var value: Variant = info.get("mod", {})
	if not value is Dictionary:
		return {}
	var mod_id: String = str(value.get("id", "")).strip_edges().left(64)
	if mod_id.is_empty():
		return {}
	var result := {"id": mod_id, "name": str(value.get("name", mod_id)).strip_edges().left(64),
		"version": str(value.get("version", "")).strip_edges().left(32)}
	if mod_id == "iconic_elements_s25":
		# Full sealed identities are mandatory; build-version consent cannot override content.
		for key: String in ["content_digest", "source_digest"]:
			var digest: Variant = value.get(key)
			if not digest is String or digest.length() != 64: return {}
			for character: String in digest:
				if character not in "0123456789abcdef": return {}
			result[key] = digest
		if not value.get("rules_revision") is String or value.rules_revision.is_empty() or value.rules_revision.length() > 128 or not (value.get("protocol_version") is int or value.get("protocol_version") is float) or not is_finite(float(value.protocol_version)) or float(value.protocol_version) != 1.0: return {}
		result["rules_revision"] = value.rules_revision
		result["protocol_version"] = 1
	return result


static func mod_suffix(info: Dictionary) -> String:
	var identity: Dictionary = mod_info(info)
	return " · MOD: %s" % identity.name if not identity.is_empty() else ""


static func same_mod(a: Dictionary, b: Dictionary) -> bool:
	var left: Dictionary = mod_info(a)
	var right: Dictionary = mod_info(b)
	if str(left.get("id", "")) != str(right.get("id", "")) or str(left.get("version", "")) != str(right.get("version", "")): return false
	# A malformed S25 envelope must never normalize into a matching standard peer.
	for raw: Dictionary in [a, b]:
		if raw.get("mod") is Dictionary and raw.mod.get("id") == "iconic_elements_s25" and mod_info(raw).is_empty(): return false
	if left.get("id") == "iconic_elements_s25":
		for key: String in ["content_digest", "source_digest", "rules_revision", "protocol_version"]:
			if left.get(key) != right.get(key): return false
	return true

## Empty means compatible. Standard rules fail closed on missing/malformed/required capability
## lists; alternate rulesets remain governed by their exact mod id/version contract.
static func capability_error(local_mod: Dictionary, remote: Dictionary) -> String:
	if not local_mod.is_empty():
		return ""
	if not remote.has("capabilities") or not remote["capabilities"] is Array:
		return "This standard-game peer does not declare required gameplay capabilities. Update both games before connecting."
	var raw: Array = remote["capabilities"]
	if raw.size() > 64:
		return "The peer sent a malformed gameplay capability list."
	var available: Dictionary = {}
	for value: Variant in raw:
		if not value is String or String(value).is_empty() or String(value).length() > 96:
			return "The peer sent a malformed gameplay capability list."
		available[String(value)] = true
	for required: String in STANDARD_REQUIRED_CAPABILITIES:
		if not available.has(required):
			return "The peer is missing required gameplay capability: %s. Update both games before connecting." % required
	# Unknown well-formed capabilities are additive and deliberately tolerated.
	return ""
