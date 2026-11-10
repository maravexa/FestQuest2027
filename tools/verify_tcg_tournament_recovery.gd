extends Node
const Progress = preload("res://icons_tcg/scripts/persistence/tcg_tournament_progress.gd")
const Session = preload("res://icons_tcg/scripts/persistence/tcg_session_coordinator.gd")
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
const Journal = preload("res://icons_tcg/scripts/persistence/tcg_command_journal.gd")
const JSONStore = preload("res://shared/util/profile_json.gd")
const META := "user://tournament-restart-meta.json"
class AdmissionProbe:
	extends TCGMainController
	var captured: Dictionary = {}
	func _start_battle(config: Dictionary) -> void: captured=config
var failures:=0
func check(value: bool,label: String) -> void:
	print(("PASS " if value else "FAIL ")+label)
	if not value:failures+=1
func frames(count: int = 3) -> void:
	for index in count:await get_tree().process_frame
func wait_play(battle: CardBattleController) -> void:
	for index in 1200:
		if battle.match_manager!=null and battle.match_manager.is_player_turn and battle.match_manager.current_phase==Constants.TurnPhase.PLAY and battle.match_manager._recovery_pending_command.is_empty() and battle._opening_presentation==null:return
		await get_tree().process_frame
	check(false,"human boundary reached within bound")
func save_meta(value: Dictionary) -> void:
	var file:=FileAccess.open(META,FileAccess.WRITE);file.store_string(JSON.stringify(value));file.close()
func _ready() -> void:
	var root:=OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root+"/"):AudioMgr.request_quit(2);return
	run.call_deferred()
func run() -> void:
	get_window().content_scale_size=Vector2i(1920,1080)
	TCGRulesetHost.launch_identity=&"core_tcg"
	MiniGameSettings.set_video(&"tcg",&"animation_speed",0)
	var phase:="bracket"
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--phase="):phase=arg.trim_prefix("--phase=")
	var meta: Dictionary={} if phase=="bracket" else JSON.parse_string(FileAccess.get_file_as_string(META))
	if phase=="bracket":
		ProfileMgr.create_profile("Active bracket recovery", "res://icons_tcg/data/test/test_player_deck.tres")
		var menu: TCGMainController=load("res://icons_tcg/scenes/tcg_main.tscn").instantiate();add_child(menu);await frames()
		menu._on_campaign_pressed();await frames(12)
		menu._campaign_mode=true;menu._campaign_tier_id="tournament";menu._campaign_season=Constants.Season.S25;menu._reward_multiplier=7.5
		var deck:=DeckDefinition.new();deck.deck_name="Frozen entrant"
		for index in 30:deck.card_ids.append(&"tf_scraphopper")
		menu._begin_tournament(deck,deck,&"tf_scraphopper")
		var current:=Progress.read_current()
		check(current.error==OK and current.get("found",false) and current.record.phase=="bracket","real campaign entry persists a between-round run")
		if not current.get("found",false):finish();return
		meta={"run_id":current.record.run_id,"bracket":JSONStore._checksum(current.record.bracket),"rng":str(current.run._rng.state),"wins":StatsMgr.get_tournaments_won(),"balance":CurrencyMgr.get_currency("doubloons")}
		save_meta(meta)
		var view: TournamentBracketView=menu._tournament_view
		for extent in [Vector2i(1280,720),Vector2i(1920,1080),Vector2i(1024,600),Vector2i(1024,768)]:
			get_window().size=extent;await frames(15)
			check(menu._profile_bar.get_index()>view.get_index() and view._view_area.get_global_rect().position.y>=ProfileBar.BAR_BOTTOM and get_viewport().get_visible_rect().encloses(view._back_btn.get_global_rect()) and view._back_btn.size.y>=48,"production bracket clears profile bar and retains Back at "+str(extent))
			check(get_viewport().get_visible_rect().encloses(menu._profile_bar._counter_panel.get_global_rect()),"production bracket keeps profile currency visible at "+str(extent))
			var captures:=OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR")
			if not captures.is_empty() and DisplayServer.get_name()!="headless":
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png(captures.path_join("bracket-%dx%d.png"%[extent.x,extent.y]))
		view._back_btn.pressed.emit();await frames()
		check(menu._tournament_view==null and Progress.read_current().record.run_id==meta.run_id,"bracket Back preserves resumable durable run")
		menu._resume_saved_match();await frames()
		check(menu._tournament_view!=null and menu._tournament_record.run_id==meta.run_id,"real Resume returns to the same bracket after Back")
		menu.queue_free();await frames()
	elif phase=="admit":
		var menu=load("res://icons_tcg/scenes/tcg_main.tscn").instantiate();menu.set_script(AdmissionProbe);add_child(menu);await frames();menu._resume_saved_match()
		check(menu._tournament_view!=null and menu._tournament_record.run_id==meta.run_id and str(menu._tournament_run._rng.state)==meta.rng,"fresh menu resumes exact between-round bracket")
		menu._on_tournament_next_match()
		var current:=Progress.read_current()
		check(current.error==OK and current.record.phase=="match" and not menu.captured.is_empty() and not Session.read_current().get("found",false),"admission is durable before any match scene or safe checkpoint")
		meta["launch"]=current.record.launch;save_meta(meta);menu.queue_free();await frames()
	elif phase=="play":
		var menu: TCGMainController=load("res://icons_tcg/scenes/tcg_main.tscn").instantiate();add_child(menu);await frames();menu._resume_saved_match();await frames()
		var battle: CardBattleController=menu._battle_instance
		check(battle!=null and battle.recovery_session!=null,"real menu reconstructs admitted match without a checkpoint")
		if battle==null:finish();return
		await wait_play(battle)
		check(str(battle.match_manager.board_state.match_rng.seed)==str(meta.launch.seed) and battle.recovery_session.session_id==meta.launch.tournament.session,"recreated match retains seed and stable run/match/session identity")
		battle._on_hand_card_clicked(0);battle._on_board_slot_clicked(0,true,true)
		check(battle.match_manager.board_state.player_front_row[0]!=null,"real UI accepts a player action")
		check(battle.recovery_session.checkpoint(),"supported active match checkpoint is durable")
		meta["expected"]=Journal.state_digest(Codec.new().snapshot(battle.match_manager).state)
		save_meta(meta);menu.queue_free();await frames()
	elif phase=="settle":
		var menu: TCGMainController=load("res://icons_tcg/scenes/tcg_main.tscn").instantiate();add_child(menu);await frames();menu._resume_saved_match();await frames()
		var battle: CardBattleController=menu._battle_instance
		check(battle!=null and battle._opening_presentation==null,"actual menu restores active match without another deal")
		if battle==null:finish();return
		check(Journal.state_digest(Codec.new().snapshot(battle.match_manager).state)==meta.expected and battle.recovery_session.session_id==meta.launch.tournament.session,"fresh process retains authoritative state and match identity")
		battle._close_pause_overlay();battle.match_manager.concede(false,"contract opponent concession")
		for index in 1200:
			if battle._terminal_result_settled:break
			await get_tree().process_frame
		check(battle._terminal_result_settled and battle.recovery_session.context.terminal.has("tournament_transition"),"terminal checkpoint owns frozen result and bracket after-image")
		var before:=FileAccess.get_file_as_string(ProfileMgr.get_profile_path(Progress.FILE))
		var blocker:=ProfileMgr.get_profile_path(Progress.FILE)+".tmp";DirAccess.make_dir_recursive_absolute(blocker)
		battle._on_back_to_menu();await frames()
		check(is_instance_valid(menu._battle_instance) and FileAccess.file_exists(ProfileMgr.get_profile_path(JSONStore.JOURNAL)) and FileAccess.get_file_as_string(ProfileMgr.get_profile_path(Progress.FILE))==before,"failed bracket participant retains terminal checkpoint and blocks dismissal")
		DirAccess.remove_absolute(blocker);battle._on_back_to_menu();await frames()
		var current:=Progress.read_current()
		check(current.error==OK and current.record.phase=="bracket" and current.run.player_matches_played()==1 and current.record.completed.has(meta.launch.tournament.session),"retry recovers one atomic bracket advance")
		check(not Session.read_current().get("found",false) and menu._tournament_view!=null and StatsMgr.get_tournaments_won()==int(meta.wins) and CurrencyMgr.get_currency("doubloons")==int(meta.balance),"intermediate result retires match without championship payout")
		meta["after"]=JSONStore._checksum(current.record.bracket);meta["rng_after"]=str(current.run._rng.state);meta["after_revision"]=int(current.record.revision);save_meta(meta);menu.queue_free();await frames()
	elif phase=="forfeit":
		var menu: TCGMainController=load("res://icons_tcg/scenes/tcg_main.tscn").instantiate();add_child(menu);await frames();menu._resume_saved_match()
		check(menu._tournament_view!=null and JSONStore._checksum(Progress.read_current().record.bracket)==meta.after and str(menu._tournament_run._rng.state)==meta.rng_after,"restart between rounds retains accepted advancement and AI RNG")
		menu._on_tournament_next_match();await frames()
		var battle: CardBattleController=menu._battle_instance
		if battle==null:check(false,"next match mounts");finish();return
		await wait_play(battle)
		check(battle.recovery_session.session_id!=meta.launch.tournament.session and battle.recovery_session.context.tournament.run_id==meta.run_id,"next match has a new receipt within the same run")
		battle._close_pause_overlay();await battle._confirm_match_forfeit();await frames()
		var current:=Progress.read_current()
		check(current.error==OK and not current.get("found",false) and current.record.phase=="abandoned" and not Session.read_current().get("found",false),"confirmed forfeit settles loss and abandons run durably")
		check(StatsMgr.get_tournaments_won()==int(meta.wins) and CurrencyMgr.get_currency("doubloons")==int(meta.balance),"forfeit gives no championship count or payout")
		menu.queue_free();await frames()
	finish()
func finish() -> void:
	print("TCG TOURNAMENT RECOVERY: %s"%("PASS" if failures==0 else "FAIL"))
	AudioMgr.request_quit(0 if failures==0 else 1)
