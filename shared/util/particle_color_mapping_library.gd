class_name ParticleColorMappingLibrary
extends RefCounted
## Loads and authors the shared default colors used by Particle Editor quick palettes and effects.

const PATH := "res://shared/data/particles/quick_color_mappings.tres"
const Mapping = preload("res://shared/types/particle_color_mappings.gd")
static var _cached: Resource

static func color_for(context: StringName, entry_id: String, fallback: Color) -> Color:
	var mapping := _load()
	var value: Variant = mapping.colors.get(_key(context, entry_id), fallback)
	return value if value is Color else fallback

static func blend_mode_for(context: StringName, entry_id: String, fallback: int) -> int:
	var mapping := _load()
	var value: Variant = mapping.blend_modes.get(_key(context, entry_id), fallback)
	return int(value) if value is int or value is float else fallback

static func save_color(context: StringName, entry_id: String, color: Color,
		blend_mode: int = -1) -> Error:
	if entry_id.is_empty():
		return ERR_INVALID_PARAMETER
	var mapping := _load()
	var key := _key(context, entry_id)
	mapping.colors[key] = color
	if blend_mode >= 0:
		mapping.blend_modes[key] = blend_mode
	var error := ResourceSaver.save(mapping, PATH)
	if error == OK:
		_cached = mapping
	return error

static func invalidate() -> void:
	_cached = null

static func _load() -> Resource:
	if _cached != null:
		return _cached
	if ResourceLoader.exists(PATH):
		var loaded := ResourceLoader.load(PATH, "", ResourceLoader.CACHE_MODE_REPLACE) as Resource
		if loaded != null and loaded.get_script() == Mapping:
			_cached = loaded
			return _cached
	_cached = Mapping.new()
	return _cached

static func _key(context: StringName, entry_id: String) -> String:
	return "%s:%s" % [str(context), entry_id]
