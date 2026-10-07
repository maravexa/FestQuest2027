## Real profile persistence and run settlement checks. Requires disposable XDG storage.
extends Node

const Session = preload("res://icons_td/scripts/data/td_run_session.gd")
const STARTER: String = "res://shared/data/decks/s25_starter_decks/trashfighters.tres"
@export var restart_stage: int = 0
var failures: int = 0

func check(label: String, condition: bool) -> void:
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures += 1

func _ready() -> void:
	await get_tree().process_frame
	var root_path: String = OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root_path.is_empty() or not OS.get_user_data_dir().begins_with(root_path + "/"):
		check("disposable user-data root is required", false)
		get_tree().quit(1)
		return
	if restart_stage == 2:
		_restart_read()
	elif ProfileMgr.has_profile():
		check("writer starts without an existing profile", false)
	elif restart_stage == 1:
		_restart_write()
	else:
		_profiles_and_settlement()
	await get_tree().process_frame
	var marker: String = "TD PROGRESS RESTART" if restart_stage == 2 else ("TD PROGRESS WRITE" if restart_stage == 1 else "TD PROGRESS")
	print("%s: %s (%d failures)" % [marker, "PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func session(level: StringName = &"td_l1_harbor_approach", mode: String = "campaign", developer: bool = false, modded: bool = false, opponent: StringName = &"il_empress_rachel") -> RefCounted:
	var run := Session.new()
	run.begin(level, mode, developer, modded, opponent)
	return run

func _profiles_and_settlement() -> void:
	ProfileMgr.create_profile("TD fixture A", STARTER)
	var a: String = ProfileMgr.get_profile_id()
	var released: RefCounted = session()
	var weak: WeakRef = weakref(released)
	released = null
	check("global provenance signals do not retain finished session objects", weak.get_ref() == null)
	var cards: Array[StringName] = TDRosterPolicy.starter_ids()
	check("owned starter roster exists", not cards.is_empty())
	check("roster save succeeds", IconsTDSaveManager.set_deck(cards))
	var run := session()
	var provenance: Dictionary = run.get_provenance()
	ProfileMgr.create_profile("TD fixture B", STARTER)
	var b: String = ProfileMgr.get_profile_id()
	check("new profile starts with empty TD roster and progress", IconsTDSaveManager.get_deck().is_empty() and IconsTDSaveManager.get_cleared_count() == 0)
	check("cross-profile settlement rejected", not run.settle(true, 2, {"boss_kills": 7}).saved)
	check("wrong profile receives no counters or achievement", IconsTDSaveManager.get_stat("boss_kills") == 0 and not AchievementMgr.is_unlocked(&"td_campaign_win"))
	DevTools.set_dev_tools_enabled(true)
	DevTools.set_dev_tools_enabled(false)
	check("other profile developer toggles do not contaminate origin", not run.get_provenance().developer)
	check("switch to owner succeeds", ProfileMgr.switch_profile(a))
	check("owner roster reloads", IconsTDSaveManager.get_deck() == cards)
	var result: Dictionary = run.settle(false, 0, {"boss_kills": 999})
	check("retry save keeps first terminal result", result.saved and result.qualified and IconsTDSaveManager.get_stars(&"td_l1_harbor_approach") == 2 and IconsTDSaveManager.get_stat("boss_kills") == 7)
	check("first qualified win unlocks Tower Defender", AchievementMgr.is_unlocked(&"td_campaign_win"))
	IconsTDSaveManager.reload_from_disk()
	check("disk reload preserves committed stars and roster", IconsTDSaveManager.get_stars(&"td_l1_harbor_approach") == 2 and IconsTDSaveManager.get_deck() == cards)
	result = IconsTDSaveManager.settle_run(provenance, true, 3, {"boss_kills": 999})
	check("durable run ledger rejects duplicate after reload", result.duplicate and IconsTDSaveManager.get_campaign_wins(&"td_l1_harbor_approach") == 1 and int(IconsTDSaveManager.get_opponent_result(&"td_l1_harbor_approach", &"il_empress_rachel").wins) == 1 and IconsTDSaveManager.get_stat("boss_kills") == 7 and IconsTDSaveManager.get_stars(&"td_l1_harbor_approach") == 2)
	var retry: RefCounted = run.retry()
	check("Retry has a fresh run ID and same origin and opponent", retry.get_provenance().run_id != provenance.run_id and retry.get_provenance().profile_id == a and retry.get_provenance().opponent_id == "il_empress_rachel")
	check("campaign losses count boss kills", retry.settle(false, 0, {"boss_kills": 1}).saved and IconsTDSaveManager.get_stat("boss_kills") == 8)
	for excluded: RefCounted in [session(&"td_l2_market_row", "quickplay"), session(&"td_l2_market_row", "campaign", true), session(&"td_l2_market_row", "campaign", false, true), session(&"mod_fixture_map")]:
		result = excluded.settle(true, 3, {"boss_kills": 999})
		check("practice/developer/custom run is unqualified", result.saved and not result.qualified)
	check("excluded runs cannot unlock second map or increase counters", IconsTDSaveManager.get_stars(&"td_l2_market_row") == 0 and IconsTDSaveManager.get_stat("boss_kills") == 8)
	var toggled := session(&"td_l2_market_row")
	DevTools.set_dev_tools_enabled(true)
	DevTools.set_dev_tools_enabled(false)
	check("tool visibility alone preserves eligibility", toggled.settle(false, 0, {}).qualified)
	var assisted := session()
	assisted.mark_developer()
	check("actual developer assistance disqualifies the attempt", not assisted.settle(true, 3, {}).qualified)
	_atomic_failure()
	_legacy_imports(cards)
	_read_failure()
	_endless_progress()
	_achievement_thresholds()
	_new_achievements()
	check("switch to second profile succeeds", ProfileMgr.switch_profile(b))
	check("second profile remains independent", IconsTDSaveManager.get_deck().is_empty() and IconsTDSaveManager.get_cleared_count() == 0 and IconsTDSaveManager.get_stat("boss_kills") == 0 and not AchievementMgr.is_unlocked(&"td_campaign_win"))
	check("empty plugin payload does not import prior profile", IconsTDSaveManager.deserialize({}) and IconsTDSaveManager.get_cleared_count() == 0)
	check("deleting active profile switches TD to survivor", ProfileMgr.delete_profile(b) and ProfileMgr.get_profile_id() == a and IconsTDSaveManager.has_campaign_completion(3))
	check("deleting final profile clears TD session", ProfileMgr.delete_profile(a) and IconsTDSaveManager.get_deck().is_empty() and IconsTDSaveManager.get_cleared_count() == 0)

func _atomic_failure() -> void:
	var path: String = ProfileMgr.get_profile_path(IconsTDSaveManager.FILE_NAME)
	var before: String = FileAccess.get_file_as_string(path)
	var count: int = IconsTDSaveManager.get_stat("boss_kills")
	DirAccess.make_dir_absolute(path + ".tmp")
	var run := session()
	var result: Dictionary = run.settle(true, 3, {"boss_kills": 2})
	check("write failure is reported without success", not result.saved and not result.reason.is_empty())
	check("failed write keeps previous file and state", FileAccess.get_file_as_string(path) == before and IconsTDSaveManager.get_stat("boss_kills") == count and IconsTDSaveManager.get_stars(&"td_l1_harbor_approach") == 2)
	DirAccess.remove_absolute(path + ".tmp")
	DevTools.set_dev_tools_enabled(true)
	check("terminal provenance is frozen while save retries", not run.get_provenance().developer)
	check("fresh Retry remains eligible with tools visible", not run.retry().get_provenance().developer)
	DevTools.set_dev_tools_enabled(false)
	result = run.settle(false, 0, {"boss_kills": 999})
	check("same pending result commits exactly once after storage recovery", result.saved and IconsTDSaveManager.get_stat("boss_kills") == count + 2 and IconsTDSaveManager.get_stars(&"td_l1_harbor_approach") == 3)
	check("repeated UI settlement is idempotent", run.settle(true, 3, {}).duplicate and IconsTDSaveManager.get_stat("boss_kills") == count + 2)

func _legacy_imports(cards: Array[StringName]) -> void:
	var payload: Dictionary = {"deck": ["unknown_retained_card"], "cleared": {"td_l5_throne_siege": 99}}
	check("legacy import persists", IconsTDSaveManager.deserialize(payload))
	check("legacy clears preserved without campaign qualification", IconsTDSaveManager.get_legacy_clears().get("td_l5_throne_siege") == 99 and IconsTDSaveManager.get_stars(&"td_l5_throne_siege") == 0)
	check("displaced IDs recoverable, current roster intact", "unknown_retained_card" in IconsTDSaveManager.get_reserve_ids() and IconsTDSaveManager.get_deck() == cards)
	var snapshot: Dictionary = IconsTDSaveManager.serialize()
	snapshot["profile_id"] = "another_profile"
	snapshot["campaign_clears"]["td_l5_throne_siege"] = 3
	check("foreign snapshot is retained but cannot award campaign stars", IconsTDSaveManager.deserialize(snapshot) and IconsTDSaveManager.get_stars(&"td_l5_throne_siege") == 0)
	check("legacy direct clear does not prove Campaign victory", IconsTDSaveManager.record_clear(&"td_l5_throne_siege", 3) and not IconsTDSaveManager.is_cleared(&"td_l5_throne_siege"))
	var stale: Dictionary = IconsTDSaveManager.serialize()
	stale["campaign_clears"].clear()
	check("same-profile slot cannot roll back durable profile stars", IconsTDSaveManager.deserialize(stale) and IconsTDSaveManager.get_stars(&"td_l1_harbor_approach") == 3)

func _read_failure() -> void:
	var path: String = ProfileMgr.get_profile_path(IconsTDSaveManager.FILE_NAME)
	var original: String = FileAccess.get_file_as_string(path)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("{invalid")
	file.close()
	IconsTDSaveManager.reload_from_disk()
	check("corrupt file reports failure without inheriting session progress", not IconsTDSaveManager.get_last_error().is_empty() and IconsTDSaveManager.get_cleared_count() == 0)
	check("corrupt file cannot be overwritten by a new mutation", not IconsTDSaveManager.set_deck([]) and FileAccess.get_file_as_string(path) == "{invalid")
	file = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(original)
	file.close()
	IconsTDSaveManager.reload_from_disk()
	check("restored file recovers committed state", IconsTDSaveManager.get_stars(&"td_l1_harbor_approach") == 3 and IconsTDSaveManager.get_stat("boss_kills") == 10)

func _achievement_thresholds() -> void:
	check("Campaign Defender is retired; Complete Defense still requires all maps", not AchievementMgr.has_achievement(&"td_campaign_complete") and not AchievementMgr.is_unlocked(&"td_campaign_three_stars"))
	check("three-star clear unlocks Unbroken Defense", AchievementMgr.is_unlocked(&"td_three_star_clear"))
	for excluded: RefCounted in [session(&"td_l1_harbor_approach", "quickplay"), session(&"td_l1_harbor_approach", "campaign", true), session(&"td_l1_harbor_approach", "campaign", false, true)]:
		excluded.record_tower_level(4)
	check("practice and assisted live milestones cannot award Veteran", not AchievementMgr.is_unlocked(&"td_veteran_tower"))
	var live := session()
	live.record_tower_level(3)
	check("level three is below the live milestone", not AchievementMgr.is_unlocked(&"td_veteran_tower"))
	var path: String = ProfileMgr.get_profile_path(IconsTDSaveManager.FILE_NAME)
	DirAccess.make_dir_absolute(path + ".tmp")
	live.record_tower_level(4)
	check("failed live save cannot award Veteran", not AchievementMgr.is_unlocked(&"td_veteran_tower") and IconsTDSaveManager.get_stat("best_tower_level") == 0)
	DirAccess.remove_absolute(path + ".tmp")
	live.settle(false, 0, {"max_tower_level": 4})
	check("terminal settlement recovers a failed live milestone on a loss", AchievementMgr.is_unlocked(&"td_veteran_tower"))
	var loss := session()
	loss.settle(false, 0, {"boss_kills": 90, "max_tower_level": 4, "distinct_specials_cast": ["a", "b", "c", "d"], "max_special_kills": 5})
	check("100 boss kills including losses unlock Creep Reaper", IconsTDSaveManager.get_stat("boss_kills") == 100 and AchievementMgr.is_unlocked(&"td_icon_breaker"))
	check("one five-kill cast unlocks Concentrated Fire on a loss", AchievementMgr.is_unlocked(&"td_concentrated_fire"))
	check("Veteran Tower accepts losses; Prepared Caster still needs a win", AchievementMgr.is_unlocked(&"td_veteran_tower") and not AchievementMgr.is_unlocked(&"td_prepared_caster"))
	for id: StringName in IconsTDSaveManager.CAMPAIGN_IDS:
		session(id).settle(true, 3, {"max_tower_level": 4, "distinct_specials_cast": ["a", "a", "b", "c"]})
	check("four qualified three-star maps unlock Complete Defense", AchievementMgr.is_unlocked(&"td_campaign_three_stars"))
	check("level-four winning tower unlocks Veteran Tower", AchievementMgr.is_unlocked(&"td_veteran_tower"))
	check("duplicate Special IDs cannot satisfy four distinct casts", not AchievementMgr.is_unlocked(&"td_prepared_caster"))
	session().settle(true, 1, {"distinct_specials_cast": ["a", "b", "c", "d"]})
	check("four distinct casts in a win unlock Prepared Caster", AchievementMgr.is_unlocked(&"td_prepared_caster"))

func _restart_write() -> void:
	ProfileMgr.create_profile("TD restart A", STARTER)
	var a: String = ProfileMgr.get_profile_id()
	IconsTDSaveManager.set_deck(TDRosterPolicy.starter_ids())
	check("restart writer commits result", session().settle(true, 3, {"boss_kills": 17}).saved)
	ProfileMgr.create_profile("TD restart B", STARTER)
	ProfileMgr.switch_profile(a)

func _restart_read() -> void:
	check("fresh process restores selected profile", ProfileMgr.get_username() == "TD restart A")
	check("fresh process restores roster stars and counters", not IconsTDSaveManager.get_deck().is_empty() and IconsTDSaveManager.get_stars(&"td_l1_harbor_approach") == 3 and IconsTDSaveManager.get_stat("boss_kills") == 17)
	check("fresh process restores rarity wins and commander record", IconsTDSaveManager.get_campaign_wins(&"td_l1_harbor_approach") == 1 and IconsTDSaveManager.get_opponent_result(&"td_l1_harbor_approach", &"il_empress_rachel") == {"wins": 1, "stars": 3})
	check("fresh process restores earned achievement", AchievementMgr.is_unlocked(&"td_campaign_win"))
	var a: String = ProfileMgr.get_profile_id()
	for profile: Dictionary in ProfileMgr.list_profiles():
		if profile["username"] == "TD restart B":
			ProfileMgr.switch_profile(profile["id"])
	check("other profile remains empty after process restart", ProfileMgr.get_username() == "TD restart B" and IconsTDSaveManager.get_cleared_count() == 0 and IconsTDSaveManager.get_stat("boss_kills") == 0)
	ProfileMgr.switch_profile(a)
	check("switch back after restart retains first profile", IconsTDSaveManager.get_stat("boss_kills") == 17)

func _endless_progress() -> void:
	var endless := session(IconsTDSaveManager.ENDLESS_ID)
	var clears: int = IconsTDSaveManager.get_cleared_count()
	check("qualified Endless loss saves best wave", endless.settle(false, 0, {"highest_wave": 77}).saved and IconsTDSaveManager.get_stat("endless_best_wave") == 77)
	var shorter := session(IconsTDSaveManager.ENDLESS_ID)
	shorter.settle(false, 0, {"highest_wave": 12})
	IconsTDSaveManager.reload_from_disk()
	check("Endless record persists without finite stars", IconsTDSaveManager.get_stat("endless_best_wave") == 77 and IconsTDSaveManager.get_stars(IconsTDSaveManager.ENDLESS_ID) == 0 and IconsTDSaveManager.get_cleared_count() == clears)
	var old: Dictionary = IconsTDSaveManager.serialize()
	old.campaign_clears[str(IconsTDSaveManager.ENDLESS_ID)] = 3
	var migrated: Dictionary = IconsTDSaveManager._validated_state(old)
	check("historic fifth-map clear remains in migration history", not migrated.campaign_clears.has(str(IconsTDSaveManager.ENDLESS_ID)) and int(migrated.legacy_clears[str(IconsTDSaveManager.ENDLESS_ID)]) >= 3)


func _new_achievements() -> void:
	check("historic missing Special metrics do not award the no-Special achievement", not AchievementMgr.is_unlocked(&"td_no_specials"))
	session().settle(false, 0, {"highest_wave": 1, "specials_unlocked": 0, "forfeited": true})
	session().settle(true, 1, {"highest_wave": 30, "specials_unlocked": 1, "forfeited": false})
	check("forfeit and unlocked-but-unused Specials are excluded", not AchievementMgr.is_unlocked(&"td_no_specials"))
	session().settle(false, 0, {"highest_wave": 2, "specials_unlocked": 0, "forfeited": false})
	check("natural completion without unlocking Specials awards What's the Special", AchievementMgr.is_unlocked(&"td_no_specials"))
	var rush := session()
	rush.settle(false, 0, {"early_waves": 99})
	check("99 early waves remain below threshold", not AchievementMgr.is_unlocked(&"td_impatient_defender"))
	rush.settle(false, 0, {"early_waves": 99})
	check("duplicate settlement cannot inflate early waves", IconsTDSaveManager.get_stat("early_waves") == 99)
	session().settle(false, 0, {"early_waves": 1})
	check("100 early waves across losses awards Impatient Defender", AchievementMgr.is_unlocked(&"td_impatient_defender"))
	for index: int in range(1, 5):
		var previous: StringName = IconsTDSaveManager.BUILT_IN_IDS[index - 1]
		var threshold: int = [5, 10, 15, 25][index - 1]
		while IconsTDSaveManager.get_campaign_wins(previous) < threshold:
			session(previous).settle(true, 1, {})
		check("rarity unlock achievement %d" % index, AchievementMgr.is_unlocked([&"td_unlock_odd", &"td_unlock_rare", &"td_unlock_exotic", &"td_unlock_endless"][index - 1]))
	IconsTDSaveManager.reload_from_disk()
	check("early dispatch counter persists", IconsTDSaveManager.get_stat("early_waves") == 100)
