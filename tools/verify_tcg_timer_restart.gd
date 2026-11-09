extends Node
## Exact clock/RNG continuation across a process boundary, plus mounted pause ownership.
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
const Factory = preload("res://tools/verify_tcg_match_checkpoint.gd")
var failures := 0
func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func _ready() -> void:
	var root := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		get_tree().quit(2)
		return
	run.call_deferred()
func normalized(state: Dictionary) -> String:
	var copy := state.duplicate(true)
	for event: Array in copy.events: event[Codec.EVENT_TIME_INDEX] = "0"
	return JSON.stringify(copy)
func advance(manager: TCGMatchManager) -> Dictionary:
	manager._process(0.75)
	check("saved remaining clock decrements exactly", manager._turn_time_left == 0.5)
	manager._process(0.75)
	var encoded := Codec.new().snapshot(manager)
	check("timer expiry resolves AI and returns a complete human checkpoint", encoded.ok and manager.is_player_turn)
	return encoded
func run() -> void:
	var path := "user://tcg-timed-process-checkpoint.json"
	if "--timer-read" in OS.get_cmdline_user_args():
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		check("saved timer fixture parses", data is Dictionary)
		if not data is Dictionary:
			finish()
			return
		var restored := Codec.new().restore(data.state)
		check("fresh process restores timed match", restored.ok)
		if not restored.ok:
			print("RESTORE REJECTION: ", restored.error)
			finish()
			return
		var manager: TCGMatchManager = restored.manager
		check("fresh process retains exact timer and RNG streams", manager._turn_time_left == 1.25 and manager._turn_timing_active and manager.turn_time_limit == 30.0 and str(manager.board_state.match_rng.state) == data.match_rng and str(manager.ai_controller.rng.state) == data.ai_rng)
		add_child(manager)
		manager.set_local_pause(self, true)
		for _frame in 4: await get_tree().process_frame
		check("mounted paused timer cannot consume restored time or RNG", manager._turn_time_left == 1.25 and str(manager.board_state.match_rng.state) == data.match_rng and str(manager.ai_controller.rng.state) == data.ai_rng)
		remove_child(manager)
		manager.set_local_pause(self, false)
		var next := advance(manager)
		check("fresh-process timeout rules and random continuation match uninterrupted run", next.ok and normalized(next.state) == data.expected)
		manager.free()
	else:
		var factory := Factory.new()
		var manager: TCGMatchManager = factory.fixture()
		factory.free()
		manager.turn_time_limit = 30.0
		manager._turn_time_left = 1.25
		manager._turn_timing_active = true
		var encoded := Codec.new().snapshot(manager)
		check("timed fixture captures", encoded.ok)
		if not encoded.ok:
			print(encoded.error)
			manager.free()
			finish()
			return
		var match_rng := str(manager.board_state.match_rng.state)
		var ai_rng := str(manager.ai_controller.rng.state)
		var next := advance(manager)
		if next.ok:
			var file := FileAccess.open(path, FileAccess.WRITE)
			check("timed checkpoint file opens", file != null)
			if file != null:
				file.store_string(JSON.stringify({"state": encoded.state, "match_rng": match_rng, "ai_rng": ai_rng, "expected": normalized(next.state)}))
				file.flush()
				check("timed checkpoint commits before process exit", file.get_error() == OK)
				file.close()
		manager.free()
	finish()
func finish() -> void:
	print("TCG TIMER RESTART: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
