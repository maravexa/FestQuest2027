extends RefCounted
## Explicit, checksum-bound S25 adapter. Original's loader and runtime are independent.
const INDEX_PATH := "res://mods/iconic_elements/native/s25-bin/index.json"
const ROOT := "res://mods/iconic_elements/native/s25-bin/"
const CLASS_NAME := &"IconicElementsS25Native"
const CATALOG := "iconic_s25_v1"
const SeasonContract = preload("res://mods/iconic_elements/scripts/seasons/season_content_contract.gd")
static var _pack_hashes:Dictionary={}
static var _pack_revision:=-1
var error := ""
var artifact: Dictionary = {}
var _native: Object

static func _sha(value: Variant) -> bool:
	if not value is String or value.length() != 64: return false
	for character: String in value:
		if character not in "0123456789abcdef": return false
	return true

static func platform_key() -> String:
	var platform := {"Linux": "linux", "Windows": "windows", "macOS": "macos", "Android": "android"}.get(OS.get_name(), "") as String
	var arch := "arm64" if Engine.get_architecture_name() in ["arm64", "aarch64"] else "x86_64" if Engine.get_architecture_name() in ["x86_64", "x64"] else ""
	return platform + "." + arch if not platform.is_empty() and not arch.is_empty() else ""

static func valid_record(value: Variant, expected_key := "") -> bool:
	if not value is Dictionary: return false
	var keys := ["version", "catalog_id", "source_count", "base_only", "source_digest", "content_digest", "class_name", "protocol_version", "rules_revision", "target", "platform", "arch", "profile", "library", "sha256", "descriptor", "descriptor_sha256", "s25_runtime", "s25_development"]
	if value.size() != keys.size(): return false
	for key: Variant in value:
		if key not in keys: return false
	for field: String in ["version", "source_count", "protocol_version"]:
		if not (value[field] is int or value[field] is float) or not is_finite(float(value[field])) or float(value[field]) != floorf(float(value[field])): return false
	for field: String in ["base_only", "s25_runtime", "s25_development"]:
		if not value[field] is bool: return false
	for field: String in ["catalog_id", "class_name", "rules_revision", "target", "platform", "arch", "profile", "library", "descriptor"]:
		if not value[field] is String: return false
	if value.version != 1 or value.catalog_id != CATALOG or value.source_count != 197 or value.base_only != true or value.class_name != str(CLASS_NAME) or value.protocol_version != 1 or value.s25_runtime != true or value.s25_development != false: return false
	for field: String in ["source_digest", "content_digest", "sha256", "descriptor_sha256"]:
		if not _sha(value.get(field)): return false
	if value.platform not in ["linux", "windows", "macos", "android"] or value.arch not in ["x86_64", "arm64"] or value.profile not in ["debug", "release"]: return false
	if not expected_key.is_empty() and value.platform + "." + value.arch != expected_key: return false
	if not value.rules_revision is String or value.rules_revision.is_empty() or value.rules_revision.length() > 128 or not value.target is String or value.target.length() > 128: return false
	var suffix: String = {"linux": "so", "android": "so", "windows": "dll", "macos": "dylib"}[value.platform]
	var prefix := "lib" if value.platform == "android" else ""
	var folder: String = ROOT + value.sha256 + "/"
	var stem:String=prefix+"iconic_elements_s25_native."
	var tail:String=value.platform+"."+value.arch+"."+suffix
	return value.library in [folder+stem+tail,folder+stem+value.sha256+"."+tail] and value.descriptor==folder+"iconic_elements_s25.gdextension"

static func installed_record(frozen: Dictionary = {}) -> Dictionary:
	var file := FileAccess.open(INDEX_PATH, FileAccess.READ)
	if file == null or file.get_length() > 8 * 1024 * 1024: return {}
	var index: Variant = JSON.parse_string(file.get_as_text())
	if not index is Dictionary or index.get("version") != 1 or not index.get("current") is Dictionary or not index.get("retained") is Dictionary: return {}
	var key := platform_key()
	if key.is_empty(): return {}
	var checksum: Variant = index.current.get(key)
	if not frozen.is_empty():
		if frozen.size() != 6 or not frozen.get("catalog_id") is String or frozen.get("catalog_id") != CATALOG or not (frozen.get("protocol_version") is int or frozen.get("protocol_version") is float) or not is_finite(float(frozen.protocol_version)) or float(frozen.protocol_version) != 1.0 or not _sha(frozen.get("origin_artifact_sha256")) or not _sha(frozen.get("source_digest")) or not _sha(frozen.get("content_digest")) or not frozen.get("rules_revision") is String: return {}
		var matches: Array[String] = []
		for candidate: Variant in index.retained:
			var row: Variant = index.retained[candidate]
			if not valid_record(row, key) or candidate != row.sha256: continue
			var same := true
			for field: String in ["content_digest", "source_digest", "catalog_id", "protocol_version", "rules_revision"]:
				if frozen.get(field) != row.get(field): same = false
			if same: matches.append(candidate)
		if matches.is_empty(): return {}
		matches.sort()
		# Prefer exact originating bytes on the same platform; otherwise a verified local
		# build of identical content/protocol permits portable cross-platform restoration.
		checksum = frozen.origin_artifact_sha256 if frozen.origin_artifact_sha256 in matches else checksum if checksum in matches else matches[0]
	if not _sha(checksum): return {}
	var record: Variant = index.retained.get(checksum)
	if not valid_record(record, key) or record.sha256 != checksum: return {}

	if library_hash(str(record.library)) != record.sha256 or FileAccess.get_sha256(record.descriptor) != record.descriptor_sha256: return {}
	return record.duplicate(true)

static func library_hash(path:String)->String:
	RuntimeWorkMetrics.record(&"s25.library_hash", 0)
	# Desktop extensions are real siblings of the pack. Check the actual external input first.
	if OS.get_name()!="Android" and not OS.has_feature("editor"):
		var external:String=OS.get_executable_path().get_base_dir().path_join(path.trim_prefix("res://"))
		if FileAccess.file_exists(external):return FileAccess.get_sha256(external)
	# Android keeps the hash input under a separate .bin name so native loading resolves the
	# ABI library normally, rather than copying a resource-path .so into its dynamic cache. APK validation
	# separately checks those bytes against the ABI library; loaded metadata confirms content.
	var input:String=path.get_base_dir()+"/library-hash-input.bin"
	if OS.get_name()=="Android" and FileAccess.file_exists(input):return _hash_input(input,true)
	return _hash_input(path,false) if FileAccess.file_exists(path) else ""

## APK resources are immutable between content mounts. Desktop/source checks stay live.
static func _hash_input(path:String,immutable_pack:bool)->String:
	if not immutable_pack:
		RuntimeWorkMetrics.record(&"s25.hash_read",0)
		return FileAccess.get_sha256(path)
	var revision:int=ModLoader.content_revision
	if revision!=_pack_revision:_pack_hashes.clear();_pack_revision=revision
	if not _pack_hashes.has(path):
		RuntimeWorkMetrics.record(&"s25.hash_read",0)
		var digest:String=FileAccess.get_sha256(path)
		if digest.is_empty():return ""
		_pack_hashes[path]=digest
	return str(_pack_hashes[path])

static func declaration(record: Dictionary) -> Dictionary:
	if not valid_record(record): return {}
	return {"version": 1, "id": "s25", "owner_mod": "iconic_elements_s25", "native_catalog": CATALOG, "source_digest": record.source_digest, "content_digest": record.content_digest, "source_count": 197, "unlock": "original_false_gods"}

static func _descriptor_loaded(path: String) -> bool:
	var loaded := GDExtensionManager.get_loaded_extensions()
	return path in loaded or ProjectSettings.globalize_path(path) in loaded

static func _loaded_compatible_record(expected: Dictionary) -> Dictionary:
	if _descriptor_loaded(str(expected.descriptor)): return expected
	var file := FileAccess.open(INDEX_PATH, FileAccess.READ)
	if file == null or file.get_length() > 8 * 1024 * 1024: return {}
	var index: Variant = JSON.parse_string(file.get_as_text())
	if not index is Dictionary or not index.get("retained") is Dictionary: return {}
	for row: Variant in index.retained.values():
		if not valid_record(row, platform_key()) or not _descriptor_loaded(str(row.descriptor)): continue
		var same := true
		for field: String in ["content_digest", "source_digest", "catalog_id", "protocol_version", "rules_revision"]:
			if row[field] != expected[field]: same = false
		if not same: continue
		return installed_record({"catalog_id": CATALOG, "protocol_version": 1, "origin_artifact_sha256": row.sha256, "rules_revision": row.rules_revision, "source_digest": row.source_digest, "content_digest": row.content_digest})
	return {}

func _init(frozen: Dictionary = {}) -> void:
	artifact = installed_record(frozen)
	if artifact.is_empty():
		error = "The matching S25 rules engine is not installed for this platform."
		return
	if not ClassDB.class_exists(CLASS_NAME):
		var status := GDExtensionManager.load_extension(artifact.descriptor)
		if status not in [GDExtensionManager.LOAD_STATUS_OK, GDExtensionManager.LOAD_STATUS_ALREADY_LOADED]:
			error = "The installed S25 rules engine could not load."
			return
	var active := _loaded_compatible_record(artifact)
	if active.is_empty():
		error = "A different S25 rules engine is already loaded. Restart before restoring or playing this content."
		return
	artifact = active
	if ClassDB.class_exists(CLASS_NAME): _native = ClassDB.instantiate(CLASS_NAME)
	if _native == null:
		error = "The installed S25 rules engine did not register its adapter."
		return
	var metadata := request({"cmd": "metadata"})
	if not metadata.get("ok", false) or metadata.get("runtime_class") != str(CLASS_NAME) or metadata.get("presentation_version") != 12 or metadata.get("rules_revision") != artifact.rules_revision or not SeasonContract.installed_support(declaration(artifact), metadata):
		_native = null
		error = "A different S25 rules engine is already loaded. Restart before restoring or playing this content."

func is_available() -> bool:
	return _native != null

func frozen_identity() -> Dictionary:
	if not is_available(): return {}
	return {"catalog_id": CATALOG, "protocol_version": 1, "origin_artifact_sha256": artifact.sha256, "rules_revision": artifact.rules_revision, "source_digest": artifact.source_digest, "content_digest": artifact.content_digest}

func request(command: Dictionary) -> Dictionary:
	if _native == null: return {"ok": false, "error": error}
	if command.has("catalog_id") and (not command.catalog_id is String or command.catalog_id != CATALOG): return {"ok": false, "error": "This action belongs to a different season."}
	var request_data := command.duplicate(true)
	request_data.catalog_id = CATALOG
	request_data.compact = true
	var response: Variant = JSON.parse_string(str(_native.request(JSON.stringify(request_data))))
	if not response is Dictionary:
		error = "The S25 rules engine returned an invalid response."
		return {"ok": false, "error": error}
	error = "" if response.get("ok", false) else str(response.get("error", "Action rejected."))
	return response
