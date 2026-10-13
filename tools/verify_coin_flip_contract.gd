extends Node
## Focused contract for the shared resolved-choice presenter and core TCG opening barrier.

var failures := 0


func check(label: String, condition: bool) -> void:
	print(("  ok   " if condition else "  FAIL ") + label)
	if not condition:
		failures += 1


func _ready() -> void:
	var deck: DeckDefinition = load("res://shared/data/decks/exotic/imperial_legion_legion_bulwark.tres")
	var foe: DeckDefinition = load("res://shared/data/decks/exotic/shadow_legion_dark_shadows.tres")
	var seed_value := 481516

	# Establish the engine-only result and RNG/event trace. The UI migration must not change them.
	var baseline := TCGMatchManager.new()
	add_child(baseline)
	baseline.setup_match(deck, foe, AIPersonality.new(), [], true, seed_value, true)
	var resolved_first: bool = baseline.player_goes_first
	baseline.start_match()
	var expected_rng: int = baseline.board_state.match_rng.state
	var expected_events: Array = baseline.get_combat_events().map(func(event: Dictionary) -> StringName:
		return StringName(str(event.get("kind", ""))))
	check("engine event prefix remains match_start, coin_flip, turn_start",
		expected_events.slice(0, 3) == [&"match_start", &"coin_flip", &"turn_start"])

	var battle: CardBattleController = load("res://icons_tcg/scenes/card_battle.tscn").instantiate()
	battle.opening_presentation_overrides = {
		"spin_duration": 0.08,
		"result_duration": 0.04,
		"flip_count": 2,
	}
	add_child(battle)
	battle.setup_match(deck, foe, AIPersonality.new(), [],
		Constants.GuildFaction.IMPERIAL_LEGION, Constants.GuildFaction.SHADOW_LEGION,
		"cyber", &"", true, seed_value, true)
	await get_tree().process_frame
	await get_tree().process_frame
	var manager := battle.match_manager
	check("core mounts the canonical opening presentation", battle._opening_presentation != null
		and battle._opening_presentation.face_textures.size() == 2)
	check("manager remains in SETUP while the toss is visible",
		manager.match_state == TCGMatchManager.MatchState.SETUP and manager.current_turn == 0)
	check("resolved face matches the engine result explicitly",
		battle._opening_presentation.result_index == (0 if resolved_first else 1))

	var end_phase := InputEventAction.new()
	end_phase.action = &"tcg_end_phase"
	end_phase.pressed = true
	battle._input(end_phase)
	check("hotkeys cannot advance the pre-start match", manager.current_turn == 0
		and manager.match_state == TCGMatchManager.MatchState.SETUP)

	var deadline := Time.get_ticks_msec() + 2000
	while manager.match_state == TCGMatchManager.MatchState.SETUP and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	check("turn one begins only after presentation release",
		manager.match_state == TCGMatchManager.MatchState.IN_PROGRESS and manager.current_turn == 1)
	check("presentation does not change the resolved opening", manager.player_goes_first == resolved_first)
	check("presentation does not perturb match RNG", manager.board_state.match_rng.state == expected_rng)
	var actual_events: Array = manager.get_combat_events().map(func(event: Dictionary) -> StringName:
		return StringName(str(event.get("kind", ""))))
	check("presentation preserves engine event ordering", actual_events.slice(0, 3) == expected_events.slice(0, 3))

	var gated: CardBattleController = load("res://icons_tcg/scenes/card_battle.tscn").instantiate()
	gated.defer_start_after_opening = true
	gated.opening_presentation_overrides = {
		"spin_duration": 0.0, "result_duration": 0.0, "flip_count": 0,
	}
	add_child(gated)
	gated.setup_match(deck, foe, AIPersonality.new(), [],
		Constants.GuildFaction.IMPERIAL_LEGION, Constants.GuildFaction.SHADOW_LEGION,
		"cyber", &"", true, seed_value + 1, true)
	await get_tree().process_frame
	await get_tree().process_frame
	check("external presentation barrier holds a completed local toss in SETUP",
		gated._opening_local_complete
		and gated.match_manager.match_state == TCGMatchManager.MatchState.SETUP)
	check("authoritative barrier release starts exactly turn one", gated.release_opening_start()
		and gated.match_manager.match_state == TCGMatchManager.MatchState.IN_PROGRESS
		and gated.match_manager.current_turn == 1)
	check("opening barrier cannot release twice", not gated.release_opening_start())
	var multiplayer_view := MultiplayerBattleViewController.new()
	multiplayer_view.tournament_match = true
	multiplayer_view._seat_a_peer = 10
	multiplayer_view._seat_b_peer = 20
	multiplayer_view._host_battle = gated
	var seat_a: Dictionary = multiplayer_view._build_snapshot_for_peer(10)
	var seat_b: Dictionary = multiplayer_view._build_snapshot_for_peer(20)
	var absolute_face := 0 if seat_a.opening_side == 1 else 1
	check("all LAN perspectives receive the same absolute coin face",
		seat_a.opening_result_index == absolute_face
		and seat_b.opening_result_index == absolute_face)
	check("LAN result copy may localize without changing face identity",
		seat_a.opening_result_text != seat_b.opening_result_text)
	multiplayer_view.free()

	print("COIN FLIP CONTRACT: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
