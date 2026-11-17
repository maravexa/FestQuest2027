extends Node
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Store = preload("res://shared/util/profile_json.gd")
const Core = preload("res://shared/progression/core_campaign_rewards.gd")
const Policy = preload("res://shared/progression/core_reward_policy.gd")
const Opponents = preload("res://icons_td/scripts/data/td_opponent_catalog.gd")
const Spoils = preload("res://icons_td/scripts/data/td_spoils.gd")
var failures := 0
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func frames(count: int = 8) -> void:
	for _i in count: await get_tree().process_frame
func _ready() -> void:
	if not Guard.require_isolated("TD spoils restart"): AudioMgr.request_quit(2); return
	run.call_deferred()
func run() -> void:
	var phase := "prepare"
	var cut := 0
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--phase="): phase = arg.trim_prefix("--phase=")
		if arg.begins_with("--cut="): cut = arg.trim_prefix("--cut=").to_int()
	if phase == "prepare": await prepare(cut)
	else: await recover(cut)
	print("TD SPOILS RESTART: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
func prepare(cut: int) -> void:
	ProfileMgr.create_profile("TD spoils cut %d" % cut, "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	check(FileAccess.file_exists(ProfileMgr.get_profile_path(IconsTDSaveManager.FILE_NAME)), "new profile initializes TD storage once before further mutations")
	var owner := str(ProfileMgr.get_profile_id())
	var map := Opponents.apply_to_map(TDLevelLibrary.get_level(IconsTDSaveManager.CAMPAIGN_IDS[3]), &"mg_alchemist_cadence")
	var session := TDRunSession.new()
	session.begin(map.id, "campaign", false, false, map.opponent_id)
	var run := session.get_provenance()
	var result := session.settle(true, 3, {"forfeited": false, "highest_wave": 10})
	check(result.saved and result.qualified, "real qualified run saves progression")
	var plan := IconsTDSaveManager.spoils_plan(run)
	check(plan.spins.size() == Policy.TIER_SPINS[3] and plan.cursor == 0, "win freezes policy allowance with progression")
	var frozen := Core.freeze("icons_td:" + str(run.run_id), {"season": map.season}, Opponents.spoils_cards(map.opponent_id), map.tier)
	check(plan.spins == frozen, "TD uses exact shared deterministic resolver")
	var card := {"kind": "card", "card": "tf_scraphopper", "faces": ["tf_scraphopper", "tf_scraphopper", "tf_scraphopper"]}
	var faces := ["tf_scraphopper", "tf_scraphopper", "tf_scraphopper"]
	var locked: Array = Array(StatsMgr.locked_collectables())
	var art := ""
	for path: String in locked:
		if not path.begins_with("skin:"): art = path; break
	var skin := "skin:" + str(CardSkinMgr.EARNED_SKINS[0])
	check(not art.is_empty(), "fixture has an authored collectible")
	# Force every participant on an otherwise real, durable five-spin entitlement.
	var candidate: Dictionary = IconsTDSaveManager._state.duplicate(true)
	candidate.spoils_runs[run.run_id].spins = [card, {"kind": "art", "path": skin, "faces": [skin,skin,skin]}, {"kind": "art", "path": art, "faces": [art,art,art]}, {"kind": "jackpot", "faces": faces}, {"kind": "none", "faces": faces}]
	check(IconsTDSaveManager._commit(candidate), "fixture preserves validated entitlement")
	var fixture := {"run": run, "money": CurrencyMgr.get_currency("doubloons"), "cards": CardCollectionMgr.get_owned_count(&"tf_scraphopper"), "art": art, "skin": skin}
	check(Store.write("user://td-spoils-fixture.json", fixture) == OK, "restart oracle persists")
	if cut == 7:
		check(IconsTDSaveManager.settle_spoils(run, 2) == OK and IconsTDSaveManager.spoils_plan(run).cursor == 2, "partial presentation flush saves cursor with prizes")
		check(ProfileArchive.export_archive("user://td-spoils-test.iconsprofile", owner).ok, "archive exports partially collected frozen plan")
		return
	if cut == 5:
		# Process ends with an unpresented plan, exactly as a close before animation.
		return
	if cut == 6:
		var overlay := preload("res://icons_td/scripts/ui/td_result_overlay.gd").new()
		add_child(overlay)
		overlay.setup(true, {"context": &"td_play", "tabbed": true})
		overlay.configure_spoils(run, 3)
		overlay.slot_machine.spin_all()
		await get_tree().create_timer(0.05).timeout
		check(overlay.slot_machine.is_spinning(), "process interruption occurs mid-animation")
		# _exit_tree is not a crash boundary; terminate before it can flush.
		check(IconsTDSaveManager.spoils_plan(run).cursor == 0, "animation performs no reward writes")
		overlay._run.clear()
		return
	var files := [CardCollectionMgr.COLLECTION_FILE, CardSkinMgr.SKINS_FILE, StatsMgr.STATS_FILE, IconsTDSaveManager.FILE_NAME, CurrencyMgr.CURRENCY_FILE]
	var blocker := ProfileMgr.get_profile_path(files[cut]) + ".tmp"
	DirAccess.make_dir_recursive_absolute(blocker)
	check(IconsTDSaveManager.settle_spoils(run, 5) != OK, "interruption reports failure at " + files[cut])
	check(FileAccess.file_exists(ProfileMgr.get_profile_path(Store.JOURNAL)), "whole batch remains in recoverable journal")
	DirAccess.remove_absolute(blocker)
func recover(cut: int) -> void:
	var loaded := Store.read("user://td-spoils-fixture.json")
	check(loaded.error == OK, "restart oracle loads")
	var fixture: Dictionary = loaded.data
	var run: Dictionary = fixture.run
	check(ProfileMgr.switch_profile(run.profile_id), "restart loads initiating profile")
	var plan := IconsTDSaveManager.spoils_plan(run)
	check(not plan.is_empty(), "frozen plan survives restart")
	if cut >= 5:
		check(plan.cursor == (2 if cut == 7 else 0), "unpresented/interrupted/partial animation preserves exact cursor")
		var main: TDMainController = load("res://icons_td/scenes/td_main.tscn").instantiate()
		add_child(main)
		await frames()
		main._on_campaign_pressed()
		check(is_instance_valid(main._recovered_spoils), "existing Campaign route opens pending spoils")
		var overlay = main._recovered_spoils
		check(overlay.slot_machine.custom_spin_provider.is_valid(), "recovered production machine presents frozen outcomes")
		overlay._continue_btn.pressed.emit()
		await overlay.slot_machine.finished
		check(overlay._claimed, "real Spin All completes atomic payout")
		main.queue_free()
		await frames()
	check(IconsTDSaveManager.settle_spoils(run, 5) == OK, "same batch retries safely")
	check(CurrencyMgr.get_currency("doubloons") == int(fixture.money) + Policy.JACKPOT_DOUBLOONS, "exact jackpot credit once")
	check(CurrencyMgr.get_gameplay_doubloons() == Policy.JACKPOT_DOUBLOONS, "qualified TD earnings recover exactly once with jackpot receipt")
	check(CardCollectionMgr.get_owned_count(&"tf_scraphopper") == int(fixture.cards) + 1, "exact inventory credit once")
	check(StatsMgr.serialize().unlocked_collectables.has(fixture.art), "collectible shares transaction")
	check(CardSkinMgr.serialize().unlocked_skins.has(str(fixture.skin).trim_prefix("skin:")), "skin shares transaction")
	check(IconsTDSaveManager.spoils_plan(run).cursor == 5 and IconsTDSaveManager.pending_spoils().is_empty(), "cursor and retirement survive restart")
	check(IconsTDSaveManager.settle_spoils(run, 5) == OK and CurrencyMgr.get_currency("doubloons") == int(fixture.money) + 1000, "repeated completion cannot duplicate rewards")
	ProfileMgr.create_profile("foreign TD spoils", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	var foreign := CurrencyMgr.get_currency("doubloons")
	check(IconsTDSaveManager.settle_spoils(run, 5) != OK and CurrencyMgr.get_currency("doubloons") == foreign, "foreign profile cannot collect or redirect payout")
	ProfileMgr.switch_profile(run.profile_id)
	if cut == 7:
		check(ProfileArchive.import_archive("user://td-spoils-test.iconsprofile").ok, "actual archive restores partially collected profile")
		var restored_run: Dictionary = run.duplicate(true)
		restored_run.profile_id = ProfileMgr.get_profile_id()
		check(IconsTDSaveManager.spoils_plan(restored_run).cursor == 2, "actual import retains committed partial cursor")
		check(IconsTDSaveManager.settle_spoils(restored_run, 5) == OK and CurrencyMgr.get_currency("doubloons") == int(fixture.money) + 1000 and CardCollectionMgr.get_owned_count(&"tf_scraphopper") == int(fixture.cards) + 1, "import completes remaining prizes without duplicating earlier card")
		ProfileMgr.switch_profile(run.profile_id)
	# Unknown versions and malformed plans are preserved byte-for-byte and block writes.
	var path := ProfileMgr.get_profile_path(IconsTDSaveManager.FILE_NAME)
	var document: Dictionary = Store.read(path).data
	var bad: Dictionary = document.duplicate(true)
	bad.spoils_runs[run.run_id].version = 99
	check(Store.write(path, bad) == OK, "future-version fixture staged")
	var before := FileAccess.get_file_as_bytes(path)
	IconsTDSaveManager.reload_from_disk()
	check(not IconsTDSaveManager.set_deck([]) and FileAccess.get_file_as_bytes(path) == before, "future reward plan blocks writes without destroying bytes")
	check(Store.write(path, document) == OK, "fixture restored")
	IconsTDSaveManager.reload_from_disk()
	var legacy: Dictionary = document.duplicate(true)
	legacy.spoils_runs.legacy_claimed = {"claimed": true}
	legacy.spoils_runs.legacy_unclaimed = {"claimed": false}
	check(IconsTDSaveManager._commit(legacy), "legacy claimed and unclaimed flags remain valid")
	check(IconsTDSaveManager.pending_spoils().is_empty(), "legacy flags do not invent opponent context or spins")
	# Archive rebinding changes the owner only, never reward identities/outcomes.
	var stage := "user://td-spoils-import"
	DirAccess.make_dir_recursive_absolute(stage)
	check(Store.write(stage.path_join(IconsTDSaveManager.FILE_NAME), document) == OK and IconsTDSaveManager.rebind_imported_document(stage, "restored-owner"), "TD archive document validates and rebinds")
	var imported: Dictionary = Store.read(stage.path_join(IconsTDSaveManager.FILE_NAME)).data
	check(imported.profile_id == "restored-owner" and imported.spoils_runs[run.run_id].run.profile_id == "restored-owner" and imported.spoils_runs[run.run_id].spins == document.spoils_runs[run.run_id].spins and imported.spoils_runs[run.run_id].transaction == document.spoils_runs[run.run_id].transaction, "archive preserves outcomes, cursor and transaction identity")
