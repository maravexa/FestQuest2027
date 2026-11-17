extends Node
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Store = preload("res://shared/util/profile_json.gd")
const Settlement = preload("res://icons_tcg/scripts/persistence/tcg_match_settlement.gd")
var failures := 0
var events: Array = []
var publish_order: Array = []
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func frames() -> void:
	for _i in 6: await get_tree().process_frame
func _ready() -> void:
	if not Guard.require_isolated("Core achievements"): AudioMgr.request_quit(2); return
	run.call_deferred()
func run() -> void:
	ProfileMgr.create_profile("Core achievements", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	await frames()
	var owner := str(ProfileMgr.get_profile_id())
	AchievementMgr.achievement_unlocked.connect(func(id: StringName, _title: String, _description: String) -> void: events.append([str(ProfileMgr.get_profile_id()),str(id)]); publish_order.append("unlock:"+str(id)))
	AchievementMgr.achievements_changed.connect(func() -> void: publish_order.append("changed"))
	check(AchievementMgr.get_game_order()[0] == &"core", "Core is an explicit first category")
	check(AchievementMgr.game_for(&"commoner") == &"core" and AchievementMgr.game_for(&"card_collector") == &"core" and AchievementMgr.game_for(&"first_blood") == &"icons_tcg", "shared collection moves without rekeying game-specific unlocks")
	var ids := {}
	for entry: Dictionary in AchievementMgr.ROSTER:
		check(not ids.has(str(entry.id)), "unique achievement " + str(entry.id))
		ids[str(entry.id)] = true
		if entry.id in ["empire_campaign_win", "arena_campaign_win", "brawl_campaign_win"]: check(not str(entry.description).to_lower().contains("campaign"), "legacy ID describes a real playable mode")

	for entry: Dictionary in AchievementMgr.ROSTER:
		var texture: Texture2D = AchievementMgr.get_icon_texture(entry.id)
		check(texture != null and texture.get_size() == Vector2(512,512), "optimized runtime art " + str(entry.id))
	for pair: Array in [["empire", EmpireIconSaveManager], ["arena", IconArenaSaveManager], ["brawl", IconBrawlSaveManager]]:
		var manager: Node = pair[1]
		var practice: Dictionary = manager.begin_run(&"achievement-practice", true)
		manager.settle_run(practice, true)
		check(not AchievementMgr.is_unlocked(StringName(str(pair[0])+"_campaign_win")), "practice excludes " + str(pair[0]) + " achievements")
		for index: int in 50:
			var run: Dictionary = manager.begin_run(&"achievement-qualified")
			var result: Dictionary = manager.settle_run(run, true)
			if not result.saved or not result.qualified: check(false, "qualified result persists")
			if index in [4,9,49]: check(AchievementMgr.is_unlocked(StringName(str(pair[0])+"_victories_"+str(index+1))), "qualified threshold " + str(pair[0]) + " " + str(index+1))
		check(AchievementMgr.is_unlocked(StringName(str(pair[0])+"_battles_10")), "qualified results unlock " + str(pair[0]) + " participation")
	check(AchievementMgr.is_unlocked(&"core_two_games") and AchievementMgr.is_unlocked(&"core_three_games"), "Core variety uses committed wins in distinct real games")
	var quick := TDRunSession.new()
	quick.begin(IconsTDSaveManager.CAMPAIGN_IDS[0], "quickplay")
	quick.settle(true, 3, {})
	check(not AchievementMgr.is_unlocked(&"td_campaign_win"), "TD Quick Play cannot grant Campaign achievements")
	for _n: int in 25:
		var session := TDRunSession.new()
		session.begin(IconsTDSaveManager.CAMPAIGN_IDS[0], "campaign")
		session.settle(true, 3, {})
	check(AchievementMgr.is_unlocked(&"td_victories_25"), "25 qualified TD wins unlock veteran milestone")
	events.clear()
	publish_order.clear()
	var path := ProfileMgr.get_profile_path(AchievementMgr.ACHIEVEMENTS_FILE)
	var old := {"unlocked": ["sabrina","first_blood","arena_campaign_win","mod:hidden:earned"],"mod_progress":{"mod:hidden:match":7},"extension":{"opaque":"preserved"}}
	check(Store.write(path, old) == OK, "legacy fixture staged")
	AchievementMgr.reload_from_disk()
	check(AchievementMgr.is_unlocked(&"sabrina") and AchievementMgr.is_unlocked(&"bewitched") and AchievementMgr.is_unlocked(&"mod:hidden:earned"), "aliases and unavailable/mod unlocks survive load")
	check(events.is_empty(), "loading old progress produces no duplicate notification")
	var blocker := path + ".tmp"
	DirAccess.make_dir_recursive_absolute(blocker)
	var before := FileAccess.get_file_as_bytes(path)
	check(not AchievementMgr.force_unlock(&"frosty") and not AchievementMgr.is_unlocked(&"frosty") and events.is_empty() and FileAccess.get_file_as_bytes(path) == before, "failed unlock write changes neither memory, bytes nor notifications")
	DirAccess.remove_absolute(blocker)
	check(AchievementMgr.force_unlock(&"frosty"), "successful retry persists unlock")
	check(publish_order == ["unlock:frosty","changed"], "durable unlock retains individual-before-summary event order")
	var saved: Dictionary = Store.read(path).data
	check(saved.unlocked.has("mod:hidden:earned") and saved.mod_progress["mod:hidden:match"] == 7 and saved.extension.opaque == "preserved", "mutation preserves hidden progress and opaque fields")
	check(saved.unlocked.has("bewitched") and events.size() == 1 and not AchievementMgr.force_unlock(&"frosty") and events.size() == 1, "legacy migration and repeated unlock are idempotent")
	check(CurrencyMgr.get_gameplay_doubloons() == 0, "starting money is not gameplay earnings")
	CurrencyMgr.add_doubloons(10000,"refund")
	CurrencyMgr.set_doubloons(20000)
	check(CurrencyMgr.get_gameplay_doubloons() == 0, "generic credits, refunds and developer funds are excluded")
	check(CurrencyMgr.apply_profile_transaction("qualified-test:v1",1000,{},owner,false,false,"Qualified match","icons_and_minions","doubloons",1000) == OK, "explicit qualified payout commits with its receipt")
	await frames()
	check(CurrencyMgr.get_gameplay_doubloons() == 1000 and AchievementMgr.is_unlocked(&"core_earn_1000"), "committed qualifying earnings unlock the Core milestone")
	check(CurrencyMgr.apply_profile_transaction("qualified-test:v1",1000,{},owner,false,false,"Qualified match","icons_and_minions","doubloons",1000) == OK and CurrencyMgr.get_gameplay_doubloons() == 1000, "duplicate payout cannot duplicate gameplay earnings")
	var snap := CurrencyMgr.serialize()
	snap.gameplay_earnings.doubloons = 500000
	CurrencyMgr.deserialize(snap)
	check(CurrencyMgr.get_gameplay_doubloons() == 1000, "slot data cannot invent or roll back profile-owned earned totals")
	var terminal := {"version":1,"result":"victory","reward":20,"eligible":true,"earnings_eligible":false,"currency_id":"doubloons","stats":{}}
	check(Settlement.settle(owner,"assisted-earnings",terminal).error == OK and CurrencyMgr.get_gameplay_doubloons() == 1000, "assisted terminal does not earn Core credits")
	terminal.earnings_eligible = true
	check(Settlement.settle(owner,"qualified-earnings",terminal).error == OK and CurrencyMgr.get_gameplay_doubloons() == 1020, "qualified production settlement counts actual positive payment")
	terminal.erase("earnings_eligible")
	check(Settlement.settle(owner,"legacy-earnings",terminal).error == OK and CurrencyMgr.get_gameplay_doubloons() == 1020, "unproven legacy terminal is paid without fabricated earnings history")
	var money := CurrencyMgr.get_doubloons_raw()
	check(CurrencyMgr.apply_profile_transaction("invalid-earnings",1,{},owner,false,false,"","icons_and_minions","doubloons",2) != OK and CurrencyMgr.get_doubloons_raw() == money, "earnings cannot exceed the actual positive credit")
	var popup := AchievementPopup.new()
	add_child(popup)
	AchievementMgr.force_unlock(&"sparky")
	check(popup._showing and is_instance_valid(popup._active_wrapper), "committed unlock can present its art")
	ProfileMgr.create_profile("Other Core achievements", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	await frames()
	check(CurrencyMgr.get_gameplay_doubloons() == 0 and not AchievementMgr.is_unlocked(&"core_earn_1000") and not AchievementMgr.is_unlocked(&"frosty"), "deferred callbacks cannot transfer achievements or earnings to another profile")
	check(not popup._showing and popup._queue.is_empty() and popup._active_wrapper == null, "profile switch removes visible and queued outgoing notifications")
	ProfileMgr.switch_profile(owner)
	await frames()
	check(AchievementMgr.is_unlocked(&"frosty") and CurrencyMgr.get_gameplay_doubloons() == 1020, "switching back restores exact owned state")
	var document: Dictionary = Store.read(path).data
	var unsupported := document.duplicate(true)
	unsupported.version = 99
	Store.write(path,unsupported)
	before = FileAccess.get_file_as_bytes(path)
	var count := events.size()
	check(not AchievementMgr.force_unlock(&"shredder") and FileAccess.get_file_as_bytes(path) == before and events.size() == count, "unsupported achievement documents remain byte-preserved and silent")
	Store.write(path,document)
	AchievementMgr.reload_from_disk()

	ProfileMgr.set_profile_picture(&"achievement:bewitched")
	check(ProfileArchive.export_archive("user://core-earnings.iconsprofile").ok, "profile archive exports earned counter and stable avatar")
	check(ProfileArchive.import_archive("user://core-earnings.iconsprofile").ok, "actual profile archive restores")
	await frames()
	check(CurrencyMgr.get_gameplay_doubloons()==1020 and AchievementMgr.is_unlocked(&"frosty") and ProfileMgr.get_profile_picture()==&"achievement:bewitched", "archive preserves earnings, unlocks and avatar without inference")
	ProfileMgr.create_profile("Legacy earnings", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	var currency_path := ProfileMgr.get_profile_path(CurrencyMgr.CURRENCY_FILE)
	var legacy := CurrencyMgr.serialize()
	legacy.erase("gameplay_earnings")
	legacy.lifetime_doubloons=999999
	Store.write(currency_path,legacy)
	CurrencyMgr.reload_from_disk()
	await frames()
	check(CurrencyMgr.get_gameplay_doubloons()==0 and not AchievementMgr.is_unlocked(&"core_earn_1000"), "legacy balance and lifetime history never invent qualified earnings")
	var future := legacy.duplicate(true)
	future.gameplay_earnings={"version":99,"doubloons":5000}
	Store.write(currency_path,future)
	before=FileAccess.get_file_as_bytes(currency_path)
	CurrencyMgr.reload_from_disk()
	CurrencyMgr.add_doubloons(1,"invalid future earnings")
	check(FileAccess.get_file_as_bytes(currency_path)==before and CurrencyMgr.get_gameplay_doubloons()==0, "future earnings schema blocks writes and false progress without data loss")
	Store.write(currency_path,legacy)
	CurrencyMgr.reload_from_disk()
	popup.queue_free()
	await frames()
	print("CORE ACHIEVEMENTS: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL",failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
