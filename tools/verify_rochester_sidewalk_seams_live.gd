## Check the shipped, streamed sidewalk collider on both sides of two audited seams.
extends "res://tools/verify_festquest_rochester.gd"

const CASES: Array = [
	["State Street", "437629982", Vector2(-193.57,-627.93), Vector2i(-1,-3)],
	["Thurston Road", "437637589", Vector2(-3153.71,1792.0), Vector2i(-13,6)],
	["Abbottsford Drive near port", "437626207", Vector2(-8703.71,-2463.81), Vector2i(-34,-10)],
	["Abbottsford Drive tile seam", "437626207", Vector2(-8704.0,-2463.91), Vector2i(-34,-10)],
]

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
	var cutoff:=Time.get_ticks_msec()+160000
	while router.current_map_id!=&"fq_rochester" or router._transitioning or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec()>cutoff:
			_check("launch Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	var player:CharacterBody3D=MapContext.instance.player
	player.set_physics_process(false)
	var reports:Array=[]
	var clock:=shell.get_node_or_null("DayNightCycle") as DayNightCycle
	if is_instance_valid(clock):
		clock.set_time_paused(true)
		clock.skip_to_phase(&"noon")
	for item:Array in CASES:
		var p:Vector2=item[2]
		var tile:Vector2i=item[3]
		var at:=Vector3(p.x,map.elevation_at(p.x,p.y)+2.0,p.y)
		player.global_position=at
		var row:Array=[]
		var start:=false
		for r:Array in map._roads.get("%d,%d"%[tile.x,tile.y],[]):
			if str(r[9])!=item[1]:
				continue
			if Vector2(r[0],r[1]).distance_to(p)<.013 or Vector2(r[2],r[3]).distance_to(p)<.013:
				row=r
				start=Vector2(r[0],r[1]).distance_to(p)<.013
				break
		_check("exact named source port "+str(item[0]),not row.is_empty())
		if row.is_empty():
			continue
		var port:Dictionary=map._road_topology.port(row,start)
		var owned_tiles:Array[Vector2i]=[]
		for leg:Dictionary in port.legs:
			owned_tiles.append(Vector2i(int(str(leg.tile).get_slice(",",0)),int(str(leg.tile).get_slice(",",1))))
		if str(item[0]).begins_with("Abbottsford"):
			for neighbor:Vector2i in [Vector2i(-34,-10),Vector2i(-35,-10)]:
				if not owned_tiles.has(neighbor):
					owned_tiles.append(neighbor)
		cutoff=Time.get_ticks_msec()+80000
		while not (map.ready_for_motion(at) and _mounted(map,owned_tiles)):
			if Time.get_ticks_msec()>cutoff:
				_check("settled world and bordering tiles "+str(item[0]),false)
				tree.quit(1)
				return
			await tree.process_frame
		for i in 4:
			await tree.physics_frame
		var world:=map.get_world_3d().direct_space_state
		if str(item[0]).begins_with("Abbottsford"):
			var ab:=_abbottsford(world)
			reports.append({"road":item[0],"cross_tile":port.tile_seam,"chord_hits":ab[0],
				"chord_probes":ab[1],"pavement_hits":ab[2],"pavement_probes":ab[3]})
			_check("Abbottsford inside bank walk true through short chord and across the tile",ab[0]==ab[1])
			_check("Abbottsford through travel surface stays free of curb and walk",ab[2]==ab[3])
			if OS.get_environment("FQ_SIDEWALK_CAPTURE")=="1" and DisplayServer.get_name()!="headless" and port.tile_seam:
				await _capture(map,Vector3(p.x,170.32,p.y),str(item[0]))
			continue
		var samples:=0
		var miss:=0
		var bench:=0
		var buried:=0
		var absent:Array=[]
		# Use the two exact street directions to trace the actual sidewalk
		# across the join. Do not use a terrain hit as a walk hit.
		for leg:Dictionary in port.legs:
			var ar:Array=map._sample_production_sections(leg.row)
			var edge:Dictionary=ar[0 if leg.start else -1]
			var nearby:Dictionary=ar[1 if leg.start else -2]
			var run:Vector2=Vector2(edge.mid.x,edge.mid.z).direction_to(Vector2(nearby.mid.x,nearby.mid.z))
			for side:int in [1,-1]:
				var v:Vector3=edge.left if side==1 else edge.right
				var n:Vector3=edge.right if side==1 else edge.left
				var out:=Vector2(v.x-n.x,v.z-n.z).normalized()
				for dist:float in [.018,.06,.14,.23]:
					for off:float in [.62,.86,1.12]:
						var point:=Vector2(v.x,v.z)+run*dist+out*off
						var collider:=_ray(world,point,v.y)
						samples+=1
						if collider[0]!="RochesterNetworkSidewalkCollider":
							var obstruction:bool=collider.has("RochesterNetworkSidewalkCollider")
							buried+=int(obstruction)
							# A seam joins at full width; past that seam the short
							# approach may legitimately narrow into a corner/keepout.
							# A sidewalk buried anywhere we probe still fails.
							var near_port:=dist<=.061
							miss+=int(near_port or obstruction)
							bench+=int(not near_port and not obstruction)
							absent.append([side,dist,off,point.x,point.y,collider])
		reports.append({"road":item[0],"ray_count":samples,"misses":miss,"outer_approach_probes_off_walk":bench,"buried_walk":buried,"details":absent,"cross_tile":port.tile_seam})
		_check("streamed sidewalk collision across "+str(item[0]),samples>=48 and miss==0)
		if OS.get_environment("FQ_SIDEWALK_CAPTURE")=="1" and DisplayServer.get_name()!="headless":
			var frame:Dictionary=map._sample_production_sections(row)[0 if start else -1]
			await _capture(map,frame.mid,str(item[0]))
	print("FQ_SIDEWALK_LIVE ",JSON.stringify({"sites":reports,"failures":_fail}))
	tree.quit(0 if _fail==0 else 1)

func _capture(map:Node3D,point:Vector3,label:String)->void:
	var old:=get_viewport().get_camera_3d()
	var camera:=Camera3D.new()
	map.add_child(camera)
	camera.global_position=point+Vector3(7.,12.,-7.)
	camera.look_at(point,Vector3.UP)
	camera.fov=62.
	camera.make_current()
	for i in 6:
		await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OS.get_environment("FQ_CONTRACT_USER_ROOT").path_join(label.to_snake_case()+".png"))
	old.make_current()
	camera.queue_free()

func _mounted(map:Node3D,tiles:Array[Vector2i])->bool:
	if tiles.is_empty():
		return false
	for tile:Vector2i in tiles:
		if not map._loaded.has(tile):
			return false
	return true

func _ray(world:PhysicsDirectSpaceState3D,p:Vector2,y:float)->Array[String]:
	var query:=PhysicsRayQueryParameters3D.create(Vector3(p.x,y+1.20,p.y),Vector3(p.x,y-.5,p.y))
	var names:Array[String]=[]
	var skip:Array[RID]=[]
	for _i in range(8):
		query.exclude=skip
		var hit:=world.intersect_ray(query)
		if hit.is_empty() or not is_instance_valid(hit.collider):
			break
		var found:=str(hit.collider.name)
		names.append(found)
		if found=="RochesterNetworkSidewalkCollider":
			break
		skip.append(hit.rid)
	if names.is_empty():
		names.append("no_collision")
	return names


func _abbottsford(world:PhysicsDirectSpaceState3D)->Vector4i:
	# Exact rails from the baseline road, independent of the sidewalk mesh.
	var rail_a:=Vector2(-8705.261,-2459.902)
	var rail_b:=Vector2(-8705.346,-2459.931)
	var tangent:=rail_a.direction_to(rail_b)
	var normal:=Vector2(tangent.y,-tangent.x)
	var hits:=Vector4i.ZERO
	for d:float in [-.045,-.02,.01,.025,.045,.065,.08,.105,.13]:
		for side:float in [.48,.67,.85,1.02,1.28,1.54]:
			var p:=rail_a+tangent*d+normal*side
			var actual:=_ray(world,p,170.30)
			hits.x+=int(actual[0]=="RochesterNetworkSidewalkCollider")
			hits.y+=1
		for side:float in [.35,1.0,2.0]:
			var p:=rail_a+tangent*d-normal*side
			var actual:=_ray(world,p,170.30)
			hits.z+=int(actual[0]=="RochesterRoadCollider")
			hits.w+=1
	return hits
