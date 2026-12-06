@tool
extends EditorExportPlugin
## Keeps the mod-local GDExtension out of ordinary editor scanning, then injects it only into
## products with a built native engine. Desktop libraries remain real files beside the executable;
## Android libraries are stored in the APK's ABI directory.

const RecoveryIdentity = preload("res://shared/persistence/recovery_build_identity.gd")

const BIN_ROOT := "res://mods/iconic_elements/native/bin/"
const DESCRIPTOR := BIN_ROOT + "iconic_elements.gdextension"
const BUILD_INFO := BIN_ROOT + "build-info.json"
const MOD_MANIFEST := "res://mods/iconic_elements/mod.json"
const EXPORT_TARGET := "mods/iconic_elements/native/bin"

func _get_name() -> String:
	return "IconicElementsNativeExporter"

func _export_begin(features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
	# The legacy 3D product retains Core/Empire provenance without an Elements backend.
	if features.has(BuildProfile.ICONS_MINI_FEATURE) and not features.has("mini_2d") \
			and not features.has(BuildProfile.MINI_UNIFIED_FEATURE):
		_inject_recovery_manifest([])
		print("[IconicElementsExport] Mini3D: omitted unavailable Elements native/private payload")
		return
	_inject_private_audio(features)
	var platform := ""
	var arch := "x86_64"
	var library_name := ""
	var tags := PackedStringArray()
	if features.has("android") and (features.has("tcg_only") or features.has("icons_mini")):
		platform = "android"
		arch = "arm64"
		library_name = "libiconic_elements_native.android.arm64.so"
		tags = PackedStringArray(["arm64-v8a"])
	elif features.has("linux"):
		platform = "linux"
		library_name = "iconic_elements_native.linux.x86_64.so"
		tags = PackedStringArray([platform, arch])
	elif features.has("windows"):
		platform = "windows"
		library_name = "iconic_elements_native.windows.x86_64.dll"
		tags = PackedStringArray([platform, arch])
	else:
		_inject_recovery_manifest([])
		return
	var build_info: Variant = JSON.parse_string(FileAccess.get_file_as_string(BUILD_INFO))
	var mod_manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(MOD_MANIFEST))
	var artifact_info: Variant = build_info.get("artifacts", {}).get(library_name, {}) if build_info is Dictionary else {}
	if not artifact_info is Dictionary or str(artifact_info.get("rules_revision", "")) != Constants.BUILD_VERSION:
		push_error("Iconic Elements %s engine does not match build %s; rebuild that native target before exporting." % [platform, Constants.BUILD_VERSION])
		return
	var development: Variant = artifact_info.get("s25_development", false)
	if not development is bool or development:
		push_error("Iconic Elements development catalogue binaries cannot be exported; rebuild this target without --s25-development.")
		return
	var season_runtime: Variant = artifact_info.get("s25_runtime", false)
	if not season_runtime is bool or season_runtime:
		push_error("The sealed S25 adapter cannot replace the Original native library; build it through its separate S25 artifact slot.")
		return
	if not mod_manifest is Dictionary or str(mod_manifest.get("version", "")) != Constants.BUILD_VERSION:
		push_error("Iconic Elements manifest does not match build %s." % Constants.BUILD_VERSION)
		return
	var library := BIN_ROOT + library_name
	for required: String in [DESCRIPTOR, library]:
		if not FileAccess.file_exists(required):
			push_error("Iconic Elements export requires %s" % required)
			return
	if str(artifact_info.get("sha256", "")) != FileAccess.get_sha256(ProjectSettings.globalize_path(library)):
		push_error("Iconic Elements %s engine differs from its build metadata; rebuild that native target before exporting." % platform)
		return
	if not _inject_recovery_manifest([library_name]): return
	add_file(DESCRIPTOR, FileAccess.get_file_as_bytes(DESCRIPTOR), false)
	add_shared_object(library, tags, "" if platform == "android" else EXPORT_TARGET)
	print("[IconicElementsExport] Added %s and %s" % [DESCRIPTOR, library])
	_inject_s25(platform, arch, tags)

## Default/resource enumeration always excludes private audio. Only the explicit
## private-build injection below can include a verified external bundle.
func _export_file(path: String, type: String, _features: PackedStringArray) -> void:
	if path == RecoveryIdentity.MANIFEST_PATH:
		skip()  # Only the freshly generated _export_begin payload may enter the pack.
		return
	if path.begins_with("res://mods/iconic_elements/private_source_audio/"):
		skip()
		return
	var is_bundle := false
	if path.ends_with(".json"):
		var value: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if value is Dictionary:
			var format: Variant = value.get("format", "")
			is_bundle = format is String and format == "iconic-elements-private-audio-v1"
	var fingerprints = preload("res://mods/iconic_elements/scripts/private_audio_fingerprints.gd")
	var prepared = preload("res://mods/iconic_elements/scripts/prepared_audio_fingerprints.gd")
	var prepared_hashes: Array = prepared.ROWS.values().map(func(row):return row.sha256)
	if prepared_hashes.has(FileAccess.get_sha256(path)) or (type == "AudioStreamMP3" and not path.begins_with("res://mods/iconic_elements/assets/music/")) \
			or fingerprints.SHA256.values().has(FileAccess.get_sha256(path)) \
			or preload("res://mods/iconic_elements/scripts/private_audio_bundle.gd").PCM_SHA256.values().has(FileAccess.get_sha256(path)) \
			or path.contains("private_elements_audio") or is_bundle:
		skip()
		push_error("Private/unapproved original audio excluded from export: " + path)

func _inject_private_audio(features: PackedStringArray) -> void:
	var bundle = preload("res://mods/iconic_elements/scripts/private_audio_bundle.gd")
	var explicit_switch := OS.get_environment("ICONIC_PRIVATE_AUDIO_EMBED")
	if not bundle.export_requested(features, explicit_switch):
		if explicit_switch == "1" or features.has("private_elements_audio_bundled"):
			push_error("Private audio export requires both private feature tags and the explicit build switch.")
		return
	var path := OS.get_environment("ICONIC_PRIVATE_AUDIO_BUNDLE").simplify_path()
	var source_root := ProjectSettings.globalize_path("res://").simplify_path().trim_suffix("/")
	if not path.is_absolute_path() or path.begins_with("res://") or path.begins_with("user://") or path == source_root or path.begins_with(source_root + "/"):
		push_error("Private export bundle must be an absolute path outside the source project.")
		return
	var data: PackedByteArray = bundle._read(path)
	var result: Dictionary = bundle.validate(data)
	if result.has("error"):
		push_error("Private export bundle rejected: " + str(result.error))
		return
	var pcm_root := OS.get_environment("ICONIC_PRIVATE_PCM_DIR").simplify_path()
	var index = preload("res://mods/iconic_elements/scripts/prepared_audio_fingerprints.gd")
	if not pcm_root.is_absolute_path() or pcm_root == source_root or pcm_root.begins_with(source_root + "/"):
		push_error("Private export requires verified prepared PCM outside source.")
		return
	for key: String in index.ROWS:
		var file := pcm_root.path_join(key + ".wav")
		if FileAccess.get_sha256(file) != str(index.ROWS[key].sha256):
			push_error("Private prepared PCM rejected: " + key)
			return
	for key: String in index.ROWS:
		add_file("res://private_elements_audio/placements/" + key + ".wav", FileAccess.get_file_as_bytes(pcm_root.path_join(key + ".wav")), false)
	add_file(bundle.PACKAGED, data, false)
	print("[IconicElementsExport] PRIVATE ONLY: included 33 fingerprint-verified sounds; default playback enabled.")

## This export-time file binds stripped scripts and packaged native bytes to their real inputs.
## Never read a previously generated source-tree manifest here: it could be stale.
func _inject_recovery_manifest(native_names: Array) -> bool:
	var payload := preload("res://addons/iconic_elements_export/recovery_manifest_sources.gd").augment(RecoveryIdentity.build_manifest(native_names))
	if payload.is_empty():
		push_error("Recovery export provenance is incomplete; inspect source dependencies and native build metadata.")
		return false
	add_file(RecoveryIdentity.MANIFEST_PATH, JSON.stringify(payload).to_utf8_buffer(), false)
	print("[RecoveryIdentity] Injected %d source fingerprints and %d native artifacts" % [payload.record.sources.size(), payload.record.native.size()])
	return true

func _inject_s25(platform:String,arch:String,tags:PackedStringArray)->void:
	var result:Dictionary=preload("res://addons/iconic_elements_export/s25_export_plan.gd").prepare(platform,arch)
	if not result.get("ok",false):push_error(str(result.get("error","S25 export preparation failed.")));return
	if not result.get("available",false):return
	for record:Dictionary in result.artifacts:
		add_file(record.descriptor,FileAccess.get_file_as_bytes(record.descriptor),false)
		add_file(str(record.descriptor).get_base_dir()+"/build-info.json",JSON.stringify(record).to_utf8_buffer(),false)
		if platform=="android":
			# Asset copy permits pre-load hashing; the APK check must compare it to the ABI copy.
			add_file(str(record.library).get_base_dir()+"/library-hash-input.bin",FileAccess.get_file_as_bytes(record.library),false)
		add_shared_object(record.library,tags,"" if platform=="android" else str(record.library).trim_prefix("res://").get_base_dir())
	add_file(preload("res://mods/iconic_elements/scripts/seasons/s25_backend.gd").INDEX_PATH,JSON.stringify(result.index).to_utf8_buffer(),false)
	print("[S25Export] Added %d retained %s release artifacts; debug and foreign targets excluded."%[result.artifacts.size(),platform])
