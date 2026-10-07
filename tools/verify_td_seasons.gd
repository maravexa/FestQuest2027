## Season-bound progression, Redfang catalogue, shared player tooling and live Special outcomes.
extends Control
const Opponents = preload("res://icons_td/scripts/data/td_opponent_catalog.gd")
const SpecialFixture = preload("res://tools/verify_td_specials.gd")
const STARTER = "res://shared/data/decks/s25_starter_decks/trashfighters.tres"
const RACHEL: StringName = &"s26_ra_blood_empress_rachel"
const RESERVE: StringName = &"s26_ra_special_blood_empress_reserve"
@export var restart_stage: int = 0
var failures: int = 0

func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func frames() -> void:
	for _n: int in 12: await get_tree().process_frame

func _ready() -> void:
	var isolated: String = OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	await frames()
	if not BuildProfile.ships_season(Constants.Season.S26):
		ProfileMgr.create_profile("TD limited build", STARTER)
		check("limited build exposes only Season 25", TDCampaignCatalog.shipped_seasons() == [Constants.Season.S25] and TDLevelLibrary.get_level(TDCampaignCatalog.S26_IDS[0]) == null)
		check("limited build cannot load Redfang opponents or rewards", Opponents.ids(Constants.Season.S26).is_empty() and Opponents.spoils_cards(RACHEL).is_empty())
		var limited: TDCampaignController = load("res://icons_td/scenes/td_campaign.tscn").instantiate()
		add_child(limited)
		await frames()
		check("limited build has a single functional season tab", limited._season_tabs.tab_count == 1 and limited._poster_row.get_child_count() == 5 and not limited._poster_row.get_child(0).disabled)
		limited.queue_free()
		await frames()
		print("TD SEASON BUILD: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
		AudioMgr.request_quit(0 if failures == 0 else 1)
		return
	if restart_stage == 2:
		check("restart restores TD-only season unlock", ProfileMgr.get_username() == "TD Season fixture" and IconsTDSaveManager.is_season_unlocked(Constants.Season.S26) and not StatsMgr.is_season_unlocked(Constants.Season.S26))
		check("restart restores S26 stars and independent counters", IconsTDSaveManager.get_stars(TDCampaignCatalog.S26_IDS[0]) == 3 and IconsTDSaveManager.get_campaign_wins(TDCampaignCatalog.S26_IDS[0]) == 5 and IconsTDSaveManager.get_campaign_wins(TDCampaignCatalog.S25_IDS[0]) == 0)
		check("restart restores Redfang named deck", IconsTDSaveManager.get_deck() == [RACHEL, RESERVE] and TDRosterPolicy.resolve(IconsTDSaveManager.get_deck()).size() == 2)
	else:
		ProfileMgr.create_profile("TD Season fixture", STARTER)
		_catalogue()
		await _progress_and_ui()
		_specials()
	var marker: String = "TD SEASONS RESTART" if restart_stage == 2 else "TD SEASONS"
	print("%s: %s (%d failures)" % [marker, "PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func _catalogue() -> void:
	var authored: Array[StringName] = []
	var specials: int = 0
	for card: CardDefinition in CardDatabase.query([Constants.Season.S26], [], &""):
		if card.faction != Constants.GuildFaction.REDFANG_ARMADA: continue
		if card.card_class == Constants.CardClass.ICON: authored.append(card.id)
		if card.card_class == Constants.CardClass.SPECIAL:
			specials += 1
			check("supported Redfang Special " + str(card.id), TDSpecialCatalog.supports(card))
	var ids: Array[StringName] = Opponents.ids(Constants.Season.S26)
	authored.sort()
	ids.sort()
	check("all ten Redfang Icons have decks; all eight Specials supported", authored.size() == 10 and ids == authored and specials == 8)
	var blends: Array = []
	for id: StringName in ids:
		var deck: Dictionary = Opponents.describe(id)
		check("distinct normalized pillar blend " + str(id), deck.pillar_weights not in blends and int(deck.pillar_weights.reduce(func(a: int, b: int) -> int: return a + b, 0)) == 100)
		blends.append(deck.pillar_weights)
		var pool := TDEnemyPool.new()
		pool.build(deck.faction, id)
		check("boss is the named commander " + str(id), pool.icon_candidates().size() == 1 and pool.pick(0, true).id == id)
		check("wave Minions stay in active Redfang pillars " + str(id), not deck.minion_weights.is_empty() and deck.minion_weights.keys().all(func(cid: StringName) -> bool: return str(cid).begins_with("s26_ra_") and CardDatabase.get_card(cid).card_class == Constants.CardClass.MINION))
		check("spoils stay in Season 26 " + str(id), not Opponents.spoils_cards(id).is_empty() and Opponents.spoils_cards(id).all(func(c: CardDefinition) -> bool: return c.season == Constants.Season.S26 and c.faction == Constants.GuildFaction.REDFANG_ARMADA))
	for index: int in 5:
		var map: TDMapDef = TDLevelLibrary.get_level(TDCampaignCatalog.S26_IDS[index])
		check("S26 map and wave policy " + str(index), map.season == Constants.Season.S26 and map.endless == (index == 4) and map.waves.size() == ([30, 40, 50, 60, 0][index]))
		if index == 0: check("Common remains Harbor Approach", map.display_name == "Harbor Approach")

func _progress_and_ui() -> void:
	var card: CardDefinition = CardDatabase.get_card(RACHEL)
	CardCollectionMgr.add_card(RACHEL, "fixture")
	CardCollectionMgr.add_card(RESERVE, "fixture")
	check("owning Redfang cannot bypass TD season gate", not TDRosterPolicy.is_eligible(card) and not IconsTDSaveManager.is_shop_card_visible(card))
	IconsTDSaveManager.set_deck([RACHEL, RESERVE])
	IconsTDSaveManager.reload_from_disk()
	check("locked saved identities survive but cannot launch", IconsTDSaveManager.get_deck() == [RACHEL, RESERVE] and TDRosterPolicy.resolve(IconsTDSaveManager.get_deck()).is_empty())
	for flags: Array in [["quickplay", false, false], ["campaign", true, false], ["campaign", false, true]]:
		var practice := TDRunSession.new()
		practice.begin(TDCampaignCatalog.S25_IDS[4], flags[0], flags[1], flags[2])
		practice.record_wave(69)
		practice.settle(false, 0, {"highest_wave": 99})
		check("practice cannot open Season 26 " + str(flags), not IconsTDSaveManager.is_season_unlocked(Constants.Season.S26))
	var board: TDCampaignController = load("res://icons_td/scenes/td_campaign.tscn").instantiate()
	add_child(board)
	await frames()
	check("two season tabs", board._season_tabs.tab_count == 2)
	board.select_season(Constants.Season.S26)
	await frames()
	check("S26 preview is locked with wave-69 requirement", board._poster_row.get_child_count() == 5 and board._poster_row.get_children().all(func(p: Button) -> bool: return p.disabled and p.tooltip_text.contains("69")))
	var quick: TDLevelSelectController = load("res://icons_td/scenes/td_level_select.tscn").instantiate()
	add_child(quick)
	check("locked S26 absent from Quick Play", quick.get_level(TDCampaignCatalog.S26_IDS[0]) == null)
	quick.hide()
	var battle: TDBattleController = load("res://icons_td/scenes/td_battle.tscn").instantiate()
	add_child(battle)
	var run := TDRunSession.new()
	run.begin(TDCampaignCatalog.S25_IDS[4], "campaign")
	battle.setup(TDLevelLibrary.get_level(TDCampaignCatalog.S25_IDS[4]), TDRosterPolicy.resolve(TDRosterPolicy.starter_ids()), run)
	battle._field.set_process(false)
	battle._engine._wave_director.wave_index = 66
	battle._engine.start_next_wave()
	check("wave 68 remains locked", not IconsTDSaveManager.is_season_unlocked(Constants.Season.S26))
	battle._engine._wave_director._spawn_index = battle._engine._wave_director._spawn_queue.size()
	battle._engine.start_next_wave()
	check("wave 69 awards NICE and Tropical Towers during the attempt", AchievementMgr.is_unlocked(&"td_nice") and AchievementMgr.is_unlocked(&"td_tropical_towers"))
	check("production wave-start signal persists the wave-69 unlock", IconsTDSaveManager.is_season_unlocked(Constants.Season.S26) and IconsTDSaveManager.get_stat("endless_best_wave") == 69)
	var tower_icon: CardDefinition = battle._engine.loadout[0]
	check("place a tower for live Veteran milestone", battle._engine.try_place_tower(Vector2i(0, 0), tower_icon))
	var tower: TDTower = battle._engine.towers[0]
	battle._engine._level_tower(tower, tower.add_damage_xp(100000))
	check("level-four tower awards Veteran before a terminal outcome", tower.level == 4 and not battle._engine.game_over and AchievementMgr.is_unlocked(&"td_veteran_tower"))
	battle.queue_free()
	await frames()
	IconsTDSaveManager.reload_from_disk()
	check("unlock reloads without a terminal result or TCG progression", IconsTDSaveManager.is_season_unlocked(Constants.Season.S26) and not StatsMgr.is_season_unlocked(Constants.Season.S26))
	check("S26 begins at Common", not board._poster_row.get_child(0).disabled and board._poster_row.get_child(1).disabled)
	check("open Quick Play updates its season list on unlock", quick._list.get_node_or_null("Level_" + str(TDCampaignCatalog.S26_IDS[0])) != null)
	quick.refresh()
	check("unlocked Quick Play rolls a Redfang opponent", str(quick.get_level(TDCampaignCatalog.S26_IDS[0]).opponent_id).begins_with("s26_ra_"))
	quick.queue_free()
	for _n: int in 4:
		var win := TDRunSession.new()
		win.begin(TDCampaignCatalog.S26_IDS[0], "campaign", false, false, RACHEL)
		check("qualified S26 stars saved", win.settle(true, 3, {}).saved)
	var victory: TDBattleController = load("res://icons_td/scenes/td_battle.tscn").instantiate()
	add_child(victory)
	var victory_run := TDRunSession.new()
	victory_run.begin(TDCampaignCatalog.S26_IDS[0], "campaign", false, false, RACHEL)
	victory.setup(Opponents.apply_to_map(TDLevelLibrary.get_level(TDCampaignCatalog.S26_IDS[0]), RACHEL), TDRosterPolicy.resolve([RACHEL, RESERVE]), victory_run)
	victory._field.set_process(false)
	check("production battle accepts playable Redfang loadout", victory._engine.loadout.size() == 2 and victory._engine.try_place_tower(Vector2i(2, 2), CardDatabase.get_card(RACHEL)))
	victory._engine._win()
	await frames()
	check("S26 victory offers Season 26 campaign spoils", victory._overlay.slot_machine != null and victory._overlay.slot_machine._season == Constants.Season.S26 and victory._overlay.slot_machine._spins_remaining == 1 and victory._overlay.slot_machine._pool.all(func(c: CardDefinition) -> bool: return c.season == Constants.Season.S26))
	victory.queue_free()
	await frames()
	check("five S26 wins unlock only its Odd tier", IconsTDSaveManager.is_tier_unlocked(TDCampaignCatalog.S26_IDS[1]) and not IconsTDSaveManager.is_tier_unlocked(TDCampaignCatalog.S25_IDS[1]) and IconsTDSaveManager.get_stars(TDCampaignCatalog.S26_IDS[0]) == 3)
	check("rarity achievement also accepts Season 26 progression", AchievementMgr.is_unlocked(&"td_unlock_odd"))
	check("Redfang named deck persists", IconsTDSaveManager.save_named_deck("Redfang fixture", [RACHEL, RESERVE], RACHEL))
	await frames()
	await _alignment(board)
	board.queue_free()
	await frames()
	await _shop()
	var owner: String = ProfileMgr.get_profile_id()
	ProfileMgr.create_profile("TD locked fixture", STARTER)
	check("different profile keeps S26 locked", not IconsTDSaveManager.is_season_unlocked(Constants.Season.S26))
	ProfileMgr.switch_profile(owner)
	check("switch restores season, deck and stars", IconsTDSaveManager.is_season_unlocked(Constants.Season.S26) and IconsTDSaveManager.get_deck() == [RACHEL, RESERVE])

func _alignment(board: TDCampaignController) -> void:
	for season: int in [Constants.Season.S25, Constants.Season.S26]:
		board.select_season(season)
		await frames()
		var first: Button = board._poster_row.get_child(0)
		var y: float = first.find_child("BountyPortrait", true, false).get_global_rect().position.y
		var height: float = first.find_child("BountyPortrait", true, false).get_global_rect().size.y
		for poster: Button in board._poster_row.get_children():
			var portrait: Control = poster.find_child("BountyPortrait", true, false)
			check("poster proportions align including Endless " + str(poster.name), absf(portrait.get_global_rect().position.y - y) < 2.0 and absf(portrait.get_global_rect().size.y - height) < 2.0)
			check("posters have no wins line " + str(poster.name), poster.find_child("TierWins", true, false) == null)
		var output: String = OS.get_environment("TD_SEASON_CAPTURE_DIR")
		if not output.is_empty():
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(output.path_join("season-%d.png" % (25 + season)))

func _shop() -> void:
	var main: TDMainController = load("res://icons_td/scenes/td_main.tscn").instantiate()
	add_child(main)
	main._profile_bar.open_editor(EditorNavBar.View.SHOP)
	await frames()
	var editor: DeckBuilderController = main._profile_bar._editor_overlay
	var reserve: CardDefinition = CardDatabase.get_card(RESERVE)
	var unrelated: CardDefinition = null
	for card: CardDefinition in CardDatabase.query([Constants.Season.S26], [], &""):
		if card.faction != Constants.GuildFaction.REDFANG_ARMADA:
			unrelated = card
			break
	check("TD Shop uses TD season and supported-card policy", editor._is_card_visible_in_shop(reserve) and editor._is_card_unlocked(reserve) and not editor._is_card_visible_in_shop(unrelated) and editor._inventory_browser._season_visible(Constants.Season.S26))
	CurrencyMgr.add_doubloons(100000)
	var before: int = CardCollectionMgr.get_owned_count(RESERVE)
	editor._selected_card_def = reserve
	editor._on_buy_pressed()
	check("shared Shop buys a Redfang Special", CardCollectionMgr.get_owned_count(RESERVE) == before + 1)
	check("owned Redfang cards accepted by shared deck builder", editor._is_roster_card(reserve) and editor._is_roster_card(CardDatabase.get_card(RACHEL)))
	var tcg := DeckBuilderController.new()
	check("TCG Shop retains its season gate", not tcg._is_card_unlocked(reserve) and not tcg._is_card_visible_in_shop(reserve))
	tcg.free()
	main.queue_free()
	await frames()

func _specials() -> void:
	var fixture := SpecialFixture.new()
	for card: CardDefinition in CardDatabase.query([Constants.Season.S26], [], &""):
		if card.faction != Constants.GuildFaction.REDFANG_ARMADA or card.card_class != Constants.CardClass.SPECIAL: continue
		var engine: TDEngine = fixture.fixture([card.id])
		var enemy: TDEnemy = engine.enemies[0]
		var near: TDEnemy = fixture.add_enemy(engine, Vector2(1.0, 0))
		var far: TDEnemy = fixture.add_enemy(engine, Vector2(-7.0, 0))
		var tower: TDTower = engine.towers[0]
		var damage_before: int = tower.get_damage()
		check("casts Redfang Special " + str(card.id), engine.try_cast_special(card, fixture.center(engine)))
		var effect: bool = false
		match card.id:
			&"s26_ra_special_boarding_hook": effect = enemy.inst.current_hp == 997 and near.inst.current_hp == 997
			&"s26_ra_special_broadside_barrage": effect = enemy.inst.current_hp == 997 and near.inst.current_hp == 997
			&"s26_ra_special_chainball_cannon": effect = enemy.inst.current_hp == 994 and near.inst.current_hp == 997 and enemy.inst.element_stacks.get(Constants.ElementType.SHRED, 0) == 2 and near.inst.element_stacks.get(Constants.ElementType.SHRED, 0) == 1
			&"s26_ra_special_crimson_wrath": effect = enemy.inst.current_hp == 997 and int(enemy.inst.element_stacks.get(Constants.ElementType.SANGUINE, 0)) in [1, 2]
			&"s26_ra_special_crimson_tithe": effect = enemy.inst.current_hp == 998 and engine.base_hp == 11 and engine.get_base_status().overheal == 1
			&"s26_ra_special_drain_the_prize": effect = enemy.inst.current_hp == 993 and enemy.inst.is_undead() and enemy.inst.definition.living_type == Constants.LivingType.LIVING
			&"s26_ra_special_blood_empress_reserve":
				effect = engine.get_base_status().collection_multiplier == 1.75
				engine.special_state.tick(engine, 5.0)
				effect = effect and engine.get_base_status().collection_multiplier == 1.0
			&"s26_ra_special_feeding_frenzy":
				effect = tower.get_damage() == damage_before + 1 and tower.lifesteal_amount() == 0
				tower.definition = CardDatabase.get_card(RACHEL)
				effect = effect and tower.lifesteal_amount() == 4
				engine._apply_lifesteal(tower, enemy, {"hp_lost": 1})
				effect = effect and engine.base_hp == 14
				tower.tick_effects(5.0)
				effect = effect and tower.lifesteal_amount() == 2
		check("authored TD payload " + str(card.id), effect)
		check("bounded circle does not affect remote creep " + str(card.id), far.inst.current_hp == 1000 and far.inst.element_stacks.is_empty())
		check("Redfang ability enters cooldown " + str(card.id), engine.get_special_info(card).cooldown_remaining > 0.0 and not engine.try_cast_special(card, fixture.center(engine)))
	fixture.free()
