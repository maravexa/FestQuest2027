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
