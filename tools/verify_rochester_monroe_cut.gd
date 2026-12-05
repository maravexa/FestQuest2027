## Verify the production road/terrain/route consumers over two actual grade
## levels. Run with a disposable FQ_CONTRACT_USER_ROOT, like other drive QA.
extends "res://tools/verify_festquest_rochester.gd"

const WB := Vector2(2129.2297363,1238.8013916)
const FIELD_LANDING := Vector2(2160.09,1258.37)
const FIELD_PAVEMENT := Vector2(2134.82,1281.82)
const EB := Vector2(2152.55,1252.02)
const WB_CROSS := Vector2(2133.84,1238.33)
const PORTAL_NORTH := Vector2(2118.11,1225.95)
const Cut = preload("res://ff27/scripts/rochester/rochester_monroe_cut.gd")


func _exercise() -> void:
	var tree := get_tree()
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var router := tree.current_scene.get_node("MapRouter") as MapRouter
	var start := Time.get_ticks_msec()
	while router.current_map_id != &"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()-start>60000:
			_check("normal project start reaches Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var player: CharacterBody3D = MapContext.instance.player
	var data: RefCounted = map._boot_data
	var cut: RefCounted=data.vertical_alignment.monroe_cut
	_check("Monroe fit validates both exact production carriageways",cut.enabled)
	var changed: Dictionary=data.roads.duplicate()
	var crossing_tile: Array=changed["8,4"].duplicate()
	crossing_tile.append([WB_CROSS.x,WB_CROSS.y,WB_CROSS.x-15.0,WB_CROSS.y,0.0,0.0,3.5,"New same-tier ramp","","test"])
	changed["8,4"]=crossing_tile
	var stale:=Cut.new()
	stale.prepare(changed)
	_check("A newly shared same-tier ramp disables the imported fit atomically",not stale.enabled)
	var low: float = data._deck_height(WB,0.0,"I-490")
	var native: float=data._elevation(WB.x,WB.y)+data.grade._terrain_detail.residual_at(WB)
	var west_frame:=_section_at(data,WB,"437635560")
	var west_cross_frame:=_section_at(data,WB_CROSS,"437635560")
	var east_frame:=_section_at(data,EB,"437635576")
	var north_bridge:=_section_at(data,WB_CROSS,"437635577")
	var south_bridge:=_section_at(data,EB,"437635577")
	var sep_n:=north_bridge.y-west_cross_frame.y
	var sep_s:=south_bridge.y-east_frame.y
	_check("Westbound pavement matches the surveyed lower corridor (%.3f m, source %.3f m)"%[west_frame.y,native],
		absf(west_frame.y-150.76)<0.10 and (data.grade._terrain_detail.quality==0 or absf(west_frame.y-native)<0.48))
	_check("Both maintained bridge/approach decks remain above I-490 (%.2f m / %.2f m top-to-top, not signed clearance)"%[sep_n,sep_s],
		sep_n>5.3 and sep_s>5.3 and sep_n<6.2 and sep_s<6.2 and absf(north_bridge.y-156.61)<0.16 and absf(south_bridge.y-156.40)<0.16)
	_check("The north off-ramp retains its same-tier NY-31 junction",
		absf(data._deck_height(PORTAL_NORTH,0.0,"Exit 18 Interstate 490 Westbound to Monroe Avenue")-
			data._deck_height(PORTAL_NORTH,0.0,"S-31"))<0.025)
	var field_landing:=_section_at(data,FIELD_LANDING,"437635709")
	var field_surface:=_section_at(data,FIELD_PAVEMENT,"437635709")
	var ground:float=data.grade.sample(FIELD_PAVEMENT)
	var worst_upper:=0.0
	for label:String in ["monroefield_ny31","monroefield_field","monroefield_ebexit","monroefield_ebentry","monroefield_wbexit","monroefield_wbentry"]:
		var summary:Dictionary=data.vertical_alignment.repairs.active.get(label,{})
		_check("Exact state course active: "+label,not summary.is_empty())
		worst_upper=maxf(worst_upper,summary.get("max_grade",1.0))
	_check("The zero-tier Field street/NY-31 shared landing follows bridge returns, not bare earth",
		absf(field_landing.y-156.26)<0.13 and absf(data._deck_height(FIELD_LANDING,0.0,"Field Street")-
			data._deck_height(FIELD_LANDING,0.0,"S-31"))<.025)
	_check("Field Street exposed pavement and its terrain seat follow class-2 ground",
		absf(field_surface.y-155.45)<0.2 and field_surface.y-ground>=.12 and field_surface.y-ground<=.45)
	_check("Surface corridor curves do not reproduce the false 35%% grade (worst %.2f%%)"%(worst_upper*100),worst_upper<=.065)
	var peak := 0.0
	for list: Array in [cut.WEST_ROWS,cut.EAST_ROWS]:
		for row: Array in list:
			var a := Vector2(row[0],row[1])
			var b := Vector2(row[2],row[3])
			var steps := ceili(a.distance_to(b))
			var prev: float=data._deck_height(a,0.0,"I-490")
			for i in range(1,steps+1):
				var p := a.lerp(b,float(i)/steps)
				var next: float=data._deck_height(p,0.0,"I-490")
				if cut.weight_at(p.x)>0.05:
					peak=maxf(peak,absf(next-prev)*steps/a.distance_to(b))
				prev=next
	_check("Lower freeway has gradual, shared curves through both fades (peak %.2f%%)"%(peak*100.0),peak<0.045)
	var dest := Vector2(2020.9,1249.7)
	var gps: Dictionary = data.road_router.route(Vector3(WB.x,low,WB.y),dest,data._deck_height(dest,0.0,"I-490"))
	_check("Westbound GPS stays on its carriageway and snaps to the corrected height",
		gps.status=="ok" and gps.road_names.size()>2 and gps.road_names.count("I-490")==gps.road_names.size()
		and absf(gps.heights[0]-low)<0.04)
	player.global_position=Vector3(WB.x,low+2.0,WB.y)
	start=Time.get_ticks_msec()
	while (not map._loaded.has(Vector2i(8,4)) or not map._loaded.has(Vector2i(8,5))) and Time.get_ticks_msec()-start<25000:
		await tree.process_frame
	await tree.physics_frame
	await tree.physics_frame
	var supports := 0
	var colliders := []
	for point: Vector3 in [west_frame,east_frame,north_bridge,south_bridge,field_surface]:
		var ray:=PhysicsRayQueryParameters3D.create(point+Vector3.UP*0.55,point-Vector3.UP*0.55,1,[player.get_rid()])
		ray.hit_back_faces=false
		var hit:=map.get_world_3d().direct_space_state.intersect_ray(ray)
		if hit.is_empty():
			colliders.append(["no hit",point])
			continue
		colliders.append([hit.collider.name,hit.position.y])
		if str(hit.collider.name)=="RochesterRoadCollider" and absf(hit.position.y-point.y)<0.046:
			supports+=1
	_check("Actual streamed physics supports both separated decks and Field Street (%d/5) %s"%[supports,str(colliders)],supports==5)
	print("FQ_MONROE_PROOF ", JSON.stringify({"pavement_wb":west_frame.y,"earthwork_wb":data.grade.sample(WB),
		"pavement_eb":east_frame.y,"wb_lidar":native,"wb_bank_minus_45":data.grade.sample(WB+Vector2(-4.59,-44.76)),
		"wb_bank_plus_45":data.grade.sample(WB+Vector2(4.59,44.76)),
		"field_pavement_m":field_surface.y,"field_terrain_m":ground,"field_landing_m":field_landing.y,
		"field_courses_max_grade":worst_upper,"upper_wb":north_bridge.y,"upper_eb":south_bridge.y}))
	tree.quit(0 if _fail==0 else 1)



func _section_at(data: RefCounted, p: Vector2, source_id: String) -> Vector3:
	var best := INF
	var point := Vector3.INF
	var iz:=floori(p.y/256.0)
	var candidates:Array=data.roads.get("8,4",[]).duplicate()
	if iz==5:candidates.append_array(data.roads.get("8,5",[]))
	for row: Array in candidates:
		if str(row[9])!=source_id:
			continue
		for frame: Dictionary in data._sample_sections(row,{},false):
			var center: Vector3=frame.mid
			var distance:=p.distance_squared_to(Vector2(center.x,center.z))
			if distance<best:
				best=distance
				point=center
	return point
