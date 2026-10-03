## Exercise tuned Redfang specials through the real resolver, board aura lifecycle and SP ledger.
extends Node
var failures: int = 0
var completed: bool = false
func check(label: String, passed: bool) -> void:
	print("%s %s" % ["PASS" if passed else "FAIL", label])
	if not passed: failures += 1
func body(side: bool, lifesteal: int = 0) -> TCGCardInstance:
	var definition := CardDefinition.new()
	definition.hp = 20
	definition.attack = 4
	definition.defense = 0
	definition.living_type = Constants.LivingType.LIVING
	if lifesteal > 0:
		definition.passive_ability = CardAbility.new()
		definition.passive_ability.keyword = &"LIFESTEAL"
		definition.passive_ability.keyword_value = lifesteal
	var creature := TCGCardInstance.create_from_definition(definition, side)
	creature.creature_state = Constants.CreatureState.AWAKE
	creature.stance = Constants.Stance.ATTACK
	return creature
func card(stem: String) -> TCGCardInstance:
	return TCGCardInstance.create_from_definition(CardDatabase.get_card(StringName("s26_ra_special_" + stem)), true)
func cast(stem: String, board: TCGBoardState, target: TCGCardInstance = null) -> Dictionary:
	return SpecialResolver.resolve_special(card(stem), target, board, true)
func _ready() -> void:
	await get_tree().process_frame
	run_checks()
	check("Checks completed", completed)
	print("Redfang special failures: ", failures)
	get_tree().quit(1 if failures else 0)
func run_checks() -> void:
	check_boarding_party()
	check_blood_in_the_water()
	check_crimson_aoe()
	var control_board := TCGBoardState.new()
	var control_ally := body(true, 1)
	var control_enemy := body(false)
	control_board.place_creature(control_ally, Constants.BoardRow.FRONT, 0, true)
	control_board.place_creature(control_enemy, Constants.BoardRow.FRONT, 0, false)
	cast("broadside_barrage", control_board)
	check("Broadside deals 3 PHYSICAL to enemies only", control_enemy.current_hp == 17 and control_ally.current_hp == 20)
	var base_speed: int = control_ally.get_effective_speed()
	cast("feeding_frenzy", control_board)
	check("Feeding Frenzy adds damage and doubles Lifesteal without speed", control_ally.get_effective_attack() == 5 and control_ally.get_effective_speed() == base_speed and control_ally.get_lifesteal_amount() == 2 and control_enemy.get_effective_attack() == 4)
	var late_frenzy := body(true, 1)
	control_board.place_creature(late_frenzy, Constants.BoardRow.FRONT, 1, true)
	check("Feeding Frenzy covers later arrivals", late_frenzy.get_lifesteal_amount() == 2 and late_frenzy.get_effective_attack() == 5)
	control_ally.current_hp = 10
	var frenzy_match := TCGMatchManager.new()
	frenzy_match.board_state = control_board
	frenzy_match._resolve_attack(control_ally, control_enemy)
	check("Feeding Frenzy doubles actual Lifesteal healing", control_ally.current_hp == 12)
	control_ally.current_hp = control_ally.max_hp
	frenzy_match._resolve_attack(control_ally, control_enemy)
	check("Doubled Lifesteal grants real overheal", control_ally.current_hp == 22 and control_ally.overheal == 2 and control_ally.max_hp == 20)
	frenzy_match.free()
	cast("feeding_frenzy", control_board)
	check("Repeated Feeding Frenzy does not quadruple Lifesteal", control_ally.get_lifesteal_amount() == 2)
	for i: int in range(2): control_board.tick_board_auras()
	check("Feeding Frenzy expires after one round", control_ally.get_effective_attack() == 4 and control_ally.get_effective_speed() == base_speed and control_ally.get_lifesteal_amount() == 1 and late_frenzy.get_lifesteal_amount() == 1)
	var board := TCGBoardState.new()
	var targets: Array[TCGCardInstance] = []
	for slot: int in range(4):
		var enemy := body(false)
		board.place_creature(enemy, Constants.BoardRow.FRONT, slot, false)
		targets.append(enemy)
	var preview := SpecialResolver.get_special_preview(card("chainball_cannon").definition, targets[1], board, true)
	check("Cannon preview includes exactly three targets", preview.size() == 3)
	for entry: Dictionary in preview:
		check("Cannon preview halves damage and pips", entry.amount == (6 if entry.creature == targets[1] else 3) and entry.stacks == (2 if entry.creature == targets[1] else 1))
	var hit := cast("chainball_cannon", board, targets[1])
	check("Cannon deals 6/3/3 damage", hit.total_damage == 12 and targets[0].current_hp == 17 and targets[1].current_hp == 14 and targets[2].current_hp == 17 and targets[3].current_hp == 20)
	check("Cannon applies 2/1/1 SHRED pips", targets[0].element_stacks.get(Constants.ElementType.SHRED, 0) == 1 and targets[1].element_stacks.get(Constants.ElementType.SHRED, 0) == 2 and targets[2].element_stacks.get(Constants.ElementType.SHRED, 0) == 1)
	var ally := body(true, 2)
	ally.current_hp = 10
	board.place_creature(ally, Constants.BoardRow.FRONT, 0, true)
	cast("drain_the_prize", board, targets[3])
	check("Drain deals 7 and converts survivor to Undead", targets[3].current_hp == 13 and targets[3].is_undead())
	check("Drain no longer heals allies", ally.current_hp == 10)
	targets[0].current_hp = 1
	cast("drain_the_prize", board, targets[0])
	check("Drain does not convert killed targets", not targets[0].is_alive() and not targets[0].is_undead())
	var dodger := body(false)
	dodger.apply_dodge_buff(1.0, 1)
	cast("drain_the_prize", board, dodger)
	check("Dodged Drain does not convert", dodger.current_hp == 20 and not dodger.is_undead())
	var mm := TCGMatchManager.new()
	mm.board_state = board
	var reserve_preview := SpecialResolver.get_targeting_preview(card("blood_empress_reserve").definition, null, board, true)
	check("Reserve targets its player rather than creatures", reserve_preview.size() == 1 and reserve_preview[0].get("face", false) and reserve_preview[0].get("is_player", false))
	mm.active_spawn_points = 2
	for i: int in range(2):
		var reserve := card("blood_empress_reserve")
		var hand: Array[TCGCardInstance] = [reserve]
		mm._resolve_special_play(reserve, null, true, false, hand, 0)
	check("Reserve stacks +3 SP per cast, minus normal one-SP cost", mm.active_spawn_points == 6 and int(mm.spawn_points_received_total[true]) == 6)
	check("Reserve does not queue future SP", (mm.sp_bonus_effects[true] as Array).is_empty())
	mm.free()
	var editor := DeckBuilderController.new()
	editor._deck_picker = DeckPickerButton.new()
	editor._refresh_editor_deck_picker()
	var found: int = 0
	for index: int in range(editor._editor_picker_entries.size()):
		var path: String = editor._editor_picker_entries[index].get("path", "")
		if path.begins_with("res://shared/data/decks/s26/exotic/redfang_armada/"):
			var deck: DeckDefinition = load(path)
			check("Editor label matches nested deck save path", editor._deck_picker.get_item_text(index).strip_edges() == deck.deck_name)
			found += 1
	check("Editor includes all three Redfang decks", found == 3)
	editor._deck_picker.free()
	editor.free()
	completed = true

func check_boarding_party() -> void:
	for id: StringName in [&"s26_ra_boarding_lancer", &"s26_ra_redfang_lancer"]:
		for side: bool in [true, false]:
			var mm := TCGMatchManager.new()
			mm.board_state = TCGBoardState.new()
			mm.active_spawn_points = 10
			var spawned := TCGCardInstance.create_from_definition(CardDatabase.get_card(id), side)
			var hand: Array[TCGCardInstance] = [spawned]
			check("Boarding Party replaces Blood in the Water: " + str(id), spawned.definition.passive_ability.ability_name == "Boarding Party" and spawned.has_keyword(&"HASTE") and not spawned.has_keyword(&"BLOOD_IN_THE_WATER"))
			check("Lancer spawns through shared player/AI path: " + str(id), mm._do_spawn(spawned, hand, 0, Constants.BoardRow.FRONT, 0, side) and hand.is_empty())
			spawned.switch_stance(Constants.Stance.ATTACK)
			check("Lancer can attack on its spawn turn: " + str(id), spawned.turns_until_active == 0 and spawned.can_attack())
			var normal := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"s26_ra_redfang_initiate"), side)
			hand.append(normal)
			check("Non-Haste minion spawns normally", mm._do_spawn(normal, hand, 0, Constants.BoardRow.FRONT, 1, side))
			normal.switch_stance(Constants.Stance.ATTACK)
			check("Non-Haste minion still waits to attack", not normal.can_attack())
			mm.free()

func check_blood_in_the_water() -> void:
	var sources: int = 0
	for definition: CardDefinition in CardDatabase.get_all_cards():
		if definition.passive_ability == null or definition.passive_ability.ability_name != "Blood in the Water":
			continue
		sources += 1
		var spawned := TCGCardInstance.create_from_definition(definition, true)
		check("Blood in the Water replaces Haste: " + str(definition.id), spawned.has_keyword(&"BLOOD_IN_THE_WATER") and not spawned.has_keyword(&"HASTE") and spawned.creature_state != Constants.CreatureState.AWAKE)
	check("All nine remaining Blood in the Water passives checked", sources == 9)
	var attacker := body(true)
	attacker.definition.passive_ability = CardAbility.new()
	attacker.definition.passive_ability.keyword = &"BLOOD_IN_THE_WATER"
	attacker.definition.passive_ability.keyword_value = 1
	var target := body(false)
	var mm := TCGMatchManager.new()
	mm.board_state = TCGBoardState.new()
	check("Full HP target gets no bonus", mm.preview_attack(attacker, target).damage == 4)
	mm._resolve_attack(attacker, target)
	check("First hit wounds without bonus", target.current_hp == 16)
	check("Wounded preview includes bonus", mm.preview_attack(attacker, target).damage == 5)
	mm._resolve_attack(attacker, target)
	check("Next hit gains one damage", target.current_hp == 11)
	target.current_hp = target.max_hp
	target.base_shield = 5
	target.current_shield = 1
	check("Missing shield does not count as wounded", mm.preview_attack(attacker, target).damage == 4)
	target.overheal = 5
	target.current_hp = target.max_hp + 1
	check("Lost overheal does not count as wounded", mm.preview_attack(attacker, target).damage == 4)
	target.current_hp = target.max_hp - 1
	target.definition.passive_ability = CardAbility.new()
	target.definition.passive_ability.keyword = &"RESIST_MELEE"
	target.definition.passive_ability.keyword_value = 50
	check("Bonus is included before resistance", mm.preview_attack(attacker, target).damage == 3)
	attacker.stance = Constants.Stance.DEFENSE
	check("Passive also works in defense stance", mm.preview_attack(attacker, target).damage == 3)
	mm.free()

func check_crimson_aoe() -> void:
	var board := TCGBoardState.new()
	var allies: Array[TCGCardInstance] = []
	for living_type: int in [Constants.LivingType.LIVING, Constants.LivingType.UNDEAD, Constants.LivingType.MECH]:
		var ally := body(true)
		ally.definition.living_type = living_type
		if living_type == Constants.LivingType.LIVING: ally.current_hp = 10
		board.place_creature(ally, Constants.BoardRow.FRONT, allies.size(), true)
		allies.append(ally)
	var enemy := body(false)
	board.place_creature(enemy, Constants.BoardRow.FRONT, 0, false)
	var tithe_preview := SpecialResolver.get_special_preview(card("crimson_tithe").definition, null, board, true)
	check("Tithe previews both sides", tithe_preview.size() == 4)
	for entry: Dictionary in tithe_preview:
		check("Tithe preview matches damage and uncapped HP grant", entry.amount == (1 if entry.creature.controller_is_player else 2) and entry.is_heal == entry.creature.controller_is_player)
	var tithe := cast("crimson_tithe", board)
	check("Tithe deals 2 Sanguine and records all HP grants", enemy.current_hp == 18 and tithe.total_damage == 2 and tithe.total_healed == 3)
	for ally: TCGCardInstance in allies:
		check("Tithe grants overheal without changing max HP", ally.overheal == 1 and ally.max_hp == 20 and ally.current_hp == (11 if ally.definition.living_type == Constants.LivingType.LIVING else 21))
	for i: int in range(4): board.tick_board_auras()
	check("Tithe has no timed HP rollback", allies[1].current_hp == 21 and allies[1].overheal == 1)
	var late := body(true)
	board.place_creature(late, Constants.BoardRow.FRONT, 3, true)
	check("Tithe grants HP only at cast time", late.current_hp == 20 and late.overheal == 0)
	allies[1].take_true_damage(1)
	check("Tithe overheal erodes when damaged", allies[1].current_hp == 20 and allies[1].overheal == 0)
	var wrath_preview := SpecialResolver.get_special_preview(card("crimson_wrath").definition, null, board, true)
	check("Wrath previews enemy damage and 150 percent pips", wrath_preview.size() == 1 and wrath_preview[0].amount == 3 and wrath_preview[0].stacks == 1 and wrath_preview[0].stack_chance == 150 and wrath_preview[0].expected_stacks == 1.5)
	var pip_total: int = 0
	var mixed: int = 0
	for trial: int in range(100):
		var trial_board := TCGBoardState.new()
		trial_board.match_rng.seed = 260929 + trial
		var victims: Array[TCGCardInstance] = []
		for slot: int in range(4):
			var victim := body(false)
			trial_board.place_creature(victim, Constants.BoardRow.FRONT, slot, false)
			victims.append(victim)
		var result := cast("crimson_wrath", trial_board)
		check("Wrath deals 3 to each enemy", result.total_damage == 12)
		var two_pips: int = 0
		for victim: TCGCardInstance in victims:
			var pips: int = victim.element_stacks.get(Constants.ElementType.SANGUINE, 0)
			check("Wrath guarantees one pip with at most one extra", pips in [1, 2])
			pip_total += pips
			if pips == 2: two_pips += 1
		if two_pips > 0 and two_pips < 4: mixed += 1
	check("Wrath rolls independently with approximately 150 percent application", mixed > 50 and pip_total > 560 and pip_total < 640)
	var dodger := body(false)
	dodger.apply_dodge_buff(1.0, 1)
	var dodge_board := TCGBoardState.new()
	dodge_board.place_creature(dodger, Constants.BoardRow.FRONT, 0, false)
	cast("crimson_wrath", dodge_board)
	check("Dodged Wrath deals no damage or pips", dodger.current_hp == 20 and dodger.element_stacks.is_empty())
	var immune := body(false)
	immune.definition.passive_ability = CardAbility.new()
	immune.definition.passive_ability.elemental_stack_immunity = true
	dodge_board.place_creature(immune, Constants.BoardRow.FRONT, 1, false)
	cast("crimson_wrath", dodge_board)
	check("Wrath respects stack immunity but still deals damage", immune.current_hp == 17 and immune.element_stacks.is_empty())
	cast("crimson_wrath", board)
	check("Wrath no longer buffs allies", allies[0].get_effective_attack() == 4 and not allies[0].has_keyword(&"LIFESTEAL"))
