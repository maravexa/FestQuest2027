## Real default startup, menu signal launch and rotating opponent/progress contracts.
extends Control
const Opponents = preload("res://icons_td/scripts/data/td_opponent_catalog.gd")
const Probe = preload("res://tools/probe_td_campaign_balance.gd")
var failures: int = 0

func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func frames() -> void:
	for _n: int in 4: await get_tree().process_frame

func _ready() -> void:
	var isolated: String = OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	await frames()
	check("default startup loads shipped example packs", not ModLoader.mods_disabled and ModLoader.get_loaded_mods().any(func(m: Dictionary) -> bool: return bool(m.get("builtin", false)) and m.mod_id == "example_td"))
	check("bundled packs do not disqualify normal Campaign", not TDRunSession.has_td_mods())
	_unused_card_pack()
	_catalog()
	await _menu_settlement()
	_migration()
	_mod_qualification()
	print("TD BOUNTIES: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func _catalog() -> void:
	var authored: Array[StringName] = []
	for card: CardDefinition in CardDatabase.query([Constants.Season.S25], [], &""):
		if card.card_class == Constants.CardClass.ICON: authored.append(card.id)
	check("every authored S25 Icon has exactly one opponent deck", authored.size() == Opponents.ids().size() and authored.all(func(id: StringName) -> bool: return str(id) in Opponents.DECKS))
	var signatures: Dictionary = {}
	for id: StringName in Opponents.ids():
		var deck: Dictionary = Opponents.describe(id)
		var weights: Array = deck.pillar_weights
		check("explicit blend totals 100: " + str(id), int(weights[0]) + int(weights[1]) + int(weights[2]) == 100 and weights.all(func(n: int) -> bool: return n >= 0))
		var signature: String = str(deck.faction) + ":" + str(weights)
		check("commander has a distinct faction blend: " + str(id), not signatures.has(signature))
		signatures[signature] = true
		check("wave roster has real faction Minions: " + str(id), not deck.minion_weights.is_empty() and deck.minion_weights.keys().all(func(cid: StringName) -> bool:
			var card: CardDefinition = CardDatabase.get_card(cid)
			return card != null and card.card_class == Constants.CardClass.MINION and card.faction == deck.faction))
		var map: TDMapDef = Opponents.apply_to_map(TDLevelLibrary.get_level(&"td_l1_harbor_approach"), id)
		var engine := TDEngine.new()
		engine.setup(map, [CardDatabase.get_card(&"il_blademaster_rio")], 1729)
		engine.set_layout(Vector2(1200, 800))
		for rarity: int in range(4):
			engine._spawn_one({"rarity": rarity, "boss": false, "wave_index": 0})
			check("production wave only draws its selected deck: " + str(id), deck.minion_weights.has(engine.enemies[-1].inst.definition.id))
		engine._spawn_one({"boss": true, "wave_index": 9})
		check("portrait commander is the actual Icon creep: " + str(id), engine.enemies[-1].inst.definition.id == id)
	check("Rachel leads pure Slayers", Opponents.describe(&"il_empress_rachel").minion_weights.keys().all(func(id: StringName) -> bool: return id in [&"il_vampire_hunter", &"il_vampire_slayer"]))
	check("Rio leads pure Mercenaries", Opponents.describe(&"il_blademaster_rio").minion_weights.keys().all(func(id: StringName) -> bool: return id in [&"il_huntress", &"il_sellsword"]))

func _menu_settlement() -> void:
	ProfileMgr.create_profile("TD shipped-startup regression", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	var ids: Array[StringName] = [&"il_fairy_princess_crissi", &"mg_luna_starpaw", &"bc_dj_ghot", &"mg_stormy_darkcloud", &"gg_special_royal_feast", &"il_special_conscription", &"mg_special_blizzard", &"mg_special_thunderstorm"]
	for id: StringName in ids: CardCollectionMgr.add_card(id, "fixture")
	IconsTDSaveManager.set_deck(ids)
	var main: TDMainController = load("res://icons_td/scenes/td_main.tscn").instantiate()
	add_child(main)
	main._show_campaign()
	await frames()
	var board: TDCampaignController = main._campaign_instance
	var first: StringName = IconsTDSaveManager.CAMPAIGN_IDS[0]
	var second: StringName = IconsTDSaveManager.CAMPAIGN_IDS[1]
	board._bounties[first] = &"il_empress_rachel"
	board.refresh()
	await frames()
	var opponent: StringName = board.get_bounty(first).opponent_id
	var title: Label = board.find_child("BountyTitle", true, false)
	var subtitle: Label = board.find_child("SeasonSubtitle", true, false)
	check("header has only Bounty Board and right-hand season", title.text == "BOUNTY BOARD" and subtitle.text == "Season 25" and title.get_parent() == subtitle.get_parent() and subtitle.position.x > title.position.x)
	check("Common stays Harbor Approach while choosing a commander", board.get_bounty(first).display_name == "Harbor Approach" and not Opponents.describe(opponent).is_empty())
	for number: int in range(1, 6):
		opponent = board.get_bounty(first).opponent_id
		board._poster_row.get_node("Level_" + str(first)).pressed.emit()
		var battle: TDBattleController = main._battle_instance
		battle._field.set_process(false)
		await frames()
		check("real poster signal launches qualified Campaign", battle._run_session.get_provenance().mode == "campaign" and not battle._run_session.get_provenance().modded and battle._engine.map_def.opponent_id == opponent)
		if number == 1:
			_play_full_match(battle)
		else:
			battle._engine._win()
		check("terminal clear commits with shipped packs enabled", battle._settlement.saved and battle._settlement.qualified)
		battle._leave_result()
		await frames()
		IconsTDSaveManager.reload_from_disk()
		await frames()
		check("stars and repeat wins survive disk reload", IconsTDSaveManager.get_stars(first) == 3 and IconsTDSaveManager.get_campaign_wins(first) == number)
		check("opponent record uses the frozen commander", IconsTDSaveManager.get_opponent_result(first, opponent).stars == 3)
		check("Odd unlocks at exactly five wins", IconsTDSaveManager.is_tier_unlocked(second) == (number == 5))
		check("return rerolls the commander without clearing tier stars", board.get_bounty(first).opponent_id != opponent and board._poster_row.get_node("Level_" + str(first)).find_child("Stars", true, false).get_meta("earned_stars") == 3)
	check("Market Row button opens after fifth clear", not board._poster_row.get_node("Level_" + str(second)).disabled)
	var seen: Dictionary = {}
	board._opponent_bags[Constants.Season.S25] = Opponents.ids()
	for _roll: int in 15:
		for id: StringName in board._bounties.values(): seen[id] = true
		board.reroll_bounties()
	check("rotation reaches every commander", Opponents.ids().all(func(id: StringName) -> bool: return seen.has(id)))
	for index: int in range(2, 5):
		var tier: StringName = IconsTDSaveManager.BUILT_IN_IDS[index]
		var req: Dictionary = IconsTDSaveManager.tier_prerequisite(tier)
		for number: int in int(req.wins):
			var run := TDRunSession.new()
			run.begin(req.level_id, "campaign")
			run.settle(true, 2, {})
			check("rarity opens at its exact prerequisite", IconsTDSaveManager.is_tier_unlocked(tier) == (number + 1 == int(req.wins)))
	main.queue_free()
	await frames()

func _migration() -> void:
	var old: Dictionary = IconsTDSaveManager.serialize()
	old.erase("campaign_wins")
	old.erase("legacy_unlocked")
	old.campaign_clears = {"td_l1_harbor_approach": 3}
	var migrated: Dictionary = IconsTDSaveManager._validated_state(old)
	check("old stars and unlocked Odd are preserved without inventing five wins", migrated.campaign_clears.td_l1_harbor_approach == 3 and migrated.campaign_wins.td_l1_harbor_approach == 1 and "td_l2_market_row" in migrated.legacy_unlocked)

func _mod_qualification() -> void:
	var mods: Array[Dictionary] = ModLoader.get_loaded_mods()
	var folder: String = "user://mods/hook_fixture/"
	DirAccess.make_dir_recursive_absolute(folder)
	var hook := FileAccess.open(folder + "hook.gd", FileAccess.WRITE)
	hook.store_string("extends RefCounted\n")
	hook.close()
	mods.append({"mod_id": "other_game_fixture", "enabled": true, "builtin": false, "games": ["empire_icon"], "card_count": 1, "path": folder})
	check("other game's pack does not disqualify TD", not TDRunSession.has_td_mods())
	mods[-1].games = ["icons_td"]
	check("user-installed TD gameplay pack remains practice", TDRunSession.has_td_mods())
	mods.pop_back()

func _unused_card_pack() -> void:
	var folder: String = "user://mods/unused_cards_fixture/"
	DirAccess.make_dir_recursive_absolute(folder)
	var manifest := FileAccess.open(folder + "mod.json", FileAccess.WRITE)
	manifest.store_string(JSON.stringify({"mod_id": "unused_cards_fixture", "name": "Unused card pack", "games": [], "version": "1.0", "author": "fixture"}))
	manifest.close()
	var cards := FileAccess.open(folder + "cards.json", FileAccess.WRITE)
	cards.store_string(JSON.stringify([{"id": "extra_icon", "name": "Unused Icon", "card_class": "ICON"}, {"id": "extra_minion", "name": "Unused Minion"}]))
	cards.close()
	ModLoader._load_mod(folder, "unused_cards_fixture")
	check("unrestricted user card pack is outside TD's S25 pool", CardDatabase.get_card(&"mod_unused_cards_fixture_extra_icon").season == Constants.Season.MOD and not TDRunSession.has_td_mods())

func _play_full_match(battle: TDBattleController) -> void:
	var engine: TDEngine = battle._engine
	engine.match_rng.seed = 1729
	var probe := Probe.new()
	var icons: Array[CardDefinition] = []
	var specials: Array[CardDefinition] = []
	for card: CardDefinition in engine.loadout:
		if card.card_class == Constants.CardClass.ICON: icons.append(card)
		else: specials.append(card)
	icons.sort_custom(func(a: CardDefinition, b: CardDefinition) -> bool: return probe.offensive_score(a) > probe.offensive_score(b))
	for tick: int in 108000:
		if engine.game_over: break
		var count: int = engine.icon_count()
		if count < icons.size() and engine.essence >= engine.next_tower_cost(): engine.try_place_tower(probe.choose_cell(engine, icons[count]), icons[count])
		if engine.can_start_wave() and not engine.is_wave_active(): engine.start_next_wave()
		if tick % 15 == 0 and (count == icons.size() or engine.base_hp <= 10): probe.cast_available(engine, specials)
		engine.update(1.0 / 30.0)
	print("Harbor full run: ", {"won": engine.won, "wave": engine.wave_index + 1, "hp": engine.base_hp, "stars": engine.compute_stars(), "cell_size": engine.cell_size})
	check("full 30-wave Harbor match wins through production combat", engine.won and engine.get_run_summary().cleared_waves == 30 and engine.compute_stars() == 3)
	probe.free()
