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
	print("Live traffic first: ",first)
	_check("ambient actors rendered after first tile publish",int(first.visible)>5 and int(first.visible)<=68)
	_check("ambient traffic uses fixed draw batches",int(first.batches)==7)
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
	camera.global_position=at+turn*8.6+right*4.6+Vector3.UP*3.2
	camera.look_at(at+turn*0.55+Vector3.UP*0.85,Vector3.UP)
	camera.fov=67.0
	camera.make_current()
	traffic._render(1.0,camera.global_position)
	tree_paused(true)
	for frame in 3:
		await RenderingServer.frame_post_draw
	var shot:=get_viewport().get_texture().get_image()
	var where:=OS.get_environment("FQ_CONTRACT_USER_ROOT")+"/traffic-street.png"
	if shot.save_png(where)==OK:
		print("FQ_ROC traffic screenshot: ",where)
	tree_paused(false)


func tree_paused(value:bool)->void:
	get_tree().paused=value
