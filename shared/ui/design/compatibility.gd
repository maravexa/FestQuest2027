extends RefCounted
## Geometry/type adapter: retain authored theme colors and callbacks.
const T = preload("res://shared/ui/design/tokens.gd")
const Kit = preload("res://shared/ui/design/kit.gd")
static func action(button: Button) -> void:
	button.custom_minimum_size.y = maxf(T.PRIMARY_HEIGHT,button.custom_minimum_size.y)
	button.focus_mode = Control.FOCUS_ALL
	button.add_theme_font_size_override("font_size",T.ACTION)
	button.add_theme_constant_override("h_separation",8)
	for state in ["normal","hover","pressed","disabled"]:
		var style := button.get_theme_stylebox(state).duplicate() as StyleBox
		style.set_content_margin_all(16)
		button.add_theme_stylebox_override(state,style)
	button.add_theme_stylebox_override("focus",Kit.box(Color.TRANSPARENT,T.FOCUS,3))
static func field(field_control: Control) -> void:
	field_control.custom_minimum_size.y = maxf(T.PRIMARY_HEIGHT,field_control.custom_minimum_size.y)
	var target: Control = field_control.get_line_edit() if field_control is SpinBox else field_control
	if field_control is ThemedDropdown: field_control.manage_font_size = false
	target.add_theme_font_size_override("font_size",T.ACTION)
	if field_control is ThemedDropdown: field_control.refresh_face_metrics()
	target.focus_mode = Control.FOCUS_ALL
static func body(label: Label, heading := false) -> void:
	label.add_theme_font_size_override("font_size",24 if heading else T.BODY)
	label.add_theme_constant_override("line_spacing",4)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
