extends Node3D
## Narrow asset/collider contract. No renderer frame-time claims from this test.
const Map := preload("res://ff27/scripts/rochester/rochester_map.gd")
const Greenery := preload("res://ff27/scripts/rochester/rochester_greenery.gd")
const Traffic := preload("res://ff27/scripts/rochester/rochester_road_traffic.gd")
const ProxyGround := preload("res://ff27/scripts/rochester/rochester_park_visual_ground.gd")
var failures:=0


func _ready()->void:
	var ground:=ProxyGround.new()
	ground.prepare(func(p:Vector2)->float:return 151.0+p.x*0.01,
		func(p:Vector2)->float:return 145.0+p.x*0.01)
	var point:=Vector3(2150,172.50,393)
	var arc:={"grade_from":0.0,"grade_to":0.0}
	_check("grade-seated fallback matches its own triangles, not six-metres-below backing mesh",
		ground.supports(point,arc) and is_equal_approx(ground.visual_height(Vector2(point.x,point.z)),point.y-ProxyGround.SEAT))
	_check("not a bridge proxy, not an open water/map-edge proxy",
		not ground.supports(point,{"grade_from":0.0,"grade_to":1.0}) and
		not ground.supports(point+Vector3.UP*9.0,arc) and
		not ground.supports(Vector3(1700,168.0,393),arc))
	var v:=PackedVector3Array()
	var n:=PackedVector3Array()
	var c:=PackedColorArray()
	var tris:=PackedInt32Array()
	ground.append_into(v,n,c,tris,Vector2.ZERO,func(_y:float,_pos:Vector2)->Color:return Color.WHITE)
	_check("pilot adds no custom draw or physics body, just bounded far-terrain vertices",
		v.size()==ProxyGround.NX*ProxyGround.NZ and tris.size()==(ProxyGround.NX-1)*(ProxyGround.NZ-1)*6)
	await _trees()
	await _traffic(ground,point)
	if OS.get_environment("FQ_PARK_LOD_PRODUCTION")=="1":
		await _production()
	get_tree().quit(0 if failures==0 else 1)


func _trees()->void:
	var greenery:=Greenery.new()
	var tile:=Node3D.new()
	tile.position=Vector3(2048,0,256)
	add_child(tile)
	var owned:=Node3D.new()
	owned.name="RochesterGreenery"
	tile.add_child(owned)
	var rows:Array=[]
	for i in 14:
		var p:=Vector2(2111+i*4.0,393+(i%3)*1.6)
		rows.append([p-Vector2(tile.position.x,tile.position.z),
			{"kind":"oak" if i%2==0 else "pine","y":172.4,"size":0.91,"position":p,"yaw":1.20,"tone":0.5}])
	greenery._mount_trees(owned,rows,Vector2i(8,1))
	var roof_center:=Vector2(2177,420)
	var path:=PackedVector2Array([Vector2(2176,415),Vector2(2179,415),Vector2(2179,399),Vector2(2176,399)])
	tile.set_meta(&"rochester_building_plans",
		[{"center":roof_center,"size":Vector3(10,7,10),"yaw":0.41,"entries":[{"strip":path}]}])
	var occupied:=greenery._occupied(tile)
	_check("greenery reservations cover both hollow building and its real outdoor strip",
		occupied.any(func(b:Rect2)->bool:return b.has_point(roof_center-Vector2(2048,256))) and
		occupied.any(func(b:Rect2)->bool:return b.has_point(Vector2(2178,404)-Vector2(2048,256))))
	var loaded:={Vector2i(8,1):tile}
	var camera:=Vector3(2110,173.8,393)
	greenery.tick_near(1.0,camera,loaded,self)
	_check("unapproved canopy geometry never loads in the shipped defaults",
		not greenery._tree_requests_started and greenery.near_stats().selected.is_empty())
	greenery._compare_unapproved_canopies=true
	greenery.tick_near(1.0,camera,loaded,self)
	_check("atlas remains visible during asynchronous asset load",greenery.near_stats().selected.is_empty())
	var deadline:=Time.get_ticks_msec()+5000
	while greenery.near_stats().batches!=4 and Time.get_ticks_msec()<deadline:
		await get_tree().process_frame
		greenery.tick_near(1.0,camera,loaded,self)
	var state:=greenery.near_stats()
	_check("comparison oak/pine meshes, max four high and five mid, replace rather than duplicate atlas cards",
		state.high==4 and state.mid==5 and state.batches==4
		and int(state.triangles[0])<=28000 and int(state.triangles[1])<=5000
		and greenery._selected.size()==9)
	var focus:String=greenery._selected.keys()[0] if not greenery._selected.is_empty() else ""
	var record:Dictionary=greenery._selected.get(focus,{}).get("entry",{})
	if not record.is_empty():
		var pack:Dictionary=greenery._near_batches["%s:0"%record.kind]
		_check("the 3D tree uses the original card's exact root, orientation and identity",
			pack.parts.size()>0 and greenery._selected[focus].quality==0 and
			greenery.near_stats().selected[focus].position==record.position)
	greenery.tick_near(1.0,Vector3(1400,174,440),loaded,self)
	_check("leaving the corridor clears the near/mid draws and restores cards",greenery.near_stats().selected.is_empty() and
		greenery._near_batches.values().all(func(pack:Dictionary)->bool:
			return pack.parts.all(func(part:Dictionary)->bool:return part.instance.visible_instance_count==0)))
	print("FQ_PARK_LOD terrain_vertices=",ProxyGround.NX*ProxyGround.NZ," asset_triangles=",state.triangles,
		" high=",state.high," mid=",state.mid," batches=",state.batches)
	tile.queue_free()
	await get_tree().process_frame


func _traffic(ground:ProxyGround,point:Vector3)->void:
	var traffic:=Traffic.new()
	add_child(traffic)
	var state:={"resident":true}
	traffic._loaded=func(_p:Vector3)->bool:return state.resident
	traffic._visual_support=ground.supports
	var began:=Time.get_ticks_msec()
	while not traffic._civilian_done or traffic._layout.is_empty():
		if Time.get_ticks_msec()-began>5000:
			_check("asset loads",false)
			return
		if traffic._layout.is_empty():
			traffic._refresh_visuals()
		else:
			traffic._refresh_civilian()
		await get_tree().process_frame
	var arc:={"grade_from":0.0,"grade_to":0.0}
	var car:={"id":41,"pose":point,"prev":point,"arc":arc,"prev_heading":Vector3.FORWARD,
		"heading":Vector3.FORWARD,"paint":5,"driver_profile":2,"speed":8.0,"paint_brake":0.4}
	traffic._actors.append(car)
	var eye:=point+Vector3(0,1,230)
	traffic._render(1.0,eye)
	_check("resident car is a single real far render and needs no distant proxy",
		traffic.debug_snapshot().far_civilian==1 and traffic.debug_snapshot().park_proxy_ids.is_empty())
	state.resident=false
	traffic._render(1.0,eye)
	var proxy:Dictionary=traffic.debug_snapshot().park_proxy_ids.get(41,{})
	_check("one real ID keeps model family, paint, braking lamps, same route coordinates while tile is absent",
		not proxy.is_empty() and proxy.family==&"civilian" and proxy.paint==5 and proxy.braking
		and Vector3(proxy.pose.origin).is_equal_approx(point+Vector3.UP*0.035)
		and traffic.debug_snapshot().visible==0 and not traffic._contact_ids.has(41))
	traffic._render(1.0,point+Vector3(0,1,80))
	_check("unloaded near road cannot manufacture a contact or near car",traffic.debug_snapshot().park_proxy_ids.is_empty() and
		not traffic._contact_ids.has(41))
	traffic._render(1.0,eye)
	car.arc={"grade_from":1.0,"grade_to":1.0}
	traffic._render(1.0,eye)
	_check("unsupported or raised deck cannot leak into the cheap ground representation",
		traffic.debug_snapshot().park_proxy_ids.is_empty())
	car.arc=arc
	state.resident=true
	traffic._render(1.0,eye)
	_check("full far representation returns under the same ID with no duplicate cheap render",
		traffic.debug_snapshot().actors.has(41) and traffic.debug_snapshot().far_civilian==1
		and traffic.debug_snapshot().park_proxy_ids.is_empty())
	state.resident=false
	for i in 20:
		var replica:=car.duplicate(true)
		replica.id=i+51
		traffic._actors.append(replica)
	for i in 200:
		traffic._render(1.0,eye+Vector3(float(i)*0.02,0,0))
	var cap:=traffic.debug_snapshot()
	_check("hidden-tile representations remain below visual budget on a repeated moving eye path",
		cap.park_proxy_ids.size()==Traffic.PROXY_CAP and cap.park_proxy_batches<=4 and cap.park_proxy_triangles<50000)
	print("FQ_PARK_LOD distant_actors=",cap.park_proxy_ids.size()," triangles=",cap.park_proxy_triangles,
		" cached_batches=",cap.park_proxy_batches)
	traffic.queue_free()
	await get_tree().process_frame


func _production()->void:
	var tree:=get_tree()
	var began:=Time.get_ticks_msec()
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var router:=tree.current_scene.get_node("MapRouter") as MapRouter
	while router.current_map_id!=&"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()-began>110000:
			_check("production game resolves Rochester through its real menu",false)
			return
		await tree.process_frame
	var map:=MapContext.instance.active_map as Node3D
	var player:=MapContext.instance.player
	player.set_physics_process(false)
	var travel:=Vector2(2150.62,392.96) # Park Avenue × Oxford
	player.global_position=Vector3(travel.x,map.elevation_at(travel.x,travel.y)+1.55,travel.y)
	player.reset_physics_interpolation()
	var start:=Time.get_ticks_msec()
	while not map.ready_for_motion(player.global_position) or int(map._distant_roads_ribbons)==0:
		if Time.get_ticks_msec()-start>51000:
			_check("Park floor and distant road albedo are production-ready",false)
			return
		await tree.process_frame
	var all:=[]
	var collected:={}
	var late:=Time.get_ticks_msec()+29000
	while all.is_empty() and Time.get_ticks_msec()<late:
		for tile:Node3D in map._loaded.values():
			if not ProxyGround.AREA.has_point(Vector2(tile.position.x+128,tile.position.z+128)):
				continue
			var group:=tile.get_node_or_null("RochesterGreenery")
			if not group:
				continue
			for entry:Dictionary in group.get_meta(&"park_near_tree_candidates",[]):
				if not collected.has(entry.id):
					collected[entry.id]=true
					all.append(entry)
		await tree.process_frame
	_check("Park/Oxford streams actual oak/pine seeds, not fixture-only objects",not all.is_empty())
	if all.is_empty():
		return
	all.sort_custom(func(a:Dictionary,b:Dictionary)->bool:
		var here:=player.global_position
		return here.distance_squared_to(a.position)<here.distance_squared_to(b.position))
	var tree_point:Vector3=all[0].position
	var target:Vector2=Vector2(tree_point.x,tree_point.z)
	# Use a camera/lookout point; don't spawn the player inside a trunk or
	# use this as a travel pin. Park × Oxford remains the ordinary fast travel.
	var inspection:=tree_point+Vector3(11,3.2,13)
	var old_camera:=get_viewport().get_camera_3d()
	var survey_camera:=Camera3D.new()
	survey_camera.fov=64.0
	map.add_child(survey_camera)
	survey_camera.global_position=inspection
	survey_camera.look_at(tree_point+Vector3.UP*3.6)
	survey_camera.make_current()
	var deadline:=Time.get_ticks_msec()+6000
	_check("normal Park play keeps its more realistic directional atlas",map._greenery.near_stats().selected.is_empty())
	map._greenery._compare_unapproved_canopies=true
	var detail:=map._greenery.near_stats() as Dictionary
	while (not detail.selected.has(all[0].id) or detail.selected[all[0].id].quality!=0) and Time.get_ticks_msec()<deadline:
		await tree.process_frame
		detail=map._greenery.near_stats()
	_check("private art comparison measures real Park tree at street inspection distance",
		detail.selected.has(all[0].id) and detail.selected[all[0].id].quality==0)
	print("FQ_PARK_LOD Playtest Park/Oxford pin=",travel," exact true-tree scene xz=",target,
		" species=",all[0].kind," near_counts=",detail.high,":",detail.mid)
	if DisplayServer.get_name()!="headless" and OS.get_environment("FQ_PARK_LOD_CAPTURE")=="1":
		await _capture_park(map,survey_camera)
	map._greenery._publish_near([],[])
	map._greenery._compare_unapproved_canopies=false
	if is_instance_valid(old_camera):
		old_camera.make_current()
	survey_camera.queue_free()
	var traffic:=map._street_traffic as Node3D
	var selected:={}
	var supported:=0
	var checked:=0
	for id:int in map._road_router.traffic_arcs_near(travel,1.0,230.0):
		var arc:Dictionary=map._road_router.traffic_arc(id)
		if arc.name not in ["Park Avenue","Oxford Street"] or float(arc.length)<12.0:
			continue
		var at:Vector3=map._road_router.traffic_pose(arc,float(arc.length)*0.5,0)
		checked+=1
		if not map._traffic_visual_support(at,arc):
			continue
		supported+=1
		if selected.is_empty() and map.ready_for_motion(at):
			selected={"arc":arc,"at":at}
	_check("real Park/Oxford geometry, grade, and distant pixels agree on more than one traffic lane",
		supported>1 and not selected.is_empty())
	if selected.is_empty() or not is_instance_valid(traffic):
		return
	deadline=Time.get_ticks_msec()+8000
	while (traffic._layout.is_empty() or not bool(traffic._civilian_done)) and Time.get_ticks_msec()<deadline:
		await tree.process_frame
	var parked_actors:Array[Dictionary]=traffic._actors.duplicate()
	var old_ready:Callable=traffic._loaded
	var arc:Dictionary=selected.arc
	var at:Vector3=selected.at
	var heading:=Vector3(arc.heading.x,0,arc.heading.y)
	var actor:={"id":7801,"pose":at,"prev":at,"arc":arc,"prev_heading":heading,
		"heading":heading,"paint":4,"driver_profile":1,"speed":8.0,"paint_brake":0.55}
	var tagged:Array[Dictionary]=[actor]
	traffic._actors=tagged
	var eye:=at+Vector3(0,1,235)
	traffic._render(1.0,eye)
	var before:Dictionary=traffic.debug_snapshot()
	# Controlled one-render publication seam. Road geometry is unmodified.
	# This is not a claim of a timed hardware driving benchmark.
	traffic._loaded=func(_p:Vector3)->bool:return false
	traffic._render(1.0,eye)
	var fallback:Dictionary=traffic.debug_snapshot()
	var proxy:Dictionary=fallback.park_proxy_ids.get(7801,{})
	traffic._loaded=old_ready
	traffic._render(1.0,eye)
	var returned:Dictionary=traffic.debug_snapshot()
	traffic._actors=parked_actors
	_check("same real routed Park car retains identity, lamp state and grade through unpublish/re-publish",
		before.visible==1 and fallback.visible==0 and not proxy.is_empty() and proxy.braking and proxy.paint==4
		and proxy.pose.origin.is_equal_approx(at+Vector3.UP*0.035) and returned.visible==1
		and returned.park_proxy_ids.is_empty() and before.actors==returned.actors)
	print("FQ_PARK_LOD real grade-supported lanes=",supported,"/",checked,
		" example=",arc.name," ",at," id=",actor.id)


func _capture_park(map:Node3D,camera:Camera3D)->void:
	# Fixed camera, one visual effect varied. This is a warm native
	# presentation comparison only, not a driving or GPU-time measurement.
	var output:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if output.is_empty():
		return
	map.set_process(false)
	map._greenery._publish_near([],[])
	await _capture_frame(output.path_join("park-oak-card.png"))
	var cards:=await _native_intervals()
	map._greenery.tick_near(1.0,camera.global_position,map._loaded,map)
	await _capture_frame(output.path_join("park-oak-near.png"))
	var detail:=await _native_intervals()
	print("FQ_PARK_LOD fixed Park camera warm ms, card then detailed, p50/p95/max: ",cards," ",detail)
	map.set_process(true)


func _capture_frame(path:String)->void:
	for _i in 12:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)


func _native_intervals()->Vector3:
	var marks:Array[float]=[]
	var previous:=Time.get_ticks_usec()
	for i in 150:
		await RenderingServer.frame_post_draw
		var now:=Time.get_ticks_usec()
		if i>=6:
			marks.append(float(now-previous)*0.001)
		previous=now
	marks.sort()
	return Vector3(marks[marks.size()/2],marks[floori(marks.size()*0.95)],marks[-1])


func _press(root:Node,label:String)->void:
	for node in root.find_children("*","Button",true,false):
		if node.text==label:
			node.pressed.emit()
			return
	_check("menu action found: "+label,false)


func _check(good:String,ok:bool)->void:
	print("FQ_PARK_LOD ", "PASS " if ok else "FAIL ",good)
	if not ok:
		failures+=1
