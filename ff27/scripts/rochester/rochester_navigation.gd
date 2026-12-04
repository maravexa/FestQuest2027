## Rochester's navigation UI and one modal input owner. Does not affect legacy maps.
extends CanvasLayer

const View = preload("res://ff27/scripts/rochester/rochester_map_view.gd")
var _minimap: Control
var _map_view: Control
var _overlay: ColorRect
var _street: Label
var _district_strip: ColorRect
var _district: Label
var _left_allowed := true
var _hud: OverworldHUD
var _readout: Label
var _open: bool = false
var _prior_pause: bool
var _prior_mouse: Input.MouseMode


func prepare(roads: Dictionary, districts: Array) -> void:
	var cache := View.create_cache(roads)
	layer = 60
	process_mode = Node.PROCESS_MODE_ALWAYS
	_minimap = View.new()
	_minimap.name = "RochesterMinimap"
	_minimap.configure(cache,districts,true)
	_minimap.position = Vector2(24,187)
	_minimap.size = Vector2(246,184)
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
	_map_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(_map_view)
	center.pressed.connect(_map_view.center_on_player)
	var footer := Label.new()
	footer.text = "Drag to pan   ·   Scroll to zoom   ·   Cyan: districts   ·   Orange: interstate   ·   M / Esc to close"
	footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITextStandard.attach(footer,UITextStandard.Role.BODY,{"outlined":true})
	box.add_child(footer)
	_readout = Label.new()
	UITextStandard.attach(_readout,UITextStandard.Role.BODY,{"outlined":true})
	box.add_child(_readout)


func update_navigation(pos: Vector3, heading: Vector2, district: String, street: String, show_left: bool = true) -> void:
	_left_allowed = show_left
	_layout_left_hud()
	_district.text = district
	var p := Vector2(pos.x,pos.z)
	_minimap.set_marker(p,heading)
	_map_view.set_marker(p,heading)
	_street.text = street
	_street.visible = not street.is_empty() and not _open
	_readout.text = district if street.is_empty() else "%s  ·  %s" % [district,street]


func _layout_left_hud() -> void:
	var safe_y := (_hud.vitals_bottom() if is_instance_valid(_hud) else 146.0) + 8.0
	var viewport_size := get_viewport().get_visible_rect().size
	var width := minf(246.0, maxf(178.0,viewport_size.x*0.24))
	_district_strip.position = Vector2(24,safe_y)
	_district_strip.size.x = width
	_minimap.position = Vector2(24,_district_strip.get_rect().end.y+6.0)
	_minimap.size = Vector2(width,width*184.0/246.0)
	_district_strip.visible = _left_allowed and not _open
	_minimap.visible = _left_allowed and not _open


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
	_district_strip.hide()
	_street.hide()
	_map_view.center_on_player()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	return true


func close_map() -> void:
	if not _open:
		return
	_open = false
	_overlay.hide()
	_map_view._dragging = false
	_layout_left_hud()
	_street.visible = not _street.text.is_empty()
	get_tree().paused = _prior_pause
	Input.mouse_mode = _prior_mouse


func _input(event: InputEvent) -> void:
	if not _open:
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
