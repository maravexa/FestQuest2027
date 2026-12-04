## Isolate throttle/retreat behavior using the production mounted controller
## and a strict water policy with the same first-step depth resolution.
extends "res://tools/verify_festquest_rochester_ride_contacts.gd"

class BenchBank extends Node3D:
	var world: Node3D
	var edge: float

	func ready_for_motion(at: Vector3) -> bool:
		return world.ready_for_motion(at)

	func elevation_at(x: float, z: float) -> float:
		return world.elevation_at(x,z)

	func vehicle_path_dry(from: Vector3, to: Vector3) -> bool:
		var old_depth := maxf(0.0,(edge-from.z)*0.24)
		var new_depth := maxf(0.0,(edge-to.z)*0.24)
		return new_depth<=0.33 or (old_depth>0.33 and new_depth<old_depth-0.004)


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
		if Time.get_ticks_msec()-boot>85_000:
			_check("normal production entry reached Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map := MapContext.instance.active_map
	var player := MapContext.instance.player
	var p := Vector3(-600,map.elevation_at(-600,-520)+42.0,-520)
	var synthetic_bank := BenchBank.new()
	synthetic_bank.world = map
	synthetic_bank.edge = p.z-18.0
	map.add_child(synthetic_bank)
	var floor := _make_surface(map,p,[Vector2(-16,0),Vector2(120,0)])
	for ride_name in ["Sedan","Motorcycle"]:
		var ride := map.get_node(ride_name) as CharacterBody3D
		await _one_ride(ride,player,map,synthetic_bank,p)
	floor.queue_free()
	tree.quit(0 if _fail==0 else 1)


func _one_ride(ride: CharacterBody3D, player: CharacterBody3D, map: Node3D, bank: BenchBank, at: Vector3) -> void:
	var parked := ride.global_transform
	await _stage(ride,player,at+Vector3.UP*0.20)
	ride.world_map = bank
	if not ride.try_enter(player):
		_check(str(ride.name)+" mounts in bank fixture",false)
		ride.world_map = map
		ride.global_transform = parked
		return
	map._occupied = ride
	Input.action_press("move_forward")
	var furthest := INF
	var launched := false
	for tick in 315:
		await get_tree().physics_frame
		furthest = minf(furthest,ride.global_position.z)
		launched = launched or ride._crest_airborne
	Input.action_release("move_forward")
	var edge_at := ride.global_position
	var remaining := edge_at.z-bank.edge
	var depth := maxf(0.0,(bank.edge-furthest)*0.24)
	_check("%s actual forward input halts at the shallow edge, no jump (%.2fm to bank, %.3fm max depth, %.3fm/s)" %
		[ride.name,remaining,depth,absf(ride.velocity.z)],
		remaining<=0.65 and depth<=0.331 and ride.is_on_floor() and not launched and absf(ride.velocity.z)<0.10)

	# Stage just into the wet band without horizontal energy, then try both
	# directions through normal commands. At 60 Hz the first reverse step
	# won't meet the 4 mm depth epsilon without the bounded look-ahead.
	ride.reset_developer_motion()
	ride.global_position = Vector3(at.x,at.y+0.19,bank.edge-2.20)
	for tick in 55:
		await get_tree().physics_frame
	var deep := ride.global_position
	Input.action_press("move_forward")
	for tick in 28:
		await get_tree().physics_frame
	Input.action_release("move_forward")
	var motion_deep: float = absf(ride.global_position.z-deep.z)
	Input.action_press("move_backward")
	for tick in 100:
		await get_tree().physics_frame
	Input.action_release("move_backward")
	var escape: float = ride.global_position.z-deep.z
	_check("%s blocked into deeper water but reverse builds from rest toward shore (%.2fm inward / %.2fm retreat)" %
		[ride.name,motion_deep,escape],motion_deep<0.05 and escape>1.02 and ride.is_on_floor()
		and bank.vehicle_path_dry(ride.global_position,ride.global_position))
	ride.release_driver(false)
	map._occupied = null
	ride.world_map = map
	ride.global_transform = parked
