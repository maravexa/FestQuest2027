## Production startup and ordinary controls, with the travel samples taken in meters from physics.
extends "res://tools/verify_festquest_rochester.gd"

const MPS_TO_MPH := 3600.0/1609.344
const WEST_MAIN_FORWARD := Vector3(0.960,0.0,-0.281)

func _exercise() -> void:
	var tree := get_tree()
	var started := Time.get_ticks_msec()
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
		if Time.get_ticks_msec()-started > 80_000:
			_check("normal game entry reaches the Rochester player",false)
			tree.quit(1)
			return
		await tree.process_frame
	var player := MapContext.instance.player
	var world := MapContext.instance.active_map
	var gait: HumanoidAnimator = player._animator
	var forward := WEST_MAIN_FORWARD.normalized()
	player.camera_gimbal.rotation.y = atan2(-forward.x,-forward.z)
	await _physics_frames(18)
	_check("standing on West Main's real ground reads zero MPH",
		player.is_on_floor() and player.is_on_foot_speed_available() and player.on_foot_speed_mps() < 0.05)
	# Use the real movement and sprint bindings. No velocity injection or artificial ground;
	# only lock the test camera heading along the starting sidewalk.
	Input.action_press("move_forward")
	var walking := await _travel(player,forward)
	var walking_clip: StringName = gait.get_player().assigned_animation if gait != null else ""
	_check("actual walking %.2f MPH matches displacement, with the Walk clip (%s)" %
		[walking.x*MPS_TO_MPH,walking_clip],
		absf(walking.x*MPS_TO_MPH-3.02) < 0.30 and absf(walking.x-walking.y) < 0.13
		and gait != null and walking_clip == gait.clip_for(HumanoidClipMap.WALK))
	var stamina_before := PlayerVitals.current_stamina
	Input.action_press("sprint")
	var running := await _travel(player,forward)
	var running_clip: StringName = gait.get_player().assigned_animation if gait != null else ""
	_check("actual running %.2f MPH matches displacement, with the Run clip and stamina use (%s)" %
		[running.x*MPS_TO_MPH,running_clip],
		absf(running.x*MPS_TO_MPH-8.95) < 0.50 and absf(running.x-running.y) < 0.19
		and gait != null and running_clip == gait.clip_for(HumanoidClipMap.RUN)
		and PlayerVitals.current_stamina < stamina_before)
	PlayerVitals.set_regen_suppressed(true)
	PlayerVitals.spend_stamina(PlayerVitals.current_stamina)
	var exhausted := await _travel(player,forward)
	_check("holding run on empty stamina returns to measured walking %.2f MPH" %
		[exhausted.x*MPS_TO_MPH],PlayerVitals.current_stamina == 0
		and absf(exhausted.x*MPS_TO_MPH-3.02) < 0.42 and absf(exhausted.x-exhausted.y) < 0.14)
	Input.action_release("sprint")

	# A test-only wall on the actual sidewalk isolates the collision-vs-requested-speed contract.
	var obstacle := _stand_wall(world,player.global_position+forward*1.20,forward)
	var blocked := await _travel(player,forward,89)
	_check("holding forward against collision still measures zero actual speed (%.2f MPH)" %
		[blocked.x*MPS_TO_MPH],player.is_on_wall() and blocked.x < 0.08 and blocked.y < 0.08)
	Input.action_release("move_forward")
	obstacle.queue_free()
	PlayerVitals.set_regen_suppressed(false)
	PlayerVitals.restore_stamina(PlayerVitals.max_stamina)
	await _physics_frames(14)
	_check("releasing movement returns to a zero reading",player.on_foot_speed_mps() < 0.06)
	player.set_input_enabled(false)
	_check("UI-owned input disables the walking readout",
		not player.is_on_foot_speed_available() and player.on_foot_speed_mps() == 0.0)
	player.set_input_enabled(true)

	router.transition_to(&"fq_apartment")
	started = Time.get_ticks_msec()
	while router._transitioning or router.current_map_id != &"fq_apartment":
		if Time.get_ticks_msec()-started > 40_000:
			_check("normal transition reaches a separate map after Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	await _physics_frames(8)
	_check("persistent player retains other maps' arcade profile and animation thresholds",
		MapContext.instance.player == player and not player.is_on_foot_speed_available()
		and is_equal_approx(player._motor.move_speed,player.MOVE_SPEED)
		and is_equal_approx(player._motor.sprint_multiplier,player.SPRINT_MULTIPLIER)
		and gait != null and is_equal_approx(gait._walk_run_threshold,HumanoidAnimator.WALK_RUN_THRESHOLD))
	tree.quit(0 if _fail == 0 else 1)


func _travel(player: CharacterBody3D, forward: Vector3, settle_frames := 36) -> Vector2:
	for frame in settle_frames:
		player._auto_center_active = false
		player.camera_gimbal.rotation.y = atan2(-forward.x,-forward.z)
		await get_tree().physics_frame
	const SAMPLES := 14
	var start := player.global_position
	var measured := 0.0
	for frame in SAMPLES:
		player._auto_center_active = false
		player.camera_gimbal.rotation.y = atan2(-forward.x,-forward.z)
		await get_tree().physics_frame
		measured += player.on_foot_speed_mps()
	var dx := player.global_position-start
	return Vector2(measured/SAMPLES,Vector2(dx.x,dx.z).length()*Engine.physics_ticks_per_second/SAMPLES)


func _physics_frames(count: int) -> void:
	for frame in count:
		await get_tree().physics_frame


func _stand_wall(world: Node3D, pos: Vector3, forward: Vector3) -> StaticBody3D:
	var wall := StaticBody3D.new()
	var hull := CollisionShape3D.new()
	var rectangle := BoxShape3D.new()
	rectangle.size = Vector3(5.0,4.0,0.25)
	hull.shape = rectangle
	wall.add_child(hull)
	world.add_child(wall)
	wall.look_at_from_position(pos,pos+forward,Vector3.UP)
	return wall
