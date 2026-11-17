extends Node
var failures := 0
var stage := "loads"
var cycles := 3
func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--teardown-stage="): stage = arg.trim_prefix("--teardown-stage=")
		if arg.begins_with("--teardown-cycles="): cycles = clampi(int(arg.trim_prefix("--teardown-cycles=")), 1, 20)
	_run.call_deferred()
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func frames(count: int = 8) -> void:
	for i in count: await get_tree().process_frame
func _run() -> void:
	if stage == "loads":
		for path: String in ["res://icons_tcg/ui/card_browser_controller.gd", "res://icons_td/scripts/ui/td_main_controller.gd", "res://icons_tcg/scripts/tcg_main_controller.gd"]:
			var resource: Resource = await ThreadedLoads.load_async(get_tree(), path)
			check(resource is Script, "background controller load completes: " + path)
			resource = null
	else:
		ProfileMgr.create_profile("Threaded teardown", "res://shared/data/decks/s25_starter_decks/imperial_legion.tres")
		get_tree().current_scene = null
		for cycle in cycles:
			for route: StringName in [&"icons_and_minions", &"icons_td"]:
				get_tree().change_scene_to_file("res://icons_mini/scenes/mini_main.tscn")
				await frames()
				var launcher: Node = get_tree().current_scene
				var plugin: Node = PluginLoader.get_plugin(route)
				var expected := str(plugin.get_script().get_script_constant_map().get("MAIN_SCENE", ""))
				launcher.call("_launch_game", route)
				var deadline := Time.get_ticks_msec() + 30000
				while get_tree().current_scene == launcher and Time.get_ticks_msec() < deadline:
					await get_tree().process_frame
				await frames(12)
				check(is_instance_valid(get_tree().current_scene) and get_tree().current_scene.scene_file_path == expected, "launcher route %s cycle %d" % [route, cycle])
		get_tree().change_scene_to_file("res://icons_mini/scenes/mini_main.tscn")
		await frames()
	check(await ThreadedLoads.drain_pending(get_tree()), "pending native loads drain before shutdown")
	check(ThreadedLoads.pending_count() == 0 and ThreadedLoads._jobs.is_empty(), "no abandoned resource jobs remain")
	print("THREADED TEARDOWN: %s [%s] (%d failures)" % ["PASS" if failures == 0 else "FAIL", stage, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
