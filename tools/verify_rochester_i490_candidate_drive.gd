## Exercise shipped ride physics over exact tile collision, in a sandbox map.
## Deliberately does not claim legacy seam, terrain, or public launch readiness.
extends "res://tools/verify_rochester_vehicle_crashes.gd"

const Guidance := preload("res://ff27/scripts/rochester/rochester_vehicle_autopilot.gd")

func _run()->void:
	var args:=OS.get_cmdline_user_args()
	if args.size() not in [2,3] or (args.size()==3 and args[2] not in ["--game-guidance","--proportional-diagnostic"]):
		get_tree().quit(2)
		return
	var deck:Variant=JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var consumers:Variant=JSON.parse_string(FileAccess.get_file_as_string(args[1]))
	if not deck is Dictionary or not consumers is Dictionary or deck.get("default_authority")!=false \
			or consumers.get("default_authority")!=false \
			or FileAccess.get_sha256(args[0])!=consumers.get("inputs",{}).get("pavement_sha256",""):
		get_tree().quit(2)
		return
	var origin:=_v(deck.xyz[0][3])
	for tile:String in deck.tiles:
		var faces:=PackedVector3Array()
		for record:Array in deck.tiles[tile]:
			for raw:Array in record[2]:
				faces.append(_v(raw)-origin)
		var shape:=ConcavePolygonShape3D.new()
		shape.set_faces(faces)
		var body:=StaticBody3D.new()
		body.name="CandidateTile_"+tile.replace(",","_")
		body.add_to_group(Vehicle.RideSurface.ROAD)
		var collision:=CollisionShape3D.new()
		collision.shape=shape
		body.add_child(collision)
		add_child(body)
	var game_guidance:=not args.has("--proportional-diagnostic")
	var results:Array=[]
	for scenario:Array in [[false,"through-0",140.],[true,"through-1",140.],[false,"right-aux",93.]]:
		var path:Array=[]
		var stations:=PackedFloat32Array()
		for sample:Dictionary in consumers.lane_geometry[scenario[1]].samples:
			if float(sample.station_m)>=-88. and float(sample.station_m)<=float(scenario[2]):
				path.append(_v(sample.center_xyz)-origin)
				stations.append(sample.station_m)
		var report:Dictionary=await _drive(path,stations,bool(scenario[0]),str(scenario[1]),origin,game_guidance)
		results.append(report)
		_check("candidate drive "+str(scenario[1]),report.passed)
	print("FQ_I490_CANDIDATE_DRIVE ",JSON.stringify({"default_authority":false,"game_guidance":game_guidance,"trips":results,"failures":_fails}))
	get_tree().quit(0 if _fails==0 else 1)

func _drive(path:Array,stations:PackedFloat32Array,bike:bool,lane:String,origin:Vector3,game_guidance:bool)->Dictionary:
	var ride:=_ride(bike)
	var a:Vector3=path[0]
	var b:Vector3=path[3]
	var hd:=Vector2(b.x-a.x,b.z-a.z).normalized()
	ride.rotation.y=atan2(-hd.x,-hd.y)
	var actor:=_seat(ride,a+Vector3.UP*.45)
	await _hold(16)
	var seed:=16.0
	ride._forward_speed=seed
	ride._motion=Vector3(hd.x,0.,hd.y)*seed
	var nav:=Guidance.new()
	if game_guidance:
		var route:=PackedVector2Array()
		var heights:=PackedFloat32Array()
		for pp:Vector3 in path:
			route.append(Vector2(pp.x,pp.z))
			heights.append(pp.y)
		if not nav.begin({"status":"ok","points":route,"heights":heights},ride.global_position,-ride.global_basis.z):
			return {"passed":false,"lane":lane,"reason":"game guidance did not accept compiled lane"}
	var index:=1
	var frames:=0
	var grounded:=0
	var peak:=0.0
	var max_error:=0.0
	var max_error_station:=0.0
	var max_error_world:=Vector3.ZERO
	var expected_tiles:Dictionary={}
	for at:Vector3 in path:
		var w:=at+origin
		expected_tiles[Vector2i(floori(w.x/256.),floori(w.z/256.))]=true
	var max_gap:=0.0
	var contact_tiles:={}
	while index<path.size()-1 and frames<1900 and ride.driver==actor:
		var place:=ride.global_position
		var p:=Vector2(place.x,place.z)
		var last:Vector3=path[index-1]
		var prev:=Vector2(last.x,last.z)
		var q3:Vector3=path[index]
		var q:=Vector2(q3.x,q3.z)
		if (p-prev).dot(q-prev)>=(q-prev).length_squared() or p.distance_to(q)<.40:
			index+=1
			continue
		var speed:float=ride.speed_kmh()/3.6
		var carrots:=index
		var length:=5.0+speed*.22
		while carrots<path.size()-1:
			var next:Vector3=path[carrots+1]
			if p.distance_to(Vector2(next.x,next.z))>length:
				break
			carrots+=1
		var target:Vector3=path[carrots]
		var heading:=Vector2(-ride.global_basis.z.x,-ride.global_basis.z.z)
		var angle:=heading.angle_to(p.direction_to(Vector2(target.x,target.z)))
		var steer:=clampf(angle*1.65,-1.0,1.0)
		var target_speed:=22.0
		if game_guidance:
			var command:=nav.command(place,-ride.global_basis.z,speed,49,Callable())
			steer=float(command.get("steer",0.0))
			target_speed=float(command.get("target_speed_mps",0.0))
		Input.action_release("move_left")
		Input.action_release("move_right")
		Input.action_press("move_right" if steer>0.0 else "move_left",absf(steer))
		Input.action_press("move_forward",target_speed/ride.top_speed)
		var road:=get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(place+Vector3.UP,place-Vector3.UP*3.0,1,[ride.get_rid(),actor.get_rid()]))
		if not road.is_empty():
			contact_tiles[str(road.collider.name)]=true
			max_gap=maxf(max_gap,place.y-road.position.y)
		peak=maxf(peak,speed)
		var error:=p.distance_to(Geometry2D.get_closest_point_to_segment(p,prev,q))
		if error>max_error:
			max_error=error
			max_error_station=stations[index]
			max_error_world=place+origin
		grounded+=int(ride.is_on_floor())
		if max_error>2.5 or place.y< -4. or (game_guidance and not nav.active):
			break
		frames+=1
		await get_tree().physics_frame
	for action:String in ["move_left","move_right","move_forward"]:
		Input.action_release(action)
	var finished:bool=index>=path.size()-1 or (game_guidance and ride.global_position.distance_to(path[-1])<2.65)
	var stop:=ride.global_position+origin
	_retire_driver(ride,actor)
	ride.queue_free()
	await _hold(2)
	return {"lane":lane,"vehicle":"bike" if bike else "sedan","waypoints":path.size(),
		"finished":finished,"max_lateral_error_m":max_error,"max_above_surface_m":max_gap,
		"expected_tile_count":expected_tiles.size(),"max_error_station_m":max_error_station,
		"max_error_world":[max_error_world.x,max_error_world.y,max_error_world.z],
		"peak_mps":peak,"frames":frames,"grounded_frames":grounded,"tile_contacts":contact_tiles.keys(),
		"end_world":[stop.x,stop.y,stop.z],
		"passed":finished and grounded>frames*.94 and max_error<.95 and contact_tiles.size()>=expected_tiles.size()}

func _v(raw:Array)->Vector3:
	return Vector3(raw[0],raw[1],raw[2])
