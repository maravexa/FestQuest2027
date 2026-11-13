extends "res://tools/verify_empire_recovery.gd"
const Store = preload("res://shared/persistence/active_session_store.gd")
const STARTER := "res://shared/data/decks/s25_starter_decks/imperial_legion.tres"
const MANIFEST := "user://empire_world_restart.json"
var stage := ""

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ei-restart="): stage = arg.trim_prefix("--ei-restart=")
	_run.call_deferred()

func _save_json(path: String, data: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data, "", true, true))
	file.close()

func _run() -> void:
	ModLoader.set_mod_enabled("example_ei", false)
	ModLoader.set_mod_enabled("example_td", false)
	if stage == "seed":
		ProfileMgr.create_profile("Empire world restart", STARTER)
		var world := await fixture()
		world.step_simulation()
		var store := Store.new(str(ProfileMgr.get_profile_id()), ProfileMgr.get_profile_dir(), "empire_icon")
		var saved: Dictionary = store.commit("empire-world-restart", world.capture_state(), {"fixture": true}, 0)
		_check(int(saved.error) == OK, "Initial actual-world checkpoint is durable")
		_check(world._projectiles.size() == 1, "Fresh process checkpoint retains in-flight projectile")
		var next: Dictionary
		for i in range(120):
			world.step_simulation()
			if i == 1: next = world.capture_state()
		var expected := world.capture_state()
		world.step_simulation()
		_save_json(MANIFEST, {"profile": str(ProfileMgr.get_profile_id()), "expected": expected, "impact": next, "next": world.capture_state()})
		world.queue_free()
	elif stage in ["continue", "compare"]:
		var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
		_check(str(ProfileMgr.get_profile_id()) == str(manifest.profile), "Initiating profile persists across processes")
		var store := Store.new(str(ProfileMgr.get_profile_id()), ProfileMgr.get_profile_dir(), "empire_icon")
		var loaded: Dictionary = store.load_session()
		_check(int(loaded.error) == OK and bool(loaded.found), "Durable world checkpoint loads")
		var world := EIWorld.new()
		add_child(world)
		var restored: Dictionary = await world.restore_state(loaded.session.payload)
		_check(restored.ok, "Fresh-process actual world reconstructs: " + str(restored.get("error", "")))
		if restored.ok:
			if stage == "continue":
				for i in range(120):
					world.step_simulation()
					if i == 1: _check(_equal(world.capture_state(), manifest.impact), "Next projectile impact tick/outcome equals uninterrupted world")
				_check(_equal(world.capture_state(), manifest.expected), "Fresh-process two-second world continuation equals uninterrupted world")
				_check(int(store.commit("empire-world-restart", world.capture_state(), {"fixture": true}, int(loaded.revision)).error) == OK, "Continued checkpoint persists")
			else:
				_check(_equal(world.capture_state(), manifest.expected), "Later process retains full continued world")
				world.step_simulation()
				_check(_equal(world.capture_state(), manifest.next), "Later next outcome and RNG equal uninterrupted world")
			world.queue_free()
	else:
		_check(false, "Unknown restart stage")
	await get_tree().process_frame
	for template in UnitModelFactory._cache.values():
		if is_instance_valid(template): template.free()
	UnitModelFactory._cache.clear()
	print("EMPIRE RESTART: %s [%s] (%d checks, %d failures)" % ["PASS" if failures == 0 else "FAIL", stage, checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
