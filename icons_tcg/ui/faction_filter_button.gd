## Shared faction-filter appearance for card and deck catalogues.
extends RefCounted

static func create(guild: int) -> Button:
	var fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	var alt: Color = Constants.GUILD_ALT_COLORS.get(guild, Color.WHITE)
	var button := Button.new()
	button.text = str(Constants.GUILD_DISPLAY_NAMES.get(guild, "Unknown")).to_upper()
	button.tooltip_text = button.text
	button.add_theme_font_size_override("font_size", UITouch.font_px(12))
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.clip_text = true
	button.custom_minimum_size.y = UITouch.button_height(30)
	button.set_meta("fill_color", fill)
	button.set_meta("alt_color", alt)
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = alt
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 4
	style.content_margin_right = 4
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	button.add_theme_stylebox_override("normal", style)
	var hover: StyleBoxFlat = style.duplicate()
	hover.bg_color = fill.lerp(Color.WHITE, 0.15)
	button.add_theme_stylebox_override("hover", hover)
	# Faction accent colors are not guaranteed to contrast with their own fills.
	# Keep faction identity in the fill/border, and choose readable text independently.
	var luminance: float = fill.srgb_to_linear().get_luminance()
	var ink: Color = Color.WHITE if 1.05 / (luminance + 0.05) >= (luminance + 0.05) / 0.05 else Color.BLACK
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, ink)
	return button
