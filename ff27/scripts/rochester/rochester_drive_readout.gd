## Lightweight, noninteractive driving readout for Rochester only.
extends PanelContainer

var actual: Label
var limit_value: Label
var limit_caption: Label
var vehicle_name: Label
var _help: Label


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
	var sep := VSeparator.new()
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(sep)
	var signpost := VBoxContainer.new()
	signpost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	signpost.custom_minimum_size.x = 110
	signpost.alignment = BoxContainer.ALIGNMENT_CENTER
	signpost.add_theme_constant_override("separation",0)
	row.add_child(signpost)
	limit_caption = _label(signpost,"MAP LIMIT",UITextStandard.Role.SECTION)
	limit_value = _label(signpost,"Unknown",UITextStandard.Role.SUBTITLE)
	limit_value.name = "MapLimitMPH"
	_help = _label(stack,"WASD drive  ·  Space brake  ·  E exit",UITextStandard.Role.CAPTION)
	_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hide()


func set_developer_controls(active: bool, has_cockpit: bool = false) -> void:
	var help := "Dev: Space fly  ·  R/F altitude  ·  Shift boost" if active else "WASD drive  ·  Space brake  ·  E exit"
	if has_cockpit and KeybindManager.get_keycode(&"toggle_camera_mode") != 0:
		help += "  ·  %s view" % KeybindManager.get_key_label(&"toggle_camera_mode")
	_help.text = help


func update_speed(mph: int, vehicle: String, on_mapped_road: bool, posted_mph: int) -> void:
	actual.text = "%d MPH" % mph
	vehicle_name.text = vehicle
	limit_caption.text = "MAP LIMIT"
	if not on_mapped_road:
		limit_value.text = "Off road"
	elif posted_mph <= 0:
		limit_value.text = "Unknown"
	else:
		limit_value.text = "%d MPH" % posted_mph


func _label(parent: Control, value: String, role: UITextStandard.Role) -> Label:
	var label := Label.new()
	label.text = value
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	UITextStandard.attach(label,role)
	return label
