## Production integration, plus optional native captures in a private Godot session.
extends "res://tools/verify_festquest_rochester.gd"

const Water = preload("res://ff27/scripts/rochester/rochester_waterfront.gd")


func _exercise() -> void:
	var tree := get_tree()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene,"Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene,"Start Game")
	await tree.scene_changed
	var shell := tree.current_scene
	var router: MapRouter = shell.get_node("MapRouter")
	var start := Time.get_ticks_msec()
	while router._transitioning or router.current_map_id!=&"fq_rochester" or shell.get_node("OverworldController")._booting:
		if Time.get_ticks_msec()-start>75000:
			_check("production menu enters Rochester",false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var player: CharacterBody3D = MapContext.instance.player
	var nav: CanvasLayer = map._navigation
	_check("north data and two federal water outlines loaded",map._waterfront.complete and map._waterfront.water.size()>=2)
	_check("existing road pack and old authored surface data are still active",map._heights.size()==1153*769*2 and not map._west_main_patch.is_empty())
	var joint := 0.0
	for x in range(-9200,9201,50):
		joint = maxf(joint,absf(map.elevation_at(x,-6144)-map._waterfront.elevation_at(x,-6144)))
	_check("extension terrain shares the old north edge without an elevation jump",joint<0.001)
	var lake:=Vector2(2000,-12900)
	_check("water is charted and scenery is instantiated, no GPS point in the open lake",
		map._waterfront.open_lake(lake) and not map.valid_rochester_map_target(lake)
		and not tree.get_nodes_in_group("rochester_open_water").is_empty())
	_check("open-lake terrain sits below its water plane",
		map.elevation_at(lake.x,lake.y)<Water.LEVEL-0.8)
	_check("water appearance uses a separate raster from road grade",
		map._waterfront.elevation_at(lake.x,lake.y,true)>map.elevation_at(lake.x,lake.y)+0.25)
	var route: Dictionary = map.route_to_waypoint(player.global_position,Water.PORT)
	print("WATERFRONT ROUTE result=",route.get("status")," distance=",route.get("length_m",0)," points=",route.get("points",[]).size())
	_check("directed road network connects the downtown spawn to North River Street",
		route.get("status")=="ok" and float(route.get("length_m",0))>11000.0)
	if route.get("status")=="ok":
		var points: PackedVector2Array = route.points
		_check("route follows the mapped north extension to the port",points.size()>50 and points[-1].distance_to(Water.PORT)<4.0)
	var cycle: DayNightCycle = shell.get_node("DayNightCycle")
	_check("playtest can set internal Rochester civil time",cycle.set_rochester_local_datetime("2027-08-02T02:00"))
	var off: Dictionary = map.rochester_traffic_snapshot()
	cycle.set_rochester_local_datetime("2027-08-02T17:00")
	var peak: Dictionary = map.rochester_traffic_snapshot()
	_check("traffic uses the game date/hour and changes between 2 AM and PM rush",
		off.get("local_stamp","")=="Mon 2:00 AM" and peak.get("local_stamp","")=="Mon 5:00 PM"
		and off.get("revision",0)!=peak.get("revision",0) and peak.get("segments",[]).size()>3000)
	_check("map opens without a vertical header",map.open_rochester_map()
		and nav._map_view.get_global_rect().is_equal_approx(get_viewport().get_visible_rect()))
	nav._playtest_button.pressed.emit()
	var clicked := false
	for b: Node in nav._playtest_choices.get_children():
		if b is Button and b.text=="Port & Waterfront":
			b.pressed.emit()
			clicked=true
			break
	_check("Port & Waterfront shortcut sets a routed pin",clicked and nav._waypoint==Water.PORT and nav._route_status=="ok")
	await _record("port-and-piers")
	nav._traffic_toggle.button_pressed=true
	_check("traffic shading can be turned on without altering the GPS pin",nav._traffic_key.visible
		and nav._waypoint==Water.PORT and nav._route_status=="ok")
	for _i in range(30):
		nav._map_view.zoom_at(1.0,nav._map_view.size*0.5)
	await _record("metro-pm-traffic")
	nav._traffic_toggle.button_pressed=false
	_check("traffic shading can be turned off while leaving route present",not nav._traffic_key.visible and nav._waypoint==Water.PORT)
	nav.close_map()
	await _key(KEY_B)
	_check("developer map authorizes optional waterfront fast travel",map.can_dev_fast_travel() and map.open_rochester_map())
	var landed: String = await map.fast_travel_dev_on_foot(Water.PORT,false)
	_check("waterfront dev travel finds loaded, collision-safe mainland",
		landed.is_empty() and Vector2(player.global_position.x,player.global_position.z).distance_to(Water.PORT)<16.0)
	var cell: Vector2i = map._tile_for(Water.PORT)
	if not map._loaded.has(cell):
		await map._load_tile(cell)
	await tree.physics_frame
	await tree.physics_frame
	var harbor_road: Dictionary = map._street_match(Vector3(Water.PORT.x,map._deck_height(Water.PORT,0.0,"North River Street"),Water.PORT.y))
	_check("North River Street has drivable loaded terrain and a named route",map.ready_for_motion(Vector3(Water.PORT.x,82,Water.PORT.y))
		and harbor_road.get("name","")=="North River Street")
	if not OS.get_environment("FQ_WATERFRONT_CAPTURE").is_empty():
		player.set_physics_process(false)
		player.global_position=Vector3(Water.PORT.x,91,Water.PORT.y)
		var center: Vector2i = map._tile_for(Water.PORT)
		map._requeue(Water.PORT)
		for x in range(-1,2):
			for z in range(-1,2):
				var tile := center+Vector2i(x,z)
				if not map._loaded.has(tile):
					await map._load_tile(tile)
		map._sync_ground_cover()
		var camera:=Camera3D.new()
		map.add_child(camera)
		camera.global_position=Vector3(855,89,-11558)
		camera.look_at(Vector3(1003,76,-11616))
		camera.current=true
		await _record("charlotte-ground")
		var world_env := shell.get_node_or_null("Environment/WorldEnvironment") as WorldEnvironment
		if world_env:
			world_env.environment.fog_enabled=false
			world_env.environment.volumetric_fog_enabled=false
		camera.global_position=Vector3(499,380,-11943)
		camera.look_at(Vector3(945,78,-11583))
		await _record("charlotte-harbor-overhead")
	tree.quit(0 if _fail==0 else 1)


func _record(name: String) -> void:
	var output := OS.get_environment("FQ_WATERFRONT_CAPTURE")
	if output.is_empty():
		return
	for _i in range(3):
		await RenderingServer.frame_post_draw
	var frame := get_viewport().get_texture().get_image()
	if frame:
		frame.save_png(output.path_join(name+".png"))
