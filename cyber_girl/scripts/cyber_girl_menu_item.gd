## CyberGirlMenuItem — reusable styled menu item for the CyberGIRL triptych panels.
## Builds its own UI in _ready(). Use exported properties to configure before adding to tree,
## or set them after adding (setters update live labels/styles).
class_name CyberGirlMenuItem
extends PanelContainer

## Theme context for this screen's text roles. CyberGIRL paints its own cyan palette through
## CyberDeckThemeMgr, so roles are attached with `keep_color`: the role supplies size + outline,
## the palette keeps supplying colour.
const CG_TEXT_CONTEXT: StringName = &"cybergirl"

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
		if _icon_rect and is_inside_tree():
			_apply_icon_bg()

@export var disabled: bool = false:
	set(v):
		disabled = v
		if is_inside_tree():
			_apply_disabled_state()

@export var is_danger: bool = false:
	set(v):
		is_danger = v
		if is_inside_tree():
			_apply_theme()

var _title_label: Label
var _subtitle_label: Label
var _icon_label: Label
var _icon_rect: PanelContainer
var _icon_style: StyleBoxFlat
var _normal_style: StyleBoxFlat
var _hover_style: StyleBoxFlat


func _ready() -> void:
	_build_ui()
	_apply_disabled_state()
	CyberDeckThemeMgr.theme_changed.connect(_apply_theme)
	_apply_theme()
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	gui_input.connect(_on_gui_input)


func _build_ui() -> void:
	_normal_style = StyleBoxFlat.new()
	_normal_style.set_border_width_all(1)
	_normal_style.set_corner_radius_all(18)
	_normal_style.content_margin_top = 36
	_normal_style.content_margin_bottom = 36
	_normal_style.content_margin_left = 48
	_normal_style.content_margin_right = 48
	add_theme_stylebox_override("panel", _normal_style)

	_hover_style = _normal_style.duplicate()

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 30)
	add_child(hbox)

	_icon_rect = PanelContainer.new()
	_icon_rect.custom_minimum_size = Vector2(108, 108)
	hbox.add_child(_icon_rect)

	_icon_style = StyleBoxFlat.new()
	_icon_style.set_border_width_all(1)
	_icon_style.set_corner_radius_all(16)
	_icon_style.content_margin_top = 12
	_icon_style.content_margin_bottom = 12
	_icon_style.content_margin_left = 12
	_icon_style.content_margin_right = 12
	_icon_rect.add_theme_stylebox_override("panel", _icon_style)

	_icon_label = Label.new()
	_icon_label.text = icon_text
	_icon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_icon_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_icon_label.size_flags_horizontal = SIZE_EXPAND_FILL
	_icon_label.size_flags_vertical = SIZE_EXPAND_FILL
	UITextStandard.attach(_icon_label, UITextStandard.Role.DISPLAY, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_icon_rect.add_child(_icon_label)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 8)
	hbox.add_child(vbox)

	_title_label = Label.new()
	_title_label.text = title_text
	UITextStandard.attach(_title_label, UITextStandard.Role.DISPLAY, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	vbox.add_child(_title_label)

	_subtitle_label = Label.new()
	_subtitle_label.text = subtitle_text
	UITextStandard.attach(_subtitle_label, UITextStandard.Role.TITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	vbox.add_child(_subtitle_label)


func _apply_icon_bg() -> void:
	if not _icon_style:
		return
	_icon_style.bg_color = CyberDeckThemeMgr.get_color(&"bg_cell")
	_icon_style.border_color = CyberDeckThemeMgr.get_color(&"border_normal")


func _apply_theme() -> void:
	if not _normal_style or not _hover_style:
		return

	_normal_style.bg_color = CyberDeckThemeMgr.get_color(&"bg_cell")
	_normal_style.border_color = CyberDeckThemeMgr.get_color(&"border_normal")
	_hover_style.bg_color = CyberDeckThemeMgr.get_color(&"bg_hover")
	_hover_style.border_color = CyberDeckThemeMgr.get_color(&"border_normal")

	_apply_icon_bg()

	var title_color: Color
	var subtitle_color: Color
	var icon_col: Color

	if is_danger:
		title_color = CyberDeckThemeMgr.get_color(&"danger")
		subtitle_color = CyberDeckThemeMgr.get_color(&"danger_dim")
		icon_col = CyberDeckThemeMgr.get_color(&"danger")
	else:
		title_color = CyberDeckThemeMgr.get_color(&"primary")
		subtitle_color = CyberDeckThemeMgr.get_color(&"dim")
		icon_col = CyberDeckThemeMgr.get_color(&"primary")

	if _title_label:
		_title_label.add_theme_color_override("font_color", title_color)
		var heading_font := CyberDeckThemeMgr.get_font(&"heading")
		if heading_font:
			_title_label.add_theme_font_override("font", heading_font)
		else:
			_title_label.remove_theme_font_override("font")

	if _subtitle_label:
		_subtitle_label.add_theme_color_override("font_color", subtitle_color)
		var body_font := CyberDeckThemeMgr.get_font(&"body")
		if body_font:
			_subtitle_label.add_theme_font_override("font", body_font)
		else:
			_subtitle_label.remove_theme_font_override("font")

	if _icon_label:
		_icon_label.add_theme_color_override("font_color", icon_col)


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
