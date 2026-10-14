## Production entry-point parity and independent match-randomness regressions.
extends Node

var failures: int = 0
var sections: int = 0

func check(label: String, condition: bool) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures += 1


func _ready() -> void:
	await get_tree().process_frame
	var isolated: String = OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		check("disposable profile required", false)
		get_tree().quit(1)
		return
	_test_actions()
	_test_ai_policy()
	_test_rng()
	await _test_ai_continuations()
	check("both contract sections completed", sections == 2)
	print("TCG ACTION/RNG CONTRACTS: %s (%d failures; %d/2 sections)" % [
		"PASS" if failures == 0 else "FAIL", failures, sections])
	get_tree().quit(0 if failures == 0 else 1)


func _manager(side: bool = true, local: bool = false, fixed_seed: int = 314159) -> TCGMatchManager:
	var deck := DeckDefinition.new()
	for index: int in range(30):
		deck.card_ids.append(&"tf_scraphopper" if index % 2 == 0 else &"il_royal_guard")
	var manager := TCGMatchManager.new()
	manager.setup_match(deck, deck, AIPersonality.new(), [], true, fixed_seed, not local)
	manager.player_goes_first = side
	manager.start_match()
	return manager


func _card(side: bool, card_class: int = Constants.CardClass.MINION) -> TCGCardInstance:
	var definition := CardDefinition.new()
	definition.id = &"action_contract_fixture"
	definition.card_name = "Action contract fixture"
	definition.card_class = card_class
	definition.hp = 20
	definition.attack = 2
	definition.defense = 0
	definition.speed = 1
	definition.attack_ability = CardAbility.new()
	definition.attack_ability.attack_type = Constants.AttackType.RANGED
	definition.defense_ability = CardAbility.new()
	if card_class == Constants.CardClass.GEAR:
		definition.subclass = "weapon"
	var card := TCGCardInstance.create_from_definition(definition, side)
	card.creature_state = Constants.CreatureState.AWAKE
	return card


func _put_in_hand(manager: TCGMatchManager, card: TCGCardInstance) -> void:
	var hand: Array[TCGCardInstance] = manager.board_state.get_hand(manager.is_player_turn)
	hand.clear()
	manager.board_state.add_to_hand(card, manager.is_player_turn)
	manager.active_spawn_points = 10


func _spawn(manager: TCGMatchManager, local: bool, index: int, slot: int) -> bool:
	return manager.request_spawn(index, Constants.BoardRow.BACK, slot) if local else manager.apply_remote_spawn(index, slot)


func _equip(manager: TCGMatchManager, local: bool, target: TCGCardInstance) -> bool:
	return manager.request_equip_gear(0, target) if local else manager.apply_remote_equip(0, target)


func _special(manager: TCGMatchManager, local: bool, target: TCGCardInstance, aux: Variant = null) -> bool:
	return manager.request_play_special(0, target, aux) if local else manager.apply_remote_special(0, target, aux)


func _test_actions() -> void:
	# Exercise both transport seats as well as the ordinary local player entry points.
	for variant: Array in [[true, true], [true, false], [false, false]]:
		var side: bool = variant[0]
		var local: bool = variant[1]
		var label: String = "local" if local else ("remote A" if side else "remote B")
		var manager := _manager(side, local)
		var board: TCGBoardState = manager.board_state
		var body := _card(side)
		_put_in_hand(manager, body)
		check(label + " rejects invalid index without spending", not _spawn(manager, local, -1, 0)
			and manager.active_spawn_points == 10 and board.get_hand(side).size() == 1)
		manager.active_spawn_points = 0
		check(label + " rejects unaffordable spawn", not _spawn(manager, local, 0, 0))
		manager.active_spawn_points = 10
		var event_cost: Array[int] = []
		manager.creature_spawned.connect(func(_c: TCGCardInstance, _r: int, _s: int) -> void:
			event_cost.append(manager.active_spawn_points))
		var cost: int = board.spawn_cost_for(body, side)
		check(label + " routes Minion to front and commits before notification", _spawn(manager, local, 0, 0)
			and board.get_front_row(side)[0] == body and board.get_hand(side).is_empty()
			and event_cost == [10 - cost])
		var enemy := _card(not side)
		board.place_creature(enemy, Constants.BoardRow.FRONT, 0, not side)
		var gear := _card(side, Constants.CardClass.GEAR)
		_put_in_hand(manager, gear)
		check(label + " rejects ordinary gear on enemy", not _equip(manager, local, enemy)
			and board.get_hand(side).size() == 1 and manager.active_spawn_points == 10)
		check(label + " equips ally through shared commit", _equip(manager, local, body)
			and body.equipped_weapon == gear and board.get_hand(side).is_empty())
		var warded_definition: CardDefinition = enemy.definition.duplicate(true)
		warded_definition.passive_ability = CardAbility.new()
		warded_definition.passive_ability.keyword = &"UNTARGETABLE"
		var protected := TCGCardInstance.create_from_definition(warded_definition, not side)
		board.place_creature(protected, Constants.BoardRow.FRONT, 1, not side)
		var special := _card(side, Constants.CardClass.SPECIAL)
		_put_in_hand(manager, special)
		var before_hp: int = protected.current_hp
		check(label + " rejects protected special target without side effects",
			not _special(manager, local, protected) and protected.current_hp == before_hp
			and board.get_hand(side).size() == 1 and manager.active_spawn_points == 10)
		check(label + " also rejects protected board auxiliary", not _special(manager, local, enemy, protected))
		# Combat admission is the same side-explicit service for local and remote callers. An enemy
		# outside the row-aware target set must never reach resolution, and stance mutation belongs to
		# the manager rather than the UI.
		body.creature_state = Constants.CreatureState.AWAKE
		body.prepare_for_combat()
		enemy.creature_state = Constants.CreatureState.AWAKE
		var outsider := _card(not side)
		var invalid_attack: Dictionary = manager.validate_attack(side, body, Constants.Stance.ATTACK, outsider)
		check(label + " combat rejects off-board target structurally",
			not invalid_attack.ok and invalid_attack.reason == &"invalid_target")
		var wrong_owner: Dictionary = manager.validate_attack(not side, body, Constants.Stance.ATTACK, enemy)
		check(label + " combat rejects wrong active side structurally",
			not wrong_owner.ok and wrong_owner.reason == &"wrong_side")
		var old_stance: Constants.Stance = body.stance
		var new_stance: Constants.Stance = Constants.Stance.DEFENSE \
			if old_stance == Constants.Stance.ATTACK else Constants.Stance.ATTACK
		var stance_result: Dictionary = manager.request_stance(side, body, new_stance)
		check(label + " manager owns accepted stance mutation", stance_result.ok and body.stance == new_stance)
		manager.current_phase = Constants.TurnPhase.END
		var phase_rejection: Dictionary = manager.validate_attack(side, body, new_stance, enemy)
		check(label + " combat rejects outside PLAY structurally",
			not phase_rejection.ok and phase_rejection.reason == &"wrong_phase")
		check(label + " rejects action outside PLAY", not _special(manager, local, enemy))
		manager.current_phase = Constants.TurnPhase.PLAY
		manager.match_state = TCGMatchManager.MatchState.VICTORY
		var terminal_rejection: Dictionary = manager.validate_stance(side, body, old_stance)
		check(label + " stance rejects after match end structurally",
			not terminal_rejection.ok and terminal_rejection.reason == &"match_inactive")
		check(label + " rejects action after match end", not _special(manager, local, enemy))
		manager.free()
	sections += 1


func _rng_trace(interference: bool) -> Dictionary:
	var manager := _manager()
	var board: TCGBoardState = manager.board_state
	var opening: Array[StringName] = []
	for card: TCGCardInstance in board.player_hand:
		opening.append(card.definition.id)
	var attacker := _card(true)
	attacker.definition.attack_ability.element = Constants.ElementType.FIRE
	attacker.definition.attack_ability.elemental_chance = 50
	attacker.definition.attack_ability.use_proc_standard = false
	attacker.switch_stance(Constants.Stance.ATTACK)
	var target := _card(false)
	target.definition.defense_ability.keyword = &"DODGE"
	target.definition.defense_ability.keyword_value = 50
	target.definition.passive_ability = CardAbility.new()
	target.definition.passive_ability.keyword = &"DOUBLE_ABILITY"
	target.definition.passive_ability.keyword_value = 50
	target.invalidate_printed_keywords()
	target.max_hp = 1000
	target.current_hp = 1000
	board.place_creature(attacker, Constants.BoardRow.FRONT, 0, true)
	board.place_creature(target, Constants.BoardRow.FRONT, 0, false)
	var outcomes: Array = []
	var pure: bool = true
	for turn: int in range(24):
		if interference:
			seed(98765 + turn)
			for unused: int in range(13):
				randf()
			var other := _manager(false, false, 1234 + turn)
			other.board_state.match_rng.randi()
			other.free()
		var rng_before: int = board.match_rng.state
		var ai_before: int = manager.ai_controller.rng.state
		manager.preview_attack(attacker, target)
		AIEvaluator.expected_damage(attacker, target, board)
		pure = pure and board.match_rng.state == rng_before and manager.ai_controller.rng.state == ai_before
		target.roll_spellweave()
		target.apply_buff("attack", 1, 1)
		manager._resolve_attack(attacker, target)
		outcomes.append([target.current_hp, target.element_stacks.duplicate(), target.spellweave_active,
			target.buffs.back()["id"]])
	check("previews preserve match and AI RNG state", pure)
	check("board creatures use the manager's stream", attacker.match_rng == board.match_rng and target.match_rng == board.match_rng)
	var trace: Dictionary = {"opening": opening, "outcomes": outcomes, "rng_state": board.match_rng.state}
	manager.free()
	return trace


func _test_ai_continuations() -> void:
	var live := _manager(false)
	live.ai_controller.personality.difficulty_tier = 4
	live.ai_action_delay = 0.0
	live.board_state.opponent_hand.clear()
	for unused: int in range(3):
		live.board_state.add_to_hand(_card(false), false)
	live.active_spawn_points = 10
	await live._run_ai_play_phase(false)
	var front: Array = live.board_state.opponent_front_row
	check("live AI resolves three successive spawns center then edges", front[4] != null and front[0] != null and front[8] != null and live.board_state.get_creature_count(false) == 3)
	live.free()
	for scenario: String in ["gate-concede", "gate-rematch", "timer-concede", "gate-delete"]:
		var manager := _manager(false)
		add_child(manager)
		var board := manager.board_state
		var card := _card(false)
		_put_in_hand(manager, card)
		var held: Array[bool] = [not scenario.begins_with("timer")]
		manager.action_gate = func() -> bool: return held[0]
		manager.ai_action_delay = 0.05 if not held[0] else 0.0
		manager._run_ai_play_phase(false)
		check(scenario + " starts with a pending card action", board.opponent_hand.has(card)
			and board.get_all_creatures(false).is_empty())
		if scenario == "gate-rematch":
			var deck := DeckDefinition.new()
			for index: int in range(30):
				deck.card_ids.append(&"tf_scraphopper")
			manager.setup_match(deck, deck, AIPersonality.new(), [], true, 9927, true)
			manager.player_goes_first = false
			manager.start_match()
		elif scenario == "gate-delete":
			manager.queue_free()
		else:
			manager.concede(false)
		var turn_after_cancel := manager.current_turn
		held[0] = false
		manager.action_gate_released.emit()
		await get_tree().create_timer(0.08).timeout
		check(scenario + " cannot commit the stale plan", board.opponent_hand.has(card)
			and board.get_all_creatures(false).is_empty())
		if is_instance_valid(manager):
			check(scenario + " cannot advance another turn", manager.current_turn == turn_after_cancel)
			manager.free()


func _test_rng() -> void:
	seed(41234)
	var expected_global: int = randi()
	seed(41234)
	var manager := _manager()
	check("seeded setup does not reset or consume global RNG", randi() == expected_global)
	var engine_state: int = manager.board_state.match_rng.state
	manager.ai_controller.rng.randf()
	check("AI rolls do not consume engine stream", manager.board_state.match_rng.state == engine_state)
	var player_ai := AIController.new()
	player_ai.setup(AIPersonality.new(), manager.board_state, true)
	check("AI seats have distinct derived streams", player_ai.rng.seed != manager.ai_controller.rng.seed)
	# Representative ownership-policy cost: maximum occupied rows on both sides plus a normal hand.
	# This is diagnostic timing, not a platform performance threshold.
	for side: bool in [true, false]:
		for slot: int in range(Constants.FRONT_ROW_SIZE):
			manager.board_state.place_creature(_card(side), Constants.BoardRow.FRONT, slot, side)
		for slot: int in range(Constants.BACK_ROW_SIZE):
			manager.board_state.place_creature(_card(side), Constants.BoardRow.BACK, slot, side)
	var plan_started: int = Time.get_ticks_usec()
	var dense_plan: Dictionary = manager._decide_ai_play(manager.board_state.opponent_hand, false)
	var plan_usec: int = Time.get_ticks_usec() - plan_started
	check("dense-board atomic plan returns tagged actions", dense_plan.has("actions")
		and dense_plan.has("generation") and dense_plan.has("revision"))
	print("AI DENSE PLAN BENCHMARK: %d usec (26 creatures, %d hand cards)" % [
		plan_usec, manager.board_state.opponent_hand.size()])
	manager.free()
	seed(41234)
	manager = _manager(true, false, 0)
	check("unseeded setup also leaves process-global RNG alone", randi() == expected_global)
	manager.free()
	var baseline: Dictionary = _rng_trace(false)
	check("same-seed setup and combat repeat exactly", baseline == _rng_trace(false))
	check("interleaved matches and global noise cannot change outcomes", baseline == _rng_trace(true))
	sections += 1


func _test_ai_policy() -> void:
	for side: bool in [true, false]:
		for tier: int in [2, 3, 4]:
			var board := TCGBoardState.new()
			var expected: Array = [4, 0, 8, 2, 6, 1, 7, 3, 5] if tier == 4 else [4, 2, 6, 0, 8, 3, 5, 1, 7]
			var actual: Array[int] = []
			for unused: int in range(9):
				var body := _card(side)
				var slot: int = AIPlayScorer.choose_spawn_slot(body, board, side, Constants.BoardRow.FRONT, tier)
				actual.append(slot)
				board.place_creature(body, Constants.BoardRow.FRONT, slot, side)
			check("tier %d side %s placement order" % [tier, side], actual == expected)
			check("full row has no spawn", AIPlayScorer.choose_spawn_slot(_card(side), board, side, Constants.BoardRow.FRONT, tier) == -1)
	for side: bool in [true, false]:
		var icons := TCGBoardState.new()
		var locations: Array[int] = []
		for unused: int in range(4):
			var icon := _card(side, Constants.CardClass.ICON)
			var location: int = AIPlayScorer.choose_spawn_slot(icon, icons, side, Constants.BoardRow.BACK, 4)
			locations.append(location)
			icons.place_creature(icon, Constants.BoardRow.BACK, location, side)
		check("Icon row center and spacing for side %s" % side, locations == [1, 3, 0, 2])
	var board := TCGBoardState.new()
	board.place_creature(_card(false), Constants.BoardRow.FRONT, 4, false)
	var formation := _card(false)
	formation.definition.defense_ability.keyword = &"FORMATION"
	formation.definition.defense_ability.keyword_value = 3
	var slot: int = AIPlayScorer.choose_spawn_slot(formation, board, false, Constants.BoardRow.FRONT, 4)
	check("formation gain can outweigh spacing", slot in [3, 5])
	var plain := _card(false)
	var resistant := _card(false)
	resistant.definition.defense_ability.keyword = &"FIRE_IMMUNE"
	check("complementary resistance lowers shared splash risk", AIPlayScorer._shared_splash_vulnerability(plain, resistant) < AIPlayScorer._shared_splash_vulnerability(plain, plain))
	var random_a := RandomNumberGenerator.new()
	var random_b := RandomNumberGenerator.new()
	random_a.seed = 81
	random_b.seed = 81
	var choices: Dictionary = {}
	var placements: Dictionary = {}
	for unused: int in range(80):
		var pick: int = AIPlayScorer.ranked_choice_index(1, 5, random_a)
		check("seeded low-tier choices repeat", pick == AIPlayScorer.ranked_choice_index(1, 5, random_b))
		choices[pick] = true
		var location: int = AIPlayScorer.choose_spawn_slot(plain, board, false, Constants.BoardRow.FRONT, 1, random_a)
		check("seeded Common placements repeat and stay legal", location == AIPlayScorer.choose_spawn_slot(plain, board, false, Constants.BoardRow.FRONT, 1, random_b) and location != 4)
		placements[location] = true
	check("Common samples all top three choices", choices.keys().size() == 3 and choices.has(0) and choices.has(1) and choices.has(2))
	check("Common ignores fixed layout", placements.size() > 3)
	for tier: int in [2, 3, 4]:
		var seen: Dictionary = {}
		for unused: int in range(80):
			seen[AIPlayScorer.ranked_choice_index(tier, 5, random_a)] = true
		check("tier %d choice band" % tier, seen.size() == (1 if tier == 4 else 2) and seen.has(0))
	var options: Array[TCGCardInstance] = []
	for strength: int in [2, 4, 6, 8]:
		var body := _card(false)
		body.definition.attack = strength
		body.current_attack = strength
		options.append(body)
	var policy_board := TCGBoardState.new()
	var none := AIFeatures.parse(PackedStringArray(["none"]))
	var best_plan: Array[Dictionary] = AIPlayScorer.score_play_actions(policy_board, options, 10, 0, Constants.AIPersonalityMode.ALL_IN, 4, false, random_a, none)
	check("top-tier hand plan starts with highest score", best_plan[0].card == options[3])
	var starts: Dictionary = {}
	for unused: int in range(80):
		var plan: Array[Dictionary] = AIPlayScorer.score_play_actions(policy_board, options, 10, 0, Constants.AIPersonalityMode.ALL_IN, 1, false, random_a, none)
		starts[options.find(plan[0].card)] = true
	check("Common play planner samples top three with features off", starts.size() == 3 and not starts.has(0))
	var ai := AIController.new()
	var personality := AIPersonality.new()
	personality.mode = Constants.AIPersonalityMode.CONTROL
	personality.difficulty_tier = 4
	personality.ai_features = PackedStringArray(["none"])
	ai.setup(personality, policy_board, true, 123)
	var attacker := _card(true)
	check("top-tier combat chooses highest threat", ai.decide_combat_action(attacker, options).target == options[3])
	personality.difficulty_tier = 1
	var targets_seen: Dictionary = {}
	for unused: int in range(80):
		targets_seen[options.find(ai.decide_combat_action(attacker, options).target)] = true
	check("Common combat samples top three with features off", targets_seen.size() == 3 and not targets_seen.has(0))
	for grade: String in ["COMMON", "ODD", "RARE", "EXOTIC", "TOURNAMENT"]:
		var deck := DeckDefinition.new()
		deck.deck_name = grade + " - Fixture"
		check(grade + " deck difficulty", AIPersonality.tier_for_deck(deck) == {"COMMON": 1, "ODD": 2, "RARE": 3, "EXOTIC": 4, "TOURNAMENT": 4}[grade])
