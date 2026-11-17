## Result reels, opponent preview, fixed HUD geometry and bounty presentation through real scenes.
extends Control
const Opponents = preload("res://icons_td/scripts/data/td_opponent_catalog.gd")
const Visuals = preload("res://shared/ui/bounty_poster_visuals.gd")
var failures: int = 0

func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func frames() -> void:
	for _n: int in 8: await get_tree().process_frame

func _ready() -> void:
	var isolated: String = OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	await frames()
	ProfileMgr.create_profile("TD rewards fixture", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	await _board()
	await _quickplay()
	await _results()
	print("TD REWARDS: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func _board() -> void:
	var board: TDCampaignController = load("res://icons_td/scenes/td_campaign.tscn").instantiate()
	add_child(board)
	board._bounties[IconsTDSaveManager.CAMPAIGN_IDS[0]] = &"mg_alchemist_cadence"
	board.refresh()
	await frames()
	var poster: Button = board._poster_row.get_child(0)
	var portrait: Control = poster.find_child("BountyPortrait", true, false)
	var deck: Label = poster.find_child("OpponentDeck", true, false)
	check("deck name sits directly below its commander's caption", deck.text == "Volatile Reagents" and deck.get_parent() == portrait and deck.get_index() == 2)
	check("stars use at least triple the prior 30px size", poster.find_child("Stars", true, false).get_theme_font_size("font_size") >= 90)
	check("season subtitle matches TCG sizing", board.find_child("SeasonSubtitle", true, false).get_theme_font_size("font_size") == 32)
	var endless: Button = board._poster_row.get_child(4)
	check("Endless uses Tournament red", endless.get_theme_stylebox("disabled").border_color == Visuals.TOURNAMENT_COLOR)
	await capture("td-board")
	board.queue_free()
	await frames()

func _quickplay() -> void:
	var main: TDMainController = load("res://icons_td/scenes/td_main.tscn").instantiate()
	add_child(main)
	main._show_level_select()
	await frames()
	var quick: TDLevelSelectController = main._level_select_instance
	var card: Button = quick._list.get_child(0)
	var opponent: StringName = card.map.opponent_id
	var portraits: HFlowContainer = card.find_child("EnemyIcons", true, false)
	check("Quick Play displays its rolled commander", opponent != &"" and portraits.get_child_count() == 1 and portraits.get_child(0).get_meta("card_id") == opponent)
	await capture("td-quickplay")
	card.pressed.emit()
	var battle: TDBattleController = main._battle_instance
	battle._field.set_process(false)
	check("Quick Play launches exactly the previewed deck", battle._engine.map_def.opponent_id == opponent and battle._run_session.get_provenance().mode == "quickplay")
	battle._engine._spawn_one({"boss": true, "wave_index": 9})
	check("Quick Play boss matches the displayed Icon", battle._engine.enemies[0].inst.definition.id == opponent)
	main.queue_free()
	await frames()

func _results() -> void:
	var owner: String = ProfileMgr.get_profile_id()
	for tier: int in 4:
		var map: TDMapDef = Opponents.apply_to_map(TDLevelLibrary.get_level(IconsTDSaveManager.CAMPAIGN_IDS[tier]), &"mg_alchemist_cadence")
		var run := TDRunSession.new()
		run.begin(map.id, "campaign", false, false, map.opponent_id)
		var battle: TDBattleController = load("res://icons_td/scenes/td_battle.tscn").instantiate()
		add_child(battle)
		battle.setup(map, TDRosterPolicy.resolve(TDRosterPolicy.starter_ids()), run)
		battle._field.set_process(false)
		await frames()
		var before: Array[Rect2] = [battle._right_column.get_global_rect(), battle._speed_btn.get_global_rect(), battle._palette.get_global_rect(), battle._field.get_global_rect()]
		battle._base_effects_label.text = "Essence +25% · Shield 5 · Resist 25% · Overheal 5"
		await frames()
		check("status text does not shift field or sidebar controls", before == [battle._right_column.get_global_rect(), battle._speed_btn.get_global_rect(), battle._palette.get_global_rect(), battle._field.get_global_rect()])
		if tier == 0: await capture("td-hud-effects")
		battle._engine._win()
		await frames()
		var overlay: Control = battle._overlay
		var machine: SlotMachineController = overlay.slot_machine
		check("qualified tier offers the TCG spin allowance", machine != null and machine._spins_remaining == SlotMachineController.TIER_SPINS[tier] and machine._tier == tier and machine._season == Constants.Season.S25)
		check("reels use the defeated commander's pillar cards", machine._pool == Opponents.spoils_cards(map.opponent_id))
		check("spin action prevents accidental Continue or Retry", overlay._continue_btn.text == "SPIN ALL" and overlay._retry_btn.disabled)
		if tier == 0:
			await capture("td-spoils")
			var plan := IconsTDSaveManager.spoils_plan(run.get_provenance())
			var expected_cards: Array = plan.spins.filter(func(spin: Dictionary) -> bool: return spin.kind == "card")
			var blocked_path: String = ProfileMgr.get_profile_path(CurrencyMgr.CURRENCY_FILE) + ".tmp"
			DirAccess.make_dir_absolute(blocked_path)
			var awards: Array[CardDefinition] = []
			var before_counts: Dictionary = CardCollectionMgr.owned_cards.duplicate(true)
			machine.card_won.connect(func(card: CardDefinition) -> void: awards.append(card))
			overlay._continue_btn.pressed.emit()
			check("frozen entitlement stays durable while reels animate", IconsTDSaveManager.has_unclaimed_spoils(run.get_provenance()) and IconsTDSaveManager.spoils_plan(run.get_provenance()).cursor == 0)
			await machine.finished
			check("failed batch retains recoverable frozen spoils and progress", not overlay._claimed and IconsTDSaveManager.get_stars(map.id) == 3 and overlay._continue_btn.text == "RETRY SAVE")
			DirAccess.remove_absolute(blocked_path)
			check("retry recovers exact batch", overlay.flush_spoils())
			check("reel presentation matches frozen card outcomes", awards.size() == expected_cards.size())
			for prize: Dictionary in expected_cards:
				check("atomic batch grants each frozen card", CardCollectionMgr.get_owned_count(StringName(prize.card)) == int(before_counts.get(prize.card, {}).get("count", 0)) + 1)
			overlay._on_spins_finished()
			check("finished reels release Continue and Retry", overlay._continue_btn.text == "CONTINUE" and not overlay._retry_btn.disabled)
			IconsTDSaveManager.reload_from_disk()
			check("claimed result cannot offer another payout after reload", not IconsTDSaveManager.claim_spoils(run.get_provenance()))
			battle._retry_result_save()
			check("rebuilding a settled result never resets spins", battle._overlay.slot_machine == null)
		elif tier == 1:
			ProfileMgr.create_profile("TD other reward owner", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
			overlay._continue_btn.pressed.emit()
			check("foreign profile cannot start or collect another player's spins", not machine.is_spinning() and not overlay._claimed)
			ProfileMgr.switch_profile(owner)
			check("original profile keeps its unclaimed entitlement", IconsTDSaveManager.has_unclaimed_spoils(run.get_provenance()))
		battle.queue_free()
		await frames()

func capture(label: String) -> void:
	var folder: String = OS.get_environment("TD_REWARDS_CAPTURE_DIR")
	if folder.is_empty(): return
	await RenderingServer.frame_post_draw
	check("capture " + label, get_viewport().get_texture().get_image().save_png(folder.path_join(label + ".png")) == OK)
