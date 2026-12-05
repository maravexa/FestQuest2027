extends "res://tools/verify_festquest_rochester.gd"

func _exercise() -> void:
	var tree := get_tree()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene, "Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene, "Start Game")
	await tree.scene_changed
	var shell := tree.current_scene
	var router: MapRouter = shell.get_node("MapRouter")
	var deadline := Time.get_ticks_msec() + 80000
	while router._transitioning or router.current_map_id != &"fq_rochester" or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec() > deadline:
			_check("menu reached Rochester", false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var player := MapContext.instance.player
	AudioMgr.stop_music(0.0)
	await _action("rochester_vehicle_radio")
	_check("on-foot radio action does nothing", AudioMgr.current_music() == &"")
	for name_of_ride: String in ["Sedan", "Motorcycle"]:
		var ride: CharacterBody3D = map.get_node(name_of_ride)
		player.global_position = ride.to_global(Vector3(-1.55, 0.56, 0.18))
		await tree.physics_frame
		await _action("interact")
		for i in 40: await tree.physics_frame
		_check(name_of_ride + " seat occupied", map._occupied == ride)
		await _action("rochester_vehicle_radio")
		_check(name_of_ride + " tunes TCG using shared Music bus", AudioMgr.current_music() == &"battle")
		_check(name_of_ride + " labels the station", map._drive_readout.find_child("VehicleRadioStation", true, false).text.contains("Icons TCG"))
		await _action("rochester_vehicle_radio")
		_check("separate station label can share a theme", map._vehicle_radio.display().begins_with("IconsTD"))
		await _action("rochester_vehicle_radio")
		_check("Empire Icon uses the shared host theme", AudioMgr.current_music() == &"menu")
		await _action("rochester_vehicle_radio")
		_check("Icon Brawl uses its own theme", AudioMgr.current_music() == &"brawl_match")
		await _action("rochester_vehicle_radio")
		_check("Icon Arena uses its existing theme", map._vehicle_radio.display().begins_with("Icon Arena"))
		await _action("rochester_vehicle_radio")
		_check("undiscovered Elements skipped; radio wraps to Off", AudioMgr.current_music() == &"")
		await _action("rochester_vehicle_radio")
		ride.release_driver(true)
		_check("dismount releases radio and retains shared audio owner", AudioMgr.current_music() == &"" and not map.is_driving())
	AudioMgr.unlock_music(&"iconic_elements_intro_extended")
	var radio: RefCounted = map._vehicle_radio
	for i in 6:
		radio.cycle()
	_check("Iconic Elements station uses discovered track", AudioMgr.current_music() == &"iconic_elements_intro_extended")
	AudioMgr.play_music(&"menu",0.0)
	radio.stop()
	_check("cleanup does not interrupt a replacement layer's music", AudioMgr.current_music() == &"menu")
	tree.quit(0 if _fail == 0 else 1)
