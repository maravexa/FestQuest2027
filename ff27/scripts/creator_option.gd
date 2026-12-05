extends PanelContainer
## One cosmetic option: its label and live value share a line above its step controls.

const HIERARCHY := preload("res://shared/ui/design/editor_hierarchy.gd")
const ACCENT := Color("#72DCC8")
const CONTEXT := &"main_title"

var value: Label
var summary := HBoxContainer.new()
var strip := HBoxContainer.new()
var _normal := StyleBoxFlat.new()
var _focused: StyleBoxFlat


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_normal.bg_color = Color("#121B27")
	_normal.border_color = Color("#3D4C5B")
	_normal.set_border_width_all(1)
	_normal.set_content_margin_all(3)
	_normal.set_corner_radius_all(4)
	_focused = _normal.duplicate()
	_focused.border_color = PanelButtonFocus.RING_COLOR
	_focused.set_border_width_all(2)
	add_theme_stylebox_override("panel", _normal)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 3)
	add_child(stack)
	var inset := MarginContainer.new()
	inset.add_theme_constant_override("margin_left", 8)
	inset.add_theme_constant_override("margin_right", 6)
	stack.add_child(inset)
	inset.add_child(summary)
	summary.custom_minimum_size.y = 32
	strip.add_theme_constant_override("separation", 1)
	stack.add_child(strip)


func configure(label: String) -> void:
	var field := UITextStandard.make_label(UITextStandard.Role.BODY, label,
		{"context": CONTEXT, "base_size": 17, "color": HIERARCHY.FIELD_LABEL})
	summary.add_child(field)
	value = UITextStandard.make_label(UITextStandard.Role.BODY, "",
		{"context": CONTEXT, "base_size": 19, "color": HIERARCHY.VALUE})
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	summary.add_child(value)


func add_step(symbol: String, description: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = symbol
	button.tooltip_text = description
	button.accessibility_name = description
	button.custom_minimum_size = Vector2(UITouch.min_target(40), UITouch.button_height(40))
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for state in ["normal", "hover", "pressed"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color("#263646") if state == "normal" else Color("#375468")
		button.add_theme_stylebox_override(state, style)
	UITextStandard.attach(button, UITextStandard.Role.HEADER,
		{"context": CONTEXT, "base_size": 18, "color": ACCENT})
	button.pressed.connect(callback)
	strip.add_child(button)
	track_focus(button)
	return button


func track_focus(button: Button) -> void:
	button.focus_entered.connect(func() -> void: add_theme_stylebox_override("panel", _focused))
	button.focus_exited.connect(func() -> void: add_theme_stylebox_override("panel", _normal))
