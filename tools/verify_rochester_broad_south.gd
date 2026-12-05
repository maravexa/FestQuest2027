## End-to-end gate. Drive the actual Rochester vehicles on actual tile collision.
## Route IDs and stations come from the unmodified NYS centerline feed, not the
## replacement profile. Fail fast on missing data; run with a throwaway profile.
extends "res://tools/verify_festquest_rochester.gd"

var _native := false
var _report: Array[Dictionary] = []
var _measuring := false
var _previous_draw_us := 0
var _frame_times: Array[float] = []

const BROAD := [
	Vector2(195.60,-186.72), Vector2(207.81,-187.01), Vector2(254.33,-188.45),
	Vector2(256.00,-188.52), Vector2(322.05,-191.12), Vector2(364.61,-193.46),
	Vector2(404.04,-200.01),
]
const SOUTH := [
	Vector2(512.68,380.66), Vector2(515.18,397.19), Vector2(518.60,420.75),
]
const SOUTH_DRIVE := [
	Vector2(432.40,109.69), Vector2(432.37,121.25), Vector2(433.71,148.53),
	Vector2(439.64,185.62), Vector2(446.00,208.61), Vector2(453.75,231.86),
	Vector2(457.22,253.65), Vector2(458.57,262.36), Vector2(462.73,283.17),
	Vector2(469.94,299.85), Vector2(473.05,304.72), Vector2(495.01,333.75),
	Vector2(502.64,347.55), Vector2(511.19,368.27), Vector2(512.68,380.66),
	Vector2(515.18,397.19), Vector2(518.60,420.75), Vector2(530.16,478.14),
]
const RAMP := [
	Vector2(445.76,253.18), Vector2(446.32,256.0), Vector2(456.52,307.43),
	Vector2(462.62,328.52), Vector2(467.81,339.69), Vector2(480.63,361.88),
	Vector2(496.63,381.05), Vector2(512.0,394.42), Vector2(515.18,397.19),
	Vector2(536.61,412.09), Vector2(559.74,422.14), Vector2(572.76,424.52),
	Vector2(594.03,426.26), Vector2(661.06,433.42),
]

func _exercise() -> void:
	_native=OS.get_environment("FQ_BROAD_NATIVE") == "1" and DisplayServer.get_name() != "headless"
	if _native:
		RenderingServer.frame_post_draw.connect(_record_presentation)
	else:
		Engine.physics_ticks_per_second=120
		Engine.time_scale=3.0
	var tree := get_tree()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var shell := tree.current_scene
	var router := shell.get_node("MapRouter") as MapRouter
	var controller := shell.get_node("OverworldController")
	var start := Time.get_ticks_msec()
	while router._transitioning or router.current_map_id!=&"fq_rochester" or controller._booting:
		if Time.get_ticks_msec()-start>65_000:
			_check("normal menus enter Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var player: CharacterBody3D = MapContext.instance.player
	var sedan := map.get_node("Sedan") as CharacterBody3D
	var bike := map.get_node("Motorcycle") as CharacterBody3D
	if OS.get_environment("FQ_SOUTH_REFERENCE_ONLY") == "1":
		# The reference checks relocate the QA observer ahead of the streamer.
		# Freeze just its walking/falling simulation before the first jump.
		player.set_physics_process(false)
		await _verify_south_reference(map,player,sedan,bike)
		tree.quit(0 if _fail==0 else 1)
		return
	_check("Rochester and both vehicles load from the ordinary menu",map.is_content_ready() and player != null and sedan != null and bike != null)
	_verify_full_span_grades(map)
	var broad_grade := _profile(map,"S-31",BROAD,[0.0,1.0,1.0,1.0,1.0,0.48,0.0])
	var south_grade := _profile(map,"South Avenue",SOUTH,[0.0,1.0,0.0])
	var ramp_grade := _profile(map,"South Avenue to Interstate 490 Eastbound",RAMP,[])
	_check("Broad Street is continuous with grade below 12%% (%.2f%%)"%broad_grade,broad_grade<12.0)
	_check("South Avenue is continuous with grade below 12%% (%.2f%%)"%south_grade,south_grade<12.0)
	_check("South Avenue eastbound ramp has no grade cliff (%.2f%%)"%ramp_grade,ramp_grade<12.0)
	var crossing: Vector2=SOUTH[1]
	var top: float=map._deck_height(crossing,1.0,"South Avenue")
	var bottom: float=map._deck_height(crossing,0.0,"South Avenue to Interstate 490 Eastbound")
	_check("South Avenue and its lower ramp do not snap together (%.2fm surface separation)"%(top-bottom),top-bottom>=5.05)
	if OS.get_environment("FQ_BROAD_PROFILE_ONLY") == "1":
		tree.quit(0 if _fail==0 else 1)
		return
	# Collision must agree with both layers, not just the profile function.
	await _piece_crosssection(map,player,Vector2(256,-188.52),[["S-31",1.0]],true)
	var broad_pt:=Vector2(283.0,-189.5)
	var surface:float=map._deck_height(broad_pt,1.0,"S-31")
	var hud_data:Dictionary=map._street_match(Vector3(broad_pt.x,surface,broad_pt.y))
	_check("the real route keeps its S-31 identity with a local East Broad HUD name",
		hud_data.get("name")=="S-31" and map._street_display(hud_data)=="East Broad Street · NY 31")
	_verify_pilot_topology(map)
	_verify_arch_supports(map)
	_verify_river_and_exclusion(map)
	await _piece_crosssection(map,player,Vector2(515.18,397.19),[["South Avenue",1.0],
		["South Avenue to Interstate 490 Eastbound",0.0]],false)
	await _piece_crosssection(map,player,Vector2(453.75,231.86),[["I-490",1.0],["South Avenue",0.0]],false)
	await _drive(map,player,sedan,BROAD,"S-31",0.0,false)
	await _drive(map,player,bike,BROAD,"S-31",0.0,true)
	await _drive(map,player,sedan,SOUTH_DRIVE,"South Avenue",0.0,false)
	await _drive(map,player,sedan,RAMP,"South Avenue to Interstate 490 Eastbound",0.0,false)
	await _drive(map,player,bike,RAMP,"South Avenue to Interstate 490 Eastbound",0.0,false)
	if _native:
		var report:=FileAccess.open(OS.get_environment("FQ_CONTRACT_USER_ROOT")+"/result.json",FileAccess.WRITE)
		report.store_string(JSON.stringify({"drives":_report,"failures":_fail,
			"renderer":RenderingServer.get_video_adapter_name(),
			"physics_hz":Engine.physics_ticks_per_second,"window":str(get_viewport().get_visible_rect().size)}, "  "))
		report.close()
	tree.quit(0 if _fail==0 else 1)

func _record_presentation()->void:
	if not _measuring:
		return
	var now:=Time.get_ticks_usec()
	if _previous_draw_us>0:
		_frame_times.append((now-_previous_draw_us)*0.001)
	_previous_draw_us=now


func _piece_crosssection(map:Node3D,player:CharacterBody3D,p:Vector2,layers:Array,river:bool)->void:
	var top:float=map._deck_height(p,float(layers[0][1]),str(layers[0][0]))
	player.global_position=Vector3(p.x,top+1.5,p.y)
	for i in range(380):
		await get_tree().physics_frame
		if i >= 16 and map._center==map._tile_for(p) and map._loaded.has(map._tile_for(p)):
			break
	var count:=0
	for layer:Array in layers:
		var h:float=map._deck_height(p,float(layer[1]),str(layer[0]))
		var q:=PhysicsRayQueryParameters3D.create(Vector3(p.x,h+0.7,p.y),Vector3(p.x,h-0.48,p.y),1,[player.get_rid()])
		q.hit_back_faces=false
		var hit:=map.get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty() and hit.collider.is_in_group("rochester_road_surface") and hit.normal.y>0.8:
			count+=1
	_check("at %s %d/%d distinct pavement collision layers match the profiles"%[p,count,layers.size()],count==layers.size())
	if river:
		var terrain_y:float=map.elevation_at(p.x,p.y)
		_check("river terrain kept separately below the East Broad deck (%.2fm)"%(top-terrain_y),top-terrain_y>4.0)

func _verify_pilot_topology(map:Node3D)->void:
	var crossing:=Vector2(515.18,397.19)
	var port_routes: Dictionary={}
	for row:Array in map._roads.get("2,1",[]):
		for head:bool in [true,false]:
			var i:=0 if head else 2
			if Vector2(row[i],row[i+1]).distance_to(crossing)>0.02:
				continue
			var port:Dictionary=map._road_topology.port(row,head)
			var routes:=PackedStringArray()
			for leg:Dictionary in port.legs:
				if not routes.has(leg.route):
					routes.append(leg.route)
			port_routes[int(port.grade)]=routes
	_check("coincident South Avenue upper and lower feeder ports never become a false junction",
		port_routes.get(1,[])==PackedStringArray(["South Avenue"]) and
		port_routes.get(0,[])==PackedStringArray(["South Avenue to Interstate 490 Eastbound"]))
	var junction:=Vector2(404.04,-200.01)
	var broad:float=map._deck_height(junction,0.0,"S-31")
	var south:float=map._deck_height(junction,0.0,"South Avenue")
	_check("same-grade East Broad–South Avenue street elevations match (%.3fm delta)"%absf(broad-south),absf(broad-south)<0.16)

func _verify_arch_supports(map:Node3D)->void:
	var tile:Node3D=map._loaded.get(Vector2i(1,-1))
	var arch:=tile.get_node_or_null("RochesterPilotErieAqueduct") as MeshInstance3D if tile else null
	var piers:=tile.get_node_or_null("RochesterPilotMasonryPiers") as StaticBody3D if tile else null
	_check("East Broad visible structure identifies seven masonry arches",arch!=null and arch.mesh!=null and int(arch.get_meta("span_count",0))==7)
	var foundation_count:=0
	if piers!=null:
		for node in piers.get_children():
			if not node is CollisionShape3D or not node.shape is BoxShape3D:
				continue
			var at:Vector3=node.global_position
			var bottom:float=at.y-node.shape.size.y*0.5
			if not node.disabled and bottom<map.elevation_at(at.x,at.z):
				foundation_count+=1
	_check("East Broad has six collidable piers with foundations below the river grade",foundation_count==6)

func _verify_river_and_exclusion(map:Node3D)->void:
	var river:RefCounted=map._pilot_river
	var shore_errors:=0
	var water_tiles:=0
	var full:bool=map._genesee.ready
	for key:Vector2i in [Vector2i(0,-1),Vector2i(1,-1)]:
		var root:Node3D=map._loaded.get(key)
		if root==null:
			continue
		var water:=root.get_node_or_null("RochesterPilotGenesee") as MeshInstance3D
		water_tiles+=int(water!=null and water.mesh!=null)
		for body:Node in root.find_children("*","StaticBody3D",true,false):
			if not body.is_in_group("rochester_building_surface") and not body.is_in_group("rochester_legacy_building_surface"):
				continue
			for shape:Node in body.get_children():
				if shape is CollisionShape3D and shape.shape is BoxShape3D:
					var world:Vector3=shape.global_position
					if river.contains(Vector2(world.x,world.z)):
						shore_errors+=1
		var greenery:=root.get_node_or_null("RochesterGreenery")
		if greenery:
			for plant:Dictionary in greenery.get_meta("placements",[]):
				if river.contains(plant.position):
					shore_errors+=1
	_check("one river surface crosses both loaded aqueduct tiles, with banks outside",water_tiles==2
		and river.contains(Vector2(260,-188.52)) and not river.contains(Vector2(404,-200)) if not full else (
		map._genesee.wet(Vector2(260,-188.52)) and not map._genesee.wet(Vector2(404,-200))
		and not get_tree().get_nodes_in_group("rochester_genesee_water").is_empty()))
	_check("aqueduct river polygon contains no generated foliage or building collision center (%d wrong)"%shore_errors,shore_errors==0)

func _verify_full_span_grades(map:Node3D)->void:
	var manifest:Dictionary=map._vertical_alignment.pilot_manifest()
	var bad:=0
	var length:=0.0
	var ids: Array[String] = []
	for path:Dictionary in manifest.get("paths",[]):
		ids.append(str(path.id))
		var max_grade:=0.0
		for row:Array in path.segments:
			var a:=Vector2(row[0],row[1])
			var b:=Vector2(row[2],row[3])
			max_grade=maxf(max_grade,_profile(map,str(path.route),[a,b],[row[4],row[5]]))
		bad+=int(max_grade>=12.0)
		length+=float(path.segments[-1][9])
		print("FQ_PILOT_SPAN %s | %.1fm | %.2f%% max grade"%[path.id,path.segments[-1][9],max_grade])
	ids.sort()
	_check("all six baked paths meet the grade gate across %.1fm, including the feathered ends"%length,
		ids==["490_east","490_west_monroe_join","490_west_structure","broad_aqueduct","south_avenue","south_to_490_east"]
		and bad==0 and length>=2200.0)

func _profile(map:Node3D,label:String,points:Array,elevation_levels:Array)->float:
	var max_pct := 0.0
	for i in range(1,points.size()):
		var a:Vector2=points[i-1]
		var b:Vector2=points[i]
		var count:=maxi(1,ceili(a.distance_to(b)))
		var step:=a.distance_to(b)/count
		var from:=0.0 if elevation_levels.is_empty() else float(elevation_levels[i-1])
		var to:=0.0 if elevation_levels.is_empty() else float(elevation_levels[i])
		var prior:float=map._deck_height(a,from,label)
		for j in range(1,count+1):
			var t:=float(j)/count
			var y:float=map._deck_height(a.lerp(b,t),lerpf(from,to,t),label)
			max_pct=maxf(max_pct,100.0*absf(y-prior)/step)
			prior=y
	return max_pct

func _drive(map:Node3D,player:CharacterBody3D,car:CharacterBody3D,points:Array,label:String,lvl:float,reverse:bool)->void:
	var path:=points.duplicate()
	if reverse:
		path.reverse()
	var origin:Vector2=path[0]
	var heading:Vector2=origin.direction_to(path[1])
	var parked:CharacterBody3D=map.get_node("Sedan" if car.name=="Motorcycle" else "Motorcycle")
	parked.global_position=Vector3(origin.x-60.0,185.0,origin.y-35.0)
	car.release_driver(false)
	var start_y:float=map._deck_height(origin,lvl,label)
	car.global_position=Vector3(origin.x,start_y+0.46,origin.y)
	car.rotation.y=atan2(-heading.x,-heading.y)
	player.global_position=car.global_position+Vector3.UP*1.5
	for i in range(300):
		await get_tree().physics_frame
		if i>=12 and map._center==map._tile_for(origin) and map._loaded.has(map._tile_for(origin)):
			break
	player.global_position=car.global_position+Vector3.UP*1.5
	if not car.try_enter(player):
		_check(str(car.name)+" can mount on "+label,false)
		return
	map._occupied=car
	if _native and car.has_cockpit_view():
		car._cockpit_camera.make_current()
	_frame_times.clear()
	_previous_draw_us=0
	_measuring=_native
	var captured:=false
	var target_image:=OS.get_environment("FQ_CONTRACT_USER_ROOT")+"/%s-%s.png"%[car.name,("broad" if label=="S-31" else ("south-avenue" if label=="South Avenue" else "ramp"))]
	var station:=1
	var ticks:=0
	var grounded:=0
	var unready:=0
	var lane_error:=0.0
	var goal_speed:=10.0
	while station<path.size() and ticks<4800:
		var here:=Vector2(car.global_position.x,car.global_position.z)
		var target:Vector2=path[station]
		if here.distance_to(target)<2.4:
			station+=1
			continue
		var prev:Vector2=path[station-1]
		lane_error=maxf(lane_error,here.distance_to(Geometry2D.get_closest_point_to_segment(here,prev,target)))
		var current_heading:=Vector2(-car.global_basis.z.x,-car.global_basis.z.z)
		var angle:=current_heading.angle_to(here.direction_to(target))
		Input.action_release("move_left")
		Input.action_release("move_right")
		Input.action_press("move_right" if angle>0.0 else "move_left",clampf(absf(angle)*2.0,0.0,1.0))
		Input.action_press("move_forward",goal_speed/car.top_speed)
		grounded+=int(car.is_on_floor())
		unready+=int(not map._loaded.has(map._tile_for(here)))
		await get_tree().physics_frame
		ticks+=1
		if _native and not captured and station>=ceili(path.size()*0.5):
			_measuring=false
			await RenderingServer.frame_post_draw
			captured=get_viewport().get_texture().get_image().save_png(target_image)==OK
			_previous_draw_us=0
			_measuring=true
	_measuring=false
	if _native and not _frame_times.is_empty():
		_frame_times.sort()
		_report.append({"vehicle":str(car.name), "corridor":label,"frames":_frame_times.size(),
			"p95_present_ms":_frame_times[mini(_frame_times.size()-1,ceili(_frame_times.size()*0.95)-1)],
			"max_present_ms":_frame_times[-1],"grounded":grounded,"physics_ticks":ticks,
			"unready_tile_ticks":unready,"stations_reached":station,"stations_total":path.size(),"capture":captured})
	for action:StringName in [&"move_left",&"move_right",&"move_forward"]:
		Input.action_release(action)
	car.release_driver(false)
	map._occupied=null
	_check("%s on %s (%s): %d/%d stations, %d/%d grounded, %d absent tiles, %.2fm maximum deviation"%
		[car.name,label,"reverse" if reverse else "forward",station,path.size(),grounded,ticks,unready,lane_error],
		ticks>0 and station==path.size() and grounded>=ticks*0.96 and unready==0 and lane_error<3.0)


func _verify_south_reference(map:Node3D,player:CharacterBody3D,
		sedan:CharacterBody3D,bike:CharacterBody3D)->void:
	const REF=preload("res://ff27/scripts/roads/road_horizontal_reference.gd")
	const ROUTE_LABEL="South Avenue to Interstate 490 Eastbound"
	const DriveProbe=preload("res://tools/rochester_curve_drive_probe.gd")
	var selected:Array[Dictionary]=[]
	var reference:RefCounted=map._boot_data.horizontal_reference
	var baseline_pack:=OS.get_environment("FQ_SOUTH_BASELINE_ROUTE")
	var expected:=21 if baseline_pack.is_empty() else 27
	var course:="south-avenue-eb-reviewed" if baseline_pack.is_empty() else "south-avenue-eb-prefix"
	if not baseline_pack.is_empty():
		# A/B only: provide identical steering points while the live renderer,
		# physics and routing retain the released 18-span reference pack.
		_check("the live map is the released pre-South Avenue baseline",reference.count==18)
		reference=REF.new()
		var bytes:=FileAccess.get_file_as_bytes(baseline_pack).decompress_dynamic(24*1024*1024,FileAccess.COMPRESSION_GZIP)
		var doc:Variant=JSON.parse_string(bytes.get_string_from_utf8())
		if not doc is Dictionary or not reference.replace(doc,map._roads):
			_check("the privately reviewed centreline can guide the baseline A/B",false)
			return
	for key:Variant in map._roads:
		for row:Array in map._roads[key]:
			var spec:Dictionary=reference.row_spec(row)
			if spec.get("id")==course:
				selected.append({"row":row,"ref":spec})
	selected.sort_custom(func(a:Dictionary,b:Dictionary):return a.ref.lo<b.ref.lo)
	_check("the South Avenue connector binds its exact reviewed spans and not the protected taper",
		selected.size()==expected and selected.all(func(x:Dictionary):return str(x.row[9]) not in ["441656500","441656497"]))
	if selected.size()!=expected:
		return
	var points:Array=[]
	var joint_gap:=0.0
	for item:Dictionary in selected:
		var spec:Dictionary=item.ref
		var knots:=REF.native_stations(spec,0.,1.)
		knots.insert(0,0.0)
		knots.append(1.0)
		if spec.reverse: knots.reverse()
		var p0:Vector2=REF.at_native(spec,knots[0]).position
		if not points.is_empty(): joint_gap=maxf(joint_gap,points[-1].distance_to(p0))
		for i:int in range(1 if not points.is_empty() else 0,knots.size()):
			points.append(REF.at_native(spec,knots[i]).position)
	_check("South Avenue fitted pavement stays continuous across source tile and row ports",points.size()>=(190 if baseline_pack.is_empty() else 253) and joint_gap<.01)
	# This existing full-title fixture already measures the grade-separated
	# crossing and traverses the same road with both stock game vehicles.
	await _piece_crosssection(map,player,Vector2(515.18,397.19),[["South Avenue",1.0],[ROUTE_LABEL,0.0]],false)
	if baseline_pack.is_empty():
		# Traversal begins before the guarded six rows. This catches the
		# motorcycle regression at the old approach, and tests the seam
		# between the retained surface and the newly fitted 423 m.
		var approach_rows:Array=[]
		for rows:Array in map._roads.values():
			for row:Array in rows:
				if row[7]==ROUTE_LABEL and str(row[9]) in ["438237699","437632677"] and row[8]=="FT":
					approach_rows.append(row)
		approach_rows.sort_custom(func(a:Array,b:Array)->bool:return float(a[1])<float(b[1]))
		_check("the six guarded upstream rows retain their original physical frames",approach_rows.size()==6
			and approach_rows.all(func(row:Array):return reference.row_spec(row).is_empty()))
		var lead:Array=[]
		for row:Array in approach_rows:
			for f:Dictionary in map._sample_production_sections(row):
				var p:=Vector2(f.mid.x,f.mid.z)
				if lead.is_empty() or Vector2(lead[-1]).distance_to(p)>0.12:
					lead.append(p)
		var join_gap:=Vector2(lead[-1]).distance_to(points[0]) if not lead.is_empty() else INF
		_check("the retained approach and new radius share the same source join",join_gap<.035)
		if join_gap<.035:
			lead.pop_back()
			lead.append_array(points)
			points=lead
	var sampled:Array=[]
	for v:Vector2 in points:
		if sampled.is_empty() or Vector2(sampled[-1]).distance_to(v)>=1.1:
			sampled.append(v)
	if Vector2(sampled[-1]).distance_to(points[-1])>.2:
		sampled.append(points[-1])
	# Isolate the automatic test placements from each other, not from roads.
	bike.global_position=Vector3(750.,182.,520.)
	if baseline_pack.is_empty():
		var driven:=await DriveProbe.run(get_tree(),map,player,sedan,sampled,ROUTE_LABEL)
		_check("a real sedan drives the entire reviewed South Avenue curve",driven.passed)
	sedan.global_position=Vector3(750.,182.,520.)
	var ride:=await DriveProbe.run(get_tree(),map,player,bike,sampled,ROUTE_LABEL)
	_check("a real motorcycle drives the entire reviewed South Avenue curve",ride.passed)
