## Independent examples lock values and compare Special previews with committed effects.
extends Node

var failures: int = 0

func check(label: String, condition: bool) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition: failures += 1

func creature(side: bool) -> TCGCardInstance:
	var definition := CardDefinition.new()
	definition.hp = 40
	definition.attack = 2
	definition.defense = 0
	definition.speed = 1
	var card := TCGCardInstance.create_from_definition(definition, side)
	card.creature_state = Constants.CreatureState.AWAKE
	return card

func make_board() -> TCGBoardState:
	var board := TCGBoardState.new()
	for side: bool in [true, false]:
		for slot: int in range(5):
			board.place_creature(creature(side), Constants.BoardRow.FRONT, slot, side)
	return board

func _ready() -> void:
	await get_tree().process_frame
	for fixture: Dictionary in [
		{"id": &"il_special_bombard", "values": [0, 0, 8, 0, 0]},
		{"id": &"il_special_arrow_volley", "values": [3, 3, 3, 3, 3]},
		{"id": &"bc_special_ring_toss", "values": [0, 3, 3, 3, 0]},
		{"id": &"il_special_siege_volley", "values": [2, 4, 6, 4, 2]},
		{"id": &"mg_special_ball_lightning", "values": [1, 3, 5, 3, 1]},
		{"id": &"gg_special_spice_bomb", "values": [1, 3, 5, 3, 1]},
		{"id": &"bc_special_pyrotechnics", "values": [2, 5, 5, 5, 2]},
	]:
		verify_damage(fixture["id"], fixture["values"])
	verify_buffs()
	verify_healing_and_recurring()
	print("TCG SPECIAL EFFECTS: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func verify_damage(id: StringName, expected: Array) -> void:
	var board := make_board()
	var card := TCGCardInstance.create_from_definition(CardDatabase.get_card(id), true)
	var target: TCGCardInstance = board.get_front_row(false)[2]
	var previews: Array[Dictionary] = SpecialResolver.get_special_preview(card.definition, target, board, true)
	var predicted: Dictionary = {}
	var splash_preview: Array[Dictionary] = SpecialResolver.get_splash_preview(target, card.definition, board, true)
	for entry: Dictionary in splash_preview:
		check("%s splash scorer slot %d" % [id, entry["slot"]], int(entry["damage"]) == expected[int(entry["slot"])])
	for entry: Dictionary in previews:
		if entry.has("creature") and not entry.get("is_heal", false):
			predicted[entry["creature"]] = int(entry.get("amount", 0))
	SpecialResolver.resolve_special(card, target, board, true)
	for slot: int in range(5):
		var body: TCGCardInstance = board.get_front_row(false)[slot]
		check("%s slot %d expected damage and preview" % [id, slot], 40 - body.current_hp == expected[slot] and int(predicted.get(body, 0)) == expected[slot])
	if id == &"bc_special_ring_toss":
		check("Ring Toss stuns only primary", target.lost_turn_count == 1 and board.get_front_row(false)[1].lost_turn_count == 0)

func verify_buffs() -> void:
	for fixture: Dictionary in [
		{"id": &"il_special_rally_the_banner", "stats": {"attack": 2, "defense": 2}, "turns": 2},
		{"id": &"bc_special_war_drums", "stats": {"attack": 1, "defense": 1, "hp": 1}, "turns": 2},
		{"id": &"gg_special_iron_chef", "stats": {"hp": 2, "defense": 1}, "turns": 3},
		{"id": &"s26_ps_special_hannahs_aria", "stats": {"attack": 2, "defense": 2, "speed": 1}, "turns": 2},
	]:
		var board := make_board()
		var card := TCGCardInstance.create_from_definition(CardDatabase.get_card(fixture["id"]), true)
		var target: TCGCardInstance = board.get_front_row(true)[0]
		var previews: Array[Dictionary] = SpecialResolver.get_special_preview(card.definition, target, board, true)
		SpecialResolver.resolve_special(card, target, board, true)
		var announced: Dictionary = {}
		for entry: Dictionary in previews:
			if entry.get("creature") != target: continue
			for buff: Dictionary in entry.get("buffs", []): announced[str(buff["stat"])] = buff["amount"]
		var expected: Dictionary = fixture["stats"]
		var pools_match: bool = target.current_attack == 2 + int(expected.get("attack", 0)) \
			and target.current_shield == int(expected.get("defense", 0)) \
			and target.max_hp == 40 + int(expected.get("hp", 0)) \
			and target.get_effective_speed() == 1 + int(expected.get("speed", 0))
		var auras: Array[Dictionary] = board.get_board_auras(true)
		check("%s buffs and board-owned duration" % fixture["id"], pools_match and announced == expected
			and auras.size() == 1 and int(auras[0]["ticks_remaining"]) == int(fixture["turns"]) * 2)

	var board := make_board()
	var card := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"il_special_fortify"), true)
	SpecialResolver.resolve_special(card, null, board, true)
	var target: TCGCardInstance = board.get_front_row(true)[0]
	check("Fortify shared percentage and duration", target.get_damage_resist_pct() == 0.5 and board.get_board_auras(true)[0]["ticks_remaining"] == 6)
	card = TCGCardInstance.create_from_definition(CardDatabase.get_card(&"sl_special_fog_of_war"), true)
	SpecialResolver.resolve_special(card, null, board, true)
	check("Fog shared percentage and duration", target.get_dodge_chance() == 0.5 and board.get_board_auras(true)[1]["ticks_remaining"] == 4)
	card = TCGCardInstance.create_from_definition(CardDatabase.get_card(&"s26_ca_special_tenure"), true)
	SpecialResolver.resolve_special(card, target, board, true)
	check("Permanent buff retains permanent API", target.current_attack == 4 and target.max_hp == 42)

func verify_healing_and_recurring() -> void:
	var board := make_board()
	var target: TCGCardInstance = board.get_front_row(true)[0]
	target.current_hp = 20
	var card := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"gg_special_soothing_broth"), true)
	var previews: Array[Dictionary] = SpecialResolver.get_special_preview(card.definition, null, board, true)
	SpecialResolver.resolve_special(card, null, board, true)
	var announced: int = 0
	for entry: Dictionary in previews:
		if entry.get("creature") == target: announced = int(entry.get("amount", 0))
	check("Broth shared heal amount", target.current_hp == 23 and announced == 3)
	card = TCGCardInstance.create_from_definition(CardDatabase.get_card(&"gg_special_feast_of_champions"), true)
	SpecialResolver.resolve_special(card, null, board, true)
	check("Feast immediate pulse and recurrence", target.current_hp == 26 and target.feast_heal_amount == 3 and target.feast_heal_turns == 2 and board.get_front_row(false)[0].lost_turn_count == 3)
	target.tick_feast_heal()
	target.tick_feast_heal()
	check("Feast pulses and expires", target.current_hp == 32 and target.feast_heal_turns == 0)
	card = TCGCardInstance.create_from_definition(CardDatabase.get_card(&"il_special_conscription"), true)
	var result: Dictionary = SpecialResolver.resolve_special(card, null, board, true)
	check("Conscription recurrence descriptor", result["ally_sp_bonus"] == 1 and result["ally_sp_bonus_turns"] == 3)
	var detached: Dictionary = SpecialResolver.effect_profile(CardDatabase.get_card(&"il_special_bombard"))
	detached["damage"] = 999
	check("Consumers cannot mutate shared descriptions", int(SpecialResolver.effect_profile(CardDatabase.get_card(&"il_special_bombard"))["damage"]) == 8)
