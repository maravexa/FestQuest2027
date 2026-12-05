## Isolated production check for the accepted initial I-490 ramp.
extends "res://tools/verify_festquest_rochester.gd"

const Reference := preload("res://ff27/scripts/roads/road_horizontal_reference.gd")
const Sections := preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const RoadKit := preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const NAME:="Exit 21 Interstate 490 Westbound to State Route 590 Northbound"


func _exercise()->void:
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
	var deadline:=Time.get_ticks_msec()+160000
	while (router.current_map_id!=&"fq_rochester" or router._transitioning or shell.get_node("OverworldController")._booting) and Time.get_ticks_msec()<deadline:
		await tree.process_frame
	if router._transitioning or router.current_map_id!=&"fq_rochester":
		_check("the actual title loads Rochester",false)
		get_tree().quit(0 if _fail==0 else 1)
		return
	var map:Node3D=MapContext.instance.active_map
	var player:CharacterBody3D=MapContext.instance.player
	var index:RefCounted=map._boot_data.horizontal_reference
	_check("the curved road index publishes real tile keys",index.tiles.has("22,4") and index.tiles.has("22,5") and index.tiles.keys().all(func(key): return key is String))
	var samples:=0
	var old_samples:=0
	var seams:=0
	var min_width:=INF
	var hits:=0
	var probes:=0
	var support:=map.get_world_3d().direct_space_state
	var roads:=[]
	var centres:={}
	var drive_path:Array=[]
	for rows:Array in map._roads.values():
		for row:Array in rows:
			var spec:Dictionary=index.row_spec(row)
			if not spec.is_empty():
				roads.append({"row":row,"ref":spec})
	roads.sort_custom(func(a,b):return a.ref.lo<b.ref.lo)
	_check("18 surveyed ramp spans bind exactly",index.count==18 and roads.size()==18)
	if roads.is_empty():
		get_tree().quit(0 if _fail==0 else 1)
		return
	# Isolated QA camera/player interest, not a playable teleport or saved edit.
	player.set_physics_process(false)
	player.global_position=Vector3(5672.0,166.0,1220.0)
	deadline=Time.get_ticks_msec()+82000
	var required:Dictionary={}
	for item:Dictionary in roads:
		for section:Dictionary in map._sample_production_sections(item.row):
			for side:Vector3 in [section.left,section.mid,section.right]:
				required[map._tile_for(Vector2(side.x,side.z))]=true
	while not _all_pavement_tiles_ready(map,required) and Time.get_ticks_msec()<deadline:
		await tree.process_frame
	_check("all pavement tile owners are live",_all_pavement_tiles_ready(map,required))
	var misses:Dictionary={}
	var interference:Array[Dictionary]=[]
	for i in 5:
		await tree.physics_frame
	var declared:Dictionary={}
	var mouths:Dictionary={}
	for row:Array in map._roads.get("22,4",[]):
		var tag:Dictionary=row[10].get("motorway_fork",{}) if row.size()>10 and row[10] is Dictionary else {}
		if tag.is_empty() or tag.get("site",{}).get("id")!="i490_exit21_ny590_nb":
			continue
		declared[tag.role]=int(declared.get(tag.role,0))+1
		var shape:Array=map._sample_production_sections(row)
		for section:Dictionary in shape:
			var p:=Vector2(section.mid.x,section.mid.z)
			if absf(p.dot(tag.axis)-float(tag.site.mouth))<.014:
				if tag.role=="main" and section.has("fork_before_mouth"):
					mouths.main=section
				if tag.role=="ramp":
					mouths.ramp=section
	_check("both real approach shapes bind the measured NY-590 merge",declared.has("main") and declared.has("ramp"))
	var outer_gap:=INF
	var inner_gap:=INF
	if mouths.has("main") and mouths.has("ramp"):
		var main:Dictionary=mouths.main
		var ramp:Dictionary=mouths.ramp
		outer_gap=minf(Vector3(main.left).distance_to(ramp.left),minf(Vector3(main.left).distance_to(ramp.right),
			minf(Vector3(main.right).distance_to(ramp.left),Vector3(main.right).distance_to(ramp.right))))
		var before:Dictionary=main.fork_before_mouth
		inner_gap=minf(Vector3(before.left).distance_to(ramp.left),minf(Vector3(before.left).distance_to(ramp.right),
			minf(Vector3(before.right).distance_to(ramp.left),Vector3(before.right).distance_to(ramp.right))))
	_check("both painted merge shoulders weld at the same surveyed station",outer_gap<.035 and inner_gap<.035)
	print("FQ_I490_MOUTH ",outer_gap," ",inner_gap)
	for item:Dictionary in roads:
		var row:Array=item.row
		var now:Array=map._sample_production_sections(row)
		var route_spec:Dictionary=item.ref
		var ts:=Reference.native_stations(route_spec,0.0,1.0)
		ts.insert(0,0.0)
		ts.append(1.0)
		if route_spec.reverse:
			ts.reverse()
		for t:float in ts:
			var f:=Reference.at_native(route_spec,t)
			var p:=Vector2(f.position)
			if drive_path.is_empty() or Vector2(drive_path[-1]).distance_to(p)>=1.2:
				drive_path.append(p)
		var old:=Sections.sample(row,map._road_topology,map._network_junctions,map._deck_height,
			RoadKit.row_stations(map._road_stations,row),{},false,{})
		old_samples+=old.size()
		if now.size()<2:
			continue
		samples+=now.size()
		var forward:bool=not item.ref.reverse
		var head:Dictionary=now.front() if forward else now.back()
		var tail:Dictionary=now.back() if forward else now.front()
		var hold:Variant=centres.get("last")
		if hold!=null and Vector3(hold.mid).distance_to(head.mid)<=0.035:
			var previous_dir:Vector2=Vector2(hold.right.x-hold.left.x,hold.right.z-hold.left.z).normalized()
			var here_dir:Vector2=Vector2(head.right.x-head.left.x,head.right.z-head.left.z).normalized()
			if absf(previous_dir.dot(here_dir))>=0.999:
				seams+=1
		centres.last=tail
		for i in range(1,now.size()):
			var a:Vector3=now[i-1].mid
			var b:Vector3=now[i].mid
			if Vector2(a.x,a.z).distance_squared_to(Vector2(b.x,b.z))<0.025:
				continue
			var mid:Vector3=a.lerp(b,0.45)
			var w:float=Vector3(now[i].left).distance_to(now[i].right)
			min_width=minf(min_width,w)
			for side:float in [-0.34,0.0,0.34]:
				var axis:Vector3=(Vector3(now[i].left)-Vector3(now[i].right)).normalized()
				var p:=mid+axis*w*side
				var q:=PhysicsRayQueryParameters3D.create(p+Vector3.UP*0.34,p-Vector3.UP*0.69,1,[player.get_rid()])
				q.hit_back_faces=false
				var h:=support.intersect_ray(q)
				probes+=1
				if not h.is_empty() and h.collider.is_in_group("rochester_road_surface"):
					hits+=1
				else:
					var category:=str(map._tile_for(Vector2(p.x,p.z)))+":"+str(h.get("collider","none"))
					misses[category]=int(misses.get(category,0))+1
					if not h.is_empty() and interference.size()<24:
						q.exclude=[player.get_rid(),h.rid]
						var below:=support.intersect_ray(q)
						interference.append({"at":str(p),"row":str(item.row[9]),"side":side,
							"above_expected_m":h.position.y-p.y,"top":str(h.collider.name),
							"beneath":str(below.get("collider","none")),
							"listed_y":str(h.position)})

	# This is a different check from stand-alone ramp strips: once merged,
	# the route must run over the receiving carriageway's one physical deck.
	var joined:=0
	var total_joined:=0
	for q:Vector2 in drive_path:
		if q.y>1109.5 or q.y<1073.0:
			continue
		var nominal:float=map._deck_height(q,0.0,NAME)
		var ray:=PhysicsRayQueryParameters3D.create(Vector3(q.x,nominal+1.05,q.y),
			Vector3(q.x,nominal-1.2,q.y),1,[player.get_rid()])
		ray.hit_back_faces=false
		var support_hit:=support.intersect_ray(ray)
		total_joined+=1
		if not support_hit.is_empty() and support_hit.collider.is_in_group("rochester_road_surface"):
			joined+=1
	_check("the route stays on real pavement after the branch shares the receiving deck",total_joined>=10 and joined==total_joined)
	var entry:Vector2=Reference.at_native(roads.front().ref,0.2).position
	var leave:Vector2=Reference.at_native(roads.back().ref,0.8).position
	var route:Dictionary=map._road_router.route(Vector3(entry.x,map._deck_height(entry,0.,NAME),entry.y),leave)
	var routed:int=PackedStringArray(route.get("road_names",[])).count(NAME)
	_check("pilot tessellation adds vertices on the affected actual curve only",samples>old_samples and samples<old_samples*3.5)
	_check("ordinary ramp frames preserve lane-edge orientation before the shared merge",seams>=14 and min_width>=5.7)
	_check("native driveable pavement follows the fitted center and both sides",probes>=350 and hits==probes)
	_check("GPS follows the curved named connector instead of a straight shortcut",route.get("status")=="ok" and routed>=50 and route.length_m>320 and route.length_m<350)
	var opts:=OS.get_cmdline_user_args()
	if (opts.has("--drive") or opts.has("--join")) and _fail==0:
		var run:Array=drive_path.duplicate()
		if opts.has("--join"):
			run=run.filter(func(p:Vector2)->bool:return p.y<1124.0)
		# Continue past the graph port onto the actual receiving NY-590 deck,
		# not merely to the end of the independent ramp’s navigation course.
		run.append_array([Vector2(5717.88,1071.07),Vector2(5721.94,1066.16),
			Vector2(5726.67,1060.43),Vector2(5731.40,1054.70),
			Vector2(5735.66,1048.98),Vector2(5742.30,1040.06)])
		for i:int in range(run.size()-1,0,-1):
			if Vector2(run[i]).distance_squared_to(run[i-1])<.0025:
				run.remove_at(i)
		await _drive_reference(map,player,map.get_node("Sedan"),run)
	print("FQ_I490_MISSES ",misses," ",JSON.stringify(interference))
	print("FQ_I490_PILOT ",JSON.stringify({"rows":roads.size(),"samples":samples,"legacy_samples":old_samples,
		"matching_seams":seams,"minimum_width_m":min_width,"hits":hits,"probes":probes,
		"gps_curve_points":routed,"gps_m":route.get("length_m",-1)}))
	get_tree().quit(0 if _fail==0 else 1)


func _all_pavement_tiles_ready(map:Node3D,required:Dictionary)->bool:
	for tile:Vector2i in required:
		if not map._loaded.has(tile):
			return false
	return true


## Use the same fixed-input physics as play without asking a generic coarse
## waypoint driver to chase a missed point at the outside edge of the bend.
func _drive_reference(map:Node3D,player:CharacterBody3D,car:CharacterBody3D,path:Array)->void:
	var begin:Vector2=path[0]
	var nose:Vector2=begin.direction_to(path[1])
	var cumulative:Array[float]=[0.0]
	for i:int in range(1,path.size()):
		cumulative.append(cumulative[-1]+Vector2(path[i-1]).distance_to(path[i]))
	car.release_driver(false)
	car.global_position=Vector3(begin.x,map._deck_height(begin,0.0,NAME)+.52,begin.y)
	car.rotation.y=atan2(-nose.x,-nose.y)
	player.global_position=car.global_position+Vector3.UP*1.45
	for i:int in 16:
		await get_tree().physics_frame
	if not car.try_enter(player):
		_check("the real sedan can start on the connector",false)
		return
	map._occupied=car
	var last_i:=0
	var progress:=0.0
	var off_path:=0.0
	var grounded:=0
	var unloaded:=0
	var ticks:=0
	var last_good:=0
	var last_progress:=0.0
	while ticks-last_good<490 and ticks<5400:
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
		await get_tree().physics_frame
		ticks+=1
	for action:StringName in [&"move_left",&"move_right",&"move_forward"]:
		Input.action_release(action)
	var contacts:Array[Dictionary]=[]
	for i:int in car.get_slide_collision_count():
		var collision:=car.get_slide_collision(i)
		contacts.append({"name":str(collision.get_collider()),"normal":str(collision.get_normal()),
			"point":str(collision.get_position()),"travel":str(collision.get_travel()),"remainder":str(collision.get_remainder())})
	print("FQ_I490_DRIVER ",JSON.stringify({"progress_m":progress,"test_span_m":cumulative[-1],"grounded":grounded,"ticks":ticks,
		"unloaded":unloaded,"lateral_error_m":off_path,"at":str(car.global_position),"contacts":contacts,
		"real_velocity":str(car.get_real_velocity()),"motion":str(car._motion),"power_request":car._forward_speed,
		"wetness":car._intake_wet,"suspended":car._suspended_input,"impact":car._impact_recovery,"crest":car._crest_airborne}))
	_check("a real sedan drives the continuous Exit 21 curve",progress>=cumulative[-1]-2.1 and
		ticks>0 and grounded>=ticks*.95 and unloaded==0 and off_path<2.0)
	car.release_driver(false)
	map._occupied=null
