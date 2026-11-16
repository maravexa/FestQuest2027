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
	if def.model_scene != null and def.model_scene.resource_path != "":
		json["model_scene"] = def.model_scene.resource_path

	# Collect keywords from all abilities
	for ability: CardAbility in [def.attack_ability, def.defense_ability, def.passive_ability]:
		if ability and ability.keyword != &"":
			var kw_str := str(ability.keyword)
			if kw_str not in json["keywords"]:
				json["keywords"].append(kw_str)

	for field in ["special_target_type", "splash_radius", "splash_decay", "doubloon_cost", "spawn_point_cost", "companion_partner_ids", "unlock_source", "original_csv_id"]:
		json[field] = def.get(field)
	json.companion_partner_ids = []
	for partner in def.companion_partner_ids: json.companion_partner_ids.append(str(partner))
	json.unlock_source = str(def.unlock_source)
	for keyword in def.keywords:
		if str(keyword) not in json.keywords: json.keywords.append(str(keyword))
	for field in ["art_battle", "art_thumbnail"]:
		var texture: Texture2D = def.get(field)
		if texture != null and not texture.resource_path.is_empty(): json[field] = texture.resource_path
	var preserved: Dictionary = def.get_meta("editor_source_json", {}).duplicate(true)
	for keyword in preserved.get("keywords", []):
		if not Constants.is_keyword_known(StringName(str(keyword))) and str(keyword) not in json.keywords:
			json.keywords.append(str(keyword))
	preserved.merge(json, true)
	for optional in ["model_scene", "model_character_id", "art_focus", "art_battle", "art_thumbnail"]:
		if not json.has(optional): preserved.erase(optional)
	for slot in ["attack_ability", "defense_ability", "passive_ability", "gear_ability", "special_ability"]:
		if def.get(slot) == null: preserved.erase(slot)
	return preserved


static func ability_to_json(ability: CardAbility) -> Dictionary:
	var data := {
		"name": ability.ability_name,
		"description": ability.description,
		"keyword": str(ability.keyword) if ability.keyword != &"" else "",
		"keyword_value": ability.keyword_value,
		"damage_modifier": ability.damage_modifier,
		"shield_modifier": ability.shield_modifier,
		"speed_modifier": ability.speed_modifier,
		"health_modifier": ability.health_modifier,
		"overheals": ability.overheals,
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
		"damage_pattern": ability.damage_pattern,
		"area_radius": ability.area_radius,
		"sweep_distance": ability.sweep_distance,
		"sweep_decay": ability.sweep_decay,
		"fan_width": ability.fan_width,

		"vfx_scale": ability.vfx_scale,
		"tracer_particle_id": str(ability.tracer_particle_id),
		"impact_particle_id": str(ability.impact_particle_id),
		"sound_effect_id": str(ability.sound_effect_id),
		"cast_sound_id": str(ability.cast_sound_id),
		"spawn_sound_id": str(ability.spawn_sound_id),
	}
	data.merge(preload("res://shared/vfx/beam_parameters.gd").read(ability),true)
	var preserved: Dictionary = ability.get_meta("editor_source_json", {}).duplicate(true)
	preserved.merge(data, true)
	return preserved



## Rebuilds a CardAbility from a cards.json ability block (the reverse of ability_to_json) — used for
## the GEAR / SPECIAL abilities, which have no form widgets. Returns null for an empty/missing block.
static func ability_from_json(d: Dictionary) -> CardAbility:
	if d == null or d.is_empty():
		return null
	var a := CardAbility.new()
	a.set_meta("editor_source_json", d.duplicate(true))
	a.overheals = bool(d.get("overheals", false))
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
	a.damage_pattern = clampi(int(d.get("damage_pattern", 0)), 0, 3)
	a.area_radius = clampi(int(d.get("area_radius", 1)), 1, 8)
	a.sweep_distance = clampi(int(d.get("sweep_distance", 2)), 0, 8)
	a.sweep_decay = clampi(int(d.get("sweep_decay", 0)), 0, 99)
	a.fan_width = clampi(int(d.get("fan_width", 3)), 1, 9)
	a.fan_width = 1 + 2 * int((a.fan_width - 1) / 2)
	a.projectile_shape = ModLoader._parse_projectile_shape(d.get("projectile_shape", 0))
	a.vfx_scale = float(d.get("vfx_scale", 1.0))
	a.tracer_particle_id = StringName(str(d.get("tracer_particle_id", "")))
	a.impact_particle_id = StringName(str(d.get("impact_particle_id", "")))
	a.sound_effect_id = StringName(str(d.get("sound_effect_id", "")))
	a.cast_sound_id = StringName(str(d.get("cast_sound_id", "")))
	a.spawn_sound_id = StringName(str(d.get("spawn_sound_id", "")))
	preload("res://shared/vfx/beam_parameters.gd").apply(a,d)
	return a


## Builds an ArtFocus from a cards.json "art_focus" block (mirrors ModLoader's loader).
static func art_focus_from_json(json_focus: Dictionary) -> ArtFocus:
	var focus := ArtFocus.new()
	var fp: Variant = json_focus.get("focal_point", [0.5, 0.5])
	if fp is Array and fp.size() >= 2:
		focus.focal_point = Vector2(float(fp[0]), float(fp[1]))
	focus.zoom = float(json_focus.get("zoom", 1.0))
	return focus

## Carry non-form fields and opaque forward-compatible JSON without executing it.
static func apply_card_metadata(card: CardDefinition, data: Dictionary) -> void:
	card.set_meta("editor_source_json", data.duplicate(true))
	card.special_target_type = clampi(int(data.get("special_target_type", Constants.SpecialTarget.ALL_ENEMIES)), 0, Constants.SpecialTarget.size() - 1)
	card.splash_radius = maxi(0, int(data.get("splash_radius", 0)))
	card.splash_decay = maxi(0, int(data.get("splash_decay", 0)))
	card.doubloon_cost = maxi(0, int(data.get("doubloon_cost", 0)))
	card.spawn_point_cost = clampi(int(data.get("spawn_point_cost", 0)), 0, 5)
	card.companion_partner_ids = []
	for value in data.get("companion_partner_ids", []): card.companion_partner_ids.append(StringName(str(value)))
	card.unlock_source = StringName(str(data.get("unlock_source", "")))
	card.original_csv_id = str(data.get("original_csv_id", ""))
	for field in ["art_battle", "art_thumbnail"]:
		card.set(field, null)
		var path := str(data.get(field, ""))
		if (path.begins_with("res://") or path.begins_with("user://")) and ResourceLoader.exists(path): card.set(field, load(path) as Texture2D)

static func remember_innate_keywords(card: CardDefinition) -> void:
	var innate: Array[StringName] = card.keywords.duplicate()
	for ability in [card.attack_ability, card.defense_ability, card.passive_ability, card.gear_ability, card.special_ability]:
		if ability != null: innate.erase(ability.keyword)
	card.set_meta("editor_innate_keywords", innate)

static func validate_authored_json(data: Dictionary) -> PackedStringArray:
	var errors := PackedStringArray()
	for field in ["special_target_type", "splash_radius", "splash_decay", "doubloon_cost", "spawn_point_cost"]:
		if not data.has(field): continue
		var value: Variant = data[field]
		if not (value is int or value is float) or not is_finite(float(value)) or float(value) != floorf(float(value)) or float(value) < 0:
			errors.append("Invalid " + field)
		elif field == "spawn_point_cost" and int(value) > 5: errors.append("Invalid spawn point cost")
		elif field == "special_target_type" and int(value) >= Constants.SpecialTarget.size(): errors.append("Invalid target type")
	if data.has("companion_partner_ids"):
		if not data.companion_partner_ids is Array: errors.append("Companion IDs must be a list")
		else:
			for id in data.companion_partner_ids:
				if not (id is String or id is StringName): errors.append("Invalid companion ID")
	for slot in ["attack_ability", "defense_ability", "passive_ability", "gear_ability", "special_ability"]:
		if not data.has(slot) or data[slot] == null: continue
		if not data[slot] is Dictionary: errors.append("Invalid ability block"); continue
		var ability: Dictionary = data[slot]
		if ability.has("overheals") and not ability.overheals is bool: errors.append("Overheals must be boolean")
		for field in ["damage_pattern", "area_radius", "sweep_distance", "sweep_decay", "fan_width"]:
			if not ability.has(field): continue
			var value: Variant = ability[field]
			if not (value is int or value is float) or not is_finite(float(value)) or float(value) != floorf(float(value)): errors.append("Invalid " + field)
	return errors
