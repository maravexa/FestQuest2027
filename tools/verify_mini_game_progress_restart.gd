extends Node
const FIXTURE := "user://mini_game_progress_restart_fixture.json"
var failures: int = 0
func _check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func _ready() -> void:
	var isolated: String = OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	_run.call_deferred()
func _run() -> void:
	var writing: bool = "--write" in OS.get_cmdline_user_args() or "--write" in OS.get_cmdline_args()
	if writing:
		ProfileMgr.create_profile("3D restart fixture", "res://shared/data/decks/s25_starter_decks/imperial_legion.tres")
		ModLoader.set_mod_enabled("example_ei", false)
		ModLoader.set_mod_enabled("example_td", false)
		var manifest := {"profile_id": str(ProfileMgr.get_profile_id()), "runs": {}}
		for manager: Node in [EmpireIconSaveManager, IconArenaSaveManager, IconBrawlSaveManager]:
			_check(manager.set_deck([]), "%s explicit roster persisted" % manager.game_id)
			var run: Dictionary = manager.begin_run(&"restart_fixture")
			var result: Dictionary = manager.settle_run(run, true)
			_check(result.saved and result.qualified and manager.get_wins() == 1, "%s durable first outcome" % manager.game_id)
			manifest.runs[str(manager.game_id)] = run
		var file := FileAccess.open(FIXTURE, FileAccess.WRITE)
		file.store_string(JSON.stringify(manifest))
		file.close()
	else:
		var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
		_check(str(ProfileMgr.get_profile_id()) == manifest.profile_id, "restart restores initiating active profile")
		for manager: Node in [EmpireIconSaveManager, IconArenaSaveManager, IconBrawlSaveManager]:
			_check(manager.get_wins() == 1 and manager.get_deck().is_empty() and manager._runs.is_empty(), "%s process restart restores progress and explicit roster" % manager.game_id)
			var duplicate: Dictionary = manager.settle_run(manifest.runs[str(manager.game_id)], false)
			_check(duplicate.saved and duplicate.duplicate and manager.get_wins() == 1 and manager.get_losses() == 0, "%s process restart preserves first terminal idempotence" % manager.game_id)
	print("MINI GAME PROGRESS %s: %s (%d failures)" % ["WRITE" if writing else "RESTART", "PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
