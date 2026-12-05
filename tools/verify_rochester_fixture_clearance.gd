## Exact physical-footway fit plus real Rochester through the shipped menus.
extends "res://tools/verify_festquest_rochester.gd"

const FixtureMesh := preload("res://ff27/scripts/roads/rochester_roadside_mesh.gd")
const Guard := preload("res://ff27/scripts/roads/rochester_fixture_clearance.gd")


func _exercise()->void:
	_synthetic()
	if OS.get_cmdline_user_args().has("--synthetic"):
		get_tree().quit(0 if _fail==0 else 1)
		return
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
	var end:=Time.get_ticks_msec()+145000
	while router.current_map_id!=&"fq_rochester" or router._transitioning or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec()>end:
			_check("Rochester boots through the actual title",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	var player:CharacterBody3D=MapContext.instance.player
	var lights:Node3D=map.get_node("RoadLightingPilot")
	player.set_physics_process(false)
	var clock:=shell.get_node_or_null("DayNightCycle") as DayNightCycle
	if is_instance_valid(clock):
		clock.set_time_paused(true)
		clock.skip_to_phase(&"noon")
	var results:Dictionary={}
	for spot:Array in [["West Main / Fitzhugh",Vector2(-90,-282)],["Park / Oxford",Vector2(2150.62,392.96)],["Oxford / Magnolia",Vector2(2122.1,463.0)]]:
		var xy:Vector2=spot[1]
		var point:=Vector3(xy.x,map.elevation_at(xy.x,xy.y)+2.0,xy.y)
		player.global_position=point
		var center:Vector2i=map._tile_for(xy)
		end=Time.get_ticks_msec()+76000
		while not (map.ready_for_motion(point) and lights._city_ready and _ring_ready(map,center)):
			await tree.process_frame
			if Time.get_ticks_msec()>end:
				print("FQ_FIXTURE_SETTLE governor city=",lights._city_ready," ring=",_ring_ready(map,center),
					" motion=",map.ready_for_motion(point)," tiles=",map._loaded.size())
				_check("settle loaded scenery "+spot[0],false)
				tree.quit(1)
				return
		for i in 4:
			await tree.physics_frame
		lights._refresh(point)
		map._signal_network.refresh(point)
		await tree.physics_frame
		lights._refresh(point)
		map._signal_network.refresh(point)
		await tree.physics_frame
		var region:Dictionary=_census(map,lights,point)
		var started:=Time.get_ticks_usec()
		for i in 5:
			lights._refresh(point)
		print("FQ_FIXTURE_WARM_REFRESH ",spot[0]," us_per_refresh=",float(Time.get_ticks_usec()-started)/5.0)
		results[spot[0]]=region
		_check(spot[0]+" has exact same-tier clear footings for every mounted fixture",int(region.conflicts)==0)
		if spot[0]!="Oxford / Magnolia":
			_check(spot[0]+" has a populated physical streetscape",int(region.lamps)>2)
		if OS.get_environment("FQ_FIXTURE_CAPTURE")=="1" and DisplayServer.get_name()!="headless":
			await _capture_fit(map,lights,point,spot[0])
	var total:Dictionary={}
	for data:Dictionary in results.values():
		for key:String in data:
			total[key]=int(total.get(key,0))+int(data[key])
	_check("production includes shifted fixtures from previously blocked source sites",int(total.get("moved_lamps",0))>0)
	_check("production covers posts, stop signs, and signal masts",int(total.get("signs",0))>0 and int(total.get("stops",0))>0 and int(total.get("signals",0))>0)
	print("FQ_FIXTURE_CLEARANCE ",JSON.stringify({"sites":results,"total":total,"failures":_fail}))
	var report:=FileAccess.open(OS.get_environment("FQ_CONTRACT_USER_ROOT").path_join("result.json"),FileAccess.WRITE)
	if report!=null:
		report.store_string(JSON.stringify({"sites":results,"total":total,"failures":_fail},"  "))
	tree.quit(0 if _fail==0 else 1)



func _ring_ready(map:Node3D,center:Vector2i)->bool:
	for x in range(-1,2):
		for z in range(-1,2):
			if not map._loaded.has(center+Vector2i(x,z)):
				return false
	return true


func _census(map:Node3D,lights:Node3D,point:Vector3)->Dictionary:
	var r:Dictionary={"lamps":0,"moved_lamps":0,"signs":0,"signals":0,"stops":0,"walk_signals":0,"conflicts":0}
	for id:int in lights._fitted_lamp_bases:
		var base:Vector3=lights._fitted_lamp_bases[id]
		r.lamps+=1
		var original:Vector3=lights._fixtures[id].base
		r.moved_lamps+=int(Vector2(original.x,original.z).distance_to(Vector2(base.x,base.z))>0.15)
		if _blocked(map,base,FixtureMesh.FOOT_RADIUS_M):
			print("FQ_FIXTURE_CONFLICT lamp ",id," ",base," source ",original)
			r.conflicts+=1
	for post:Node3D in lights._live_signs.values():
		r.signs+=1
		if _blocked(map,post.global_position,0.09):
			print("FQ_FIXTURE_CONFLICT native blade ",post.name," ",post.global_position)
			r.conflicts+=1
	for spec:Array in [[&"rochester_signal_pole","signals",0.29],[&"rochester_stop_sign_pole","stops",0.065],[&"rochester_walk_signal_post","walk_signals",0.095]]:
		for body:Node3D in get_tree().get_nodes_in_group(spec[0]):
			for shape:CollisionShape3D in body.get_children():
				if shape.disabled or not body.is_inside_tree():
					continue
				var base:=shape.global_position-Vector3.UP*float(shape.shape.height)*0.5
				if base.distance_squared_to(point)>270.0*270.0:
					continue
				r[spec[1]]+=1
				if _blocked(map,base,float(spec[2])):
					print("FQ_FIXTURE_CONFLICT ",spec[1]," ",base," ",body.get_path())
					r.conflicts+=1
	return r


func _blocked(map:Node3D,at:Vector3,radius:float)->bool:
	var tiles:=Guard._tiles(map,at,null)
	return tiles.is_empty() or Guard.hits(tiles,at,radius+Guard.BUFFER-0.005)


func _synthetic()->void:
	var root:=Node3D.new()
	add_child(root)
	_strip(root,&"RochesterRoadDeck",-5.0,5.0,0.0)
	_strip(root,&"RochesterNetworkSidewalk",5.4,7.25,0.15)
	_strip(root,&"RochesterDetectableWarnings",7.25,7.55,0.14)
	_strip(root,&"RochesterCurbs",5.0,5.4,0.10)
	var ground:=func(_p:Vector2)->float: return 0.05
	var edge:=Guard.fit_surfaces([root],Vector3(6.3,0.15,0),Vector2.RIGHT,0.17,ground)
	_check("walk center moves clear of curb, tactile panel and full pole disk",edge.is_finite() and edge.x>7.80 and not Guard.hits([root],edge,0.25))
	_check("non-conflicting fixture stays exactly where it was",Guard.fit_surfaces([root],Vector3(8,0.2,0),Vector2.RIGHT,0.17,ground)==Vector3(8,0.2,0))
	_check("don't move overpass fixtures laterally off their deck",
		not Guard.fit_surfaces([root],Vector3(4.75,0.1,0),Vector2.RIGHT,0.17,ground,true).is_finite())
	_check("higher or lower tier cannot displace a valid foot",Guard.fit_surfaces([root],Vector3(4.75,6,0),Vector2.RIGHT,0.17,ground)==Vector3(4.75,6,0))
	_check("nothing mounts before its actual tile is known",
		not Guard.fit_surfaces([],Vector3(12,0.1,0),Vector2.RIGHT,0.17,ground).is_finite())
	_check("blocked site suppresses the pole when no ground supports a safe move",
		not Guard.fit_surfaces([root],Vector3(6.3,0.15,0),Vector2.RIGHT,0.17,func(_p:Vector2)->float: return INF).is_finite())
	root.queue_free()


func _strip(root:Node3D,label:StringName,left:float,right:float,y:float)->void:
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for p:Vector3 in [Vector3(left,y,-18),Vector3(right,y,-18),Vector3(left,y,18),Vector3(right,y,-18),Vector3(right,y,18),Vector3(left,y,18)]:
		st.add_vertex(p)
	var m:=MeshInstance3D.new()
	m.name=label
	m.mesh=st.commit()
	root.add_child(m)


func _capture_fit(map:Node3D,lights:Node3D,at:Vector3,name_:String)->void:
	var old:=get_viewport().get_camera_3d()
	var cam:=Camera3D.new()
	map.add_child(cam)
	cam.global_position=at+Vector3(11,9,-12)
	cam.look_at(at-Vector3.UP*1.0,Vector3.UP)
	cam.make_current()
	for i in 6:
		await RenderingServer.frame_post_draw
	var out_dir:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	var label:=name_.to_snake_case().replace("/","-")
	get_viewport().get_texture().get_image().save_png(out_dir.path_join(label+"-fixture-clearance.png"))
	var best:=INF
	var pick:Dictionary={}
	for id:int in lights._fitted_lamp_bases:
		var base:Vector3=lights._fitted_lamp_bases[id]
		var item:Dictionary=lights._fixtures[id]
		var near:=base.distance_to(at)
		var original:Vector3=item.base
		if item.has("city_id") and base.distance_to(original)>0.18 and near<best:
			best=near
			pick={"base":base,"source":original,"out":item.outward,"id":item.city_id,"street":item.street}
	if not pick.is_empty():
		var base:Vector3=pick.base
		var out:Vector3=pick.out
		var along:=Vector3.UP.cross(out).normalized()
		cam.global_position=base-out*5.8+along*7.0+Vector3.UP*3.3
		cam.look_at(base+Vector3.UP*1.17)
		for i in 6:
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out_dir.path_join(label+"-moved-city-pole.png"))
		print("FQ_FIXTURE_NATIVE_SOURCE ",JSON.stringify(pick))
	old.make_current()
	cam.queue_free()
