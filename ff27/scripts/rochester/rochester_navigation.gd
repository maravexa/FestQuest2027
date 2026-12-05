## Rochester's navigation UI and one modal input owner. Does not affect legacy maps.
extends CanvasLayer

const View = preload("res://ff27/scripts/rochester/rochester_map_view.gd")
const Carto = preload("res://ff27/scripts/rochester/rochester_cartography.gd")
const TRAFFIC_REFRESH_SEC := 0.5
const PORT_VIEW_SPAN_M := 2200.0
const HIGH_FALLS_VIEW_SPAN_M := 1560.0
const RouteProgress = preload("res://ff27/scripts/rochester/rochester_route_progress.gd")
const REROUTE_DELAY_MS := 750
const ROUTE_RETRY_AFTER_M := 22.0
const ROUTE_REFRESH_METRES := 5.0
const LIGHT_PILOT := Vector2(5310.01, 1233.86)
const LIGHT_PILOT_NAME := "I-490 Light Pilot · Upper Deck"
const PARK_AVENUE_PILOT := Vector2(2150.62, 392.96)
# Spring Street fixture: land on the north apron, not in an occupied stall.
const DOWNTOWN_LOT_PILOT := Vector2(-192.9606,-110.2647)
const DOWNTOWN_LOT_NAME := "Spring Street · Parking Lot"
const SOUTH_BROAD_PAINT_PILOT := Vector2(390.21, -246.9)
const SOUTH_BROAD_LABEL := "South & Broad"
# Land on the untrimmed residential stem, not on the sidewalk or bulb.
const SHEPPLER_PILOT := Vector2(-1114.8816,-8044.5448)
const SHEPPLER_LABEL := "Sheppler Street · Cul-de-sac"
const GRAND_TETON_PILOT := Vector2(-2725.02,-6949.99)
const GRAND_TETON_LABEL := "Grand Teton · Road Curve"
const AFFINITY_PILOT := Vector2(-5147.55,-9840.89)
const AFFINITY_LABEL := "Affinity Lane · Road Curve"
const MINIMAP_EDGE := 24.0
const DRIVE_HINT_GAP := 8.0
const MINIMAP_ASPECT := 184.0 / 246.0
var _minimap: Control
var _drive_hint: Label
var _map_view: Control
var _overlay: ColorRect
var _map_status: VBoxContainer
var _map_tools: HBoxContainer
var _map_guidance: VBoxContainer
var _map_actions: HBoxContainer
var _camera_button: Button
var _traffic_toggle: Button
var _traffic_key: PanelContainer
var _traffic_key_title: Label
var _traffic_key_colors: HBoxContainer
var _traffic_key_coverage: Label
var _traffic_revision := -1
var _traffic_elapsed := 0.0
var _map_landmarks := []
var _waterfront_landmarks := []
var _waterfront_spot := Vector2.INF
var _waterfront_button: Button
var _high_falls_spot := Vector2.INF
var _high_falls_button: Button
var _playtest_button: Button
var _playtest_menu: PanelContainer
var _playtest_choices: VBoxContainer
var _route_chip: PanelContainer
var _route_layout_text := ""
var _street: Label
var _district_strip: ColorRect
var _district: Label
var _hud_allowed := true
var _hud: OverworldHUD
var _readout: Label
var _waypoint_readout: Label
var _clear_waypoint_button: Button
var _fast_travel_button: Button
var _fast_travel_dialog: StyledConfirmDialog
var _travel_candidate: Dictionary = {}
var _base_travel_sites: Array = []
var _waypoint := Vector2.INF
var _waypoint_name := ""
var _upper_deck := false
var _route_progress := RouteProgress.new()
var _route_status := ""
var _position_3d := Vector3.INF
var _route_result_origin := Vector3.INF
var _off_route_since := -1
var _route_render_at := -INF
var _route_route_m := 0.0
var _near_pin := false
var _arrived := false
var _gps_banner: PanelContainer
var _gps_text: Label
var _travel_busy := false
var _travel_message := ""
var _open: bool = false
var _prior_pause: bool
var _prior_mouse: Input.MouseMode


func prepare(roads: Dictionary, districts: Array, playtest_point: Vector2, drive_hint: Label,
		cartography_cache: Dictionary = {}) -> void:
	_drive_hint = drive_hint
	var cache := View.create_cache(roads) if cartography_cache.is_empty() else cartography_cache
	layer = 60
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	_minimap = View.new()
	_minimap.name = "RochesterMinimap"
	_minimap.configure(cache,districts,true)
	add_child(_minimap)
	_district_strip = ColorRect.new()
	_district_strip.name = "RochesterDistrict"
	_district_strip.color = Color(0.030,0.075,0.09,0.86)
	_district_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_district_strip.position = Vector2(24,154)
	_district_strip.size = Vector2(246,28)
	add_child(_district_strip)
	_district = Label.new()
	_district.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_district.offset_left = 8
	_district.offset_right = -6
	_district.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_district.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_district.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(_district,UITextStandard.Role.BODY,{"outlined":true})
	_district_strip.add_child(_district)
	_hud = get_tree().get_first_node_in_group("overworld_hud") as OverworldHUD
	_street = Label.new()
	_street.name = "CurrentRoadLabel"
	_street.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_street.offset_left = -420
	_street.offset_right = 420
	_street.offset_top = 117
	_street.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_street.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(_street,UITextStandard.Role.HEADER,{"outlined":true})
	_street.hide()
	add_child(_street)

	_overlay = ColorRect.new()
	_overlay.name = "RochesterMapPopup"
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.color = Color(0.025,0.050,0.075,0.91)
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.hide()
	add_child(_overlay)
	# Cartography is the first full-rect child. The chrome is always above it,
	# independent of map dimensions; only actual controls consume gestures.
	_map_view = View.new()
	_map_view.name = "RochesterCartography"
	_map_view.configure(cache,districts,false)
	_map_view.set_pilot(LIGHT_PILOT)
	_map_view.location_selected.connect(_choose_map_location)
	_map_view.fast_travel_selected.connect(_confirm_fast_travel)
	_map_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(_map_view)
	var audit_gate := Callable(get_parent(),"can_dev_fast_travel")
	_minimap.set_road_audit_source(get_parent(),audit_gate)
	_map_view.set_road_audit_source(get_parent(),audit_gate)

	_map_status = VBoxContainer.new()
	_map_status.name = "RochesterMapStatus"
	_map_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_status.add_theme_constant_override("separation",5)
	_overlay.add_child(_map_status)
	var title := Label.new()
	title.text = "ROCHESTER"
	title.add_theme_color_override("font_color",Color("#bceef2"))
	UITextStandard.attach(title,UITextStandard.Role.HEADER)
	_map_status.add_child(_map_chip(title))
	_readout = Label.new()
	_readout.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_readout.clip_text = true
	UITextStandard.attach(_readout,UITextStandard.Role.BODY)
	_map_status.add_child(_map_chip(_readout))

	_map_tools = HBoxContainer.new()
	_map_tools.name = "RochesterMapTools"
	_map_tools.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_tools.add_theme_constant_override("separation",6)
	_overlay.add_child(_map_tools)
	_map_tools.add_child(_map_button("−","Zoom out",_zoom_button.bind(1.0)))
	_map_tools.add_child(_map_button("+","Zoom in",_zoom_button.bind(-1.0)))
	_map_tools.add_child(_map_button("Center on me","Center the world map on your location.",_map_view.center_on_player,34.0))
	_map_tools.add_child(_map_button("Close  ·  Esc","Return to the game.",close_map,34.0))

	_map_actions = HBoxContainer.new()
	_map_actions.name = "RochesterMapActions"
	_map_actions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map_actions.add_theme_constant_override("separation",6)
	_overlay.add_child(_map_actions)
	_traffic_toggle = _map_button("Traffic","Show simulated traffic for the current in-game day and time.",
		Callable(),44.0)
	_traffic_toggle.toggle_mode = true
	_traffic_toggle.toggled.connect(func(_checked: bool) -> void: _toggle_traffic())
	_map_actions.add_child(_traffic_toggle)
	_camera_button=_map_button("Cameras","Watch live simulated Rochester traffic. Open while standing on foot.",_open_cameras,44.0)
	_camera_button.visible=get_parent().has_method("has_rochester_cameras") \
		and bool(get_parent().call("has_rochester_cameras"))
	_map_actions.add_child(_camera_button)
	_traffic_key = _make_traffic_key()
	_traffic_key.hide()
	_overlay.add_child(_traffic_key)
	_playtest_button = _map_button("Playtest  ▴","Choose a featured location.",_toggle_playtest_menu,44.0)
	_map_actions.add_child(_playtest_button)
	_clear_waypoint_button = _map_button("Clear Waypoint","Remove the selected location.",clear_waypoint,44.0)
	_map_actions.add_child(_clear_waypoint_button)
	_fast_travel_button = _map_button("Fast Travel","Dev Build Mode only. Leaves any vehicle behind.",_fast_travel,44.0)
	_map_actions.add_child(_fast_travel_button)

	_map_guidance = VBoxContainer.new()
	_map_guidance.name = "RochesterMapGuidance"
	_map_guidance.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(_map_guidance)
	_waypoint_readout = Label.new()
	_waypoint_readout.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_waypoint_readout.clip_text = true
	UITextStandard.attach(_waypoint_readout,UITextStandard.Role.BODY)
	_route_chip = _map_chip(_waypoint_readout)
	_route_chip.hide()
	_map_guidance.add_child(_route_chip)
	_waypoint_readout.minimum_size_changed.connect(_layout_map_chrome.call_deferred)

	_playtest_menu = PanelContainer.new()
	_playtest_menu.name = "RochesterPlaytestMenu"
	_playtest_menu.add_theme_stylebox_override("panel",_map_style(Color(0.027,0.054,0.077,0.97),Color("#548d95")))
	_playtest_choices = VBoxContainer.new()
	_playtest_choices.add_theme_constant_override("separation",4)
	_playtest_menu.add_child(_playtest_choices)
	# One catalogue feeds the keyboard-accessible Playtest list and map glyphs.
	# Keep existing named fixtures stable for QA and saved waypoint workflows.
	var terrace := preload("res://ff27/scripts/rochester/rochester_terrace_trail.gd")
	var airport_door := preload("res://ff27/airports/kroc/layout.gd").entrance()
	_base_travel_sites=[
		{"id":&"i490_crossing","point":LIGHT_PILOT,"label":LIGHT_PILOT_NAME,"upper":true,
			"button":"I-490 Light Pilot","hint":"Mark the upper deck at the I-590 / S-590 interchange."},
		{"id":&"i490_exit21_northbound","point":Vector2(5632.0,1333.39),"label":"I-490 Exit 21 to NY-590 North","upper":false,
			"button":"I-490 Exit 21 to NY-590 North","hint":"Inspect the continuous northbound connector."},
		{"id":&"i490_exit16_westbound","point":Vector2(1067.42,949.50),"label":"I-490 Exit 16 Westbound","upper":false,
			"button":"I-490 Exit 16 Westbound","hint":"Start before the signed Clinton Avenue exit and pedestrian bridge."},
		{"id":&"downtown_parking","point":DOWNTOWN_LOT_PILOT,"label":DOWNTOWN_LOT_NAME,"upper":false,
			"button":DOWNTOWN_LOT_NAME,"hint":"Inspect the graded lot, painted bays and drivable parking."},
		{"id":&"west_main","point":playtest_point,"label":"West Main Playtest","upper":false,
			"button":"West Main Playtest","hint":"Mark West Main and Fitzhugh."},
		{"id":&"park_oxford","point":PARK_AVENUE_PILOT,"label":"Park Ave Playtest","upper":false,
			"button":"Park Ave Playtest","hint":"Mark the Park Avenue and Oxford Street building and terrain pilot."},
		{"id":&"south_broad","point":SOUTH_BROAD_PAINT_PILOT,"label":SOUTH_BROAD_LABEL,"upper":false,
			"button":SOUTH_BROAD_LABEL,"hint":"Mark the South Avenue approach to East Broad."},
		{"id":&"high_falls_terrace","point":terrace.ARRIVAL,"label":terrace.LABEL,"upper":false,
			"button":terrace.LABEL,"hint":"Walk the east-bank path from Pont de Rennes to the overlook."},
		{"id":&"suburban_orchard","point":Vector2(-5552.32,-10108.27),"label":"Orchard Creek Circle","upper":false,
			"button":"Orchard Creek Circle","hint":"Test the connected northwestern residential roads."},
		{"id":&"suburban_southland","point":Vector2(-1821.835,4716.48),"label":"Southland Drive","upper":false,
			"button":"Southland Drive","hint":"Test the connected southern residential roads."},
		{"id":&"sheppler_turnaround","point":SHEPPLER_PILOT,"label":SHEPPLER_LABEL,"upper":false,
			"button":SHEPPLER_LABEL,"hint":"Inspect the paved turnaround and continuous sidewalk."},
		{"id":&"grand_teton_curve","point":GRAND_TETON_PILOT,"label":GRAND_TETON_LABEL,"upper":false,
			"button":GRAND_TETON_LABEL,"hint":"Inspect the redrawn street curve and both pavement edges."},
		{"id":&"affinity_curve","point":AFFINITY_PILOT,"label":AFFINITY_LABEL,"upper":false,
			"button":AFFINITY_LABEL,"hint":"Inspect the smooth bend and the transition back to a straight road."},
		{"id":&"kroc","point":airport_door,"label":"KROC Observatory","upper":false,
			"button":"KROC Observatory","hint":"Mark the public viewing entrance at the terminal."},
	]
	for site: Dictionary in _base_travel_sites:
		var select_site := _choose_named_pilot.bind(site.point,site.label,site.upper)
		_playtest_choices.add_child(_map_button(site.button,site.hint,_pick_playtest.bind(select_site),44.0))
	_refresh_travel_sites()
	_playtest_menu.hide()
	_overlay.add_child(_playtest_menu)
	_fast_travel_dialog=StyledConfirmDialog.new()
	_fast_travel_dialog.name="RochesterFastTravelConfirm"
	_fast_travel_dialog.confirmed.connect(_travel_confirmed)
	_fast_travel_dialog.canceled.connect(func()->void: _travel_candidate.clear())
	_overlay.add_child(_fast_travel_dialog)
	_overlay.resized.connect(_layout_map_chrome)
	_map_tools.minimum_size_changed.connect(_layout_map_chrome.call_deferred)
	_map_actions.minimum_size_changed.connect(_layout_map_chrome.call_deferred)
	_map_guidance.minimum_size_changed.connect(_layout_map_chrome.call_deferred)
	_layout_map_chrome()
	get_viewport().size_changed.connect(_layout_hud)
	_layout_hud()


func set_landmarks(landmarks: Array) -> void:
	_map_landmarks=landmarks.duplicate()
	_map_view.set_landmarks(_map_landmarks+_waterfront_landmarks)


func set_waterfront(water_polygons: Array, landmarks: Array, waterfront_spot:=Vector2.INF, bounds:=Rect2(), pier_lines:Array=[]) -> void:
	_map_view.set_world_bounds(bounds)
	_minimap.set_world_bounds(bounds)
	_waterfront_landmarks=landmarks.duplicate()
	_map_view.set_landmarks(_map_landmarks+_waterfront_landmarks)
	var cache := View.prepare_water(water_polygons)
	_map_view.set_water(cache,pier_lines)
	_minimap.set_water(cache,pier_lines)
	_waterfront_spot=waterfront_spot
	if waterfront_spot.is_finite() and not is_instance_valid(_waterfront_button):
		_waterfront_button = _map_button("Port & Waterfront","Mark the Lake Ontario waterfront playtest.",
			_pick_playtest.bind(_choose_waterfront),44.0)
		_playtest_choices.add_child(_waterfront_button)
	if is_instance_valid(_waterfront_button):
		_waterfront_button.visible=waterfront_spot.is_finite()
	_refresh_travel_sites()


func _choose_waterfront() -> void:
	if _waterfront_spot.is_finite() and _open and not _travel_busy:
		if set_waypoint(_waterfront_spot,"Port & Waterfront"):
			_map_view.focus_on(_waterfront_spot,PORT_VIEW_SPAN_M)


func set_high_falls_view(point: Vector2) -> void:
	_high_falls_spot = point
	if point.is_finite() and not is_instance_valid(_high_falls_button):
		_high_falls_button = _map_button("High Falls / Pont de Rennes","Mark the High Falls view from the accessible west bank.",
			_pick_playtest.bind(_choose_high_falls_view),44.0)
		_playtest_choices.add_child(_high_falls_button)
	if is_instance_valid(_high_falls_button):
		_high_falls_button.visible = point.is_finite()
	_refresh_travel_sites()


func _refresh_travel_sites() -> void:
	var sites:=_base_travel_sites.duplicate()
	sites.append({"point":Vector2(-4773.0,-676.5),"label":"I-490 Gates Service Crossover","upper":false})
	if _waterfront_spot.is_finite():
		sites.append({"point":_waterfront_spot,"label":"Port & Waterfront","upper":false})
	if _high_falls_spot.is_finite():
		sites.append({"point":_high_falls_spot,"label":"High Falls / Pont de Rennes","upper":false})
	_map_view.set_fast_travel_sites(sites,Callable(get_parent(),"can_dev_fast_travel"))


func _choose_high_falls_view() -> void:
	if _high_falls_spot.is_finite() and _open and not _travel_busy:
		if set_waypoint(_high_falls_spot,"High Falls / Pont de Rennes"):
			_map_view.focus_on(_high_falls_spot,HIGH_FALLS_VIEW_SPAN_M)


func _make_traffic_key() -> PanelContainer:
	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_stylebox_override("panel",_map_style(Color(0.035,0.08,0.10,0.95),Color(0.30,0.59,0.63,0.75)))
	var body := VBoxContainer.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(body)
	_traffic_key_title = Label.new()
	_traffic_key_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(_traffic_key_title,UITextStandard.Role.CAPTION)
	body.add_child(_traffic_key_title)
	_traffic_key_colors = HBoxContainer.new()
	_traffic_key_colors.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_traffic_key_colors.add_theme_constant_override("separation",12)
	body.add_child(_traffic_key_colors)
	for rank in range(3):
		var entry := HBoxContainer.new()
		entry.mouse_filter = Control.MOUSE_FILTER_IGNORE
		entry.add_theme_constant_override("separation",4)
		_traffic_key_colors.add_child(entry)
		# Separately rendered swatches avoid theme text overrides and are
		# matched to the actual road palette, not the application's accent.
		var swatch := ColorRect.new()
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		swatch.color = Carto.TRAFFIC_INK[rank*4]
		swatch.custom_minimum_size = Vector2(10,9)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		entry.add_child(swatch)
		var caption := Label.new()
		caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
		caption.text = ["Free flow","Slow","Heavy"][rank]
		UITextStandard.attach(caption,UITextStandard.Role.CAPTION)
		entry.add_child(caption)
	_traffic_key_coverage = Label.new()
	_traffic_key_coverage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_traffic_key_coverage.text = "Coverage varies by road and zoom"
	_traffic_key_coverage.add_theme_color_override("font_color",Color("#a8bfc6"))
	UITextStandard.attach(_traffic_key_coverage,UITextStandard.Role.CAPTION)
	body.add_child(_traffic_key_coverage)
	return card


func _toggle_traffic() -> void:
	var active := _open and _traffic_toggle.button_pressed
	_traffic_key.visible = active
	_map_view.set_traffic_visible(active)
	set_process(active)
	if active:
		_traffic_elapsed=0.0
		_refresh_traffic()
	_layout_map_chrome()


func _process(delta: float) -> void:
	_traffic_elapsed += delta
	if _traffic_elapsed>=TRAFFIC_REFRESH_SEC:
		_traffic_elapsed = 0.0
		_refresh_traffic()


func _refresh_traffic() -> void:
	if not _open or not _traffic_toggle.button_pressed:
		return
	var snapshot: Variant = get_parent().call("rochester_traffic_snapshot") if get_parent().has_method("rochester_traffic_snapshot") else {}
	var current: int = int(snapshot.get("revision",-1)) if snapshot is Dictionary else -1
	var rows: Variant = snapshot.get("segments",[]) if snapshot is Dictionary else []
	var available: bool = current>=0 and rows is Array and not rows.is_empty()
	if not available:
		current = -1
	if current!=_traffic_revision:
		_traffic_revision=current
		_map_view.set_traffic_rows(rows if available else [])
	var stamp: String = str(snapshot.get("local_stamp","")) if available else ""
	var title := "Simulated traffic · %s" % (stamp if not stamp.is_empty() else "In-game time") \
		if available else "Simulated traffic · No coverage"
	if _traffic_key_title.text != title:
		_traffic_key_title.text=title
		_traffic_key_colors.visible=available
		_traffic_key_coverage.visible=available
		_layout_map_chrome()


func _zoom_button(steps: float) -> void:
	_map_view.zoom_at(steps,_map_view.size*0.5)


func _map_style(ink: Color, edge: Color, radius := 8) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = ink
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	style.content_margin_left = 9.0
	style.content_margin_right = 9.0
	style.content_margin_top = 5.0
	style.content_margin_bottom = 5.0
	return style


func _map_chip(label: Label) -> PanelContainer:
	var chip := PanelContainer.new()
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_theme_stylebox_override("panel",_map_style(Color(0.035,0.08,0.10,0.84),Color(0.30,0.59,0.63,0.39)))
	chip.add_child(label)
	return chip


func _map_button(title: String, help: String, action: Callable, height := 38.0) -> Button:
	var button := Button.new()
	button.text = title
	button.tooltip_text = help
	button.custom_minimum_size = Vector2(34.0,height)
	button.add_theme_stylebox_override("normal",_map_style(Color(0.045,0.095,0.116,0.91),Color(0.26,0.52,0.56,0.8)))
	button.add_theme_stylebox_override("hover",_map_style(Color(0.105,0.24,0.27,0.96),Color("#6ddbe8")))
	button.add_theme_stylebox_override("pressed",_map_style(Color(0.14,0.34,0.38,0.96),Color("#99f4f7")))
	button.add_theme_stylebox_override("disabled",_map_style(Color(0.042,0.07,0.08,0.77),Color(0.16,0.26,0.29,0.80)))
	var focus := _map_style(Color.TRANSPARENT,Color("#abeeef"))
	focus.set_border_width_all(2)
	button.add_theme_stylebox_override("focus",focus)
	UITextStandard.attach(button,UITextStandard.Role.BODY)
	if action.is_valid():
		button.pressed.connect(action)
	return button


func _layout_map_chrome() -> void:
	if not is_instance_valid(_map_guidance) or not is_instance_valid(_traffic_key):
		return
	var viewport := _overlay.size
	var inset := clampf(viewport.x*0.021,10.0,24.0)
	var top_right_size := _map_tools.get_combined_minimum_size()
	_map_tools.size = top_right_size
	_map_tools.position = Vector2(maxf(inset,viewport.x-inset-top_right_size.x),inset)
	var available_status := _map_tools.position.x-inset-10.0
	_map_status.position = Vector2(inset,inset)
	_map_status.size = Vector2(clampf(available_status,22.0,360.0),0)
	var action_size := _map_actions.get_combined_minimum_size()
	_map_actions.size = action_size
	_map_actions.position = Vector2(maxf(inset,viewport.x-inset-action_size.x),viewport.y-inset-action_size.y)
	var has_route_text := not _waypoint_readout.text.is_empty()
	_route_chip.visible = has_route_text
	if has_route_text:
		# A clipped Label does not contribute natural width. Ask its font, keep
		# one line, and use the next row only if a long pin and actions collide.
		var font := _waypoint_readout.get_theme_font("font")
		var point_size := _waypoint_readout.get_theme_font_size("font_size")
		var style := _route_chip.get_theme_stylebox("panel")
		var text_width := ceilf(font.get_string_size(_waypoint_readout.text,HORIZONTAL_ALIGNMENT_LEFT,-1,point_size).x) \
			+ style.get_minimum_size().x + 2.0
		var chip_size := _route_chip.get_combined_minimum_size()
		chip_size.x = minf(text_width,maxf(viewport.x-inset*2.0,0.0))
		var y := viewport.y-inset-chip_size.y
		if inset+chip_size.x+8.0>_map_actions.position.x:
			y = _map_actions.position.y-chip_size.y-6.0
		_map_guidance.size = chip_size
		_map_guidance.position = Vector2(inset,y)

	var exclusions := [Rect2(_map_status.position,_map_status.size),Rect2(_map_tools.position,_map_tools.size),
		Rect2(_map_actions.position,_map_actions.size)]
	if _traffic_key.visible:
		_traffic_key.size = _traffic_key.get_combined_minimum_size()
		_traffic_key.position = Vector2(viewport.x-inset-_traffic_key.size.x,
			_map_tools.position.y+_map_tools.size.y+6.0)
		exclusions.append(Rect2(_traffic_key.position,_traffic_key.size))
	if has_route_text:
		exclusions.append(Rect2(_map_guidance.position,_map_guidance.size))
	if _playtest_menu.visible:
		var menu_size := _playtest_menu.get_combined_minimum_size()
		var trigger := _playtest_button.get_global_rect()
		_playtest_menu.size = menu_size
		_playtest_menu.position = Vector2(
			clampf(trigger.position.x,inset,maxf(inset,viewport.x-inset-menu_size.x)),
			maxf(inset,_map_actions.position.y-menu_size.y-6.0))
		exclusions.append(Rect2(_playtest_menu.position,_playtest_menu.size))
	_map_view.set_chrome_exclusions(exclusions)


func _toggle_playtest_menu() -> void:
	if _playtest_menu.visible:
		_close_playtest_menu()
	else:
		_playtest_menu.show()
		_layout_map_chrome()
		_playtest_choices.get_child(0).grab_focus()


func _close_playtest_menu(restore_focus := true) -> void:
	if not _playtest_menu.visible:
		return
	_playtest_menu.hide()
	_layout_map_chrome()
	if restore_focus:
		_playtest_button.grab_focus()


func _pick_playtest(action: Callable) -> void:
	_close_playtest_menu()
	action.call()


func update_navigation(pos: Vector3, heading: Vector2, district: String, street: String, show_hud: bool = true) -> void:
	_hud_allowed = show_hud
	_layout_hud()
	_district.text = district
	_position_3d=pos
	_update_gps_position(pos)
	var p := Vector2(pos.x,pos.z)
	_minimap.set_marker(p,heading)
	_map_view.set_marker(p,heading)
	_street.text = street
	_street.visible = not street.is_empty() and not _open
	_readout.text = district if street.is_empty() else "%s  ·  %s" % [district,street]
	_update_waypoint_readout()


func waypoint_position() -> Vector2:
	return _waypoint


func drive_route_from(position: Vector3) -> Dictionary:
	if _waypoint==Vector2.INF:
		return {"status":"no_waypoint"}
	return get_parent().route_to_waypoint(position,_waypoint,_upper_deck)


func current_map_position() -> Vector2:
	return _map_view._marker


func _choose_map_location(point: Vector2) -> void:
	if not _open or _travel_busy:
		return
	if point.distance_to(LIGHT_PILOT) <= _map_view._meters_per_pixel*9.0:
		set_waypoint(LIGHT_PILOT,LIGHT_PILOT_NAME,true)
	else:
		set_waypoint(point)


func _choose_named_pilot(point: Vector2, label: String, upper := false) -> void:
	if not _open or _travel_busy:
		return
	if set_waypoint(point,label,upper):
		_map_view.center_on(point)


func set_waypoint(point: Vector2, label := "", upper_deck := false) -> bool:
	if not get_parent().valid_rochester_map_target(point):
		return false
	if upper_deck and point != LIGHT_PILOT:
		return false
	if point!=_waypoint or upper_deck!=_upper_deck:
		if get_parent().has_method("autopilot_waypoint_changed"):
			get_parent().autopilot_waypoint_changed()
	_waypoint = point
	_waypoint_name = label
	_upper_deck = upper_deck
	_travel_message = ""
	_recalculate_route()
	_update_waypoint_readout()
	return true


func clear_waypoint() -> void:
	if _waypoint!=Vector2.INF and get_parent().has_method("autopilot_waypoint_changed"):
		get_parent().autopilot_waypoint_changed()
	_waypoint = Vector2.INF
	_waypoint_name = ""
	_upper_deck = false
	_travel_message = ""
	_reset_gps()
	_update_waypoint_readout()


func attach_gps_banner() -> void:
	_gps_banner=PanelContainer.new()
	_gps_banner.name="RochesterNextTurn"
	_gps_banner.mouse_filter=Control.MOUSE_FILTER_IGNORE
	var box:=StyleBoxFlat.new()
	box.bg_color=Color(0.02,0.06,0.085,0.83)
	box.border_color=Color(0.20,0.62,0.78,0.9)
	box.set_border_width_all(1)
	box.set_corner_radius_all(6)
	box.content_margin_left=8.0
	box.content_margin_right=8.0
	box.content_margin_top=5.0
	box.content_margin_bottom=5.0
	_gps_banner.add_theme_stylebox_override("panel",box)
	_gps_text=Label.new()
	_gps_text.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_gps_text.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	_gps_text.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	_gps_text.max_lines_visible=2
	UITextStandard.attach(_gps_text,UITextStandard.Role.CAPTION)
	_gps_banner.add_child(_gps_text)
	_gps_banner.hide()
	add_child(_gps_banner)


func _update_gps_banner(distance_text:String) -> void:
	if not is_instance_valid(_gps_banner):
		return
	var show:=_minimap.visible and not _open and _route_status=="ok" and not _arrived
	_gps_banner.visible=show
	if not show:
		return
	var rect:=_minimap.get_global_rect()
	var bottom:=maxf(rect.end.y,_drive_hint.get_global_rect().end.y) if _drive_hint.visible else rect.end.y
	_gps_banner.position=Vector2(rect.position.x,bottom+8.0)
	_gps_banner.size=Vector2(rect.size.x,0.0)
	_gps_text.text="%s  ·  %s"%[_route_progress.cue(),distance_text]


func _reset_gps() -> void:
	_route_progress.assign({})
	_route_status=""
	_route_render_at=-INF
	_route_result_origin=Vector3.INF
	_off_route_since=-1
	_arrived=false
	_near_pin=false
	_route_route_m=0.0
	_sync_route_lines(PackedVector2Array())


func _recalculate_route() -> void:
	_reset_gps()
	if _waypoint==Vector2.INF or not get_parent().has_method("route_to_waypoint"):
		return
	var origin:=_position_3d
	if origin==Vector3.INF and MapContext.instance and is_instance_valid(MapContext.instance.player):
		origin=MapContext.instance.player.global_position
	if not origin.is_finite():
		return
	_route_result_origin=origin
	var result:Dictionary=get_parent().route_to_waypoint(origin,_waypoint,_upper_deck)
	_route_status=str(result.get("status","no_route"))
	if _route_status!="ok":
		return
	_route_progress.assign(result)
	_route_route_m=_route_progress.length_m
	var end:Vector2=result.get("end_snap",_waypoint)
	_near_pin=end.distance_to(_waypoint)>10.0
	_sync_route_lines(_route_progress.points)


func _update_gps_position(position:Vector3)->void:
	if _waypoint==Vector2.INF or _arrived:
		return
	if _route_status=="ok":
		var update:=_route_progress.sample(position)
		if update.off_route:
			var now:=Time.get_ticks_msec()
			if _off_route_since<0:
				_off_route_since=now
			if now-_off_route_since>=REROUTE_DELAY_MS and (position.distance_to(_route_result_origin)>8.0 \
					or absf(position.y-_route_result_origin.y)>RouteProgress.OFF_ROUTE_HEIGHT_M):
				_recalculate_route()
			return
		_off_route_since=-1
		_route_route_m=float(update.remaining)
		_arrived=bool(update.arrived)
		if _arrived:
			_route_route_m=0.0
			_sync_route_lines(PackedVector2Array())
		elif float(update.traveled)-_route_render_at>=ROUTE_REFRESH_METRES:
			_route_render_at=float(update.traveled)
			_sync_route_lines(_route_progress.remaining_points())
	elif _route_status!="" and position.distance_to(_route_result_origin)>ROUTE_RETRY_AFTER_M:
		_recalculate_route()


func _sync_route_lines(points:PackedVector2Array)->void:
	if _map_view.has_method("set_route"):
		_map_view.set_route(points)
	if _minimap.has_method("set_route"):
		_minimap.set_route(points)


func _update_waypoint_readout() -> void:
	var distance_text := ""
	if _waypoint!=Vector2.INF and _route_status=="ok" and not _arrived:
		var miles := _route_route_m/1609.344
		distance_text = "%.2f mi" % miles if miles < 0.95 else "%.1f mi" % miles
	_map_view.set_waypoint(_waypoint,distance_text)
	_minimap.set_waypoint(_waypoint,distance_text)
	_update_gps_banner(distance_text)
	_clear_waypoint_button.visible = _waypoint != Vector2.INF
	_clear_waypoint_button.disabled = _travel_busy
	_fast_travel_button.visible = get_parent().can_dev_fast_travel()
	_fast_travel_button.disabled = _waypoint == Vector2.INF or _travel_busy
	if not _travel_message.is_empty():
		_waypoint_readout.text = _travel_message
	elif _waypoint==Vector2.INF:
		_waypoint_readout.text = ""
	elif _arrived:
		_waypoint_readout.text="Nearest road to pin" if _near_pin else "Arrived"
	elif _route_status=="ok":
		var title:=_route_progress.cue() if _waypoint_name.is_empty() else _waypoint_name
		_waypoint_readout.text="%s  ·  %s"%[title,distance_text]
	elif _route_status=="off_network":
		_waypoint_readout.text=("%s  ·  "%_waypoint_name if not _waypoint_name.is_empty() else "")+"No nearby road"
	else:
		_waypoint_readout.text=("%s  ·  "%_waypoint_name if not _waypoint_name.is_empty() else "")+"No connected road route"
	if _open and _route_layout_text!=_waypoint_readout.text:
		_route_layout_text=_waypoint_readout.text
		_layout_map_chrome()


func _fast_travel() -> void:
	if _waypoint != Vector2.INF:
		_confirm_fast_travel({"point":_waypoint,"label":_waypoint_name,"upper":_upper_deck})


func _confirm_fast_travel(site: Dictionary) -> void:
	if not _open or _travel_busy or not get_parent().can_dev_fast_travel() \
			or _fast_travel_dialog.visible or not get_parent().valid_rochester_map_target(site.point):
		return
	_travel_candidate=site.duplicate()
	var place:=str(site.label)
	if place.is_empty():
		place="the selected waypoint"
	_fast_travel_dialog.setup("FAST TRAVEL","Travel on foot to %s? Any vehicle stays where it is."%place,
		"Travel","Cancel")
	_fast_travel_dialog.set_confirm_destructive(false)
	_fast_travel_dialog.popup()


func _travel_confirmed() -> void:
	if _travel_candidate.is_empty():
		return
	var target:=_travel_candidate
	_travel_candidate={}
	if not _open or _travel_busy or not get_parent().can_dev_fast_travel():
		return
	if not set_waypoint(target.point,target.label,target.upper):
		return
	_travel_busy = true
	_update_waypoint_readout()
	var problem: String = await get_parent().fast_travel_dev_on_foot(_waypoint,_upper_deck)
	_travel_busy = false
	if problem.is_empty():
		clear_waypoint()
	else:
		_travel_message = problem
		if not _open:
			open_map()
		_update_waypoint_readout()


func _layout_hud() -> void:
	var view := get_viewport().get_visible_rect()
	var width := clampf(view.size.x * 0.24, 178.0, 246.0)
	var safe_y := (_hud.vitals_bottom() if is_instance_valid(_hud) else 146.0) + 8.0
	_district_strip.position = Vector2(24, safe_y)
	_district_strip.size.x = width
	# Logical canvas dimensions (not physical window pixels) keep the right
	# inset fixed across display scales and on an aspect-ratio change.
	var available := view.size - Vector2.ONE * MINIMAP_EDGE * 2.0
	width = maxf(0.0, minf(width, minf(available.x, available.y / MINIMAP_ASPECT)))
	_minimap.size = Vector2(width, width * MINIMAP_ASPECT)
	_minimap.position = Vector2(view.end.x - MINIMAP_EDGE - width, view.position.y + MINIMAP_EDGE)
	_district_strip.visible = _hud_allowed and not _open
	_minimap.visible = _hud_allowed and not _open
	# Keep the drive prompt right-aligned under the minimap, letting a longer
	# localized name or a larger text scale extend left rather than clip.
	_drive_hint.size = Vector2(width, 0.0)
	_drive_hint.position = Vector2(view.end.x - MINIMAP_EDGE - _drive_hint.size.x,
		_minimap.position.y + _minimap.size.y + DRIVE_HINT_GAP)
	_drive_hint.visible = _hud_allowed and not _open


func is_map_open() -> bool:
	return _open


func set_camera_view(active:bool) -> void:
	visible=not active


func _open_cameras() -> void:
	var map:=get_parent()
	close_map()
	if not bool(map.call("open_rochester_cameras")):
		open_map()


func open_map() -> bool:
	if _open or get_tree().paused:
		return false
	_prior_mouse = Input.mouse_mode
	_prior_pause = get_tree().paused
	_open = true
	_overlay.show()
	_camera_button.disabled=not _camera_button.visible or not bool(get_parent().call("can_open_rochester_cameras"))
	_toggle_traffic()
	_minimap.hide()
	_drive_hint.hide()
	_district_strip.hide()
	_street.hide()
	_map_view.center_on_player()
	_update_waypoint_readout()
	_layout_map_chrome()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	return true


func close_map() -> void:
	if not _open:
		return
	_open = false
	var focused:=get_viewport().gui_get_focus_owner()
	if is_instance_valid(focused) and (_overlay.is_ancestor_of(focused) or _fast_travel_dialog.is_ancestor_of(focused)):
		focused.release_focus()
	_toggle_traffic()
	_close_playtest_menu(false)
	_fast_travel_dialog.hide()
	_travel_candidate.clear()
	_overlay.hide()
	_map_view.reset_gesture()
	_layout_hud()
	_street.visible = not _street.text.is_empty()
	get_tree().paused = _prior_pause
	Input.mouse_mode = _prior_mouse


func _input(event: InputEvent) -> void:
	if not _open:
		return
	if _travel_busy:
		get_viewport().set_input_as_handled()
		return
	if _fast_travel_dialog.visible:
		# The shared modal owns Escape and pointer focus. In particular,
		# do not pan or close the underlying map while deciding.
		if event.is_action_pressed("toggle_map"):
			get_viewport().set_input_as_handled()
		return
	if _playtest_menu.visible:
		if event.is_action_pressed("ui_cancel"):
			get_viewport().set_input_as_handled()
			_close_playtest_menu()
			return
		var outside_press: bool = (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) \
			or (event is InputEventScreenTouch and event.pressed)
		if outside_press and not _playtest_menu.get_global_rect().has_point(event.position) \
				and not _playtest_button.get_global_rect().has_point(event.position):
			_close_playtest_menu(false)
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("toggle_map") or event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close_map()
		return
	if event is InputEventMouseButton and event.pressed \
			and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		# Claim wheel here, before any GUI bubbling or the suspended drive camera.
		var rect := _map_view.get_global_rect()
		var anchor: Vector2 = event.position-rect.position if rect.has_point(event.position) else rect.size*0.5
		_map_view.wheel_zoom_at(-1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0,event.factor,anchor)
		get_viewport().set_input_as_handled()
