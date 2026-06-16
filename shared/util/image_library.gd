## ImageLibrary — a cheap directory walk that indexes every 2D image file under a set of res:// roots.
##
## Mirrors GlbLibrary's model index, but for pictures (png / jpg / jpeg / webp). Used by the editors'
## image pickers to offer a thumbnail grid of pictures that already live in the codebase (as opposed to
## the OS file browser, which the "Upload" button uses to import a NEW image into the project). No
## texture is loaded here, so the scan is cheap; the caller loads thumbnails lazily as it builds a grid.
class_name ImageLibrary
extends RefCounted

const IMAGE_EXTS: Array[String] = ["png", "jpg", "jpeg", "webp"]
const PRUNE_DIRS: Array[String] = [".godot", ".git", ".import"]


## Every image file under `roots` as { "path": res://…, "name": file stem, "category": folder },
## deduplicated across overlapping roots and sorted by category then natural-case-insensitive name.
static func scan_images(roots: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var seen: Dictionary = {}
	for root: Variant in roots:
		_scan_dir(String(root), out, seen)
	out.sort_custom(_cmp_images)
	return out


## Sort: by category (folder), then natural-case-insensitive name within a category.
static func _cmp_images(a: Dictionary, b: Dictionary) -> bool:
	if a["category"] == b["category"]:
		return String(a["name"]).naturalnocasecmp_to(String(b["name"])) < 0
	return String(a["category"]) < String(b["category"])


static func _scan_dir(dir_path: String, out: Array[Dictionary], seen: Dictionary) -> void:
	var d: DirAccess = DirAccess.open(dir_path)
	if d == null:
		return
	d.list_dir_begin()
	var entry: String = d.get_next()
	while entry != "":
		if entry == "." or entry == "..":
			entry = d.get_next()
			continue
		var full: String = dir_path.path_join(entry)
		if d.current_is_dir():
			if not PRUNE_DIRS.has(entry):
				_scan_dir(full, out, seen)
		else:
			var ext: String = entry.get_extension().to_lower()
			if IMAGE_EXTS.has(ext) and not seen.has(full):
				seen[full] = true
				out.append({
					"path": full,
					"name": entry.get_basename(),
					"category": dir_path,
				})
		entry = d.get_next()
	d.list_dir_end()
