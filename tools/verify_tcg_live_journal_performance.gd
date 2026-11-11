extends Node
const Coordinator = preload("res://icons_tcg/scripts/persistence/tcg_session_coordinator.gd")
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
const Journal = preload("res://icons_tcg/scripts/persistence/tcg_command_journal.gd")
const ProfileJSON = preload("res://shared/util/profile_json.gd")
class FixtureBattle:
	extends Node
	var match_manager: TCGMatchManager
	var _sandbox_engaged := false
var failures := 0
func check(label: String, value: bool) -> void:
	print(("PASS " if value else "FAIL ") + label)
	if not value: failures += 1
func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()
func run() -> void:
	Coordinator.legacy_journal_diagnostics=true
	var recovering := "--recover" in OS.get_cmdline_user_args()
	var autosave_only := "--autosave-only" in OS.get_cmdline_user_args()
	MiniGameSettings.set_video(&"tcg", &"animation_speed", 0) # persisted UI preference, not a manager-only override
	var stored_state: Dictionary = {}
	if recovering:
		var metadata: Dictionary = ProfileJSON.read("user://live_journal_performance.json").data
		var detached: Dictionary = Coordinator.restore_payload(Coordinator.read_current().session.payload)
		check("long segment replays before UI publication", detached.get("ok", false))
		if detached.get("ok", false):
			stored_state = Codec.new().snapshot(detached.manager).state
			check("detached long replay retains exact saved state", Journal.state_digest(stored_state) == metadata.expected)
			detached.manager.free()
	if not recovering:
		ProfileMgr.create_profile("Journal performance", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
		var deck := DeckDefinition.new()
		deck.deck_name = "Long journal fixture"
		for i in 30: deck.card_ids.append(&"tf_scraphopper")
		var fixture := FixtureBattle.new()
		add_child(fixture)
		fixture.match_manager = TCGMatchManager.new()
		fixture.add_child(fixture.match_manager)
		fixture.match_manager.setup_match(deck, deck, AIPersonality.new(), [], false, 9123456)
		fixture.match_manager.player_goes_first = true
		fixture.match_manager.start_match()
		fixture.match_manager.board_state.player_hp = 10000
		fixture.match_manager.board_state.player_max_hp = 10000
		fixture.match_manager.board_state.opponent_hp = 10000
		fixture.match_manager.board_state.opponent_max_hp = 10000
		var coordinator := Coordinator.new()
		coordinator.use_command_journal=true
		coordinator.attach(fixture, {"mode": "quickplay", "player_deck": Coordinator.deck_data(deck), "opponent_deck": Coordinator.deck_data(deck), "player_guild": 0, "opponent_guild": 1, "season_filter": []})
		check("long fixture checkpoint commits", coordinator.checkpoint())
		fixture.free()
	var menu: TCGMainController = load("res://icons_tcg/scenes/tcg_main.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	menu._resume_saved_match()
	await get_tree().process_frame
	await get_tree().process_frame
	var battle: CardBattleController = menu._battle_instance
	if battle!=null:battle.recovery_session.use_command_journal=true
	check("actual UI mounts long fixture", battle != null)
	if battle == null:
		AudioMgr.request_quit(1)
		return
	if not recovering:
		battle._close_pause_overlay()
		# Account for startup/paused-menu work separately from the first measured action.
		if autosave_only:
			for frame in 1200:
				if not battle.recovery_session._pending and not battle.recovery_session._queued_again and not battle.recovery_session._writer.has_work(): break
				await get_tree().process_frame
			check("startup autosave drains before measured actions", not battle.recovery_session._pending and not battle.recovery_session._queued_again and not battle.recovery_session._writer.has_work())
		var startup_autosave: Dictionary = battle.recovery_session.autosave_totals.duplicate()
		var action_ms: Array = []
		var prepare_ms: Array = []
		var verify_ms: Array = []
		var journal_prepare_stages_us: Array = []
		var journal_completed_stages_us: Array = []
		var flush_ms: Array = []
		var flush_capture_ms: Array = []
		var barrier_stages_us: Array = []
		var autosave_stages_us: Array = []
		var autosave_cumulative: Array = []
		var events_at_boundary := 0
		for index in 33:
			var counters_before: Dictionary = battle.recovery_session.autosave_totals.duplicate()
			var verifier_before := 0
			if index == 32 and is_instance_valid(battle.recovery_session._journal._verified): verifier_before = battle.recovery_session._journal._verified.get_instance_id()
			var started := Time.get_ticks_usec()
			battle._commit_end_turn()
			for frame in 240:
				if battle.match_manager.is_player_turn and battle.match_manager._waiting_for_player_combat and battle.match_manager._recovery_pending_command.is_empty(): break
				await get_tree().process_frame
			action_ms.append((Time.get_ticks_usec() - started) / 1000.0)
			prepare_ms.append(battle.recovery_session.last_journal_prepare_usec / 1000.0)
			verify_ms.append(battle.recovery_session.last_journal_capture_usec / 1000.0)
			journal_prepare_stages_us.append(battle.recovery_session.last_journal_prepare_timings_us.duplicate(true))
			journal_completed_stages_us.append(battle.recovery_session.last_journal_completed_timings_us.duplicate(true))
			started = Time.get_ticks_usec()
			var saved := false
			if autosave_only:
				for frame in 1200:
					if not battle.recovery_session._pending and not battle.recovery_session._queued_again and not battle.recovery_session._writer.has_work(): break
					await get_tree().process_frame
				saved = not battle.recovery_session._pending and not battle.recovery_session._queued_again and not battle.recovery_session._writer.has_work() and battle.recovery_session.last_autosave_timings_us.get("saved", false)
			else:
				saved = battle.recovery_session.checkpoint()
			flush_ms.append((Time.get_ticks_usec() - started) / 1000.0)
			flush_capture_ms.append(battle.recovery_session.last_checkpoint_capture_usec / 1000.0)
			barrier_stages_us.append({} if autosave_only else battle.recovery_session.last_checkpoint_timings_us.duplicate(true))
			autosave_stages_us.append(battle.recovery_session.last_autosave_timings_us.duplicate(true))
			var counters_delta: Dictionary = {}
			for key: String in counters_before:
				counters_delta[key] = int(battle.recovery_session.autosave_totals[key]) - int(counters_before[key])
			autosave_cumulative.append(counters_delta)
			if autosave_only:
				check("turn %d coalesces one durable autosave" % (index + 1), counters_delta.submitted == 1 and counters_delta.completed == 1 and counters_delta.noops == 0)
				check("turn %d schedules within one frame" % (index + 1), counters_delta.scheduling_frames == 1)
			check("completed UI turn %d saves" % (index + 1), saved)
			var record: Dictionary = Coordinator.read_current()
			var payload: Dictionary = record.get("session", {}).get("payload", {})
			if payload.get("recovery_kind") != "command_journal": print("LONG FALLBACK: ", battle.recovery_session.journal_fallback_reason)
			check("turn %d retains bounded command segment" % (index + 1), payload.get("recovery_kind") == "command_journal" and payload.journal.entries.size() == (index % Coordinator.JOURNAL_SEGMENT_LIMIT) + 1)
			if index == 32:
				check("matching 32-command boundary reuses verified manager", verifier_before != 0 and battle.recovery_session._journal._verified.get_instance_id() == verifier_before)
			if index == 31:
				events_at_boundary = Codec.new().snapshot(battle.match_manager).state.events.size()
			await get_tree().process_frame
		var state: Dictionary = Codec.new().snapshot(battle.match_manager).state
		var evidence := {"autosave_only": autosave_only, "expected": Journal.state_digest(state), "balance": CurrencyMgr.get_currency("doubloons"), "turn": battle.match_manager.current_turn, "events32": events_at_boundary, "events33": state.events.size(), "action_ms": action_ms, "prepare_ms": prepare_ms, "verify_ms": verify_ms, "flush_ms": flush_ms, "flush_capture_ms": flush_capture_ms, "barrier_stages_us": barrier_stages_us, "autosave_stages_us": autosave_stages_us, "autosave_cumulative": autosave_cumulative, "startup_autosave": startup_autosave, "journal_prepare_stages_us": journal_prepare_stages_us, "journal_completed_stages_us": journal_completed_stages_us}
		check("performance and restart evidence saved", ProfileJSON.write("user://live_journal_performance.json", evidence) == OK)
		print("LIVE JOURNAL PERFORMANCE: ", JSON.stringify(evidence))
	else:
		var evidence: Dictionary = ProfileJSON.read("user://live_journal_performance.json").data
		var mounted_state: Dictionary = Codec.new().snapshot(battle.match_manager).state
		if Journal.state_digest(mounted_state) != evidence.expected:
			for key: String in stored_state.get("manager", {}):
				if stored_state.manager[key] != mounted_state.manager[key]: print("MOUNTED FIELD DIFFERENCE: ", key, " saved=", stored_state.manager[key], " mounted=", mounted_state.manager[key])
		check("compacted segment restores exact state in new process", Journal.state_digest(mounted_state) == evidence.expected)
		check("compaction restores turn without progression", battle.match_manager.current_turn == int(evidence.turn) and CurrencyMgr.get_currency("doubloons") == int(evidence.balance))
	menu.queue_free()
	await get_tree().process_frame
	print("TCG LIVE JOURNAL PERFORMANCE: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
