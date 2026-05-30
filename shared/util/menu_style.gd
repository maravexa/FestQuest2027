## MenuStyle — shared button and label styling for all full-screen menus.
## All methods are static so this can be used without instantiation.
class_name MenuStyle


## Applies the standard dark-panel button style used across CyberGIRL, TCG Main, and Guild Select.
static func style_menu_button(button: Button, font_size: int = 22, min_width: int = 350, min_height: int = 50) -> void:
	button.add_theme_font_size_override("font_size", font_size)
	button.custom_minimum_size = Vector2(min_width, min_height)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER

	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.15, 0.15, 0.2, 0.9)
	normal.border_color = Color(0.4, 0.4, 0.5, 0.8)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(6)
	normal.content_margin_top = 8
	normal.content_margin_bottom = 8
	normal.content_margin_left = 20
	normal.content_margin_right = 20
	button.add_theme_stylebox_override("normal", normal)

	var hover := normal.duplicate()
	hover.bg_color = Color(0.2, 0.2, 0.28, 0.95)
	hover.border_color = Color(0.6, 0.6, 0.7, 0.9)
	button.add_theme_stylebox_override("hover", hover)

	var pressed := normal.duplicate()
	pressed.bg_color = Color(0.1, 0.1, 0.15, 1.0)
	button.add_theme_stylebox_override("pressed", pressed)

	button.add_theme_stylebox_override("focus", hover)

	button.add_theme_color_override("font_color", Color.WHITE)
	button.add_theme_color_override("font_hover_color", Color(1.0, 0.95, 0.8))
	button.add_theme_color_override("font_pressed_color", Color(0.7, 0.7, 0.8))


## Applies the standard menu-button style, then tints the button's background with the
## given color (used by the Campaign menu, where each rarity tier has its own cell color).
## Hover/pressed states are derived from the base color so the button still reacts to input.
static func style_menu_button_colored(button: Button, color: Color, font_size: int = 22, min_width: int = 350, min_height: int = 50) -> void:
	style_menu_button(button, font_size, min_width, min_height)

	var normal := (button.get_theme_stylebox("normal") as StyleBoxFlat).duplicate() as StyleBoxFlat
	normal.bg_color = color
	button.add_theme_stylebox_override("normal", normal)

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = color.lightened(0.15)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("focus", hover)

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = color.darkened(0.2)
	button.add_theme_stylebox_override("pressed", pressed)


## Applies a black background to a PanelContainer root.
static func apply_black_background(panel: PanelContainer) -> void:
	var bg_style := StyleBoxFlat.new()
	bg_style.bg_color = Color.BLACK
	panel.add_theme_stylebox_override("panel", bg_style)


## Styles a heading label (large, centered, with outline).
static func style_heading(label: Label, text: String, font_size: int = 36) -> void:
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_constant_override("outline_size", 3)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
