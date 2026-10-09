extends Node

const STARTER := "res://icons_tcg/data/test/test_player_deck.tres"
const FactionTheme = preload("res://mods/iconic_elements/scripts/faction_theme.gd")
const FactionEditor = preload("res://mods/iconic_elements/scripts/faction_settings_editor.gd")

class BattleProbe extends CardBattleController:
	func _ready() -> void:
		pass
	func _exit_tree() -> void:
		pass

class RecorderProbe extends MatchReplayRecorder:
	var finalize_calls: int = 0
	func finalize(result: String, header: Dictionary) -> Dictionary:
		finalize_calls += 1
		header["result"] = result
		header["finalize_call"] = finalize_calls
		return {"header": header, "log": ["first finalization"], "events": [], "snapshots": []}

var failures := 0
var checks := 0
var history_events := 0


func check(condition: bool, label: String) -> void:
	checks += 1
	print(("PASS " if condition else "FAIL ") + label)
	if not condition:
		failures += 1


func record(label: String) -> Dictionary:
	return {
		"header": {"result": "victory", "mode": label},
		"log": [], "events": [], "snapshots": [],
	}


func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		push_error("Profile-bound persistence check requires isolated TCG_CONTRACT_USER_ROOT")
		get_tree().quit(2)
		return
	run.call_deferred()


func run() -> void:
	ProfileMgr.create_profile("Persistence A", STARTER)
	var profile_a: String = str(ProfileMgr.get_profile_id())
	var scope_a: String = ProfileMgr.get_profile_dir()
	var history: Node = get_node("/root/MatchHistoryMgr")
	history.history_changed.connect(func() -> void: history_events += 1)
	check(history.record_match(record("first"), profile_a) == OK,
		"history commit reports success")
	check(history.list_matches().size() == 1 and history_events == 1,
		"successful history commit publishes once")

	var before_entries: Array = history.list_matches()
	var replay_dir: String = ProfileMgr.get_profile_path(history.REPLAY_DIR)
	var replay_count_before: int = DirAccess.get_files_at(replay_dir).size()
	var blocked_temp: String = ProfileMgr.get_profile_path(history.INDEX_FILE) + ".tmp"
	check(DirAccess.make_dir_recursive_absolute(blocked_temp) == OK,
		"fault fixture blocks atomic temporary file")
	var fault_result: Error = history.record_match(record("fault"), profile_a)
	check(fault_result != OK and history.list_matches() == before_entries,
		"failed history index write rolls back memory")
	check(history_events == 1 and DirAccess.get_files_at(replay_dir).size() == replay_count_before,
		"failed history commit emits no success and removes only its new replay")
	DirAccess.remove_absolute(blocked_temp)
	check(history.record_match(record("retry"), profile_a) == OK,
		"failed history commit can retry after rollback")

	var faction_document: Dictionary = FactionTheme.defaults()
	faction_document.enabled = true
	ProfileMgr.create_profile("Persistence B", STARTER)
	var profile_b: String = str(ProfileMgr.get_profile_id())
	var scope_b: String = ProfileMgr.get_profile_dir()
	check(history.record_match(record("stale"), profile_a) == ERR_UNAUTHORIZED,
		"deferred history result rejects a stale profile owner")
	check(history.list_matches().is_empty(),
		"stale history result does not enter the active profile")
	check(FactionTheme.save_profile(faction_document, scope_a) == ERR_UNAUTHORIZED,
		"stale faction draft cannot save across profiles")
	check(not FileAccess.file_exists(scope_b.path_join("iconic_elements_factions.json")),
		"stale faction save creates no active-profile file")

	var stale_editor: Control = FactionEditor.new()
	stale_editor._profile_scope = scope_a
	stale_editor._status = Label.new()
	stale_editor.add_child(stale_editor._status)
	var source_image := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	source_image.fill(Color.WHITE)
	var source_path: String = scope_b.path_join("stale-sigil.png")
	check(source_image.save_png(source_path) == OK, "sigil callback fixture writes source")
	stale_editor._import_sigil(source_path)
	check(not FileAccess.file_exists(scope_b.path_join("mods/iconic_elements/sigils/element_1.png")),
		"stale file-dialog callback cannot import into another profile")
	stale_editor.free()

	var ownerless_editor: Control = FactionEditor.new()
	ownerless_editor._profile_scope = ""
	ownerless_editor._document = faction_document
	ownerless_editor._status = Label.new()
	ownerless_editor.add_child(ownerless_editor._status)
	ownerless_editor._save()
	check(not FileAccess.file_exists(scope_b.path_join("iconic_elements_factions.json")),
		"ownerless faction draft cannot attach to a later profile")
	ownerless_editor.free()

	check(history.record_match(record("second"), profile_b) == OK,
		"active second profile history saves")
	var saved_second: Array = history.list_matches()
	history.reload_from_disk()
	check(history.list_matches() == saved_second,
		"history survives an explicit restart-style reload")
	# Recreate the restart/clock collision without depending on the next call staying in this
	# exact second. Orphan blobs are still user data and must not become rollback-owned files.
	var orphan_paths: Array[String] = []
	var now: int = int(Time.get_unix_time_from_system())
	for offset: int in 3:
		var orphan: String = history._replay_path("m%d_10001" % (now + offset))
		var orphan_file := FileAccess.open(orphan, FileAccess.WRITE)
		orphan_file.store_string("preserved orphan")
		orphan_file.close()
		orphan_paths.append(orphan)
	history._id_serial = 10000
	check(history.record_match(record("collision"), profile_b) == OK,
		"record allocation skips existing replay IDs")
	var orphans_preserved := true
	for orphan: String in orphan_paths:
		orphans_preserved = orphans_preserved and FileAccess.get_file_as_string(orphan) == "preserved orphan"
	check(orphans_preserved, "record allocation never overwrites orphan replay data")

	var retry_battle := BattleProbe.new()
	var retry_recorder := RecorderProbe.new()
	retry_battle._replay_recorder = retry_recorder
	retry_battle._history_profile_id = profile_b
	add_child(retry_battle)
	var retry_blocked_temp: String = ProfileMgr.get_profile_path(history.INDEX_FILE) + ".tmp"
	check(DirAccess.make_dir_recursive_absolute(retry_blocked_temp) == OK,
		"battle retry fixture blocks atomic temporary file")
	retry_battle._save_match_history("victory")
	check(not retry_battle._history_saved and retry_recorder.finalize_calls == 1,
		"failed battle history save retains one finalized record for retry")
	DirAccess.remove_absolute(retry_blocked_temp)
	retry_battle._save_match_history("victory")
	var retry_entries: Array[Dictionary] = history.list_matches()
	check(retry_battle._history_saved and retry_recorder.finalize_calls == 1
		and int(retry_entries[0].get("finalize_call", 0)) == 1,
		"battle history retry commits the exact first finalized record")
	retry_battle.free()

	var index_path: String = ProfileMgr.get_profile_path(history.INDEX_FILE)
	var malformed := FileAccess.open(index_path, FileAccess.WRITE)
	malformed.store_string("malformed history fixture")
	malformed.close()
	history.reload_from_disk()
	var malformed_events: int = history_events
	check(history.record_match(record("blocked"), profile_b) == ERR_FILE_CORRUPT,
		"malformed history index blocks later commits")
	check(FileAccess.get_file_as_string(index_path) == "malformed history fixture"
		and history_events == malformed_events,
		"malformed history bytes are preserved with no success signal")

	var partial_index := FileAccess.open(index_path, FileAccess.WRITE)
	partial_index.store_string(JSON.stringify({"version": history.SCHEMA_VERSION,
		"entries": [{"id": "valid", "has_replay": false}, "corrupt entry"]}))
	partial_index.close()
	history.reload_from_disk()
	var partial_bytes: String = FileAccess.get_file_as_string(index_path)
	check(history.record_match(record("blocked partial"), profile_b) == ERR_FILE_CORRUPT
		and FileAccess.get_file_as_string(index_path) == partial_bytes,
		"partially malformed history index remains byte-for-byte preserved")

	print("PROFILE-BOUND PERSISTENCE: %s (%d checks; %d failures)" % [
		"PASS" if failures == 0 else "FAIL", checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
