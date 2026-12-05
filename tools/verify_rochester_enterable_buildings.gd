## Production Overworld fixture, with an optional native screenshot output.
extends "res://tools/verify_festquest_rochester.gd"

const Kit := preload("res://ff27/scripts/rochester/rochester_enterable_buildings.gd")
const Access := preload("res://ff27/scripts/rochester/rochester_building_access.gd")
const Focus := [Vector2(2289,523),Vector2(1821,-1119),Vector2(-2750,-1031)]
const CaptureRoot: String = "FQ_BUILDING_CAPTURE"
var _found:Dictionary={}


func _exercise()->void:
	var tree:=get_tree()
	var began:=Time.get_ticks_msec()
	# A real scene loads the same autoload context as Rochester. This small
	# subset is useful for quickly checking syntax, seeded selection and path rejection.
	_check_art_inputs()
	if OS.get_environment("FQ_BUILDING_FIXTURE_ONLY")=="1":
		tree.quit(0 if _fail==0 else 1)
		return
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
			_check("production Rochester ready",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	var player:CharacterBody3D=MapContext.instance.player
	player.set_physics_process(false)
	var first_spawn:=Time.get_ticks_msec()-began
	var capture:=OS.get_environment(CaptureRoot)
	if capture=="1":
		capture=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	for i in Focus.size():
		if OS.get_environment("FQ_BUILDING_WAREHOUSE_ONLY")=="1" and i<2:
			continue
		var began_site:=Time.get_ticks_msec()
		var target:Vector2=Focus[i]
		if not await _region(map,player,target,tree):
			_check("district tile publication %d"%i,false)
			continue
		var sites:=0
		var max_shapes:=0
		var streamed:={}
		var choices:={}
		for tile:Node3D in map._loaded.values():
			var body:=tile.get_node_or_null("RochesterEnterableBuildingCollider")
			var plans:Array=tile.get_meta(&"rochester_building_plans",[])
			sites+=plans.size()
			if body:
				max_shapes=maxi(max_shapes,body.get_child_count())
			for site:Dictionary in plans:
				if not str(site.id).begins_with("footprint_"):
					continue
				streamed[site.family]=1+int(streamed.get(site.family,0))
				if not choices.has(site.family) or Vector2(site.center).distance_to(target)<Vector2(choices[site.family].site.center).distance_to(target):
					choices[site.family]={"site":site,"tile":tile}
		print("FQ_ENTERABLE region=",i," lots=",sites," source_family_counts=",streamed," max_shapes_per_tile=",max_shapes,
			" stream_ms=",Time.get_ticks_msec()-began_site)
		for family:StringName in choices:
			if OS.get_environment("FQ_BUILDING_SINGLE_WALK")=="1" and family!=&"victorian":
				continue
			if _found.has(family):
				continue
			var pick:Dictionary=choices[family]
			var tile:Node3D=pick.tile
			var site:Dictionary=pick.site
			_found[family]=await _try_site(map,player,tile,site,tree,capture)
		if OS.get_environment("FQ_BUILDING_SINGLE_WALK")=="1":
			break
	if OS.get_environment("FQ_BUILDING_WAREHOUSE_ONLY")=="1":
		await _clean_exit(tree,0 if _found.get(&"big_box",false) and _fail==0 else 1)
		return
	if OS.get_environment("FQ_BUILDING_SINGLE_WALK")=="1":
		await _clean_exit(tree,0 if _found.get(&"victorian",false) and _fail==0 else 1)
		return
	_check("all eight families publish from ordinary footprint data and pass their entrance and hollow-room physics: "+str(_found),
		_found.size()==Kit.TITLES.size() and not false in _found.values())
	print("FQ_ENTERABLE start_ms=",first_spawn," full_ms=",Time.get_ticks_msec()-began)
	await _clean_exit(tree,0 if _fail==0 else 1)


func _clean_exit(tree:SceneTree,code:int)->void:
	# Let normal map shutdown release its streamed scene and pending signals
	# before stopping Godot's threads. No user save is touched.
	tree.unload_current_scene()
	for i in 12:
		await tree.process_frame
	tree.quit(code)


func _check_art_inputs()->void:
	var found:Dictionary={}
	for i in 100:
		var style:=Kit.family_for(Vector2(2200,520),Vector3(9,7,12),&"house",StringName("historical_%d"%i))
		found[style]=true
	_check("Park Avenue keeps five stable historical forms and other homes use the standard kit",
		found.size()==5 and not found.has(&"") and Kit.family_for(Vector2.ZERO,Vector3(9,8,10),&"house",&"lot")==Kit.STANDARD_HOME)
	_check("qualified commercial and industrial footprints select strip and warehouse respectively",
		Kit.family_for(Vector2.ZERO,Vector3(31,8,12),&"storefront",&"lot")==&"retail_strip" and
			Kit.family_for(Vector2.ZERO,Vector3(31,8,12),&"industrial",&"lot")==&"big_box")
	var roads:={"0,0":[[5.0,20.0,180.0,20.0,0.0,0.0,5.0,"Fixture Street",false,"fixture",{}],
		[80.0,3.0,80.0,182.0,0.0,0.0,4.0,"Back Alley",false,"rear",{}]]}
	var ground:=func(_p:Vector2)->float:return 0.0
	var no_blocks:=func(_p:PackedVector2Array,_own:Vector2,_road:Array)->bool:return false
	var blocked:=func(_p:PackedVector2Array,_own:Vector2,_road:Array)->bool:return true
	var links:=Access.plan(Vector2(60,37),Vector3(9,7,10),0.0,0.08,4,&"victorian",roads,ground,no_blocks)
	var indexed:=Access.sidewalk_index([PackedVector3Array([Vector3(45,0.15,25.8),Vector3(76,0.15,25.8)])])
	_check("entrance anchor snaps to the emitted walk center and rejects unrelated paths",
		Access.cooked_sidewalk(Vector2(60,26.2),Vector2.RIGHT,indexed).is_equal_approx(Vector3(60,0.15,25.8))
		and not Access.cooked_sidewalk(Vector2(60,26.2),Vector2.UP,indexed).is_finite())
	_check("side entrance only follows independently clear street, never appears on a blocked plot",
		links.size()==2 and links[0].street=="Fixture Street" and links[1].street=="Back Alley" and links[1].secondary and
			Access.plan(Vector2(60,37),Vector3(9,7,10),0.0,0.08,4,&"victorian",roads,ground,blocked).is_empty())


func _region(map:Node3D,player:CharacterBody3D,target:Vector2,tree:SceneTree)->bool:
	player.global_position=Vector3(target.x,map.elevation_at(target.x,target.y)+2.0,target.y)
	player.reset_physics_interpolation()
	var deadline:=Time.get_ticks_msec()+70000
	while not map._queue.is_empty() or not map.ready_for_motion(player.global_position) or is_instance_valid(map._stream_stage):
		if Time.get_ticks_msec()>deadline:
			return false
		await tree.process_frame
	# The first frame after focus changed can still refer to the prior ring.
	await tree.process_frame
	await tree.process_frame
	while not map._queue.is_empty() or is_instance_valid(map._stream_stage):
		if Time.get_ticks_msec()>deadline:
			return false
		await tree.process_frame
	await tree.physics_frame
	await tree.physics_frame
	return true


func _try_site(map:Node3D,player:CharacterBody3D,tile:Node3D,site:Dictionary,tree:SceneTree,capture:String)->bool:
	var records:Array=tile.get_meta(&"rochester_entry_doors",[])
	var address:Dictionary=site.entries[0]
	var options:=records.filter(func(d:Dictionary)->bool:
		return d.id==site.id and not d.secondary and d.side==address.side and is_equal_approx(d.offset,address.offset))
	if options.is_empty():
		return false
	var record:Dictionary=options[0]
	var path:PackedVector3Array=site.entries[0].path
	var tilt:Basis=record.basis
	var contact:Vector3=tile.position+record.position
	var front:=Vector3(contact.x,site.floor+1.05,contact.z)+tilt*Vector3.FORWARD*1.70
	var inside:=front-tilt*Vector3.FORWARD*3.30
	var center:=Vector3(inside.x,site.floor,inside.z)
	var main_usable:=path.size()>2 and not str(record.source).is_empty()
	# The last step actually meets the emitted physical sidewalk collider.
	var end:=path[-1]
	var sidewalk_q:=PhysicsRayQueryParameters3D.create(end+Vector3.UP*0.25,end-Vector3.UP*0.14,1,
		[player.get_rid(),record.shape.get_parent().get_rid()])
	var sidewalk_hit:=map.get_world_3d().direct_space_state.intersect_ray(sidewalk_q)
	var paved:bool=site.entries[0].exact_sidewalk and not sidewalk_hit.is_empty() and sidewalk_hit.collider.is_in_group("rochester_sidewalk_surface")
	var apron_ref:Vector3=site.entries[0].apron_road
	var apron:=false
	if apron_ref.is_finite():
		var road_hit:=_ray(map,player,apron_ref+Vector3.UP*0.35,apron_ref-Vector3.UP*0.25)
		# The approach stays outside the traveled deck and has ordinary
		# ground support beside it rather than inventing a painted sidewalk.
		apron=(site.family==&"big_box" or site.base_family==&"house") and not road_hit.is_empty() and road_hit.collider.is_in_group("rochester_road_surface") and \
			not sidewalk_hit.is_empty() and not sidewalk_hit.collider.is_in_group("rochester_road_surface")
	var before:=_ray(map,player,front,inside)
	var floor_hit:=_ray(map,player,center+Vector3.UP*0.45,center-Vector3.UP*0.35)
	var wall:=_ray(map,player,center+Vector3.UP*1.02,center+Vector3.UP*1.02+tilt*Vector3.BACK*100.0)
	var outdoor:=path[-1]
	for step:Vector3 in path:
		if path[0].distance_to(step)>=1.32:
			outdoor=step
			break
	player.global_position=outdoor+Vector3.UP*0.94
	player.reset_physics_interpolation()
	player.velocity=Vector3.ZERO
	var key:=InputEventAction.new()
	key.action=&"interact"
	key.pressed=true
	map._unhandled_input(key)
	await tree.create_timer(0.29).timeout
	await tree.physics_frame
	var unobstructed:=_ray(map,player,front,inside).is_empty()
	var no_furniture:bool=_ray(map,player,center+Vector3.UP*0.63,center+Vector3.DOWN*0.20).get("collider",null)==record.shape.get_parent()
	var actual_passage:bool=false
	if record.open:
		actual_passage=await _grounded_step(player,inside,tree,site,"inside")
	if not capture.is_empty() and DisplayServer.get_name()!="headless":
		player.velocity=Vector3.ZERO
		map._update_drive_hud(player)
		await _capture(map,site,front,inside,capture)
	var actual_return:bool=false
	if actual_passage:
		actual_return=await _grounded_step(player,outdoor,tree,site,"outside")
	if not actual_return:
		player.global_position=outdoor+Vector3.UP*0.94
	map._unhandled_input(key)
	await tree.create_timer(0.29).timeout
	await tree.physics_frame
	var closed:=_ray(map,player,front,inside)
	var success:bool=(main_usable and (paved or apron) and before.get("collider",null)==record.shape.get_parent() and
		floor_hit.get("collider",null)==record.shape.get_parent() and wall.get("collider",null)==record.shape.get_parent() and
		unobstructed and no_furniture and actual_passage and actual_return and not record.open and
		closed.get("collider",null)==record.shape.get_parent())
	_check("real %s footprint %s on %s at %s: solid floor/walls; E opens; walk through and return; E relatches (path=%s actual_paved_sidewalk=%s actual_roadside_apron=%s before=%s walk=%s return=%s clear=%s closed=%s)"%[
		site.family,site.id,record.street,site.center,main_usable,paved,apron,before.get("collider",null),actual_passage,actual_return,unobstructed,not record.open],success)
	return success


func _grounded_step(player:CharacterBody3D,target:Vector3,tree:SceneTree,site:Dictionary,phase:String)->bool:
	var floor_frames:=0
	for _step in 160:
		await tree.physics_frame
		var delta:=target-player.global_position
		delta.y=0.0
		if delta.length()<0.11:
			return floor_frames>10
		var aim:=delta.normalized()*minf(2.65,delta.length()*12.0)
		player.velocity=Vector3(aim.x,maxf(-5.0,player.velocity.y-9.81/float(Engine.physics_ticks_per_second)),aim.z)
		player.move_and_slide()
		if player.is_on_floor():
			floor_frames+=1
	for i in player.get_slide_collision_count():
		var hit:=player.get_slide_collision(i)
		print("FQ_ENTERABLE stalled grounded ",phase," ",site.family," at ",hit.get_position()," n=",hit.get_normal(),
			" collider=",hit.get_collider()," capsule_feet=",player.world_feet_y()," floor=",site.floor," target=",target)
	return false


func _ray(map:Node3D,player:CharacterBody3D,start:Vector3,stop:Vector3)->Dictionary:
	var q:=PhysicsRayQueryParameters3D.create(start,stop,1,[player.get_rid()])
	return map.get_world_3d().direct_space_state.intersect_ray(q)


func _capture(map:Node3D,site:Dictionary,front:Vector3,inside:Vector3,output:String)->void:
	var camera:=Camera3D.new()
	var old:=get_viewport().get_camera_3d()
	map.add_child(camera)
	camera.fov=64.0
	camera.make_current()
	var target:=Vector3(site.center.x,site.floor+site.size.y*0.42,site.center.y)
	var outward:=Vector3(front.x-inside.x,0,front.z-inside.z).normalized()
	var across:=Vector3(outward.z,0,-outward.x)
	camera.global_position=front+outward*maxf(10.0,maxf(site.size.x,site.size.y*1.23)*0.72) \
		+across*maxf(2.8,site.size.x*0.20)+Vector3.UP*3.5
	camera.look_at(target)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(output.path_join("%s-exterior.png"%site.family))
	camera.global_position=inside+Vector3.UP*0.65+across*0.30
	camera.look_at(Vector3(target.x,site.floor+1.65,target.z)+across*1.55)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(output.path_join("%s-interior.png"%site.family))
	if is_instance_valid(old):
		old.make_current()
	camera.queue_free()
