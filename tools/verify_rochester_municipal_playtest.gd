## Independent production acceptance. Discovered against live NYS Streets and
## confirmed inside the official city polygon, not inferred from the new bake.
extends "res://tools/verify_festquest_rochester.gd"

const POINTS := [
	["437630422","Campbell Street",Vector2(-2703.38,-594.08)],
	["442396439","Maple Street",Vector2(-2301.75,-340.71)],
	["437629284","Glide Street",Vector2(-3319.55,-1143.65)],
	["437624443","Dewey Avenue",Vector2(-2065.01,-3100.09)],
	["437627887","Parsells Avenue",Vector2(3294.11,-1330.50)],
	["437626420","Bay Street",Vector2(3375.22,-1941.63)],
	["437628554","Garson Avenue",Vector2(4488.34,-1038.99)],
	["437622418","Norton Street",Vector2(3816.29,-3785.96)]
]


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
	var router:=shell.get_node("MapRouter") as MapRouter
	var until:=Time.get_ticks_msec()+150000
	while router.current_map_id!=&"fq_rochester" or router._transitioning or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec()>until:
			_check("normal production menu starts the municipal map",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:=MapContext.instance.active_map
	var player:=MapContext.instance.player
	player.set_physics_process(false)
	var selected: Array[Dictionary]=[]
	for fixture: Array in POINTS:
		var point: Vector2=fixture[2]
		var pick:=_locate(map,fixture[0],point)
		_check("%s passes the official missing-segment control (%s)" % [fixture[1],fixture[0]],
			not pick.is_empty() and pick.d<0.12 and str(pick.row[7])==fixture[1])
		if not pick.is_empty():
			pick["fixture"]=fixture
			selected.append(pick)
	_check("GPS graph accepted the full production road pack",map._road_router._ready)
	for pick: Dictionary in selected:
		await _verify_local_road(map,player,pick)
	var atlas_until:=Time.get_ticks_msec()+24000
	while map._distant_roads_ribbons<=0 and Time.get_ticks_msec()<atlas_until:
		await tree.process_frame
	_check("far-only road art builds asynchronously from production street data",map._distant_roads_ribbons>34000)
	var sampled:=selected.size()
	if sampled==POINTS.size():
		_check_cross_city_route(map)
	if sampled==POINTS.size() and not OS.get_cmdline_user_args().has("only-probes"):
		await _drive_municipal_corridor(map,player,"Campbell Street",[
			Vector2(-2530.0,-589.42),Vector2(-2561.94,-589.89),Vector2(-2663.42,-592.65),
			Vector2(-2743.33,-595.51),Vector2(-2805.71,-596.93),Vector2(-2865.0,-599.56)])
		await _drive_municipal_corridor(map,player,"Parsells Avenue",[
			Vector2(3100.0,-1330.53),Vector2(3194.72,-1330.66),Vector2(3254.41,-1329.60),
			Vector2(3297.65,-1330.61),Vector2(3328.0,-1330.43),Vector2(3440.0,-1329.75)])
	print("FQ_MUNICIPAL checked=%d preserved_roads=%d fixture_failures=%d" % [sampled,
		map._road_router._segments.size(),_fail])
	tree.quit(0 if _fail==0 else 1)


func _locate(map: Node3D,id:String,point:Vector2) -> Dictionary:
	var choice:Dictionary={}
	var best:=INF
	var tile:Vector2i=map._tile_for(point)
	for x in range(-1,2):
		for z in range(-1,2):
			for row: Array in map._roads.get(map._key(tile+Vector2i(x,z)),[]):
				if str(row[9])!=id: continue
				var a:=Vector2(row[0],row[1])
				var b:=Vector2(row[2],row[3])
				var hit:=Geometry2D.get_closest_point_to_segment(point,a,b)
				var d:=hit.distance_to(point)
				if d<best:
					best=d
					choice={"row":row,"a":a,"b":b,"hit":hit,"d":d}
	return choice


func _verify_local_road(map:Node3D,player:CharacterBody3D,pick:Dictionary) -> void:
	var tree:=get_tree()
	var row:Array=pick.row
	var a:Vector2=pick.a
	var b:Vector2=pick.b
	var p:Vector2=pick.hit
	var row_len:=a.distance_to(b)
	if row_len<=0.01: return
	var heading:=a.direction_to(b)
	var before:=clampf(a.distance_to(p)/row_len,0,1)
	var center_h:float=map._deck_height(p,lerpf(float(row[4]),float(row[5]),before),str(row[7]))
	player.global_position=Vector3(p.x,center_h+2.5,p.y)
	player.reset_physics_interpolation()
	var until:=Time.get_ticks_msec()+22000
	while not map.ready_for_motion(player.global_position) and Time.get_ticks_msec()<until:
		await tree.physics_frame
	await tree.physics_frame
	var excludes:Array[RID]=[player.get_rid()]
	if is_instance_valid(map._street_traffic):
		for body:AnimatableBody3D in map._street_traffic._contact:
			excludes.append(body.get_rid())
	var hit_count:=0
	var worst:=0.0
	var across:=Vector2(-heading.y,heading.x)
	for ds:float in [-3.0,0.0,3.0]:
		var station:=clampf(before+ds/row_len,0.08,0.92)
		var c:=a.lerp(b,station)
		var h:float=map._deck_height(c,lerpf(float(row[4]),float(row[5]),station),str(row[7]))
		for shift:float in [-0.95,0.0,0.95]:
			var q:=c+across*shift
			var args:=PhysicsRayQueryParameters3D.create(Vector3(q.x,h+2.0,q.y),Vector3(q.x,h-1.6,q.y),1,excludes)
			var floor:Dictionary=map.get_world_3d().direct_space_state.intersect_ray(args)
			if floor.is_empty() or not floor.collider.is_in_group("rochester_road_surface"):
				continue
			hit_count+=1
			worst=maxf(worst,absf(floor.position.y-h))
	_check("%s has continuous actual road collision (%d/9, residual %.3f m)" % [row[7],hit_count,worst],
		hit_count==9 and worst<=0.40)
	var matches:=0
	var wrong:=0
	for arc_id:int in map._road_router.traffic_arcs_near(p,0,38.0):
		var arc:Dictionary=map._road_router.traffic_arc(arc_id)
		if arc.get("source_id","")!=str(row[9]):
			continue
		var axis:Vector2=arc.heading
		if str(row[8])=="FT" and axis.dot(heading)<0.0:
			wrong+=1
		matches+=1
	_check("%s is routable by the ordinary road graph" % row[7],matches>0 and wrong==0)

## Actual hand-like steering and throttle with the production vehicle and
## collision. Other suites separately cover actor contacts and red signals;
## this fixture disables only traffic contacts to isolate new pavement.
func _drive_municipal_corridor(map:Node3D,player:CharacterBody3D,street:String,points:Array[Vector2])->void:
	var ride:=map.get_node_or_null("Sedan") as CharacterBody3D
	if not is_instance_valid(ride):
		_check("drive "+street+" has a real vehicle",false)
		return
	map._street_traffic.set_vehicle_contacts_enabled(false)
	var tree:=get_tree()
	var start:=points[0]
	var forward:=start.direction_to(points[1])
	var at:=start+Vector2(-forward.y,forward.x)*1.5
	var y:float=map._deck_height(start,0,street)
	ride.global_position=Vector3(at.x,y+0.52,at.y)
	ride.rotation.y=atan2(-forward.x,-forward.y)
	ride.reset_physics_interpolation()
	player.global_position=ride.global_position+Vector3(2,1.15,0)
	player.reset_physics_interpolation()
	var until:=Time.get_ticks_msec()+22000
	while not map.ready_for_motion(ride.global_position) and Time.get_ticks_msec()<until:
		await tree.physics_frame
	for warm in 4:
		await tree.physics_frame
	if not ride.try_enter(player):
		_check("stock sedan accepts drive on "+street,false)
		return
	map._occupied=ride
	var leg:=1
	var frames:=0
	var grounded:=0
	var error:=0.0
	var interruptions:=0
	var tiles:Dictionary={}
	while leg<points.size() and frames<2350:
		var p:=Vector2(ride.global_position.x,ride.global_position.z)
		var run:=points[leg]-points[leg-1]
		var axis:=run.normalized()
		var offset:=Vector2(-axis.y,axis.x)*1.55
		var a:=points[leg-1]+offset
		var b:=points[leg]+offset
		if (p-a).dot(run)>=run.length_squared() or p.distance_to(b)<=3.0:
			leg+=1
			continue
		var here:=Geometry2D.get_closest_point_to_segment(p,a,b)
		var target:=here.move_toward(b,10.0)
		var facing:=Vector2(-ride.global_basis.z.x,-ride.global_basis.z.z)
		var angle:=facing.angle_to(p.direction_to(target))
		Input.action_release("move_left")
		Input.action_release("move_right")
		Input.action_press("move_right" if angle>0.0 else "move_left",clampf(absf(angle)*2.0,0,1))
		Input.action_press("move_forward",minf(1.0,11.0/ride.top_speed))
		grounded+=int(ride.is_on_floor())
		interruptions+=int(not map.ready_for_motion(ride.global_position))
		error=maxf(error,p.distance_to(here))
		tiles[map._tile_for(p)]=true
		if error>6.0: break
		frames+=1
		await tree.physics_frame
	Input.action_release("move_left")
	Input.action_release("move_right")
	Input.action_release("move_forward")
	ride.release_driver(false)
	map._occupied=null
	map._street_traffic.set_vehicle_contacts_enabled(true)
	_check("%s full production drive %d/%d legs, %d tiles, %.2f m max drift, %d/%d grounded" %
		[street,leg,points.size(),tiles.size(),error,grounded,frames],
		leg==points.size() and tiles.size()>=2 and error<4.1 and grounded>frames*0.95 and interruptions<5)

func _check_cross_city_route(map:Node3D) -> void:
	var from:=Vector2(-2703.38,-594.08)
	var to:=Vector2(3294.11,-1330.50)
	var h:float=map._deck_height(from,0.0,"Campbell Street")
	var route:Dictionary=map.route_to_waypoint(Vector3(from.x,h,from.y),to)
	var labels:PackedStringArray=route.get("road_names",PackedStringArray())
	var metres:=float(route.get("length_m",0.0))
	_check("ordinary GPS connects the previously missing east and west streets (%.0f m)" % metres,
		route.get("status","")=="ok" and metres>=from.distance_to(to)-0.2
		and metres<from.distance_to(to)*1.80 and labels.has("Campbell Street") and labels.has("Parsells Avenue"))
