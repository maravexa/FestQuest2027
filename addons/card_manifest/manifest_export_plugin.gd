@tool
extends EditorExportPlugin

# Keep these in sync with CardDatabase (autoloads/02_card_database.gd). The source
# of truth is the autoload; duplicated here only because the export plugin has no
# autoload access. CARD_DIR is the recursive scan ROOT — cards live in season
# subfolders (s25/<guild>/, s26/<guild>/, s27/<corp>/), so the scan must recurse.
const CARD_DIR := "res://shared/data/cards/"
const MANIFEST_PATH := "res://shared/data/cards/card_manifest.json"

func _get_name() -> String:
	return "CardManifestExporter"

func _export_begin(features: PackedStringArray, is_debug: bool, path: String, flags: int) -> void:
	# Fire heartbeat: printed BEFORE add_file() so we can tell "_export_begin ran"
	# apart from "add_file landed". Absence here (with the load heartbeat present)
	# means the export virtual itself isn't being called.
	print("[CardManifest] _export_begin fired — features=%s debug=%s" % [str(features), is_debug])
	var paths := PackedStringArray()
	_scan_card_paths(CARD_DIR, paths)
	paths.sort()  # deterministic order → stable, greppable manifest
	var payload := {
		"schema": 1,
		"card_dir": CARD_DIR,
		"count": paths.size(),
		"paths": paths,
	}
	var json := JSON.stringify(payload, "  ")
	add_file(MANIFEST_PATH, json.to_utf8_buffer(), false)
	print("[CardManifest] Injected %d card paths into %s" % [paths.size(), MANIFEST_PATH])

# Recursive scan mirroring CardDatabase._scan_directory(). On disk at export time
# these are real .tres files (the .tres.remap entries don't exist yet), so the
# .tres filter is correct here.
func _scan_card_paths(dir_path: String, out: PackedStringArray) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		push_error("[CardManifest] Cannot open card dir: %s" % dir_path)
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name == "." or name == "..":
			name = dir.get_next()
			continue
		var full_path := dir_path.path_join(name)
		if dir.current_is_dir():
			_scan_card_paths(full_path, out)
		elif name.ends_with(".tres"):
			out.append(full_path)
		name = dir.get_next()
	dir.list_dir_end()
