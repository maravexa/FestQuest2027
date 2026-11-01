class_name FilterChipLayout
extends RefCounted
## Shared construction and state chrome for compact, titled filter-chip groups.
##
## The component owns presentation only: consumers retain their filter IDs, callbacks and data.
## A section returns [title_button, chip_grid] so existing controllers can keep direct references.

const NEUTRAL_FILL_META: StringName = &"filter_neutral_fill"


static func create_section(parent: VBoxContainer, title_text: String, clear_action: Callable,
		columns: int = 4) -> Array:
	var section := VBoxContainer.new()
	section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	section.add_theme_constant_override("separation", 4)
	parent.add_child(section)

	var title := create_heading(title_text, 13, Color(0.7, 0.7, 0.7), clear_action)
	section.add_child(title)

	var grid := GridContainer.new()
	grid.columns = maxi(1, columns)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	section.add_child(grid)
	return [title, grid]


static func create_heading(text: String, font_size: int, font_color: Color,
		action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.flat = true
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", font_color)
	button.add_theme_color_override("font_hover_color", Color(0.95, 0.95, 0.98))
	button.custom_minimum_size = Vector2(60, UITouch.button_height(0))
	button.pressed.connect(action)
	return button


static func create_button(parent: Container, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text.to_upper()
	button.add_theme_font_size_override("font_size", UITouch.font_px(12))
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.clip_text = true
	button.custom_minimum_size = Vector2(0, UITouch.button_height(30))
	button.pressed.connect(action)

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.15, 0.15, 0.2, 0.9)
	style.border_color = Color(0.3, 0.3, 0.4, 0.6)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	button.add_theme_stylebox_override("normal", style)
	var hover: StyleBoxFlat = style.duplicate()
	hover.bg_color = Color(0.25, 0.25, 0.35, 0.95)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_color_override("font_color", Color.WHITE)
	parent.add_child(button)
	return button


static func set_active(button: Button, active: bool) -> void:
	if button == null:
		return
	if button.has_meta("shared_filter_choice"):
		preload("res://shared/ui/design/filter_choice.gd").apply(button,active,button.get_meta("shared_filter_choice"))
		return
	var base_style := button.get_theme_stylebox("normal") as StyleBoxFlat
	if base_style == null:
		return
	var style: StyleBoxFlat = base_style.duplicate()
	if button.has_meta(NEUTRAL_FILL_META):
		var neutral: Color = button.get_meta(NEUTRAL_FILL_META)
		style.bg_color = neutral.lightened(0.22) if active else neutral
	else:
		style.bg_color = style.border_color.lerp(Color.BLACK, 0.3 if active else 0.7)
	style.set_border_width_all(2 if active else 1)
	button.add_theme_stylebox_override("normal", style)


static func tint(button: Button, color: Color) -> void:
	if button == null:
		return
	var base := button.get_theme_stylebox("normal") as StyleBoxFlat
	if base != null:
		button.set_meta(NEUTRAL_FILL_META, base.bg_color)
	for state: String in ["normal", "hover"]:
		var state_box := button.get_theme_stylebox(state) as StyleBoxFlat
		if state_box == null:
			continue
		var style: StyleBoxFlat = state_box.duplicate()
		style.border_color = color
		button.add_theme_stylebox_override(state, style)
	button.add_theme_color_override("font_color", color)
