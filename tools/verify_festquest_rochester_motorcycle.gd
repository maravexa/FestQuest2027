## Production-menu smoke for the adapted motorcycle, distinct from its collision rig.
extends "res://tools/verify_festquest_rochester.gd"

const Vehicle := preload("res://ff27/scripts/rochester/rochester_vehicle.gd")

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
	var controller := shell.get_node("OverworldController")
	while router.current_map_id != &"fq_rochester" or router._transitioning or controller._booting:
		if Time.get_ticks_msec() - boot > 80_000:
			_check("normal menu reached Rochester", false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var bike := map.get_node("Motorcycle") as CharacterBody3D
	var player := MapContext.instance.player
	var model := player.get_node("PlayerModel") as Node3D
	var original_model_pose := model.transform
	var original_rig := model.find_child("HumanoidAnimator",true,false) as HumanoidAnimator
	var visual := bike.find_child("RochesterMotorcycleVisual", true, false) as Node3D
	_check("production Rochester uses the CC0 road motorcycle rather than the block fallback", visual != null)
	if visual == null:
		tree.quit(1)
		return
	_verify_model(bike, visual)
	var clock := shell.get_node("DayNightCycle") as DayNightCycle
	var raster := OS.get_environment("FQ_MOTORCYCLE_RASTER") == "1"
	if raster:
		tree.root.size = Vector2i(1920, 1080)
		clock.set_time_paused(true)
		clock.skip_to_phase(&"noon")
		await _parked_photo(map, bike)
	# Put the actual actor by the bike's side at the downtown West Main depot;
	# use the regular E interaction rather than a test-only admission API.
	player.global_position = bike.global_position + Vector3(1.6, 1.35, 0.75)
	for i in 6:
		await tree.physics_frame
	await _key(KEY_E)
	await _settle_access(bike)
	_check("real E mounts motorcycle and leaves existing chase camera and lights active",
		bike.driver == player and map._occupied == bike and map.is_driving()
		and bike._camera.current and not bike.has_cockpit_view() and player.visible
		and player.collision_layer == 0 and player.collision_mask == 0
		and bike._headlight.visible and bike._tail_light.visible)
	if bike.driver != player:
		tree.quit(1)
		return
	await _check_rider(player,bike,model,original_rig)
	if raster:
		await _parked_photo(map,bike,"motorcycle-day-rider")
	# The live spawn parks the sedan one car length ahead of the bike.
	# Isolate straight-line driving by clearing that lane only in this fixture.
	var sedan := map.get_node("Sedan") as CharacterBody3D
	sedan.global_position -= sedan.global_basis.x * 15.0
	var start := bike.global_position
	var wheel: Node3D = bike._bike_wheels[0]
	var before := wheel.basis
	var grounded := 0
	Input.action_press("move_forward")
	for i in 95:
		await tree.physics_frame
		grounded += int(bike.is_on_floor())
	Input.action_release("move_forward")
	var travel := bike.global_position.distance_to(start)
	var mph: int = bike.road_speed_mph()
	_check("gradual acceleration and motion-driven wheel spin (%.1f m, %d MPH, %d/95 grounded)" % [travel, mph, grounded],
		travel > 8.0 and mph > 15 and grounded > 65 and not wheel.basis.is_equal_approx(before))
	var running: float = bike._tail_light.light_energy
	var lens: StandardMaterial3D = bike._tail_lenses[0]
	var running_glow := lens.emission_energy_multiplier
	Input.action_press("jump")
	for i in 8:
		await tree.physics_frame
	_check("Space keeps its handbrake and brightens the new tail lens and road light",
		bike._brake_lights_active and bike._tail_light.light_energy > running * 2.0
		and lens.emission_energy_multiplier > running_glow * 2.0)
	Input.action_release("jump")
	for i in 6:
		await tree.physics_frame
	_check("releasing Space returns both lens and road light to running level",
		not bike._brake_lights_active and is_equal_approx(bike._tail_light.light_energy, running)
		and is_equal_approx(lens.emission_energy_multiplier, running_glow))
	if raster:
		clock.skip_to_phase(&"midnight")
		await _night_photo(map, bike)
	# Allow both the physical stop and the controller's intentionally filtered
	# speed to settle. A fixed delay can send E before the animated access
	# threshold even though the commanded speed already reads zero.
	Input.action_press("jump")
	var stationary:=false
	for i in 180:
		await tree.physics_frame
		stationary=bike.is_on_floor() and absf(bike._forward_speed)<=Vehicle.ACCESS_STOP_MPS \
			and bike._actual_speed<=Vehicle.ACCESS_STOP_MPS
		if stationary:
			break
	Input.action_release("jump")
	_check("bike settles below the animated dismount speed threshold",stationary)
	await _key(KEY_E)
	await _settle_access(bike)
	_check("real E on a stopped bike restores on-foot play and disables both road lights",
		bike.driver == null and player.visible and player.is_input_enabled()
		and not bike._headlight.visible and not bike._tail_light.visible
		and model.get_parent() == player and model.transform.is_equal_approx(original_model_pose)
		and not is_instance_valid(bike._rider) and player.collision_mask != 0)
	tree.quit(0 if _fail == 0 else 1)


## Entry/exit are now animated; check seated/dismounted state after handoff.
func _settle_access(bike: CharacterBody3D) -> void:
	await get_tree().physics_frame
	for i in range(180):
		if not bike.is_access_transition():
			break
		await get_tree().physics_frame
	for i in range(6):
		await get_tree().physics_frame


func _check_rider(player: CharacterBody3D, bike: CharacterBody3D, model: Node3D,
		animator: HumanoidAnimator) -> void:
	var modifier: SkeletonModifier3D = bike._rider
	if modifier == null:
		_check("bike has mounted IK on the original skeleton", false)
		return
	for frame in 12:
		if modifier.contact_errors().size() == 4:
			break
		await get_tree().process_frame
	var pose: Array[Vector3] = []
	modifier.modification_processed.connect(func() -> void:
		pose.assign(_sample_rider_pose(bike._chassis,animator.get_skeleton()))
	,CONNECT_ONE_SHOT)
	for frame in 12:
		if not pose.is_empty():
			break
		await get_tree().process_frame
	_check_posture(pose)
	var errors: Dictionary = modifier.contact_errors()
	var worst := 0.0
	for value: float in errors.values():
		worst = maxf(worst,value)
	_check("same PlayerModel and skeleton solve four physical grip/peg contacts within 4cm (%s)" % [str(errors)],
		model.get_parent() == player and modifier.get_parent() == animator.get_skeleton()
		and errors.size() == 4 and worst < 0.04 and is_instance_valid(bike._rider_model))


func _check_posture(pose: Array[Vector3]) -> void:
	if pose.size() != 7:
		_check("mounted riding posture sampled during the actual skeleton modifier",false)
		return
	var shoulders := (pose[1]+pose[2])*0.5
	var knees := absf(pose[5].x-pose[6].x)
	var elbows := absf(pose[3].x-pose[4].x)
	var reach := pose[0].z-shoulders.z
	# Bike-local meters, measured on the built-in MakeHuman preview rider.
	# This catches the previous wide knee and elbow planes, not just a changed constant.
	_check("riding posture has tucked knees (%.0f cm), low elbows (%.0f cm apart), and forward shoulders (%.0f cm)" %
		[knees*100.0,elbows*100.0,reach*100.0],
		knees > 0.39 and knees < 0.56 and elbows < 0.61 and reach > 0.30
		and pose[1].y-pose[3].y > 0.19 and pose[2].y-pose[4].y > 0.19)


func _sample_rider_pose(chassis: Node3D, rig: Skeleton3D) -> Array[Vector3]:
	var pose: Array[Vector3] = []
	for bone: String in ["pelvis","upperarm_l","upperarm_r","lowerarm_l","lowerarm_r","calf_l","calf_r"]:
		var at := rig.find_bone(bone)
		if at < 0:
			return []
		pose.append(chassis.to_local(rig.to_global(rig.get_bone_global_pose(at).origin)))
	return pose


func _verify_model(bike: CharacterBody3D, visual: Node3D) -> void:
	var meshes := visual.find_children("*", "MeshInstance3D", true, false)
	var triangles := 0
	var surfaces := 0
	var bounds := AABB()
	for mesh_node: MeshInstance3D in meshes:
		var local: Transform3D = bike._chassis.global_transform.affine_inverse() * mesh_node.global_transform
		bounds = bounds.merge(local * mesh_node.get_aabb())
		for surface in mesh_node.mesh.get_surface_count():
			var arrays := mesh_node.mesh.surface_get_arrays(surface)
			surfaces += 1
			triangles += int(arrays[Mesh.ARRAY_INDEX].size() / 3.0)
	var colliders := bike.find_children("*", "CollisionShape3D", false, false)
	var hull := colliders[0] as CollisionShape3D if colliders.size() == 1 else null
	_check("original triangle count retained, batched into five render meshes (%d triangles, %d surfaces)" %
		[triangles, surfaces], meshes.size() == 5 and triangles == 17724 and surfaces < 18)
	_check("meter-scale road bike centered on unmodified collision, correct tire ground plane (%s)" % [bounds],
		absf(bounds.position.y + 0.18) < 0.003 and bounds.size.x > 0.65 and bounds.size.x < 0.95
		and bounds.size.z > 2.04 and bounds.size.z < 2.25 and bounds.size.y > 1.28 and bounds.size.y < 1.45
		and hull != null and hull.shape is CapsuleShape3D and is_equal_approx(hull.shape.height,1.90)
		and is_equal_approx(hull.shape.radius,0.31) and is_equal_approx(bike.top_speed,62.0))
	_check("front/rear wheel pivots match their axles; light sockets aim away from their front/rear lenses",
		bike._bike_wheels.size() == 2 and bike._bike_wheels[0].position.z < -0.70
		and bike._bike_wheels[1].position.z > 0.68 and bike._headlight.position.z < -0.65
		and bike._tail_light.position.z > 0.92 and (-bike._headlight.basis.z).dot(Vector3.FORWARD) > 0.95
		and (-bike._tail_light.basis.z).dot(Vector3.BACK) > 0.95)
	_check("no always-on road spotlights or imported brake/headlight glow, each lens independently controlled",
		not bike._headlight.visible and not bike._tail_light.visible and bike._bike_front_lens.emission_enabled
		and is_equal_approx(bike._bike_front_lens.emission_energy_multiplier,0.08)
		and bike._tail_lenses.size() == 1 and bike._tail_lenses[0].emission_enabled)


func _parked_photo(map: Node3D, bike: CharacterBody3D, key := "motorcycle-day") -> void:
	var camera := _photo_camera(map, bike, Vector3(2.95,1.47,-2.30), Vector3(0,0.55,0))
	var live := get_viewport().get_camera_3d()
	camera.make_current()
	var frame := await _frame(key)
	_check("daytime 1080p native raster captured on the regular map", frame != null and frame.get_size() == Vector2i(1920,1080))
	live.make_current()
	camera.queue_free()


func _night_photo(map: Node3D, bike: CharacterBody3D) -> void:
	bike.set_physics_process(false)
	var camera := _photo_camera(map, bike, Vector3(2.55,1.45,3.65), Vector3(0,0.34,-2.15))
	camera.make_current()
	bike._headlight.hide()
	bike._tail_light.hide()
	var dark := await _frame("motorcycle-midnight-lights-off")
	bike._headlight.show()
	var front_only := await _frame("motorcycle-midnight-headlight")
	bike._tail_light.show()
	var running := await _frame("motorcycle-midnight-running")
	bike._set_brake_light(true)
	var braking := await _frame("motorcycle-midnight-brake")
	var front: int = _changed(dark, front_only)
	var rear: int = _changed(front_only, running, 0.021)
	var brake: int = _changed(running, braking)
	_check("native 1080p A/B: front road illumination (%d px), rear running (%d px), stronger braking (%d px)" %
		[front, rear, brake], front > 150 and rear > 30 and brake > 40)
	bike._set_brake_light(false)
	bike._camera.make_current()
	camera.queue_free()
	bike.set_physics_process(true)


func _photo_camera(map: Node3D, bike: CharacterBody3D, from: Vector3, target: Vector3) -> Camera3D:
	var cam := Camera3D.new()
	cam.fov = 53.0
	map.add_child(cam)
	cam.look_at_from_position(bike.to_global(from), bike.to_global(target), Vector3.UP)
	return cam


func _frame(name: String) -> Image:
	for i in 8:
		await RenderingServer.frame_post_draw
	var frame := get_viewport().get_texture().get_image()
	if frame == null or frame.save_png(OS.get_environment("FQ_CONTRACT_USER_ROOT") + "/" + name + ".png") != OK:
		return null
	return frame


func _changed(a: Image, b: Image, threshold: float = 0.055) -> int:
	if a == null or b == null or a.get_size() != Vector2i(1920,1080) or a.get_size() != b.get_size():
		return 0
	const FRAME_PROBE_SIZE := Vector2i(320,180)
	var first := a.duplicate() as Image
	var second := b.duplicate() as Image
	first.resize(FRAME_PROBE_SIZE.x, FRAME_PROBE_SIZE.y)
	second.resize(FRAME_PROBE_SIZE.x, FRAME_PROBE_SIZE.y)
	var next := 0
	for y in FRAME_PROBE_SIZE.y:
		for x in FRAME_PROBE_SIZE.x:
			var before := first.get_pixel(x,y)
			var after := second.get_pixel(x,y)
			next += int(maxf(after.r-before.r,maxf(after.g-before.g,after.b-before.b)) > threshold)
	return next
