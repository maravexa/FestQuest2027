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
	while first.batches==0 and Time.get_ticks_msec()<visual_end:
		await tree.process_frame
		first=traffic.debug_snapshot()
	print("Live traffic first: ",first)
	_check("ambient actors rendered after first tile publish",int(first.visible)>5 and int(first.visible)<=68)
	_check("ambient traffic uses eight real-car batches plus at most one driver batch",
		int(first.batches) in [8,9] and int(first.near)<=16)
	_check("distant traffic uses actual decimated car geometry by default",int(first.far)>0)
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
	if traffic._layout.size()==8:
		traffic._mount_driver_batch()
	traffic._render(1.0,camera.global_position)
	var close_snapshot:Dictionary=traffic.debug_snapshot()
	print("Native close/matched geometry: ",close_snapshot)
	_check("native close camera sees actual near bodies",int(close_snapshot.near)>0)
	if ResourceLoader.exists("res://ff27/data/rochester/rochester_driver.res"):
		_check("actual seated MakeHuman drivers render in nearby cabins",int(close_snapshot.drivers)>0)
		if int(close_snapshot.drivers)>0:
			var head_y:float=traffic.DRIVER_SEAT.y + traffic._layout[8].mesh.get_aabb().end.y * traffic._driver_scale
			_check("seated avatar head fits below actual car roof surface",head_y<1.31)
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
	var full_pack:=load("res://ff27/assets/vehicles/rochester_sedan/rochester_sedan.tscn") as PackedScene
	var full:=full_pack.instantiate() as Node3D
	map.add_child(full)
	var full_basis:=Basis.looking_at(turn,Vector3.UP).scaled_local(Vector3(1.09,1.12,1.16))
	full.global_transform=Transform3D(full_basis,at+Vector3.UP*0.237)
	camera.global_position=at+turn*6.8-right*4.3+Vector3.UP*2.5
	camera.look_at(at+turn*0.55+Vector3.UP*0.85,Vector3.UP)
	traffic.hide()
	for frame in 3:
		await RenderingServer.frame_post_draw
	shot=get_viewport().get_texture().get_image()
	if shot.save_png(where+"/traffic-full-source.png")==OK:
		print("FQ_ROC matched source reference: ",where+"/traffic-full-source.png")
	tree_paused(false)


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
