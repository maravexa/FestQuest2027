## Isolated production map sound-wall release check. FQ_ROCHESTER_CAPTURE=1
## adds real Forward+ cabin-height and aerial captures when run non-headless.
extends "res://tools/verify_festquest_rochester_waypoints.gd"

const Walls = preload("res://ff27/scripts/roads/rochester_noise_walls.gd")
const Bank = preload("res://ff27/scripts/roads/rochester_shoulder_banks.gd")


func _exercise() -> void:
	var tree:=get_tree()
	var deadline:=Time.get_ticks_msec()+195000
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var shell:=tree.current_scene
	var router:=shell.get_node("MapRouter") as MapRouter
	while router.current_map_id!=&"fq_rochester" or router._transitioning or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec()>deadline:
			_check("production title enters Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	# Like the cooked pin contract, isolate the unrelated full-city DOT
	# diagnostic so shutdown does not wait on an uncancelled audit worker.
	var nav:CanvasLayer=map.get_node("RochesterNavigation")
	nav._minimap._audit_gate=Callable()
	nav._map_view._audit_gate=Callable()
	map.set_process(false)
	var bank:=Bank.new()
	bank.initialize(Vector2i(10000,10000),16,PackedVector3Array(),map._grade)
	var cells:Array[Vector2i]=[]
	var ground_probes:Array[Dictionary]=[]
	for key:String in map._noise_walls._tiles:
		var xz:=key.split(",")
		var tile:=Vector2i(int(xz[0]),int(xz[1]))
		cells.append(tile)
		if not map._loaded.has(tile):
			await map._load_tile(tile,false)
		var runs:Array=map._noise_walls._tiles[key]
		for run:Dictionary in runs:
			var points:Array=run.frames
			# Include tile-entry seams and sample real terrain, not source height.
			for i in range(1,points.size(),5):
				var a:Array=points[i-1]
				var b:Array=points[i]
				var p:=Walls.fitted_station(run.id,Vector2(a[0],a[1])).lerp(Walls.fitted_station(run.id,Vector2(b[0],b[1])),0.5)
				var normal:=Vector2(a[3],a[4]).lerp(Vector2(b[3],b[4]),0.5).normalized()
				ground_probes.append({"p":p,"y":bank.sample(p),"normal":normal,"tile":tile})
	await tree.physics_frame
	await tree.physics_frame
	var metres:=0.0
	var screened:=0.0
	var fitted:=0.0
	var panels:=0
	var caps:=0
	var triangles:=0
	var missing:=0
	var ignore_walls:Array[RID]=[]
	for tile:Vector2i in cells:
		var block:Node3D=map._loaded.get(tile)
		var info:Dictionary=block.get_meta(&"rochester_noise_walls",{}) if block else {}
		if info.is_empty():
			missing+=1
			continue
		metres+=float(info.metres)
		screened+=float(info.screened_m)
		fitted+=float(info.fitted_m)
		panels+=int(info.pilasters)
		caps+=int(info.caps)
		if float(info.screened_m)>0.0:
			print("SOUND_WALL_CONFLICT ",tile," ",JSON.stringify(info.obstructions))
		var mesh:=block.get_node_or_null("RochesterSoundWalls") as MeshInstance3D
		if mesh!=null:
			triangles+=mesh.mesh.get_faces().size()/3
			var body:=block.get_node_or_null("RochesterSoundWallCollider") as StaticBody3D
			if body!=null:
				ignore_walls.append(body.get_rid())
		else:
			missing+=1
	var query:=PhysicsRayQueryParameters3D.new()
	query.collision_mask=1
	var hits:=0
	var obstructed:=0
	var floor_test:=PhysicsRayQueryParameters3D.new()
	floor_test.collision_mask=1
	floor_test.exclude=ignore_walls
	for probe:Dictionary in ground_probes:
		var n:Vector2=probe.normal
		var p:Vector2=probe.p
		var mid:=Vector3(p.x,float(probe.y)+2.0,p.y)
		var direction:=Vector3(n.x,0,n.y)
		query.from=mid+direction*.64
		query.to=mid-direction*.64
		var hit:=map.get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty() and hit.collider.is_in_group(&"rochester_sound_wall"):
			hits+=1
		# Exclude walls but not adjacent tile-owned pavement. Sampling the
		# entire wall height detects road decks crossing from another tile.
		for side:float in [-0.19,0.0,0.19]:
			floor_test.from=mid+direction*side+Vector3.UP*1.95
			floor_test.to=mid+direction*side-Vector3.UP*2.025
			var intrusion:=map.get_world_3d().direct_space_state.intersect_ray(floor_test)
			if not intrusion.is_empty() and intrusion.collider.is_in_group(&"rochester_road_surface"):
				obstructed+=1
	var result:={"m":metres,"blocked_m":screened,"fitted_m":fitted,"tiles":cells.size(),"missing":missing,
		"wall_triangles":triangles,"panels":panels,"caps":caps,"probes":ground_probes.size(),
		"wall_hits":hits,"crossing_pavement_probes":obstructed,"pavement_probes":ground_probes.size()*3}
	_check("both source alignments mount in 12 production tiles with five runs",cells.size()==12 and missing==0 and caps==10)
	_check("2.607 km follows mapped shoulders without blocking road triangles",absf(metres-2606.878)<.05 and screened==0.0 and obstructed==0)
	_check("real side collision works with a bounded single batch per tile",hits==ground_probes.size() and triangles<13000)
	print("ROCHESTER_SOUND_WALLS ",JSON.stringify(result))
	var proof:=FileAccess.open(OS.get_environment("FQ_CONTRACT_USER_ROOT").path_join("sound-walls.json"),FileAccess.WRITE)
	if proof!=null:
		proof.store_string(JSON.stringify(result,"  "))
	if DisplayServer.get_name()!="headless" and OS.get_environment("FQ_ROCHESTER_CAPTURE")=="1":
		await _capture_walls(shell,map,bank)
	tree.quit(0 if _fail==0 else 1)


func _capture_walls(shell:Node,map:Node3D,bank:RefCounted)->void:
	var c:=Camera3D.new()
	map.add_child(c)
	c.fov=66.0
	var clock:=shell.get_node("DayNightCycle") as DayNightCycle
	clock.set_time_paused(true)
	clock.skip_to_phase(&"noon")
	for item:Array in [
		["i490-sound-walls-aerial",Vector2(1890.0,1274.0),Vector3(63.0,115.0,-91.0),Vector3.ZERO],
		["i490-sound-walls-at-road",Vector2(1840.0,1285.2),Vector3(0.0,2.45,4.2),Vector3(46.0,2.1,11.0)]
	]:
		var p:Vector2=item[1]
		var datum:=Vector3(p.x,maxf(bank.sample(p),map._deck_height(p,0.0,"I-490")),p.y)
		c.global_position=datum+Vector3(item[2])
		c.look_at(datum+Vector3(item[3]))
		c.make_current()
		for i in 12:
			await RenderingServer.frame_post_draw
		await _capture_waypoint(item[0])
