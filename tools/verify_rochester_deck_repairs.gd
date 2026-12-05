extends Node3D

const Map = preload("res://ff27/scripts/rochester/rochester_map.gd")
const Repairs = preload("res://ff27/scripts/rochester/rochester_deck_repairs.gd")
const Structures = preload("res://ff27/scripts/rochester/rochester_deck_structures.gd")
const Records = preload("res://ff27/data/rochester/rochester_deck_repair_records.gd")
var _failures := 0


func _ready() -> void:
	var scene := Map.new()
	var packed := FileAccess.get_file_as_bytes(Map.GIS_PATH)
	var data: Variant = JSON.parse_string(packed.decompress_dynamic(Map.MAX_GIS_BYTES,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	scene._heights = Marshalls.base64_to_raw(data.heights)
	scene._roads = data.roads
	_check(scene._waterfront.merge(FileAccess.get_sha256(Map.GIS_PATH),scene._roads),"base and supplemental roads load")
	scene._grade = Map.TerrainGrade.new()
	scene._grade.prepare_cut_transitions(scene._roads)
	var repair = scene._vertical_alignment.repairs
	var started := Time.get_ticks_usec()
	scene._vertical_alignment.prepare(scene._roads,scene._imported_deck_height)
	var elapsed := (Time.get_ticks_usec()-started)/1000.0
	print("ROCHESTER_DECK_REPAIRS active=",repair.active.keys()," rejected=",repair.rejected,
		" prepare_ms=%.2f" % elapsed)
	_check(repair.active.size()==Records.PATHS.size()+1 and repair.active.has(Repairs.Footbridge.LABEL) and repair.rejected.is_empty(),"all exact course tracks activate")

	# Benchmarks are independent class-17 observations at the original worst
	# road spikes, with tolerance for simplified alignment + pavement crown.
	for fix in [[Vector2(-2964.87,-563.41),1.0,"I-490",167.83],[Vector2(-2826.91,3364.94),.37,"I-390",171.59],
			[Vector2(5391.59,-5605.88),0.0,"S-590",127.83]]:
		_check(absf(scene._deck_height(fix[0],fix[1],fix[2])-fix[3])<.50, "modeled deck matches local USGS return: "+fix[2])
	_check_new_lidar(scene)
	var fitted := 0.0
	var prior_steep := 0.0
	var next_steep := 0.0
	for record: Array in Records.PATHS:
		var route := str(record[1])
		var before := Vector2.ZERO
		var after := Vector2.ZERO
		var metres := 0.0
		for edge: Array in record[4]:
			var a := Vector2(edge[0],edge[1])
			var b := Vector2(edge[2],edge[3])
			_check(scene._vertical_alignment.intersects_segment(a,b,route,edge[4],edge[5]),"exact renderer/terrain hook %s" % str(edge[6]))
			var length := a.distance_to(b)
			var steps := ceili(length/2.0)
			var step := length/steps
			var old_y := float(scene._imported_deck_height(a,edge[4],route))
			var new_y := float(scene._deck_height(a,edge[4],route))
			for i in range(1,steps+1):
				var t := float(i)/steps
				var p := a.lerp(b,t)
				var tier := lerpf(edge[4],edge[5],t)
				var h1 := float(scene._imported_deck_height(p,tier,route))
				var h2 := float(scene._deck_height(p,tier,route))
				var g1 := (h1-old_y)/step
				var g2 := (h2-new_y)/step
				before=Vector2(minf(before.x,g1),maxf(before.y,g1))
				after=Vector2(minf(after.x,g2),maxf(after.y,g2))
				if absf(g1)>0.12:
					prior_steep+=step
				if absf(g2)>0.12:
					next_steep+=step
				old_y=h1
				new_y=h2
			metres+=length
		fitted+=metres
		print("%s %.1fm raw=%.2f%%..%.2f%% fit=%.2f%%..%.2f%%" % [
			record[0],metres,100.0*before.x,100.0*before.y,100.0*after.x,100.0*after.y])
		_check(maxf(absf(after.x),absf(after.y))<=float(record[2])+0.0001,"grade limit %s" % record[0])
	print("ROCHESTER_DECK_TOTAL fitted=%.1fm prior_over_12%%=%.1fm now_over_12%%=%.1fm" % [
		fitted,prior_steep,next_steep])
	_check(fitted>1250.0 and prior_steep>350.0 and next_steep==0.0,"bound course removes severe grade spikes")

	# Ford's bridge deck is one road course from Exchange to the Wilson
	# approach. Lower terrain and the imported topology remain independent.
	var ford_west := Vector2(-293.21,1117.8)
	var ford_east := Vector2(-131.52,1260.36)
	var ford_mid := Vector2(-224.95,1178.96)
	var ford_y := scene._deck_height(ford_mid,1.0,"Ford Street")
	_check(repair.active.has("ford_genesee") and repair.active["ford_genesee"].max_grade<0.005,
		"Ford bridge has a continuous gentle slope across both tiles")
	_check(ford_y > scene.elevation_at(ford_mid.x,ford_mid.y)+5.0,
		"Ford deck spans the Genesee without following its elevation")
	_check(is_equal_approx(scene._deck_height(ford_west,0.0,"Ford Street"),
		scene._deck_height(ford_west,0.0,"Exchange Street")),
		"Ford west abutment keeps its junction height")
	_check(is_equal_approx(scene._deck_height(ford_east,0.0,"Ford Street"),
		scene._deck_height(ford_east,0.0,"Ford Street to Joseph C Wilson Boulevard")),
		"Ford east abutment keeps its junction height")

	var ford_branch := Vector2(-259.79,1147.74)
	_check(is_equal_approx(scene._deck_height(ford_branch,0.0,"Ford Street"),
		scene._deck_height(ford_branch,0.0,"Ford Street to Exchange Boulevard")),
		"Ford and Exchange slip road meet at one elevation")
	var fair := Vector2(8468.39,4927.04)
	var gorge := Vector2(-530.07,-4458.46)
	var merge := Vector2(8467.14,4936.34)
	var gorge_merge := Vector2(-396.54,-4387.24)
	var lake := Vector2(-857.09,-8258.59)
	_check(absf(scene._deck_height(fair,1.0,"I-490")-139.41)<0.015,"Fairport upper LiDAR deck")
	_check(scene._deck_height(fair,1.0,"I-490")-scene._deck_height(fair,0.0,"S-31F")-0.65>5.5,
		"Fairport lower road remains at least 5.5m under modeled soffit")
	_check(absf(scene._deck_height(gorge,1.0,"S-104")-127.18)<0.015
		and scene._deck_height(gorge,1.0,"S-104")-scene.elevation_at(gorge.x,gorge.y)>45.0,
		"Veterans deck stays above the real gorge instead of following the river")
	_check(absf(scene._deck_height(lake,1.0,"Lake Avenue")-114.60)<0.015,"Charlotte rail crossing retains observed roadway height")
	_check(is_equal_approx(scene._deck_height(merge,0.0,"I-490"),scene._deck_height(merge,0.0,
		"Exit 25 Interstate 490 Eastbound to Fairport Road")),"Fairport branch uses the same exact 3D merge")
	_check(is_equal_approx(scene._deck_height(gorge_merge,0.0,"S-104"),scene._deck_height(gorge_merge,0.0,
		"St Paul Street to State Route 104 Westbound")),"St. Paul branch uses the same exact 3D merge")

	var data_copy: Array = Records.PATHS.duplicate(true)
	data_copy[2][4][0][6]="mismatched-source-id"
	var stale := Repairs.new()
	stale.prepare(scene._roads,scene._imported_deck_height,data_copy)
	_check(not stale.active.has("veterans_east") and not stale.active.has("veterans_west")
		and stale.active.has("fairport_first_deck") and stale.active.has("lake_boxart_rail"),
		"an invalid branch rolls back its entire corridor, not other valid crossings")
	await _verify_structures(scene,repair,stale)
	scene.free()
	get_tree().quit(1 if _failures else 0)



func _verify_structures(scene: Node3D,repair: RefCounted,stale: RefCounted) -> void:
	var arch_parts := 0
	var girder_parts := 0
	var grounded := 0
	var vertices := 0
	var elapsed := Time.get_ticks_usec()
	var ground := func(p: Vector2) -> float:
		return scene.elevation_at(p.x,p.y)
	var tiles := [Vector2i(-3,-18),Vector2i(-2,-18),Vector2i(-2,-17),Vector2i(33,19),Vector2i(-4,-33)]
	for tile: Vector2i in tiles:
		var chunk := Node3D.new()
		chunk.position=Vector3(tile.x*256.0,0.0,tile.y*256.0)
		add_child(chunk)
		repair.mount_structures(chunk,tile,ground,scene._roads)
		for body: Node3D in chunk.get_children():
			if body.get_meta("nbi")=="1014830":
				arch_parts+=1
				_check(body.get_meta("span_count")==7
					and is_equal_approx(float(body.get_meta("width_m")),32.4),"bounded NBI Veterans body at %s"%str(tile))
				var m := body.get_child(0) as MeshInstance3D
				vertices+=m.mesh.surface_get_array_len(0)
			else:
				girder_parts+=1
				_check(body.get_meta("span_count")==1,"no invented center pier at %s"%body.get_meta("nbi"))
			for bearing: Node3D in body.get_children():
				if bearing is not MeshInstance3D or bearing.mesh is not BoxMesh:
					continue
				grounded+=1
				var real_floor := float(ground.call(Vector2(bearing.global_position.x,bearing.global_position.z)))
				_check(bearing.global_position.y-bearing.mesh.size.y*0.5<real_floor,
					"bearing extends into actual terrain under %s"%body.get_meta("nbi"))
	print("ROCHESTER_DECK_STRUCTURES tiles=%d arch_parts=%d girders=%d bearings=%d vertices=%d mount_ms=%.2f"%
		[tiles.size(),arch_parts,girder_parts,grounded,vertices,(Time.get_ticks_usec()-elapsed)/1000.0])
	_check(arch_parts>=2 and girder_parts==3 and grounded>=2 and vertices<2500,"bounded streamed structure resources")
	var unloaded := Node3D.new()
	stale.mount_structures(unloaded,Vector2i(-2,-18),ground,scene._roads)
	_check(unloaded.get_child_count()==0,"no structure for an inactive stale alignment")
	unloaded.free()
	await get_tree().physics_frame
	await get_tree().physics_frame
	var p := Structures.VETERANS_HUB
	var hit := _structure_ray(p,128.6,100.0)
	_check(not hit.is_empty() and hit.collider.is_in_group("rochester_structure_support")
		and absf(hit.position.y-(127.4-Structures.SOFFIT_OFFSET_M))<0.8,"physical arch shell seats just below measured asphalt")
	# An upward underside probe explicitly accepts backfaces. The central
	# navigation opening must be clear below its ~121 m crown.
	var void_hit := _structure_ray(p,77.0,120.0)
	var crown := _structure_ray(p,120.1,122.0)
	_check(void_hit.is_empty() and not crown.is_empty() and absf(crown.position.y-121.0)<0.2,
		"physical arch remains open from river to measured navigation crown")
	var below := _structure_ray(Vector2(8468.39,4927.04),133.1,138.55)
	_check(below.is_empty(),"no added structure collider in the active Fairport underpass")


func _structure_ray(p: Vector2, start: float, end: float) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x,start,p.y),Vector3(p.x,end,p.y),1)
	q.hit_back_faces=true
	return get_world_3d().direct_space_state.intersect_ray(q)


func _check(ok: bool, message: String) -> void:
	if ok:
		print("PASS ",message)
	else:
		_failures+=1
		push_error("FAIL "+message)

## Cross-check all observations, including points deliberately not used as knots.
## These test the interpolation/tie-ins and are not an independent new survey.
func _check_new_lidar(scene:Node)->void:
	var file:=FileAccess.get_file_as_string("res://tools/data/rochester-lidar-profiles-20261204.json")
	var payload:Dictionary=JSON.parse_string(file)
	for course:Dictionary in payload.paths:
		var stamped:Array=scene._vertical_alignment.repairs._paths[course.id].rows
		var diffs:Array[float]=[]
		var prev_fit:float=0.0
		var prev_s:float=-100.0
		var steep:float=0.0
		var at:=Vector2.ZERO
		var max_pt:=Vector2.ZERO
		var worst:=0.0
		for o:Array in course.observations:
			var station:float=o[0]
			var point:=Vector2(o[1],o[2])
			for edge:Array in stamped:
				if station>=float(edge[7])-.05 and station<=float(edge[8])+.05:
					var t:=clampf((station-float(edge[7]))/(float(edge[8])-float(edge[7])),0,1)
					var fit:float=scene._deck_height(point,lerpf(edge[4],edge[5],t),course.route)
					var delta:=absf(fit-float(o[5]))
					diffs.append(delta)
					if delta>worst:
						worst=delta
						max_pt=point
					if prev_s>=0 and station>prev_s+.1:
						var slope:=absf((fit-prev_fit)/(station-prev_s))
						if slope>steep:
							steep=slope
							at=point
					prev_s=station
					prev_fit=fit
					break
		diffs.sort()
		var p95:float=diffs[floori((diffs.size()-1)*.95)]
		print("FQ_SURVEY_OBS ",course.id," n=",diffs.size()," p95_m=",p95," worst_m=",worst," worst_at=",max_pt," period_grade=",steep," grade_at=",at)
		_check(diffs.size()==course.observations.size() and p95<1.4 and worst<2.5,"elevation fit covers the entire observed survey "+course.id)
