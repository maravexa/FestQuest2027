## Production-path examples for docs/games/icons-tcg/verification.md.
## Run through tools/run_tcg_contract_checks.py for isolated profiles and fail-closed logs.
extends Node

const SEED: int = 271828
const SECTIONS: Array[String] = ["economy", "upkeep", "termination", "remote", "snapshots", "preview"]
var failures: int = 0
var completed: Array[String] = []

func check(label: String, condition: bool) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures += 1

func _ready() -> void:
	await get_tree().process_frame
	var isolated_root: String = OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated_root.is_empty() or not OS.get_user_data_dir().begins_with(isolated_root + "/"):
		check("runner provides an isolated user data directory", false)
		get_tree().quit(1)
		return
	print("TCG CONTRACT CONFIG: seed=%d rules=default.tres mods_disabled=%s user_dir=%s" % [
		SEED, str(ModLoader.mods_disabled), OS.get_user_data_dir()])
	check("custom and bundled mods are disabled", ModLoader.mods_disabled)
	_test_economy()
	_test_upkeep()
	_test_termination()
	_test_remote()
	_test_snapshots()
	_test_preview()
	for section: String in SECTIONS:
		check("section completed: " + section, completed.has(section))
	print("TCG DOC CONTRACTS: %s (%d failures; %d/6 sections)" % [
		"PASS" if failures == 0 else "FAIL", failures, completed.size()])
	get_tree().quit(0 if failures == 0 else 1)

func _manager(custom: TCGMatchRules = null, remote_first: bool = true) -> TCGMatchManager:
	# Repeated authored cards keep fixtures simple; these decks do not assert deck-builder legality.
	var deck := DeckDefinition.new()
	for index: int in range(24):
		deck.card_ids.append(&"tf_scraphopper")
	var manager := TCGMatchManager.new()
	manager.setup_match(deck, deck, AIPersonality.new(), [], true, SEED, remote_first, custom)
	manager.player_goes_first = true
	return manager

func _body(side: bool, shield: int = 0) -> TCGCardInstance:
	var definition := CardDefinition.new()
	definition.id = &"doc_contract_fixture"
	definition.hp = 20
	definition.attack = 4
	definition.defense = shield
	definition.attack_ability = CardAbility.new()
	definition.attack_ability.attack_type = Constants.AttackType.RANGED
	definition.defense_ability = CardAbility.new()
	var card := TCGCardInstance.create_from_definition(definition, side)
	card.creature_state = Constants.CreatureState.AWAKE
	return card

func _test_economy() -> void:
	var manager := _manager()
	var phases: Array[int] = []
	manager.phase_changed.connect(func(phase: int) -> void: phases.append(phase))
	manager.start_match()
	check("E01 opening hand is seven; first turn does not draw an eighth",
		manager.board_state.player_hand.size() == 7 and manager.board_state.player_deck.size() == 17)
	check("E02 standard first-turn income is three", manager.active_spawn_points == 3)
	check("E03 full hand rejects paid draw without charging",
		not manager.apply_remote_purchase_draw() and manager.active_spawn_points == 3)
	manager.board_state.player_hand.clear()
	manager.apply_remote_end_play()
	check("E04 END banks unspent three for seat one", manager.spawn_point_banks[true] == 3)
	manager.apply_remote_end_play()
	check("E05 next owner turn draws one and adds three to its bank",
		manager.current_turn == 3 and manager.board_state.player_hand.size() == 1
		and manager.active_spawn_points == 6)
	for price: int in [1, 2, 3]:
		check("E06 paid draw price %d" % price, manager.current_paid_draw_cost() == price)
		check("E07 paid draw succeeds at price %d" % price, manager.apply_remote_purchase_draw())
	check("E08 purchases 1+2+3 spend six, add three cards",
		manager.active_spawn_points == 0 and manager.board_state.player_hand.size() == 4)
	check("E09 insufficient bank rejects next draw", not manager.apply_remote_purchase_draw())
	manager.apply_remote_end_play()
	check("E10 other seat has its independent bank plus income", manager.active_spawn_points == 6)
	manager.apply_remote_end_play()
	check("E11 next owner turn resets paid draw price to one",
		manager.current_paid_draw_cost() == 1 and manager.active_spawn_points == 3)
	check("E12 runtime phases cycle DRAW/PLAY/END without COMBAT",
		phases == [0, 1, 3, 0, 1, 3, 0, 1, 3, 0, 1, 3, 0, 1])
	manager.free()
	completed.append("economy")

func _test_upkeep() -> void:
	var manager := _manager()
	var attacking := _body(true, 5)
	var defending := _body(true, 5)
	attacking.stance = Constants.Stance.ATTACK
	defending.stance = Constants.Stance.DEFENSE
	attacking.current_shield = 0
	defending.current_shield = 0
	manager.board_state.place_creature(attacking, Constants.BoardRow.FRONT, 0, true)
	manager.board_state.place_creature(defending, Constants.BoardRow.FRONT, 1, true)
	var storm_defender := _body(true, 5)
	storm_defender.stance = Constants.Stance.DEFENSE
	storm_defender.definition.defense_ability.shield_modifier = 10
	storm_defender.current_shield = 0
	storm_defender.element_stacks[Constants.ElementType.STORM] = 2
	manager.board_state.place_creature(storm_defender, Constants.BoardRow.FRONT, 2, true)
	var storm_attacker := _body(true, 5)
	storm_attacker.stance = Constants.Stance.ATTACK
	storm_attacker.current_shield = 0
	storm_attacker.element_stacks[Constants.ElementType.STORM] = 2
	manager.board_state.place_creature(storm_attacker, Constants.BoardRow.FRONT, 3, true)
	var draining := _body(true, 1)
	draining.current_shield = 1
	draining.element_stacks[Constants.ElementType.STORM] = 4
	manager.board_state.place_creature(draining, Constants.BoardRow.FRONT, 4, true)
	var shredded := _body(true, 5)
	shredded.current_shield = 0
	shredded.element_stacks[Constants.ElementType.SHRED] = 5
	manager.board_state.place_creature(shredded, Constants.BoardRow.FRONT, 5, true)
	var zero_attacker := _body(true)
	zero_attacker.stance = Constants.Stance.ATTACK
	zero_attacker.add_overshield(3)
	zero_attacker.element_stacks[Constants.ElementType.STORM] = 1
	manager.board_state.place_creature(zero_attacker, Constants.BoardRow.FRONT, 6, true)
	var zero_defender := _body(true)
	zero_defender.stance = Constants.Stance.DEFENSE
	zero_defender.add_overshield(3)
	zero_defender.element_stacks[Constants.ElementType.STORM] = 2
	manager.board_state.place_creature(zero_defender, Constants.BoardRow.FRONT, 7, true)
	manager.start_match()
	check("U01 owner DRAW restores base shield in ATTACK", attacking.current_shield == 5)
	check("U02 doubled DEFENSE recharge caps at maximum five", defending.current_shield == 5)
	check("U07 DEF upkeep doubles its SHD stat before subtracting Storm", storm_defender.current_shield == 15)
	check("U08 ATK upkeep subtracts one recharge per Storm pip", storm_attacker.current_shield == 3)
	check("U09 negative upkeep drains shield without HP damage", draining.current_shield == 0 and draining.current_hp == 20)
	check("U10 SHRED ceiling still prevents upkeep recovery", shredded.current_shield == 0)
	check("U13 zero SHD ATK minimum offsets one Storm pip", zero_attacker.current_shield == 3)
	check("U14 zero SHD DEF minimum offsets two Storm pips", zero_defender.current_shield == 3)
	zero_attacker.element_stacks[Constants.ElementType.STORM] = 2
	manager.board_state.refresh_all_auras(true)
	check("U11 board preview uses doubled SHD stat and Storm", storm_defender.projected_upkeep_shield == 15)
	check("U12 rate tax does not block a reachable full shield", storm_defender.projected_upkeep_shield_blocked == 0)
	check("U15 zero SHD ATK preview uses one-point minimum", zero_attacker.projected_upkeep_shield == 2)
	check("U16 zero SHD DEF preview doubles the minimum", zero_defender.projected_upkeep_shield == 3)
	manager.apply_remote_end_play()
	manager.apply_remote_end_play()
	check("U03 incremental DEFENSE regeneration caps at maximum five", defending.current_shield == 5)
	manager.free()
	var custom := TCGMatchRules.from_dict({"spawn_points_per_turn": 6, "max_hand_size": 4,
		"opening_hand_size": 2, "draw_mode": 1, "cards_per_paid_draw": 3, "paid_draw_sp_cost": 2})
	manager = _manager(custom)
	manager.start_match()
	check("U04 custom opening hand and income reach real setup/turn",
		manager.board_state.player_hand.size() == 2 and manager.active_spawn_points == 6)
	check("U05 custom paid draw caps at hand limit and charges configured base",
		manager.apply_remote_purchase_draw() and manager.board_state.player_hand.size() == 4
		and manager.active_spawn_points == 4)
	manager.board_state.player_hand.clear()
	manager.apply_remote_end_play()
	manager.apply_remote_end_play()
	check("U06 custom refill reaches hand limit through owner DRAW",
		manager.board_state.player_hand.size() == 4 and manager.current_paid_draw_cost() == 2)
	manager.free()
	completed.append("upkeep")

func _test_termination() -> void:
	for side: bool in [true, false]:
		var manager := _manager()
		manager.start_match()
		var endings: Array[String] = []
		var details: Array[String] = []
		manager.match_ended.connect(func(result: String) -> void: endings.append(result))
		manager.match_ended_detailed.connect(func(result: String, cause: String) -> void: details.append(result + ":" + cause))
		var attacker := _body(side)
		manager.board_state.place_creature(attacker, Constants.BoardRow.FRONT, 0, side)
		attacker.prepare_for_combat()
		manager.is_player_turn = side
		manager.board_state.set_hp(not side, 4)
		var result: Dictionary = manager.apply_remote_direct_attack(attacker)
		var expected: String = "victory" if side else "defeat"
		check("T01 lethal face attack ends match for seat %s" % str(side), result.dead
			and manager.board_state.get_hp(not side) == 0 and manager.board_state.get_hp(side) > 0
			and manager.match_state == (TCGMatchManager.MatchState.VICTORY if side else TCGMatchManager.MatchState.DEFEAT)
			and manager.last_end_cause == "face_lethal")
		manager._check_hp_death()
		manager.concede(side)
		manager.referee_force_win(not side)
		check("T02 repeated terminal paths preserve winner and emit once for seat %s" % str(side),
			endings == [expected] and details == [expected + ":face_lethal"]
			and manager.board_state.get_hp(side) > 0 and manager.board_state.get_hp(not side) == 0)
		_check_terminal_snapshots(manager, not side)
		manager.free()

	# Keep the exhausted side's opening hand full: hand space must not stop the fatigue clock.
	for mode: int in [TCGMatchRules.DrawMode.FIXED_PER_TURN, TCGMatchRules.DrawMode.REFILL_TO_HAND_LIMIT]:
		for side: bool in [true, false]:
			var manager := _manager(TCGMatchRules.from_dict({"draw_mode": mode, "deckout_damage": 17}))
			manager.player_goes_first = not side
			manager.start_match()
			manager.board_state.get_deck(side).clear()
			manager.board_state.set_hp(side, 15)
			if side:
				manager.board_state.player_shield = 99
			else:
				manager.board_state.opponent_shield = 99
			var fatigue: Array[int] = []
			var endings: Array[String] = []
			manager.deckout_damage.connect(func(damaged_side: bool, amount: int) -> void:
				if damaged_side == side:
					fatigue.append(amount))
			manager.match_ended.connect(func(result: String) -> void: endings.append(result))
			for hp: int in [10, 5, 0]:
				manager.apply_remote_end_play()
				var shield: int = manager.board_state.player_shield if side else manager.board_state.opponent_shield
				check("T03 full-hand empty-deck DRAW bypasses shield: mode=%d side=%s HP=%d" % [mode, side, hp],
					manager.board_state.get_hp(side) == hp and shield == 99
					and manager.board_state.get_hand(side).size() == 7)
				if hp > 0:
					check("T04 fatigue continues until zero HP", manager.match_state == TCGMatchManager.MatchState.IN_PROGRESS)
					manager.apply_remote_end_play()
			manager._check_hp_death()
			var expected: String = "defeat" if side else "victory"
			check("T05 third failed draw ends once for exhausted seat %s" % str(side),
				fatigue == [5, 5, 5] and endings == [expected] and manager.last_end_cause == "deckout"
				and manager.board_state.get_hp(not side) > 0)
			manager.free()

	for first_loser: bool in [true, false]:
		var manager := _manager()
		manager.start_match()
		manager.board_state.set_hp(first_loser, 0)
		manager.board_state.set_hp(not first_loser, 0)
		manager._check_hp_death()
		check("T06 first zero HP decides ordered effects without a tie: loser=%s" % str(first_loser),
			manager.board_state.get_defeated_side() == (1 if first_loser else 0)
			and manager.board_state.get_hp(first_loser) == 0 and manager.board_state.get_hp(not first_loser) == 0
			and manager.match_state == (TCGMatchManager.MatchState.DEFEAT if first_loser else TCGMatchManager.MatchState.VICTORY))
		manager.free()

	for starts_player: bool in [true, false]:
		var legacy := TCGMatchRules.from_dict({"max_turns": 2, "deckout_damage": 17})
		var manager := _manager(TCGMatchRules.from_dict(legacy.to_dict()))
		# Automatic draws consume deck cards even with full hands. Keep enough cards to isolate
		# the unlimited-turn contract from exhaustion throughout this sixty-turn fixture.
		for index: int in range(60):
			manager.board_state.player_deck.append(_body(true))
			manager.board_state.opponent_deck.append(_body(false))
		manager.player_goes_first = starts_player
		manager.start_match()
		# Full hands and nonempty decks isolate turn count from fatigue and creature attacks.
		for turn: int in range(60):
			manager.apply_remote_end_play()
		check("T07 real turns continue beyond fifty despite serialized legacy limit: starts=%s" % str(starts_player),
			manager.current_turn == 61 and manager.match_state == TCGMatchManager.MatchState.IN_PROGRESS
			and manager.board_state.player_hp > 0 and manager.board_state.opponent_hp > 0
			and not manager.board_state.player_deck.is_empty() and not manager.board_state.opponent_deck.is_empty())
		manager.free()

	for starts_player: bool in [true, false]:
		var manager := _manager()
		manager.player_goes_first = starts_player
		manager.start_match()
		manager.board_state.player_deck.clear()
		manager.board_state.opponent_deck.clear()
		manager.board_state.player_hp = 10
		manager.board_state.opponent_hp = 10
		var endings: Array[String] = []
		manager.match_ended.connect(func(result: String) -> void: endings.append(result))
		for turn: int in range(3):
			manager.apply_remote_end_play()
		check("T08 both empty decks end at first lethal draw, without a tie: starts=%s" % str(starts_player),
			manager.board_state.get_hp(not starts_player) == 0 and manager.board_state.get_hp(starts_player) == 5
			and endings == ["victory" if starts_player else "defeat"])
		manager.free()
	for loser: bool in [true, false]:
		var manager := _manager()
		manager.start_match()
		var endings: Array[String] = []
		manager.match_ended.connect(func(result: String) -> void: endings.append(result))
		manager.concede(loser)
		manager.referee_force_win(loser)
		check("T10 concession sets losing HP to zero and later referee calls cannot flip it: loser=%s" % str(loser),
			manager.board_state.get_hp(loser) == 0 and manager.board_state.get_hp(not loser) > 0
			and endings == ["defeat" if loser else "victory"] and manager.last_end_cause == "forfeit")
		manager.free()
	completed.append("termination")


func _check_terminal_snapshots(manager: TCGMatchManager, loser_is_player: bool) -> void:
	var battle := CardBattleController.new()
	battle.match_manager = manager
	var view := MultiplayerBattleViewController.new()
	view.tournament_match = true
	view._seat_a_peer = 11
	view._seat_b_peer = 22
	view._host_battle = battle
	var seat_a: Dictionary = view._build_snapshot_for_peer(11)
	var seat_b: Dictionary = view._build_snapshot_for_peer(22)
	var spectator: Dictionary = view._build_snapshot_for_peer(33)
	check("T09 terminal snapshots preserve one zero-HP loser in each perspective: loser=%s" % str(loser_is_player),
		seat_a.you.hp == manager.board_state.player_hp and seat_a.them.hp == manager.board_state.opponent_hp
		and seat_b.you.hp == seat_a.them.hp and seat_b.them.hp == seat_a.you.hp
		and spectator.you.hp == seat_a.you.hp and spectator.them.hp == seat_a.them.hp
		and (seat_a.you.hp == 0 if loser_is_player else seat_a.them.hp == 0)
		and (seat_a.them.hp > 0 if loser_is_player else seat_a.you.hp > 0))
	view.free()
	battle.match_manager = null
	battle.free()


func _test_remote() -> void:
	var local := _manager(null, false)
	var remote := _manager()
	local.start_match()
	remote.start_match()
	local.board_state.player_hand.clear()
	remote.board_state.player_hand.clear()
	check("N01 local/remote paid draw share the same mutation and price",
		local.request_purchase_draw() and remote.apply_remote_purchase_draw()
		and local.active_spawn_points == 2 and remote.active_spawn_points == 2
		and local.board_state.player_hand.size() == 1 and remote.board_state.player_hand.size() == 1)
	check("N02 remote request cannot act for the local seat", not local.apply_remote_purchase_draw())
	remote.current_phase = Constants.TurnPhase.DRAW
	check("N03 remote spawn and draw reject non-PLAY phase",
		not remote.apply_remote_spawn(0, 0) and not remote.apply_remote_purchase_draw())
	remote.current_phase = Constants.TurnPhase.PLAY
	check("N04 remote spawn rejects an invalid hand index", not remote.apply_remote_spawn(99, 0))
	check("N05 remote spawn puts a minion on the authoritative front row",
		remote.apply_remote_spawn(0, 0) and remote.board_state.get_front_row(true)[0] != null)
	var enemy := _body(false)
	remote.board_state.place_creature(enemy, Constants.BoardRow.FRONT, 0, false)
	check("N06 remote stance refuses another seat's creature",
		not remote.apply_remote_stance(enemy, Constants.Stance.DEFENSE))
	remote.referee_end_phase()
	check("N07 referee End Phase advances to the other seat's PLAY",
		remote.current_turn == 2 and not remote.is_player_turn and remote.current_phase == Constants.TurnPhase.PLAY)
	# Empty the board so the clock test isolates turn advancement from automatic face attacks.
	remote.board_state.remove_from_board(enemy)
	remote.turn_time_limit = 1.0
	remote._turn_time_left = 0.5
	remote._turn_timing_active = true
	remote._process(0.6)
	check("N08 timeout advances the remote turn through END to PLAY",
		remote.current_turn == 3 and remote.is_player_turn and remote.current_phase == Constants.TurnPhase.PLAY)
	remote.referee_force_win(false)
	check("N09 referee declares seat-two winner through match termination",
		remote.match_state == TCGMatchManager.MatchState.DEFEAT and remote.last_end_cause == "referee"
		and remote.board_state.player_hp == 0 and remote.board_state.opponent_hp > 0)
	check("N10 finished match rejects remote mutation", not remote.apply_remote_spawn(0, 1))
	local.free()
	remote.free()
	completed.append("remote")

func _test_snapshots() -> void:
	var manager := _manager()
	manager.start_match()
	manager.board_state.player_hp = 81
	manager.board_state.opponent_hp = 62
	manager.paid_draws_this_turn = 2
	var battle := CardBattleController.new()
	battle.match_manager = manager
	var viewer := MultiplayerBattleViewController.new()
	viewer.tournament_match = true
	viewer._seat_a_peer = 11
	viewer._seat_b_peer = 22
	viewer._host_battle = battle
	var a: Dictionary = viewer._build_snapshot_for_peer(11)
	var b: Dictionary = viewer._build_snapshot_for_peer(22)
	var spectator: Dictionary = viewer._build_snapshot_for_peer(33)
	check("N11 seat A snapshot reveals only its hand", a.you.hand.size() == 7 and a.them.hand.is_empty())
	check("N12 seat B snapshot mirrors faces and reveals only its hand",
		b.you.hp == 62 and b.them.hp == 81 and b.you.hand.size() == 7 and b.them.hand.is_empty())
	check("N13 spectator snapshot conceals both hands but includes counts",
		spectator.you.hand.is_empty() and spectator.them.hand.is_empty()
		and spectator.you.hand_count == 7 and spectator.them.hand_count == 7 and not spectator.your_turn)
	check("N14 snapshots publish active seat and progressive paid draw price",
		a.your_turn and not b.your_turn and a.paid_draw_cost == 3 and b.paid_draw_cost == 3)
	viewer.free()
	battle.match_manager = null
	battle.free()
	manager.free()
	completed.append("snapshots")

func _test_preview() -> void:
	var manager := _manager()
	var attacker := _body(true)
	var target := _body(false, 2)
	manager.board_state.place_creature(attacker, Constants.BoardRow.FRONT, 0, true)
	manager.board_state.place_creature(target, Constants.BoardRow.FRONT, 0, false)
	var before: Dictionary = target.to_net_view(1).duplicate(true)
	seed(SEED)
	var expected_random: int = randi()
	seed(SEED)
	var preview: AttackPreview = manager.preview_attack(attacker, target)
	var repeated: AttackPreview = manager.preview_attack(attacker, target)
	check("P01 repeated preview does not consume global RNG", randi() == expected_random)
	check("P02 preview does not mutate target or attack allowance",
		target.to_net_view(1) == before and attacker.combat_turns_remaining == 0)
	check("P03 deterministic four damage is stable across previews", preview.damage == 4 and repeated.damage == 4)
	manager._resolve_attack(attacker, target)
	check("P04 production commit consumes two shield then two HP", target.current_shield == 0 and target.current_hp == 18)
	manager.free()
	completed.append("preview")
