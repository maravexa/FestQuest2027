extends Node
## Real Rochester entry, physical keyboard/wheel, and seat/foot camera ownership.
var _fail := 0


func _ready() -> void:
	var temp := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if temp.is_empty() or not OS.get_user_data_dir().begins_with(temp+"/"):
		get_tree().quit(2)
		return
	call_deferred("_exercise")


func _exercise() -> void:
	var tree := get_tree()
	var boot := Time.get_ticks_msec()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var shell := tree.current_scene
	var router := shell.get_node("MapRouter") as MapRouter
	var controller := shell.get_node("OverworldController")
	while router.current_map_id != &"fq_rochester" or router._transitioning or controller._booting:
		if Time.get_ticks_msec()-boot > 65000:
			_check("production entry reached Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var player := MapContext.instance.player
	var sedan := map.get_node("Sedan") as CharacterBody3D
	var motorcycle := map.get_node("Motorcycle") as CharacterBody3D
	var foot_camera := get_viewport().get_camera_3d()
	var foot_mode: int = player._camera_rig.mode()
	var spawn_y := sedan.global_position.y
	_check("real Rochester has a perspective sedan seat camera but no new motorcycle mode",map.is_content_ready()
		and sedan.has_cockpit_view() and not sedan.is_cockpit_view() and not motorcycle.has_cockpit_view())
	_check("starter car uses the imported CC0 visual, not the procedural fallback",
		sedan._sedan_asset_loaded and sedan._cockpit_eye.get_parent().name == &"RochesterSedanVisual")
	_check("seat transform is at sports-car eye height and aimed forward", sedan._cockpit_camera.position.x < -0.20
		and sedan._cockpit_camera.position.y >= 0.80 and sedan._cockpit_camera.position.y <= 1.42
		and absf(sedan._cockpit_camera.position.z) < 0.9
		and sedan._cockpit_camera.basis.z.dot(Vector3.BACK) > 0.98
		and sedan._cockpit_camera.fov == 57 and sedan._cockpit_camera.near <= 0.06)
	_check("road sightlines pass through actual transparent geometry without hitting the car",
		_windshield_clear(sedan))

	player.global_position = sedan.global_position + Vector3(2.1,1.35,0)
	await _frames(2)
	await _key(KEY_E)
	_check("physical E initially mounts in the existing chase view",sedan.driver == player
		and get_viewport().get_camera_3d() == sedan._camera and not player.visible)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if DisplayServer.get_name() == "headless":
		print("FQ_COCKPIT NOTE dummy display checks view math; run rendered fixture for mouse capture")
	var steering_basis := sedan.global_basis
	var before_orbit: Vector3 = sedan._camera_arm.rotation
	await _look(Vector2(90,-42),sedan)
	var looked_chase: Vector3 = sedan._camera_arm.rotation
	_check("captured mouse orbits chase yaw and pitch without turning the car",
		looked_chase.y < before_orbit.y - 0.10 and looked_chase.x > before_orbit.x + 0.05
		and sedan.global_basis.is_equal_approx(steering_basis))
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _look(Vector2(140,80))
	_check("an uncaptured pointer does not rotate the chase camera",
		sedan._camera_arm.rotation.is_equal_approx(looked_chase))
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var target: float = sedan._camera_zoom_target
	_wheel(MOUSE_BUTTON_WHEEL_UP)
	await _frames(6)
	var closer: float = sedan._camera_zoom_target
	_check("wheel still pulls in the chase camera",closer < target
		and sedan._camera_arm.spring_length < target and sedan._camera_arm.spring_length > closer)

	await _key(KEY_V)
	_check("physical V selects cockpit without cycling the hidden foot camera",sedan.is_cockpit_view()
		and get_viewport().get_camera_3d() == sedan._cockpit_camera and player._camera_rig.mode() == foot_mode
		and not player.visible and player.collision_layer == 0)
	var front := sedan.global_position - sedan.global_basis.z*28.0 + Vector3.UP*0.4
	_check("the road ahead is in the windshield perspective",sedan._cockpit_camera.is_position_in_frustum(front)
		and not sedan._cockpit_camera.is_position_behind(front)
		and absf(sedan._cockpit_camera.global_position.y-spawn_y) < 1.6)
	var eye_position: Vector3 = sedan._cockpit_camera.position
	var eye_basis: Basis = sedan._cockpit_camera.basis
	await _look(Vector2(110,-48),sedan)
	_check("captured mouse turns the cockpit head at its fixed seat without steering",
		not sedan._cockpit_camera.basis.is_equal_approx(eye_basis)
		and sedan._cockpit_camera.position.is_equal_approx(eye_position)
		and sedan._camera_arm.rotation.is_equal_approx(looked_chase)
		and sedan.global_basis.is_equal_approx(steering_basis))
	await _look(Vector2(3500,-3300),sedan)
	_check("cockpit look is bounded even on a large motion",
		is_equal_approx(sedan._cockpit_look.x,-sedan.COCKPIT_LOOK_YAW_LIMIT)
		and is_equal_approx(sedan._cockpit_look.y,sedan.COCKPIT_LOOK_PITCH_UP)
		and sedan._cockpit_camera.position.is_equal_approx(eye_position))
	var cockpit_fov: float = sedan._cockpit_camera.fov
	_wheel(MOUSE_BUTTON_WHEEL_DOWN)
	await _frames(8)
	_check("cockpit keeps its FOV and does not overwrite chase zoom",sedan._cockpit_camera.fov == cockpit_fov
		and is_equal_approx(sedan._camera_zoom_target,closer))

	# An echo is not a new view toggle, and a focused UI owns text input.
	_send(KEY_V,true,true)
	await tree.process_frame
	_send(KEY_V,false)
	_check("held/echo V does not bounce back to chase",sedan.is_cockpit_view())
	var line := LineEdit.new()
	shell.get_node("OverworldHUD").add_child(line)
	line.grab_focus()
	await tree.process_frame
	var limits_basis: Basis = sedan._cockpit_camera.basis
	await _key(KEY_V)
	await _look(Vector2(-140,40))
	_check("focused text input owns hotkeys and the vehicle does not steal its pointer",
		sedan.is_cockpit_view() and sedan._cockpit_camera.basis.is_equal_approx(limits_basis))
	line.release_focus()
	line.queue_free()
	await tree.process_frame

	await _key(KEY_V)
	_check("switching back restores exact chase zoom and independent orbit",not sedan.is_cockpit_view()
		and get_viewport().get_camera_3d() == sedan._camera and is_equal_approx(sedan._camera_zoom_target,closer)
		and sedan._camera_arm.rotation.is_equal_approx(looked_chase))
	await _key(KEY_V)
	map._update_drive_hud(player)
	_check("Rochester car HUD advertises the actual V action",map._drive_readout._help.text.contains("V view"))
	var start := sedan.global_position
	Input.action_press("move_forward")
	# Observe both the launch and continued throttle. A 5.5 m requirement
	# after only 83 ticks assumed faster pickup than the tuned sedan.
	await _frames(83)
	var launch_distance:=sedan.global_position.distance_to(start)
	var launch_speed:float=sedan.speed_kmh()
	await _frames(27)
	Input.action_release("move_forward")
	_check("normal throttle, floor collision and measured speed work in cockpit",
		launch_distance>3.5 and launch_speed>20.0 and sedan.global_position.distance_to(start)>7.0 and sedan.speed_kmh()>launch_speed
		and sedan.is_on_floor() and sedan.is_cockpit_view() and sedan.collision_mask == 1)
	Input.action_press("jump")
	await _frames(110)
	Input.action_release("jump")

	KeybindManager.rebind(&"toggle_camera_mode",KEY_F7)
	await _key(KEY_V)
	_check("former V binding no longer switches the view",sedan.is_cockpit_view())
	await _key(KEY_F7)
	_check("remapped view key selects chase and is reflected in the HUD",not sedan.is_cockpit_view()
		and KeybindManager.get_key_label(&"toggle_camera_mode") == "F7")
	map._update_drive_hud(player)
	_check("driving hint updates with the real saved remap",map._drive_readout._help.text.contains("F7 view"))
	await _key(KEY_F7)
	await _key(KEY_E)
	_check("dismount from cockpit restores the previous foot camera and controls",sedan.driver == null
		and get_viewport().get_camera_3d() == foot_camera and player.visible
		and player.is_input_enabled() and player.is_processing_unhandled_input()
		and player._camera_rig.mode() == foot_mode)
	await _key(KEY_F7)
	_check("the view action still belongs to the player when on foot",player._camera_rig.mode() != foot_mode
		and not sedan.is_cockpit_view())
	await _key(KEY_E)
	_check("remount remembers view choice but returns the seat to forward framing",sedan.driver == player
		and sedan.is_cockpit_view() and not player.visible
		and sedan._cockpit_camera.basis.is_equal_approx(eye_basis))
	await _key(KEY_E)
	KeybindManager.rebind(&"toggle_camera_mode",KEY_V)
	tree.quit(0 if _fail == 0 else 1)


func _windshield_clear(sedan: CharacterBody3D) -> bool:
	var visual: Node3D = sedan._cockpit_eye.get_parent()
	var eye: Vector3 = sedan._cockpit_camera.position
	var glass := PackedVector3Array()
	var opaque := PackedVector3Array()
	var count := 0
	for node in visual.find_children("*","MeshInstance3D",true,false):
		var part := node as MeshInstance3D
		if not (part.mesh is ArrayMesh):
			return false
		var mesh := part.mesh as ArrayMesh
		var local := sedan.global_transform.affine_inverse()*part.global_transform
		for surface in mesh.get_surface_count():
			var material := mesh.surface_get_material(surface) as StandardMaterial3D
			var tinted := material != null and material.transparency in [BaseMaterial3D.TRANSPARENCY_ALPHA,
				BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS] \
				and material.albedo_color.a > 0.0 and material.albedo_color.a <= 0.2
			var arrays := mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var triangles: PackedVector3Array
			if tinted:
				triangles = glass
				for index in indices:
					triangles.append(local*vertices[index])
				glass = triangles
			else:
				triangles = opaque
				for index in indices:
					triangles.append(local*vertices[index])
				opaque = triangles
		count += 1
	if count != 7 or glass.is_empty() or opaque.is_empty():
		return false
	for pitch in [3.0,-3.0,-9.0]:
		var ray := Vector3(0.0,tan(deg_to_rad(pitch)),-1.0).normalized()
		if not _hits_mesh(eye,ray,glass) or _hits_mesh(eye,ray,opaque):
			return false
	return true


func _hits_mesh(eye: Vector3, ray: Vector3, triangle_vertices: PackedVector3Array) -> bool:
	for i in range(0,triangle_vertices.size(),3):
		if Geometry3D.ray_intersects_triangle(eye,ray,triangle_vertices[i],
				triangle_vertices[i+1],triangle_vertices[i+2]) != null:
			return true
	return false


func _frames(n: int) -> void:
	for i in range(n):
		await get_tree().physics_frame


func _look(pixels: Vector2, ride: CharacterBody3D = null) -> void:
	# Dummy display cannot capture the mouse. Check transform math in that run;
	# the rendered Wayland variant covers the real captured-input routing.
	if ride != null and DisplayServer.get_name() == "headless":
		ride.call("_apply_mouse_look",pixels)
		await get_tree().process_frame
		return
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(960,540)
	motion.global_position = motion.position
	motion.relative = pixels
	motion.screen_relative = pixels
	Input.parse_input_event(motion)
	await get_tree().process_frame


func _wheel(button: MouseButton) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = true
	event.position = Vector2(900,500)
	event.global_position = event.position
	Input.parse_input_event(event)


func _send(code: Key, pressed: bool, is_echo: bool = false) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.physical_keycode = code
	key.pressed = pressed
	key.echo = is_echo
	Input.parse_input_event(key)


func _key(code: Key) -> void:
	_send(code,true)
	await get_tree().process_frame
	_send(code,false)
	await get_tree().process_frame


func _press(root: Node, label: String) -> void:
	for node in root.find_children("*","Button",true,false):
		if node.text == label and node.visible and not node.disabled:
			node.pressed.emit()
			return
	_check("visible button: "+label,false)
	get_tree().quit(1)


func _check(label: String, good: bool) -> void:
	if not good:
		_fail += 1
	print("FQ_COCKPIT ", "PASS " if good else "FAIL ", label)
