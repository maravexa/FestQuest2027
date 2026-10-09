class_name ParticleColorMappingLibrary
extends RefCounted
## Loads and authors the shared default colors used by Particle Editor quick palettes and effects.

const PATH := "res://shared/data/particles/quick_color_mappings.tres"
const Mapping = preload("res://shared/types/particle_color_mappings.gd")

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
	return ResourceSaver.save(mapping, PATH)

static func _load() -> Resource:
	if ResourceLoader.exists(PATH):
		var loaded := ResourceLoader.load(PATH, "", ResourceLoader.CACHE_MODE_REPLACE) as Resource
		if loaded != null and loaded.get_script() == Mapping:
			return loaded
	return Mapping.new()

static func _key(context: StringName, entry_id: String) -> String:
	return "%s:%s" % [str(context), entry_id]
