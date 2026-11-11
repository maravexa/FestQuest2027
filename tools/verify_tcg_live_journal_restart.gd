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
	var timed := "--timed" in OS.get_cmdline_user_args()
	if not recovering:
		ProfileMgr.create_profile("Live command recovery", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
		var deck := DeckDefinition.new()
		deck.deck_name = "Journal fixture"
		for i in 30: deck.card_ids.append(&"tf_scraphopper")
		var fixture := FixtureBattle.new()
		add_child(fixture)
		fixture.match_manager = TCGMatchManager.new()
		fixture.add_child(fixture.match_manager)
		fixture.match_manager.setup_match(deck, deck, AIPersonality.new(), [], false, 123456)
		fixture.match_manager.player_goes_first = true
		fixture.match_manager.start_match()
		fixture.match_manager.active_spawn_points = 12
		if timed:
			fixture.match_manager.turn_time_limit = 600.0
			fixture.match_manager._turn_time_left = 599.1234567890123
			fixture.match_manager._turn_timing_active = true
		var actor := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"tf_scraphopper"), true)
		fixture.match_manager.board_state.place_creature(actor, Constants.BoardRow.FRONT, 2, true)
		actor.creature_state = Constants.CreatureState.AWAKE
		actor.stance = Constants.Stance.ATTACK
		actor.prepare_for_combat()
		var coordinator := Coordinator.new()
		coordinator.use_command_journal=true
		coordinator.attach(fixture, {"mode": "quickplay", "player_deck": Coordinator.deck_data(deck), "opponent_deck": Coordinator.deck_data(deck), "player_guild": 0, "opponent_guild": 1, "season_filter": []})
		check("initial checkpoint commits", coordinator.checkpoint())
		fixture.free()
	var menu: TCGMainController = load("res://icons_tcg/scenes/tcg_main.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	menu._resume_saved_match()
	await get_tree().process_frame
	await get_tree().process_frame
	var battle: CardBattleController = menu._battle_instance
	if battle!=null:battle.recovery_session.use_command_journal=true
	check("real menu restores detached recovery", battle != null and battle._opening_presentation == null)
	if battle == null:
		AudioMgr.request_quit(1)
		return
	if not recovering:
		battle._close_pause_overlay()
		battle._on_hand_card_clicked(0)
		battle._on_board_slot_clicked(0, true, true)
		print("JOURNAL SPAWN prepare/capture ms: ", battle.recovery_session.last_journal_prepare_usec / 1000.0, "/", battle.recovery_session.last_journal_capture_usec / 1000.0)
		check("actual UI spawn commits", battle.match_manager.board_state.player_front_row[0] != null)
		if timed: await get_tree().process_frame # real elapsed clock must force a safe segment boundary
		battle.purchase_draw_from_hand()
		if timed: await get_tree().process_frame
		var actor: TCGCardInstance = battle.match_manager.board_state.player_front_row[2]
		battle._attack_toggles = {actor: true}
		await battle._resolve_sequential_attacks()
		print("JOURNAL VOLLEY prepare/capture ms: ", battle.recovery_session.last_journal_prepare_usec / 1000.0, "/", battle.recovery_session.last_journal_capture_usec / 1000.0)
		check("actual UI volley lands", battle.match_manager.board_state.opponent_hp < Constants.PLAYER_MAX_HP)
		if timed: battle._set_local_pause(true) # lifecycle barrier freezes the exact persisted clock
		var flush_started := Time.get_ticks_usec()
		var saved: bool = battle.recovery_session.checkpoint()
		print("JOURNAL BARRIER STAGES US: ", JSON.stringify(battle.recovery_session.last_checkpoint_timings_us))
		print("JOURNAL FLUSH capture/total ms: ", battle.recovery_session.last_checkpoint_capture_usec / 1000.0, "/", (Time.get_ticks_usec() - flush_started) / 1000.0)
		check("completed action payload commits", saved)
		var record := Coordinator.read_current()
		if record.session.payload.get("recovery_kind") != "command_journal": print("JOURNAL FALLBACK: ", battle.recovery_session.journal_fallback_reason)
		check("production saves verified command journal", record.session.payload.get("recovery_kind") == "command_journal")
		if record.session.payload.get("recovery_kind") == "command_journal":
			var entries: Array = record.session.payload.journal.entries
			if timed:
				check("elapsed clock safely rebases verified timed segment", entries.size() >= 1 and entries.size() <= 3 and entries.back().command.type == "direct_volley")
			else:
				check("spawn draw and volley have command entries", entries.size() == 3 and entries[0].command.type == "spawn" and entries[1].command.type == "paid_draw" and entries[2].command.type == "direct_volley")
		var snapshot := Codec.new().snapshot(battle.match_manager)
		ProfileJSON.write("user://live_journal_fixture.json", {"expected": Journal.state_digest(snapshot.state), "balance": CurrencyMgr.get_currency("doubloons"), "hp": battle.match_manager.board_state.opponent_hp})
	else:
		var metadata: Dictionary = ProfileJSON.read("user://live_journal_fixture.json").data
		check("restarted UI has exact replayed state", Journal.state_digest(Codec.new().snapshot(battle.match_manager).state) == metadata.expected)
		check("replay has no payout or duplicate direct damage", CurrencyMgr.get_currency("doubloons") == int(metadata.balance) and battle.match_manager.board_state.opponent_hp == int(metadata.hp))
		var damaged: Dictionary = Coordinator.read_current().session.payload.duplicate(true)
		if not damaged.has("journal"):
			check("legacy diagnostic retains a journal before corruption test",false)
			menu.queue_free();await get_tree().process_frame;AudioMgr.request_quit(1);return
		damaged.journal.entries[0].digest = "wrong"
		check("corrupted command tape fails before publication", not Coordinator.restore_payload(damaged).get("ok", false))
		battle.match_manager.active_spawn_points += 1 # unknown external change must not enter the tape
		check("unmapped state uses authoritative snapshot fallback", battle.recovery_session.checkpoint() and not Coordinator.read_current().session.payload.has("recovery_kind"))
		battle._close_pause_overlay()
		battle._on_hand_card_clicked(0)
		battle._on_board_slot_clicked(1, true, true)
		check("following supported action starts new verified segment", battle.recovery_session.checkpoint() and Coordinator.read_current().session.payload.get("recovery_kind") == "command_journal")
	menu.queue_free()
	await get_tree().process_frame
	print("TCG LIVE JOURNAL RESTART: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
