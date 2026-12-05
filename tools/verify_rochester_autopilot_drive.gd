extends "res://tools/verify_festquest_rochester.gd"

func _exercise() -> void:
	var tree:=get_tree()
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var shell:=tree.current_scene
	var router:MapRouter=shell.get_node("MapRouter")
	var deadline:=Time.get_ticks_msec()+80000
	while router._transitioning or router.current_map_id!=&"fq_rochester" or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec()>deadline:
			_check("menu reaches Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	var player:CharacterBody3D=MapContext.instance.player
	var sedan:CharacterBody3D=map.get_node("Sedan")
	if OS.get_cmdline_user_args().has("signal"):
		await _verify_real_signal(map,player,sedan)
		tree.quit(0 if _fail==0 else 1)
		return
	var north:=Vector2(-78.47,-256.0)
	var south:=Vector2(-54.61,-183.67)
	var dir:=north.direction_to(south)
	var origin:=north.lerp(south,0.27)+Vector2(-dir.y,dir.x)*1.6
	var dest:=north.lerp(south,0.81)
	var y:float=map._deck_height(origin,0.0,"South Fitzhugh Street")
	sedan.global_position=Vector3(origin.x,y+0.37,origin.y)
	sedan.rotation.y=atan2(-dir.x,-dir.y)
	player.global_position=sedan.global_position+Vector3(1.1,1.32,0.0)
	for i in 10: await tree.physics_frame
	_check("production traffic initialized lazily",is_instance_valid(map._street_traffic))
	_check("set GPS destination on Fitzhugh",map._navigation.set_waypoint(dest))
	_check("real seat binding",sedan.try_enter(player))
	map._occupied=sedan
	for i in 6: await tree.physics_frame
	await _action("rochester_autopilot")
	for i in 6: await tree.physics_frame
	_check("K engages waypoint autopilot",sedan._autopilot.active)
	var max_mph:=0
	var start:=sedan.global_position
	for i in 1650:
		await tree.physics_frame
		max_mph=maxi(max_mph,sedan.road_speed_mph())
		if not sedan._autopilot.active: break
	for i in 45: await tree.physics_frame
	var at:=Vector2(sedan.global_position.x,sedan.global_position.z)
	var results:Dictionary=sedan.autopilot_status()
	print("AUTOPILOT_REAL from=",start," end=",sedan.global_position," peak_mph=",max_mph," gap_m=",at.distance_to(dest)," final_mph=",sedan.road_speed_mph()," state=",results.text)
	var limit:int=map.player_autopilot_limit(Vector3(origin.x,y,origin.y))
	_check("no pedals: traverses at least 30m and stops by GPS point",sedan.global_position.distance_to(start)>30 and at.distance_to(dest)<4.5 and sedan.road_speed_mph()<=2)
	_check("measured travel stays under posted/default limit",limit>0 and max_mph>8 and max_mph<=limit)
	_check("route arrival clears engagement",not sedan._autopilot.active and sedan._autopilot.status.contains("arrived"))
	map._navigation.set_waypoint(north.lerp(south,0.96))
	await _action("rochester_autopilot")
	for i in 6: await tree.physics_frame
	if sedan._autopilot.active:
		Input.action_press("move_forward")
		for i in 6: await tree.physics_frame
		Input.action_release("move_forward")
		_check("driver pedal overrides autopilot",not sedan._autopilot.active)
	else:
		_check("engages to test driver pedal override",false)
	tree.quit(0 if _fail==0 else 1)

func _verify_real_signal(map:Node3D, player:CharacterBody3D, sedan:CharacterBody3D) -> void:
	var tree:=get_tree()
	var control:Node=map._west_main_signals
	var arm_id:=&"437631723"
	if not is_instance_valid(control) or not control.approaches.has(str(arm_id)):
		_check("west main signal fixture has a verified south approach",false)
		return
	var arm:Dictionary=control.approaches[str(arm_id)]
	var stop:Vector3=(arm.stop_from+arm.stop_to)*0.5
	var approach:Vector2=arm.direction
	var goal:=Vector2(-126,-361)
	var origin:=Vector2(stop.x,stop.z)+approach*38.0
	var y:float=map._deck_height(origin,0,"South Fitzhugh Street")
	sedan.global_position=Vector3(origin.x,y+0.36,origin.y)
	sedan.rotation.y=atan2(approach.x,approach.y)
	player.global_position=sedan.global_position+Vector3(1.1,1.32,0.0)
	for i in 16: await tree.physics_frame
	control.set_process(false)
	for i in 8:
		var phase:Dictionary=control.movement_at(arm_id)
		if phase.get("lamp")=="red": break
		control.advance(float(phase.phase_remaining_s)+0.03)
	_check("verified West Main approach starts red",control.movement_at(arm_id).get("lamp")=="red")
	_check("map can target the far side of the junction",map._navigation.set_waypoint(goal))
	_check("seat binding for signal test",sedan.try_enter(player))
	map._occupied=sedan
	await _action("rochester_autopilot")
	for i in 8: await tree.physics_frame
	_check("autopilot engages across verified West Main signal",sedan._autopilot.active)
	var brake_dist:=INF
	var several_stopped:=0
	for i in 1200:
		await tree.physics_frame
		var delta:=Vector2(sedan.global_position.x-stop.x,sedan.global_position.z-stop.z)
		var distance:=delta.dot(approach)
		if distance>0.2 and distance<9.0 and sedan.road_speed_mph()<=1:
			several_stopped+=1
			brake_dist=distance
			if several_stopped>=21: break
	_check("holds on its approach at a real red stop bar",several_stopped>=21)
	for i in 8:
		var phase:Dictionary=control.movement_at(arm_id)
		if phase.get("lamp")=="green": break
		control.advance(float(phase.phase_remaining_s)+0.03)
	var passed:=false
	for i in 1200:
		await tree.physics_frame
		var delta:=Vector2(sedan.global_position.x-stop.x,sedan.global_position.z-stop.z)
		if delta.dot(approach)<-12 and sedan.road_speed_mph()>5:
			passed=true
			break
	print("AUTOPILOT_SIGNAL brake_gap=",brake_dist," green_crossed=",passed)
	_check("green resumes driving through the junction",passed)
