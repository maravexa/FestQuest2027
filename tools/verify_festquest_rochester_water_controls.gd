## Drive both production vehicles down a physical bank into still water.
extends "res://tools/verify_festquest_rochester_ride_contacts.gd"

class BenchBank extends Node3D:
	var world: Node3D
	var edge: float

	func ready_for_motion(at: Vector3) -> bool:
		return world.ready_for_motion(at)

	func elevation_at(x: float, z: float) -> float:
		return world.elevation_at(x,z)

	var base_y:float
	func water_still_level_at(_x:float,z:float)->float:
		return base_y if z < edge else WaterSurface.NO_WATER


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
	synthetic_bank.edge = p.z-8.0
	synthetic_bank.base_y=p.y
	map.add_child(synthetic_bank)
	var floor := _make_surface(map,p,[Vector2(-48,0),Vector2(8,0),Vector2(37,-7.25),Vector2(185,-7.25)])
	for ride_name in ["Sedan","Motorcycle"]:
		var ride := map.get_node(ride_name) as CharacterBody3D
		for initial_speed:float in [6.0,24.0]:
			await _one_ride(ride,player,map,synthetic_bank,p,initial_speed)
		await _check_intake(ride,player,map,synthetic_bank,p)
	floor.queue_free()
	tree.quit(0 if _fail==0 else 1)


func _one_ride(ride:CharacterBody3D, player:CharacterBody3D, map:Node3D, bank:BenchBank, at:Vector3, initial_speed:float)->void:
	var parked:=ride.global_transform
	await _stage(ride,player,at+Vector3.UP*0.20)
	ride.world_map=bank
	if not ride.try_enter(player):
		_check(str(ride.name)+" mounts on bank fixture",false)
		return
	map._occupied=ride
	ride._motion=Vector3.FORWARD*initial_speed
	ride._forward_speed=initial_speed
	ride.velocity=ride._motion
	Input.action_press("move_forward")
	var entering:=0.0
	var after:=0.0
	var entry_z:=0.0
	var max_tick_loss:=0.0
	var previous_speed:=initial_speed
	var latched:=false
	for tick in 550:
		await get_tree().physics_frame
		var speed:float=ride._motion.length()
		if not latched and ride.engine_submerged():
			latched=true
			entering=speed
			entry_z=ride.global_position.z
		if latched:
			max_tick_loss=maxf(max_tick_loss,previous_speed-speed)
			if speed<0.24:
				after=speed
				break
		previous_speed=speed
	Input.action_release("move_forward")
	var coast:=entry_z-ride.global_position.z
	_check("%s %.0f m/s approach: wet intake coasts %.2fm (%.2f→%.2f m/s); max single-tick loss %.3f" %
		[ride.name,initial_speed,coast,entering,after,max_tick_loss],latched and ride.engine_submerged()
		and coast>1.0 and entering>2.2 and ride._motion.length()<0.24 and max_tick_loss<entering*0.17)
	var still:=ride.global_position
	Input.action_press("move_backward")
	for tick in 55:
		await get_tree().physics_frame
	Input.action_release("move_backward")
	_check("%s cannot start in reverse underwater (%.3fm)"%[ride.name,ride.global_position.distance_to(still)],
		ride.global_position.distance_to(still)<0.42 and ride.engine_submerged())
	ride.release_driver(false)
	map._occupied=null
	ride.world_map=map
	ride.global_transform=parked

func _check_intake(ride:CharacterBody3D,player:CharacterBody3D,map:Node3D,bank:BenchBank,at:Vector3)->void:
	var parked:=ride.global_transform
	var old_edge:=bank.edge
	var old_level:=bank.base_y
	await _stage(ride,player,at+Vector3.UP*0.20)
	ride.world_map=bank
	bank.edge=at.z+10.0
	if not ride.try_enter(player):
		_check(str(ride.name)+" mounts for intake test",false)
		return
	map._occupied=ride
	var intake:float=ride.BIKE_INTAKE_M if ride.motorcycle else ride.SEDAN_INTAKE_M
	var states:Array[bool]=[]
	for offset:float in [-0.04,0.04,-0.04,-0.18]:
		bank.base_y=ride.global_position.y-0.18+intake+offset
		for _i in 3:
			await get_tree().physics_frame
		states.append(bool(ride.engine_submerged()))
	_check("%s intake stays stalled across small changes, regains power below dry threshold: %s"%[ride.name,str(states)],
		states==[false,true,true,false])
	bank.edge=old_edge
	bank.base_y=old_level
	ride.release_driver(false)
	ride.world_map=map
	map._occupied=null
	ride.global_transform=parked
