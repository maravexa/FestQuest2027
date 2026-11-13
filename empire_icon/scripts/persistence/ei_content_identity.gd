extends RefCounted
## Byte-compatible acceleration for the existing codec identity. Layouts alone are
## cached for exact built-in scripts; every current value and source hash is read.
const Codec = preload("res://empire_icon/scripts/persistence/ei_world_codec.gd")
const BuildIdentity = preload("res://shared/persistence/recovery_build_identity.gd")
const TRUSTED := {
	"res://shared/types/card_definition.gd": true, "res://shared/types/card_ability.gd": true,
	"res://empire_icon/types/ei_building_def.gd": true, "res://empire_icon/types/ei_ship_def.gd": true,
	"res://empire_icon/types/ei_faction_def.gd": true, "res://empire_icon/types/ei_research_item.gd": true,
	"res://empire_icon/types/ei_research_effect.gd": true,
}
const VISUAL := {"art_battle": true, "art_thumbnail": true, "art_focus": true, "model_scene": true, "model_character_id": true, "model_shape": true, "model_path": true, "thumbnail_path": true, "icon_path": true, "building_model_overrides": true, "building_thumb_overrides": true}
static var _layouts: Dictionary = {}
static var _generations: Dictionary = {}

static func definition(resource: Resource, depth: int = 0, request: Variant = null) -> Variant:
	if request == null: request = {}
	if resource == null: return null
	if resource is Texture2D or resource is PackedScene: return resource.resource_path
	if depth > 12: return null
	var script: Script = resource.get_script()
	if script == null or not TRUSTED.has(script.resource_path) or resource.has_method("_get_property_list") or resource.has_method("_validate_property"):
		return Codec._definition(resource, depth)
	if not request.has(script):
		var generation := str(script.get_instance_id()) + ":" + str(script.source_code).sha256_text()
		if _generations.get(script, "") != generation:
			_layouts.erase(_generations.get(script, ""))
			_generations[script] = generation
		request[script] = generation
	var key_for_layout: String = request[script]
	if not _layouts.has(key_for_layout):
		var names := PackedStringArray()
		for prop in resource.get_property_list():
			if int(prop.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE and int(prop.usage) & PROPERTY_USAGE_STORAGE and not VISUAL.has(str(prop.name)):
				names.append(str(prop.name))
		_layouts[key_for_layout] = names
	var out: Dictionary = {}
	for key: String in _layouts[key_for_layout]:
		var value: Variant = resource.get(key)
		if value is Resource: out[key] = definition(value, depth + 1, request)
		elif value is Array:
			if value.is_empty() or (value.is_typed() and value.get_typed_builtin() in [TYPE_INT, TYPE_FLOAT, TYPE_BOOL, TYPE_STRING, TYPE_STRING_NAME]): out[key] = value.duplicate()
			else:
				var items: Array = []
				for item in value: items.append(definition(item, depth + 1, request) if item is Resource else Codec._pack(item))
				out[key] = items
		elif typeof(value) in [TYPE_DICTIONARY, TYPE_COLOR, TYPE_VECTOR3]: out[key] = Codec._pack(value)
		else: out[key] = str(value) if typeof(value) == TYPE_STRING_NAME else value
	return out

static func content_signature() -> String:
	var source := BuildIdentity.source_identity(Codec.RULES_SOURCES)
	if source.is_empty(): return ""
	var request: Dictionary = {}
	var values: Array = [Codec.RULES, source, str(Engine.get_version_info().string), Codec._pack(EILibrary.maps())]
	for card in CardDatabase.query([Constants.Season.S25], [], &""): values.append(definition(card, 0, request))
	for def in EILibrary.building_defs(): values.append(definition(def, 0, request))
	for def in EILibrary.ship_defs(): values.append(definition(def, 0, request))
	for faction in EILibrary.editor_faction_ids(): values.append(definition(EILibrary.faction_def(faction), 0, request))
	return JSON.stringify(values).sha256_text()
