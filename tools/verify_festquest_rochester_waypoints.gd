## Production menu, map input, ground-truthed destination, and blocked travel.
extends "res://tools/verify_festquest_rochester.gd"

const Nav = preload("res://ff27/scripts/rochester/rochester_navigation.gd")
const View = preload("res://ff27/scripts/rochester/rochester_map_view.gd")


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
		if Time.get_ticks_msec()-boot > 40_000:
			_check("real menu reached Rochester", false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var player := MapContext.instance.player
	var nav: CanvasLayer = map.get_node("RochesterNavigation")
	var view: Control = nav._map_view
	var build := shell.get_node("BuildModeController")
	var controller := shell.get_node("OverworldController")
	for i in range(160):
		if not controller._booting and not controller._loading_screen.is_active():
			break
		await tree.process_frame
	await _key(KEY_M)
	_check("real M opens the normal map without showing fast travel", nav.is_map_open() and not nav._fast_travel_button.visible)
	_check("cartography occupies the entire 1080p popup, including the corners under transparent chrome",
		view.get_global_rect().is_equal_approx(get_viewport().get_visible_rect()))
	_check("no pin renders neither an empty route chip nor a disabled Clear action",
		not nav._route_chip.visible and not nav._clear_waypoint_button.visible)
	await _capture_waypoint("map-edge-to-edge")
	var initial_zoom: float = view._meters_per_pixel
	_press(nav._overlay,"+")
	_check("the on-screen zoom control increases zoom independently of touch or wheel",view._meters_per_pixel<initial_zoom)
	_press(nav._overlay,"−")
	_check("the on-screen zoom out restores the original lens",is_equal_approx(initial_zoom,view._meters_per_pixel))
	var at := view.size*0.5+Vector2(80,43)
	var expected: Vector2 = view._center+(at-view.size*0.5)*view._meters_per_pixel
	_click(view, at)
	_check("a single left click sets one real map-space waypoint under the transparent overlays",
		nav.waypoint_position().distance_to(expected) < 0.01 and not nav._waypoint_readout.text.is_empty())
	var chosen: Vector2 = nav.waypoint_position()
	var center: Vector2 = view._center
	_click(view, at, Vector2(77,50))
	_check("left-drag pans without replacing the waypoint", view._center.distance_to(center) > 25.0
		and nav.waypoint_position() == chosen)
	_click(view, at, Vector2(30,40),MOUSE_BUTTON_MIDDLE)
	_check("middle pan and mouse-wheel zoom retain the waypoint", nav.waypoint_position() == chosen)
	var scale: float = view._meters_per_pixel
	_send_wheel(MOUSE_BUTTON_WHEEL_UP,view.get_global_rect().get_center())
	await tree.process_frame
	_check("zoom still changes the view lens without choosing a waypoint", view._meters_per_pixel < scale and nav.waypoint_position() == chosen)
	await _key(KEY_M)
	_check("minimap preserves the waypoint without inventing a drivable distance when there is no route",
		nav._minimap.visible and nav._minimap._waypoint == chosen
		and (not nav._minimap._route.is_empty() or nav._minimap._waypoint_distance.is_empty()))
	await _capture_waypoint("minimap-waypoint")
	var rect := Rect2(16,16,200,120)
	var edge := View._bearing_edge(Vector2(100,60),Vector2(460,-40),rect)
	_check("the minimap edge pointer preserves actual bearing rather than clamping axes separately",
		is_equal_approx(edge.x,rect.end.x) and absf((edge-Vector2(100,60)).cross(Vector2(360,-100))) < 0.01)
	await _key(KEY_M)
	_press(nav._overlay,"Clear Waypoint")
	_check("Clear removes the marker from both views", nav.waypoint_position() == Vector2.INF and nav._minimap._waypoint == Vector2.INF)
	_pick_playtest(nav,"West Main Playtest")
	var foot := Vector2(map.get_default_spawn().origin.x, map.get_default_spawn().origin.z)
	_check("West Main shortcut marks the exact fresh-playtest spawn without requiring dev mode",
		nav.waypoint_position() == foot and not nav._upper_deck
		and nav._waypoint_name == "West Main Playtest" and not nav._fast_travel_button.visible)
	_pick_playtest(nav,"Park Ave Playtest")
	_check("Park Ave shortcut selects the separate Park and Oxford block",
		nav.waypoint_position() == Nav.PARK_AVENUE_PILOT and not nav._upper_deck
		and nav._waypoint_name == "Park Ave Playtest")
	_pick_playtest(nav,Nav.SOUTH_BROAD_LABEL)
	_check("South & Broad marks the actual upstream two-lane approach without requiring Dev Mode",
		nav.waypoint_position()==Nav.SOUTH_BROAD_PAINT_PILOT and view._center==Nav.SOUTH_BROAD_PAINT_PILOT
		and nav._waypoint_name == Nav.SOUTH_BROAD_LABEL and not nav._upper_deck)
	if OS.get_environment("FQ_ROCHESTER_CAPTURE")=="1":
		_check("South & Broad uses an actual route on both map views for native visual validation",
			view._route.size()>2 and view._route==nav._minimap._route and nav._route_status=="ok")
		_check("the single route pill contains both the named pin and live mileage",
			nav._route_chip.visible and nav._waypoint_readout.get_global_rect().size.y>16
			and nav._waypoint_readout.text.begins_with(Nav.SOUTH_BROAD_LABEL)
			and nav._waypoint_readout.text.ends_with(" mi"))
		await _capture_waypoint("map-south-broad-gps")
		if view._route.size()>2:
			var old_center: Vector2 = view._center
			var centerline: PackedVector2Array = view._route
			view.center_on(centerline[0].lerp(centerline[centerline.size()-1],0.5))
			view.zoom_at(-3.0,view.size*0.5)
			await _capture_waypoint("map-south-broad-gps-detail")
			view.zoom_at(3.0,view.size*0.5)
			view.center_on(old_center)
	await _check_compact_actions(nav)
	_pick_playtest(nav,"I-490 Light Pilot")
	_check("named pilot selects and centers on the signed upper deck", nav.waypoint_position() == Nav.LIGHT_PILOT
		and nav._upper_deck and nav._waypoint_name.contains("Upper Deck") and not nav._fast_travel_button.visible)
	var original := player.global_position
	var unauthorized: String = await map.fast_travel_dev_on_foot(Nav.LIGHT_PILOT,true)
	_check("normal-play fast travel cannot be invoked directly", not unauthorized.is_empty() and player.global_position == original)
	await _key(KEY_M)
	await _key(KEY_B)
	_check("real B enables developer authority without a separate profile toggle", build.active and map.can_dev_fast_travel())
	await _key(KEY_TAB)
	await _key(KEY_M)
	_check("M does not interrupt an open Dev Build palette", build._palette_layer.visible and not nav.is_map_open())
	await _key(KEY_TAB)
	await _key(KEY_M)
	_check("M now admits the world map in real Dev Mode with an explicit on-foot action", nav.is_map_open() and nav._fast_travel_button.visible
		and not nav._fast_travel_button.disabled)
	await _capture_waypoint("dev-map-pilot")
	var invalid: String = await map.fast_travel_dev_on_foot(Vector2(20000,0),false)
	_check("out-of-bounds destination is rejected without moving the player or closing the map",
		not invalid.is_empty() and nav.is_map_open() and player.global_position.distance_to(original) < 0.05)

	nav.set_waypoint(Vector2(667,-187)) # center of the visual-only Innovation Square landmark
	nav._fast_travel_button.pressed.emit()
	await _wait_travel(nav)
	_check("occupied landing footprint rejects travel without repositioning or losing this waypoint",
		nav.is_map_open() and nav.waypoint_position() == Vector2(667,-187)
		and nav._waypoint_readout.text.contains("No safe landing") and player.global_position.distance_to(original) < 0.08)

	_pick_playtest(nav,"I-490 Light Pilot")
	var unloaded: bool = not map.ready_for_motion(Vector3(Nav.LIGHT_PILOT.x,0,Nav.LIGHT_PILOT.y))
	nav._fast_travel_button.pressed.emit()
	await _wait_travel(nav)
	var destination := player.global_position
	var pilot_point := Vector2(destination.x,destination.z)
	var upper: float = map._deck_height(pilot_point,1.0,"I-490")
	var lower: float = map._deck_height(pilot_point,0.0,"S-590")
	_check("fast travel preloads an initially absent cell and lands on the actual upper I-490 deck",
		unloaded and not nav.is_map_open() and not tree.paused and map.ready_for_motion(destination)
		and pilot_point.distance_to(Nav.LIGHT_PILOT) < 3.0 and absf(player.world_feet_y()-upper) < 0.75
		and player.world_feet_y() > lower+3.0 and map.street_at(Vector3(pilot_point.x,upper,pilot_point.y)) == "I-490")
	_check("successful warp resets movement and clears the used waypoint",
		nav.waypoint_position() == Vector2.INF and player.is_input_enabled()
		and Vector2(player.velocity.x,player.velocity.z).is_zero_approx() and build.active)
	await _key(KEY_M)
	_pick_playtest(nav,Nav.SOUTH_BROAD_LABEL)
	nav._fast_travel_button.pressed.emit()
	await _wait_travel(nav)
	_check("South & Broad Dev travel lands beside the marked lanes and keeps normal ground collision",
		not nav.is_map_open() and Vector2(player.global_position.x,player.global_position.z).distance_to(Nav.SOUTH_BROAD_PAINT_PILOT)<3.2
		and map._loaded.has(Vector2i(1,-1)) and map._loaded[Vector2i(1,-1)].has_node("RochesterTurnMarkings"))
	await _key(KEY_M)
	_pick_playtest(nav,"Park Ave Playtest")
	nav._fast_travel_button.pressed.emit()
	await _wait_travel(nav)
	_check("named Park Ave playtest lands near the Oxford intersection in Dev Mode",
		not nav.is_map_open() and Vector2(player.global_position.x,player.global_position.z).distance_to(Nav.PARK_AVENUE_PILOT) < 3.2)
	await _key(KEY_M)
	_pick_playtest(nav,"West Main Playtest")
	nav._fast_travel_button.pressed.emit()
	await _wait_travel(nav)
	_check("named West Main playtest lands back by the default spawn in Dev Mode",
		not nav.is_map_open() and Vector2(player.global_position.x,player.global_position.z).distance_to(foot) < 3.2)
	await _key(KEY_M)
	nav.set_waypoint(Vector2(-48,-151))
	nav._fast_travel_button.pressed.emit()
	await _wait_travel(nav)
	_check("ordinary developer drop lands near its chosen terrain", not nav.is_map_open()
		and Vector2(player.global_position.x,player.global_position.z).distance_to(Vector2(-48,-151)) < 3.2)

	var ride := map.get_node("Sedan") as CharacterBody3D
	player.global_position = ride.global_position+Vector3(2,1.3,0)
	await tree.physics_frame
	if not ride.try_enter(player):
		_check("mounted travel fixture admits seat", false)
		tree.quit(1)
		return
	map._occupied = ride
	for i in range(22):
		await tree.physics_frame
	_check("mounted dev hint names Space, R/F and Shift", map._drive_readout._help.text.contains("Dev: Space fly")
		and map._drive_readout._help.text.contains("R/F"))
	var parked := ride.global_position
	ride.global_position += Vector3.UP*5.0
	await tree.physics_frame
	await tree.physics_frame
	await _key(KEY_M)
	var flight_block: String = await map.fast_travel_dev_on_foot(Vector2(-48,-151),false)
	_check("warp refuses to abandon a vehicle in the air", flight_block.contains("Land and stop")
		and nav.is_map_open() and map.is_driving() and ride.driver == player)
	await _key(KEY_M)
	ride.global_position = parked
	ride.velocity = Vector3.ZERO
	for i in range(18):
		await tree.physics_frame
	parked = ride.global_position
	await _key(KEY_M)
	nav.set_waypoint(Vector2(-48,-151))
	nav._fast_travel_button.pressed.emit()
	await _wait_travel(nav)
	_check("mounted on-foot travel leaves a parked, grounded vehicle at its old place",
		not nav.is_map_open() and not map.is_driving() and not is_instance_valid(ride.driver)
		and ride.global_position.is_equal_approx(parked) and player.visible and player.is_input_enabled()
		and Vector2(player.global_position.x,player.global_position.z).distance_to(Vector2(-48,-151)) < 3.2)
	tree.quit(0 if _fail == 0 else 1)


func _click(view: Control, at: Vector2, pan := Vector2.ZERO, button := MOUSE_BUTTON_LEFT) -> void:
	var evt := InputEventMouseButton.new()
	evt.position = at
	evt.button_index = button
	evt.pressed = true
	view._gui_input(evt)
	if not pan.is_zero_approx():
		var motion := InputEventMouseMotion.new()
		motion.position = at+pan
		motion.relative = pan
		view._gui_input(motion)
	evt = evt.duplicate() as InputEventMouseButton
	evt.pressed = false
	evt.position = at+pan
	view._gui_input(evt)


func _wait_travel(nav: CanvasLayer) -> void:
	for i in range(80):
		if not nav._travel_busy:
			break
		await get_tree().process_frame
	for i in range(4):
		await get_tree().process_frame


func _capture_waypoint(name: String) -> void:
	if OS.get_environment("FQ_ROCHESTER_CAPTURE") != "1":
		return
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var view := get_viewport().get_texture().get_image()
	var path := OS.get_environment("FQ_CONTRACT_USER_ROOT") + "/" + name + ".png"
	_check("rendered production " + name + " at " + str(view.get_size()), view.save_png(path) == OK)


func _check_compact_actions(nav: CanvasLayer) -> void:
	var window := get_window()
	var old_size := window.size
	var old_content := window.content_scale_size
	var old_min := window.min_size
	window.min_size=Vector2i(400,300)
	window.content_scale_size=Vector2i.ZERO
	window.size=Vector2i(720,540)
	for i in 3:
		await get_tree().process_frame
	var viewport := get_viewport().get_visible_rect()
	var actions: HBoxContainer = nav._map_actions
	var tools_row: HBoxContainer = nav._map_tools
	var visible_count := 0
	var right := true
	var earlier := Rect2()
	for item: Button in actions.get_children():
		if not item.visible:
			continue
		var bounds := item.get_global_rect()
		right=right and viewport.encloses(bounds) and (visible_count==0 or not earlier.intersects(bounds))
		earlier=bounds
		visible_count+=1
	_check("all normal map actions stay inside the compact 720-wide layout and no buttons overlap",
		viewport.size.x<=724 and visible_count==2 and right
		and actions.size.y<=52.0
		and viewport.encloses(tools_row.get_global_rect())
		and not actions.get_global_rect().intersects(nav._map_guidance.get_global_rect())
		and not tools_row.get_global_rect().intersects(nav._map_status.get_global_rect()))
	_check("compact 720-wide cartography is still edge-to-edge and its center remains free for pan or tap",
		nav._map_view.get_global_rect().is_equal_approx(viewport)
		and not actions.get_global_rect().has_point(viewport.get_center())
		and not nav._map_guidance.get_global_rect().has_point(viewport.get_center()))
	await _capture_waypoint("map-720-edge-to-edge")
	var selected: Vector2 = nav.waypoint_position()
	await _click_ui(nav._playtest_button.get_global_rect().get_center())
	await get_tree().process_frame
	_check("compact Playtest opens four accessible locations above the footer",
		nav._playtest_menu.visible and nav._playtest_choices.get_child_count()==4
		and viewport.encloses(nav._playtest_menu.get_global_rect())
		and not nav._playtest_menu.get_global_rect().intersects(actions.get_global_rect()))
	await _capture_waypoint("map-720-playtest-popover")
	await _key(KEY_ESCAPE)
	_check("Escape dismisses the popover, restores its trigger focus, and leaves map/pin intact",
		nav.is_map_open() and not nav._playtest_menu.visible and nav._playtest_button.has_focus()
		and nav.waypoint_position()==selected)
	await _click_ui(nav._playtest_button.get_global_rect().get_center())
	await get_tree().process_frame
	await _click_ui(viewport.get_center())
	await get_tree().process_frame
	_check("an outside press dismisses the popover without accidentally replacing the GPS pin",
		nav.is_map_open() and not nav._playtest_menu.visible and nav.waypoint_position()==selected)
	window.content_scale_size=old_content
	window.min_size=old_min
	window.size=old_size
	for i in 3:
		await get_tree().process_frame


func _pick_playtest(nav: CanvasLayer, label: String) -> void:
	if not nav._playtest_menu.visible:
		nav._playtest_button.pressed.emit()
	_press(nav._playtest_choices,label)


func _click_ui(point: Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.button_index=MOUSE_BUTTON_LEFT
	press.position=point
	press.pressed=true
	Input.parse_input_event(press)
	await get_tree().process_frame
	var release := press.duplicate() as InputEventMouseButton
	release.pressed=false
	Input.parse_input_event(release)
	await get_tree().process_frame
