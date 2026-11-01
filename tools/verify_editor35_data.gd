extends Node
var checks := 0
var failures := 0
func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1; push_error(label)
func _ready() -> void:
	var ability := CardAbility.new(); ability.overheals = true; ability.damage_pattern = 2
	ability.sweep_distance = 5; ability.sweep_decay = 2; ability.fan_width = 5
	var data := CustomCardCodec.ability_to_json(ability)
	var again := CustomCardCodec.ability_from_json(data)
	check(again.overheals, "overheals survives JSON")
	check(again.sweep_distance == 5 and again.sweep_decay == 2 and again.fan_width == 5, "shape fields survive JSON")
	var card := CardDefinition.new(); card.card_name = "Sentinel"; card.special_target_type = Constants.SpecialTarget.SINGLE_ENEMY
	card.splash_radius = 3; card.splash_decay = 2; card.doubloon_cost = 75
	card.companion_partner_ids = [&"friend"]; card.keywords = [&"MOMENTUM"]
	var exported := CustomCardCodec.definition_to_json(card, "sentinel")
	for field in ["special_target_type", "splash_radius", "splash_decay", "doubloon_cost", "companion_partner_ids"]:
		check(exported.has(field), "card JSON preserves " + field)
	check(exported.keywords.has("MOMENTUM"), "innate keywords preserved")
	var authored := CardAbility.new()
	var values := {"ability_name":"Sentinel", "description":"rules", "keyword":&"MOMENTUM", "keyword_value":77, "damage_modifier":4, "shield_modifier":3, "speed_modifier":2, "health_modifier":5, "overheals":true, "attack_type":1, "element":2, "elemental_chance":75, "use_proc_standard":false, "elemental_chance_bonus":25, "elemental_stack_immunity":true, "stack_count":3, "projectile_shape":2, "vfx_scale":1.5, "tracer_particle_id":&"__none__", "impact_particle_id":&"__none__", "sound_effect_id":&"__none__", "damage_pattern":2, "area_radius":3, "sweep_distance":5, "sweep_decay":2, "fan_width":5}
	for field in values: authored.set(field, values[field])
	authored.elemental_resistances = [Constants.ElementType.FIRE]
	var encoded := CustomCardCodec.ability_to_json(authored); encoded["future_rule"] = {"nested":[1,2,3]}
	var decoded := CustomCardCodec.ability_from_json(encoded)
	for property in authored.get_script().get_script_property_list():
		if int(property.usage) & PROPERTY_USAGE_EDITOR: check(decoded.get(property.name) == authored.get(property.name), "ability property " + str(property.name))
	check(CustomCardCodec.ability_to_json(decoded).future_rule == encoded.future_rule, "unknown nested ability fields preserved")
	exported["future_card"] = {"revision":9}
	var imported: CardDefinition = ModLoader._convert_mod_card(JSON.parse_string(JSON.stringify(exported)), "editor35")
	check(imported != null, "real mod loader accepts preserved fields")
	if imported != null:
		for field in ["special_target_type", "splash_radius", "splash_decay", "doubloon_cost", "companion_partner_ids"]: check(imported.get(field) == card.get(field), "mod loader " + field)
		check(int(CustomCardCodec.definition_to_json(imported, "sentinel").future_card.revision) == 9, "unknown card fields preserved")
	card.attack_ability = authored.duplicate(true); card.defense_ability = authored.duplicate(true)
	card.passive_ability = authored.duplicate(true); card.gear_ability = authored.duplicate(true); card.special_ability = authored.duplicate(true)
	card.art_battle = load(preload("res://icons_tcg/scripts/faction_theme.gd").sigil_path(0)); card.art_thumbnail = card.art_battle
	card.hp = 17; card.attack = 8; card.defense = 3; card.speed = 4
	card.subclass = "Authored"; card.flavor_text = "Preserve me"; card.creature_tag = &"sentinel"
	card.unlock_source = &"quest_sentinel"; card.original_csv_id = "csv-17"; card.model_shape = 2; card.model_scene = load("res://shared/ui/dialogue/dialogue_box.tscn"); card.model_character_id = &"sentinel_character"
	card.art_focus = ArtFocus.new(); card.art_focus.zoom = 1.5; card.art_focus.focal_point = Vector2(0.3,0.7)
	var full := JSON.parse_string(JSON.stringify(CustomCardCodec.definition_to_json(card, "sentinel"))) as Dictionary
	var full_card: CardDefinition = ModLoader._convert_mod_card(full, "editor35")
	check(full_card != null, "complete card loader roundtrip")
	if full_card != null:
		for property in card.get_script().get_script_property_list():
			if not (int(property.usage) & PROPERTY_USAGE_EDITOR): continue
			var key: String = property.name
			if key == "id": check(str(full_card.id) == "mod_editor35_sentinel", "managed mod ID"); continue
			if key == "season": check(full_card.season == Constants.Season.MOD, "managed mod season"); continue
			if key.ends_with("_ability"):
				check(CustomCardCodec.ability_to_json(full_card.get(key)) == CustomCardCodec.ability_to_json(card.get(key)), "card ability slot " + key)
			elif key == "art_focus": check(full_card.art_focus.focal_point.is_equal_approx(card.art_focus.focal_point) and is_equal_approx(full_card.art_focus.zoom,card.art_focus.zoom), "crop roundtrip")
			else: check(full_card.get(key) == card.get(key), "card exported property " + key)
	var workflow = preload("res://icons_tcg/scripts/editor/card_save_workflow.gd")
	var copied: CardDefinition = workflow.prepare_core_card(card, null, "sentinel", [])
	card.companion_partner_ids.append(&"changed")
	check(copied.companion_partner_ids.size() == 1, "prepared core save does not alias draft companions")
	card.companion_partner_ids.pop_back()
	var reused := CardDefinition.new(); reused.art_battle = card.art_battle; reused.companion_partner_ids = card.companion_partner_ids
	CustomCardCodec.apply_card_metadata(reused, {})
	check(reused.art_battle == null and card.companion_partner_ids.size() == 1, "new draft clears art without mutating previous companions")
	var saved: Dictionary = workflow.save_mod(card, card.art_battle, "editor35", "user://editor35-pack")
	check(saved.error == OK, "actual atomic mod save accepts authored companions")
	var pack: Dictionary = workflow.load_mod_cards("user://editor35-pack")
	check(pack.error == OK and pack.cards.size() == 1, "saved mod reopens")
	if pack.error == OK and not pack.cards.is_empty():
		var reopened: CardDefinition = ModLoader._convert_mod_card(pack.cards[0], "editor35")
		check(reopened != null and reopened.attack_ability.overheals and reopened.companion_partner_ids == card.companion_partner_ids, "saved file loads authored values")
		check(FileAccess.file_exists("user://editor35-pack/art/sentinel.png"), "artwork sidecar persisted")
	check(not CustomCardCodec.validate_authored_json({"splash_radius": "bad"}).is_empty(), "invalid type rejected")
	check(not CustomCardCodec.validate_authored_json({"special_target_type":999}).is_empty(), "invalid target rejected")
	check(CustomCardCodec.validate_authored_json({"name":"old card"}).is_empty(), "old cards keep defaults")
	print("EDITOR35 DATA: %d checks; %d failures" % [checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
