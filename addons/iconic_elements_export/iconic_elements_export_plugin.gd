@tool
extends EditorExportPlugin
## Keeps the mod-local GDExtension out of ordinary editor scanning, then injects it only into
## products with a built native engine. Desktop libraries remain real files beside the executable;
## Android libraries are stored in the APK's ABI directory.

const BIN_ROOT := "res://mods/iconic_elements/native/bin/"
const DESCRIPTOR := BIN_ROOT + "iconic_elements.gdextension"
const BUILD_INFO := BIN_ROOT + "build-info.json"
const MOD_MANIFEST := "res://mods/iconic_elements/mod.json"
const EXPORT_TARGET := "mods/iconic_elements/native/bin"

func _get_name() -> String:
	return "IconicElementsNativeExporter"

func _export_begin(features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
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
		return
	var build_info: Variant = JSON.parse_string(FileAccess.get_file_as_string(BUILD_INFO))
	var mod_manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(MOD_MANIFEST))
	var artifact_info: Variant = build_info.get("artifacts", {}).get(library_name, {}) if build_info is Dictionary else {}
	if not artifact_info is Dictionary or str(artifact_info.get("rules_revision", "")) != Constants.BUILD_VERSION:
		push_error("Iconic Elements %s engine does not match build %s; rebuild that native target before exporting." % [platform, Constants.BUILD_VERSION])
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
	add_file(DESCRIPTOR, FileAccess.get_file_as_bytes(DESCRIPTOR), false)
	add_shared_object(library, tags, "" if platform == "android" else EXPORT_TARGET)
	print("[IconicElementsExport] Added %s and %s" % [DESCRIPTOR, library])
