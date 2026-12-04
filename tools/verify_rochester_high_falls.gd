## Boots the actual game and exercises its production landmark, physics and FX.
extends "res://tools/verify_festquest_rochester.gd"

const Falls = preload("res://ff27/scripts/rochester/rochester_high_falls.gd")
const LANDMARK_TILES := [Vector2i(-2,-4),Vector2i(-1,-4),Vector2i(-1,-5),Vector2i(0,-4)]


func _exercise()->void:
	var tree:=get_tree()
	var native:=DisplayServer.get_name()!="headless"
	if not native:
		Engine.physics_ticks_per_second=120
		Engine.time_scale=3.0
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var current:=tree.current_scene
	var router:=current.get_node("MapRouter") as MapRouter
	var controller:=current.get_node("OverworldController")
	var start:=Time.get_ticks_msec()
	while router._transitioning or router.current_map_id!=&"fq_rochester" or controller._booting:
		if Time.get_ticks_msec()-start>70_000:
			_check("normal Overworld boots with landmark",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	var avatar:CharacterBody3D=MapContext.instance.player
	var center:=Falls.bridge_at(0.5)
	avatar.global_position=center+Vector3.UP*1.1
	await _await_tiles(map)
	if not _all_tiles(map):
		_check("all landmark tiles loaded",false)
		tree.quit(1)
		return
	_validate_visual_and_fx(map)
	_validate_source(map)
	_verify_flow_in_front(map)
	_validate_deck(map,avatar)
	if native:
		await _captures(current,map,avatar)
	else:
		await _walk(map,avatar)
	tree.quit(0 if _fail==0 else 1)


func _all_tiles(map:Node3D)->bool:
	for tile:Vector2i in LANDMARK_TILES:
		if not map._loaded.has(tile):
			return false
	return true


func _await_tiles(map:Node3D)->void:
	for i in 1200:
		await get_tree().physics_frame
		if i>=8 and _all_tiles(map):
			return


func _validate_visual_and_fx(map:Node3D)->void:
	var curtains:=0
	var shared_water:=0
	var spray_count:=0
	var particles:=0
	var spans:=0
	for tile:Vector2i in LANDMARK_TILES:
		var root:Node3D=map._loaded[tile]
		var runs:=root.get_node_or_null("RochesterHighFallsCurtain") as MeshInstance3D
		var body:=root.get_node_or_null("RochesterHighFallsWaterBody") as MeshInstance3D
		var truss:=root.get_node_or_null("RochesterPontDeRennesTruss") as MeshInstance3D
		var mist:=root.get_node_or_null("RochesterGeneseeVampiratesFoam")
		if runs!=null and runs.mesh!=null and runs.get_meta("water_span_m")==Vector2(Falls.LOWER,Falls.UPPER):
			curtains+=1
		if body!=null and body.material_override==WaterSurface.material():
			shared_water+=1
		if truss!=null and truss.mesh!=null and truss.get_meta("span_count",0)==6:
			spans+=1
		if mist!=null:
			for child:Node in mist.get_children():
				if child is CPUParticles3D and child.material_override.albedo_texture==OceanFog.soft_circle_texture():
					spray_count+=1
					particles+=child.amount
	_check("curtain covers both tiles, with shared water underneath and a bounded cascade height",curtains==2 and shared_water==2 and absf(Falls.UPPER-Falls.LOWER-28.70)<0.01)
	_check("uses the existing Vampirates foam sprite on four emitters (152 maximum particles)",spray_count==4 and particles==152)
	_check("six-span truss across all three deck tiles",spans==3)


func _validate_source(map:Node3D)->void:
	var raw:=FileAccess.get_file_as_bytes(map.GIS_PATH).decompress_dynamic(map.MAX_GIS_BYTES,FileAccess.COMPRESSION_GZIP).get_string_from_utf8()
	var pack:Dictionary=JSON.parse_string(raw)
	var scoped:=0
	var leftover:=0
	var kept:=0
	var model:=Falls.new()
	for rows:Array in pack.roads.values():
		for row:Array in rows:
			scoped+=int(model.replaces_road(row))
	for rows:Array in map._roads.values():
		for row:Array in rows:
			if model.replaces_road(row):
				leftover+=1
			elif str(row[7])=="Platt Street":
				kept+=1
	_check("all seven drive fragments that cross the footbridge are suppressed; other Platt Street roads remain",
		scoped==7 and leftover==0 and kept>5)


func _verify_flow_in_front(map:Node3D)->void:
	var clear:=0
	var comparable:=0
	var rock_in_front:=0
	for x:float in [-44.0,-31.0,-18.0,13.0,27.0,33.0]:
		var id:=Vector2i(-1 if x<0.0 else 0,-4)
		var tile:Node3D=map._loaded[id]
		var cliff:=tile.get_node("RochesterHighFallsBedrock") as MeshInstance3D
		var curtain:=tile.get_node("RochesterHighFallsCurtain") as MeshInstance3D
		var lip:=Falls.lip_z_at(x)
		for y:float in [130.0,136.0,141.0]:
			var a:=Vector3(x,y,lip-19.0)
			var b:=Vector3(x,y,lip+8.0)
			var water:=_first_on_mesh(curtain,a,b)
			var rock:=_first_on_mesh(cliff,a,b)
			comparable+=int(is_finite(rock))
			clear+=int(is_finite(water) and water<rock)
			rock_in_front+=int(is_finite(rock) and rock<=water)
	_check("all 18 main curtain probes reach water without occlusion (%d/18)"%clear,clear==18)
	_check("sampled bedrock does not poke through the waterfall (%d overlaps tested)"%comparable,
		comparable>=6 and rock_in_front==0)
	var dry:=0
	for x:float in [-197.0,-115.0,-75.0,-54.0,41.0,55.0]:
		var id:=Vector2i(-1 if x<0.0 else 0,-4)
		var tile:Node3D=map._loaded[id]
		var curtain:=tile.get_node("RochesterHighFallsCurtain") as MeshInstance3D
		var lip:=Falls.lip_z_at(x)
		var a:=Vector3(x,135.0,lip-19.0)
		var b:=Vector3(x,135.0,lip+8.0)
		dry+=int(not is_finite(_first_on_mesh(curtain,a,b)))
	_check("defined dry banks have no translucent sheet (%d/6)"%dry,dry==6)


func _first_on_mesh(instance:MeshInstance3D,a:Vector3,b:Vector3)->float:
	var arrays:=instance.mesh.surface_get_arrays(0)
	var pos:PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
	var idx:PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
	var best:=INF
	for i in range(0,idx.size(),3):
		var hit:Variant=Geometry3D.segment_intersects_triangle(a,b,instance.to_global(pos[idx[i]]),
			instance.to_global(pos[idx[i+1]]),instance.to_global(pos[idx[i+2]]))
		if hit!=null:
			best=minf(best,a.distance_to(hit))
	return best


func _validate_deck(map:Node3D,avatar:CharacterBody3D)->void:
	var deck_hits:=0
	var pier_hits:=0
	var dry_path:=Falls.WEST.distance_to(Falls.EAST)-Falls.HEAD_M-Falls.TAIL_M
	for i in range(1,42):
		var p:=Falls.bridge_at(float(i)/42.0)
		var q:=PhysicsRayQueryParameters3D.create(p+Vector3.UP*0.43,p-Vector3.UP*0.31,1,[avatar.get_rid()])
		q.hit_back_faces=false
		var hit:=map.get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty() and hit.collider.is_in_group("rochester_pont_de_rennes") and absf(hit.position.y-p.y)<0.025:
			deck_hits+=1
	for i in range(1,Falls.SPANS):
		var d:=lerpf(Falls.HEAD_M,Falls.HEAD_M+dry_path,float(i)/Falls.SPANS)
		var p:=Falls.bridge_at(d/Falls.WEST.distance_to(Falls.EAST))
		var q:=PhysicsRayQueryParameters3D.create(p-Vector3.UP*2.0,p-Vector3.UP*6.0,1,[avatar.get_rid()])
		q.hit_back_faces=false
		var hit:=map.get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty() and hit.collider.is_in_group("rochester_pont_de_rennes"):
			pier_hits+=1
	_check("actual walking surface stays contiguous over all tile and grade boundaries (%d/41)"%deck_hits,deck_hits==41)
	_check("the five physical pier tops support the six metal spans (%d/5)"%pier_hits,pier_hits==5)


func _walk(map:Node3D,avatar:CharacterBody3D)->void:
	var along:=Falls.WEST.direction_to(Falls.EAST)
	var side:=Vector2(-along.y,along.x)
	# Start on the imported street before the west deck tie, pass the car
	# bollards and continue onto the original road past the east deck tie.
	var arrival:=Falls.WEST-along*4.0
	avatar.global_position=Vector3(arrival.x,map._deck_height(arrival,0.0,"Platt Street")+0.8,arrival.y)
	avatar.velocity=Vector3.ZERO
	for i in 16:
		await get_tree().physics_frame
	avatar.camera_gimbal.global_rotation.y=atan2(-along.x,-along.y)
	Input.action_press("move_forward")
	var ticks:=0
	var grounded:=0
	var side_max:=0.0
	var distance:=-4.0
	var len:=Falls.WEST.distance_to(Falls.EAST)
	while ticks<20_000 and distance<len+3.0:
		await get_tree().physics_frame
		var xy:=Vector2(avatar.global_position.x,avatar.global_position.z)-Falls.WEST
		distance=xy.dot(along)
		side_max=maxf(side_max,absf(xy.dot(side)))
		grounded+=int(avatar.is_on_floor())
		ticks+=1
		if side_max>4.0 or avatar.global_position.y<143.0:
			break
	Input.action_release("move_forward")
	_check("real avatar walks Browns Race to Cataract Street (%.1f/%.1fm, %d/%d grounded, %.2fm sideways)"%
		[distance,len,grounded,ticks,side_max],ticks>0 and distance>=len+3.0 and grounded>=ticks*0.97 and side_max<1.0)


func _captures(current:Node,map:Node3D,avatar:CharacterBody3D)->void:
	var scratch:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	var clock:=current.get_node("DayNightCycle") as DayNightCycle
	clock.set_time_paused(true)
	clock.skip_to_phase(&"noon")
	clock.set_fog_enabled(false)
	avatar.hide()
	avatar.set_physics_process(false)
	var camera:=Camera3D.new()
	camera.fov=62
	map.add_child(camera)
	var eye:=Falls.bridge_at(0.45)+Vector3.UP*2.45
	var shots:=[
		["high-falls-lookout",eye,Vector3(-38,137,-927)],
		["high-falls-gorge",Vector3(-163,178,-1275),Vector3(-111,137,-1036)],
		["high-falls-bank",Vector3(-16,128,-1007),Vector3(-55,137,-916)],
		["high-falls-truss-side",Vector3(-31,136,-1046),Vector3(-218,142,-1077)],
	]
	var images:Array[String]=[]
	var wanted:=OS.get_environment("FQ_HIGH_FALLS_VIEWS").split(",",false)
	for s:Array in shots:
		if not wanted.is_empty() and not wanted.has(str(s[0])):
			continue
		camera.global_position=s[1]
		camera.look_at(s[2])
		camera.make_current()
		for i in 70:
			await RenderingServer.frame_post_draw
			if i>18 and map._queue.is_empty():
				break
		var path:=scratch+"/"+str(s[0])+".png"
		var good:=get_viewport().get_texture().get_image().save_png(path)==OK
		if good:
			images.append(path)
		_check("native capture "+str(s[0]),good)
	_check("at least one requested native High Falls view rendered",not images.is_empty())
	var result:=FileAccess.open(scratch+"/result.json",FileAccess.WRITE)
	result.store_string(JSON.stringify({"images":images,"failures":_fail,"resolution":str(get_viewport().get_visible_rect().size)},"  "))
	result.close()
