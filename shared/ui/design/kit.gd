extends RefCounted
const T = preload("res://shared/ui/design/tokens.gd")
static func box(fill: Color, border: Color, width := 1) -> StyleBoxFlat:
	var s := StyleBoxFlat.new(); s.bg_color = fill; s.border_color = border
	s.set_border_width_all(width); s.set_corner_radius_all(12); s.set_content_margin_all(16)
	return s
static func button(title: String, action: Callable, text_scale := 1.0) -> Button:
	var b := Button.new(); b.text = title; b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size.y = maxf(T.PRIMARY_HEIGHT, 32 + 24 * text_scale)
	b.add_theme_font_size_override("font_size", roundi(T.ACTION * text_scale))
	b.add_theme_color_override("font_color", T.TEXT); b.add_theme_color_override("font_hover_color", T.TEXT); b.add_theme_color_override("font_pressed_color", T.TEXT)
	b.add_theme_stylebox_override("normal", box(T.SURFACE,Color("4e607a")))
	b.add_theme_stylebox_override("hover", box(Color("2a3548"),T.ACCENT,2))
	b.add_theme_stylebox_override("pressed", box(Color("32445d"),T.ACCENT,2))
	b.add_theme_stylebox_override("focus", box(Color(0,0,0,0),T.FOCUS,3))
	b.add_theme_stylebox_override("disabled", box(Color("1b2029"),Color("454d5c")))
	b.add_theme_color_override("font_disabled_color",Color("909bad")); b.pressed.connect(action)
	return b
static func icon_button(glyph: String, description: String, action: Callable) -> Button:
	var b := button(glyph,action); b.tooltip_text = description; b.custom_minimum_size.x = T.PRIMARY_HEIGHT
	return b
static func label(value: String, role := "body", text_scale := 1.0) -> Label:
	var l := Label.new(); l.text = value; l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART; l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var points: int = {"body":16,"caption":14,"heading":24,"title":32}.get(role,16)
	l.add_theme_font_size_override("font_size",roundi(points * text_scale)); l.add_theme_color_override("font_color",T.MUTED if role == "caption" else T.TEXT)
	l.add_theme_constant_override("line_spacing",roundi(4 * text_scale)); return l
static func field(title: String, input: Control, text_scale := 1.0) -> VBoxContainer:
	var row := VBoxContainer.new(); row.add_theme_constant_override("separation",8)
	row.add_child(label(title,"body",text_scale)); input.custom_minimum_size.y = maxf(56,32 + 24 * text_scale)
	input.size_flags_horizontal = Control.SIZE_EXPAND_FILL; input.add_theme_font_size_override("font_size",roundi(18 * text_scale))
	input.add_theme_color_override("font_color",T.TEXT); input.add_theme_stylebox_override("normal",box(Color("151b27"),Color("63738b")))
	input.add_theme_stylebox_override("focus",box(Color("151b27"),T.FOCUS,3)); row.add_child(input); return row
static func tab(title: String, action: Callable, selected := false, text_scale := 1.0) -> Button:
	var b := button(title,action,text_scale); b.toggle_mode = true; b.button_pressed = selected
	b.add_theme_stylebox_override("pressed",box(Color("304968"),T.ACCENT,2)); return b
static func icon_slot(texture: Texture2D, side: float) -> TextureRect:
	var icon := TextureRect.new(); icon.texture = texture; icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED; icon.custom_minimum_size = Vector2.ONE * side; icon.mouse_filter = Control.MOUSE_FILTER_IGNORE; return icon
