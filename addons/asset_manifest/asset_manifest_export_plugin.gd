@tool
extends EditorExportPlugin

## Records the SOURCE res:// paths of every image and 3D model the AssetCatalog would scan, into a JSON
## manifest injected at export time. In a packed build DirAccess can't enumerate the source pictures /
## models (they ship as imported .ctex / scenes), so AssetCatalog reads this list instead — the exact same
## scan-vs-manifest split CardDatabase uses for cards. At export time (run in the editor) the live scans
## still see the real source files, so we just reuse them. Keep MANIFEST_PATH in sync with AssetCatalog.
const MANIFEST_PATH := AssetCatalog.MANIFEST_PATH

func _get_name() -> String:
	return "AssetManifestExporter"

func _export_begin(features: PackedStringArray, is_debug: bool, path: String, flags: int) -> void:
	# Reuse the live editor-mode scanners (the same ones AssetCatalog uses in-editor) to capture source
	# paths. These return real .png / .glb paths here because export runs inside the editor.
	# The Icons Mini 3D branch strips the asset packs' loose source textures and the overworld-only
	# prop sets (see BuildProfile.MINI_3D_STRIPPED_GLOBS). The manifest has to be pruned by the SAME
	# list, or the catalogue advertises files the pack does not carry and every dev-tool browser row
	# for them fails to load — the "the filter and the manifest must move together" rule.
	var prune_3d: bool = features.has(BuildProfile.ICONS_MINI_FEATURE) \
		and not features.has(BuildProfile.MINI_2D_FEATURE)

	var images := PackedStringArray()
	for row: Dictionary in ImageLibrary.scan_images(AssetCatalog.IMAGE_ROOTS):
		var img_path: String = String(row["path"])
		if prune_3d and BuildProfile.is_mini_3d_stripped_path(img_path):
			continue
		images.append(img_path)
	images.sort()  # deterministic → stable, greppable manifest

	var models := PackedStringArray()
	for row: Dictionary in GlbLibrary.scan_models():
		var model_path: String = String(row["path"])
		if prune_3d and BuildProfile.is_mini_3d_stripped_path(model_path):
			continue
		models.append(model_path)
	models.sort()

	var payload := {
		"schema": 1,
		"count": images.size() + models.size(),
		"images": images,
		"models": models,
	}
	var json := JSON.stringify(payload, "  ")
	add_file(MANIFEST_PATH, json.to_utf8_buffer(), false)
	print("[AssetManifest] Injected %d images + %d models into %s%s" % [
		images.size(), models.size(), MANIFEST_PATH,
		" (Icons Mini 3D pruning applied)" if prune_3d else ""])
