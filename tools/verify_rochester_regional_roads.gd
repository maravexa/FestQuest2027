## Production acceptance for the public suburban streets baked from NYS Streets.
## Fixed independently chosen source IDs and endpoints prevent sparse fallback from
## passing. Use a disposable FQ_CONTRACT_USER_ROOT; opt into native screenshots
## with FQ_ROCHESTER_CAPTURE=1. No changes to player saves or authored map data.
extends "res://tools/verify_festquest_rochester_waypoints.gd"

const ROUTES := [
	{"name":"Orchard Creek Circle","source":"437609755","pin":"Orchard Creek Circle",
		"from":Vector2(-5513.42,-10311.21),"to":Vector2(-5554.98,-10046.77),
		"centre":Vector2(-5552.32,-10108.27),"min_length":265.0,
		"link":Vector2(-5492.25,-10322.41),"link_source":"437609398","link_name":"Pearson Lane"},
	{"name":"Southland Drive","source":"437643971","pin":"Southland Drive",
		"from":Vector2(-1578.93,4712.78),"to":Vector2(-1836.67,4716.75),
		"centre":Vector2(-1821.835,4716.48),"min_length":250.0,
		"link":Vector2(-1562.91,4756.62),"link_source":"437644297","link_name":"Sylvia Street"},
]
const URBAN_CONTROL := {"name":"Campbell Street","source":"437630422","centre":Vector2(-2703.38,-594.08)}
var _proof: Dictionary = {}


func _exercise() -> void:
	var tree := get_tree()
	var deadline := Time.get_ticks_msec()+165000
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var shell := tree.current_scene
	var router := shell.get_node("MapRouter") as MapRouter
	while router.current_map_id!=&"fq_rochester" or router._transitioning or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec()>deadline:
			_check("the actual title and Overworld menu load Rochester",false)
			_finish()
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	var player:CharacterBody3D=MapContext.instance.player
	var nav:CanvasLayer=map.get_node("RochesterNavigation")
	_check("the actual title and Overworld menu load Rochester",map.is_content_ready())
	_check("production GPS accepted the complete effective network",map._road_router._ready)
	for spec:Dictionary in ROUTES:
		var label:String=spec.name
		var pick:=_at_source(map,spec.centre,spec.source)
		_check(label+" intersects the independently selected source centreline",not pick.is_empty() and pick.d<0.18 and str(pick.row[7])==label)
		if pick.is_empty():
			continue
		var start:Vector2=spec.from
		var end:Vector2=spec.to
		var start_y:float=map._deck_height(start,0.0,label)
		var end_y:float=map._deck_height(end,0.0,label)
		var forward:Dictionary=map._road_router.route(Vector3(start.x,start_y,start.y),end,end_y)
		var reverse:Dictionary=map._road_router.route(Vector3(end.x,end_y,end.y),start,start_y)
		var route_ok:=_right_route(forward,spec) and _right_route(reverse,spec)
		_check(label+" resolves a legal exact-source GPS route in both directions (%.1f m)"%float(forward.get("length_m",0.0)),route_ok)
		if not route_ok:
			print("REGIONAL_ROUTE ",label," forward=",forward.get("status")," ids=",forward.get("source_ids"),
				" reverse=",reverse.get("status")," ids=",reverse.get("source_ids"))
			continue
		var link:Vector2=spec.link
		var link_y:float=map._deck_height(link,0.0,spec.link_name)
		var connecting:Dictionary=map._road_router.route(Vector3(end.x,end_y,end.y),link,link_y)
		var connecting_ids:PackedStringArray=connecting.get("source_ids",PackedStringArray())
		var link_ok:bool=connecting.get("status")=="ok" and connecting_ids.has(spec.source) and connecting_ids.has(spec.link_source)
		_check("%s actually connects to the adjacent %s at the public intersection"%[label,spec.link_name],link_ok)
		var entered:=await _try_named_travel(map,nav,player,spec.pin,spec.centre)
		_check("the public Dev map travels to "+label,entered)
		if not entered and nav.is_map_open():
			await _key(KEY_M)
		if map.can_dev_fast_travel():
			await _key(KEY_B)
		if not await _stage(map,player,Vector3(start.x,start_y+1.1,start.y)):
			_check(label+" stages real streamed collision",false)
			continue
		await _verify_pavement(map,player,forward,spec)
		var start_control:=await _drive(map,player,forward,spec)
		_proof[label]["driven"]=start_control
		_proof[label]["dev_fast_travel"]=entered
		_proof[label]["network_junction"]=link_ok
		if start_control and DisplayServer.get_name()!="headless" and OS.get_environment("FQ_ROCHESTER_CAPTURE")=="1":
			await _capture_aerial(shell,map,spec)
	var control:=_at_source(map,URBAN_CONTROL.centre,URBAN_CONTROL.source)
	var control_ok:=false
	if not control.is_empty() and control.d<0.15 and control.row[7]==URBAN_CONTROL.name:
		var point:Vector2=control.closest
		var y:float=map._deck_height(point,0.0,URBAN_CONTROL.name)
		if await _stage(map,player,Vector3(point.x,y+1.1,point.y)):
			var floor:=_road_hit(map,player,point,y)
			control_ok=not floor.is_empty() and floor.collider.is_in_group("rochester_road_surface")
	_check("existing urban Campbell Street survives with topmost road collision",control_ok)
	_proof["urban_control"]=control_ok
	_finish()


func _right_route(route:Dictionary,spec:Dictionary) -> bool:
	if route.get("status")!="ok":
		return false
	var ids:PackedStringArray=route.source_ids
	for id:String in ids:
		if id!=spec.source:
			return false
	return not ids.is_empty() and float(route.length_m)>=float(spec.min_length) and float(route.length_m)<340.0


func _at_source(map:Node3D,p:Vector2,id:String) -> Dictionary:
	var closest:Dictionary={}
	var best:=INF
	var cell:Vector2i=map._tile_for(p)
	for dx in range(-1,2):
		for dz in range(-1,2):
			for row:Array in map._roads.get(map._key(cell+Vector2i(dx,dz)),[]):
				if str(row[9])!=id:
					continue
				var hit:=Geometry2D.get_closest_point_to_segment(p,Vector2(row[0],row[1]),Vector2(row[2],row[3]))
				var separation:=p.distance_to(hit)
				if separation<best:
					best=separation
					closest={"row":row,"closest":hit,"d":separation}
	return closest


func _try_named_travel(map:Node3D,nav:CanvasLayer,player:CharacterBody3D,label:String,centre:Vector2) -> bool:
	if not map.can_dev_fast_travel():
		await _key(KEY_B)
	await _key(KEY_M)
	if not nav.is_map_open():
		return false
	var available:=false
	for choice:Node in nav._playtest_choices.get_children():
		if choice is Button and (choice as Button).text==label:
			available=true
			break
	if not available:
		return false
	_pick_playtest(nav,label)
	var target:Vector2=nav.waypoint_position()
	var view:Control=nav._map_view
	var at:Vector2=view._to_view(target)
	if target.distance_to(centre)>25.0 or view._travel_at(at).get("label")!=label:
		return false
	await _click_ui(at)
	if not nav._fast_travel_dialog.visible:
		return false
	if DisplayServer.get_name()!="headless" and OS.get_environment("FQ_ROCHESTER_CAPTURE")=="1":
		await _capture_waypoint(label.to_snake_case()+"-map-pin")
	_press(nav._fast_travel_dialog,"Travel")
	await _wait_travel(nav)
	var destination:=Vector2(player.global_position.x,player.global_position.z)
	return not nav.is_map_open() and not nav._travel_busy and destination.distance_to(target)<2.0


func _stage(map:Node3D,player:CharacterBody3D,at:Vector3) -> bool:
	# Force only the fixture setup; the actual road samples are the world bodies,
	# and no actor position is scripted once the real E+drive phase begins.
	player.set_physics_process(false)
	player.global_position=at
	player.velocity=Vector3.ZERO
	player.reset_physics_interpolation()
	var until:=Time.get_ticks_msec()+30000
	while not map.ready_for_motion(at) and Time.get_ticks_msec()<until:
		await get_tree().physics_frame
	for _warm in 3:
		await get_tree().physics_frame
	player.set_physics_process(true)
	return map.ready_for_motion(at)


func _road_hit(map:Node3D,player:CharacterBody3D,point:Vector2,height:float) -> Dictionary:
	var excludes:Array[RID]=[player.get_rid()]
	for body_name:String in ["Sedan","Motorcycle"]:
		var body:=map.get_node_or_null(body_name) as CharacterBody3D
		if body!=null:
			excludes.append(body.get_rid())
	if is_instance_valid(map._street_traffic):
		for body:AnimatableBody3D in map._street_traffic._contact:
			excludes.append(body.get_rid())
	var ray:=PhysicsRayQueryParameters3D.create(Vector3(point.x,height+2.2,point.y),
		Vector3(point.x,height-1.7,point.y),1,excludes)
	return map.get_world_3d().direct_space_state.intersect_ray(ray)


func _verify_pavement(map:Node3D,player:CharacterBody3D,route:Dictionary,spec:Dictionary) -> void:
	var points:PackedVector2Array=route.points
	var hits:=0
	var samples:=0
	var worst_seam:=0.0
	var tile_owners:Dictionary={}
	var prev:=Vector3.INF
	var missing:PackedStringArray=[]
	for j in range(1,points.size()):
		var a:=points[j-1]
		var b:=points[j]
		var count:=maxi(1,ceili(a.distance_to(b)/0.75))
		var across:=a.direction_to(b).orthogonal()
		for k in count:
			var centre:=a.lerp(b,(k+0.5)/float(count))
			var y:float=map._deck_height(centre,0.0,spec.name)
			for shift:float in [-1.5,0.0,1.5]:
				var point:=centre+across*shift
				var ground:=_road_hit(map,player,point,y)
				samples+=1
				if ground.is_empty() or not ground.collider.is_in_group("rochester_road_surface"):
					if missing.size()<8:
						missing.append(str(point)+" -> "+str(ground.get("collider","no collision")))
					continue
				hits+=1
				tile_owners[ground.collider.get_parent().name]=true
				if is_zero_approx(shift):
					var actual:Vector3=ground.position
					if prev.is_finite() and Vector2(prev.x,prev.z).distance_to(centre)<1.5:
						worst_seam=maxf(worst_seam,absf(actual.y-prev.y))
					prev=actual
	if not missing.is_empty():
		print("REGIONAL_MISSING ",spec.name," ",missing)
	_check("%s collider top surface %d/%d, %d assembled tile owners, max adjacent level change %.3f m"%
		[spec.name,hits,samples,tile_owners.size(),worst_seam],hits==samples and samples>400 and tile_owners.size()>=2 and worst_seam<0.18)
	_proof[spec.name]={"length_m":route.length_m,"collision_hits":hits,"collision_probes":samples,
		"tile_owners":tile_owners.size(),"max_adjacent_height_delta_m":worst_seam}


func _drive(map:Node3D,player:CharacterBody3D,route:Dictionary,spec:Dictionary) -> bool:
	var tree:=get_tree()
	var ride:=map.get_node("Sedan") as CharacterBody3D
	var points:PackedVector2Array=route.points
	var start:=points[0]
	var forward:=start.direction_to(points[1])
	var at:=start+Vector2(-forward.y,forward.x)*1.55
	var y:float=map._deck_height(at,0.0,spec.name)
	if is_instance_valid(map._street_traffic):
		map._street_traffic.set_vehicle_contacts_enabled(false)
	ride.reset_developer_motion()
	ride.global_position=Vector3(at.x,y+0.52,at.y)
	ride.rotation=Vector3(0,atan2(-forward.x,-forward.y),0)
	ride.reset_physics_interpolation()
	player.global_position=ride.to_global(Vector3(-1.55,0.56,0.18))
	player.reset_physics_interpolation()
	await tree.physics_frame
	await _action("interact")
	await tree.process_frame
	for _wait in range(260):
		if not ride.is_access_transition():
			break
		await tree.physics_frame
	var mounted:bool=ride.driver==player and map._occupied==ride and not ride.is_access_transition()
	_check(str(spec.name)+": real interact input enters the production sedan",mounted)
	var led:=1
	var steps:=0
	var failed_stream:=0
	var grounded:=0
	var deviation:=0.0
	var visited:Dictionary={}
	if mounted:
		var take_photo:=DisplayServer.get_name()!="headless" and OS.get_environment("FQ_ROCHESTER_CAPTURE")=="1"
		var captured_middle:=false
		Engine.physics_ticks_per_second=120
		Engine.time_scale=2.5
		while led<points.size() and steps<4200:
			var p:=Vector2(ride.global_position.x,ride.global_position.z)
			var segment:=points[led]-points[led-1]
			var heading:=segment.normalized()
			var offsets:=Vector2(-heading.y,heading.x)*1.55
			var a:=points[led-1]+offsets
			var b:=points[led]+offsets
			if (p-a).dot(segment)>=segment.length_squared() or p.distance_to(b)<1.7:
				led+=1
				continue
			var here:=Geometry2D.get_closest_point_to_segment(p,a,b)
			var follow:=here.move_toward(b,9.0)
			if follow.distance_to(here)<5.0 and led+1<points.size():
				var next_heading:=points[led].direction_to(points[led+1])
				follow=b+next_heading*maxf(0.0,9.0-here.distance_to(b))
			var facing:=Vector2(-ride.global_basis.z.x,-ride.global_basis.z.z)
			var angle:=facing.angle_to(p.direction_to(follow))
			Input.action_release("move_left")
			Input.action_release("move_right")
			Input.action_press("move_right" if angle>0.0 else "move_left",clampf(absf(angle)*2.0,0.0,1.0))
			Input.action_press("move_forward",minf(1.0,12.0/ride.top_speed))
			visited[map._tile_for(p)]=true
			failed_stream+=int(not map.ready_for_motion(ride.global_position))
			grounded+=int(ride.is_on_floor())
			deviation=maxf(deviation,p.distance_to(here))
			steps+=1
			if take_photo and not captured_middle and p.distance_to(spec.centre)<10.0:
				captured_middle=true
				await _capture_waypoint(str(spec.name).to_snake_case()+"-street-level")
			if deviation>5.5:
				break
			await tree.physics_frame
		Input.action_release("move_left")
		Input.action_release("move_right")
		Input.action_release("move_forward")
		Engine.time_scale=1.0
		Engine.physics_ticks_per_second=60
	var driven:=led==points.size() and steps>0 and visited.size()>=2 and failed_stream<5 and grounded>steps*0.95 and deviation<4.0
	_check("%s real drive: %d/%d legs, %d tiles, %d/%d grounded, %d misses, %.2fm deviation"%
		[spec.name,led,points.size(),visited.size(),grounded,steps,failed_stream,deviation],driven)
	_proof[spec.name]["drive"]= {"steps":steps,"grounded":grounded,"stream_misses":failed_stream,
		"tiles_crossed":visited.size(),"deviation_m":deviation,"legs":led,"expected_legs":points.size()}
	if driven and DisplayServer.get_name()!="headless" and OS.get_environment("FQ_ROCHESTER_CAPTURE")=="1":
		await _capture_waypoint(str(spec.name).to_snake_case()+"-real-drive")
	if mounted:
		ride.release_driver(false)
		map._occupied=null
	if is_instance_valid(map._street_traffic):
		map._street_traffic.set_vehicle_contacts_enabled(true)
	return driven


func _capture_aerial(shell:Node,map:Node3D,spec:Dictionary) -> void:
	var previous:=get_viewport().get_camera_3d()
	var camera:=Camera3D.new()
	camera.fov=66
	map.add_child(camera)
	var point:Vector2=spec.centre
	var position:=Vector3(point.x,map._deck_height(point,0.0,spec.name),point.y)
	camera.global_position=position+Vector3(110.0,195.0,-116.0)
	camera.look_at(position)
	camera.make_current()
	var clock:=shell.get_node("DayNightCycle") as DayNightCycle
	clock.set_time_paused(true)
	clock.skip_to_phase(&"noon")
	clock.set_fog_enabled(false)
	for _i in 10:
		await RenderingServer.frame_post_draw
	await _capture_waypoint(str(spec.name).to_snake_case()+"-aerial")
	if previous!=null:
		previous.make_current()
	camera.queue_free()


func _finish() -> void:
	var output:=FileAccess.open(OS.get_environment("FQ_CONTRACT_USER_ROOT").path_join("regional-result.json"),FileAccess.WRITE)
	_proof["failures"]=_fail
	if output!=null:
		output.store_string(JSON.stringify(_proof,"  "))
		output.close()
	print("REGIONAL_ACCEPTANCE ",JSON.stringify(_proof))
	get_tree().quit(0 if _fail==0 else 1)
