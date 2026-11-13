extends Node
const Store = preload("res://shared/persistence/active_session_store.gd")
var failures := 0
func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	_run.call_deferred()

func _run() -> void:
	ModLoader.set_mod_enabled("example_ei", false)
	ModLoader.set_mod_enabled("example_td", false)
	ProfileMgr.create_profile("Empire world budget", "res://shared/data/decks/s25_starter_decks/imperial_legion.tres")
	var records: Array = []
	for map in [EILibrary.maps()[0], EILibrary.maps()[1]]:
		var world := EIWorld.new()
		add_child(world)
		var began := Time.get_ticks_usec()
		await world.build_match(map, 0, [1, 2, 3, 4, 5], [], [0, 1, 2, 3, 4])
		world._update_fog()
		var built := Time.get_ticks_usec() - began
		began = Time.get_ticks_usec()
		var state: Dictionary = world.capture_state()
		var capture := Time.get_ticks_usec() - began
		began = Time.get_ticks_usec()
		var warm: Dictionary = world.capture_state()
		var warm_capture := Time.get_ticks_usec() - began
		began = Time.get_ticks_usec()
		EIWorld.recovery_content_signature()
		var identity := Time.get_ticks_usec() - began
		began = Time.get_ticks_usec()
		var json := JSON.stringify(state, "", true, true)
		var encoding := Time.get_ticks_usec() - began
		var async_store := Store.new(str(ProfileMgr.get_profile_id()), ProfileMgr.get_profile_dir(), "empire_icon_async_budget")
		var previous_async: Dictionary = async_store.load_session()
		var writer = load("res://shared/persistence/async_session_writer.gd").new(str(ProfileMgr.get_profile_id()), ProfileMgr.get_profile_dir(), "empire_icon_async_budget")
		began = Time.get_ticks_usec()
		var submitted: int = writer.submit_receipt("empire-async-budget", warm, {"fixture": true}, int(previous_async.revision))
		var submit := Time.get_ticks_usec() - began
		var queued := Time.get_ticks_usec()
		while writer.has_work() and not writer.is_ready(): await get_tree().process_frame
		var completed: Dictionary = writer.finish()
		var observed := Time.get_ticks_usec() - queued
		if submitted != OK or int(completed.error) != OK: failures += 1
		var valid: Dictionary = load("res://empire_icon/scripts/persistence/ei_world_codec.gd").validate(state)
		if not valid.ok: failures += 1
		var store := Store.new(str(ProfileMgr.get_profile_id()), ProfileMgr.get_profile_dir(), "empire_icon_budget")
		var loaded: Dictionary = store.load_session()
		began = Time.get_ticks_usec()
		var saved: Dictionary = store.commit("empire-map-budget", state, {"map": str(map.id)}, int(loaded.revision))
		var durable := Time.get_ticks_usec() - began
		if int(saved.error) != OK: failures += 1
		var reloaded: Dictionary = Store.new(str(ProfileMgr.get_profile_id()), ProfileMgr.get_profile_dir(), "empire_icon_budget").load_session()
		var clone := EIWorld.new()
		add_child(clone)
		var restored: Dictionary = await clone.restore_state(reloaded.session.payload) if int(reloaded.error) == OK and reloaded.found else {"ok": false, "error": str(reloaded.get("message", "Missing save"))}
		var equal := bool(restored.ok) and Store.plain_equal(world.capture_state(), clone.capture_state())
		if equal:
			world.step_simulation()
			clone.step_simulation()
			equal = Store.plain_equal(world.capture_state(), clone.capture_state())
		if not equal: failures += 1
		clone.queue_free()
		records.append({"map": str(map.id), "resources": world._resource_nodes.size(), "units": world._units.size(), "buildings": world._buildings.size(), "payload_bytes": json.to_utf8_buffer().size(), "build_usec": built, "capture_usec": capture, "warm_capture_usec": warm_capture, "identity_usec": identity, "async_submit_main_usec": submit, "async_durable_observed_usec": observed, "json_usec": encoding, "synchronous_commit_usec": durable, "saved": int(saved.error) == OK, "message": str(saved.get("message", "")), "restored": restored.ok, "restore_error": str(restored.error), "next_tick_equal": equal, "valid": valid.ok, "validation_error": str(valid.error), "load_error": int(loaded.error), "load_message": str(loaded.get("message", ""))})
		world.queue_free()
		await get_tree().process_frame
	FileAccess.open("user://empire_world_budget.json", FileAccess.WRITE).store_string(JSON.stringify(records, "  ", true, true))
	for record in records: print("EMPIRE WORLD BUDGET SAMPLE: " + JSON.stringify(record))
	for template in UnitModelFactory._cache.values():
		if is_instance_valid(template): template.free()
	UnitModelFactory._cache.clear()
	print("EMPIRE WORLD BUDGET: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
