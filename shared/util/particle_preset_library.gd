class_name ParticlePresetLibrary
extends RefCounted
## Core/mod persistence and discovery for shared ParticlePreset resources.

const CORE_SUBDIR := "particles"
const Preset = preload("res://shared/types/particle_preset.gd")

static var _entries_by_context: Dictionary = {}
static var _effective_by_context: Dictionary = {}
static var _lookup_by_context: Dictionary = {}

static func entries(context: StringName) -> Array[Dictionary]:
	var cache_key := str(context)
	if _entries_by_context.has(cache_key):
		return (_entries_by_context[cache_key] as Array).duplicate()
	var found: Array[Dictionary] = []
	_scan(EditorPersistence.CORE_ROOT.path_join(CORE_SUBDIR), "core", found)
	_scan(EditorPersistence.MOD_ROOT.path_join(CORE_SUBDIR).path_join(str(context)), "mod", found)
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.preset.display_name).naturalnocasecmp_to(str(b.preset.display_name)) < 0)
	_entries_by_context[cache_key] = found
	return found.duplicate()

## The runtime/editor view after deterministic context-local override precedence is applied.
static func effective_entries(context: StringName) -> Array[Dictionary]:
	var cache_key := str(context)
	if _effective_by_context.has(cache_key):
		return (_effective_by_context[cache_key] as Array).duplicate()
	var by_id: Dictionary = {}
	for entry: Dictionary in entries(context):
		var id := str(entry.preset.preset_id)
		if id.is_empty():
			continue
		if not by_id.has(id) or entry.scope == "mod":
			by_id[id] = entry
	var effective: Array[Dictionary] = []
	for entry: Dictionary in by_id.values():
		effective.append(entry)
	effective.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a.preset.display_name).naturalnocasecmp_to(str(b.preset.display_name)) < 0)
	_effective_by_context[cache_key] = effective
	return effective.duplicate()

static func load_by_id(id: String, context: StringName):
	var cache_key := str(context)
	if not _lookup_by_context.has(cache_key):
		var index: Dictionary = {}
		for entry: Dictionary in effective_entries(context):
			index[str(entry.preset.preset_id)] = entry.preset
		_lookup_by_context[cache_key] = index
	# Dictionary.has provides a negative cache too: one catalogue build covers every missing ID.
	return (_lookup_by_context[cache_key] as Dictionary).get(id)

static func save(preset: Resource, context: StringName, to_core: bool) -> Error:
	var id := sanitise_id(preset.preset_id)
	if id.is_empty():
		return ERR_INVALID_PARAMETER
	preset.preset_id = id
	var error := EditorPersistence.save_core(preset, CORE_SUBDIR, id) if to_core \
		else EditorPersistence.save_mod(preset, CORE_SUBDIR.path_join(str(context)), id)
	if error == OK:
		invalidate_all() if to_core else invalidate(context)
	return error

static func invalidate(context: StringName) -> void:
	var cache_key := str(context)
	_entries_by_context.erase(cache_key)
	_effective_by_context.erase(cache_key)
	_lookup_by_context.erase(cache_key)

## Explicit editor/hot-reload entry point. The following read rebuilds from disk.
static func reload_context(context: StringName) -> Array[Dictionary]:
	invalidate(context)
	return effective_entries(context)

static func invalidate_all() -> void:
	_entries_by_context.clear()
	_effective_by_context.clear()
	_lookup_by_context.clear()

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
	for exported_name in DirAccess.get_files_at(path):
		var file_name: String = exported_name.trim_suffix(".remap")
		if not file_name.ends_with(".tres") and not file_name.ends_with(".res"):
			continue
		var preset = ResourceLoader.load(path.path_join(file_name), "", ResourceLoader.CACHE_MODE_REPLACE) as Resource
		if preset != null and preset.get_script() == Preset:
			output.append({"preset": preset, "path": path.path_join(file_name), "scope": scope})
