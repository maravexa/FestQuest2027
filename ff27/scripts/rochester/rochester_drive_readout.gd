## Lightweight, noninteractive movement readout for Rochester only.
extends PanelContainer

var actual: Label
var limit_value: Label
var limit_caption: Label
var vehicle_name: Label
var _help: Label
var _cruise: Label
var _autopilot: Label
var _radio: Label
var _divider: VSeparator
var _signpost: VBoxContainer
var _foot_mode := false


func _ready() -> void:
	name = "RochesterDriveReadout"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	offset_left = -396
	offset_right = -24
	# Allow the contents to grow up without the help row pushing past the
	# bottom of the viewport at larger text scales.
	offset_top = -24
	offset_bottom = -24
	var card := StyleBoxFlat.new()
	card.bg_color = Color(0.025,0.058,0.078,0.93)
	card.border_color = Color(0.34,0.70,0.75,0.68)
	card.set_border_width_all(1)
	card.set_corner_radius_all(7)
	card.content_margin_left = 14
	card.content_margin_right = 14
	card.content_margin_top = 8
	card.content_margin_bottom = 9
	add_theme_stylebox_override("panel",card)

	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_theme_constant_override("separation",1)
	add_child(stack)
	vehicle_name = _label(stack,"",UITextStandard.Role.HEADER)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation",15)
	stack.add_child(row)
	actual = _label(row,"0 MPH",UITextStandard.Role.DISPLAY)
	actual.name = "ActualMPH"
	actual.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_divider = VSeparator.new()
	_divider.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_divider)
	_signpost = VBoxContainer.new()
	_signpost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_signpost.custom_minimum_size.x = 110
	_signpost.alignment = BoxContainer.ALIGNMENT_CENTER
	_signpost.add_theme_constant_override("separation",0)
	row.add_child(_signpost)
	limit_caption = _label(_signpost,"MAP LIMIT",UITextStandard.Role.SECTION)
	limit_value = _label(_signpost,"Unknown",UITextStandard.Role.SUBTITLE)
	limit_value.name = "MapLimitMPH"
	_cruise = _label(stack,"",UITextStandard.Role.CAPTION)
	_cruise.name = "CruiseSpeedCap"
	_cruise.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_cruise.hide()
	_autopilot=_label(stack,"",UITextStandard.Role.CAPTION)
	_autopilot.name="AutopilotStatus"
	_autopilot.hide()
	_radio = _label(stack, "", UITextStandard.Role.CAPTION)
	_radio.name = "VehicleRadioStation"
	_radio.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_radio.hide()
	_help = _label(stack,"WASD drive  ·  Space brake  ·  E exit",UITextStandard.Role.CAPTION)
	_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hide()


func set_developer_controls(active: bool, has_cockpit: bool = false) -> void:
	var help := "Dev: Space fly  ·  R/F altitude  ·  Shift boost" if active else "WASD drive  ·  Space brake  ·  E exit"
	if has_cockpit and KeybindManager.get_keycode(&"toggle_camera_mode") != 0:
		help += "  ·  %s view" % KeybindManager.get_key_label(&"toggle_camera_mode")
	if KeybindManager.get_keycode(&"rochester_cruise_cap") != 0:
		help += "  ·  %s cap" % KeybindManager.get_key_label(&"rochester_cruise_cap")
	if KeybindManager.get_keycode(&"rochester_autopilot") != 0:
		help += "  ·  %s autopilot" % KeybindManager.get_key_label(&"rochester_autopilot")
	_help.text = help


func update_radio(status: String) -> void:
	var key := KeybindManager.get_key_label(&"rochester_vehicle_radio") if KeybindManager.get_keycode(&"rochester_vehicle_radio") != 0 else ""
	_radio.text = ("%s  ·  " % key if not key.is_empty() else "") + status
	_radio.visible = not _foot_mode


func update_autopilot(status: Dictionary) -> void:
	var label_text:=str(status.get("text",""))
	_autopilot.text=label_text
	_autopilot.visible=not _foot_mode and not label_text.is_empty()
	_autopilot.add_theme_color_override("font_color",Color("#75f5ef") if status.get("active",false) else Color("#efc87b"))


func update_cruise(status: Dictionary) -> void:
	var state := str(status.get("state","off"))
	_cruise.visible = not _foot_mode and state!="off"
	if not _cruise.visible:
		return
	match state:
		"active":
			_cruise.text = "Cruise cap: %d MPH" % int(status.get("mph",0))
			_cruise.add_theme_color_override("font_color",Color(0.50,0.94,1.0))
		"airborne":
			_cruise.text = "Cruise suspended: airborne"
			_cruise.add_theme_color_override("font_color",Color(0.98,0.83,0.50))
		_:
			_cruise.text = "Cruise waiting: no road limit"
			_cruise.add_theme_color_override("font_color",Color(0.98,0.83,0.50))


func update_on_foot(metres_per_second: float, mode: String = "On Foot") -> void:
	_set_foot_mode(true)
	actual.text = "%.1f MPH" % (maxf(metres_per_second,0.0)*3600.0/1609.344)
	vehicle_name.text = mode


func _set_foot_mode(enabled: bool) -> void:
	if _foot_mode == enabled:
		return
	_foot_mode = enabled
	_divider.visible = not enabled
	_signpost.visible = not enabled
	_help.visible = not enabled
	if enabled:
		_cruise.hide()
		_autopilot.hide()
		_radio.hide()
	offset_left = -244 if enabled else -396
	# Re-apply the desired width after hiding a previous container's contents.
	# Their cached minimum size otherwise keeps the old driver's width.
	call_deferred("_reset_movement_card_width",enabled)


func _reset_movement_card_width(foot_mode: bool) -> void:
	if _foot_mode == foot_mode:
		offset_left = -244 if foot_mode else -396


func update_speed(mph: int, vehicle: String, on_mapped_road: bool, limit_mph: int, source: String = "posted") -> void:
	_set_foot_mode(false)
	actual.text = "%d MPH" % mph
	vehicle_name.text = vehicle
	limit_caption.text = str({"default":"DEFAULT LIMIT","override":"CUSTOM LIMIT"}.get(source,"MAP LIMIT"))
	if not on_mapped_road:
		limit_value.text = "Off road"
	elif limit_mph <= 0:
		limit_value.text = "Unknown"
	else:
		limit_value.text = "%d MPH" % limit_mph


func _label(parent: Control, value: String, role: UITextStandard.Role) -> Label:
	var label := Label.new()
	label.text = value
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	UITextStandard.attach(label,role)
	return label
