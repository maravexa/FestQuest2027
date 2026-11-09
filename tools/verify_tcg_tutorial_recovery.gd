extends Node
const Coordinator = preload("res://icons_tcg/scripts/persistence/tcg_session_coordinator.gd")
const ProfileJSON = preload("res://shared/util/profile_json.gd")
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
	var args := OS.get_cmdline_user_args()
	var level := TutorialLevels.get_level("tutorial_1")
	if "--finish" not in args and "--recover" not in args:
		ProfileMgr.create_profile("Tutorial recovery", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
		var deck := DeckDefinition.new()
		deck.deck_name = "Tutorial player"
		for i in 30: deck.card_ids.append(&"tf_scraphopper")
		var opponent: DeckDefinition = load(level.deck_path)
		var manager := TCGMatchManager.new()
		manager.scripted_opponent_deck = true
		manager.ai_max_spawns_per_turn = int(level.ai_max_spawns_per_turn)
		manager.setup_match(deck, opponent, AIPersonality.new(), [], false, 23456)
		manager.player_goes_first = true
		manager.start_match()
		manager.board_state.opponent_hp = 7
		manager.board_state.opponent_max_hp = TutorialLevels.AI_HP
		var battle: CardBattleController = load("res://icons_tcg/scenes/card_battle.tscn").instantiate()
		add_child(battle)
		battle.tutorial_level = level
		battle.setup_match(deck, opponent, manager.ai_controller.personality, [], 0, 1, "", &"", false, 0, false, null, &"none", &"none", manager)
		battle.enable_session_recovery({"mode": "tutorial", "tutorial_id": "tutorial_1", "player_deck": Coordinator.deck_data(deck), "opponent_deck": Coordinator.deck_data(opponent), "player_guild": 0, "opponent_guild": 1, "season_filter": []})
		battle._tutorial._on_match_started()
		await get_tree().process_frame
		check("tutorial preserves in-progress trainer HP", manager.board_state.opponent_hp == 7)
		check("tutorial checkpoint captures unread hint", battle.recovery_session.checkpoint())
		var record := Coordinator.read_current()
		check("tutorial uses explicit snapshot envelope", record.session.payload.get("recovery_kind") == "tutorial" and not record.session.payload.director.pending.is_empty())
		ProfileJSON.write("user://tutorial_fixture.json", {"before": CurrencyMgr.get_currency("doubloons"), "session": record.session.session_id, "pending": record.session.payload.director.pending})
		battle.queue_free()
		await get_tree().process_frame
	else:
		var metadata: Dictionary = ProfileJSON.read("user://tutorial_fixture.json").data
		var menu: TCGMainController = load("res://icons_tcg/scenes/tcg_main.tscn").instantiate()
		add_child(menu)
		await get_tree().process_frame
		menu._resume_saved_match()
		for frame in 10: await get_tree().process_frame
		var battle: CardBattleController = menu._battle_instance
		check("menu mounts tutorial without opening", battle != null and battle._opening_presentation == null and menu._tutorial_level_id == "tutorial_1")
		if battle == null:
			AudioMgr.request_quit(1)
			return
		if "--finish" in args:
			check("restart retains HP scripted deck and spawn cap", battle.match_manager.board_state.opponent_hp == 7 and battle.match_manager.scripted_opponent_deck and battle.match_manager.ai_max_spawns_per_turn == int(level.ai_max_spawns_per_turn))
			check("restart retains unread hint gate", battle._tutorial._gate_held() and battle._tutorial.capture_recovery().state.pending == metadata.pending)
			battle._close_pause_overlay()
			for i in 10:
				if not battle._tutorial.is_popup_open(): break
				battle._tutorial.dismiss_current_popup()
				await get_tree().process_frame
			check("hint dismissal saves standalone progress", battle.recovery_session.checkpoint() and Coordinator.read_current().session.payload.director.pending.is_empty())
			var blocker := ProfileMgr.get_profile_path(CurrencyMgr.CURRENCY_FILE) + ".tmp"
			DirAccess.make_dir_recursive_absolute(blocker)
			battle.match_manager.concede(false)
			for frame in 120:
				await get_tree().process_frame
				if is_instance_valid(battle._recovery_dialog): break
			check("interrupted tutorial settlement retains terminal", Coordinator.read_current().get("found", false) and Coordinator.read_current().session.context.has("terminal"))
			check("failed tutorial payout has no live completion", not StatsMgr.is_tutorial_completed("tutorial_1") and CurrencyMgr.get_currency("doubloons") == int(metadata.before))
			DirAccess.remove_absolute(blocker)
		else:
			check("terminal replay commits flat reward exactly once", CurrencyMgr.get_currency("doubloons") == int(metadata.before) + TutorialLevels.COMPLETION_DOUBLOONS and StatsMgr.is_tutorial_completed("tutorial_1") and StatsMgr.get_current_win_streak() == 1)
			check("tutorial settlement advances no Campaign and offers no reels", StatsMgr.get_total_campaign_wins() == 0 and not battle._post_game._slot_machine.visible)
			check("replayed tutorial keeps terminal recovery until Continue", Coordinator.read_current().get("found", false))
			var terminal: Dictionary = battle.recovery_session.context.terminal.duplicate(true)
			battle._on_back_to_menu()
			await get_tree().process_frame
			check("Continue retires the durably settled tutorial", not Coordinator.read_current().get("found", false))
			var settled: Dictionary = Coordinator.Settlement.settle(str(ProfileMgr.get_profile_id()), str(metadata.session), terminal)
			check("tutorial receipt replay never repeats reward", settled.error == OK and CurrencyMgr.get_currency("doubloons") == int(metadata.before) + 5 and StatsMgr.get_current_win_streak() == 1)
			var mercy := {"version": 1, "tutorial_id": "tutorial_1", "result": "defeat", "reward": 0, "eligible": false, "currency_id": "doubloons", "stats": {"player_healing": 999}}
			check("tutorial forfeit preserves mercy policy", Coordinator.Settlement.settle(str(ProfileMgr.get_profile_id()), "tutorial-forfeit", mercy).error == OK and StatsMgr.get_current_win_streak() == 1 and StatsMgr.get_total_healing() == 0)
		menu.queue_free()
		await get_tree().process_frame
	print("TCG TUTORIAL RECOVERY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
