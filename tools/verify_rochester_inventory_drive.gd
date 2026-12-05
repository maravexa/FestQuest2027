## Hold the normal sedan throttle/steering across both physical levels at
## North Street / Inner Loop. The camera and character are not moved during a run.
extends "res://tools/verify_festquest_rochester.gd"
var attempts:=[["North Street",Vector2(854.55,-960.15),Vector2(901.5,-1062.6)],
	["I-490",Vector2(944.68,-1021.83),Vector2(838.6,-1009.9)],
	# Western approach formerly had ~25% collision grade; keep authentic
	# route tier for entry so the car tests the upper lane, not the ramp below.
	["I-490",Vector2(-583.32,-378.36),Vector2(-607.72,-321.54),.82,Vector2(-599.7,-347.7)]]
func _exercise()->void:
	var tree:=get_tree();tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn");await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld");await tree.scene_changed
	_press(tree.current_scene,"Start Game");await tree.scene_changed
	var shell:=tree.current_scene;var router:=shell.get_node("MapRouter") as MapRouter
	var deadline:=Time.get_ticks_msec()+70000
	while router.current_map_id!=&"fq_rochester" or router._transitioning or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec()>deadline:tree.quit(1);return
		await tree.process_frame
	var m:Node3D=MapContext.instance.active_map;var player:=MapContext.instance.player
	var ride:=m.get_node("Sedan") as CharacterBody3D
	var level_heights:Array=[]
	for spec:Array in attempts:
		var route:String=spec[0];var start:Vector2=spec[1];var end:Vector2=spec[2]
		var heading:=start.direction_to(end);var run:=start.distance_to(end)
		var top:float=m._deck_height(start,float(spec[3]) if spec.size()>3 else 0.,route);ride.reset_developer_motion()
		player.global_position=Vector3(start.x,top+1,start.y)
		player.set_physics_process(false)
		var cell:Vector2i=m._tile_for(start);deadline=Time.get_ticks_msec()+30000
		while (not m.ready_for_motion(player.global_position) or not m._loaded.has(cell)) and Time.get_ticks_msec()<deadline:
			await tree.process_frame
		for i in 5:await tree.physics_frame
		ride.global_position=Vector3(start.x,top+.4,start.y);ride.rotation.y=atan2(-heading.x,-heading.y)
		player.global_position=ride.global_position+Vector3(2,1.3,0)
		if not ride.try_enter(player):_check("mount for "+route,false);continue
		m._occupied=ride
		for i in 22:await tree.physics_frame
		var min_cross:=INF;var cross_y:=0.;var crossing:Vector2=spec[4] if spec.size()>4 else Vector2(880.92,-1017.69)
		var good:=0;var n:=0;var deviation:=0.;var travel:=0.;var greatest:=0.;var crest:=false
		Input.action_press("move_forward",.66)
		while n<900 and travel<run-4:
			var xy:=Vector2(ride.global_position.x,ride.global_position.z)
			var gap:=xy.distance_to(crossing)
			if gap<min_cross:min_cross=gap;cross_y=ride.global_position.y
			var nearest:=start+heading*clampf((xy-start).dot(heading),0,run)
			var target:=nearest+heading*6
			var facing:=Vector2(-ride.global_basis.z.x,-ride.global_basis.z.z)
			var ang:=facing.angle_to(xy.direction_to(target))
			Input.action_release("move_left");Input.action_release("move_right")
			Input.action_press("move_right" if ang>0 else "move_left",clampf(absf(ang),0,1))
			await tree.physics_frame;n+=1;travel=(Vector2(ride.global_position.x,ride.global_position.z)-start).dot(heading)
			good+=int(ride.is_on_floor());deviation=maxf(deviation,xy.distance_to(nearest));greatest=maxf(greatest,ride.speed_kmh())
			crest=crest or ride._crest_airborne
			if deviation>10:break
		Input.action_release("move_forward");Input.action_release("move_right");Input.action_release("move_left")
		level_heights.append(cross_y)
		print("BRIDGE_TIER road=",route," actual_vehicle_y=",cross_y," nearest_crossing_xz_m=",min_cross)
		print("BRIDGE_DRIVE ",route," metres=",travel," used_frames=",n," on_floor=",good," max_lateral_m=",deviation," max_kph=",greatest," launched=",crest)
		_check("physical drive "+route,travel>=run-4 and good>=.93*n and not crest)
		ride.release_driver(false);m._occupied=null
	_check("physical car on distinct upper and lower collision decks",level_heights.size()==attempts.size() and level_heights[0]-level_heights[1]>4.0)
	tree.quit(0 if _fail==0 else 1)
