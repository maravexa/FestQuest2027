## Native or headless real main menu, camera overlays, live clocks and traffic.
extends "res://tools/verify_festquest_rochester_waypoints.gd"

const Tower := preload("res://ff27/scripts/rochester/rochester_tower_cameras.gd")
const Overlay := preload("res://shared/ui/overlay_host.gd")

func _exercise() -> void:
	var tree:=get_tree()
	var started:=Time.get_ticks_msec()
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
		if Time.get_ticks_msec()-started>135000:
			_check("real menus boot into Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	var player:CharacterBody3D=MapContext.instance.player
	var nav:CanvasLayer=map.get_node("RochesterNavigation")
	var cams:Node3D=map.get_node("RochesterTowerCameras")
	var sites:Array[Dictionary]=cams.source_sites()
	var seen:Dictionary={}
	for row:Dictionary in sites:
		seen[row.id]=row
	_check("real gameplay and both official sources install verified placements",
		map.is_content_ready() and seen.size()==sites.size() and seen.has("hifld-10771") and seen.has("faa-36-025767"))
	if seen.has("hifld-10771") and seen.has("faa-36-025767"):
		_check("FAA/City monopole and HIFLD guyed tower retain source height and projection",
			Vector2(seen["faa-36-025767"].point).distance_to(Vector2(3841.15,-2542.40))<0.04
			and is_equal_approx(float(seen["faa-36-025767"].tower_height),42.1)
			and is_equal_approx(float(seen["hifld-10771"].tower_height),48.2))
	var wait_at:=Time.get_ticks_msec()
	while (not player.is_on_floor() or not is_instance_valid(map._street_traffic)
			or map._street_traffic.debug_snapshot().actors.size()<12) and Time.get_ticks_msec()-wait_at<12000:
		await tree.process_frame
	var original_transform:=player.global_transform
	var original_camera:=get_viewport().get_camera_3d()
	var original_floor:Vector2i=map._tile_for(Vector2(player.global_position.x,player.global_position.z))
	var original_rides:Array[CharacterBody3D]=map._rides.duplicate()
	var original_ids:PackedInt32Array=map._street_traffic.debug_snapshot().actors
	var clock:DayNightCycle=shell.get_node("DayNightCycle")
	var clock_before:=clock.rochester_utc_seconds()
	await _key(KEY_M)
	_check("M exposes the shared Cameras button in live gameplay without Dev Tools",
		nav.is_map_open() and nav._camera_button.is_visible_in_tree() and not nav._camera_button.disabled)
	await _capture_waypoint("radio-cameras-map")
	_press(nav._overlay,"Cameras")
	await tree.process_frame
	_check("real map button enters an owned overlay, unpauses simulation and gates gameplay input",
		cams.viewing() and not nav.is_map_open() and not tree.paused and not player.is_input_enabled()
		and Overlay.blocked(cams) and cams._mask.visible)
	var ok:bool=await _wait_live(cams,24000)
	_check("first camera reveals a real I-490 carriageway after its detailed tile ring comes online",
		ok and cams._focal_road=="I-490")
	var camera:Camera3D=cams._camera
	Input.action_press("move_forward")
	for tick in 12:
		await tree.physics_frame
	Input.action_release("move_forward")
	_check("one existing World3D and one active view, held input does not move the player",
		is_instance_valid(camera) and get_viewport().get_camera_3d()==camera and camera.get_world_3d()==player.get_world_3d()
		and player.global_transform.is_equal_approx(original_transform))
	if ok:
		var idle_at:=Time.get_ticks_msec()
		while int(map._street_traffic.debug_snapshot().observer_actors)<3 and Time.get_ticks_msec()-idle_at<9000:
			await tree.process_frame
		var before:=_nearby_positions(map._street_traffic,cams.traffic_anchor())
		await tree.create_timer(0.70).timeout
		var after:=_nearby_positions(map._street_traffic,cams.traffic_anchor())
		var moved:=0
		for id:int in before.keys():
			if after.has(id) and Vector3(before[id]).distance_to(after[id])>0.25:
				moved+=1
		_check("live feed includes continued movement from real tagged traffic actors",moved>=1)
		print("FQ_TOWER_MOVING ",moved," of ",before.size()," actors at first camera")
		var a_visible:bool=await _wait_car_on_screen(map,camera,7000)
		_check("I-490 lens frames a resident moving car with clear line of sight",a_visible)
		await _capture_waypoint("radio-camera-central")
	var idx:int=cams._index
	_press(cams._bar,"Previous")
	await tree.process_frame
	_check("Previous wraps the first site to the last and retains the same camera object",
		idx==0 and cams._index==sites.size()-1 and cams._camera==camera and cams._mask.visible)
	var second_ok:bool=await _wait_live(cams,27000)
	_check("a distant feed streams and becomes live without re-creating Camera3D",second_ok and cams._camera==camera)
	if second_ok:
		var wait_remote:=Time.get_ticks_msec()
		while int(map._street_traffic.debug_snapshot().observer_actors)<2 and Time.get_ticks_msec()-wait_remote<10000:
			await tree.process_frame
		var resident_tower:bool=false
		var own_tile:=Tower.tile_for(sites[cams._index].point)
		if map._loaded.has(own_tile):
			resident_tower=map._loaded[own_tile].get_node_or_null("RadioSite_%s"%sites[cams._index].id)!=null
		else:
			var tower_tile:=Node3D.new()
			cams.mount_tile(tower_tile,own_tile,func(p:Vector2)->float: return map.elevation_at(p.x,p.y))
			resident_tower=tower_tile.get_node_or_null("RadioSite_%s"%sites[cams._index].id)!=null
			tower_tile.free()
		_check("source tower is placed in its owning ordinary production tile",resident_tower)
		_check("distant viewpoint targets a resolved road, not an empty field",
			not cams._focal_road.is_empty() and map._loaded.has(Tower.tile_for(Vector2(cams._target.x,cams._target.z))))
		_check("remote site contains simulated actors while player floor remains resident",
			map._loaded.has(original_floor) and int(map._street_traffic.debug_snapshot().observer_actors)>=2)
		await _capture_waypoint("radio-camera-regional")
	_check("camera cycling preserves near-player traffic IDs, clock and vehicle instances",
		_shared_ids(original_ids,map._street_traffic.debug_snapshot().actors)>=5 and clock.rochester_utc_seconds()>clock_before
		and map._rides==original_rides and map._loaded.size()<=68)
	var original_anchor_count:int=map._loaded.size()
	await _key(KEY_BRACKETRIGHT)
	_check("keyboard Next wraps and shares the same catalog as visible controls",cams._index==0)
	# Exit while the next station is still preparing; no queued publication
	# is allowed to take control of the camera later.
	await _key(KEY_ESCAPE)
	await tree.process_frame
	print("FQ_TOWER_EXIT observing=",cams.viewing()," paused=",tree.paused," map=",nav.is_map_open(),
		" hud=",nav.visible," modal=",Overlay.blocked(cams)," input=",player.is_input_enabled(),
		" pose=",player.global_transform.is_equal_approx(original_transform),
		" camera=",get_viewport().get_camera_3d()==original_camera)
	_check("Escape restores previous camera, input, own HUD, and no underlying pause",
		not cams.viewing() and not tree.paused and not nav.is_map_open() and nav.visible
		and not Overlay.blocked(cams) and player.is_input_enabled() and player.global_transform.is_equal_approx(original_transform)
		and get_viewport().get_camera_3d()==original_camera)
	await tree.create_timer(0.33).timeout
	_check("closing releases remote tiles without evicting the player's floor",
		map._loaded.size()<=original_anchor_count and map._loaded.has(original_floor)
		and map._tower_center==Tower.INVALID_TILE and get_viewport().get_camera_3d()==original_camera)
	print("FQ_TOWER_READY ",sites.size()," sites result=",_fail)
	tree.quit(0 if _fail==0 else 1)


func _wait_live(cams:Node3D,timeout:int)->bool:
	var deadline:=Time.get_ticks_msec()+timeout
	while cams.viewing() and not cams._live and Time.get_ticks_msec()<deadline:
		await get_tree().process_frame
	return cams._live


func _wait_car_on_screen(map:Node3D,camera:Camera3D,timeout:int)->bool:
	var deadline:=Time.get_ticks_msec()+timeout
	while Time.get_ticks_msec()<deadline:
		await get_tree().physics_frame
		for actor:Dictionary in map._street_traffic._actors:
			var probe:Vector3=actor.pose+Vector3.UP*1.55
			if float(actor.speed)<1.0 or not camera.is_position_in_frustum(probe) or not map.ready_for_motion(probe):
				continue
			var query:=PhysicsRayQueryParameters3D.create(camera.global_position,probe,1)
			var hit:=map.get_world_3d().direct_space_state.intersect_ray(query)
			if hit.is_empty():
				print("FQ_TOWER_ONSCREEN id=",actor.id," road=",actor.arc.get("name","")," pixel=",camera.unproject_position(probe))
				return true
	return false


func _nearby_positions(traffic:Node3D,eye:Vector3)->Dictionary:
	var snapshots:Dictionary={}
	for a:Dictionary in traffic._actors:
		var p:Vector3=a.pose
		if Vector2(p.x-eye.x,p.z-eye.z).length()<420.0:
			snapshots[int(a.id)]=p
	return snapshots


func _shared_ids(a:PackedInt32Array,b:PackedInt32Array)->int:
	var count:=0
	for id:int in a:
		count+=int(b.has(id))
	return count
