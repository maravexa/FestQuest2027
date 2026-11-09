@tool
extends RefCounted
## A packaged build records pre-strip provenance; source runs always inspect live bytes.
## Checksums detect damage, not hostile package replacement. Trust is the installed product package.
const MANIFEST_PATH := "res://shared/persistence/recovery-build.json"
const SELF_PATH := "res://shared/persistence/recovery_build_identity.gd"
const CODEC_PATH := "res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd"
const ELEMENTS_ROOT := "res://mods/iconic_elements/"
const ELEMENTS_SOURCES := ["match.gd", "match_recovery.gd", "backend.gd", "catalog.gd", "card_customization.gd", "customization_overlay.gd", "recovery_coordinator.gd", "recovery_chunk_store.gd", "recovery_chunk_cleanup.gd", "reward_flow.gd", "collection_service.gd", "oracle_service.gd", "economy_policy.gd", "progression_policy.gd"]
const NATIVE_NAMES := ["iconic_elements_native.linux.x86_64.so", "iconic_elements_native.windows.x86_64.dll", "libiconic_elements_native.android.arm64.so"]
const MAX_MANIFEST_BYTES := 256 * 1024

static func _sha(value: Variant) -> bool:
	if not value is String or value.length() != 64: return false
	for ch: String in value:
		if not "0123456789abcdef".contains(ch): return false
	return true

static func _canonical(value: Variant) -> Variant:
	if value is Dictionary:
		var out := {}
		for key: Variant in value: out[str(key)] = _canonical(value[key])
		return out
	if value is Array:
		var out: Array = []
		for item: Variant in value: out.append(_canonical(item))
		return out
	if value is float and is_finite(value) and value == floor(value): return int(value)
	return value

static func checksum(record: Dictionary) -> String:
	return JSON.stringify(_canonical(record), "", true).sha256_text()

static func validate(envelope: Variant) -> Dictionary:
	if not envelope is Dictionary or envelope.size() != 2 or not envelope.get("record") is Dictionary or not _sha(envelope.get("checksum")): return {}
	var record: Dictionary = envelope.record
	if record.size() != 3 or record.get("schema") != 1 or not record.get("sources") is Dictionary or not record.get("native") is Dictionary: return {}
	if record.sources.is_empty() or record.sources.size() > 512 or record.native.size() > 3: return {}
	for path: Variant in record.sources:
		if not path is String or not path.begins_with("res://") or not path.ends_with(".gd") or path.length() > 256 or ".." in path or "\\" in path or not _sha(record.sources[path]): return {}
	for name: Variant in record.native:
		if name not in NATIVE_NAMES: return {}
		var artifact: Variant = record.native[name]
		if not artifact is Dictionary or artifact.size() != 2 or not _sha(artifact.get("sha256")) or not artifact.get("rules_revision") is String or artifact.rules_revision.is_empty() or artifact.rules_revision.length() > 128: return {}
	if envelope.checksum != checksum(record): return {}
	return record.duplicate(true)

static func packaged_manifest() -> Dictionary:
	# An untrusted/stale manifest in a development checkout never replaces missing sources.
	if OS.has_feature("editor"): return {}
	var file := FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	if file == null or file.get_length() > MAX_MANIFEST_BYTES: return {}
	return validate(JSON.parse_string(file.get_as_text()))

static func _live_hash(path: String) -> String:
	if FileAccess.file_exists(path): return FileAccess.get_sha256(path)
	# Desktop native libraries are real siblings of the PCK, rather than PCK entries.
	var external := ProjectSettings.globalize_path(path)
	return FileAccess.get_sha256(external) if external != path and FileAccess.file_exists(external) else ""

## Pure resolution seam permits testing stripped layouts without weakening the runtime editor gate.
static func resolve_sources(paths: Array, live: Dictionary, manifest: Dictionary) -> Dictionary:
	var out := {}
	for raw: Variant in paths:
		if not raw is String: return {}
		var path: String = raw
		var current: String = str(live.get(path, ""))
		var packaged: String = str(manifest.get("sources", {}).get(path, ""))
		if not current.is_empty():
			if not _sha(current) or not packaged.is_empty() and current != packaged: return {}
			out[path] = current
		elif _sha(packaged):
			out[path] = packaged
		else: return {}
	return out

static func source_hashes(paths: Array) -> Dictionary:
	var required: Array = paths.duplicate()
	if SELF_PATH not in required: required.append(SELF_PATH)
	var live := {}
	for path: String in required: live[path] = _live_hash(path)
	return resolve_sources(required, live, packaged_manifest())

static func source_identity(paths: Array) -> String:
	var hashes := source_hashes(paths)
	if hashes.is_empty(): return ""
	var entries: Array = []
	for path: String in paths: entries.append([path, hashes[path]])
	if SELF_PATH not in paths: entries.append([SELF_PATH, hashes[SELF_PATH]])
	return JSON.stringify(entries).sha256_text()

static func native_hash(name: String, rules_revision: String) -> String:
	if name not in NATIVE_NAMES: return ""
	var live := _live_hash(ELEMENTS_ROOT + "native/bin/" + name)
	var packaged: Dictionary = packaged_manifest().get("native", {}).get(name, {})
	if not packaged.is_empty() and (packaged.get("rules_revision") != rules_revision or not live.is_empty() and live != packaged.get("sha256")): return ""
	if not live.is_empty(): return live
	return str(packaged.get("sha256", ""))

## Called only before export stripping, so absence of any source is a build failure.
static func required_sources() -> Array:
	var text := FileAccess.get_file_as_string(CODEC_PATH)
	var pattern := RegEx.new()
	pattern.compile("const RULES_SOURCES := (\\[[^\\n]*\\])")
	var found := pattern.search(text)
	if found == null: return []
	var parsed: Variant = JSON.parse_string(found.get_string(1))
	if not parsed is Array: return []
	var paths: Array = parsed
	for name: String in ELEMENTS_SOURCES:
		var path := ELEMENTS_ROOT + "scripts/" + name
		if path not in paths: paths.append(path)
	if SELF_PATH not in paths: paths.append(SELF_PATH)
	return paths

static func build_manifest(native_names: Array = []) -> Dictionary:
	var paths := required_sources()
	if paths.is_empty(): return {}
	var sources := {}
	for path: String in paths:
		var value := _live_hash(path)
		if value.is_empty(): return {}
		sources[path] = value
	var native := {}
	var info: Variant = JSON.parse_string(FileAccess.get_file_as_string(ELEMENTS_ROOT + "native/bin/build-info.json")) if not native_names.is_empty() else {}
	if not info is Dictionary: return {}
	for name: String in native_names:
		if name not in NATIVE_NAMES: return {}
		var metadata: Variant = info.get("artifacts", {}).get(name, {})
		var value := _live_hash(ELEMENTS_ROOT + "native/bin/" + name)
		if not metadata is Dictionary or value.is_empty() or value != metadata.get("sha256") or not metadata.get("rules_revision") is String: return {}
		native[name] = {"sha256": value, "rules_revision": metadata.rules_revision}
	var record := {"schema": 1, "sources": sources, "native": native}
	var envelope := {"record": record, "checksum": checksum(record)}
	return envelope if not validate(envelope).is_empty() else {}
