## Private native capture from the real menu and live downtown simulation.
## No fixture stage substitutes for the city or any character.
extends "res://tools/verify_festquest_rochester.gd"

func _exercise() -> void:
	if DisplayServer.get_name()=="headless":
		get_tree().quit(2)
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
	var until:=Time.get_ticks_msec()+150000
	while router.current_map_id!=&"fq_rochester" or router._transitioning or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec()>until:
			_check("ordinary menu starts Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:=MapContext.instance.active_map
	var player:=MapContext.instance.player
	var walkers:Node3D=map.get_node_or_null("RochesterAmbientPedestrians")
	var traffic:Node3D
	var selection: Node3D
	until=Time.get_ticks_msec()+36000
	while Time.get_ticks_msec()<until:
		await tree.physics_frame
		traffic=map.get_node_or_null("RochesterRoadTraffic")
		selection=_find_actor(walkers,player.global_position)
		if selection!=null and map._distant_roads_ribbons>34000 and is_instance_valid(traffic) and int(traffic.debug_snapshot().visible)>0:
			break
	_check("real creator pedestrians active in real street scene",is_instance_valid(selection)
		and int(walkers.render_stats().active)>=4)
	_check("real NPC vehicle batches active",is_instance_valid(traffic) and int(traffic.debug_snapshot().visible)>0)
	_check("far terrain fallback baked from full runtime road catalog",map._distant_roads_ribbons>34000)
	if _fail>0:
		tree.quit(1)
		return
	var cam:=Camera3D.new()
	map.add_child(cam)
	var target:=selection.global_position+Vector3.UP*0.88
	var eye:=_camera_eye(map,target,selection)
	cam.position=eye
	cam.look_at(target,Vector3.UP)
	cam.fov=57.0
	cam.make_current()
	tree.paused=true
	for f in 4:
		await RenderingServer.frame_post_draw
	var path:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	var portrait_image:=get_viewport().get_texture().get_image()
	_check("native active-pedestrian street view saved",portrait_image.save_png(path+"/creator-pedestrian-in-rochester.png")==OK)
	var point:=Vector2(player.global_position.x,player.global_position.z)
	# Orthographic width depends on size, not altitude. Keep the diagnostic
	# camera below the kilometre-scale haze; freeze atmosphere for both samples.
	cam.position=Vector3(point.x,760,point.y)
	var environment:=get_viewport().world_3d.environment
	if is_instance_valid(environment):
		environment.fog_enabled=false
		environment.volumetric_fog_enabled=false
	cam.look_at(Vector3(point.x,120,point.y),Vector3.FORWARD)
	cam.projection=Camera3D.PROJECTION_ORTHOGONAL
	cam.size=3800.0
	cam.far=4900.0
	var far:ShaderMaterial=map._distant_ground_material
	far.set_shader_parameter("distant_roads_ready",false)
	for f in 4:
		await RenderingServer.frame_post_draw
	var off:=get_viewport().get_texture().get_image()
	far.set_shader_parameter("distant_roads_ready",true)
	for f in 4:
		await RenderingServer.frame_post_draw
	var on:=get_viewport().get_texture().get_image()
	var changed:=0
	for x in range(15,on.get_width()-15,10):
		for y in range(15,on.get_height()-15,10):
			if (Vector3(on.get_pixel(x,y).r,on.get_pixel(x,y).g,on.get_pixel(x,y).b)-
					Vector3(off.get_pixel(x,y).r,off.get_pixel(x,y).g,off.get_pixel(x,y).b)).length()>0.045:
				changed+=1
	_check("beyond streamed geometry, road albedo is visible in matched A/B (%d sampled pixels)"%changed,changed>75)
	_check("native wide road network saved",on.save_png(path+"/far-road-network.png")==OK)
	off.save_png(path+"/far-road-network-without-atlas.png")
	var report:=FileAccess.open(path+"/result.json",FileAccess.WRITE)
	if report:
		report.store_string(JSON.stringify({"street_creator_actor":selection.name,"walker_counts":walkers.render_stats(),
			"traffic_counts":traffic.debug_snapshot(),"distant_road_ribbons":map._distant_roads_ribbons,
			"changed_pixels_by_stride_10":changed,"failures":_fail}))
		report.close()
	tree.quit(0 if _fail==0 else 1)


func _find_actor(walkers:Node3D,origin:Vector3)->Node3D:
	if not is_instance_valid(walkers):
		return null
	var best:Node3D
	var distance:=INF
	for row:Dictionary in walkers._actors.values():
		var view: Node3D=row.get("view")
		if not is_instance_valid(view): continue
		var node:Node3D=row.node
		var d:=node.global_position.distance_to(origin)
		if d<distance:
			best=node
			distance=d
	return best


func _camera_eye(map:Node3D,target:Vector3,actor:Node3D)->Vector3:
	for angle:float in [0.65,-0.72,2.0,-2.0,3.14]:
		var front:=(-actor.global_basis.z).rotated(Vector3.UP,angle)
		var point:=target+front*4.4+Vector3.UP*0.66
		var q:=PhysicsRayQueryParameters3D.create(point,target,1)
		if map.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			return point
	return target+Vector3(0,1.2,4.1)
