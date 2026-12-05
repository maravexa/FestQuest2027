## Acceptance of streamed real parcels and the ordinary house entry kit.
extends "res://tools/verify_rochester_enterable_buildings.gd"

const Fences := preload("res://ff27/scripts/rochester/rochester_residential_fences.gd")
const TestVehicle := preload("res://ff27/scripts/rochester/rochester_vehicle.gd")
const Clear := preload("res://ff27/scripts/roads/rochester_fixture_clearance.gd")
const TEST_AREAS := [
	["Park Avenue/Oxford",Vector2(2150.62,392.96)],
	["Orchard Creek Circle",Vector2(-5552.32,-10108.27)],
	["Southland Drive",Vector2(-1821.835,4716.48)],
]


func _check_driveway_contract()->void:
	var local:=[5.0,20.0,180.0,20.0,0.0,0.0,5.0,"Fixture Street",false,"fixture",{}]
	var ground:=func(_p:Vector2)->float:return 0.0
	var clear:=func(_poly:PackedVector2Array,_own:Vector2,_road:Array)->bool:return false
	var pavement:=func(p:Vector2,_row:Array)->Dictionary:return {"edge":Vector3(p.x,0,25.0),
		"outward":Vector2.DOWN,"tangent":Vector2.RIGHT,"apron":Vector2(p.x,25.56),"road":Vector3(p.x,0,24.78)}
	var walk:=func(p:Vector2,_heading:Vector2)->Vector3:return Vector3(p.x,0.145,26.3)
	var fixture:=[local]
	var plans:Array=Kit.Access.plan(Vector2(60,41),Vector3(9,7,10),0.18,0.08,4,&"neighborhood_house",{},ground,clear,walk,pavement,fixture)
	var drive:Dictionary=plans[0].get("driveway",{}) if not plans.is_empty() else {}
	_check("diagonal home driveway rotates the mouth to the pavement edge and does not cross the front path",
		not drive.is_empty() and is_zero_approx(drive.banks[-1].y) and drive.path[-1].z>drive.road_edge.z and
		Geometry2D.intersect_polygons(drive.strip,plans[0].strip).is_empty())
	var paths_only:Array=Kit.Access.plan(Vector2(60,41),Vector3(9,7,10),0.18,0.08,52,&"neighborhood_house",{},ground,clear,walk,pavement,fixture)
	_check("ordinary homes can remain path-only, with no separate driveway pretending to be a legal curb",not paths_only.is_empty() and not paths_only[0].has("driveway"))

	_check("a parked vehicle berth cannot be paved over",not Kit.Access.driveway_parking_clear(
		Vector3(60,0,25),Vector2.DOWN,[{"position":Vector3(60,0,24.3),"yaw":PI/2.0}]) and
		Kit.Access.driveway_parking_clear(Vector3(60,0,25),Vector2.DOWN,[{"position":Vector3(68,0,24.3),"yaw":PI/2.0}]))


func _exercise()->void:
	_check_art_inputs()
	_check_driveway_contract()
	_check("the full source-backed residential pack parses",Fences.new().records(Vector2i(8,1)).size()>5)
	var tree:=get_tree()
	if OS.get_environment("FQ_RESIDENTIAL_CONTRACT_ONLY")=="1":
		await _clean_exit(tree,0 if _fail==0 else 1)
		return
	var launched:=Time.get_ticks_msec()
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var router:=tree.current_scene.get_node("MapRouter") as MapRouter
	var deadline:=Time.get_ticks_msec()+165000
	while router.current_map_id!=&"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()>deadline:
			_check("real Overworld loads Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	print("FQ_RESIDENTIAL_TIMING world_ready_ms=",Time.get_ticks_msec()-launched)
	var map:Node3D=MapContext.instance.active_map
	var player:CharacterBody3D=MapContext.instance.player
	player.set_physics_process(false)
	var summary:={}
	var all_driveways:=0
	var exercised:=false
	var drove:=false
	var capture:=OS.get_environment("FQ_CONTRACT_USER_ROOT") if OS.get_environment("FQ_RESIDENTIAL_CAPTURE")=="1" and DisplayServer.get_name()!="headless" else ""
	for area:Array in TEST_AREAS:
		var target:Vector2=area[1]
		var travel_begin:=Time.get_ticks_msec()
		if not await _residential_region(map,player,target,tree):
			_check("%s reaches stable streamed geometry"%area[0],false)
			continue
		print("FQ_RESIDENTIAL_TIMING area=",area[0]," tile_ring_ms=",Time.get_ticks_msec()-travel_begin)
		var styles:=[0,0,0]
		var near_houses:=0
		var standard_houses:=0
		var guard_closed:=0
		var driveways:=0
		var no_drive:=0
		var unsafe_paths:=0
		var bad_fences:=0
		var clearance_misses:=0
		var colliders:=0
		var samples:=0
		var door:={}
		var show_fence:={}
		var desired_style:=TEST_AREAS.find(area)
		var show_drive:={}
		var corridors:Array[PackedVector2Array]=[]
		# Collect every adjoining home's access strip before assessing fences.
		for root:Node3D in map._loaded.values():
			for site:Dictionary in root.get_meta(&"rochester_building_plans",[]):
				for link:Dictionary in site.entries:
					corridors.append(link.strip)
					if link.has("driveway"):
						corridors.append(link.driveway.strip)
		for root:Node3D in map._loaded.values():
			for placed:Dictionary in root.get_meta(Fences.GROUP,[]):
				var a:Vector2=placed.a
				var b:Vector2=placed.b
				var mid:=a.lerp(b,0.5)
				if mid.distance_squared_to(target)>155.0**2:
					continue
				styles[int(placed.style)]+=1
				var normal:=a.direction_to(b).orthogonal()
				var side:=normal*0.18
				var band:=PackedVector2Array([a+side,a-side,b-side,b+side])
				for corridor:PackedVector2Array in corridors:
					if not Geometry2D.intersect_polygons(band,corridor).is_empty():
						bad_fences+=1
						break
				if show_fence.is_empty() or (placed.style==desired_style and int(show_fence.style)!=desired_style):
					show_fence=placed
				if samples<30:
					var floor_y:=lerpf(placed.ay,placed.by,0.50)
					var point:=Vector3(mid.x,floor_y+0.58,mid.y)
					var step:=Vector3(normal.x,0,normal.y)*0.48
					var hit:=_ray(map,player,point-step,point+step)
					colliders+=int(not hit.is_empty() and hit.collider.is_in_group(Fences.GROUP))
					if Clear.hits([root],point-Vector3.UP*0.58,0.12):
						clearance_misses+=1
					samples+=1
			var midpoint:=Vector2(root.position.x,root.position.z)+Vector2.ONE*128.0
			if midpoint.distance_to(target)<=305.0:
				guard_closed+=int(root.get_meta(&"rochester_house_access_counts",{}).get("closed_facades",0))
			for house:Dictionary in root.get_meta(&"rochester_building_plans",[]):
				var center:Vector2=house.center
				if center.distance_squared_to(target)>155.0**2 or house.base_family!=&"house":
					continue
				near_houses+=1
				standard_houses+=int(house.family==Kit.STANDARD_HOME)
				var link:Dictionary=house.entries[0]
				if not link.has("driveway"):
					no_drive+=1
				var entry_check:=_route_floor(map,player,link.path)
				if entry_check>0:
					print("FQ_RESIDENTIAL_FAILURE walk ",house.id," ",link.street," ",entry_check)
				unsafe_paths+=int(entry_check>0)
				if house.family==Kit.STANDARD_HOME and house.entries.size()==1 and door.is_empty() and entry_check==0:
					door={"site":house,"tile":root}
				if not link.has("driveway"):
					continue
				driveways+=1
				var drive:Dictionary=link.driveway
				var drive_check:=_route_floor(map,player,drive.path)
				var e:Vector3=drive.road_probe
				var pavement:=_ray(map,player,e+Vector3.UP*0.22,e-Vector3.UP*0.18)
				if drive_check==0 and not pavement.is_empty() and pavement.collider.is_in_group("rochester_road_surface"):
					if show_drive.is_empty():
						show_drive={"site":house,"drive":drive}
				else:
					unsafe_paths+=1
					print("FQ_RESIDENTIAL_FAILURE drive ",house.id," ",link.street," bad interior points ",drive_check," edge ",e," hit ",pavement.get("collider"))
		_check("%s: source-backed fence styles with real collision and no road or entry overlap"%area[0],
			styles.all(func(n:int)->bool:return n>0) and samples>=8 and colliders==samples and clearance_misses==0 and bad_fences==0)
		_check("%s: real street-facing residences and path-only lots"%area[0],near_houses>=6 and no_drive>0 and unsafe_paths==0)
		if not exercised and not door.is_empty():
			exercised=await _try_site(map,player,door.tile,door.site,tree,capture)
		if not drove and str(area[0])=="Orchard Creek Circle" and not show_drive.is_empty():
			drove=await _try_drive(map,player,show_drive.drive,tree)
		if not capture.is_empty() and not show_fence.is_empty():
			await _native_fence(map,player,show_fence,str(area[0]).validate_filename(),capture)
		if not capture.is_empty() and not show_drive.is_empty():
			await _native_drive(map,show_drive,str(area[0]).validate_filename(),capture)
		all_driveways+=driveways
		summary[str(area[0])]={"fence_bays":styles,"clearance_misses":clearance_misses,"fence_probes":samples,
			"fence_collision_hits":colliders,"access_intersections":bad_fences,"houses":near_houses,
			"standard_houses":standard_houses,"closed_region_facades":guard_closed,"driveways":driveways,"footpath_only":no_drive,"probe_failures":unsafe_paths}
		print("FQ_RESIDENTIAL_REGION ",str(area[0])," ",JSON.stringify(summary[str(area[0])]))
		print("FQ_RESIDENTIAL_DIAG ",str(area[0])," ",JSON.stringify(Kit.Access.diagnostic_snapshot()))
	_check("an ordinary house opens, admits the physical player, and relatches",exercised)
	_check("a subset uses true road-edge driveway geometry",all_driveways>=3)
	_check("the real sedan can roll from the street over a residential frontage to its parking side",drove)
	print("FQ_RESIDENTIAL ",JSON.stringify(summary))
	await _clean_exit(tree,0 if _fail==0 else 1)


func _try_drive(map:Node3D,player:CharacterBody3D,drive:Dictionary,tree:SceneTree)->bool:
	var car:=TestVehicle.new()
	car.world_map=map
	var path:PackedVector3Array=drive.path
	var axis:=Vector3(path[0].x-path[-1].x,0,path[0].z-path[-1].z).normalized()
	car.rotation.y=atan2(-axis.x,-axis.z)
	var edge:Vector3=drive.road_edge
	car.position=edge-axis*2.05+Vector3.UP*0.48
	map.add_child(car)
	player.global_position=car.global_position+Vector3.UP*0.55+Vector3(axis.z,0,-axis.x)*1.60
	if not car.try_enter(player):
		car.queue_free()
		return false
	var did_cross:=false
	var distance:=0.0
	var grounded:=0
	for _i in 185:
		await tree.physics_frame
		distance=(car.global_position-edge).dot(axis)
		grounded+=int(car.is_on_floor())
		if distance>=minf(6.5,edge.distance_to(path[0])*0.68):
			did_cross=true
			break
		Input.action_press("move_forward",0.29)
	Input.action_release("move_forward")
	var stopped:=car.global_position
	car.release_driver(false)
	car.queue_free()
	player.set_physics_process(false)
	player.velocity=Vector3.ZERO
	player.reset_physics_interpolation()
	print("FQ_RESIDENTIAL_DRIVE pos ",stopped," distance beyond pavement m ",distance," grounded frames ",grounded)
	return did_cross and grounded>35


func _residential_region(map:Node3D,player:CharacterBody3D,target:Vector2,tree:SceneTree)->bool:
	player.global_position=Vector3(target.x,map.elevation_at(target.x,target.y)+2.0,target.y)
	player.reset_physics_interpolation()
	var around:Vector2i=map._tile_for(target)
	var deadline:=Time.get_ticks_msec()+70000
	while Time.get_ticks_msec()<deadline:
		await tree.process_frame
		var ready:=true
		for x in range(-1,2):
			for z in range(-1,2):
				if not map._loaded.has(around+Vector2i(x,z)):
					ready=false
		if ready:
			await tree.physics_frame
			await tree.physics_frame
			return true
	return false


func _route_floor(map:Node3D,player:CharacterBody3D,path:PackedVector3Array)->int:
	var failed:=0
	# Probe the whole run at center stations and on both sides of every
	# transverse seam. Exact triangle edges are also tested but Jolt can
	# return no single-triangle result at the shared edge itself.
	for i in range(path.size()-1):
		var axis:=path[i].direction_to(path[i+1])
		var across:=Vector3(axis.z,0.0,-axis.x).normalized()
		for f:float in [0.18,0.50,0.82]:
			for off:float in [-0.25,0.,0.25]:
				var at:=path[i].lerp(path[i+1],f)+across*off
				if not _floor_contact(map,player,at):
					failed+=1
					print("FQ_RESIDENTIAL_FAILURE interior probe ",at," f ",f)
		if i>0 and not _floor_contact(map,player,path[i]):
			var a:=path[i].lerp(path[i-1],0.055)
			var b:=path[i].lerp(path[i+1],0.055)
			if not _floor_contact(map,player,a) or not _floor_contact(map,player,b):
				failed+=1
				print("FQ_RESIDENTIAL_FAILURE seam probe ",path[i])
	return failed


func _floor_contact(map:Node3D,player:CharacterBody3D,at:Vector3)->bool:
	var hit:=_ray(map,player,at+Vector3.UP*0.48,at-Vector3.UP*0.10)
	if hit.is_empty() or hit.collider.is_in_group(Fences.GROUP):
		return false
	# A ribbon hidden under the earth banks is not a pass just because
	# the underlying bank still provides a physically driveable surface.
	return hit.collider.name!=&"RochesterGradeTransition" or float(hit.position.y)-at.y<=0.025


func _native_fence(map:Node3D,player:CharacterBody3D,f:Dictionary,label:String,capture:String)->void:
	var p:Vector2=f.a.lerp(f.b,0.5)
	var h:=lerpf(f.ay,f.by,0.50)
	var target:=Vector3(p.x,h+0.73,p.y)
	var arm:Vector2=Vector2(f.a).direction_to(f.b)
	var side:=arm.orthogonal()
	var camera:=Camera3D.new()
	var restored:=get_viewport().get_camera_3d()
	map.add_child(camera)
	camera.fov=64.0
	var bearing:=Vector3(side.x,0.0,side.y)
	var along:=Vector3(arm.x,0.0,arm.y)
	var chosen:=false
	for setting:Vector3 in [Vector3(6.0,2.8,3.2),Vector3(-6.0,2.8,-3.2),Vector3(5.0,4.0,-1.8),
			Vector3(-5.0,4.0,1.8),Vector3(7.0,6.0,0.0),Vector3(-7.0,6.0,0.0)]:
		var test:=target+bearing*setting.x+Vector3.UP*setting.y+along*setting.z
		var obstruction:=_ray(map,player,target+(test-target).normalized()*0.19,test)
		if not obstruction.is_empty() or not _ray(map,player,test,test+Vector3.UP*2.1).is_empty():
			continue
		camera.global_position=test
		chosen=true
		break
	if not chosen:
		camera.global_position=target+bearing*4.0+Vector3.UP*8.8
	camera.look_at(target)
	camera.make_current()
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(capture.path_join(label+"-fence.png"))
	if is_instance_valid(restored):
		restored.make_current()
	camera.queue_free()


func _native_drive(map:Node3D,show:Dictionary,label:String,capture:String)->void:
	var path:PackedVector3Array=show.drive.path
	var anchor:=path[0].lerp(path[-1],0.62)
	var outward:=path[0].direction_to(path[-1])
	var side:=Vector3(outward.z,0,-outward.x).normalized()
	var camera:=Camera3D.new()
	var restored:=get_viewport().get_camera_3d()
	map.add_child(camera)
	camera.global_position=anchor+outward*10.0+side*6.5+Vector3.UP*8.5
	camera.look_at(anchor+Vector3.UP*1.1)
	camera.make_current()
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(capture.path_join(label+"-driveway.png"))
	if is_instance_valid(restored):
		restored.make_current()
	camera.queue_free()
