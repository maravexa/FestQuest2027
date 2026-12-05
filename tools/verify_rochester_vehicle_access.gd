## Real interact input, real roster avatar and imported car doors in Rochester.
extends "res://tools/verify_festquest_rochester_ride_contacts.gd"

func _exercise() -> void:
	var tree := get_tree()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var router: MapRouter = tree.current_scene.get_node("MapRouter")
	var deadline := Time.get_ticks_msec()+100000
	while router.current_map_id != &"fq_rochester" or router._transitioning or tree.current_scene.get_node("OverworldController")._booting:
		if Time.get_ticks_msec() > deadline:
			_check("production menu arrived in Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var player: CharacterBody3D = MapContext.instance.player
	var model: Node3D = player.get_node("PlayerModel")
	var sedan: CharacterBody3D = map.get_node("Sedan")
	var bike: CharacterBody3D = map.get_node("Motorcycle")
	var source: Vector3 = sedan.global_position
	var tile_safe := Vector3(source.x,map.elevation_at(source.x,source.z)+25.0,source.z)
	var floor := _make_surface(map,tile_safe,[Vector2(-7,0),Vector2(8,0)])
	var ride_at := tile_safe+Vector3(0,0.185,0)
	sedan.global_position = ride_at
	sedan.rotation = Vector3.ZERO
	bike.global_position = ride_at+Vector3(5,0,0)
	bike.rotation = Vector3.ZERO
	for step in range(4):
		await tree.physics_frame
	var expected_mask := player.collision_mask
	var expected_layer := player.collision_layer
	var original_camera := get_viewport().get_camera_3d()
	_check("both factory doors are independent imported mesh pivots",
		sedan._doors[0] is MeshInstance3D and sedan._doors[1] is MeshInstance3D
		and sedan._doors[0].mesh.get_surface_count()>=3 and sedan._doors[1].mesh.get_surface_count()>=3)
	player.global_position = sedan.to_global(Vector3(-1.20,0.75,0.21))
	for step in 3:
		await tree.physics_frame
	await _action("interact")
	await tree.process_frame
	_check("E reserves sedan, keeps visible avatar and disables foot collision/input",
		sedan.is_access_transition() and map._occupied==sedan and player.visible
		and player.collision_mask==0 and not player.is_input_enabled())
	var parked := sedan.global_position
	Input.action_press("move_forward")
	await _action("interact") # A repeated press must not start exit while the door is opening.
	var widest := 0.0
	var visible_range := 0.0
	var ground_root := model.global_position
	var door_shot := false
	var motion_locked := true
	for frame in 180:
		if not sedan.is_access_transition():
			break
		var door_yaw: float = sedan._doors[0].rotation.y if is_instance_valid(sedan._doors[0]) else 0.0
		widest = maxf(widest,absf(door_yaw))
		visible_range = maxf(visible_range,model.global_position.distance_to(ground_root))
		motion_locked = motion_locked and sedan.global_position.distance_to(parked)<0.05
		if not door_shot and widest>0.9 and visible_range>0.24:
			door_shot = true
			await _capture("sedan-opening.png")
		await tree.physics_frame
	Input.action_release("move_forward")
	_check("actual left door opens, avatar moves to seat, repeated E and throttle ignored",widest>=1.02 and visible_range>0.47 and motion_locked)
	_check("left door closes and the chase camera hands over",not sedan.is_access_transition()
		and is_zero_approx(sedan._doors[0].rotation.y) and sedan.driver==player and not player.visible and get_viewport().get_camera_3d()==sedan._camera)
	for tick in 20:
		await tree.physics_frame
	sedan._cockpit_preferred = true
	sedan._apply_seated_camera()
	await _action("interact")
	await tree.process_frame
	_check("cockpit exits through an exterior presentation before restoring input",
		sedan.is_access_transition() and sedan._access.exiting and player.visible and not player.is_input_enabled()
		and get_viewport().get_camera_3d()==sedan._camera)
	var reopen := 0.0
	for frame in 100:
		if not sedan.is_access_transition():
			break
		reopen = maxf(reopen,absf(sedan._doors[0].rotation.y))
		await tree.physics_frame
	_check("driver-side exit uses open-close door, then restores camera and capsule",
		reopen > 1.0 and map._occupied==null and sedan.driver==null and player.is_input_enabled()
		and player.collision_layer==expected_layer and player.collision_mask==expected_mask and get_viewport().get_camera_3d()==original_camera
		and player.global_position.x<sedan.global_position.x-0.95)
	# A passenger-side approach uses two exterior corners, never through the shell.
	player.global_position = sedan.to_global(Vector3(1.25,0.75,0.22))
	await tree.physics_frame
	await _action("interact")
	await tree.process_frame
	_check("passenger-side approach follows validated outside corners",sedan.is_access_transition() and sedan._access._approach.size()==4)
	map.prepare_for_map_exit()
	_check("forced map teardown cancels approach and restores input without an orphaned transition",
		not sedan.is_access_transition() and sedan.driver==null and map._occupied==null and player.is_input_enabled()
		and player.collision_mask==expected_mask)
	# The rigged player takes the bike on its near side and ends in the existing hand/foot IK.
	player.global_position = bike.to_global(Vector3(-1.07,0.75,0.19))
	await tree.physics_frame
	await _action("interact")
	await tree.process_frame
	_check("bike begins a separate mount pose",bike.is_access_transition() and not bike._access.exiting)
	var changed_rider_pose := false
	var mounted_frame := false
	var rig := model.find_child("Skeleton3D",true,false) as Skeleton3D
	if bike.is_access_transition() and is_instance_valid(rig):
		var thigh := rig.find_bone("thigh_r")
		var before := rig.get_bone_pose_rotation(thigh) if thigh>=0 else Quaternion.IDENTITY
		for tick in 100:
			if not bike.is_access_transition():
				break
			if thigh>=0 and absf(before.dot(rig.get_bone_pose_rotation(thigh)))<0.97:
				changed_rider_pose = true
				if not mounted_frame:
					mounted_frame = true
					await _capture("bike-mount.png")
			await tree.physics_frame
	_check("bike animates the swing leg and attaches the existing rider IK visibly",
		changed_rider_pose and bike._rider!=null and player.visible and not bike.is_access_transition())
	for tick in 20:
		await tree.physics_frame
	await _action("interact")
	await tree.process_frame
	_check("parked bike starts animated dismount",bike.is_access_transition() and bike._access.exiting)
	for tick in 100:
		if not bike.is_access_transition():
			break
		await tree.physics_frame
	_check("bike dismount clears IK and restores input and physics without a height pop",
		bike._rider==null and bike.driver==null and map._occupied==null and player.is_input_enabled()
		and player.collision_mask==expected_mask and absf(player.world_feet_y()-tile_safe.y)<0.12)
	floor.queue_free()
	tree.quit(0 if _fail==0 else 1)


func _capture(filename: String) -> void:
	var folder := OS.get_environment("FQ_ACCESS_CAPTURE")
	if folder.is_empty():
		return
	await RenderingServer.frame_post_draw
	var frame := get_viewport().get_texture().get_image()
	if frame != null and not frame.is_empty():
		frame.save_png(folder.path_join(filename))
