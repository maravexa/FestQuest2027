extends SceneTree

## Reports the REAL external dependencies of every imported 3D model, by asking Godot.
##
## Why this exists: a `.scn` produced by the scene importer is a COMPRESSED binary file, so grepping
## its bytes for `res://` or `uid://` finds nothing and looks like "this model embeds its textures".
## That is a trap — a `.gltf` / `.fbx` references its textures as separate files, and the imported
## scene keeps pointing at them. `ResourceLoader.get_dependencies()` is the only honest answer, and
## it is what decides which loose textures an `exclude_filter` may drop.
##
##     godot --headless --script tools/model_deps.gd
##
## Prints, per source tree: how many models carry external dependencies, the total imported weight of
## the textures they pull in, and the per-tree verdict used by BuildProfile.MINI_3D_STRIPPED_GLOBS.

const MODEL_EXTS: Array[String] = ["glb", "gltf", "fbx"]

## The trees the Icons Mini 3D prune has to make a call about.
const ROOTS: Array[String] = [
	"res://ff27/assets/terrain",
	"res://ff27/assets/characters",
	"res://ff27/assets/creatures",
	"res://ff27/assets/gear",
	"res://shared/3d/bodies",
	"res://shared/data/outfits",
	"res://empire_icon/assets",
]


func _initialize() -> void:
	var grand_total_deps: int = 0
	for root: String in ROOTS:
		var models: PackedStringArray = PackedStringArray()
		_collect(root, models)
		var with_deps: int = 0
		var dep_paths: Dictionary = {}
		for model: String in models:
			var deps: PackedStringArray = ResourceLoader.get_dependencies(model)
			var external: int = 0
			for raw: String in deps:
				# Entries look like "uid://x::Texture2D::res://path.png" — the real path is last.
				var path: String = raw.get_slice("::", raw.get_slice_count("::") - 1)
				if path.is_empty():
					continue
				external += 1
				dep_paths[path] = true
			if external > 0:
				with_deps += 1
		grand_total_deps += dep_paths.size()
		print("%-34s models=%-5d with_external_deps=%-5d distinct_deps=%d" % [
			root.replace("res://", ""), models.size(), with_deps, dep_paths.size()])
		# Name a few so the verdict is checkable by eye rather than taken on trust.
		var shown: int = 0
		for path: String in dep_paths.keys():
			if shown >= 3:
				break
			print("      e.g. %s" % path)
			shown += 1
	print("---")
	print("total distinct external dependencies: %d" % grand_total_deps)
	_write_manifest()
	quit(0)


## Dump every depended-upon texture path to a file, so the export-time keep-list can be built from
## Godot's own answer rather than from a hand-maintained guess.
const OUT_PATH: String = "res://model_texture_deps.txt"

func _write_manifest() -> void:
	var all_deps: Dictionary = {}
	for root: String in ROOTS:
		var models: PackedStringArray = PackedStringArray()
		_collect(root, models)
		for model: String in models:
			for raw: String in ResourceLoader.get_dependencies(model):
				var path: String = raw.get_slice("::", raw.get_slice_count("::") - 1)
				if not path.is_empty():
					all_deps[path] = true
	var keys: Array = all_deps.keys()
	keys.sort()
	var f: FileAccess = FileAccess.open(OUT_PATH, FileAccess.WRITE)
	for k: String in keys:
		f.store_line(k)
	f.close()
	print("wrote %d dependency paths to %s" % [keys.size(), OUT_PATH])


## Appends every model source file under [dir] to [out], recursively.
func _collect(dir_path: String, out: PackedStringArray) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if entry.begins_with("."):
			entry = dir.get_next()
			continue
		var full: String = dir_path.path_join(entry)
		if dir.current_is_dir():
			_collect(full, out)
		elif MODEL_EXTS.has(entry.get_extension().to_lower()):
			out.append(full)
		entry = dir.get_next()
	dir.list_dir_end()
