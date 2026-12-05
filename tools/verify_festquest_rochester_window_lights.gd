extends "res://tools/verify_festquest_rochester.gd"

const Bus = preload("res://ff27/scripts/rochester/rochester_window_light_bus.gd")
const Massing = preload("res://ff27/scripts/rochester/rochester_massing.gd")
const WindowLights = preload("res://ff27/scripts/rochester/rochester_window_lights.gd")


func _exercise() -> void:
	var tree := get_tree()
	var boot := Time.get_ticks_msec()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene, "Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene, "Start Game")
	await tree.scene_changed
	var shell := tree.current_scene
	var router := shell.get_node("MapRouter") as MapRouter
	while router.current_map_id != &"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec()-boot > 45000:
			_check("reached real Rochester Overworld", false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var cycle := shell.get_node("DayNightCycle") as DayNightCycle
	cycle.set_time_paused(true)
	var star := map.get_node("TimesSquareLandmark") as Node3D
	var west: Node3D = map._loaded.get(Vector2i(-1,-2))
	var west_batch := west.get_node_or_null(WindowLights.NAME) as MultiMeshInstance3D
	var star_batch := star.get_node_or_null(WindowLights.NAME) as MultiMeshInstance3D
	_check("actual West Main and Times Square each own one evening pane batch", west_batch != null and star_batch != null)
	if west_batch == null or star_batch == null:
		tree.quit(1)
		return
	var window_batches: Array[Node] = map.find_children(WindowLights.NAME, "MultiMeshInstance3D", true, false)
	var tints := PackedInt32Array([0,0,0,0,0])
	for item: Node in window_batches:
		var counts: PackedInt32Array = item.get_meta("window_tint_counts")
		for i in counts.size():
			tints[i] += counts[i]
	var lit := tints[0]+tints[1]+tints[2]+tints[3]+tints[4]
	var accents := tints[2]+tints[3]+tints[4]
	_check("warm/cool dominate with sparse RGB variants (%s)" % str(tints),
		tints[0] > 30 and tints[1] > 30 and accents > 0 and accents < lit*0.07)
	_check("every window batch uses one color-aware draw and zero Light3D nodes",
		window_batches.all(func(item: MultiMeshInstance3D) -> bool:
			return (item.multimesh.use_colors and item.multimesh.instance_count > 0
				and item.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				and item.find_children("*", "Light3D", true, false).is_empty())))
	var bus: Node = map.get_node_or_null("RochesterWindowLightBus")
	_check("one clock publishes brightness to both Rochester materials", bus != null)
	if bus == null:
		tree.quit(1)
		return
	var peak := 0.0
	var minimum := 1.0
	var max_jump := 0.0
	for phase_id in 4*60:
		var sample := Bus.strength_at(float(phase_id)/240)
		peak = maxf(peak,sample)
		minimum = minf(minimum,sample)
		max_jump = maxf(max_jump,absf(sample-Bus.strength_at(float(phase_id+1)/240)))
	_check("brightness stays positive across 24h and varies smoothly at noon, sunset and midnight",
		minimum >= 0.33 and is_equal_approx(peak, 1.05) and max_jump < 0.02)
	_check("late summer and winter use the same smooth solar-altitude response instead of a fixed sunset hour",
		is_equal_approx(Bus.strength_at_solar_altitude(24.0),Bus.DAY_STRENGTH)
		and is_equal_approx(Bus.strength_at_solar_altitude(-17.0),Bus.NIGHT_STRENGTH)
		and Bus.strength_at_solar_altitude(0.0)>Bus.strength_at_solar_altitude(8.0)
		and absf(Bus.strength_at_solar_altitude(-0.1)-Bus.strength_at_solar_altitude(0.1)) < 0.012)
	for phase: StringName in [&"noon",&"evening",&"midnight",&"morning"]:
		cycle.skip_to_phase(phase)
		bus.sync_from_clock()
		var strength := Bus.for_clock(cycle)
		_check("occupied windows stay visible and share expected emission at %s" % phase,
			_visible_count(window_batches) == window_batches.size()
			and is_equal_approx(WindowLights.material().get_shader_parameter("window_strength"),strength)
			and is_equal_approx(Massing.material().get_shader_parameter("window_strength"),strength))
	if is_finite(cycle.rochester_solar_elevation()):
		var date_ok := cycle.set_rochester_local_datetime("2027-08-01T13:00")
		bus.sync_from_clock()
		var summer_noon: float = bus.last_strength
		date_ok = cycle.set_rochester_local_datetime("2027-08-01T20:45") and date_ok
		bus.sync_from_clock()
		var summer_twilight: float = bus.last_strength
		date_ok = cycle.set_rochester_local_datetime("2027-12-21T17:45") and date_ok
		bus.sync_from_clock()
		var winter_evening: float = bus.last_strength
		_check("real Rochester calendar brightens seasons at the right solar altitude without switching occupancy",
			date_ok and is_equal_approx(summer_noon,Bus.DAY_STRENGTH)
			and summer_twilight > summer_noon + 0.12 and winter_evening > summer_twilight
			and _visible_count(window_batches)==window_batches.size())
	var ordinary := map.find_children("RochesterLegacyCityBlocks","GeometryInstance3D",true,false)
	var skyline := map.get_node_or_null("Legacy Tower") as MeshInstance3D
	_check("resident district massing and skyline share one emission-enabled material and keep one surface per object",
		ordinary.size() >= 5 and skyline != null and skyline.mesh.get_surface_count() == 1
		and skyline.material_override == Massing.material() and ordinary.all(func(tile: GeometryInstance3D):
			if tile is MultiMeshInstance3D:
				return (tile.multimesh.mesh.get_surface_count()==1 and tile.material_override==Massing.coverage_material()
					and is_equal_approx(float(tile.material_override.get_shader_parameter("window_strength")),bus.last_strength))
			return (tile is MeshInstance3D and tile.mesh.get_surface_count()==1 and tile.material_override==Massing.material()
				and tile.get_child_count()==0)))
	cycle.skip_to_phase(&"midnight")
	var remount := Node3D.new()
	await map._building_pilot.mount_tile(remount, Vector2i(-1,-2))
	map.add_child(remount)
	var second := remount.get_node_or_null(WindowLights.NAME) as MultiMeshInstance3D
	_check("recreated West Main tile gives identical tint counts and starts in the current phase",
		second != null and second.visible and second.multimesh.instance_count == west_batch.multimesh.instance_count
		and second.get_meta("window_tint_counts") == west_batch.get_meta("window_tint_counts"))
	remount.queue_free()
	var park := Node3D.new()
	for tile in [Vector2i(8,1), Vector2i(8,2)]:
		await map._building_pilot.mount_tile(park,tile)
	map.add_child(park)
	var park_batch := park.get_node_or_null(WindowLights.NAME) as MultiMeshInstance3D
	_check("the same bounded window component applies to the Park Avenue kit",
		park_batch != null and park_batch.visible and park_batch.multimesh.instance_count > 0)
	park.queue_free()
	var lighting := map.get_node("RoadLightingPilot") as Node3D
	lighting.set_process(false)
	lighting._disable_spots()
	lighting._refresh(MapContext.instance.player.global_position)
	_check("three downtown street spots retain their established city settings",
		lighting._spots.size() == 3 and lighting._spots.all(func(spot: SpotLight3D) -> bool:
			return (spot.visible and is_equal_approx(spot.light_energy,24.0) and is_equal_approx(spot.spot_range,16.0)
				and is_equal_approx(spot.spot_angle,58.0) and not spot.shadow_enabled)))
	lighting.set_process(true)
	if OS.get_environment("FQ_WINDOW_LIGHT_CAPTURE") == "1":
		await _capture(map, shell, cycle, bus)
	tree.quit(0 if _fail == 0 else 1)


func _visible_count(items: Array[Node]) -> int:
	return items.filter(func(item: Node3D) -> bool: return item.visible).size()


func _capture(map: Node3D, shell: Node, cycle: DayNightCycle, bus: Node) -> void:
	var root := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	var player := MapContext.instance.player
	player.hide()
	player.set_physics_process(false)
	cycle.set_fog_enabled(false)
	shell.get_node("Environment/SkyClouds").hide()
	shell.get_node("Environment/WeatherSystem").hide()
	var camera := Camera3D.new()
	map.add_child(camera)
	camera.fov = 63.0
	camera.near = 0.12
	var viewport_rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport_rid,true)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	var report := {"gpu":RenderingServer.get_video_adapter_name(),"renderer":RenderingServer.get_current_rendering_method(),"pass":[]}
	# Actual city massing and major skyline behind visible downtown windows.
	# Park-Oxford verifies a different tile and residential kit, not the same view.
	var selected := OS.get_environment("FQ_WINDOW_LIGHT_VIEWS").split(",",false)
	for shot: Array in [
		["west-main",Vector2(-123,-270),Vector2(-71,-279),2.0,2.4],
		["cityline",Vector2(-170,-225),Vector2(360,-305),60.0,23.0],
		["park-oxford",Vector2(2136,383),Vector2(2115,402),1.75,2.65],
	]:
		if not selected.is_empty() and not selected.has(shot[0]):
			continue
		var p: Vector2 = shot[1]
		var target: Vector2 = shot[2]
		var h: float = map.elevation_at(p.x,p.y)
		player.global_position = Vector3(p.x,h+1.0,p.y)
		_camera_at(camera,Vector3(p.x,h+float(shot[3]),p.y),Vector3(target.x,h+float(shot[4]),target.y))
		for frame in 1700:
			await RenderingServer.frame_post_draw
			if frame > 20 and map._queue.is_empty() and not is_instance_valid(map._stream_stage) and map._center==map._tile_for(p):
				break
		var is_stable: bool = map._center==map._tile_for(p) and map._queue.is_empty() and not is_instance_valid(map._stream_stage)
		_check("staged city geometry is resident before the %s comparison" % shot[0],is_stable)
		if not is_stable:
			continue
		var tiles_fingerprint: int = map._loaded.keys().hash()
		for phase: StringName in [&"noon",&"midnight"]:
			cycle.skip_to_phase(phase)
			bus.sync_from_clock()
			bus.set_process(false)
			var gain := Bus.for_clock(cycle)
			for mode: String in ["on","off","repeat-on"]:
				# Off is an A/B baseline, not a shipping mode for players. Preserve
				# the same shadows, street lights, geometry and camera; hide just
				# foreground glass overlays and zero the distant emission.
				var show := mode != "off"
				for pane: Node3D in map.find_children(WindowLights.NAME,"MultiMeshInstance3D",true,false):
					pane.visible = show
				Massing.set_emission_strength(gain if show else 0.0)
				await _frames(20)
				var gpu := PackedFloat32Array()
				var intervals := PackedFloat32Array()
				for i in 55:
					var start := Time.get_ticks_usec()
					await RenderingServer.frame_post_draw
					intervals.append(float(Time.get_ticks_usec()-start)/1000.0)
					var sample := RenderingServer.viewport_get_measured_render_time_gpu(viewport_rid)
					if sample>0.0:
						gpu.append(sample)
				var name := "%s-%s-%s" % [shot[0],str(phase),mode]
				var capture := get_viewport().get_texture().get_image()
				_check("real city raster with unchanged tile residency " + name,
					capture.save_png(root+"/"+name+".png")==OK and map._loaded.keys().hash()==tiles_fingerprint)
				report.pass.append({"name":name,"frames":55,"gpu_ms":_percentiles(gpu),
					"present_ms":_percentiles(intervals),"size":str(capture.get_size()),
					"draw_calls":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
					"primitives":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
					"resident_tiles":map._loaded.size()})
			bus.set_process(true)
	var file := FileAccess.open(root+"/window-profile.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"  "))


func _percentiles(samples: PackedFloat32Array) -> Dictionary:
	if samples.is_empty():
		return {}
	samples.sort()
	return {"n":samples.size(),"p50":samples[samples.size()/2],"p95":samples[ceili(samples.size()*0.95)-1]}


func _camera_at(camera: Camera3D, where: Vector3, target: Vector3) -> void:
	camera.global_position = where
	camera.look_at(target)
	camera.make_current()


func _frames(count: int) -> void:
	for i in count:
		await RenderingServer.frame_post_draw
