class_name ParticlePresetLibrary
extends RefCounted
## Core/mod persistence and discovery for shared ParticlePreset resources.

const CORE_SUBDIR := "particles"
const Preset = preload("res://shared/types/particle_preset.gd")

static func entries(context: StringName) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	_scan(EditorPersistence.CORE_ROOT.path_join(CORE_SUBDIR), "core", found)
	_scan(EditorPersistence.MOD_ROOT.path_join(CORE_SUBDIR).path_join(str(context)), "mod", found)
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.preset.display_name).naturalnocasecmp_to(str(b.preset.display_name)) < 0)
	return found

static func load_by_id(id: String, context: StringName):
	# Context-local mod resources intentionally shadow shipped defaults with the same id.
	for entry: Dictionary in entries(context):
		if entry.scope == "mod" and entry.preset.preset_id == id:
			return entry.preset
	for entry: Dictionary in entries(context):
		if entry.preset.preset_id == id:
			return entry.preset
	return null

static func save(preset: Resource, context: StringName, to_core: bool) -> Error:
	var id := sanitise_id(preset.preset_id)
	if id.is_empty():
		return ERR_INVALID_PARAMETER
	preset.preset_id = id
	return EditorPersistence.save_core(preset, CORE_SUBDIR, id) if to_core \
		else EditorPersistence.save_mod(preset, CORE_SUBDIR.path_join(str(context)), id)

static func sanitise_id(value: String) -> String:
	var clean := value.strip_edges().to_lower().replace(" ", "_")
	var result := ""
	for character in clean:
		if character in "abcdefghijklmnopqrstuvwxyz0123456789_-":
			result += character
	return result

static func _scan(path: String, scope: String, output: Array[Dictionary]) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for file_name in DirAccess.get_files_at(path):
		if not file_name.ends_with(".tres") and not file_name.ends_with(".res"):
			continue
		var preset = ResourceLoader.load(path.path_join(file_name), "", ResourceLoader.CACHE_MODE_REPLACE) as Resource
		if preset != null and preset.get_script() == Preset:
			output.append({"preset": preset, "path": path.path_join(file_name), "scope": scope})
