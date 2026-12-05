## Exact City fixture coordinates, city-name guide sites, real sampled terrain.
extends "res://tools/verify_festquest_rochester.gd"

const Atlas:=preload("res://ff27/scripts/roads/rochester_pavement_light_atlas.gd")
const Civic:=preload("res://ff27/scripts/roads/rochester_civic_roadside_data.gd")


func _exercise()->void:
	var tree:=get_tree()
	var deadline:=Time.get_ticks_msec()+85000
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var shell:=tree.current_scene
	var router:=shell.get_node("MapRouter") as MapRouter
	while router.current_map_id!=&"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()>deadline:
			_check("load production map",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	var poles:Node3D=map.get_node("RoadLightingPilot")
	while not poles._city_ready and Time.get_ticks_msec()<deadline:
		await tree.process_frame
	var data:Array=poles._fixtures.filter(func(v:Dictionary)->bool:return v.has("city_id"))
	var coast:Array=data.filter(func(v:Dictionary)->bool:return v.waterfront and v.base.z< -6200)
	var core:Array=data.filter(func(v:Dictionary)->bool:return not v.waterfront and v.base.z> -1100 and v.base.z<625)
	_check("verified City lamp positions render throughout the main and north shoreline grids",
		data.size()>1990 and coast.size()>140 and core.size()>600)
	var sign_count:=0
	for cells:Array in poles._sign_cells.values():
		for entry:Dictionary in cells:
			if entry.row.size()>=9:
				sign_count+=1
	var holes:Array=poles._intersection_report.get("review_points",[])
	var junctions:Array=poles._fixtures.filter(func(v:Dictionary)->bool:return v.has("junction"))
	var report: Dictionary=poles._intersection_report.duplicate()
	report.erase("review_points")
	_check("junction audit accounts for every validated named ground intersection",
		report.get("eligible",0)>150 and junctions.size()==report.get("added",-1)
		and holes.size()==report.get("manual_review",-1)
		and int(report.get("covered",0))+junctions.size()+holes.size()==report.get("eligible",-1))
	_check("only supplemental fixtures receive inferred provenance and light their own junction",
		junctions.size()>25 and junctions.all(func(f:Dictionary)->bool:
			var surveyed:bool=f.provenance=="city_intersection_extension" and f.has("city_id")
			return ((f.provenance=="game_intersection_fill" or surveyed) and not f.elevated
				and Vector2(f.junction.x,f.junction.z).distance_to(Vector2(f.head.x,f.head.z))<=(12.001 if surveyed else 10.001))))
	print("FQ_INTERSECTION_REPORT ",JSON.stringify(report), " unresolved_sample=",holes.slice(0,12))
	print("FQ_ROADSIDE_CATALOG runtime lights=",data.size(), " far_north=",coast.size(),
		" guides=",sign_count," mount_setup_ms=",snappedf(poles._civic_setup_ms,0.1),
		" peak_setup_slice_ms=",snappedf(poles._civic_peak_slice_ms,0.1))
	_check("headless runtime holds one instance catalog for official-name guide signs and three real lights",sign_count>1150 and poles._spots.size()==3)
	map.set_process(false)
	poles.set_process(false)
	var clock:DayNightCycle=shell.get_node("DayNightCycle")
	clock.set_time_paused(true)
	clock.skip_to_phase(&"midnight")
	if not junctions.is_empty():
		await _verify_base(map,poles,_closest(junctions,Vector2(-650,-550)))
	for surveyed_site:Dictionary in junctions:
		if surveyed_site.get("provenance")=="city_intersection_extension":
			await _verify_base(map,poles,surveyed_site)
	if not core.is_empty() and not coast.is_empty():
		var close_core:Dictionary=_closest(core,Vector2(1679.37,-619.37))
		var close_shore:Dictionary=_closest(coast,Vector2(675,-11437))
		await _verify_base(map,poles,close_core)
		await _verify_base(map,poles,close_shore)
		await _verify_coast_sign(map,poles,close_shore.base)
	if is_instance_valid(poles._night_fill):
		var atlas_deadline:=Time.get_ticks_msec()+35000
		while not poles._night_fill._ready_to_render and not poles._night_fill.metrics.has("error") \
				and Time.get_ticks_msec()<atlas_deadline:
			await tree.process_frame
		var atlas:Dictionary=poles._night_fill.metrics
		_check("entire catalog still fits the existing depth-separated lightfield budget",
			poles._night_fill._ready_to_render and atlas.get("pages",Atlas.MAX_PAGES+1)<=Atlas.MAX_PAGES
			and atlas.get("atlas_bytes",Atlas.MAX_BYTES+1)<Atlas.MAX_BYTES)
		print("FQ_ROADSIDE_CATALOG atlas=",JSON.stringify(atlas))
	if OS.get_environment("FQ_INTERSECTION_CAPTURE")=="1" and not junctions.is_empty():
		await _capture_intersection(shell,map,poles,_closest(junctions,Vector2(-650,-550)))
	tree.quit(int(_fail>0))


func _capture_intersection(shell:Node,map:Node3D,poles:Node3D,fixture:Dictionary)->void:
	var center: Vector3=fixture.junction
	var base: Vector3=fixture.base
	var direction: Vector3=fixture.outward
	var mid:=Vector2(center.x,center.z)
	var tile:Vector2i=map._tile_for(mid)
	for offset:Vector2i in [Vector2i.ZERO,Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
		if not map._loaded.has(tile+offset):
			await map._load_tile(tile+offset)
	var clock:DayNightCycle=shell.get_node("DayNightCycle")
	clock.set_fog_enabled(false)
	var cam:=Camera3D.new()
	shell.add_child(cam)
	cam.make_current()
	cam.fov=50.0
	# Separate the mast silhouette from the junction pavement. Physical spot
	# pool is disabled for this A/B to isolate distant projected coverage.
	cam.global_position=center-direction*32.0+Vector3.UP*25.0+direction.cross(Vector3.UP)*14.0
	cam.look_at(center+(base-center)*0.18)
	poles._refresh(center)
	poles._disable_spots()
	var root:=OS.get_environment("FQ_CONTRACT_USER_ROOT")
	var lit_frame: Image
	for active:bool in [true,false]:
		poles._night_fill.update_state(float(active),420.0,poles._assignments,poles._fixtures)
		for n in 5:
			await RenderingServer.frame_post_draw
		var img:=get_viewport().get_texture().get_image()
		if active:
			lit_frame=img
		else:
			var a:=Vector2i(lit_frame.get_size()*0.5)
			var light_delta:=0.0
			for x in range(-10,11):
				for y in range(-10,11):
					var pixel:=a+Vector2i(x,y)
					light_delta+=lit_frame.get_pixelv(pixel).get_luminance()-img.get_pixelv(pixel).get_luminance()
			_check("distant projection visibly lights the new junction without another Spotlight",
				light_delta/441.0>=2.0/255.0)
		var file:=root.path_join("intersection-%s.png"%("lit" if active else "atlas-off"))
		_check("capture %s"%file.get_file(),img.save_png(file)==OK)
	print("FQ_INTERSECTION_CAPTURE ",center)


func _closest(rows:Array, target:Vector2)->Dictionary:
	var best:Dictionary={}
	var best_distance:=INF
	for row:Dictionary in rows:
		var base:Vector3=row.base
		var distance:=target.distance_squared_to(Vector2(base.x,base.z))
		if distance<best_distance:
			best=row
			best_distance=distance
	return best


func _verify_base(map:Node3D,poles:Node3D,fixture:Dictionary)->void:
	var base:Vector3=fixture.base
	var flat:=Vector2(base.x,base.z)
	var tile:Vector2i=map._tile_for(flat)
	if not map._loaded.has(tile):
		await map._load_tile(tile)
	poles._refresh(base)
	for i in 24:
		await get_tree().physics_frame
	var cell:Node3D=poles._fixture_cells.get(fixture.cell)
	if not is_instance_valid(cell):
		_check("City fixture cell physically mounted",false)
		return
	var poles_body:StaticBody3D=cell.get_child(2)
	var to_ground:=PhysicsRayQueryParameters3D.create(base+Vector3.UP*1.0,base-Vector3.UP*2.0,1,[poles_body.get_rid()])
	var terrain:Dictionary=map.get_world_3d().direct_space_state.intersect_ray(to_ground)
	var closest_shape:CollisionShape3D
	var nearest:=INF
	for c:CollisionShape3D in poles_body.get_children():
		var d:=Vector2(c.global_position.x,c.global_position.z).distance_squared_to(flat)
		if d<nearest:
			nearest=d
			closest_shape=c
	if not is_instance_valid(closest_shape) or terrain.is_empty():
		_check("mapped City pole has an actual collider and a streamed surface beneath it",false)
		return
	var mount:=closest_shape.global_position-Vector3.UP*float(closest_shape.shape.height)*0.5
	var surface:Vector3=terrain.position
	var delta:=mount.y-surface.y
	var receiver: Node=terrain.collider
	_check("pole starts on actual streamed terrain or curb, not in midair or live lanes",
		nearest<0.0001 and absf(delta)<0.10 and Vector2(mount.x,mount.z).distance_to(flat)<0.002
		and (not fixture.has("junction") or receiver.is_in_group("rochester_ground_surface")
			or receiver.is_in_group("rochester_sidewalk_surface")))
	if DisplayServer.get_name()!="headless":
		var visual:MultiMesh=cell.get_child(0).multimesh
		var matched:=false
		for i in visual.instance_count:
			var visual_base:Vector3=visual.get_instance_transform(i).origin+cell.global_position
			if visual_base.distance_to(mount)<0.002:
				matched=true
				break
		_check("native instanced mast and physical collider share the same mount",matched)
	print("FQ_ROADSIDE_CATALOG mount id=",fixture.get("city_id","junction fill")," road=",fixture.street,
		" xz=",flat," mount_y=",snappedf(mount.y,0.001)," collision_y=",snappedf(surface.y,0.001),
		" delta_m=",snappedf(delta,0.001))


func _verify_coast_sign(map:Node3D,poles:Node3D,nearby:Vector3)->void:
	var closest:Array=[]
	var best:=INF
	for row:Array in Civic.NAME_SIGNS:
		if not row[8] or float(row[1])>=-6200.0:
			continue
		var d:=Vector2(nearby.x,nearby.z).distance_squared_to(Vector2(row[0],row[1]))
		if d<best:
			best=d
			closest=row
	if closest.is_empty():
		_check("coastal street signs use certified street-name records",false)
		return
	var position:=Vector2(closest[0],closest[1])
	var tile:Vector2i=map._tile_for(position)
	if not map._loaded.has(tile):
		await map._load_tile(tile)
	var y:float=map._grade.sample(position)
	poles._refresh(Vector3(position.x,y,position.y))
	var sign:Node3D=poles._live_signs.get(position)
	var meta:Array=sign.get_meta("city_name_ids",[]) if is_instance_valid(sign) else []
	_check("near Charlotte, posted guides display the two official names on a capped real mesh",
		is_instance_valid(sign) and meta==[int(closest[6]),int(closest[7])]
		and sign.find_children("*","Label3D",true,false).size()==4
		and poles._live_signs.size()<=poles.MAX_LIVE_SIGNS)
	print("FQ_ROADSIDE_CATALOG north sign=",closest[2]," × ",closest[4]," xz=",position,
		" live_signs=",poles._live_signs.size())
