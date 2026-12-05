## Real title, map, travel, rendering and on-foot physics. Disposable save only.
extends "res://tools/verify_festquest_rochester_waypoints.gd"

const Rail = preload("res://ff27/scripts/rochester/rochester_railing.gd")
const Terrace = preload("res://ff27/scripts/rochester/rochester_terrace_trail.gd")
const Falls = preload("res://ff27/scripts/rochester/rochester_high_falls.gd")


func _exercise() -> void:
	var tree := get_tree()
	var native := DisplayServer.get_name()!="headless"
	var start := Time.get_ticks_msec()
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var shell:=tree.current_scene
	var controller:=shell.get_node("OverworldController")
	var router:=shell.get_node("MapRouter") as MapRouter
	while router._transitioning or router.current_map_id!=&"fq_rochester" or controller._booting:
		if Time.get_ticks_msec()-start>100000:
			_check("real menu reached Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D=MapContext.instance.active_map
	var player:=MapContext.instance.player as CharacterBody3D
	var nav: CanvasLayer=map.get_node("RochesterNavigation")
	await _key(KEY_B)
	await _key(KEY_M)
	_pick_playtest(nav,Terrace.LABEL)
	var view: Control=nav._map_view
	var icon_at: Vector2=view._to_view(Terrace.ARRIVAL)
	_check("the real Dev map exposes a named park fast-travel pin",nav.waypoint_position()==Terrace.ARRIVAL and view._travel_at(icon_at).get("label")==Terrace.LABEL)
	await _click_ui(icon_at)
	_check("clicking the pin opens the common on-foot confirmation",nav._fast_travel_dialog.visible)
	if not nav._fast_travel_dialog.visible:
		tree.quit(1)
		return
	if native:
		await _capture_waypoint("terrace-map-pin")
	_press(nav._fast_travel_dialog,"Travel")
	await _wait_travel(nav)
	var arrived:=Vector2(player.global_position.x,player.global_position.z)
	_check("fast travel actually lands at the fitted trail, not the lower bank",
		not nav.is_map_open() and arrived.distance_to(Terrace.ARRIVAL)<1.4 and player.global_position.y>151.4 and player.global_position.y<154.0)
	if nav.is_map_open():
		_check("travel failure detail: "+nav._waypoint_readout.text,false)
		tree.quit(1)
		return
	if map.can_dev_fast_travel():
		await _key(KEY_B)
	var course: RefCounted=map._terrace_trail
	var rail_hits:=0
	var path_hits:=0
	var owner_tiles:={}
	var max_grade:=0.0
	var max_path_grade:=0.0
	var buried:=0
	var max_step:=0.0
	var tested:=0
	var paved_overlap:=0
	var paved_covered:=0
	var exposed_road:=0
	var space:=map.get_world_3d().direct_space_state
	for i in course.sections.size()-1:
		var a:Dictionary=course.sections[i]
		var b:Dictionary=course.sections[i+1]
		var p:Vector3=(a.center+b.center)*0.5
		var delta:Vector3=b.center-a.center
		var ay:float=course.approach_height(Vector2(a.center.x,a.center.z),a.center.y)
		var by:float=course.approach_height(Vector2(b.center.x,b.center.z),b.center.y)
		p.y=(ay+by)*0.5
		if float(a.s)>4.5 and not course.paved_at(Vector2(p.x,p.z)):
			var grade:=absf(by-ay)/maxf(0.01,Vector2(delta.x,delta.z).length())
			if float(a.s)<19.0:
				max_grade=maxf(max_grade,grade)
			else:
				max_path_grade=maxf(max_path_grade,grade)
		var lateral:Vector3=a.side
		var ground:=float(map._grade.triangle_height(Vector2(p.x,p.z)))
		# Dense runs of probes across the full original width near the road,
		# not just on the walk centerline. A hidden floor under asphalt is a fail.
		if float(a.s)<12.0:
			for offset:float in [-0.85,-0.5,0.0,0.5,0.85]:
				var at:=p+lateral*float(a.half)*offset
				if not course.paved_at(Vector2(at.x,at.z)):
					continue
				paved_overlap+=1
				var q:=PhysicsRayQueryParameters3D.create(at+Vector3.UP*2.0,at-Vector3.UP*2.0,1,[player.get_rid()])
				for attempt in 5:
					var hit:=space.intersect_ray(q)
					if hit.is_empty():
						break
					if attempt==0 and hit.collider.is_in_group("rochester_road_surface"):
						exposed_road+=1
					if hit.collider.is_in_group("rochester_park_path"):
						paved_covered+=1
						break
					var excludes:Array[RID]=q.exclude
					excludes.append(hit.rid)
					q.exclude=excludes
		# Walking can use the public asphalt across the short entrance;
		# require the raised path only outside the overlapping road footprint.
		if float(a.s)>4.5 and not course.paved_at(Vector2(p.x,p.z)):
			tested+=1
			max_step=maxf(max_step,absf(p.y-ground))
			if ground > p.y-0.015:
				buried+=1
				print("TERRACE_GROUND_OVERLAP ", p, " y=",ground)
			var q:=PhysicsRayQueryParameters3D.create(p+Vector3.UP,p-Vector3.UP*0.16,1,[player.get_rid()])
			var hit:=space.intersect_ray(q)
			if not hit.is_empty() and hit.collider.is_in_group("rochester_park_path"):
				path_hits+=1
				owner_tiles[hit.collider.get_parent()]=true
		if float(a.s)>11.0:
			var q:=PhysicsRayQueryParameters3D.create(p+Vector3.UP*0.75,p+Vector3.UP*0.75+lateral*(float(a.half)+0.5),1,[player.get_rid()])
			var hit:=space.intersect_ray(q)
			rail_hits+=int(not hit.is_empty() and hit.collider.is_in_group("rochester_park_railing"))
	_check("driven pavement footprint compiled; no raised trail collision inside the former overlap (%d probes, %d expose road)"%[paved_overlap,exposed_road],
		not course.pavement_masks.is_empty() and paved_overlap>=4 and exposed_road>0 and paved_covered==0)
	var metal:=Rail.make_material(Rail.Finish.GALVANIZED_STEEL)
	var timber:=Rail.make_material(Rail.Finish.WEATHERED_TIMBER)
	_check("both finishes have distinct color, roughness and normal maps and physical responses",
		metal.albedo_texture!=null and timber.albedo_texture!=null and metal.albedo_texture!=timber.albedo_texture
		and metal.roughness_texture!=null and timber.roughness_texture!=null
		and metal.normal_texture!=null and timber.normal_texture!=null and metal.metallic>0.6 and timber.metallic==0.0)
	_check("continuous walk collider across %d tiles (%d/%d center probes)"%[owner_tiles.size(),path_hits,tested],
		owner_tiles.size()>=2 and path_hits==tested and tested>60)
	_check("no terrain intrusion and ground supports trail center (max gap %.3fm; %d covered)"%[max_step,buried],buried==0 and max_step<0.85)
	_check("road-height transition and main path grades are bounded (%.2f%% / %.2f%%)"%
		[max_grade*100.0,max_path_grade*100.0],max_grade<=0.12 and max_path_grade<0.085)
	_check("gorge-side guard intercepts a capsule-height ray along the exposed walk (%d samples)"%rail_hits,rail_hits>60)
	var end_point:Vector3=course.sections[-1].center
	# Verify the join in genuine normal on-foot motion. Post-travel relocation
	# below is test setup only; movement after that uses production input.
	var bridge_pos:=Falls.bridge_at(0.982)
	player.global_position=bridge_pos+Vector3.UP*0.82
	player.velocity=Vector3.ZERO
	for _i in 10:
		await tree.physics_frame
	# Keep the normal simulation timestep; run the private real-input walk faster.
	Engine.physics_ticks_per_second=120
	Engine.time_scale=2.5
	var reached:=await _walk_to_end(player,course)
	Engine.time_scale=1.0
	_check("real avatar walks from bridge deck past the tile seam to the overlook",reached)
	_check("walk terminates at the upper overlook, not a lower-bank shortcut",player.global_position.distance_to(end_point)<3.0 and player.global_position.y>153.4)
	if native:
		await _captures_terrace(shell,map,player)
	var out:=FileAccess.open(OS.get_environment("FQ_CONTRACT_USER_ROOT")+"/result.json",FileAccess.WRITE)
	out.store_string(JSON.stringify({"failures":_fail,"floor_hits":path_hits,"floor_tested":tested,
		"tiles":owner_tiles.size(),"rails":rail_hits,"pavement_probes":paved_overlap,"pavement_covered":paved_covered,"exposed_road":exposed_road,"worst_entrance_grade":max_grade,"worst_path_grade":max_path_grade,"center_seat_gap":max_step,
		"walked":reached,"finish":str(player.global_position)}))
	out.close()
	tree.quit(0 if _fail==0 else 1)


func _walk_to_end(player: CharacterBody3D,course:RefCounted) -> bool:
	var stations: Array=course.sections
	var i:=0
	var grounded:=0
	var ticks:=0
	Input.action_press("move_forward")
	while i<stations.size() and ticks<8700:
		var here:=Vector2(player.global_position.x,player.global_position.z)
		var target:Vector3=stations[i].center
		var next:=Vector2(target.x,target.z)-here
		if next.length()<0.42:
			i+=1
			continue
		player.camera_gimbal.global_rotation.y=atan2(-next.x,-next.y)
		await get_tree().physics_frame
		ticks+=1
		grounded+=int(player.is_on_floor())
		if ticks%500==0:
			print("TERRACE_PROGRESS ",ticks," i=",i," pos=",player.global_position," desired=",target)
		if player.global_position.y<150.0:
			break
	Input.action_release("move_forward")
	print("TERRACE_WALK idx=",i,"/",stations.size()," grounded=",grounded,"/",ticks," pos=",player.global_position)
	return i>=stations.size() and ticks>0 and grounded>=ticks*0.97


func _captures_terrace(shell: Node,map: Node3D,player:CharacterBody3D) -> void:
	var clock:=shell.get_node("DayNightCycle") as DayNightCycle
	clock.set_time_paused(true)
	clock.skip_to_phase(&"noon")
	clock.set_fog_enabled(false)
	player.hide()
	var camera:=Camera3D.new()
	camera.fov=64
	map.add_child(camera)
	var shots:=[
		["terrace-from-bridge",Vector3(-107,153.3,-1174),Vector3(-69,152.8,-1154)],
		["terrace-aerial",Vector3(-64,224,-1212),Vector3(-39,151,-1150)],
		["terrace-road-seam",Vector3(-110,170,-1196),Vector3(-100,151.5,-1168)],
		["terrace-steel",Vector3(-63.8,154.38,-1150.9),Vector3(-58.2,154.18,-1151.2)],
		["terrace-timber",Vector3(-63.8,154.38,-1150.9),Vector3(-58.2,154.18,-1151.2)],
		["terrace-overlook",Vector3(16,156.4,-1124),Vector3(-33,145,-1060)],
	]
	for shot: Array in shots:
		if shot[0]=="terrace-timber":
			for tile:Node3D in map._loaded.values():
				var rail:=tile.get_node_or_null("RochesterTerraceRailing") as MeshInstance3D
				if rail:
					rail.material_override=Rail.make_material(Rail.Finish.WEATHERED_TIMBER)
		camera.global_position=shot[1]
		camera.look_at(shot[2])
		camera.make_current()
		for _i in 18:
			await RenderingServer.frame_post_draw
		var path:=OS.get_environment("FQ_CONTRACT_USER_ROOT")+"/"+str(shot[0])+".png"
		_check("native "+str(shot[0]), get_viewport().get_texture().get_image().save_png(path)==OK)
