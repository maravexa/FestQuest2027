## Rochester's navigation UI and one modal input owner. Does not affect legacy maps.
extends CanvasLayer

const View = preload("res://ff27/scripts/rochester/rochester_map_view.gd")
const LIGHT_PILOT := Vector2(5310.01, 1233.86)
const LIGHT_PILOT_NAME := "I-490 Light Pilot · Upper Deck"
const PARK_AVENUE_PILOT := Vector2(2150.62, 392.96)
const SOUTH_BROAD_PAINT_PILOT := Vector2(390.21, -246.9)
const SOUTH_BROAD_LABEL := "South & Broad"
const MINIMAP_EDGE := 24.0
const DRIVE_HINT_GAP := 8.0
const MINIMAP_ASPECT := 184.0 / 246.0
var _minimap: Control
var _drive_hint: Label
var _map_view: Control
var _overlay: ColorRect
var _street: Label
var _district_strip: ColorRect
var _district: Label
var _hud_allowed := true
var _hud: OverworldHUD
var _readout: Label
var _waypoint_readout: Label
var _clear_waypoint_button: Button
var _fast_travel_button: Button
var _waypoint := Vector2.INF
var _waypoint_name := ""
var _upper_deck := false
var _travel_busy := false
var _travel_message := ""
var _open: bool = false
var _prior_pause: bool
var _prior_mouse: Input.MouseMode


func prepare(roads: Dictionary, districts: Array, playtest_point: Vector2, drive_hint: Label) -> void:
	_drive_hint = drive_hint
	var cache := View.create_cache(roads)
	layer = 60
	process_mode = Node.PROCESS_MODE_ALWAYS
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
	var panel := MarginContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var pad := 32
	for side in ["left","right","top","bottom"]:
		panel.add_theme_constant_override("margin_"+side,pad)
	_overlay.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation",9)
	panel.add_child(box)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation",12)
	box.add_child(header)
	var title := Label.new()
	title.text = "ROCHESTER  /  WORLD MAP"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITextStandard.attach(title,UITextStandard.Role.HEADER,{"outlined":true})
	header.add_child(title)
	var center := Button.new()
	center.text = "Center on me"
	header.add_child(center)
	var close_button := Button.new()
	close_button.text = "Close  ·  Esc"
	close_button.pressed.connect(close_map)
	header.add_child(close_button)
	_map_view = View.new()
	_map_view.name = "RochesterCartography"
	_map_view.configure(cache,districts,false)
	_map_view.set_pilot(LIGHT_PILOT)
	_map_view.location_selected.connect(_choose_map_location)
	_map_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(_map_view)
	center.pressed.connect(_map_view.center_on_player)
	var actions := HFlowContainer.new()
	actions.name = "RochesterMapActions"
	actions.add_theme_constant_override("h_separation",8)
	box.add_child(actions)
	var pilot := Button.new()
	pilot.text = "I-490 Light Pilot"
	pilot.tooltip_text = "Mark the upper I-490 deck at the I-590/S-590 interchange."
	pilot.pressed.connect(_choose_light_pilot)
	actions.add_child(pilot)
	var downtown := Button.new()
	downtown.text = "West Main Playtest"
	downtown.tooltip_text = "Mark the default playtest block at West Main and Fitzhugh."
	downtown.pressed.connect(_choose_named_pilot.bind(playtest_point, "West Main Playtest"))
	actions.add_child(downtown)
	var park_ave := Button.new()
	park_ave.text = "Park Ave Playtest"
	park_ave.tooltip_text = "Mark the Park Avenue and Oxford Street building pilot."
	park_ave.pressed.connect(_choose_named_pilot.bind(PARK_AVENUE_PILOT, "Park Ave Playtest"))
	actions.add_child(park_ave)
	var south_broad := Button.new()
	south_broad.text = SOUTH_BROAD_LABEL
	south_broad.tooltip_text = "Mark the two-lane South Avenue approach to East Broad Street."
	UITextStandard.attach(south_broad,UITextStandard.Role.BODY)
	south_broad.pressed.connect(_choose_named_pilot.bind(SOUTH_BROAD_PAINT_PILOT, SOUTH_BROAD_LABEL))
	actions.add_child(south_broad)
	_clear_waypoint_button = Button.new()
	_clear_waypoint_button.text = "Clear Waypoint"
	_clear_waypoint_button.pressed.connect(clear_waypoint)
	actions.add_child(_clear_waypoint_button)
	_fast_travel_button = Button.new()
	_fast_travel_button.text = "Fast Travel (On Foot)"
	_fast_travel_button.tooltip_text = "Dev Build Mode only. Lands on foot and leaves any vehicle behind."
	_fast_travel_button.pressed.connect(_fast_travel)
	actions.add_child(_fast_travel_button)
	_waypoint_readout = Label.new()
	_waypoint_readout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_waypoint_readout.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITextStandard.attach(_waypoint_readout,UITextStandard.Role.BODY,{"outlined":true})
	box.add_child(_waypoint_readout)
	var footer := Label.new()
	footer.text = "Click to set a waypoint   ·   Drag to pan   ·   Scroll to zoom   ·   M / Esc to close"
	footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITextStandard.attach(footer,UITextStandard.Role.BODY,{"outlined":true})
	box.add_child(footer)
	_readout = Label.new()
	UITextStandard.attach(_readout,UITextStandard.Role.BODY,{"outlined":true})
	box.add_child(_readout)
	get_viewport().size_changed.connect(_layout_hud)
	_layout_hud()


func update_navigation(pos: Vector3, heading: Vector2, district: String, street: String, show_hud: bool = true) -> void:
	_hud_allowed = show_hud
	_layout_hud()
	_district.text = district
	var p := Vector2(pos.x,pos.z)
	_minimap.set_marker(p,heading)
	_map_view.set_marker(p,heading)
	_street.text = street
	_street.visible = not street.is_empty() and not _open
	_readout.text = district if street.is_empty() else "%s  ·  %s" % [district,street]
	_update_waypoint_readout()


func waypoint_position() -> Vector2:
	return _waypoint


func current_map_position() -> Vector2:
	return _map_view._marker


func _choose_map_location(point: Vector2) -> void:
	if not _open or _travel_busy:
		return
	if point.distance_to(LIGHT_PILOT) <= _map_view._meters_per_pixel*9.0:
		set_waypoint(LIGHT_PILOT,LIGHT_PILOT_NAME,true)
	else:
		set_waypoint(point)


func _choose_light_pilot() -> void:
	if not _open or _travel_busy:
		return
	set_waypoint(LIGHT_PILOT,LIGHT_PILOT_NAME,true)
	_map_view.center_on(LIGHT_PILOT)


func _choose_named_pilot(point: Vector2, label: String) -> void:
	if not _open or _travel_busy:
		return
	set_waypoint(point, label)
	_map_view.center_on(point)


func set_waypoint(point: Vector2, label := "", upper_deck := false) -> bool:
	if not get_parent().valid_rochester_map_target(point):
		return false
	if upper_deck and point != LIGHT_PILOT:
		return false
	_waypoint = point
	_waypoint_name = label
	_upper_deck = upper_deck
	_travel_message = ""
	_update_waypoint_readout()
	return true


func clear_waypoint() -> void:
	_waypoint = Vector2.INF
	_waypoint_name = ""
	_upper_deck = false
	_travel_message = ""
	_update_waypoint_readout()


func _update_waypoint_readout() -> void:
	var distance_text := ""
	if _waypoint != Vector2.INF:
		var miles := _waypoint.distance_to(current_map_position())/1609.344
		distance_text = "%.2f mi" % miles if miles < 0.95 else "%.1f mi" % miles
	_map_view.set_waypoint(_waypoint,distance_text)
	_minimap.set_waypoint(_waypoint,distance_text)
	_clear_waypoint_button.disabled = _waypoint == Vector2.INF or _travel_busy
	_fast_travel_button.visible = get_parent().can_dev_fast_travel()
	_fast_travel_button.disabled = _waypoint == Vector2.INF or _travel_busy
	if not _travel_message.is_empty():
		_waypoint_readout.text = _travel_message
	elif _waypoint == Vector2.INF:
		_waypoint_readout.text = "No waypoint"
	else:
		var title := "Waypoint" if _waypoint_name.is_empty() else _waypoint_name
		_waypoint_readout.text = "%s  ·  %s straight-line" % [title,distance_text]


func _fast_travel() -> void:
	if not _open or _travel_busy or _waypoint == Vector2.INF or not get_parent().can_dev_fast_travel():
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


func open_map() -> bool:
	if _open or get_tree().paused:
		return false
	_prior_mouse = Input.mouse_mode
	_prior_pause = get_tree().paused
	_open = true
	_overlay.show()
	_minimap.hide()
	_drive_hint.hide()
	_district_strip.hide()
	_street.hide()
	_map_view.center_on_player()
	_update_waypoint_readout()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	return true


func close_map() -> void:
	if not _open:
		return
	_open = false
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
	if event.is_action_pressed("toggle_map") or event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close_map()
		return
	if event is InputEventMouseButton and event.pressed \
			and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		# Claim wheel here, before any GUI bubbling or the suspended drive camera.
		var rect := _map_view.get_global_rect()
		var anchor: Vector2 = event.position-rect.position if rect.has_point(event.position) else rect.size*0.5
		_map_view.zoom_at(-1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0,anchor)
		get_viewport().set_input_as_handled()
