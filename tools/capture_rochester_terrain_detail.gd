extends Node
## Private 1080p/physics acceptance harness using production menu and streamed Rochester.
## FQ_TERRAIN_TIER: 0 Conservative / 1 Balanced / 2 High.
func _ready() -> void:
	call_deferred("_run")


func _wait_render(count: int) -> void:
	for i in range(count):
		await RenderingServer.frame_post_draw


func _press(label: String) -> void:
	for child: Node in get_tree().current_scene.find_children("*","BaseButton",true,false):
		if child is Button and child.text == label:
			child.pressed.emit()
			return
	push_error("Rochester terrain review: missing menu '"+label+"'")


func _run() -> void:
	var tree := get_tree()
	var scratch := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if scratch.is_empty() or not OS.get_user_data_dir().begins_with(scratch+"/"):
		tree.quit(2)
		return
	var tier := clampi(OS.get_environment("FQ_TERRAIN_TIER").to_int(),0,2)
	VideoSettings.set_value(&"terrain_density",tier)
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press("Enter the Overworld")
	await tree.scene_changed
	_press("Start Game")
	await tree.scene_changed
	var shell := tree.current_scene
	var router: MapRouter = shell.get_node("MapRouter")
	var controller := shell.get_node("OverworldController")
	while router._transitioning or router.current_map_id!=&"fq_rochester" or controller._booting:
		await tree.process_frame
	var map := MapContext.instance.active_map
	var player := MapContext.instance.player
	player.set_physics_process(false)
	player.hide()
	if shell.has_node("OverworldHUD"):
		shell.get_node("OverworldHUD").hide()
	var clock := shell.get_node("DayNightCycle") as DayNightCycle
	clock.set_time_paused(true)
	clock.skip_to_phase(&"noon")
	clock.set_fog_enabled(false)
	var camera := Camera3D.new()
	map.add_child(camera)
	camera.fov=61.0
	camera.near=0.12
	camera.current=true
	# Fixed DEM-relative heights on BOTH runs: the ground changes, not the
	# optics. Center/forecast anchoring keep the actual motor-world streaming.
	var views := [
		["high-falls-rim",Vector2(-71,-869),Vector2(-49,-956),12.0,-9.0],
		["lower-gorge",Vector2(-1040,-2850),Vector2(-1134,-3002),35.0,-27.0],
		["cobbs-hill",Vector2(3370,1398),Vector2(3520,1509),22.0,3.0],
		["canal-approach",Vector2(-3338,4280),Vector2(-3160,4221),17.0,-3.0],
	]
	var result: Array=[]
	for view: Array in views:
		var eye: Vector2=view[1]
		var at: Vector2=view[2]
		var ground: float=map.elevation_at(eye.x,eye.y)
		player.global_position=Vector3(eye.x,ground+1.0,eye.y)
		camera.global_position=Vector3(eye.x,ground+float(view[3]),eye.y)
		camera.look_at(Vector3(at.x,ground+float(view[4]),at.y))
		camera.make_current()
		for i in range(1400):
			await RenderingServer.frame_post_draw
			if map._queue.is_empty() and not is_instance_valid(map._stream_stage):
				break
		await _wait_render(6)
		var image := get_viewport().get_texture().get_image()
		image.save_png(scratch+"/"+str(view[0])+".png")
		var center := Vector2i(floori(eye.x/256.0),floori(eye.y/256.0))
		var tiles: int=map._loaded.size()
		var tris := 0
		for key: Vector2i in map._loaded:
			var div: int=map._grade.divisions_at(key)
			tris+=div*div*2
		result.append({"name":view[0],"center":center,"queued":map._queue.size(),"tiles":tiles,"triangles_resident":tris,
			"width":image.get_width(),"height":image.get_height(),"visible_draws":RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)})
	var report := FileAccess.open(scratch+"/result.json",FileAccess.WRITE)
	report.store_string(JSON.stringify({"quality":tier,"views":result},"  "))
	tree.quit(0)
