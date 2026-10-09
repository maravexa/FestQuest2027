## CustomCardCodec — (de)serialises the card editor's custom (mod) cards to / from the cards.json
## format ModLoader reads. Static-only (mirrors MenuStyle).
##
## The WRITE side (definition_to_json / ability_to_json) is the card editor's alone. The READ side
## (ability_from_json / art_focus_from_json) is the card editor's exact former copy of ModLoader's
## _convert_ability / _convert_art_focus, relocated here so both halves of the format live together.
## NOTE: ModLoader still has its own parallel converters (which already set a few more fields and
## return a blank ability — not null — for an empty block). Converging ModLoader onto this codec is a
## deliberate follow-up that needs mod-load testing; until then keep the two in sync by hand.
class_name CustomCardCodec


## Serialises the editor's working definition to a cards.json entry (the inverse of ModLoader's card
## loader). `card_id` is supplied by the caller (derived from the name at save time).
static func definition_to_json(def: CardDefinition, card_id: String) -> Dictionary:
	var json: Dictionary = {
		"id": card_id,
		"name": def.card_name,
		"guild": Constants.GuildFaction.keys()[def.faction],
		"card_class": Constants.CardClass.keys()[def.card_class],
		"rarity": Constants.Rarity.keys()[def.rarity],
		"season": Constants.Season.keys()[def.season],
		"base_health": def.hp,
		"base_damage": def.attack,
		"base_shield": def.defense,
		"base_speed": def.speed,
		"default_life_state": Constants.LivingType.keys()[def.living_type],
		"flavor_text": def.flavor_text,
		"subclass": def.subclass,
		"creature_tag": str(def.creature_tag),
		"keywords": [],
	}

	if def.attack_ability:
		json["attack_ability"] = ability_to_json(def.attack_ability)
	if def.defense_ability:
		json["defense_ability"] = ability_to_json(def.defense_ability)
	if def.passive_ability:
		json["passive_ability"] = ability_to_json(def.passive_ability)
	# GEAR / SPECIAL cards' driving ability (edited inline on the card). ModLoader re-reads these keys.
	if def.gear_ability:
		json["gear_ability"] = ability_to_json(def.gear_ability)
	if def.special_ability:
		json["special_ability"] = ability_to_json(def.special_ability)

	# Authored crop framing — write the block only when one exists, keeping
	# unframed cards' JSON clean (omitted == centered identity crop).
	if def.art_focus != null:
		var focus: ArtFocus = def.art_focus
		json["art_focus"] = {
			"focal_point": [focus.focal_point.x, focus.focal_point.y],
			"zoom": focus.zoom,
		}

	# 3D object mapping (Card3D editor) — the primitive shape plus, when a GLB is mapped, its res://
	# path, or when a saved character is mapped, its id (ModLoader re-loads either on the way back in).
	# Omit both when on the default primitive.
	json["model_shape"] = def.model_shape
	if def.model_character_id != &"":
		json["model_character_id"] = String(def.model_character_id)
	elif def.model_scene != null and def.model_scene.resource_path != "":
		json["model_scene"] = def.model_scene.resource_path

	# Collect keywords from all abilities
	for ability: CardAbility in [def.attack_ability, def.defense_ability, def.passive_ability]:
		if ability and ability.keyword != &"":
			var kw_str := str(ability.keyword)
			if kw_str not in json["keywords"]:
				json["keywords"].append(kw_str)

	return json


static func ability_to_json(ability: CardAbility) -> Dictionary:
	return {
		"name": ability.ability_name,
		"description": ability.description,
		"keyword": str(ability.keyword) if ability.keyword != &"" else "",
		"keyword_value": ability.keyword_value,
		"damage_modifier": ability.damage_modifier,
		"shield_modifier": ability.shield_modifier,
		"speed_modifier": ability.speed_modifier,
		"health_modifier": ability.health_modifier,
		"attack_type": Constants.AttackType.keys()[ability.attack_type],
		"element": Constants.ElementType.keys()[ability.element],
		"elemental_chance": ability.elemental_chance,
		"stack_count": ability.stack_count,
		"use_proc_standard": ability.use_proc_standard,
		"elemental_chance_bonus": ability.elemental_chance_bonus,
		"elemental_stack_immunity": ability.elemental_stack_immunity,
		"elemental_resistances": ability.elemental_resistances.map(func(e: int) -> String: return Constants.ElementType.keys()[e]),
		# Unified projectile VFX (palette × shape). Written as an int matching ProjectileShape.Kind so
		# it round-trips straight back into the editor dropdown; ModLoader also accepts shape names.
		"projectile_shape": ability.projectile_shape,
		"vfx_scale": ability.vfx_scale,
		"tracer_particle_id": str(ability.tracer_particle_id),
		"impact_particle_id": str(ability.impact_particle_id),
		"sound_effect_id": str(ability.sound_effect_id),
	}


## Rebuilds a CardAbility from a cards.json ability block (the reverse of ability_to_json) — used for
## the GEAR / SPECIAL abilities, which have no form widgets. Returns null for an empty/missing block.
static func ability_from_json(d: Dictionary) -> CardAbility:
	if d == null or d.is_empty():
		return null
	var a := CardAbility.new()
	a.ability_name = d.get("name", "")
	a.description = d.get("description", "")
	var kw: String = d.get("keyword", "")
	a.keyword = StringName(kw) if kw != "" else &""
	a.keyword_value = int(d.get("keyword_value", -1))
	a.damage_modifier = int(d.get("damage_modifier", 0))
	a.shield_modifier = int(d.get("shield_modifier", 0))
	a.speed_modifier = int(d.get("speed_modifier", 0))
	a.health_modifier = int(d.get("health_modifier", 0))
	var at: String = d.get("attack_type", "MELEE")
	if ModLoader.ATTACK_TYPE_MAP.has(at):
		a.attack_type = ModLoader.ATTACK_TYPE_MAP[at]
	var el: String = d.get("element", "PHYSICAL")
	if ModLoader.ELEMENT_MAP.has(el):
		a.element = ModLoader.ELEMENT_MAP[el]
	a.use_proc_standard = bool(d.get("use_proc_standard", true))
	a.elemental_chance_bonus = int(d.get("elemental_chance_bonus", 0))
	a.elemental_stack_immunity = bool(d.get("elemental_stack_immunity", false))
	a.elemental_chance = int(d.get("elemental_chance", 0))
	a.stack_count = maxi(1, int(d.get("stack_count", 1)))
	a.elemental_resistances.clear()
	for r: Variant in d.get("elemental_resistances", []):
		if ModLoader.ELEMENT_MAP.has(str(r)):
			a.elemental_resistances.append(ModLoader.ELEMENT_MAP[str(r)])
	a.projectile_shape = ModLoader._parse_projectile_shape(d.get("projectile_shape", 0))
	a.vfx_scale = float(d.get("vfx_scale", 1.0))
	a.tracer_particle_id = StringName(str(d.get("tracer_particle_id", "")))
	a.impact_particle_id = StringName(str(d.get("impact_particle_id", "")))
	a.sound_effect_id = StringName(str(d.get("sound_effect_id", "")))
	return a


## Builds an ArtFocus from a cards.json "art_focus" block (mirrors ModLoader's loader).
static func art_focus_from_json(json_focus: Dictionary) -> ArtFocus:
	var focus := ArtFocus.new()
	var fp: Variant = json_focus.get("focal_point", [0.5, 0.5])
	if fp is Array and fp.size() >= 2:
		focus.focal_point = Vector2(float(fp[0]), float(fp[1]))
	focus.zoom = float(json_focus.get("zoom", 1.0))
	return focus
