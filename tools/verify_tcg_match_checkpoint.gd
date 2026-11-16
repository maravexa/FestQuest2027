extends Node
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
var failures := 0

func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _ready() -> void:
	var root := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		push_error("Disposable profile required")
		AudioMgr.request_quit(1)
		return
	run.call_deferred()

func fixture() -> TCGMatchManager:
	var deck := DeckDefinition.new()
	for i in 30: deck.card_ids.append(&"tf_scraphopper" if i % 2 == 0 else &"il_royal_guard")
	var manager := TCGMatchManager.new()
	manager.setup_match(deck, deck, AIPersonality.new(), [], false, 314159)
	manager.player_goes_first = true
	manager.start_match()
	manager.board_state.match_rng.seed = 9223372036854775000
	manager.board_state.match_rng.state = -9223372036854775000
	manager.ai_controller.rng.seed = -9223372036854774000
	manager.ai_controller.rng.state = 9223372036854774000
	# Preserve identities outside ordinary zones and nested bool/int dictionary keys.
	var attacker := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"tf_scraphopper"), true)
	var target := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"il_royal_guard"), false)
	manager.board_state.place_creature(attacker, Constants.BoardRow.FRONT, 2, true)
	manager.board_state.place_creature(target, Constants.BoardRow.FRONT, 2, false)
	attacker.creature_state = Constants.CreatureState.AWAKE
	target.creature_state = Constants.CreatureState.AWAKE
	attacker.prepare_for_combat()
	target.prepare_for_combat()
	target.dodge_buff_active = true
	target.dodge_buff_chance = 0.5
	target.dodge_buff_turns = 2
	attacker.temp_keywords[&"BURN_ON_HIT"] = -1
	attacker.mesmerized_by = target
	attacker.overheal = 3
	attacker.apply_buff("attack", 2, 3, "Fixture", "special")
	for definition: CardDefinition in CardDatabase.get_all_cards():
		if definition.card_class == Constants.CardClass.GEAR and definition.subclass.to_lower() == "weapon":
			var gear := TCGCardInstance.create_from_definition(definition, true)
			manager.board_state.bind_card(gear)
			attacker.equipped_weapon = gear
			attacker.disable_gear_choice = gear
			break
	manager.board_state.add_board_aura(true, true, "Fixture", [{"stat": "defense", "amount": 2}], 3, "all", true)
	manager.board_state.reveal_enemy_deck_top(true)
	manager.ai_controller.opponent_estimator.record_play(attacker)
	manager.additional_draws_pending = {true: 2, false: 1}
	manager.pending_sp_penalty = {true: 1, false: 2}
	manager.board_state.element_attack_bonus[true][Constants.ElementType.FIRE] = 4
	manager.ai_controller.personality.is_split_personality = true
	manager.ai_controller.personality.secondary_mode = Constants.AIPersonalityMode.CONTROL
	manager.ai_controller.personality.flip_trigger = BoardCondition.new()
	manager.ai_controller.personality.flip_trigger.condition_type = &"hp_below"
	manager.ai_controller.personality.flip_trigger.threshold = 1000.0
	manager.active_spawn_points = 12
	manager.board_state.refresh_all_auras()
	return manager

func comparable(state: Dictionary) -> String:
	var copy := state.duplicate(true)
	for event: Array in copy.events: event[Codec.EVENT_TIME_INDEX] = "0"
	return JSON.stringify(copy)

func next_actions(manager: TCGMatchManager) -> Dictionary:
	# Full hand rejection is deterministic, then consume RNG in real combat.
	manager.request_purchase_draw()
	var attacker: TCGCardInstance = manager.board_state.player_front_row[2]
	var target: TCGCardInstance = manager.board_state.opponent_front_row[2]
	attacker.mesmerized_by = null
	manager.request_stance(true, attacker, Constants.Stance.ATTACK)
	var revision := manager._state_revision
	var rng := manager.board_state.match_rng.state
	manager.request_attack(attacker, Constants.Stance.ATTACK, target)
	check("next action commits real combat", manager._state_revision > revision)
	check("next combat consumes authoritative random stream", manager.board_state.match_rng.state != rng)
	var turn := manager.current_turn
	manager.request_end_play_phase()
	check("full opponent turn returns to human play", manager.is_player_turn and manager.current_turn > turn)
	return Codec.new().snapshot(manager)

func run() -> void:
	var path := OS.get_environment("TCG_CHECKPOINT_FIXTURE")
	if path.is_empty(): path = "user://tcg-checkpoint-fixture.json"
	if "--checkpoint-read" in OS.get_cmdline_user_args():
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		check("restart fixture parses", data is Dictionary)
		if data is Dictionary:
			var result: Dictionary = Codec.new().restore(data.state)
			check("new process restores authoritative match", result.ok)
			if not result.ok: print("RESTORE REJECTION: ", result.error)
			if result.ok:
				var next := next_actions(result.manager)
				check("new process next action matches original", next.ok and comparable(next.state) == data.expected)
				result.manager.free()
		finish()
		return
	check_schema_coverage()
	test_timed_and_terminal()
	var original := fixture()
	var codec := Codec.new()
	var started := Time.get_ticks_usec()
	var result: Dictionary = codec.snapshot(original)
	print("CHECKPOINT COLD SNAPSHOT USEC: ", Time.get_ticks_usec() - started)
	check("full hidden-state snapshot succeeds", result.ok)
	if not result.ok:
		print(result)
		original.free()
		finish()
		return
	var serialized := JSON.stringify(result.state)
	print("CHECKPOINT PAYLOAD BYTES: ", serialized.to_utf8_buffer().size())
	var decoded: Dictionary = JSON.parse_string(serialized)
	started = Time.get_ticks_usec()
	var restored: Dictionary = Codec.new().restore(decoded)
	print("CHECKPOINT RESTORE USEC: ", Time.get_ticks_usec() - started)
	check("JSON roundtrip restores detached manager", restored.ok)
	if not restored.ok:
		print(restored)
		original.free()
		finish()
		return
	started = Time.get_ticks_usec()
	for repeat in 5: Codec.new().snapshot(original)
	print("CHECKPOINT WARM SNAPSHOT MEAN USEC: ", (Time.get_ticks_usec() - started) / 5)
	var resumed: TCGMatchManager = restored.manager
	var roundtrip: Dictionary = Codec.new().snapshot(resumed)
	check("all schema fields survive exact roundtrip", roundtrip.ok and comparable(roundtrip.state) == comparable(result.state))
	check("64-bit match RNG survives JSON", resumed.board_state.match_rng.seed == original.board_state.match_rng.seed and resumed.board_state.match_rng.state == original.board_state.match_rng.state)
	check("independent AI RNG survives JSON", resumed.ai_controller.rng.seed == original.ai_controller.rng.seed and resumed.ai_controller.rng.state == original.ai_controller.rng.state)
	check("equipped and selected gear share identity", resumed.board_state.player_front_row[2].equipped_weapon != null and resumed.board_state.player_front_row[2].disable_gear_choice == resumed.board_state.player_front_row[2].equipped_weapon)
	check("private deck reveal preserves identity", resumed.board_state.get_revealed_enemy_deck_top(true) == resumed.board_state.opponent_deck.back())
	check("mesmerize and observer preserve card identity", resumed.board_state.player_front_row[2].mesmerized_by == resumed.board_state.opponent_front_row[2] and resumed.ai_controller.opponent_estimator.observed_cards[0] == resumed.board_state.player_front_row[2])
	var expected := next_actions(original)
	var actual := next_actions(resumed)
	check("deterministic next action and RNG match", expected.ok and actual.ok and comparable(expected.state) == comparable(actual.state))
	if not path.is_empty():
		var file := FileAccess.open(path, FileAccess.WRITE)
		check("disk checkpoint opens", file != null)
		if file != null:
			file.store_string(JSON.stringify({"state": result.state, "expected": comparable(expected.state)}))
			file.close()
	for corruption: String in ["version", "rng", "reference", "type", "duplicate", "definition", "missing", "rules_source"]:
		var broken := decoded.duplicate(true)
		match corruption:
			"version": broken.version = 99
			"rules_source": broken.rules_identity = "changed implementation"
			"rng": broken.rng.state = "9223372036854775808"
			"reference": broken.board.player_hand.a[0] = {"r": 999999}
			"type": broken.manager.active_spawn_points = "bad"
			"duplicate": broken.board.player_hand.a[1] = broken.board.player_hand.a[0]
			"definition": broken.cards[0].fingerprint = "changed"
			"missing": broken.cards[0].fields.erase("overheal")
		var rejected: Dictionary = Codec.new().restore(broken)
		check("rejects " + corruption + " without returning partial match", not rejected.ok and not rejected.has("manager"))
		if rejected.get("ok", false): rejected.manager.free()
	check("rejected restore leaves live match intact", comparable(Codec.new().snapshot(original).state) == comparable(expected.state))
	original.remote_opponent = true
	check("rejects LAN checkpoint", not Codec.new().snapshot(original).ok)
	original.remote_opponent = false
	original.is_player_turn = false
	check("rejects opponent coroutine checkpoint", not Codec.new().snapshot(original).ok)
	original.free()
	resumed.free()
	finish()

func finish() -> void:
	print("TCG MATCH CHECKPOINT: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func check_schema_coverage() -> void:
	# A new engine variable must be either saved or explicitly classified as unsupported/derived.
	var manager := TCGMatchManager.new()
	var specs := [
		[manager, Codec.MANAGER_FIELDS, ["ai_frame_budget_us", "_ai_budget_frame", "_ai_budget_started", "_match_generation", "_recovery_pending_command", "_recovery_command_depth", "_direct_volley_active", "board_state", "rules", "ai_controller", "player_ai", "scripted_opponent_deck", "ai_max_spawns_per_turn", "action_gate", "_local_pause_owners", "remote_opponent", "remote_player_one", "awaiting_remote_play", "awaiting_remote_combat", "ai_turn_chunk_size", "stats", "event_recorder"]],
		[TCGBoardState.new(), Codec.BOARD_FIELDS, ["match_rng", "pending_sp_penalty", "_creatures_player", "_creatures_opponent", "_creatures_player_valid", "_creatures_opponent_valid"]],
		[TCGCardInstance.new(), Codec.CARD_FIELDS, ["definition", "match_rng"]],
		[TCGMatchStats.new(), Codec.STATS_FIELDS, []],
		[AIPersonality.new(), Codec.PERSONALITY_FIELDS, []],
		[CardAbility.new(), Codec.ABILITY_FIELDS, []],
		[BoardCondition.new(), Codec.CONDITION_FIELDS, []],
		[CombatEvent.new(), Codec.EVENT_FIELDS, []],
		[AIController.new(), ["personality", "board_state", "side", "current_mode", "turns_since_flip", "opponent_estimator", "rng", "features"], []],
	]
	for spec: Array in specs:
		var missing := []
		for property: Dictionary in spec[0].get_script().get_script_property_list():
			if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and property.name not in spec[1] and property.name not in spec[2]: missing.append(property.name)
		check("schema covers " + spec[0].get_script().resource_path.get_file(), missing.is_empty())
		if not missing.is_empty(): print("UNCLASSIFIED CHECKPOINT FIELDS: ", missing)
	manager.free()

func test_timed_and_terminal() -> void:
	var original := fixture()
	original.turn_time_limit = 30.0
	original._turn_time_left = 1.25
	original._turn_timing_active = true
	var captured := Codec.new().snapshot(original)
	check("timed local human checkpoint accepted", captured.ok)
	if not captured.ok:
		print(captured)
		original.free()
		return
	var loaded := Codec.new().restore(JSON.parse_string(JSON.stringify(captured.state)))
	check("timed checkpoint restored", loaded.ok)
	if not loaded.ok:
		print(loaded)
		original.free()
		return
	var resumed: TCGMatchManager = loaded.manager
	check("remaining clock and enabled state preserved", resumed.turn_time_limit == 30.0 and resumed._turn_time_left == 1.25 and resumed._turn_timing_active)
	original._process(0.75)
	resumed._process(0.75)
	check("elapsed time decrements equally after resume", original._turn_time_left == 0.5 and resumed._turn_time_left == 0.5)
	original._process(0.75)
	resumed._process(0.75)
	var advanced := Codec.new().snapshot(original)
	var advanced_restored := Codec.new().snapshot(resumed)
	check("timeout advances full turn with identical rules and RNG", advanced.ok and advanced_restored.ok and comparable(advanced.state) == comparable(advanced_restored.state))
	for losing_side: bool in [true, false]:
		var terminal := fixture()
		terminal.turn_time_limit = 30.0
		terminal._turn_time_left = 8.5
		terminal._turn_timing_active = true
		terminal.concede(losing_side)
		check("ordinary snapshot refuses terminal state", not Codec.new().snapshot(terminal).ok)
		var result := Codec.new().snapshot_terminal(terminal)
		check("explicit terminal checkpoint accepted", result.ok)
		if result.ok:
			var restored := Codec.new().restore(JSON.parse_string(JSON.stringify(result.state)))
			check("terminal outcome restores without simulation", restored.ok and restored.terminal)
			if restored.ok:
				var outcome: TCGMatchManager = restored.manager
				check("terminal state statistics and cause are exact", outcome.match_state == terminal.match_state and outcome.get_match_stats() == terminal.get_match_stats() and outcome.last_end_cause == "forfeit")
				var frozen := Codec.new().snapshot_terminal(outcome)
				outcome._process(1000.0)
				check("restored terminal clock cannot advance", comparable(Codec.new().snapshot_terminal(outcome).state) == comparable(frozen.state))
				outcome.free()
			var corrupt: Dictionary = result.state.duplicate(true)
			corrupt.board._defeated_side = {"i": str(int(not losing_side))}
			check("terminal restore rejects contradictory defeated side", not Codec.new().restore(corrupt).ok)
		terminal.free()
	var bad_clock: Dictionary = captured.state.duplicate(true)
	bad_clock.manager._turn_time_left = {"f": -1.0}
	check("negative remaining clock rejected", not Codec.new().restore(bad_clock).ok)
	original.free()
	resumed.free()
