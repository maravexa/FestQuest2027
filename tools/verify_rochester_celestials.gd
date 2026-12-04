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
	_check("Rochester opts in to separate textured sky",
		clock._celestials.active and clock.world_env.environment.sky.sky_material.shader == Celestials.SKY_SHADER)
	for time: float in [0.0, 0.24, 0.25, 0.255, 0.5, 0.745, 0.75, 0.755, 0.82]:
		clock._jump_to(time)
		var altitude := sun.global_basis.z.y
		var should_light := altitude > 0.00001
		_check("time=%.3f solar elevation %+0.2f° energy %.4f shadows %s" % [time,rad_to_deg(asin(altitude)),sun.light_energy,sun.shadow_enabled],
			(sun.light_energy > 0.0) == should_light and sun.shadow_enabled == should_light)
	clock._jump_to(0.745)
	_check("direct lighting tapers near the horizon", sun.light_energy > 0.0 and sun.light_energy < 0.48)
	VideoSettings.set_value(&"shadow_quality", 0)
	_check("shadow quality Off can disable daylight shadows", not sun.shadow_enabled and sun.light_energy > 0.0)
	VideoSettings.set_value(&"shadow_quality", 1)
	_check("shadow quality Low chooses stable two splits", sun.shadow_enabled and sun.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS)
	clock._jump_to(0.76)
	VideoSettings.set_value(&"shadow_quality", 2)
	_check("setting High while paused after sundown cannot restore upward shadows", not sun.shadow_enabled)
	# Exercise the real opt-out/restore path rather than changing another map.
	map.set_meta(&"realistic_celestials", false)
	clock._on_map_changed()
	_check("opting out restores legacy shader and legacy light", not clock._celestials.active
		and clock.world_env.environment.sky.sky_material.shader != Celestials.SKY_SHADER and sun.light_energy > 0.0 and sun.shadow_enabled)
	map.set_meta(&"realistic_celestials", true)
	clock._on_map_changed()
	_check("re-entry restores gate and material", clock._celestials.active and sun.light_energy == 0.0 and not sun.shadow_enabled)
	await _capture_geometry(map, clock, output)
	tree.quit(0 if _fails == 0 else 1)


func _capture_geometry(map: Node3D, clock: DayNightCycle, output: String) -> void:
	var eye := Vector2(-125.0, -271.5)
	var y: float = map._deck_height(eye, 0.0, "West Main Street") + 4.4
	var cam := Camera3D.new()
	map.add_child(cam)
	cam.global_position = Vector3(eye.x, y, eye.y)
	cam.fov = 62.0
	cam.look_at(cam.global_position + Vector3(-1.0, 0.095, -0.04))
	cam.make_current()
	clock._jump_to(0.733)
	await _shot(output.path_join("02-sunset-west.png"))
	# Rooftop composition, same real geometry in both A/B frames.
	cam.global_position = Vector3(487.0, y + 45.0, -210.0)
	cam.look_at(cam.global_position + Vector3(-1.0, -0.045, -0.29))
	clock._jump_to(0.74)
	await _shot(output.path_join("03-before-horizon.png"))
	clock._jump_to(0.765)
	await _shot(output.path_join("04-after-horizon.png"))
	clock.sun_light.hide()
	await _shot(output.path_join("05-after-horizon-sun-hidden.png"))
	clock.sun_light.show()
	cam.global_position = Vector3(eye.x, y + 5.0, eye.y)
	clock._jump_to(0.829)
	var moon := -Celestials.solar_direction(clock.time_of_day)
	cam.fov = 62.0
	cam.look_at(cam.global_position + moon - Vector3.UP * 0.31)
	await _shot(output.path_join("06-moon-rochester-1080p.png"))
	clock._jump_to(0.91)
	moon = -Celestials.solar_direction(clock.time_of_day)
	cam.fov = 18.0
	# Move the reticle off the Moon without hiding it in the actual viewport.
	cam.look_at(cam.global_position + moon + Vector3(0.04, -0.025, 0.0))
	print("FQ_MOON_CENTER ", cam.unproject_position(cam.global_position + moon * 1000.0))
	await _shot(output.path_join("07-moon-detail-1080p.png"))
	cam.fov = 62.0
	clock._jump_to(0.5)
	cam.look_at(cam.global_position + Celestials.solar_direction(clock.time_of_day) - Vector3.UP * 0.16)
	await _shot(output.path_join("08-noon.png"))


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
