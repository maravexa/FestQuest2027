extends RefCounted

## Use the same fixed-input physics as play without asking a generic coarse
## waypoint driver to chase a missed point at the outside edge of the bend.
static func run(tree:SceneTree,map:Node3D,player:CharacterBody3D,
		car:CharacterBody3D,path:Array,label:String)->Dictionary:
	var begin:Vector2=path[0]
	var nose:Vector2=begin.direction_to(path[1])
	var cumulative:Array[float]=[0.0]
	for i:int in range(1,path.size()):
		cumulative.append(cumulative[-1]+Vector2(path[i-1]).distance_to(path[i]))
	car.release_driver(false)
	player.set_physics_process(false) # QA avatar only: no fall while streaming a test placement
	car.global_position=Vector3(begin.x,map._deck_height(begin,0.0,label)+.52,begin.y)
	car.rotation.y=atan2(-nose.x,-nose.y)
	player.global_position=car.global_position+Vector3.UP*1.45
	for i:int in 420:
		await tree.physics_frame
		if i>=16 and map.ready_for_motion(car.global_position):
			break
	player.global_position=car.global_position+Vector3.UP*1.45
	if not car.try_enter(player):
		var failure:={"passed":false,"reason":"driver could not mount on the connector",
			"player_enabled":player.is_input_enabled(),"settling":car._settling_unoccupied,
			"position":str(car.global_position),"distance":car.global_position.distance_to(player.global_position)}
		print("FQ_CURVE_DRIVER_SETUP ",JSON.stringify(failure))
		return failure
	map._occupied=car
	var last_i:=0
	var progress:=0.0
	var off_path:=0.0
	var grounded:=0
	var unloaded:=0
	var ticks:=0
	var last_good:=0
	var last_progress:=0.0
	var test_hz:=Engine.physics_ticks_per_second
	var stall_ticks:=ceili(8.2*test_hz)
	var route_ticks:=ceili((12.0+cumulative[-1]/5.5)*test_hz)
	while ticks-last_good<stall_ticks and ticks<route_ticks:
		var at:=Vector2(car.global_position.x,car.global_position.z)
		var nearest:=INF
		var selected:=last_i
		var found:=progress
		for i:int in range(maxi(0,last_i-1),mini(path.size()-1,last_i+15)):
			var a:Vector2=path[i]
			var b:Vector2=path[i+1]
			var pin:=Geometry2D.get_closest_point_to_segment(at,a,b)
			var distance:=at.distance_squared_to(pin)
			if distance<nearest:
				nearest=distance
				found=cumulative[i]+a.distance_to(pin)
				selected=i
		progress=maxf(progress,found)
		last_i=maxi(last_i,selected)
		if progress>last_progress+.25:
			last_progress=progress
			last_good=ticks
		off_path=maxf(off_path,sqrt(nearest))
		if progress>=cumulative[-1]-2.1:
			break
		var measured:=Vector2(car.get_real_velocity().x,car.get_real_velocity().z).length()
		var goal_station:=minf(cumulative[-1],progress+clampf(measured*.75,5.0,9.5))
		var next:=last_i+1
		while next<cumulative.size()-1 and cumulative[next]<goal_station:
			next+=1
		var a:Vector2=path[next-1]
		var b:Vector2=path[next]
		var target:=a.lerp(b,clampf((goal_station-cumulative[next-1])/(cumulative[next]-cumulative[next-1]),0.0,1.0))
		var heading:=Vector2(-car.global_basis.z.x,-car.global_basis.z.z)
		var turn:=clampf(heading.angle_to(at.direction_to(target))*5.2,-1.0,1.0)
		Input.action_release("move_left")
		Input.action_release("move_right")
		Input.action_press("move_right" if turn>0.0 else "move_left",absf(turn))
		Input.action_press("move_forward",.44 if measured<7.2 else (.17 if measured<9.3 else .08))
		grounded+=int(car.is_on_floor())
		unloaded+=int(not map.ready_for_motion(car.global_position))
		await tree.physics_frame
		ticks+=1
	for action:StringName in [&"move_left",&"move_right",&"move_forward"]:
		Input.action_release(action)
	var contacts:Array[Dictionary]=[]
	for i:int in car.get_slide_collision_count():
		var collision:=car.get_slide_collision(i)
		contacts.append({"name":str(collision.get_collider()),"normal":str(collision.get_normal()),
			"point":str(collision.get_position()),"travel":str(collision.get_travel()),"remainder":str(collision.get_remainder())})
	print("FQ_I490_DRIVER ",JSON.stringify({"route":label,"vehicle":str(car.name),"progress_m":progress,"test_span_m":cumulative[-1],"grounded":grounded,"ticks":ticks,
		"unloaded":unloaded,"lateral_error_m":off_path,"at":str(car.global_position),"contacts":contacts,
		"real_velocity":str(car.get_real_velocity()),"motion":str(car._motion),"power_request":car._forward_speed,
		"wetness":car._intake_wet,"suspended":car._suspended_input,"impact":car._impact_recovery,"crest":car._crest_airborne}))
	var passed:=progress>=cumulative[-1]-2.1 and ticks>0 and grounded>=ticks*.95 and unloaded==0 and off_path<2.0
	car.release_driver(false)
	map._occupied=null
	return {"passed":passed,"distance_m":progress,"span_m":cumulative[-1],"max_deviation_m":off_path,"grounded":grounded,"ticks":ticks,"unloaded":unloaded}
