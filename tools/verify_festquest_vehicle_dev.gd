extends Node
## Exercises the real Rochester entrypoint and the remappable physical Dev keys.
var _fail := 0


func _ready() -> void:
	var temp := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if temp.is_empty() or not OS.get_user_data_dir().begins_with(temp+"/"):
		get_tree().quit(2)
		return
	call_deferred("_exercise")


func _exercise() -> void:
	var tree := get_tree()
	Engine.physics_ticks_per_second = 60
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
	while router.current_map_id != &"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()-boot > 65000:
			_check("production entry reached Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var player := MapContext.instance.player
	var build := shell.get_node("BuildModeController") as BuildModeController
	_check("production entry reached Rochester with Dev Mode off",map.is_content_ready() and not build.active)
	DevTools.set_dev_tools_enabled(true)
	_check("profile DEV TOOLS unlocked for the inactive-mode control",DevTools.is_dev_tools_enabled() and not build.active)
	for vehicle in ["Sedan","Motorcycle"]:
		var ride := map.get_node(vehicle) as CharacterBody3D
		player.global_position = ride.global_position+Vector3(2.3,1.35,0)
		await _frames(2)
		await _key(KEY_E)
		_check(vehicle+" mounts through physical E",ride.driver == player and not player.is_processing_unhandled_input())
		if ride.driver != player:
			continue
		await _normal_controls(ride,build)
		await _dev_controls(map,ride,player,build)
		if ride.driver == player:
			ride.release_driver(true)
			map._occupied = null
	DevTools.set_dev_tools_enabled(false)
	tree.quit(0 if _fail == 0 else 1)


func _normal_controls(ride: CharacterBody3D, build: BuildModeController) -> void:
	Input.action_press("move_forward")
	await _frames(68)
	var before: int = ride.speed_kmh()
	Input.action_release("move_forward")
	var was_on_floor := ride.is_on_floor()
	var y := ride.global_position.y
	_send_key(KEY_SPACE,true)
	_send_key(KEY_SHIFT,true)
	await _frames(36)
	var slower: bool = ride.speed_kmh() < before
	_send_key(KEY_SPACE,false)
	_send_key(KEY_SHIFT,false)
	Input.action_release("move_forward")
	_check(str(ride.name)+" normal Space remains the brake even with DEV TOOLS installed",
		was_on_floor and not build.active and not ride._dev_flying and slower and absf(ride.global_position.y-y)<1.65)
	# An inactive-mode Shift cannot increase the speed cap even at that cap.
	ride._forward_speed = ride.top_speed-0.1
	Input.action_press("move_forward")
	_send_key(KEY_SHIFT,true)
	await _frames(12)
	_check(str(ride.name)+" Shift alone cannot exceed the normal driving cap",
		ride._forward_speed <= ride.top_speed+0.001 and not ride._dev_flying)
	Input.action_release("move_forward")
	_send_key(KEY_SHIFT,false)
	ride.reset_developer_motion()
	await _frames(5)


func _dev_controls(map: Node3D, ride: CharacterBody3D, player: CharacterBody3D, build: BuildModeController) -> void:
	await _key(KEY_B)
	_check(str(ride.name)+" real B toggles the actual Build Mode",build.active and not ride._dev_flying)
	var y := ride.global_position.y
	_send_key(KEY_R,true)
	_send_key(KEY_SPACE,true)
	await _frames(6)
	_send_key(KEY_SPACE,true,true)
	await _frames(14)
	_check(str(ride.name)+" Space toggles hover once; held lift and key-repeat do not jump",
		ride._dev_flying and absf(ride.global_position.y-y)<0.18 and not player._fly_mode
		and ride.floor_snap_length == 0.0)
	_send_key(KEY_R,false)
	_send_key(KEY_SPACE,false)
	await _frames(3)

	await _key(KEY_TAB)
	var before_menu_y := ride.global_position.y
	_send_key(KEY_R,true)
	await _key(KEY_SPACE)
	await _frames(15)
	_send_key(KEY_R,false)
	_check("Build palette owns input: no hidden toggle or ascent", build._palette_layer.visible
		and ride._dev_flying and absf(ride.global_position.y-before_menu_y)<0.10)
	await _key(KEY_TAB)
	await _frames(4)

	var roof := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(8.0,0.60,8.0)
	shape.shape = slab
	roof.add_child(shape)
	map.add_child(roof)
	roof.global_position = ride.global_position+Vector3.UP*4.1
	await _frames(2)
	var base := ride.global_position.y
	var roof_hit := false
	_send_key(KEY_R,true)
	for i in range(64):
		await get_tree().physics_frame
		roof_hit = roof_hit or ride.is_on_ceiling()
	_send_key(KEY_R,false)
	_check(str(ride.name)+" R lifts but still hits a solid ceiling",roof_hit and ride.global_position.y > base+2.5
		and ride.global_position.y < base+4.1 and not ride.try_exit())
	roof.queue_free()
	await _frames(3)
	var f_start := ride.global_position.y
	_send_key(KEY_F,true)
	await _frames(22)
	_send_key(KEY_F,false)
	_check(str(ride.name)+" F descends only when deliberately held",ride._dev_flying and ride.global_position.y < f_start-0.7)
	_send_key(KEY_R,true)
	await _frames(64)
	_send_key(KEY_R,false)
	await _frames(23)

	# Seed the reference speed to exercise the boost threshold on a compact
	# route. From here the real action + physics must accelerate the car.
	ride._forward_speed = ride.top_speed-0.2
	ride._motion = -ride.global_basis.z*ride._forward_speed
	Input.action_press("move_forward")
	_send_key(KEY_SHIFT,true)
	await _frames(34)
	var boosted: float = ride._forward_speed
	_send_key(KEY_SHIFT,false)
	await _frames(15)
	_check(str(ride.name)+" Shift exceeds normal cap only in Dev Mode; release decelerates smoothly",
		boosted > ride.top_speed+3.0 and ride._forward_speed > ride.top_speed and ride._forward_speed < boosted-1.0)
	Input.action_release("move_forward")
	ride._forward_speed = 0.0
	ride._motion = Vector3.ZERO
	await _frames(10)

	await _key(KEY_SPACE)
	# The physics_frame signal is emitted before vehicle physics for that tick.
	await _frames(2)
	_check(str(ride.name)+" second Space starts a bounded landing",not ride._dev_flying and ride._dev_landing
		and ride.floor_snap_length > 0.0 and not ride.try_exit())
	await _frames(180)
	_check(str(ride.name)+" landing reaches real ground without ejecting",ride.is_on_floor() and ride.driver == player and not ride._dev_landing)
	if ride.name == &"Sedan":
		await _test_dev_bounds(map,ride,player)
	else:
		await _key(KEY_SPACE)
		# Hover explicitly requires a neutral physics tick before accepting lift.
		await _frames(2)
		var lift_origin := ride.global_position.y
		_send_key(KEY_R,true)
		await _frames(38)
		var lift_height := ride.global_position.y-lift_origin
		_check("Motorcycle is climbing before testing Dev exit (rise=%.3f vy=%.3f armed=%s)" %
			[lift_height,ride.velocity.y,str(ride._dev_lift_armed)],
			ride._dev_flying and lift_height > 2.0 and ride.velocity.y > 0.0)
		await _key(KEY_B)
		# An input/process frame is not proof the vehicle ran another physics step.
		await _frames(2)
		var lift_held := Input.is_action_pressed("fly_up")
		_check("B exits Dev Mode and starts landing despite held lift (active=%s flying=%s landing=%s vy=%.3f R=%s)" %
			[str(build.active),str(ride._dev_flying),str(ride._dev_landing),ride.velocity.y,str(lift_held)],
			not ride._dev_flying and ride._dev_landing and ride.velocity.y <= 0.0 and not build.active and lift_held)
		_send_key(KEY_R,false)
		await _frames(150)
	await _key(KEY_E)
	_check(str(ride.name)+" ordinary E restores on-foot input after landing",
		ride.driver == null and player.visible and player.is_processing_unhandled_input() and not player._fly_mode)


func _test_dev_bounds(map: Node3D, ride: CharacterBody3D, player: CharacterBody3D) -> void:
	await _key(KEY_SPACE)
	await _frames(2)
	var sd := ride.global_position
	var surface: float = map.elevation_at(sd.x,sd.z)
	var ceiling := minf(ride.DEV_FLIGHT_WORLD_CEILING,surface+ride.DEV_FLIGHT_GROUND_CLEARANCE)
	ride.global_position.y = ceiling-0.22
	_send_key(KEY_R,true)
	await _frames(36)
	var lift_held := Input.is_action_pressed("fly_up")
	_check("held ascent stops at the real above-terrain ceiling (y=%.4f cap=%.4f vy=%.4f flying=%s armed=%s R=%s)" %
		[ride.global_position.y,ceiling,ride.velocity.y,str(ride._dev_flying),str(ride._dev_lift_armed),str(lift_held)],
		ride.global_position.y <= ceiling+0.01 and ride.global_position.y > ceiling-0.19 and ride._dev_flying and lift_held)
	_send_key(KEY_R,false)
	# Restage on the real eastern map boundary. From there a boost and
	# simulated steering input must still honor the loaded bounds gate.
	var edge := Vector2(9214,2200)
	ride.global_position = Vector3(edge.x,map.elevation_at(edge.x,edge.y)+12.0,edge.y)
	ride.rotation.y = -PI*0.5
	player.global_position = ride.global_position+Vector3.UP*1.65
	for i in range(150):
		if map.ready_for_motion(ride.global_position):
			break
		await get_tree().process_frame
	_check("last real map tile is ready, tile outside the extent is not",
		map.ready_for_motion(ride.global_position) and not map.ready_for_motion(ride.global_position+Vector3(12,0,0)))
	Input.action_press("move_forward")
	_send_key(KEY_SHIFT,true)
	await _frames(60)
	_send_key(KEY_SHIFT,false)
	Input.action_release("move_forward")
	_check("boosted flight cannot escape the loaded end of Rochester",ride.global_position.x < 9216
		and map.ready_for_motion(ride.global_position) and ride._forward_speed < 7.0)
	await _key(KEY_B)
	await _frames(165)
	_check("B exit at map edge lands and preserves usable collision",
		ride.is_on_floor() and not ride._dev_landing and ride.global_position.x < 9216)


func _frames(n: int) -> void:
	for i in range(n):
		await get_tree().physics_frame


func _send_key(code: Key, pressed: bool, echo: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	event.echo = echo
	Input.parse_input_event(event)


func _key(code: Key) -> void:
	_send_key(code,true)
	await get_tree().process_frame
	_send_key(code,false)
	await get_tree().process_frame


func _press(root: Node, label: String) -> void:
	for node in root.find_children("*","Button",true,false):
		if node.text == label and node.visible and not node.disabled:
			node.pressed.emit()
			return
	_check("visible button: "+label,false)
	get_tree().quit(1)


func _check(label: String, passed: bool) -> void:
	if not passed:
		_fail += 1
	print("FQ_VDEV ", "PASS " if passed else "FAIL ", label)
