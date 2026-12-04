## Exercise the shipped scene entry point. Optional captures use a private display.
extends "res://tools/verify_festquest_rochester.gd"

func _exercise() -> void:
	var tree:=get_tree()
	tree.current_scene=null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var shell:=tree.current_scene
	var router:MapRouter=shell.get_node("MapRouter")
	var started:=Time.get_ticks_msec()
	while router.current_map_id!=&"fq_rochester" or router._transitioning or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec()-started>105000:
			_check("normal entry loaded Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map:Node3D=MapContext.instance.active_map
	var river:RefCounted=map._genesee
	_check("USGS reaches load as one river and preserve islands",river.ready and river.wet(Vector2(-280,-8680))
		and river.wet(Vector2(-150,-8680)) and not river.wet(Vector2(-210,-8680)))
	var stations: Array[Vector2]=[Vector2(-5530,6100),Vector2(-3260,4000),Vector2(-640,2000),
		Vector2(260,-188.52),Vector2(90,-700),Vector2(0,-1000),Vector2(-722,-2000),
		Vector2(-1102,-2720),Vector2(-1088,-2975),Vector2(-825,-4000),Vector2(-939,-6250),
		Vector2(1115,-11700)]
	var found:=0
	for p:Vector2 in stations:
		found+=int(river.wet(p))
	_check("12 independent wet checks from city edge through four known profiles to Lake Ontario",found==stations.size())
	_check("sidewalk and building areas don't flood and wet footprint rejection detects a crossing",
		not river.wet(Vector2(404,-200))
		and river.overlaps(PackedVector2Array([Vector2(320,-210),Vector2(410,-210),Vector2(410,-170),Vector2(320,-170)])))
	_check("river carves a submerged terrain sample without changing the road elevation source",
		is_equal_approx(river.submerged_terrain(Vector2(260,-188.52),152.0),river.pool_elevation(Vector2(260,-188.52))-river.bed_depth(Vector2(260,-188.52)))
		and is_equal_approx(river.submerged_terrain(Vector2(404,-200),150.0),150.0))
	var broad:=Vector2(260,-188.52)
	var banks:Vector2=river.channel_banks(broad)
	_check("Genesee at Broad Street keeps its actual ~136 metre cross-section",
		banks.y-banks.x>134.0 and banks.y-banks.x<138.0)
	var bed:float=river.bed_depth(broad)
	var level:float=river.pool_elevation(broad)
	var riverbed:=Vector3(broad.x,level-bed+0.18,broad.y)
	_check("the center channel is several metres deep, rather than a terrain shelf",bed>3.7
		and river.bed_depth(Vector2(1121,-11690))>6.0)
	_check("vehicle drive policy rejects a submerged sweep while leaving actual upper deck clearance",
		not map.vehicle_path_dry(riverbed,riverbed+Vector3(1,0,0))
		and not map.vehicle_path_dry(riverbed,riverbed)
		and map.vehicle_path_dry(Vector3(238,map._deck_height(Vector2(238,-188.52),0.6,"S-31")+0.18,-188.52),
			Vector3(285,map._deck_height(Vector2(285,-188.52),0.6,"S-31")+0.18,-188.52)))
	var shore:=Vector3(banks.x+0.5,level-0.12,broad.y)
	_check("dry land and a shallow bank are not treated as an invisible wall",
		map.vehicle_path_dry(shore,shore+Vector3(-1,0,0)))
	var below_bridge:=Vector2(278,-149)
	var tile:Vector2i=map._tile_for(below_bridge)
	if not map._loaded.has(tile):
		await map._load_tile(tile)
	await tree.physics_frame
	await tree.physics_frame
	var bank_level:float=river.pool_elevation(below_bridge)
	var ray:=PhysicsRayQueryParameters3D.create(Vector3(below_bridge.x,bank_level+0.2,below_bridge.y),
		Vector3(below_bridge.x,bank_level-12.0,below_bridge.y),1)
	var collider:=map.get_world_3d().direct_space_state.intersect_ray(ray)
	_check("native physics bed collider is deep; the change is not just a texture",
		not collider.is_empty() and collider.collider.is_in_group("rochester_ground_surface")
		and bank_level-float(collider.position.y)>3.3)
	_check("actual water surface uses the Vampirates shader without planar reflections",
		river.material().shader.resource_path=="res://ff27/shaders/ocean.gdshader"
		and river.material().get_shader_parameter("mesh_depth")==true
		and river.material().get_shader_parameter("use_planar")==false)
	_check("river render is spatially clustered into bounded 3D reaches",tree.get_nodes_in_group("rochester_genesee_water").size()<=40
		and tree.get_nodes_in_group("rochester_genesee_water").size()>15)
	var cases:=0
	for group:Dictionary in river.map_meshes():
		var points:PackedVector2Array=group.triangles
		if points.size()>0 and points.size()%3==0:
			cases+=1
	var player:CharacterBody3D=MapContext.instance.player
	var nav:CanvasLayer=map._navigation
	_check("full-scale map opens with the shared grouped river geometry",map.open_rochester_map() and cases>12
		and nav._map_view._water.size()==nav._minimap._water.size() and nav._map_view._water.size()>12)
	nav._map_view.focus_on(Vector2(120,-620),5700.0)
	await _record("river-map")
	nav.close_map()
	if is_instance_valid(map._high_falls):
		var falls:RefCounted=map._high_falls
		var lip:=float(falls.lip_z_at(-10))
		_check("horizontal water surfaces and landmark lip agree on the 28.7 m drop",absf(river._lip(-10)-lip)<0.001
			and absf(river.pool_elevation(Vector2(-10,lip+0.5))-river.pool_elevation(Vector2(-10,lip-0.5))-28.7)<0.05)
		var forbidden:=0
		for rows:Array in map._roads.values():
			for r:Array in rows:
				forbidden+=int(falls.replaces_road(r))
		_check("the walkway is not a car route; non-bridge streets remain routable",forbidden==0
			and map.route_to_waypoint(player.global_position,Vector2(725,-11507)).get("status")=="ok")
		var falls_approach:=Vector2(-320,-954)
		var directions:Dictionary=map.route_to_waypoint(player.global_position,falls_approach)
		_check("the High Falls shortcut routes to Browns Race on the mainland",directions.get("status")=="ok"
			and float(directions.get("length_m",0.0))>650.0)
		await _key(KEY_B)
		var dev_open:bool=map.open_rochester_map()
		var travel:String=await map.fast_travel_dev_on_foot(falls_approach,false) if dev_open else "Dev map unavailable"
		_check("Dev fast travel has a collision-safe west-bank landing",
			travel.is_empty() and Vector2(player.global_position.x,player.global_position.z).distance_to(falls_approach)<12.0)
	var dest:=Vector2(-195,-1065)
	if not OS.get_environment("FQ_GENESEE_CAPTURE").is_empty():
		player.set_physics_process(false)
		player.global_position=Vector3(dest.x,152.0,dest.y)
		var center:Vector2i=map._tile_for(dest)
		map._requeue(dest)
		for x in range(-1,2):
			for z in range(-1,2):
				var cell:=center+Vector2i(x,z)
				if not map._loaded.has(cell):
					await map._load_tile(cell)
		map._sync_ground_cover()
		var cycle:DayNightCycle=shell.get_node("DayNightCycle")
		cycle.set_rochester_local_datetime("2027-08-01T14:00")
		var camera:=Camera3D.new()
		map.add_child(camera)
		camera.global_position=Vector3(-160,171,-1095)
		camera.look_at(Vector3(-15,133,-906))
		camera.current=true
		await _record("high-falls-from-bridge")
		camera.global_position=Vector3(67,211,-1307)
		camera.look_at(Vector3(-151,141,-1000))
		await _record("pont-de-rennes-overhead")
	tree.quit(0 if _fail==0 else 1)


func _record(name:String)->void:
	var out:=OS.get_environment("FQ_GENESEE_CAPTURE")
	if out.is_empty():
		return
	for _i in range(5):
		await RenderingServer.frame_post_draw
	var frame:=get_viewport().get_texture().get_image()
	if frame:
		frame.save_png(out.path_join(name+".png"))

