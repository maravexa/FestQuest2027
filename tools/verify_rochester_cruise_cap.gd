## Production road match + real vehicle physics and keyboard input. Host the
## drive samples on a quiet disposable slab to isolate road/terrain bugs from
## compact, repeatable tests of propulsion, braking and the road validity API.
extends "res://tools/verify_festquest_vehicle_dev.gd"

class CruiseFloor extends Node3D:
	func elevation_at(_x: float,_z: float) -> float:
		return 500.0
	func ready_for_motion(_p: Vector3) -> bool:
		return true


func _exercise() -> void:
	var tree := get_tree()
	Engine.physics_ticks_per_second=60
	var started:=Time.get_ticks_msec()
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var shell := tree.current_scene
	var router := shell.get_node("MapRouter") as MapRouter
	while router.current_map_id!=&"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()-started>65000:
			_check("launch Rochester via the shipping menu",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	var fast := _actual_posted(map,Vector2(-67,114),0.0)
	var slow := _actual_posted(map,Vector2(217,201),1.0)
	var not_known: Dictionary=map._street_match(Vector3(5310.01,map._deck_height(Vector2(5310.01,1233.86),1.0,"I-490"),1233.86))
	_check("verified I-490 limits are distinct; different I-490 section is unknown",
		fast.get("posted_mph",0)==55 and slow.get("posted_mph",0)==40
		and not_known.get("on_road",false) and not_known.get("posted_mph",0)==0)
	var ground := CruiseFloor.new()
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size=Vector3(2200.0,2.0,2200.0)
	shape.shape=slab
	floor_body.add_child(shape)
	ground.add_child(floor_body)
	shell.add_child(ground)
	floor_body.global_position.y=499.0
	var player: CharacterBody3D=MapContext.instance.player
	var build := shell.get_node("BuildModeController") as BuildModeController
	map.set_process(false)
	DevTools.set_dev_tools_enabled(true)
	var slot:=0
	for kind: String in ["Sedan","Motorcycle"]:
		var ride: CharacterBody3D=map.get_node(kind)
		ride.world_map=ground
		ride.global_position=Vector3(slot*18.0,501,0)
		ride.rotation=Vector3.ZERO
		player.global_position=ride.global_position+Vector3(1.5,0,0)
		map._occupied=ride
		_check(kind+" mounts via the real driver entry",ride.try_enter(player))
		await _frames(24)
		await _key(KEY_J)
		_send_key(KEY_J,true,true)
		await _frames(3)
		_send_key(KEY_J,false)
		_check(kind+" J arms only while driving; repeat ignored on unknown road",
			ride.cruise_cap_status()=={"state":"waiting","mph":0})
		await _cruise_sample(ride,fast,20)
		_check(kind+" cruise at rest never opens throttle",ride.road_speed_mph()==0 and ride._forward_speed==0.0
			and ride.cruise_cap_status()=={"state":"active","mph":60})
		_seed_motion(ride,60.0/ride.MPH_PER_MPS-0.5)
		Input.action_press("move_forward")
		await _cruise_sample(ride,fast,62)
		_check(kind+" actual travel and throttle cap settle near posted+5 mph",
			ride.road_speed_mph() >= 59 and ride.road_speed_mph() <=60 and absf(ride._forward_speed*ride.MPH_PER_MPS-60.0)<0.02)
		ride.set_cruise_road_limit(true,int(slow.posted_mph))
		var old:float=ride._forward_speed
		await _frames(3)
		_check(kind+" lower limit updates immediately but deceleration does not snap",
			ride.cruise_cap_status()=={"state":"active","mph":45} and ride._forward_speed<old and ride._forward_speed>old-0.5)
		await _cruise_sample(ride,slow,145)
		_check(kind+" speed settles at lower 45 mph cap",ride.road_speed_mph() in [44,45])
		Input.action_release("move_forward")
		var brake_start: float = ride._forward_speed
		Input.action_press("move_backward")
		await _cruise_sample(ride,slow,18)
		Input.action_release("move_backward")
		var coast_over_same_time: float = ride.CRUISE_ROLL_OFF_MPS2*18.0/Engine.physics_ticks_per_second
		_check(kind+" ordinary braking overrides the cap and slows faster than its roll-off rate",
			ride._brake_lights_active and brake_start-ride._forward_speed > coast_over_same_time+0.25)

		await _key(KEY_B)
		Input.action_press("move_forward")
		_send_key(KEY_SHIFT,true)
		_seed_motion(ride,45.0/ride.MPH_PER_MPS-0.4)
		await _cruise_sample(ride,slow,35)
		_check(kind+" Dev Shift boost cannot override an active ground cap",
			build.active and ride._forward_speed * ride.MPH_PER_MPS <= 45.01)
		await _key(KEY_SPACE)
		_check(kind+" Dev flight explicitly suspends cruise without forgetting it",ride._dev_flying
			and ride.cruise_cap_status()=={"state":"airborne","mph":0})
		_send_key(KEY_SHIFT,false)
		Input.action_release("move_forward")
		await _key(KEY_B)
		ride.reset_developer_motion()
		ride.velocity=Vector3.ZERO
		await _cruise_sample(ride,slow,4)
		_check(kind+" ground recovers verified cap after flight",ride.cruise_cap_status().mph==45)
		ride.set_cruise_road_limit(false,55)
		_check(kind+" not on road never applies stale/nonmatching number",ride.cruise_cap_status().state=="waiting")
		ride.set_cruise_road_limit(true,0)
		_check(kind+" unknown/ambiguous lookup withdraws cap while keeping intent",ride.cruise_cap_status().state=="waiting")
		ride.set_cruise_road_limit(true,int(fast.posted_mph))
		ride.global_position.z-=15.0
		_check(kind+" old sample cannot follow a long displacement",ride.cruise_cap_status().state=="waiting")
		ride.set_cruise_road_limit(true,int(fast.posted_mph))
		KeybindManager.rebind(&"rochester_cruise_cap",KEY_END)
		await _key(KEY_J)
		_check(kind+" old physical key stops toggling after rebind",ride.cruise_cap_status().state=="active")
		await _key(KEY_END)
		_check(kind+" configured replacement key turns cruise off",ride.cruise_cap_status().state=="off")
		KeybindManager.reset_action(&"rochester_cruise_cap")
		ride.release_driver(false)
		slot+=1
	DevTools.set_dev_tools_enabled(false)
	tree.quit(int(_fail>0))


func _actual_posted(map:Node3D,xz:Vector2,grade:float)->Dictionary:
	return map._street_match(Vector3(xz.x,map._deck_height(xz,grade,"I-490"),xz.y))


func _cruise_sample(ride:CharacterBody3D,road:Dictionary,ticks:int)->void:
	for i in ticks:
		if i%8==0:
			ride.set_cruise_road_limit(bool(road.get("on_road",false)),int(road.get("posted_mph",0)))
		await get_tree().physics_frame


func _seed_motion(ride:CharacterBody3D,mps:float)->void:
	ride._forward_speed=mps
	ride._motion=-ride.global_basis.z*mps
