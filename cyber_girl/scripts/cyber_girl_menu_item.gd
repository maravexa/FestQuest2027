## CyberGirlMenuItem — reusable styled menu item for the CyberGIRL triptych panels.
## Builds its own UI in _ready(). Use exported properties to configure before adding to tree,
## or set them after adding (setters update live labels/styles).
class_name CyberGirlMenuItem
extends PanelContainer

signal pressed

@export var title_text: String = "":
	set(v):
		title_text = v
		if _title_label:
			_title_label.text = v

@export var subtitle_text: String = "":
	set(v):
		subtitle_text = v
		if _subtitle_label:
			_subtitle_label.text = v

@export var icon_text: String = "":
	set(v):
		icon_text = v
		if _icon_label:
			_icon_label.text = v

@export var icon_color: Color = Color.WHITE:
	set(v):
		icon_color = v
		if _icon_label:
			_icon_label.add_theme_color_override("font_color", v)

@export var icon_bg_color: Color = Color(0.2, 0.2, 0.2):
	set(v):
		icon_bg_color = v
		if _icon_rect:
			_apply_icon_bg(v)

@export var disabled: bool = false:
	set(v):
		disabled = v
		if is_inside_tree():
			_apply_disabled_state()

var _title_label: Label
var _subtitle_label: Label
var _icon_label: Label
var _icon_rect: PanelContainer
var _normal_style: StyleBoxFlat
var _hover_style: StyleBoxFlat


func _ready() -> void:
	_build_ui()
	_apply_disabled_state()
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	gui_input.connect(_on_gui_input)


func _build_ui() -> void:
	_normal_style = StyleBoxFlat.new()
	_normal_style.bg_color = Color(0.12, 0.12, 0.18, 0.85)
	_normal_style.border_color = Color(0.3, 0.3, 0.4, 0.6)
	_normal_style.set_border_width_all(1)
	_normal_style.set_corner_radius_all(18)
	_normal_style.content_margin_top = 36
	_normal_style.content_margin_bottom = 36
	_normal_style.content_margin_left = 48
	_normal_style.content_margin_right = 48
	add_theme_stylebox_override("panel", _normal_style)

	_hover_style = _normal_style.duplicate()
	_hover_style.bg_color = Color(0.18, 0.18, 0.26, 0.95)
	_hover_style.border_color = Color(0.5, 0.5, 0.65, 0.9)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 30)
	add_child(hbox)

	_icon_rect = PanelContainer.new()
	_icon_rect.custom_minimum_size = Vector2(108, 108)
	_apply_icon_bg(icon_bg_color)
	hbox.add_child(_icon_rect)

	_icon_label = Label.new()
	_icon_label.text = icon_text
	_icon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_icon_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_icon_label.size_flags_horizontal = SIZE_EXPAND_FILL
	_icon_label.size_flags_vertical = SIZE_EXPAND_FILL
	_icon_label.add_theme_font_size_override("font_size", 48)
	_icon_label.add_theme_color_override("font_color", icon_color)
	_icon_rect.add_child(_icon_label)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 8)
	hbox.add_child(vbox)

	_title_label = Label.new()
	_title_label.text = title_text
	_title_label.add_theme_font_size_override("font_size", 42)
	_title_label.add_theme_color_override("font_color", Color.WHITE)
	vbox.add_child(_title_label)

	_subtitle_label = Label.new()
	_subtitle_label.text = subtitle_text
	_subtitle_label.add_theme_font_size_override("font_size", 28)
	_subtitle_label.add_theme_color_override("font_color", Color(0.65, 0.65, 0.65, 0.9))
	vbox.add_child(_subtitle_label)


func _apply_icon_bg(color: Color) -> void:
	if not _icon_rect:
		return
	var icon_style := StyleBoxFlat.new()
	icon_style.bg_color = color
	icon_style.set_corner_radius_all(16)
	icon_style.content_margin_top = 12
	icon_style.content_margin_bottom = 12
	icon_style.content_margin_left = 12
	icon_style.content_margin_right = 12
	_icon_rect.add_theme_stylebox_override("panel", icon_style)


func _apply_disabled_state() -> void:
	if disabled:
		modulate.a = 0.4
		mouse_filter = MOUSE_FILTER_IGNORE
	else:
		modulate.a = 1.0
		mouse_filter = MOUSE_FILTER_STOP


func _on_mouse_entered() -> void:
	if disabled:
		return
	add_theme_stylebox_override("panel", _hover_style)


func _on_mouse_exited() -> void:
	add_theme_stylebox_override("panel", _normal_style)


func _on_gui_input(event: InputEvent) -> void:
	if disabled:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		pressed.emit()
		accept_event()
