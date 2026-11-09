extends Node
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
	var recover := "--recover" in OS.get_cmdline_user_args()
	if not recover:
		ProfileMgr.create_profile("Settlement restart fixture", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
		var terminal := {"version": 1, "result": "victory", "reward": 47, "eligible": true, "currency_id": "doubloons", "stats": {"player_healing": 7, "player_damage_by_element": {"1": 12}}}
		var fixture := {"profile": str(ProfileMgr.get_profile_id()), "before": CurrencyMgr.get_currency("doubloons"), "session": "restart-fixture", "terminal": terminal}
		check("fixture metadata persists", ProfileJSON.write("user://settlement_fixture.json", fixture) == OK)
		var blocker := ProfileMgr.get_profile_path(CurrencyMgr.CURRENCY_FILE) + ".tmp"
		DirAccess.make_dir_recursive_absolute(blocker)
		var result := Settlement.settle(fixture.profile, fixture.session, terminal)
		check("partial participant commit reports failure", result.error != OK)
		check("committed recovery journal remains", FileAccess.file_exists(ProfileMgr.get_profile_path(ProfileJSON.JOURNAL)))
		check("partial commit does not publish live stats", StatsMgr.get_current_win_streak() == 0 and StatsMgr.get_total_healing() == 0)
		DirAccess.remove_absolute(blocker)
	else:
		var loaded := ProfileJSON.read("user://settlement_fixture.json")
		check("restart fixture loads", loaded.error == OK)
		var fixture: Dictionary = loaded.data
		check("profile identity survives process restart", str(ProfileMgr.get_profile_id()) == str(fixture.profile))
		var result := Settlement.settle(fixture.profile, fixture.session, fixture.terminal)
		check("new process completes same transaction", result.error == OK and result.replayed)
		check("restart credits one payout", CurrencyMgr.get_currency("doubloons") == int(fixture.before) + 47)
		check("restart applies stats exactly once", StatsMgr.get_current_win_streak() == 1 and StatsMgr.get_total_healing() == 7 and int(StatsMgr.get_damage_dealt_by_element().get(1, 0)) == 12)
		result = Settlement.settle(fixture.profile, fixture.session, fixture.terminal)
		check("repeated receipt is idempotent", result.error == OK and CurrencyMgr.get_currency("doubloons") == int(fixture.before) + 47 and StatsMgr.get_current_win_streak() == 1)
		var changed: Dictionary = fixture.terminal.duplicate(true)
		changed.reward = 48
		check("changed outcome cannot reuse receipt", Settlement.settle(fixture.profile, fixture.session, changed).error != OK)
		var defeat := {"version": 1, "result": "defeat", "reward": 0, "eligible": true, "currency_id": "doubloons", "stats": {}}
		check("defeat settles zero payout and resets streak", Settlement.settle(fixture.profile, "defeat-fixture", defeat).error == OK and StatsMgr.get_current_win_streak() == 0 and CurrencyMgr.get_currency("doubloons") == int(fixture.before) + 47)
		var sandbox := defeat.duplicate(true)
		sandbox.eligible = false
		sandbox.stats = {"player_healing": 999}
		check("ineligible result cannot add statistics", Settlement.settle(fixture.profile, "sandbox-fixture", sandbox).error == OK and StatsMgr.get_total_healing() == 7)
	print("TCG SETTLEMENT RESTART: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
