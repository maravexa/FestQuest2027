extends Node
## Real storage and process boundary proof for journal-v2 float/RNG fidelity.
const Journal = preload("res://icons_tcg/scripts/persistence/tcg_command_journal.gd")
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
const Coordinator = preload("res://icons_tcg/scripts/persistence/tcg_session_coordinator.gd")
const Store = preload("res://shared/persistence/active_session_store.gd")
const Writer = preload("res://shared/persistence/async_session_writer.gd")
const Factory = preload("res://tools/verify_tcg_match_checkpoint.gd")
const EXACT_CLOCK := 19.123456789012345
const PROFILE := "journal-precision"
const DIRECTORY := "user://journal-precision"
var failures := 0
var captured := {}

func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _ready() -> void:
	var root := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()

func next_state(manager: TCGMatchManager) -> Dictionary:
	manager._process(50.0)
	var next := Codec.new().snapshot(manager)
	check("timeout completes deterministic AI continuation", next.ok and manager.is_player_turn)
	return next

func run() -> void:
	var first := {"value": {"f": 1.234567890123451}}
	var second := {"value": {"f": 1.234567890123454}}
	check("fixture floats collapse under legacy JSON precision", first != second and JSON.stringify(first) == JSON.stringify(second))
	check("journal v2 distinguishes low float bits", Journal.VERSION == 2 and Journal.state_digest(first) != Journal.state_digest(second))
	var store := Store.new(PROFILE, DIRECTORY, "icons_tcg")
	if "--precision-read" in OS.get_cmdline_user_args():
		var loaded: Dictionary = store.load_session()
		check("fresh process reads real committed session", loaded.error == OK and loaded.found)
		if loaded.error != OK or not loaded.found:
			finish()
			return
		var restored: Dictionary = Coordinator.restore_payload(loaded.session.payload)
		check("fresh process verifies persisted v2 timed journal", restored.get("ok", false))
		if not restored.get("ok", false):
			print("RESTORE REJECTION ", restored.get("error", ""))
			finish()
			return
		var manager: TCGMatchManager = restored.manager
		var context: Dictionary = loaded.session.context
		check("exact nontrivial clock survives storage and replay", manager._turn_time_left == EXACT_CLOCK and manager._turn_timing_active and context.clock == EXACT_CLOCK)
		check("signed 64-bit RNG state survives storage and replay", str(manager.board_state.match_rng.state) == context.match_rng and str(manager.ai_controller.rng.state) == context.ai_rng and int(context.match_rng) < 0 and int(context.ai_rng) > 0)
		var next := next_state(manager)
		check("fresh process next random continuation matches original", next.ok and Journal.state_digest(next.state) == context.expected)
		manager.free()
		var legacy: Dictionary = loaded.session.payload.duplicate(true)
		legacy.journal.version = 1
		var legacy_store := Store.new(PROFILE, DIRECTORY, "legacy")
		var committed: Dictionary = legacy_store.commit("legacy-session", legacy, {}, 0)
		check("legacy fixture stored without reinterpretation", committed.error == OK)
		var file := DIRECTORY.path_join("active_sessions/legacy.1.json")
		var bytes := FileAccess.get_file_as_bytes(file)
		var old: Dictionary = legacy_store.load_session()
		var refused: Dictionary = Coordinator.restore_payload(old.session.payload)
		check("journal v1 explicitly rejected", not refused.get("ok", false))
		if refused.get("ok", false): refused.manager.free()
		check("legacy rejection preserves raw record and current v2 session", FileAccess.get_file_as_bytes(file) == bytes and store.load_session().session == loaded.session)
	else:
		var factory := Factory.new()
		var manager: TCGMatchManager = factory.fixture()
		factory.free()
		manager.board_state.player_front_row[2].mesmerized_by = null
		# Fixture construction itself consumes randomness; pin signed states afterward.
		manager.board_state.match_rng.state = -9223372036854775000
		manager.ai_controller.rng.state = 9223372036854774000
		manager.turn_time_limit = 30.0
		manager._turn_time_left = 20.0
		manager._turn_timing_active = true
		var journal := Journal.new()
		var begun: Dictionary = journal.begin(manager)
		check("timed exact-state journal begins", begun.ok)
		if not begun.ok:
			manager.free()
			journal.close()
			finish()
			return
		manager.recovery_command_completed.connect(func(command: Dictionary) -> void:
			captured = journal.capture_completed(command, manager)
		)
		manager._turn_time_left = EXACT_CLOCK
		manager.request_stance(true, manager.board_state.player_front_row[2], Constants.Stance.ATTACK)
		check("accepted timed command verifies", captured.get("ok", false))
		if not captured.get("ok", false): print(captured)
		var payload: Dictionary = journal.export_journal().payload
		check("one exact clock command is present", payload.entries.size() == 1 and payload.entries[0].command.clock_after.remaining == EXACT_CLOCK)
		var context := {"clock": EXACT_CLOCK, "match_rng": str(manager.board_state.match_rng.state), "ai_rng": str(manager.ai_controller.rng.state)}
		# Disconnect capture so the expected continuation cannot alter the frozen tape.
		manager.recovery_command_completed.disconnect(manager.recovery_command_completed.get_connections()[0].callable)
		var next := next_state(manager)
		if not next.ok:
			manager.free()
			journal.close()
			finish()
			return
		context.expected = Journal.state_digest(next.state)
		var writer := Writer.new(PROFILE, DIRECTORY, "icons_tcg")
		check("detached async storage accepts exact journal", writer.submit("precision-session", {"recovery_kind": "command_journal", "version": 1, "journal": payload}, context, 0) == OK)
		while not writer.is_ready(): await get_tree().process_frame
		var written: Dictionary = writer.finish()
		check("real async store commits before process exit", written.get("error") == OK and store.load_session().found)
		writer.close()
		manager.free()
		journal.close()
	finish()

func finish() -> void:
	print("TCG JOURNAL PRECISION: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
