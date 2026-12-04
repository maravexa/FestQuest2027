extends "res://tools/verify_festquest_rochester.gd"

const WindowLights = preload("res://ff27/scripts/rochester/rochester_window_lights.gd")


func _exercise() -> void:
	var tree := get_tree()
	var boot := Time.get_ticks_msec()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene, "Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene, "Start Game")
	await tree.scene_changed
	var shell := tree.current_scene
	var router := shell.get_node("MapRouter") as MapRouter
	while router.current_map_id != &"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()-boot > 45000:
			_check("reached real Rochester Overworld", false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var cycle := shell.get_node("DayNightCycle") as DayNightCycle
	cycle.set_time_paused(true)
	var star := map.get_node("TimesSquareLandmark") as Node3D
	var west: Node3D = map._loaded.get(Vector2i(-1,-2))
	var west_batch := west.get_node_or_null(WindowLights.NAME) as MultiMeshInstance3D
	var star_batch := star.get_node_or_null(WindowLights.NAME) as MultiMeshInstance3D
	_check("actual West Main and Times Square each own one evening pane batch", west_batch != null and star_batch != null)
	if west_batch == null or star_batch == null:
		tree.quit(1)
		return
	var window_batches: Array[Node] = map.find_children(WindowLights.NAME, "MultiMeshInstance3D", true, false)
	var tints := PackedInt32Array([0,0,0,0,0])
	for item: Node in window_batches:
		var counts: PackedInt32Array = item.get_meta("window_tint_counts")
		for i in counts.size():
			tints[i] += counts[i]
	var lit := tints[0]+tints[1]+tints[2]+tints[3]+tints[4]
	var accents := tints[2]+tints[3]+tints[4]
	_check("warm/cool dominate with sparse RGB variants (%s)" % str(tints),
		tints[0] > 30 and tints[1] > 30 and accents > 0 and accents < lit*0.07)
	_check("every window batch uses one color-aware draw and zero Light3D nodes",
		window_batches.all(func(item: MultiMeshInstance3D) -> bool:
			return (item.multimesh.use_colors and item.multimesh.instance_count > 0
				and item.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				and item.find_children("*", "Light3D", true, false).is_empty())))
	cycle.skip_to_phase(&"noon")
	_check("noon does not paint the evening overlays", _visible_count(window_batches) == 0)
	cycle.skip_to_phase(&"evening")
	_check("dusk turns on all present window batches without new light nodes", _visible_count(window_batches) == window_batches.size())
	cycle.skip_to_phase(&"midnight")
	_check("evening pattern persists through midnight", _visible_count(window_batches) == window_batches.size())
	cycle.skip_to_phase(&"morning")
	_check("dawn returns to the regular facade material", _visible_count(window_batches) == 0)
	cycle.skip_to_phase(&"midnight")
	var remount := Node3D.new()
	map._building_pilot.mount_tile(remount, Vector2i(-1,-2))
	map.add_child(remount)
	var second := remount.get_node_or_null(WindowLights.NAME) as MultiMeshInstance3D
	_check("recreated West Main tile gives identical tint counts and starts in the current phase",
		second != null and second.visible and second.multimesh.instance_count == west_batch.multimesh.instance_count
		and second.get_meta("window_tint_counts") == west_batch.get_meta("window_tint_counts"))
	remount.queue_free()
	var park := Node3D.new()
	for tile in [Vector2i(8,1), Vector2i(8,2)]:
		map._building_pilot.mount_tile(park,tile)
	map.add_child(park)
	var park_batch := park.get_node_or_null(WindowLights.NAME) as MultiMeshInstance3D
	_check("the same bounded window component applies to the Park Avenue kit",
		park_batch != null and park_batch.visible and park_batch.multimesh.instance_count > 0)
	park.queue_free()
	var lighting := map.get_node("RoadLightingPilot") as Node3D
	lighting.set_process(false)
	lighting._disable_spots()
	lighting._refresh(MapContext.instance.player.global_position)
	_check("three downtown street spots retain their established city settings",
		lighting._spots.size() == 3 and lighting._spots.all(func(spot: SpotLight3D) -> bool:
			return (spot.visible and is_equal_approx(spot.light_energy,24.0) and is_equal_approx(spot.spot_range,16.0)
				and is_equal_approx(spot.spot_angle,58.0) and not spot.shadow_enabled)))
	if OS.get_environment("FQ_WINDOW_LIGHT_CAPTURE") == "1":
		await _capture(map, shell, cycle, star, star_batch, lighting)
	tree.quit(0 if _fail == 0 else 1)


func _visible_count(items: Array[Node]) -> int:
	return items.filter(func(item: Node3D) -> bool: return item.visible).size()


func _capture(map: Node3D, shell: Node, cycle: DayNightCycle, star: Node3D,
		star_batch: MultiMeshInstance3D, lighting: Node3D) -> void:
	var root := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	cycle.set_fog_enabled(false)
	shell.get_node("Environment/SkyClouds").hide()
	shell.get_node("Environment/WeatherSystem").hide()
	MapContext.instance.player.hide()
	if is_instance_valid(cycle.sun_light):
		cycle.sun_light.hide()
	var camera := Camera3D.new()
	map.add_child(camera)
	camera.fov = 56.0
	var baseline := Environment.new()
	baseline.background_mode = Environment.BG_COLOR
	baseline.background_color = Color(0.025, 0.025, 0.035)
	baseline.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	baseline.ambient_light_color = Color(0.69, 0.69, 0.72)
	baseline.ambient_light_energy = 0.28
	camera.environment = baseline
	var from := star.global_position + Vector3(0.0,21.0,-34.0)
	_camera_at(camera,from,star.global_position + Vector3(0.0,20.0,-11.6))
	await _frames(24)
	for on in [false,true,false]:
		star_batch.visible = on
		await _frames(6)
		var path := root+("/windows-on.png" if on else ("/windows-off-repeat.png" if FileAccess.file_exists(root+"/windows-off.png") else "/windows-off.png"))
		_check("captured real landmark panes at fixed exposure", get_viewport().get_texture().get_image().save_png(path) == OK)
	star_batch.show()
	var downtown: Array = lighting._fixtures.filter(func(f: Dictionary) -> bool: return f.street == "West Main Street")
	var head: Vector3 = lighting.to_global(downtown[0].head)
	var target := head - Vector3.UP*6.0
	_camera_at(camera,target + Vector3(-11,7,-3),target)
	lighting._disable_spots()
	lighting._refresh(camera.global_position)
	await _frames(24)
	print("FQ_WINDOW_LIGHT street ROI ", camera.unproject_position(target))
	for brighter in [false,true,false]:
		for spot: SpotLight3D in lighting._spots:
			spot.light_energy = lighting.SPOT_ENERGY if brighter else 5.0
			spot.spot_attenuation = 1.20 if brighter else 1.45
		await _frames(8)
		var path := root+("/street-brighter.png" if brighter else ("/street-old-repeat.png" if FileAccess.file_exists(root+"/street-old.png") else "/street-old.png"))
		_check("captured actual West Main fixture footprint at fixed exposure", get_viewport().get_texture().get_image().save_png(path) == OK)


func _camera_at(camera: Camera3D, where: Vector3, target: Vector3) -> void:
	camera.global_position = where
	camera.look_at(target)
	camera.make_current()


func _frames(count: int) -> void:
	for i in count:
		await RenderingServer.frame_post_draw
