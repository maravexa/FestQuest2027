extends Node

var failures := 0

func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		failures += 1

func card(id: StringName, side: bool) -> TCGCardInstance:
	return TCGCardInstance.create_from_definition(CardDatabase.get_card(id), side)

func game(side: bool, attacker_id: StringName, grave_id: StringName) -> Dictionary:
	var deck := DeckDefinition.new()
	for index: int in range(24):
		deck.card_ids.append(&"tf_scraphopper")
	var mm := TCGMatchManager.new()
	mm.setup_match(deck, deck, AIPersonality.new(), [], true, 923, false)
	mm.remote_player_one = true
	mm.match_state = TCGMatchManager.MatchState.IN_PROGRESS
	mm.current_phase = Constants.TurnPhase.PLAY
	mm.awaiting_remote_play = true
	mm._waiting_for_player_combat = true
	mm.active_spawn_points = 3
	mm.is_player_turn = side
	var attacker := card(attacker_id, side)
	var row := Constants.BoardRow.BACK if attacker.definition.card_class == Constants.CardClass.ICON else Constants.BoardRow.FRONT
	mm.board_state.place_creature(attacker, row, 0, side)
	attacker.creature_state = Constants.CreatureState.AWAKE
	attacker.prepare_for_combat()
	var chosen := card(grave_id, not side)
	mm.board_state.get_graveyard(not side).append(chosen)
	attacker.net_id = 101
	chosen.net_id = 202
	var battle := CardBattleController.new()
	battle.match_manager = mm
	var dispatch := MultiplayerBattleViewController.new()
	dispatch.tournament_match = true
	dispatch._seat_a_peer = 11
	dispatch._seat_b_peer = 22
	dispatch._host_battle = battle
	dispatch._net_by_id = {101: attacker, 202: chosen}
	return {"mm": mm, "attacker": attacker, "chosen": chosen, "battle": battle, "dispatch": dispatch}

func packet(kind: String, source: bool) -> Dictionary:
	return {"type": kind, "attacker_inst": 101, "stance": int(Constants.Stance.ATTACK),
		"source_is_player": source, "grave_inst": 202}

func unchanged(mm: TCGMatchManager, chosen: TCGCardInstance, source: bool, rng_state: int) -> bool:
	return mm._state_revision == 0 and mm.board_state.match_rng.state == rng_state \
		and mm.board_state.get_graveyard(source).has(chosen)

func cleanup(fixture: Dictionary) -> void:
	(fixture.mm as TCGMatchManager).free()
	(fixture.battle as CardBattleController).free()
	(fixture.dispatch as MultiplayerBattleViewController).free()

func _ready() -> void:
	for side: bool in [true, false]:
		var sent: Array[Dictionary] = []
		var guest := CardBattleController.new()
		guest.is_viewer = true
		guest.viewer_authoritative_side_is_player = side
		guest._v_attacker_inst = 101
		guest._v_stance = Constants.Stance.DEFENSE
		guest.viewer_action_submitter = func(action: Dictionary) -> void: sent.append(action)
		guest._viewer = BattleViewerController.new(guest)
		guest._viewer.submit_graveyard_action("recycle_gear", true, 202)
		check("guest submitter sends stable IDs and absolute source for seat %s" % side,
			sent.size() == 1 and sent[0].attacker_inst == 101 and sent[0].grave_inst == 202 \
			and sent[0].source_is_player == side and sent[0].stance == int(Constants.Stance.DEFENSE))
		guest.free()
	var cancelled_sent: Array[Dictionary] = []
	var cancelled_guest := CardBattleController.new()
	cancelled_guest.is_viewer = true
	cancelled_guest.viewer_action_submitter = func(action: Dictionary) -> void: cancelled_sent.append(action)
	var menus := GraveyardMenusController.new(cancelled_guest)
	menus._conjure_bg_catcher = ColorRect.new()
	menus._conjure_bg_catcher.visible = true
	menus._graveyard_action_is_conjure = true
	menus.cancel_viewer_graveyard_action_on_snapshot()
	check("new snapshot closes pending guest action picker without sending",
		not menus._conjure_bg_catcher.visible and cancelled_sent.is_empty())
	menus._conjure_bg_catcher.free()
	cancelled_guest.free()
	for side: bool in [true, false]:
		var fixture := game(side, &"mg_conjurer_michael", &"il_legion_recruit")
		var mm: TCGMatchManager = fixture.mm
		(fixture.dispatch as MultiplayerBattleViewController)._on_remote_action(
			packet("conjure_minion", not side), 11 if side else 22)
		check("dispatcher conjures exact stable ID for seat %s" % side,
			mm.board_state.get_all_creatures(side).has(fixture.chosen) and mm._state_revision == 1)
		cleanup(fixture)

	var fixture := game(false, &"sl_pirate_corsair", &"il_imperial_armor")
	var mm: TCGMatchManager = fixture.mm
	(fixture.dispatch as MultiplayerBattleViewController)._on_remote_action(packet("recycle_gear", true), 22)
	check("dispatcher recycles exact stable ID for seat B",
		mm.board_state.opponent_hand.has(fixture.chosen) and mm._state_revision == 1)
	cleanup(fixture)

	for invalid: Dictionary in [
		{"type": "conjure_minion", "attacker_inst": 101, "stance": 0,
			"source_is_player": false},
		{"type": "conjure_minion", "attacker_inst": 101, "grave_inst": 999,
			"stance": 0, "source_is_player": false},
		{"type": "conjure_minion", "attacker_inst": 101, "grave_inst": 202,
			"stance": "0", "source_is_player": false},
	]:
		fixture = game(true, &"mg_conjurer_michael", &"il_legion_recruit")
		mm = fixture.mm
		var rng_state: int = mm.board_state.match_rng.state
		(fixture.dispatch as MultiplayerBattleViewController)._on_remote_action(invalid, 11)
		check("malformed/stale dispatcher packet leaves state and RNG unchanged",
			unchanged(mm, fixture.chosen, false, rng_state))
		cleanup(fixture)

	fixture = game(true, &"mg_conjurer_michael", &"il_legion_recruit")
	mm = fixture.mm
	var rng_state: int = mm.board_state.match_rng.state
	(fixture.dispatch as MultiplayerBattleViewController)._on_remote_action(packet("conjure_minion", false), 22)
	check("wrong seat/turn rejects without mutation", unchanged(mm, fixture.chosen, false, rng_state))
	mm.current_phase = Constants.TurnPhase.END
	(fixture.dispatch as MultiplayerBattleViewController)._on_remote_action(packet("conjure_minion", false), 11)
	check("wrong phase rejects without mutation", unchanged(mm, fixture.chosen, false, rng_state))
	cleanup(fixture)

	fixture = game(false, &"sl_pirate_corsair", &"il_imperial_armor")
	mm = fixture.mm
	var session := MultiplayerSession.new()
	session._peers[44] = {"role": MultiplayerSession.Role.PLAYER}
	(fixture.dispatch as MultiplayerBattleViewController).tournament_match = false
	(fixture.dispatch as MultiplayerBattleViewController).session = session
	(fixture.dispatch as MultiplayerBattleViewController)._on_remote_action(packet("recycle_gear", true), 44)
	check("ordinary non-tournament guest dispatch uses seat B", mm.board_state.opponent_hand.has(fixture.chosen))
	session.free()
	cleanup(fixture)

	print("TCG GRAVE ACTION TRANSPORT: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)
