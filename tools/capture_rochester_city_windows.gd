extends Node
## Imaging and performance A/B for the production Rochester map. Uses a
## disposable profile, same light/time/camera/materials in both night variants.
const Panes = preload("res://ff27/scripts/rochester/rochester_window_lights.gd")
const Massing = preload("res://ff27/scripts/rochester/rochester_massing.gd")
const Bus = preload("res://ff27/scripts/rochester/rochester_window_light_bus.gd")
const XZ := Vector2(-305,-360)
var _run_dir := ""


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var tree := get_tree()
	_run_dir = OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if _run_dir.is_empty() or not OS.get_user_data_dir().begins_with(_run_dir+"/"):
		tree.quit(2)
		return
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press("Enter the Overworld")
	await tree.scene_changed
	_press("Start Game")
	await tree.scene_changed
	var router: MapRouter = tree.current_scene.get_node("MapRouter")
	var controller: Node = tree.current_scene.get_node("OverworldController")
	var until := Time.get_ticks_msec()+70_000
	while router._transitioning or router.current_map_id!=&"fq_rochester" or controller._booting:
		if Time.get_ticks_msec()>until:
			push_error("Rochester did not reach the normal play scene")
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var player: CharacterBody3D = MapContext.instance.player
	var clock := tree.current_scene.get_node("DayNightCycle") as DayNightCycle
	var bus := map.get_node_or_null("RochesterWindowLightBus")
	if not is_instance_valid(bus):
		tree.quit(1)
		return
	player.set_physics_process(false)
	player.hide()
	player.global_position=Vector3(XZ.x,map.elevation_at(XZ.x,XZ.y)+2.0,XZ.y)
	var cam := Camera3D.new()
	map.add_child(cam)
	cam.global_position=player.global_position+Vector3.UP*64.0
	cam.look_at(Vector3(4.0,154.0,-242.0))
	cam.fov=64.0
	cam.near=0.20
	cam.make_current()
	clock.set_time_paused(true)
	clock.set_fog_enabled(false)
	VideoSettings.set_value(&"shadow_quality",0)
	if OS.get_environment("FQ_WINDOW_AUDIT_1440P")=="1":
		get_window().size=Vector2i(2560,1440)
	# Wait for the fully populated city-center working set before timing.
	for i in range(1700):
		await RenderingServer.frame_post_draw
		if map._center==map._tile_for(XZ) and map._queue.is_empty() and not is_instance_valid(map._stream_stage):
			break
	if map._center!=map._tile_for(XZ) or not map._queue.is_empty() or is_instance_valid(map._stream_stage):
		push_error("City tiles were not resident for matched capture")
		tree.quit(1)
		return
	var rid := get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid,true)
	if not clock.set_rochester_local_datetime("2027-08-01T13:00"):
		clock.skip_to_phase(&"noon")
	bus.sync_from_clock()
	await _settle(24)
	_save_view("city-day")
	bus.set_process(false)
	Panes.set_emission_strength(0.0)
	Massing.set_emission_strength(0.0)
	await _settle(16)
	_save_view("city-day-unlit")
	bus.set_process(true)
	bus.last_strength = -1.0
	if not clock.set_rochester_local_datetime("2027-08-01T20:40"):
		clock.skip_to_phase(&"sunset")
	bus.sync_from_clock()
	await _settle(24)
	_save_view("city-twilight")
	if not clock.set_rochester_local_datetime("2027-08-02T00:10"):
		clock.skip_to_phase(&"midnight")
	bus.sync_from_clock()
	await _settle(16)
	var benchmark_date := clock.rochester_local_datetime()
	var draws := _count_scene(map)
	bus.set_process(false)
	var samples := []
	# ABBA avoids always giving the warmed shader the same comparison label.
	for pair: Array in [["night-off-a",0.0],["night-on-a",Bus.NIGHT_STRENGTH],
			["night-on-b",Bus.NIGHT_STRENGTH],["night-off-b",0.0]]:
		var strength: float = pair[1]
		Panes.set_emission_strength(strength)
		Massing.set_emission_strength(strength)
		await _settle(24)
		_save_view(pair[0])
		var series: Array[float] = []
		var gpu: Array[float] = []
		var cpu: Array[float] = []
		var last := Time.get_ticks_usec()
		for i in range(150):
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			series.append((now-last)*0.001)
			var gpu_ms := RenderingServer.viewport_get_measured_render_time_gpu(rid)
			var cpu_ms := RenderingServer.viewport_get_measured_render_time_cpu(rid)
			if gpu_ms>0.0:
				gpu.append(gpu_ms)
			if cpu_ms>0.0:
				cpu.append(cpu_ms)
			last=now
		series.sort()
		gpu.sort()
		cpu.sort()
		samples.append({"capture":pair[0],"emission_strength":strength,"draw_calls":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			"primitives":Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
			"present_p50_ms":series[74],"present_p95_ms":series[142],"present_p99_ms":series[148],"present_worst_ms":series.back(),
			"samples":series.size(),"gpu_samples":gpu.size(),"gpu_p50_ms":gpu[gpu.size()/2] if not gpu.is_empty() else null,
			"gpu_p95_ms":gpu[ceili(gpu.size()*0.95)-1] if not gpu.is_empty() else null,
			"render_cpu_p50_ms":cpu[cpu.size()/2] if not cpu.is_empty() else null})
	if clock.set_rochester_local_datetime("2027-08-17T23:30"):
		bus.last_strength=-1.0
		bus.sync_from_clock()
		await _settle(36)
		_save_view("city-full-moon")
	var result := {"renderer":RenderingServer.get_video_adapter_name(),"rendering_method":RenderingServer.get_current_rendering_method(),
		"viewport":str(get_viewport().get_visible_rect().size),"raster":str(get_viewport().get_texture().get_size()),
		"bench_local_date":benchmark_date,"scene":draws,"fixed_audit":samples,
		"limitations":"A/B uses the same geometry and disables window emissions only. Present intervals include compositor and CPU. No unbounded per-window light or mobile benchmark."}
	print("FQ_CITY_WINDOWS ",JSON.stringify(result))
	var file := FileAccess.open(_run_dir+"/result.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(result,"  "))
	file.close()
	tree.quit(0)


func _count_scene(map: Node3D) -> Dictionary:
	var baked_panes := 0
	var pane_batches := 0
	var massing_batches := 0
	var background_footprints := 0
	var sky_boxes := 0
	var actual_lights := 0
	for p: Node in map.find_children("*","MultiMeshInstance3D",true,false):
		if p.name==Panes.NAME and p.multimesh!=null:
			baked_panes+=p.multimesh.instance_count
			pane_batches+=1
	for p: Node in map.find_children("*","MeshInstance3D",true,false):
		if p.name=="RochesterLegacyCityBlocks":
			massing_batches+=1
			var forms: Array = p.get_meta("authored_blocks",[])
			background_footprints+=forms.size()
		elif p.is_in_group("rochester_window_landmark"):
			sky_boxes+=1
	for light: Node in map.find_children("*","Light3D",true,false):
		actual_lights+=int(light.visible)
	return {"resident_tiles":map._loaded.size(),"foreground_occupied_panes":baked_panes,"pane_batches":pane_batches,
		"background_batches":massing_batches,"background_building_footprints":background_footprints,"named_background_landmarks":sky_boxes,
		"visible_local_lights":actual_lights}


func _settle(frames: int) -> void:
	for i in frames:
		await RenderingServer.frame_post_draw


func _save_view(label: String) -> void:
	var error := get_viewport().get_texture().get_image().save_png(_run_dir+"/"+label+".png")
	if error!=OK:
		push_error("Could not save "+label)


func _press(label: String) -> void:
	for b: Node in get_tree().current_scene.find_children("*","Button",true,false):
		if b.text==label:
			b.pressed.emit()
			return
	push_error("Production menu has no "+label)
	get_tree().quit(1)
