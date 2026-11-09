extends Node
const Rewards = preload("res://icons_tcg/scripts/persistence/tcg_campaign_rewards.gd")
const Settlement = preload("res://icons_tcg/scripts/persistence/tcg_match_settlement.gd")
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
	if "--recover" not in OS.get_cmdline_user_args():
		var fixtures := []
		var art := ""
		for entries: Array in ConceptArtLibrary.list_entries_by_season().values():
			if not entries.is_empty():
				art = str(entries[0].path)
				break
		for kind: String in ["card", "art", "skin", "jackpot", "none"]:
			ProfileMgr.create_profile("Campaign restart " + kind, "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
			var spin := {"kind": kind, "faces": ["tf_scraphopper", "tf_scraphopper", "tf_scraphopper"]}
			if kind == "card": spin.card = "tf_scraphopper"
			if kind in ["art", "skin"]:
				spin.kind = "art"
				spin.path = art if kind == "art" else "skin:conceptart"
				spin.faces = [spin.path, spin.path, spin.path]
			var terminal := {"version": 1, "result": "victory", "reward": 20, "eligible": true, "currency_id": "doubloons", "stats": {}, "campaign": {"tier": "common", "season": Constants.Season.S25, "faction": 0, "multiplier": 0.5}, "spins": [spin]}
			var fixture := {"profile": str(ProfileMgr.get_profile_id()), "session": "campaign-" + kind, "terminal": terminal, "kind": kind, "before": CurrencyMgr.get_currency("doubloons"), "cards": CardCollectionMgr.get_owned_count(&"tf_scraphopper")}
			check(kind + " match progression commits", Settlement.settle(fixture.profile, fixture.session, terminal).error == OK and StatsMgr.get_campaign_wins("common") == 1)
			# Currency is last in the profile transaction: earlier collection/art/skin and cursor
			# participants may already exist when we interrupt. Publication must wait.
			var blocker := ProfileMgr.get_profile_path(CurrencyMgr.CURRENCY_FILE) + ".tmp"
			DirAccess.make_dir_recursive_absolute(blocker)
			check(kind + " interrupted claim reports failure", Rewards.claim(fixture.profile, fixture.session, terminal, 0).error != OK)
			check(kind + " committed journal remains", FileAccess.file_exists(ProfileMgr.get_profile_path(ProfileJSON.JOURNAL)))
			DirAccess.remove_absolute(blocker)
			fixtures.append(fixture)
		check("restart metadata persists", ProfileJSON.write("user://campaign_restart.json", {"fixtures": fixtures}) == OK)
	else:
		var fixtures: Array = ProfileJSON.read("user://campaign_restart.json").data.fixtures
		for fixture: Dictionary in fixtures:
			check(str(fixture.kind) + " profile reload", ProfileMgr.switch_profile(fixture.profile))
			var result := Rewards.claim(fixture.profile, fixture.session, fixture.terminal, 0)
			check(str(fixture.kind) + " interrupted claim replays receipt", result.error == OK and result.get("replayed", false) and int(result.get("claimed", -1)) == 1)
			var expected: int = int(fixture.before) + 20 + (1000 if fixture.kind == "jackpot" else 0)
			check(str(fixture.kind) + " exact currency and progression", CurrencyMgr.get_currency("doubloons") == expected and StatsMgr.get_campaign_wins("common") == 1)
			if fixture.kind == "card": check("one card after restart", CardCollectionMgr.get_owned_count(&"tf_scraphopper") == int(fixture.cards) + 1)
			if fixture.kind == "art": check("gallery unlocked after restart", StatsMgr.is_collectable_unlocked(fixture.terminal.spins[0].path))
			if fixture.kind == "skin": check("skin unlocked after restart", CardSkinMgr.is_skin_unlocked(&"conceptart"))
			check(str(fixture.kind) + " duplicate cursor no second currency", Rewards.claim(fixture.profile, fixture.session, fixture.terminal, 0).error == OK and CurrencyMgr.get_currency("doubloons") == expected)
			var document: Dictionary = ProfileJSON.read(ProfileMgr.get_profile_path(Settlement.RECEIPTS_FILE)).data
			var future: Dictionary = document.duplicate(true)
			future.version = 999
			ProfileJSON.write(ProfileMgr.get_profile_path(Settlement.RECEIPTS_FILE), future)
			check("future receipt schema fails closed", Rewards.progress(fixture.profile, fixture.session, fixture.terminal).error != OK)
			ProfileJSON.write(ProfileMgr.get_profile_path(Settlement.RECEIPTS_FILE), document)
			check("wrong profile callback denied", Rewards.claim("wrong-profile", fixture.session, fixture.terminal, 0).error == ERR_UNAUTHORIZED)
		var before_loss := CurrencyMgr.get_currency("doubloons")
		var defeat := {"version": 1, "result": "defeat", "reward": -10, "eligible": true, "currency_id": "doubloons", "stats": {}, "campaign": {"tier": "common", "season": Constants.Season.S25, "faction": 0, "multiplier": 0.5}, "spins": []}
		CurrencyMgr.set_doubloons(3)
		var lost := Settlement.settle(str(ProfileMgr.get_profile_id()), "spent-before-loss", defeat)
		check("pending loss clamps to remaining balance", lost.error == OK and lost.reward == -3 and CurrencyMgr.get_currency("doubloons") == 0)
		CurrencyMgr.set_doubloons(before_loss)
		lost = Settlement.settle(str(ProfileMgr.get_profile_id()), "spent-before-loss", defeat)
		check("penalty replay uses actual receipt delta", lost.error == OK and lost.reward == -3 and CurrencyMgr.get_currency("doubloons") == before_loss and StatsMgr.get_campaign_losses("common") == 1)
	print("TCG CAMPAIGN RESTART: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
