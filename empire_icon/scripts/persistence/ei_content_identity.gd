extends RefCounted
## Byte-compatible acceleration for the existing codec identity. Layouts alone are
## cached for exact built-in scripts; every current value and source hash is read.
const Codec = preload("res://empire_icon/scripts/persistence/ei_world_codec.gd")
const Packet = preload("res://empire_icon/scripts/persistence/ei_content_packet.gd")
const BuildIdentity = preload("res://shared/persistence/recovery_build_identity.gd")
const TRUSTED := {
	"res://shared/types/card_definition.gd": true, "res://shared/types/card_ability.gd": true,
	"res://empire_icon/types/ei_building_def.gd": true, "res://empire_icon/types/ei_ship_def.gd": true,
	"res://empire_icon/types/ei_faction_def.gd": true, "res://empire_icon/types/ei_research_item.gd": true,
	"res://empire_icon/types/ei_research_effect.gd": true,
}
const VISUAL := {"art_battle": true, "art_thumbnail": true, "art_focus": true, "model_scene": true, "model_character_id": true, "model_shape": true, "model_path": true, "thumbnail_path": true, "icon_path": true, "building_model_overrides": true, "building_thumb_overrides": true}
static var _layouts: Dictionary = {}
static var last_signature_phases: Dictionary = {}
static var _generations: Dictionary = {}

static func definition(resource: Resource, depth: int = 0, request: Variant = null) -> Variant:
	if request == null: request = {}
	if resource == null: return null
	if resource is Texture2D or resource is PackedScene: return resource.resource_path
	if depth > 12: return null
	var script: Script = resource.get_script()
	if script == null or not TRUSTED.has(script.resource_path) or resource.has_method("_get_property_list") or resource.has_method("_validate_property"):
		return Codec._definition(resource, depth)
	if not request.has(&"typed_layout_state"):
		request[&"typed_layout_state"] = _exact_state()
	var state: Variant = request[&"typed_layout_state"]
	if state != null:
		var layout: int = state.layout_for(resource)
		if layout >= 0:
			var exact: Variant = _typed_definition(resource, layout, depth, request)
			if exact is Dictionary:
				request[&"typed_count"] = int(request.get(&"typed_count", 0)) + 1
				return exact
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

# Exact-source admission is shared with packets; unknown/live-reloaded schemas
# retain the reflected fallback above. Only descriptors, never values, are cached.
static func _exact_state() -> RefCounted:
	var allow_compiled := false
	if not OS.has_feature("editor"):
		allow_compiled = Packet._compiled_sources_allowed(BuildIdentity.source_hashes(Codec.RULES_SOURCES), BuildIdentity.packaged_manifest(), false)
	var codec: Script = Codec
	var identity: Script = BuildIdentity
	if not Packet.CaptureState.source_matches(str(codec.source_code), Packet.CODEC_SOURCE_HASH, allow_compiled) or not Packet.CaptureState.source_matches(str(identity.source_code), Packet.BUILD_SOURCE_HASH, allow_compiled):
		return null
	var state := Packet.CaptureState.new()
	state.allow_compiled_source = allow_compiled
	return state

static func _definition_array(values: Array, depth: int, request: Dictionary) -> Array:
	var result: Array = []
	for value: Variant in values:
		result.append(definition(value, depth, request) if value is Resource else Codec._pack(value))
	return result

static func _typed_definition(resource: Resource, layout: int, depth: int, request: Dictionary) -> Variant:
	match layout:
		0:
			if not resource is CardDefinition: return null
			var value: CardDefinition = resource
			return {
				"id": str(value.id),
				"card_name": value.card_name,
				"season": value.season,
				"rarity": value.rarity,
				"card_class": value.card_class,
				"subclass": value.subclass,
				"faction": value.faction,
				"living_type": value.living_type,
				"hp": value.hp,
				"attack": value.attack,
				"defense": value.defense,
				"speed": value.speed,
				"keywords": Codec._pack(value.keywords),
				"companion_partner_ids": Codec._pack(value.companion_partner_ids),
				"attack_ability": definition(value.attack_ability, depth + 1, request),
				"defense_ability": definition(value.defense_ability, depth + 1, request),
				"passive_ability": definition(value.passive_ability, depth + 1, request),
				"gear_ability": definition(value.gear_ability, depth + 1, request),
				"special_ability": definition(value.special_ability, depth + 1, request),
				"unlock_source": str(value.unlock_source),
				"creature_tag": str(value.creature_tag),
				"doubloon_cost": value.doubloon_cost,
				"spawn_point_cost": value.spawn_point_cost,
				"special_target_type": value.special_target_type,
				"splash_radius": value.splash_radius,
				"splash_decay": value.splash_decay,
				"flavor_text": value.flavor_text,
				"original_csv_id": value.original_csv_id,
			}
		1:
			if not resource is CardAbility: return null
			var value: CardAbility = resource
			return {
				"ability_name": value.ability_name,
				"description": value.description,
				"keyword": str(value.keyword),
				"damage_modifier": value.damage_modifier,
				"shield_modifier": value.shield_modifier,
				"speed_modifier": value.speed_modifier,
				"health_modifier": value.health_modifier,
				"overheals": value.overheals,
				"attack_type": value.attack_type,
				"element": value.element,
				"elemental_chance": value.elemental_chance,
				"use_proc_standard": value.use_proc_standard,
				"elemental_chance_bonus": value.elemental_chance_bonus,
				"elemental_stack_immunity": value.elemental_stack_immunity,
				"stack_count": value.stack_count,
				"elemental_resistances": Codec._pack(value.elemental_resistances),
				"damage_pattern": value.damage_pattern,
				"area_radius": value.area_radius,
				"sweep_distance": value.sweep_distance,
				"sweep_decay": value.sweep_decay,
				"fan_width": value.fan_width,
				"projectile_shape": value.projectile_shape,
				"vfx_scale": value.vfx_scale,
				"beam_flow": value.beam_flow,
				"beam_flow_velocity": value.beam_flow_velocity,
				"beam_core_visible": value.beam_core_visible,
				"beam_orbit_pattern": value.beam_orbit_pattern,
				"beam_density": value.beam_density,
				"tracer_particle_id": str(value.tracer_particle_id),
				"impact_particle_id": str(value.impact_particle_id),
				"sound_effect_id": str(value.sound_effect_id),
				"keyword_value": value.keyword_value,
				"cast_sound_id": str(value.cast_sound_id),
				"spawn_sound_id": str(value.spawn_sound_id),
			}
		2:
			if not resource is EIBuildingDef: return null
			var value: EIBuildingDef = resource
			return {
				"id": str(value.id),
				"display_name": value.display_name,
				"cost": Codec._pack(value.cost),
				"build_cost": value.build_cost,
				"footprint": value.footprint,
				"hp": value.hp,
				"model_height": value.model_height,
				"pop_provided": value.pop_provided,
				"is_command_center": value.is_command_center,
				"is_barracks": value.is_barracks,
				"max_level": value.max_level,
				"accepts_resources": Codec._pack(value.accepts_resources),
				"faction_named": value.faction_named,
				"is_dock": value.is_dock,
				"requires_shoreline": value.requires_shoreline,
				"spawns_ships": value.spawns_ships,
				"garrison_kind": value.garrison_kind,
				"garrison_capacity": value.garrison_capacity,
				"attack_range": value.attack_range,
				"projectile_damage": value.projectile_damage,
				"fire_interval": value.fire_interval,
				"harvest_interval": value.harvest_interval,
				"food_per_harvest": value.food_per_harvest,
			}
		3:
			if not resource is EIShipDef: return null
			var value: EIShipDef = resource
			return {
				"id": str(value.id),
				"display_name": value.display_name,
				"cost": Codec._pack(value.cost),
				"build_time": value.build_time,
				"pop_cost": value.pop_cost,
				"hp": value.hp,
				"garrison_capacity": value.garrison_capacity,
				"attack_range": value.attack_range,
				"projectile_damage": value.projectile_damage,
				"fire_window": value.fire_window,
				"can_fish": value.can_fish,
				"fish_capacity": value.fish_capacity,
				"fish_rate": value.fish_rate,
				"move_speed": value.move_speed,
				"model_height": value.model_height,
				"model_radius": value.model_radius,
				"length_scale": value.length_scale,
			}
		4:
			if not resource is EIFactionDef: return null
			var value: EIFactionDef = resource
			return {
				"faction": value.faction,
				"display_name": value.display_name,
				"fill_color": Codec._pack(value.fill_color),
				"secondary_color": Codec._pack(value.secondary_color),
				"edge_color": Codec._pack(value.edge_color),
				"art_code": value.art_code,
				"building_names": Codec._pack(value.building_names),
				"research_items": _definition_array(value.research_items, depth + 1, request),
			}
		5:
			if not resource is EIResearchItem: return null
			var value: EIResearchItem = resource
			return {
				"id": str(value.id),
				"subject_kind": value.subject_kind,
				"building_id": str(value.building_id),
				"building_level": value.building_level,
				"column": value.column,
				"display_name": value.display_name,
				"description": value.description,
				"source": value.source,
				"source_card_id": str(value.source_card_id),
				"cost": Codec._pack(value.cost),
				"research_seconds": value.research_seconds,
				"effects": _definition_array(value.effects, depth + 1, request),
				"prerequisites": Codec._pack(value.prerequisites),
			}
		6:
			if not resource is EIResearchEffect: return null
			var value: EIResearchEffect = resource
			return {
				"effect_type": value.effect_type,
				"operation": value.operation,
				"magnitude": value.magnitude,
				"element": value.element,
				"keyword": str(value.keyword),
				"target_scope": value.target_scope,
				"target_card_ids": Codec._pack(value.target_card_ids),
				"target_rarity": value.target_rarity,
			}
	return null

static func content_signature() -> String:
	var began := Time.get_ticks_usec()
	last_signature_phases = {}
	var source := BuildIdentity.source_identity(Codec.RULES_SOURCES)
	if source.is_empty(): return ""
	var sources_done := Time.get_ticks_usec()
	var request: Dictionary = {}
	var values: Array = [Codec.RULES, source, str(Engine.get_version_info().string), Codec._pack(EILibrary.maps())]
	for card in CardDatabase.query([Constants.Season.S25], [], &""): values.append(definition(card, 0, request))
	for def in EILibrary.building_defs(): values.append(definition(def, 0, request))
	for def in EILibrary.ship_defs(): values.append(definition(def, 0, request))
	for faction in EILibrary.editor_faction_ids(): values.append(definition(EILibrary.faction_def(faction), 0, request))
	var definitions_done := Time.get_ticks_usec()
	var result := JSON.stringify(values).sha256_text()
	last_signature_phases = {"sources": sources_done - began, "definitions": definitions_done - sources_done, "encode_hash": Time.get_ticks_usec() - definitions_done, "total": Time.get_ticks_usec() - began, "typed_definitions": int(request.get(&"typed_count", 0))}
	return result
