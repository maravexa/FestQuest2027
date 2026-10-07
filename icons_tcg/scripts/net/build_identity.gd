## Informational platform identity for LAN menus. It does not gate compatibility.
extends RefCounted


static func local_info() -> Dictionary:
	# Report the running binary's architecture, including when it runs under emulation.
	return normalize({"build_os": OS.get_name(), "build_arch": Engine.get_architecture_name()})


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
	return {"id": mod_id, "name": str(value.get("name", mod_id)).strip_edges().left(64),
		"version": str(value.get("version", "")).strip_edges().left(32)}


static func mod_suffix(info: Dictionary) -> String:
	var identity: Dictionary = mod_info(info)
	return " · MOD: %s" % identity.name if not identity.is_empty() else ""


static func same_mod(a: Dictionary, b: Dictionary) -> bool:
	var left: Dictionary = mod_info(a)
	var right: Dictionary = mod_info(b)
	return str(left.get("id", "")) == str(right.get("id", "")) \
		and str(left.get("version", "")) == str(right.get("version", ""))
