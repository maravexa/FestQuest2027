## BuildingLibrary — the project's index of player-authored structures (.tres under the buildings dir).
##
## Pure static helpers, no autoload / scene-tree dependency (mirrors CutsceneLibrary / GlbLibrary), so
## the in-world Building editor can list/load/save/delete structures and the map generator
## (BuildingRegistry) can enumerate them to slot into the per-biome spawn tables. Structures are an
## FF27-overworld feature, so they live in res://ff27/data/buildings/ alongside the build layouts.
class_name BuildingLibrary
extends RefCounted

const BUILDINGS_DIR := "res://ff27/data/buildings"


## res:// path a structure with this id saves to / loads from.
static func path_for(building_id: StringName) -> String:
	return "%s/%s.tres" % [BUILDINGS_DIR, building_id]


## Every authored structure as { "id": StringName, "title": String, "path": String }, sorted by title.
static func list_buildings() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var dir := DirAccess.open(BUILDINGS_DIR)
	if dir == null:
		return out
	dir.list_dir_begin()
	var filename := dir.get_next()
	while filename != "":
		if not dir.current_is_dir() and filename.ends_with(".tres"):
			var path := "%s/%s" % [BUILDINGS_DIR, filename]
			var def: BuildingDefinition = load(path) as BuildingDefinition
			if def != null:
				var id: StringName = def.building_id if def.building_id != &"" else StringName(filename.get_basename())
				out.append({
					"id": id,
					"title": def.display_name if def.display_name != "" else String(id),
					"path": path,
				})
		filename = dir.get_next()
	dir.list_dir_end()
	out.sort_custom(_cmp_by_title)
	return out


static func _cmp_by_title(a: Dictionary, b: Dictionary) -> bool:
	return String(a["title"]).naturalnocasecmp_to(String(b["title"])) < 0


## Loads all authored structures as BuildingDefinitions (the map generator reads these once at startup).
static func load_all() -> Array[BuildingDefinition]:
	var out: Array[BuildingDefinition] = []
	for entry: Dictionary in list_buildings():
		var def: BuildingDefinition = load(String(entry["path"])) as BuildingDefinition
		if def != null:
			out.append(def)
	return out


## Loads a structure by id, or null if none is saved under that id.
static func load_building(building_id: StringName) -> BuildingDefinition:
	var path := path_for(building_id)
	if not ResourceLoader.exists(path):
		return null
	return load(path) as BuildingDefinition


## Writes a structure into the project as res://ff27/data/buildings/<id>.tres (ResourceSaver), mirroring
## the Cutscene / Theme editors' "Save to Core". Returns an Error code (non-OK in exported builds where
## res:// is read-only), so callers can surface a status message.
static func save_building(def: BuildingDefinition) -> int:
	if def == null or def.building_id == &"":
		return ERR_INVALID_PARAMETER
	DirAccess.make_dir_recursive_absolute(BUILDINGS_DIR)
	return ResourceSaver.save(def, path_for(def.building_id))


## Deletes a saved structure .tres by id. Returns an Error code.
static func delete_building(building_id: StringName) -> int:
	var path := path_for(building_id)
	if not FileAccess.file_exists(path):
		return ERR_FILE_NOT_FOUND
	return DirAccess.remove_absolute(path)
