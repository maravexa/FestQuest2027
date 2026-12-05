## Normal Overworld entry and live shared avatar; isolated collision course
## above the starter tile so traffic routing variance cannot affect results.
extends "res://tools/verify_festquest_rochester_ride_contacts.gd"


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
	var router := shell.get_node("MapRouter") as MapRouter
	var started := Time.get_ticks_msec()
	while router.current_map_id != &"fq_rochester" or router._transitioning or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec() - started > 100000:
			_check("real starter menu loads Rochester", false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var driver: CharacterBody3D = MapContext.instance.player
	var car := map.get_node("Sedan") as CharacterBody3D
	var bike := map.get_node("Motorcycle") as CharacterBody3D
	var start := car.global_position
	var course := Vector3(start.x, map.elevation_at(start.x, start.z) + 24.0, start.z)
	_make_surface(map, course, [Vector2(-25.0, 0.0), Vector2(70.0, 0.0)])
	bike.global_position = course + Vector3(5.0, 0.22, 3.0)
	if not await _mount(car, driver, course):
		_check("E from actual controls mounts sedan", false)
		tree.quit(1)
		return
	var actor := await _create_walker(map, course + Vector3(0.48, 0, -8.0))
	if actor.is_empty():
		_check("Character Creator pedestrian available on test walk", false)
		tree.quit(1)
		return
	_drive(car, 24.0)
	var before_walk_contact := Vector3.ZERO
	for tick in 85:
		before_walk_contact=car._motion
		await tree.physics_frame
		if actor.has("ragdoll"):
			break
	_check("sedan physical player-controlled contact knocks down the actual Character Creator walker",
		actor.has("ragdoll") and float(actor.health) < 100.0 and not actor.hitbox.impact_enabled)
	var after_walk_contact:Vector3=car._motion
	var slowdown:=before_walk_contact.length()-after_walk_contact.length()
	var deviation:=rad_to_deg(before_walk_contact.angle_to(after_walk_contact))
	print("ROCHESTER_LIVE_PEDESTRIAN_CONTACT speed_loss=",slowdown," heading_change_deg=",deviation)
	_check("live pedestrian hit slows the sedan but does not deflect it",
		deviation<0.25 and slowdown>0.4 and slowdown<4.0 and after_walk_contact.z<-12.0)
	car.release_driver(true)
	actor.node.get_parent().queue_free()
	await tree.physics_frame

	# This mock site uses the production breakaway owner/geometry and real
	# animator but controls which participant is struck by the falling head.
	if not await _mount(car, driver, course):
		_check("E mounts sedan again for fixture test", false)
		tree.quit(1)
		return
	var pole := _make_breakaway(map, course + Vector3(0.0, 0.0, -8.0))
	_drive(car, 21.0)
	var debris: Node3D
	for tick in 30:
		await tree.physics_frame
		var candidates := tree.get_nodes_in_group("rochester_falling_fixture")
		if not candidates.is_empty():
			debris = candidates[0] as Node3D
			break
	_check("sedan contact detaches the owned traffic fixture into a real rigid body",
		is_instance_valid(debris) and pole.get_child(0).disabled)
	var falling_actor: Dictionary = {}
	if is_instance_valid(debris):
		# The car can no longer tag the walker: only the already-released
		# physics pole is travelling after its collision.
		car.release_driver(true)
		car.set_physics_process(false)
		car.global_position = course + Vector3(-6.0, 0.20, 6.0)
		falling_actor = await _create_walker(map, course + Vector3(0.0, 0.0, -10.0))
		for tick in 80:
			if falling_actor.has("ragdoll"):
				break
			await tree.physics_frame
		car.set_physics_process(true)
	_check("falling fixture makes real contact and ragdolls a separate live walker", falling_actor.has("ragdoll"))

	if not await _mount(car, driver, course + Vector3(-3.0, 0.0, 0.0)):
		_check("E mounts sedan for contact with traffic", false)
		tree.quit(1)
		return
	var npc_traffic := preload("res://ff27/scripts/rochester/rochester_road_traffic.gd").new()
	map.add_child(npc_traffic)
	npc_traffic._build_contacts()
	var npc_transform := Transform3D(Basis.IDENTITY, course + Vector3(-3.0, 0.035, -8.0))
	npc_traffic._actors.append({"id": 802, "heading": Vector3.FORWARD, "speed": 0.0})
	npc_traffic._sync_contacts({802: {"transform": npc_traffic.global_transform.affine_inverse() * npc_transform, "distance": 24.0}})
	for tick in 3:
		await tree.physics_frame
	_drive(car, 13.0)
	var traffic_body: RigidBody3D
	for tick in 60:
		await tree.physics_frame
		traffic_body = npc_traffic._crash_bodies.get(802)
		if is_instance_valid(traffic_body):
			break
	_check("player sedan really hits the pooled NPC car without deleting its identity",
		is_instance_valid(traffic_body) and traffic_body.linear_velocity.z < -2.0
		and int(npc_traffic._actors[0].id) == 802)
	car.release_driver(true)
	npc_traffic.queue_free()
	await tree.physics_frame

	if not await _mount(bike, driver, course + Vector3(4.0, 0.0, 0.0)):
		_check("E from actual controls mounts motorcycle", false)
		tree.quit(1)
		return
	var side_wall := StaticBody3D.new()
	var wall_shape := CollisionShape3D.new()
	var wall := BoxShape3D.new()
	wall.size = Vector3(2.5, 2.0, 0.4)
	wall_shape.shape = wall
	side_wall.add_child(wall_shape)
	map.add_child(side_wall)
	side_wall.global_position = course + Vector3(4.0, 1.0, -7.5)
	var rebound := 0.0
	_drive(bike, 16.0)
	for tick in 80:
		await tree.physics_frame
		rebound = maxf(rebound, float(bike.rochester_chassis_velocity().z))
		if driver.has_node("RochesterImpactRecovery") and rebound > 0.25:
			break
	_check("the same selected player ragdolls after strong bike impact and bike visibly rebounds",
		driver.has_node("RochesterImpactRecovery") and bike.driver == null and rebound > 0.25)
	for tick in 330:
		if not driver.has_node("RochesterImpactRecovery"):
			break
		await tree.physics_frame
	_check("bike ejection returns to normal on-foot controls, capsule, and player camera",
		not driver.has_node("RochesterImpactRecovery") and bike.driver == null and map._occupied == null
		and driver.is_input_enabled() and driver.collision_layer != 0
		and get_viewport().get_camera_3d() != bike._camera)
	tree.quit(0 if _fail == 0 else 1)


func _mount(ride: CharacterBody3D, driver: CharacterBody3D, at: Vector3) -> bool:
	ride.reset_developer_motion()
	ride.global_position = at + Vector3(0.0, 0.21, 0.0)
	ride.rotation = Vector3.ZERO
	for tick in 6:
		await get_tree().physics_frame
	driver.global_position = ride.to_global(Vector3(-1.15, 0.77, 0.20))
	for tick in 5:
		await get_tree().physics_frame
	await _action("interact")
	for tick in 150:
		if ride.driver == driver and not ride.is_access_transition():
			return true
		await get_tree().physics_frame
	return false


func _drive(ride: CharacterBody3D, metres_per_second: float) -> void:
	ride._forward_speed = metres_per_second
	ride._motion = Vector3.FORWARD * metres_per_second


func _create_walker(map: Node3D, destination: Vector3) -> Dictionary:
	var script := load("res://ff27/scripts/rochester/rochester_ambient_pedestrians.gd") as Script
	var walkers = script.new()
	map.add_child(walkers)
	walkers.configure(null)
	var placement := PackedVector3Array([destination-Vector3.RIGHT*5.0, destination+Vector3.RIGHT*5.0])
	walkers.register_walks(self, [placement])
	walkers.tick(1.0/60.0, destination)
	for tick in 4:
		await get_tree().physics_frame
	if walkers._actors.is_empty():
		return {}
	var actor: Dictionary = walkers._actors.values()[0]
	# Allow the real animated body to find the isolated location, then
	# hold its path clock still to reproducibly compare the contact result.
	actor.node.global_position = destination
	for tick in 3:
		await get_tree().physics_frame
	return actor


func _make_breakaway(map: Node3D, at: Vector3) -> StaticBody3D:
	var script := load("res://ff27/scripts/roads/rochester_breakaway_props.gd") as Script
	var prop = script.new()
	var stem := CollisionShape3D.new()
	var shaft := BoxShape3D.new()
	shaft.size = Vector3(0.22, 3.8, 0.22)
	stem.shape = shaft
	stem.position.y = 1.90
	prop.add_child(stem)
	map.add_child(prop)
	prop.global_position = at
	var entry: Dictionary = prop.own_fixture(stem, Transform3D.IDENTITY, {}, "isolated-traffic-mast", &"signal")
	prop.add_fall_box(entry, Vector3(0.90, 0.32, 0.28), Transform3D(Basis.IDENTITY, Vector3(0.0, 3.74, 0.0)))
	return prop
