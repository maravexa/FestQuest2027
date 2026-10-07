extends Node

const FIRST: StringName = &"mod:iconic_elements:first_victory"
const TEN: StringName = &"mod:iconic_elements:ten_victories"
const GAME: StringName = &"mod:iconic_elements"
var failures := 0
var checks := 0

func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("Mod achievements: " + label)

func _ready() -> void:
	run.call_deferred()

func write_json(path: String, value: Variant) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(value))
	file.close()

func run() -> void:
	var mgr: Node = get_node("/root/AchievementMgr")
	var loader: Node = get_node("/root/ModLoader")
	var profile: Node = get_node("/root/ProfileMgr")
	profile.create_profile("Mod achievement fixture A", "res://icons_tcg/data/test/test_player_deck.tres")
	var first_profile: String = profile.get_profile_id()
	check(mgr.has_achievement(FIRST) and mgr.game_for(FIRST) == GAME, "bundled definitions use mod namespace")
	check(mgr.get_game_label(GAME) == "Iconic Elements", "manifest name labels separate game category")
	for target: Variant in [0, -1, 1.5, 1e30, "10"]:
		check(not mgr._valid_mod_definition({"id": "test", "title": "Test", "description": "Test", "event": "win", "target": target}), "invalid target rejected: %s" % str(target))
	var mod_count: int = mgr.get_roster().filter(func(entry: Dictionary) -> bool: return mgr.game_for(entry.id) == GAME).size()
	var core_count: int = mgr.get_total_count() - mod_count
	var panel := ProfileAchievementsPanel.new()
	add_child(panel)
	check(panel._tab_buttons.has(GAME), "actual shared panel includes mod tab")
	panel._set_filter(GAME)
	check(panel._progress_label.text == "Progress: 0%% (0 / %d)" % mod_count, "mod filter scopes completion")
	check(not mgr.record_mod_event("iconic_elements", "campaign_win", "stale"), "wrong profile is rejected")
	check(not mgr.record_mod_event("iconic_elements", "unknown", first_profile), "unknown event is rejected")
	check(mgr.record_mod_event("iconic_elements", "campaign_win", first_profile), "authored event accepted")
	check(mgr.is_unlocked(FIRST) and not mgr.is_unlocked(TEN), "one win unlocks only first target")
	check(panel._progress_label.text == "Progress: %d%% (1 / %d)" % [roundi(100.0 / mod_count), mod_count], "live unlock refreshes panel")
	for i: int in range(8):
		mgr.record_mod_event("iconic_elements", "campaign_win", first_profile)
	mgr.reload_from_disk()
	check(not mgr.is_unlocked(TEN), "nine wins remain below target after reload")
	mgr.record_mod_event("iconic_elements", "campaign_win", first_profile)
	check(mgr.is_unlocked(TEN), "tenth persisted event reaches target")
	loader.set_mod_enabled("iconic_elements", false)
	check(not mgr.has_achievement(FIRST) and mgr.is_unlocked(FIRST), "disabled definition hidden while unlock retained")
	check(mgr.get_total_count() == core_count and mgr.get_unlocked_count() <= core_count, "hidden unlocks excluded from counts in full build")
	check(not panel._tab_buttons.has(GAME) and panel._filter == panel.FILTER_ALL, "open panel drops disabled tab and resets filter")
	check(not mgr.record_mod_event("iconic_elements", "campaign_win", first_profile), "disabled event cannot advance")
	loader.set_mod_enabled("iconic_elements", true)
	check(panel._tab_buttons.has(GAME) and mgr.is_unlocked(TEN), "re-enable restores category and unlocks")
	profile.create_profile("Mod achievement fixture B", "res://icons_tcg/data/test/test_player_deck.tres")
	check(not mgr.is_unlocked(FIRST), "new profile does not inherit unlocks")
	check(not mgr.record_mod_event("iconic_elements", "campaign_win", first_profile), "delayed callback cannot award another profile")
	check(profile.switch_profile(first_profile), "return to original profile")
	check(mgr.is_unlocked(TEN), "profile round trip restores progress")
	# Real loader registration, malformed definitions, duplicate IDs and path confinement.
	var path := "user://mods/achievement_fixture/"
	DirAccess.make_dir_recursive_absolute(path)
	write_json(path + "mod.json", {"mod_id": "achievement_fixture", "name": "Achievement Fixture", "version": "1", "games": ["icons_and_minions"]})
	var valid := {"id": "first_victory", "title": "Fixture", "description": "Fixture event", "event": "campaign_win", "target": 1, "icon": "../outside.png", "icon_path": "res://assets/achievements/iconstcg/achievement_bewitched.png"}
	write_json(path + "achievements.json", [valid, valid, {"id": "bad"}, {"id": "fractional", "title": "Bad", "description": "Bad", "event": "win", "target": 1.5}])
	loader.reload_mod("achievement_fixture", path)
	check(mgr.has_achievement(&"mod:achievement_fixture:first_victory") and mgr.has_achievement(FIRST), "same local ID in different mods does not collide")
	check(mgr.get_total_count() == core_count + mod_count + 1, "malformed definitions and duplicate ID skipped")
	check(not mgr.has_icon(&"mod:achievement_fixture:first_victory"), "parent traversal icon rejected")
	check(not mgr.is_unlocked(&"mod:achievement_fixture:first_victory"), "other mod does not inherit event counters")
	check(panel._tab_buttons.has(&"mod:achievement_fixture"), "runtime mod installation refreshes tabs")
	loader.unregister_mod("achievement_fixture")
	check(not panel._tab_buttons.has(&"mod:achievement_fixture"), "unregistration removes live tab")
	remove_child(panel)
	loader.set_mod_enabled("iconic_elements", false)
	loader.set_mod_enabled("iconic_elements", true)
	mgr.achievements_changed.emit()
	check(not panel.is_inside_tree(), "detached panel safely ignores live registry and achievement changes")
	# Legacy saves continue to load without the new optional counter field.
	write_json(profile.get_profile_path("achievements.json"), {"unlocked": ["sabrina", "mod:missing:kept"], "mod_progress": {"mod:iconic_elements:campaign_win": 1.5, "overflow": 1e30}})
	var malformed := FileAccess.get_file_as_string(profile.get_profile_path("achievements.json"))
	mgr.reload_from_disk()
	check(mgr.is_unlocked(&"bewitched") and mgr.is_unlocked(&"mod:missing:kept"), "legacy rename and unavailable unlock survive load")
	check(mgr.get_unlocked_count() == 1, "unknown retained unlock cannot inflate completion")
	check(not mgr.record_mod_event("iconic_elements", "campaign_win", first_profile), "malformed counters block new progress")
	check(FileAccess.get_file_as_string(profile.get_profile_path("achievements.json")) == malformed, "malformed achievements are preserved rather than overwritten during migration")
	write_json(profile.get_profile_path("achievements.json"), {"unlocked": ["sabrina", "mod:missing:kept"]})
	mgr.reload_from_disk()
	check(mgr.record_mod_event("iconic_elements", "campaign_win", first_profile) and not mgr.is_unlocked(TEN), "valid legacy saves with absent mod counters start empty")
	panel.queue_free()
	await get_tree().process_frame
	print("MOD ACHIEVEMENTS: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
