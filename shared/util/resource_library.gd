## ResourceLibrary — stateless directory-scan helpers shared by every "load all the .tres in a
## folder and index them" loader (CharacterRegistry, OutfitRegistry, SnippetDatabase, ei_library,
## the card/level/recipe databases, …). Centralises the one fiddly, easy-to-get-wrong part — the
## directory walk — so each loader keeps only its own typing / id / merge policy.
##
## Crucially this handles the exported-build case: text resources ship as `<name>.tres.remap` on
## disk, and DirAccess lists that remap name. ResourceLoader follows the remap when handed the
## `.tres` path, so the suffix is trimmed before the path is returned. Loaders that matched only
## `.ends_with(".tres")` silently loaded nothing in exported builds; routing them through here fixes
## that for free.
class_name ResourceLibrary
extends RefCounted

## Returns the loadable resource paths under `dir_path`, in directory order, de-duplicated.
## Matches files ending in any of `extensions` AND their exported `<ext>.remap` form (the `.remap`
## suffix is trimmed so the returned path can be passed straight to load()/ResourceLoader.load()).
## `recursive` walks subdirectories. Returns an empty array when the directory does not exist
## (a missing core/ folder is normal — nothing authored yet).
static func list_resource_paths(
	dir_path: String,
	recursive: bool = false,
	extensions: PackedStringArray = PackedStringArray([".tres"])
) -> Array[String]:
	var out: Array[String] = []
	var seen: Dictionary = {}
	_collect_paths(dir_path, recursive, extensions, out, seen)
	return out


static func _collect_paths(
	dir_path: String,
	recursive: bool,
	extensions: PackedStringArray,
	out: Array[String],
	seen: Dictionary
) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if entry == "." or entry == "..":
			entry = dir.get_next()
			continue
		var full_path: String = dir_path.path_join(entry)
		if dir.current_is_dir():
			if recursive:
				_collect_paths(full_path, recursive, extensions, out, seen)
		else:
			var load_path: String = _match_load_path(full_path, extensions)
			if load_path != "" and not seen.has(load_path):
				seen[load_path] = true
				out.append(load_path)
		entry = dir.get_next()
	dir.list_dir_end()


## Returns the trimmed load path if `path` matches one of `extensions` (directly or via a `.remap`
## suffix), or "" if it matches none.
static func _match_load_path(path: String, extensions: PackedStringArray) -> String:
	for ext: String in extensions:
		if path.ends_with(ext):
			return path
		if path.ends_with(ext + ".remap"):
			return path.trim_suffix(".remap")
	return ""


## Convenience: scans `dir_path` and returns every successfully loaded Resource, in directory order.
## Load failures (null) are skipped silently — callers that need to warn on bad files / type
## mismatches should use list_resource_paths() and load each path themselves so they keep the path
## for diagnostics and metadata stamping.
static func load_all(
	dir_path: String,
	recursive: bool = false,
	extensions: PackedStringArray = PackedStringArray([".tres"])
) -> Array[Resource]:
	var out: Array[Resource] = []
	for path: String in list_resource_paths(dir_path, recursive, extensions):
		var res: Resource = ResourceLoader.load(path)
		if res != null:
			out.append(res)
	return out
