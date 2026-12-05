extends Node
## Drive the real Overworld and capture the main viewport; requires the private
## virtual display launcher. No edits are written to a personal profile.
const Celestials := preload("res://ff27/scripts/rochester/rochester_celestials.gd")
var _fails := 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var tree := get_tree()
	var output := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if output.is_empty() or not OS.get_user_data_dir().begins_with(output + "/") or DisplayServer.get_name() == "headless":
		tree.quit(2)
		return
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press("Enter the Overworld")
	await tree.scene_changed
	_press("Start Game")
	await tree.scene_changed
	var router: MapRouter = tree.current_scene.get_node("MapRouter")
	var controller := tree.current_scene.get_node("OverworldController")
	while router._transitioning or router.current_map_id != &"fq_rochester" or controller._booting:
		await tree.process_frame
	var map = MapContext.instance.active_map
	var clock := tree.current_scene.get_node("DayNightCycle") as DayNightCycle
	clock.set_time_paused(true)
	VideoSettings.set_value(&"shadow_quality", 2)
	VideoSettings.set_value(&"object_shadows", true)
	VideoSettings.set_value(&"clouds", false)
	var sun := clock.sun_light
	var sky = clock._celestials
	_check("Rochester opts in to separate textured sky",
		sky.active and clock.world_env.environment.sky.sky_material.shader == Celestials.SKY_SHADER)
	_check("new spawn starts August 1 near noon EDT",
		absf(sky.utc_seconds-Celestials.Ephemeris.START_UTC) < 700.0 and clock.rochester_local_datetime().day==1)
	_check("quarter Moon is simultaneously visible in daytime",
		clock.set_rochester_local_datetime("2027-08-08T16:17") and sky.sun_direction.y > 0.4 and sky.moon_direction.y > 0.20
		and absf(float(sky.sample.lit)-0.47)<0.035 and not sky._moon.visible and sun.light_energy > 0.5)
	_check("true full-Moon light at midnight, no opposing Sun",
		clock.set_rochester_local_datetime("2027-08-17T00:23") and sky.sample.lit > 0.99 and sky.moon_direction.y > 0.38
		and sky._moon.visible and sky._moon.light_energy > 0.04 and sky._moon.shadow_enabled and not sun.shadow_enabled and sun.light_energy==0.0)
	var initial_full: float = sky._moon.light_energy
	VideoSettings.set_value(&"volumetric_clouds", true)
	VideoSettings.set_value(&"clouds", true)
	_check("opt-in storm/cloud look attenuates moonlight", sky._moon.light_energy < initial_full*0.75)
	VideoSettings.set_value(&"clouds", false)
	VideoSettings.set_value(&"shadow_quality", 0)
	_check("Off disables Moon shadows, not lunar light",not sky._moon.shadow_enabled and sky._moon.visible)
	VideoSettings.set_value(&"shadow_quality", 2)
	_check("solar/lunar light never source shadows from below the horizon",
		clock.set_rochester_local_datetime("2027-08-01T23:13") and sky.sun_direction.y<0.0 and sky.moon_direction.y<0.0
		and not sky._moon.visible and not sun.shadow_enabled and sun.light_energy==0.0)
	clock.set_rochester_local_datetime("2027-08-08T23:59")
	var stamp: float = sky.utc_seconds
	clock.skip_hours(0.1)
	_check("skip crosses midnight and advances UTC continuously",clock.rochester_local_datetime().day == 9
		and is_equal_approx(sky.utc_seconds - stamp,360.0))
	var state := clock.day_night_save_state()
	clock.restore_day_night_save_state({"time_of_day":0.25,"paused":true})
	_check("legacy save keeps civil time on Aug 1",clock.rochester_local_datetime().day==1 and clock.rochester_local_datetime().hour==6)
	clock.restore_day_night_save_state(state)
	_check("new save state retains exact UTC across re-entry",absf(sky.utc_seconds-stamp-360.0)<0.001)
	var material: Shader = clock.world_env.environment.sky.sky_material.shader
	map.set_meta(&"realistic_celestials", false)
	clock._on_map_changed()
	_check("legacy maps have neither custom lunar shader nor moon lamp", not sky.active and sky._moon == null
		and clock.world_env.environment.sky.sky_material.shader != material)
	map.set_meta(&"realistic_celestials", true)
	clock._on_map_changed()
	_check("map re-entry keeps the existing UTC calendar",sky.active and absf(sky.utc_seconds-stamp-360.0)<0.001)
	await _capture_geometry(map, clock, output)
	tree.quit(0 if _fails == 0 else 1)


func _capture_geometry(map: Node3D, clock: DayNightCycle, output: String) -> void:
	var eye := Vector2(-125.0, -271.5)
	var y: float = map._deck_height(eye, 0.0, "West Main Street")
	var cam := Camera3D.new()
	map.add_child(cam)
	cam.global_position = Vector3(eye.x, y + 48.0, eye.y)
	cam.fov = 62.0
	cam.make_current()
	clock.set_rochester_local_datetime("2027-08-08T16:17")
	var sky = clock._celestials
	cam.look_at(cam.global_position + sky.moon_direction - Vector3.UP*0.19)
	await _shot(output.path_join("01-quarter-moon-daylight.png"))
	cam.fov = 18.0
	cam.look_at(cam.global_position + sky.moon_direction + Vector3.UP*0.018)
	_moon_center(cam,sky.moon_direction,"day")
	await _shot(output.path_join("02-quarter-moon-detail.png"))
	cam.global_position = Vector3(eye.x, y + 7.0, eye.y)
	clock.set_rochester_local_datetime("2027-08-17T00:23")
	cam.fov = 62.0
	cam.look_at(cam.global_position + sky.moon_direction - Vector3.UP*0.24)
	await _shot(output.path_join("05-full-moon-night.png"))
	# Exactly matched raster A/B proves light reaches geometry, not just a texture.
	sky._moon.hide()
	await _shot(output.path_join("06-full-moon-light-hidden.png"))
	sky._moon.show()
	cam.fov = 18.0
	cam.look_at(cam.global_position + sky.moon_direction + Vector3.UP*0.018)
	_moon_center(cam,sky.moon_direction,"night")
	await _shot(output.path_join("07-moon-detail-1080p.png"))
	clock.set_rochester_local_datetime("2027-08-01T12:00")
	cam.fov = 62.0
	cam.look_at(cam.global_position + sky.moon_direction)
	await _shot(output.path_join("08-august1-thin-daytime-phase.png"))


func _moon_center(camera: Camera3D, direction: Vector3, label: String) -> void:
	print("FQ_MOON_CENTER ",label," ",camera.unproject_position(camera.global_position + direction * 1000.0))


func _shot(path: String) -> void:
	for frame in range(20):
		await RenderingServer.frame_post_draw
	_check(path.get_file(), get_viewport().get_texture().get_image().save_png(path) == OK)


func _check(label: String, good: bool) -> void:
	print("FQ_CELESTIAL ", "PASS " if good else "FAIL ", label)
	if not good:
		_fails += 1


func _press(name: String) -> void:
	for button in get_tree().current_scene.find_children("*","Button",true,false):
		if button.text == name and button.visible and not button.disabled:
			button.pressed.emit()
			return
	get_tree().quit(1)
