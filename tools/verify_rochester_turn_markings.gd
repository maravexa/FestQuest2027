## Actual streamed Rochester road paint acceptance (disposable profile).
extends "res://tools/verify_festquest_rochester.gd"

const Marks = preload("res://ff27/scripts/roads/rochester_turn_markings.gd")
const Profiles = preload("res://ff27/scripts/roads/rochester_turn_marking_profiles.gd")
const Layout = preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const StopCorner := Vector2i(-1,-2)
const TurnCorner := Vector2i(1,-1)


func _exercise() -> void:
	var tree := get_tree()
	var boot := Time.get_ticks_msec()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var router := tree.current_scene.get_node("MapRouter") as MapRouter
	while router.current_map_id!=&"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()-boot>45_000:
			_check("actual production menu reached Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map := MapContext.instance.active_map
	var player := MapContext.instance.player
	var first_node := map._loaded[StopCorner].get_node_or_null("RochesterTurnMarkings") as MeshInstance3D
	var stop_defs: Array = first_node.get_meta("marking_approaches",[]) if first_node else []
	_check("West Main has four single-direction stop bars and no invented turn-only assignments",
		stop_defs.size()==4 and stop_defs.all(func(a: Dictionary):
			return a.marked_lanes==1 and a.bars.size()==1 and a.left_turn.is_empty() and a.straight_right.is_empty()))
	_check("a 0.45 m West Main white stop line leaves >=1.22 m before the existing crosswalk",
		Marks.WEST_MAIN_BAR_M-Marks.BAR_DEPTH_M*0.5-Marks.WEST_MAIN_CROSSWALK_END_M>=1.22)
	_check("no mark geometry in an unrelated tile or collider set",
		map._loaded[StopCorner].get_node_or_null("RochesterRoadCollider") != null and 		not map._loaded[Vector2i(0,-2)].has_node("RochesterTurnMarkings") and first_node!=null and first_node.get_child_count()==0)
	await tree.physics_frame
	await tree.physics_frame
	_check("all four West Main bars sit within their rendered/colliding approach surfaces",_check_projection(map,first_node))

	if _visual() and first_node:
		await _shot(map,Vector3(-117,map._deck_height(Vector2(-117,-276),0.0,"West Main Street")+4.8,-276),
			Vector3(-92,map._deck_height(Vector2(-92,-284),0.0,"West Main Street"),-284),"west-main-stop-bars")

	var p := Profiles.SOUTH_BROAD + Vector2(-12,-44)
	player.set_physics_process(false)
	player.global_position = Vector3(p.x,map.elevation_at(p.x,p.y)+2.0,p.y)
	for frame in 360:
		await tree.process_frame
		if map._center==map._tile_for(p) and map._loaded.has(TurnCorner):
			break
	await tree.physics_frame
	await tree.physics_frame
	var cell: Node3D = map._loaded.get(TurnCorner)
	var node := cell.get_node_or_null("RochesterTurnMarkings") as MeshInstance3D if cell else null
	var arms: Array = node.get_meta("marking_approaches",[]) if node else []
	_check("South Avenue upstream of East Broad uses one authored two-lane same-direction approach",arms.size()==1
		and arms[0].source_id==Profiles.SOUTH_INBOUND_ID and arms[0].marked_lanes==2 and arms[0].bars.size()==2)
	if arms.size()==1:
		var arm: Dictionary = arms[0]
		var v: Vector2 = arm.travel
		var driver_right := Vector2(-v.y,v.x)
		_check("two repeat left arrows and two repeat straight-right arrows physically occupy their intended lanes",
			arm.left_turn.size()==2 and arm.straight_right.size()==2 and
			driver_right.dot(_flat(arm.straight_right[0]-arm.left_turn[0]))>3.0 and
			driver_right.dot(_flat(arm.bars[1]-arm.bars[0]))>3.0)
		_check("both arrow sets repeat upstream and remain separated from the stop lines",
			v.dot(_flat(arm.left_turn[0]-arm.left_turn[1]))>12.0 and
			v.dot(_flat(arm.bars[0]-arm.left_turn[0]))>4.0 and v.dot(_flat(arm.mouth-arm.bars[0]))>3.0)
	else:
		_check("two defined arrow sets exist",false)
	_check("South/East Broad paint is part of the actual tile draw; each sampled vertex touches the correct asphalt top",
		_check_projection(map,node))
	_check("arrow outlines contain both arms of the combined straight-and-right shape; there is no left/right mirroring error",
		Marks._outline("left").has(Vector2(-0.53,0.24)) and Marks._outline("through_right").size()>7
		and _has_right_tip(Marks._outline("through_right")))
	var row: Array = map._roads["1,-1"].filter(func(r: Array): return Profiles.south_lanes(r))[0]
	var sections: Array = map._sample_production_sections(row)
	var first_width: float = sections.front().width
	Marks.limit_stripes(row,sections,map._road_topology)
	_check("existing dashed lane divider is clipped at the authored stop line without changing the road profile",
		is_equal_approx(sections.front().width,first_width) and sections.front().paint_clearance>0.60
		and sections.back().paint_clearance<0.45625)

	var width := Layout.inbound_lane_spans(row,false,4.2)[0]
	var copy := row.duplicate(true)
	copy[5]=1.0
	_check("South profile rejects a same-ID bridge, and the current approach keeps two 3.5 m lanes and no outbound lane",
		not Profiles.south_lanes(copy) and Layout.inbound_lane_spans(row,true,4.2).is_empty()
		and Layout.inbound_lane_spans(row,false,4.2).size()==2
		and absf(absf(width.y-width.x)-3.528)<0.005)
	if _visual() and arms.size()==1 and not arms[0].left_turn.is_empty():
		var arm: Dictionary = arms[0]
		var heading: Vector2 = arm.travel
		var start: Vector3 = ((arm.left_turn[-1]+arm.straight_right[-1])*0.5)-Vector3(heading.x,0.0,heading.y)*7.8
		var at: Vector3 = (arm.bars[0]+arm.bars[1])*0.5
		await _shot(map,start+Vector3.UP*3.05,at,"south-broad-driver-lanes")
		await _shot(map,start+Vector3.UP*12.0,at,"south-broad-two-lane-overview")

	tree.quit(0 if _fail==0 else 1)


func _check_projection(map: Node3D, node: MeshInstance3D) -> bool:
	if node==null or node.mesh.get_surface_count()!=1 or node.get_child_count()!=0:
		return false
	var verts: PackedVector3Array = node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	if verts.size()<100 or verts.size()>7000:
		return false
	var queries := 0
	var worst := 0.0
	for i in range(0,verts.size(),maxi(1,verts.size()/350)):
		var p := node.to_global(verts[i])
		var query := PhysicsRayQueryParameters3D.create(p+Vector3.UP*0.10,p-Vector3.UP*0.055,1)
		var hit := map.get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty() or hit.collider.name!="RochesterRoadCollider":
			return false
		worst=maxf(worst,absf(p.y-hit.position.y))
		if absf((p.y-hit.position.y)-Marks.SURFACE_LIFT_M)>0.005:
			return false
		queries+=1
	print("FQ_TURN_MARKS ray_count=",queries," vertices=",verts.size()," max_lift_m=",worst)
	return queries>60


func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x,v.z)


func _has_right_tip(outline: PackedVector2Array) -> bool:
	for p: Vector2 in outline:
		if p.distance_squared_to(Vector2(0.53,0.16))<0.0001:
			return true
	return false


func _visual() -> bool:
	return OS.get_environment("FQ_TURN_MARKING_CAPTURE")=="1" and DisplayServer.get_name().to_lower()!="headless"


func _shot(map: Node3D, position_: Vector3, toward: Vector3, label: String) -> void:
	var shell := get_tree().current_scene
	var clock := shell.get_node_or_null("DayNightCycle") as DayNightCycle
	if clock:
		clock.set_time_paused(true)
		clock.set_fog_enabled(false)
		clock.skip_to_phase(&"noon")
	var camera := Camera3D.new()
	map.add_child(camera)
	camera.global_position=position_
	camera.look_at(toward)
	camera.fov=61.0
	camera.make_current()
	for f in 520:
		await RenderingServer.frame_post_draw
		if f>=14 and map._queue.is_empty() and not is_instance_valid(map._stream_stage):
			break
	var raster := get_viewport().get_texture().get_image()
	_check("saved production raster "+label,
		not raster.is_empty() and raster.save_png(OS.get_environment("FQ_CONTRACT_USER_ROOT")+"/"+label+".png")==OK)
	camera.queue_free()
