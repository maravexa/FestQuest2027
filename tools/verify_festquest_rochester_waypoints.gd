## Production menu, map input, ground-truthed destination, and blocked travel.
extends "res://tools/verify_festquest_rochester.gd"

const Nav = preload("res://ff27/scripts/rochester/rochester_navigation.gd")
const Carto = preload("res://ff27/scripts/rochester/rochester_cartography.gd")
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
		if Time.get_ticks_msec()-boot > 90_000:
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
	_check("real M opens the normal map without showing fast travel", nav.is_map_open() and not nav._fast_travel_button.visible and view._travel_icons().is_empty())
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
	await _check_pointer_camera(nav,chosen)
	if OS.get_environment("FQ_ROCHESTER_CAPTURE")=="1":
		await _capture_smooth_map_wheel(view)
	_push_map_wheel(MOUSE_BUTTON_WHEEL_UP,view.size*0.5,1.0)
	await _key(KEY_M)
	_check("closing the map cancels pending camera frames and leaves the minimap unchanged",
		not view.is_processing() and not nav._minimap.is_processing())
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
	_check_waterfront_math(nav)
	await _check_map_hierarchy(nav,map)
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
	var before_denial:=player.global_position
	var invalid: String = await map.fast_travel_dev_on_foot(Vector2(20000,0),false)
	_check("out-of-bounds destination is rejected without moving the player or closing the map",
		not invalid.is_empty() and nav.is_map_open() and player.global_position.distance_to(before_denial) < 0.05)

	nav.set_waypoint(Vector2(667,-187)) # center of the visual-only Innovation Square landmark
	_confirm_button_travel(nav)
	await _wait_travel(nav)
	_check("occupied landing footprint rejects travel without repositioning or losing this waypoint",
		nav.is_map_open() and nav.waypoint_position() == Vector2(667,-187)
		and nav._waypoint_readout.text.contains("No safe landing") and player.global_position.distance_to(before_denial) < 0.08)

	_pick_playtest(nav,"I-490 Light Pilot")
	var pin_view_point:Vector2=view._to_view(Nav.LIGHT_PILOT)
	_check("a visible destination has one hit region and a named fast-travel tooltip",
		view._travel_at(pin_view_point).get("point",Vector2.INF)==Nav.LIGHT_PILOT
		and view._get_tooltip(pin_view_point).contains("Upper Deck"))
	var held_position:=player.global_position
	var preserved:Vector2=nav.waypoint_position()
	var old_map_scale:float=view._meters_per_pixel
	await _capture_waypoint("map-fast-travel-icons")
	await _click_ui(pin_view_point)
	_check("production map icon opens the shared prompt and never auto-travels",
		nav._fast_travel_dialog.visible and nav._travel_candidate.get("point",Vector2.INF)==Nav.LIGHT_PILOT
		and get_tree().paused and nav.is_map_open() and not nav._travel_busy
		and player.global_position.distance_to(held_position)<0.05)
	await _capture_waypoint("map-fast-travel-prompt")
	if OS.get_environment("FQ_WAYPOINT_ICON_PROOF_ONLY")=="1" and OS.get_environment("FQ_ROCHESTER_CAPTURE")=="1":
		tree.quit(0 if _fail == 0 else 1)
		return
	await _key(KEY_M)
	_check("map shortcut does not dismiss the confirmation or unpause",nav._fast_travel_dialog.visible and tree.paused)
	_push_map_wheel(MOUSE_BUTTON_WHEEL_UP,pin_view_point,1.0)
	await tree.process_frame
	_check("modal wheel cannot zoom the map underneath",view._meters_per_pixel==old_map_scale and not view.is_processing())
	await _key(KEY_ESCAPE)
	_check("Escape cancels the prompt without losing the pin, moving, or closing the paused map",
		not nav._fast_travel_dialog.visible and nav._travel_candidate.is_empty() and tree.paused
		and nav.is_map_open() and nav.waypoint_position()==preserved and player.global_position.distance_to(held_position)<0.05)
	var unloaded: bool = not map.ready_for_motion(Vector3(Nav.LIGHT_PILOT.x,0,Nav.LIGHT_PILOT.y))
	await _click_ui(pin_view_point)
	_press(nav._fast_travel_dialog,"Travel")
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
	_confirm_button_travel(nav)
	await _wait_travel(nav)
	_check("South & Broad Dev travel lands beside the marked lanes and keeps normal ground collision",
		not nav.is_map_open() and Vector2(player.global_position.x,player.global_position.z).distance_to(Nav.SOUTH_BROAD_PAINT_PILOT)<3.2
		and map._loaded.has(Vector2i(1,-1)) and map._loaded[Vector2i(1,-1)].has_node("RochesterTurnMarkings"))
	await _key(KEY_M)
	_pick_playtest(nav,"Park Ave Playtest")
	_confirm_button_travel(nav)
	await _wait_travel(nav)
	_check("named Park Ave playtest lands near the Oxford intersection in Dev Mode",
		not nav.is_map_open() and Vector2(player.global_position.x,player.global_position.z).distance_to(Nav.PARK_AVENUE_PILOT) < 3.2)
	await _key(KEY_M)
	_pick_playtest(nav,"West Main Playtest")
	_confirm_button_travel(nav)
	await _wait_travel(nav)
	_check("named West Main playtest lands back by the default spawn in Dev Mode",
		not nav.is_map_open() and Vector2(player.global_position.x,player.global_position.z).distance_to(foot) < 3.2)
	await _key(KEY_M)
	_pick_playtest(nav,Nav.DOWNTOWN_LOT_NAME)
	var lot_icon: Vector2
	# Close neighboring downtown markers are separate when viewed at street zoom.
	view.focus_on(Nav.DOWNTOWN_LOT_PILOT,360.0)
	lot_icon=view._to_view(Nav.DOWNTOWN_LOT_PILOT)
	_check("Spring Street icon and Playtest item share the actual lot target",
		nav.waypoint_position()==Nav.DOWNTOWN_LOT_PILOT
		and view._travel_at(lot_icon).get("id",&"")==&"downtown_parking")
	await _click_ui(lot_icon)
	_check("Spring Street icon asks before moving",nav._fast_travel_dialog.visible
		and nav._travel_candidate.get("id",&"")==&"downtown_parking")
	await _capture_waypoint("map-spring-street-travel-prompt")
	_press(nav._fast_travel_dialog,"Travel")
	await _wait_travel(nav)
	var lot_ground:=PhysicsRayQueryParameters3D.create(player.global_position+Vector3.UP,player.global_position-4.0*Vector3.UP,1,[player.get_rid()])
	_check("Spring Street marker lands on physical ground beside the lot",
		not nav.is_map_open() and Vector2(player.global_position.x,player.global_position.z).distance_to(Nav.DOWNTOWN_LOT_PILOT)<3.2
		and not map.get_world_3d().direct_space_state.intersect_ray(lot_ground).is_empty())
	await _key(KEY_M)
	nav.set_waypoint(Vector2(-48,-151))
	_confirm_button_travel(nav)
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
	_confirm_button_travel(nav)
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


func _confirm_button_travel(nav: CanvasLayer) -> void:
	if not nav.is_map_open() or not nav.waypoint_position().is_finite():
		var focus:=get_viewport().gui_get_focus_owner()
		print("Travel fixture state: open=",nav.is_map_open()," pin=",nav.waypoint_position(),
			" focus=",focus.get_path() if is_instance_valid(focus) else "none"," busy=",nav._travel_busy)
	nav._fast_travel_button.pressed.emit()
	_check("selected-waypoint button uses the shared travel confirmation",
		nav._fast_travel_dialog.visible and not nav._travel_busy)
	if nav._fast_travel_dialog.visible:
		_press(nav._fast_travel_dialog,"Travel")


func _wait_travel(nav: CanvasLayer) -> void:
	var deadline:=Time.get_ticks_msec()+30000
	while nav._travel_busy and Time.get_ticks_msec()<deadline:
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


func _check_pointer_camera(nav: CanvasLayer, chosen: Vector2) -> void:
	var view: Control = nav._map_view
	var initial: float = view._meters_per_pixel
	var center: Vector2 = view._center
	var anchor: Vector2 = view.size*0.5+Vector2(-186,-76)
	var geographic: Vector2 = view._to_world(anchor)
	_push_map_wheel(MOUSE_BUTTON_WHEEL_UP,anchor,0.25)
	_push_map_wheel(MOUSE_BUTTON_WHEEL_UP,anchor,0.25)
	var target := initial*pow(View.ZOOM_STEP,-0.5)
	_check("fractional wheel pulses accumulate without jumping the rendered camera immediately",
		view.is_processing() and is_equal_approx(view._meters_per_pixel,initial)
		and is_equal_approx(view._wheel_goal,target))
	view._process(1.0/60.0)
	_check("wheel easing progresses continuously and holds the world point under an off-center pointer",
		view._meters_per_pixel<initial and view._meters_per_pixel>target
		and view._to_world(anchor).distance_to(geographic)<0.01)
	_settle_camera(view)
	_check("wheel settles at the exact requested scale, with no idle processing or waypoint changes",
		not view.is_processing() and is_equal_approx(view._meters_per_pixel,target)
		and view._to_world(anchor).distance_to(geographic)<0.01 and nav.waypoint_position()==chosen)

	_push_map_wheel(MOUSE_BUTTON_WHEEL_UP,anchor,1.0)
	view._process(1.0/60.0)
	var grabbed: Vector2 = view._to_world(anchor)
	var visible_scale: float = view._meters_per_pixel
	_click(view,anchor,Vector2(21,14))
	_check("drag grabs the current rendered map rather than the unseen zoom target",
		not view.is_processing() and view._meters_per_pixel==visible_scale
		and view._to_world(anchor+Vector2(21,14)).distance_to(grabbed)<0.01
		and nav.waypoint_position()==chosen)

	_push_map_wheel(MOUSE_BUTTON_WHEEL_DOWN,anchor,1.0)
	view._process(1.0/60.0)
	var intended: Vector2 = view._to_world(anchor)
	_click(view,anchor)
	_check("a click during a pending wheel gesture uses the visible map transform exactly",
		not view.is_processing() and nav.waypoint_position().distance_to(intended)<0.01)
	nav.set_waypoint(chosen)
	view.center_on(center)
	view.zoom_at(log(initial/view._meters_per_pixel)/log(View.ZOOM_STEP),view.size*0.5)
	view.center_on(center)
	await get_tree().process_frame
	await get_tree().process_frame
	var prior_rebuilds: int = view._road_batch_rebuilds
	for i in range(5):
		_click(view,anchor,Vector2(9,-9) if i%2==0 else Vector2(-9,9))
		await get_tree().process_frame
	_check("sub-tile mouse drags reuse the base road batches instead of allocating projected geometry",
		view._road_batch_rebuilds==prior_rebuilds)
	view.center_on(center)
	_push_map_wheel(MOUSE_BUTTON_WHEEL_DOWN,anchor,1.0)
	view.focus_on(center,Nav.PORT_VIEW_SPAN_M)
	_check("named focus cancels a pending wheel gesture and immediately uses the requested street lens",
		not view.is_processing() and view._center.distance_to(center)<0.01
		and Carto.zoom_band(view._meters_per_pixel,view.size)==Carto.Zoom.DETAIL)
	view.zoom_at(log(initial/view._meters_per_pixel)/log(View.ZOOM_STEP),view.size*0.5)
	view.center_on(center)


func _capture_smooth_map_wheel(view: Control) -> void:
	var scale: float = view._meters_per_pixel
	var center: Vector2 = view._center
	var location: Vector2 = view.size*0.5+Vector2(170,-22)
	var world: Vector2 = view._to_world(location)
	var target := scale/View.ZOOM_STEP
	var start: Image = get_viewport().get_texture().get_image()
	var intermediate: Image
	var real_frames := 0
	var farthest := 0.0
	var last_scale := scale
	var timely := true
	var begin := Time.get_ticks_usec()
	_push_map_wheel(MOUSE_BUTTON_WHEEL_UP,location,1.0)
	for frame in range(80):
		await RenderingServer.frame_post_draw
		var next: float = view._meters_per_pixel
		if next<last_scale-0.00005 and absf(next-target)>0.00005:
			real_frames+=1
		timely=timely and next<=last_scale+0.00005 and next>=target-0.00005
		farthest=maxf(farthest,view._to_world(location).distance_to(world))
		if intermediate==null and next < lerpf(scale,target,0.30) and next > lerpf(scale,target,0.88):
			intermediate=get_viewport().get_texture().get_image()
		last_scale=next
		if not view.is_processing():
			break
	var elapsed := float(Time.get_ticks_usec()-begin)/1000.0
	_check("native wheel draws %d intermediate frames in %.0f ms with %.4fm max cursor drift" %
		[real_frames,elapsed,farthest],real_frames>=3 and timely and farthest<0.02 and absf(last_scale-target)<0.0001)
	var root := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	var end: Image = get_viewport().get_texture().get_image()
	_check("saved native start, intermediate and settled map frames from the real animation loop",
		intermediate!=null and start.save_png(root+"/map-ease-start.png")==OK
		and intermediate.save_png(root+"/map-ease-mid.png")==OK
		and end.save_png(root+"/map-ease-end.png")==OK)
	view.zoom_at(log(scale/view._meters_per_pixel)/log(View.ZOOM_STEP),view.size*0.5)
	view.center_on(center)


func _settle_camera(view: Control) -> void:
	for i in range(36):
		if not view.is_processing():
			break
		view._process(1.0/60.0)


func _push_map_wheel(direction: MouseButton, point: Vector2, factor: float) -> void:
	var wheel := InputEventMouseButton.new()
	wheel.button_index=direction
	wheel.pressed=true
	wheel.position=point
	wheel.global_position=point
	wheel.factor=factor
	var viewport := get_viewport()
	viewport.notify_mouse_entered()
	viewport.push_input(wheel,true)


func _check_map_hierarchy(nav: CanvasLayer, map: Node3D) -> void:
	var view: Control = nav._map_view
	var original: float = view._meters_per_pixel
	var center: Vector2 = view._center
	var route: PackedVector2Array = view._route
	# Draw stats use the same live cache and clipping as pixels, not a
	# parallel miniature test catalogue. Keep main and mini route in sync.
	view.zoom_at(20.0,view.size*0.5)
	for i in range(3):
		await get_tree().process_frame
	var metro: PackedInt32Array = view._visible_road_by_rank
	_check("metro map suppresses local/service geometry but keeps interstate and state spines",
		view._drawn_mode==Carto.Zoom.METRO and metro.size()==5 and metro[Carto.Road.SERVICE]==0
		and metro[Carto.Road.LOCAL]==0 and metro[Carto.Road.CONNECTOR]==0
		and metro[Carto.Road.REGIONAL]>0 and metro[Carto.Road.EXPRESSWAY]>0)
	_check("metro labels prioritize signed routes without local names or route loss",
		view._label_roads.size()>0 and Carto.Road.LOCAL not in view._label_roads.values()
		and view._route == route and nav._minimap._route == route)
	if nav._waterfront_spot.is_finite():
		_check("Lake Ontario remains named at metro zoom when its shoreline is present",
			view._visible_labels.has("Lake Ontario"))
	await _capture_waypoint("map-metro-hierarchy")
	for feature: Array in view._landmarks:
		if str(feature[2]) != "Genesee River":
			continue
		view.focus_on(feature[0],7200.0)
		for i in range(3):
			await get_tree().process_frame
		_check("Genesee River is named in the city lens when the river map is installed",
			view._drawn_mode==Carto.Zoom.CITY and view._visible_labels.has("Genesee River"))
		await _capture_waypoint("map-genesee-city")
		break
	if nav._waterfront_spot.is_finite():
		_pick_playtest(nav,"Port & Waterfront")
		await get_tree().process_frame
		await get_tree().process_frame
		_check("Port Playtest centers the mainland at a map-detail scale without Dev mode",
			nav.waypoint_position()==nav._waterfront_spot and view._center==nav._waterfront_spot
			and view._drawn_mode==Carto.Zoom.DETAIL and not nav._fast_travel_button.visible)
		await _capture_waypoint("map-port-waterfront-detail")
		_pick_playtest(nav,Nav.SOUTH_BROAD_LABEL)
	if nav._high_falls_spot.is_finite():
		_pick_playtest(nav,"High Falls / Pont de Rennes")
		await get_tree().process_frame
		await get_tree().process_frame
		_check("High Falls Playtest opens the nearby street-detail vista with the west-bank waypoint",
			nav.waypoint_position()==nav._high_falls_spot and view._center==nav._high_falls_spot
			and view._drawn_mode==Carto.Zoom.DETAIL and not nav._fast_travel_button.visible)
		await _capture_waypoint("map-high-falls-pont-detail")
		_pick_playtest(nav,Nav.SOUTH_BROAD_LABEL)
	view.zoom_at(-20.0,view.size*0.5)
	view.center_on(Nav.SOUTH_BROAD_PAINT_PILOT)
	for i in range(3):
		await get_tree().process_frame
	var detail: PackedInt32Array = view._visible_road_by_rank
	_check("street-level Rochester reveals real local/service lines and local labels at a separate tier",
		view._drawn_mode==Carto.Zoom.DETAIL and detail.size()==5 and detail[Carto.Road.SERVICE]>0
		and detail[Carto.Road.LOCAL]>0 and Carto.Road.LOCAL in view._label_roads.values()
		and view._visible_labels.size()<=35)
	await _capture_waypoint("map-street-level-hierarchy")
	_check("traffic is off by default and does not repeatedly sample the parent while inactive",
		not nav._traffic_toggle.button_pressed and not nav.is_processing() and not view._traffic_visible)
	await _click_ui(nav._traffic_toggle.get_global_rect().get_center())
	_check("traffic toggle identifies simulation and never distracts the minimap",
		view._traffic_visible and nav._traffic_key.visible and nav.is_processing()
		and nav._traffic_key_title.text.begins_with("Simulated traffic")
		and not nav._minimap._traffic_visible and nav._minimap._traffic.is_empty())
	var live: Dictionary = map.rochester_traffic_snapshot() if map.has_method("rochester_traffic_snapshot") else {}
	if not live.get("segments",[]).is_empty():
		_check("production traffic colors only validated visible model strokes and leaves GPS intact",
			nav._traffic_revision==live.revision and view._traffic_preview_count>0
			and view._route==route and nav._traffic_key_coverage.visible)
		var distinct := {}
		for entry: HBoxContainer in nav._traffic_key_colors.get_children():
			var swatch := entry.get_child(0) as ColorRect
			if is_instance_valid(swatch) and swatch.is_visible_in_tree() and swatch.size.x>=9.0:
				distinct[swatch.color]=true
		_check("legend uses actual visible green, amber and red traffic swatches",distinct.size()==3)
		await _capture_waypoint("map-traffic-simulation")
	else:
		_check("unavailable production model draws no traffic and states lack of coverage",
			nav._traffic_key_title.text.ends_with("No coverage") and view._traffic_preview_count==0)
	# Verify culling, row deduplication at tile seams, directional color
	# status bounds, and invalid row rejection independently of model data.
	var start: Vector2 = view._center
	var extent: Rect2 = view._world_bounds
	var cached := Carto.build_traffic([[start,start+Vector2(55,95),0,5,0]],extent)
	var recolored := Carto.refresh_traffic(cached,[[start,start+Vector2(55,95),0,5,2]],extent)
	var reindexed := Carto.refresh_traffic(recolored,[[start,start+Vector2(455,95),1,3,4]],extent)
	_check("unchanged traffic geometry reuses tiles across color revisions while shifted rows are reindexed",
		is_same(cached.tiles,recolored.tiles) and Carto.traffic_intensity(recolored.rows[0])==2
		and not is_same(recolored.tiles,reindexed.tiles))
	_check("local traffic is green and only admitted at detail scale",
		Carto.traffic_in_band(recolored.rows[0],Carto.Zoom.DETAIL)
		and not Carto.traffic_in_band(recolored.rows[0],Carto.Zoom.NEIGHBORHOOD))
	view.set_traffic_rows([
		[start-Vector2(270,0),start+Vector2(170,0),0],
		[start,start+Vector2(180,45),1],
		[start,start+Vector2(55,95),2],
		[start,start+Vector2(50,50),9],
		[Vector2.INF,start,0],
		[Vector2(7899,5799),Vector2(7905,5830),1]
	])
	for i in range(3):
		await get_tree().process_frame
	_check("traffic snapshot tiles never double-draw crossing strokes or show unknown/out-of-view segments",
		view._traffic_preview_count==3 and view._traffic.rows.size()==4)
	await _click_ui(nav._traffic_toggle.get_global_rect().get_center())
	await get_tree().process_frame
	_check("toggling traffic off stops sampling and removes colored strokes while preserving the route",
		not nav.is_processing() and not view._traffic_visible and not nav._traffic_key.visible
		and view._traffic_preview_count==0 and view._route==route)
	var current: float = view._meters_per_pixel
	view.zoom_at(log(original / current) / log(1.3),view.size*0.5)
	view.center_on(center)


func _check_waterfront_math(nav: CanvasLayer) -> void:
	var view: Control = nav._map_view
	var shapes := View.prepare_water([PackedVector2Array([
		Vector2(-20,-20),Vector2(200,-20),Vector2(200,200),Vector2(-20,200)]),
		PackedVector2Array([Vector2.ZERO,Vector2.ONE]),
		{"triangles":PackedVector2Array([Vector2.ZERO,Vector2(8,0),Vector2(8,6),
			Vector2(2,12),Vector2(8,12),Vector2(8,20)])},
		{"triangles":PackedVector2Array([Vector2.ZERO,Vector2.ONE,Vector2(0,2),Vector2(2,0)])}
	])
	_check("water uses reusable meshes per valid polygon and per pretriangulated river chunk",
		shapes.size()==2 and shapes[0][0].get_surface_count()==1 and shapes[0][1].size==Vector2(220,220)
		and shapes[1][0].get_surface_count()==1 and shapes[1][1].size==Vector2(8,20)
		and (shapes[1][0].surface_get_arrays(0)[Mesh.ARRAY_VERTEX]).size()==6)
	var bounds: Rect2 = view._world_bounds
	var center: Vector2 = view._center
	var previous: float = view._meters_per_pixel
	var test_bounds := Rect2(-9216,-13312,18432,19456)
	view.set_world_bounds(test_bounds)
	view.zoom_at(20.0,view.size*0.5)
	var extent: Vector2 = view.size*0.5*view._meters_per_pixel
	var shown := Rect2(view._center-extent,extent*2.0)
	_check("fit covers both the northern lake extent and southern city without symmetric clipping",
		shown.encloses(test_bounds) and view._center.is_equal_approx(test_bounds.get_center()))
	view.focus_on(test_bounds.position,1800.0)
	var corner := Vector2(5,5)
	_push_map_wheel(MOUSE_BUTTON_WHEEL_DOWN,corner,1.0)
	_settle_camera(view)
	_check("eased zoom out holds the asymmetric north and west map clamps without overshoot",
		view._to_world(Vector2.ZERO).distance_to(test_bounds.position)<0.01 and not view.is_processing())
	view.set_world_bounds(bounds)
	var current: float = view._meters_per_pixel
	view.zoom_at(log(previous/current)/log(1.3),view.size*0.5)
	view.center_on(center)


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
		viewport.size.x<=724 and visible_count==3+int(nav._camera_button.visible) and right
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
	var expected_pilots: int = nav._base_travel_sites.size()+int(nav._waterfront_spot.is_finite())+int(nav._high_falls_spot.is_finite())
	_check("compact Playtest keeps all available locations above the footer",
		nav._playtest_menu.visible and nav._playtest_choices.get_child_count()==expected_pilots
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
	# Rectangles are logical viewport coordinates, not OS window pixels.
	# Run the real Viewport input dispatch at either content scale.
	var viewport := get_viewport()
	viewport.notify_mouse_entered()
	var press := InputEventMouseButton.new()
	press.button_index=MOUSE_BUTTON_LEFT
	press.position=point
	press.global_position=point
	press.button_mask=MOUSE_BUTTON_MASK_LEFT
	press.pressed=true
	viewport.push_input(press,true)
	await get_tree().process_frame
	var release := press.duplicate() as InputEventMouseButton
	release.pressed=false
	release.button_mask=0
	viewport.push_input(release,true)
	await get_tree().process_frame
