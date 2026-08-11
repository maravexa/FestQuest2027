## CutsceneLibrary — the project's index of authored cutscenes (.tres under the cutscenes dir).
##
## Pure static helpers, no autoload / scene-tree dependency (mirrors GlbLibrary), so any layer can
## list cutscenes for a picker, load one by id to play, or resolve the save path the editor writes to.
## Cutscenes are a shared feature, so they live in res://shared/data/cutscenes/ and are reachable
## from the main game and every mini-game alike.
class_name CutsceneLibrary
extends RefCounted

const CUTSCENES_DIR := "res://shared/data/cutscenes"


## res:// path a cutscene with this id saves to / loads from.
static func path_for(cutscene_id: StringName) -> String:
	return "%s/%s.tres" % [CUTSCENES_DIR, cutscene_id]


## Every authored cutscene as { "id": StringName, "title": String, "path": String }, sorted by title.
## Cheap: reads each .tres (CutsceneDefinitions are small) but does not instance any scene.
static func list_cutscenes() -> Array[Dictionary]:
	# ResourceLibrary rather than a bare .tres filter: exported builds list these as
	# `<name>.tres.remap`, so the filter matched nothing and the library came back empty.
	var out: Array[Dictionary] = []
	for path: String in ResourceLibrary.list_resource_paths(CUTSCENES_DIR):
		var def: CutsceneDefinition = load(path) as CutsceneDefinition
		if def != null:
			var id: StringName = def.cutscene_id if def.cutscene_id != &"" else StringName(path.get_file().get_basename())
			out.append({
				"id": id,
				"title": def.title if def.title != "" else String(id),
				"path": path,
			})
	out.sort_custom(_cmp_by_title)
	return out


static func _cmp_by_title(a: Dictionary, b: Dictionary) -> bool:
	return String(a["title"]).naturalnocasecmp_to(String(b["title"])) < 0


## Loads a cutscene by id, or null if none is saved under that id.
static func load_cutscene(cutscene_id: StringName) -> CutsceneDefinition:
	var path := path_for(cutscene_id)
	if not ResourceLoader.exists(path):
		return null
	return load(path) as CutsceneDefinition


## Writes a cutscene into the project as res://shared/data/cutscenes/<id>.tres (ResourceSaver),
## mirroring the Card / Theme editors' "Save to Core". Returns an Error code (non-OK in exported
## builds where res:// is read-only, so callers can surface a status message).
static func save_cutscene(def: CutsceneDefinition) -> int:
	if def == null or def.cutscene_id == &"":
		return ERR_INVALID_PARAMETER
	DirAccess.make_dir_recursive_absolute(CUTSCENES_DIR)
	return ResourceSaver.save(def, path_for(def.cutscene_id))


## Deletes a saved cutscene .tres by id. Returns an Error code.
static func delete_cutscene(cutscene_id: StringName) -> int:
	var path := path_for(cutscene_id)
	if not FileAccess.file_exists(path):
		return ERR_FILE_NOT_FOUND
	return DirAccess.remove_absolute(path)
