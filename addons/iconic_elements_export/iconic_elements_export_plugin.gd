@tool
extends EditorExportPlugin
## Keeps the mod-local GDExtension out of ordinary editor scanning, then injects it only into
## products with a built native engine. Desktop libraries remain real files beside the executable;
## Android libraries are stored in the APK's ABI directory.

const BIN_ROOT := "res://mods/iconic_elements/native/bin/"
const DESCRIPTOR := BIN_ROOT + "iconic_elements.gdextension"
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
	var library := BIN_ROOT + library_name
	for required: String in [DESCRIPTOR, library]:
		if not FileAccess.file_exists(required):
			push_error("Iconic Elements export requires %s" % required)
			return
	add_file(DESCRIPTOR, FileAccess.get_file_as_bytes(DESCRIPTOR), false)
	add_shared_object(library, tags, "" if platform == "android" else EXPORT_TARGET)
	print("[IconicElementsExport] Added %s and %s" % [DESCRIPTOR, library])
