@tool
extends EditorExportPlugin

## Records the SOURCE res:// paths of every image and 3D model the AssetCatalog would scan, into a JSON
## manifest injected at export time. In a packed build DirAccess can't enumerate the source pictures /
## models (they ship as imported .ctex / scenes), so AssetCatalog reads this list instead — the exact same
## scan-vs-manifest split CardDatabase uses for cards. At export time (run in the editor) the live scans
## still see the real source files, so we just reuse them. Keep MANIFEST_PATH in sync with AssetCatalog.
const MANIFEST_PATH := AssetCatalog.MANIFEST_PATH
const ExportAssetFilter = preload("res://addons/asset_manifest/export_asset_filter.gd")

func _get_name() -> String:
	return "AssetManifestExporter"

func _export_begin(features: PackedStringArray, is_debug: bool, path: String, flags: int) -> void:
	# Scan source paths while the editor can enumerate them; packed imports use this manifest.
	# TCG eligibility follows both season tags and the active preset's actual exclusions.
	var preset: EditorExportPreset = get_export_preset()
	var exclude_filter: String = preset.get_exclude_filter() if preset != null else ""

	var images := PackedStringArray()
	for row: Dictionary in ImageLibrary.scan_images(AssetCatalog.IMAGE_ROOTS):
		var img_path: String = String(row["path"])
		if not ExportAssetFilter.includes_path(img_path, features, exclude_filter):
			continue
		images.append(img_path)
	images.sort()  # deterministic → stable, greppable manifest

	var models := PackedStringArray()
	for row: Dictionary in GlbLibrary.scan_models():
		var model_path: String = String(row["path"])
		if not ExportAssetFilter.includes_path(model_path, features, exclude_filter):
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
	print("[AssetManifest] Injected %d images + %d models into %s" % [
		images.size(), models.size(), MANIFEST_PATH])
