## Real menu, production GIS, and live dynamic/collision components.
extends "res://tools/verify_festquest_rochester.gd"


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
	var router:=shell.get_node("MapRouter") as MapRouter
	var deadline:=Time.get_ticks_msec()+95000
	while router.current_map_id!=&"fq_rochester" or router._transitioning or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec()>deadline:
			_check("normal menus enter Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:=MapContext.instance.active_map
	for i in 8:
		await tree.process_frame
	var traffic:=map.get_node_or_null("RochesterRoadTraffic")
	_check("ambient traffic exists on default Overworld",is_instance_valid(traffic))
	if not is_instance_valid(traffic):
		tree.quit(1)
		return
	var first:Dictionary=traffic.debug_snapshot()
	var visual_end:=Time.get_ticks_msec()+6000
	while not first.civilian_ready and Time.get_ticks_msec()<visual_end:
		await tree.process_frame
		first=traffic.debug_snapshot()
	print("Live traffic first: ",first)
	_check("ambient actors rendered after first tile publish",int(first.visible)>5 and int(first.visible)<=68)
	_check("each real model has eight batches and both share a global cap of 16 near cars",
		int(first.batches) in [16,17] and int(first.near)<=16)
	_check("both actual car models render as distant geometry by default",
		int(first.far_spectral)>0 and int(first.far_civilian)>0)
	var positions:Dictionary={}
	for actor:Dictionary in traffic._actors:
		positions[actor.id]=actor.pose
	var clock:=Time.get_ticks_msec()+4100
	while Time.get_ticks_msec()<clock:
		await tree.physics_frame
	var moving:=0
	var kept:=0
	var pavement_hits:=0
	var visible_lanes:=0
	var exclusions:Array[RID]=[]
	for item: AnimatableBody3D in traffic._contact:
		exclusions.append(item.get_rid())
	for actor:Dictionary in traffic._actors:
		var position:Vector3=actor.pose
		if positions.has(actor.id):
			kept+=1
			moving+=int(position.distance_to(positions[actor.id])>2.0)
		if position.distance_to(MapContext.instance.player.global_position)>520.0 or not map.ready_for_motion(position):
			continue
		visible_lanes+=1
		var query:=PhysicsRayQueryParameters3D.create(position+Vector3.UP*1.2,position-Vector3.UP*1.4,1,exclusions)
		var hit:=map.get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty() and "RochesterRoadCollider" in str(hit.collider.name):
			pavement_hits+=1
	print("Live traffic retained=%d moving=%d pavement=%d/%d"%[kept,moving,pavement_hits,visible_lanes])
	_check("vehicle IDs and travel survive driving simulation",kept>=12 and moving>=8)
	_check("ambient vehicles match loaded driveable pavement",visible_lanes>=8 and float(pavement_hits)/visible_lanes>=0.87)
	_check("validated site signals hold independently of visible fixtures",map._signal_network._routing_controls.size()>=20)
	if OS.get_environment("FQ_NATIVE_TRAFFIC_CAPTURE")=="1" and DisplayServer.get_name()!="headless":
		await _capture_live(map,traffic)
	tree.quit(0 if _fail==0 else 1)


func _capture_live(map:Node3D,traffic:Node3D)->void:
	var actor:Dictionary={}
	var nearest:=INF
	for candidate:Dictionary in traffic._actors:
		if not traffic._is_civilian(int(candidate.id)):
			continue
		var pos:Vector3=candidate.pose
		var d:=pos.distance_to(MapContext.instance.player.global_position)
		if d>510.0 or d>=nearest or not map.ready_for_motion(pos):
			continue
		nearest=d
		actor=candidate
	if actor.is_empty():
		return
	# Stable, production-runtime car and minted driver at a public game
	# intersection. Do not record any user session/saved persona.
	var at:Vector3=actor.pose
	var turn:Vector3=actor.heading
	var right:=Vector3(-turn.z,0,turn.x)
	var camera:=Camera3D.new()
	map.add_child(camera)
	camera.global_position=at+turn*6.8-right*4.3+Vector3.UP*2.5
	camera.look_at(at+turn*0.55+Vector3.UP*0.85,Vector3.UP)
	camera.fov=67.0
	camera.make_current()
	if traffic._driver_batch<0:
		traffic._mount_driver_batch()
	traffic._render(1.0,camera.global_position)
	var close_snapshot:Dictionary=traffic.debug_snapshot()
	print("Native close/matched geometry: ",close_snapshot)
	_check("native close view sees a distinct civilian body",int(close_snapshot.near_civilian)>0)
	if ResourceLoader.exists("res://ff27/data/rochester/rochester_driver.res"):
		_check("actual seated MakeHuman drivers render in nearby cabins",int(close_snapshot.drivers)>0)
		if int(close_snapshot.drivers)>0:
			var head_y:float=traffic.CIVILIAN_SEAT.y + traffic._layout[traffic._driver_batch].mesh.get_aabb().end.y * traffic._civilian_driver_scale
			var roof_y:float=traffic._layout[traffic._civilian_base].mesh.get_aabb().end.y
			_check("seated avatar fits below the civilian roof",head_y<roof_y-0.025 and head_y>1.26)
	tree_paused(true)
	for frame in 3:
		await RenderingServer.frame_post_draw
	var where:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	var shot:=get_viewport().get_texture().get_image()
	if shot.save_png(where+"/traffic-close.png")==OK:
		print("FQ_ROC traffic screenshot: ",where+"/traffic-close.png")
	camera.global_position=at+turn*34.0+right*10.5+Vector3.UP*6.0
	camera.look_at(at-turn*43.0+Vector3.UP*1.2,Vector3.UP)
	traffic._render(1.0,camera.global_position)
	for frame in 3:
		await RenderingServer.frame_post_draw
	shot=get_viewport().get_texture().get_image()
	if shot.save_png(where+"/traffic-street.png")==OK:
		print("FQ_ROC traffic screenshot: ",where+"/traffic-street.png")
	var on_a:=await _frame_sample()
	traffic.hide()
	var off:=await _frame_sample()
	traffic.show()
	var on_b:=await _frame_sample()
	print("Native traffic static-camera present intervals ms, on/off/on: ",[on_a,off,on_b],
		" final geometry: ",traffic.debug_snapshot())
	camera.global_position=at+turn*1.7-right*4.0+Vector3.UP*1.9
	camera.look_at(at+Vector3.UP*1.05,Vector3.UP)
	traffic._render(1.0,camera.global_position)
	for frame in 3:
		await RenderingServer.frame_post_draw
	shot=get_viewport().get_texture().get_image()
	if shot.save_png(where+"/traffic-cabin-side.png")==OK:
		print("FQ_ROC traffic cabin side: ",where+"/traffic-cabin-side.png")
	if OS.get_environment("FQ_TRAFFIC_MOVING_CAP")=="1":
		await _moving_capture(map,traffic,camera,at,turn,right,where)
	tree_paused(false)


func _moving_capture(_map:Node3D,traffic:Node3D,camera:Camera3D,at:Vector3,
		turn:Vector3,right:Vector3,where:String)->void:
	# Follow an arm-length camera at highway speeds through the live downtown
	# batches. The frame clock is measured, not the scripted 1/60 s step.
	# The same spatial sweep is replayed with the visuals hidden; even there the
	# simulation and instance transforms continue. This is not an all-region
	# streaming benchmark (the existing downtown tiles stay loaded).
	var repetitions:Array[Dictionary]=[]
	var identity_paints:Dictionary={}
	var consistent:=true
	for phase in 3:
		traffic.visible=phase!=1
		var intervals:=PackedFloat32Array()
		var initial_ids:Dictionary={}
		var previous_near:Dictionary={}
		var switched:Dictionary={}
		var shown := 0
		var previous_stamp:=Time.get_ticks_usec()
		for i in 282:
			var step:=float(i)/60.0
			var eye:=at+turn*(124.0-36.0*step)+right*8.0+Vector3.UP*2.0
			camera.global_position=eye
			camera.look_at(eye-turn*20.0+Vector3.UP*0.7)
			traffic.tick(1.0/60.0,eye)
			var active_ids:Dictionary={}
			for actor:Dictionary in traffic._actors:
				var id:=int(actor.id)
				active_ids[id]=true
				var paint_id:=int(actor.paint)*2+int(traffic._is_civilian(id))
				if identity_paints.has(id):
					consistent=consistent and (identity_paints[id]==paint_id)
				identity_paints[id]=paint_id
			if i==0:
				initial_ids=active_ids
			else:
				for id:int in traffic._near_ids:
					if initial_ids.has(id) and not previous_near.has(id):
						switched[id]=true
				for id:int in previous_near:
					if active_ids.has(id) and not traffic._near_ids.has(id):
						switched[id]=true
			previous_near=traffic._near_ids.duplicate()
			shown=maxi(shown,traffic._layout[0].visible_instance_count+
				traffic._layout[4].visible_instance_count+
				traffic._layout[traffic._civilian_base].visible_instance_count+
				traffic._layout[traffic._civilian_base+4].visible_instance_count)
			await RenderingServer.frame_post_draw
			var stamp:=Time.get_ticks_usec()
			if i>=42:
				intervals.append(float(stamp-previous_stamp)/1000.0)
			previous_stamp=stamp
			if i==206 and phase==2:
				get_viewport().get_texture().get_image().save_png(where+"/traffic-moving.png")
		intervals.sort()
		repetitions.append({"visible":phase!=1,"max_drawn":shown,"stable_lod_switch_ids":switched.size(),
			"median":intervals[intervals.size()/2],"p95":intervals[floori(0.95*(intervals.size()-1))],
			"over_33ms":_above_limit(intervals,33.33)})
	traffic.show()
	print("Native traffic 36 m/s camera sweep present intervals ms, on/off/on: ",repetitions)
	_check("moving camera verified consistent model/paint across stable traffic identities",consistent)
	_check("moving camera exercises real LOD switching on stable actors",
		int(repetitions[0].stable_lod_switch_ids)>0 and int(repetitions[2].stable_lod_switch_ids)>0)


func _above_limit(intervals:PackedFloat32Array,limit:float)->int:
	var count:=0
	for interval:float in intervals:
		count+=int(interval>limit)
	return count


func _frame_sample()->Dictionary:
	var intervals:=PackedFloat32Array()
	var preceding:=Time.get_ticks_usec()
	for i in 37:
		await RenderingServer.frame_post_draw
		var stamp:=Time.get_ticks_usec()
		if i>=8:
			intervals.append(float(stamp-preceding)/1000.0)
		preceding=stamp
	intervals.sort()
	return {"median":intervals[intervals.size()/2],"p95":intervals[floori(0.95*(intervals.size()-1))]}


func tree_paused(value:bool)->void:
	get_tree().paused=value
