extends Node
## Launch on a private profile through the native menu. Capture the actual map,
## navigation choice and observatory camera, then exercise streaming and clock restore.
const Layout := preload("res://ff27/airports/kroc/layout.gd")
const Surface := preload("res://ff27/airports/kroc/surface.gd")
var output: String


func _ready() -> void:
	call_deferred("_run")


func _fail(detail: String) -> void:
	push_error(detail)
	get_tree().quit(1)


func _press(text: String) -> bool:
	for node in get_tree().root.find_children("*","Button",true,false):
		if node.text==text and node.is_visible_in_tree() and not node.disabled:
			node.pressed.emit()
			return true
	return false


func _shot(label: String) -> void:
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	if get_viewport().get_texture().get_image().save_png(output+"/"+label+".png")!=OK:
		_fail("Failed to capture "+label)


func _run() -> void:
	output = OS.get_environment("FQ_CONTRACT_USER_ROOT")
	var tree := get_tree()
	if output.is_empty() or not OS.get_user_data_dir().begins_with(output+"/"):
		_fail("A disposable profile is required")
		return
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	if not _press("Enter the Overworld"):
		_fail("No overworld menu action")
		return
	await tree.scene_changed
	if not _press("Start Game"):
		_fail("No character start action")
		return
	await tree.scene_changed
	var router: MapRouter = tree.current_scene.get_node("MapRouter")
	var controller := tree.current_scene.get_node("OverworldController")
	while router._transitioning or router.current_map_id!=&"fq_rochester" or controller._booting:
		await tree.process_frame
	print("KROC_NATIVE Rochester ready")
	var map := MapContext.instance.active_map
	var player := MapContext.instance.player
	var host := map.get_node("KROCAirport")
	var clock := tree.current_scene.get_node("DayNightCycle") as DayNightCycle
	var build := tree.current_scene.get_node("BuildModeController")
	build._toggle_build_mode()
	if not map.open_rochester_map():
		_fail("Production map did not open")
		return
	map._navigation._playtest_button.pressed.emit()
	if not _press("KROC Observatory") or map._navigation.waypoint_position()!=Layout.entrance():
		_fail("KROC discovery did not set the entrance waypoint")
		return
	await _shot("kroc-native-map")
	if not _press("Fast Travel"):
		_fail("Dev travel button unavailable")
		return
	for tick in range(300):
		await tree.process_frame
		if not map._navigation._travel_busy:
			break
	if not host.at_door(player.global_position):
		_fail("Travel failed: "+str(map._navigation._travel_message))
		return
	if map._navigation.is_map_open():
		map._navigation.close_map()
	build._toggle_build_mode()
	clock.set_time_paused(true)
	var start := preload("res://ff27/scripts/rochester/rochester_ephemeris.gd").START_UTC
	clock.set_rochester_utc(start+23.0*86400.0/clock.cycle_duration)
	for i in range(15):
		await tree.process_frame
	if not host.scenery or not host.runtime:
		_fail("Airport failed to stream")
		return
	for id: String in Surface.ELEVATION_FT:
		if absf(host._grade.height(Layout.end_point(id))-Surface.ELEVATION_FT[id]*0.3048)>0.002:
			_fail("Runway end elevation "+id)
			return
	var interaction := InputEventAction.new()
	interaction.action = &"interact"
	interaction.pressed = true
	get_viewport().push_input(interaction)
	await tree.process_frame
	if not host.observing() or get_viewport().get_camera_3d()!=host._camera:
		_fail("Observatory interaction failed")
		return
	await _shot("kroc-native-observatory")
	print("KROC_NATIVE "+str(host.runtime.states))
	if not FF27SaveManager.save_game("kroc-proof"):
		_fail("Production save failed")
		return
	var expected: Array = host.runtime.states.duplicate(true)
	get_viewport().push_input(interaction)
	await tree.process_frame
	if host.observing() or not player.is_input_enabled():
		_fail("Player control did not return")
		return
	# Keep the actual world weather for the player screenshot. Use clear
	# visibility for the elevated pavement inspection and restore it for night.
	clock.set_fog_enabled(false)
	var camera := Camera3D.new()
	host.add_child(camera)
	camera.position = Vector3(-260,2600,300)
	camera.look_at(host.to_global(Vector3(-260,165,-85)),Vector3.FORWARD)
	camera.near = 60
	camera.far = 12000
	camera.fov = 59
	camera.make_current()
	await _shot("kroc-native-airfield")
	clock.set_fog_enabled(true)
	if not clock.set_rochester_local_datetime("2027-08-02T00:08") or clock.rochester_solar_elevation()>0:
		_fail("Could not set the night clock")
		return
	await tree.process_frame
	await _shot("kroc-native-night")
	var old_runtime_id: int = host.runtime.get_instance_id()
	host.tick(Vector3(9000,0,-5000))
	if host.runtime!=null or host.scenery!=null:
		_fail("Airport failed to evict")
		return
	if not FF27SaveManager.load_game("kroc-proof"):
		_fail("Production load failed")
		return
	await FF27SaveManager.scene_state_applied
	map = MapContext.instance.active_map
	player = MapContext.instance.player
	host = map.get_node("KROCAirport")
	host.tick(player.global_position)
	if host.runtime==null or host.runtime.get_instance_id()==old_runtime_id or host.runtime.states!=expected:
		_fail("Stream-in after UTC restore changed the traffic state")
		return
	if is_instance_valid(camera):
		camera.queue_free()
	print("PASS KROC_NATIVE menu, discovery, travel, observatory, six elevations, eviction, UTC restore")
	tree.quit(0)
