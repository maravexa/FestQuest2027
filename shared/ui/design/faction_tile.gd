extends Button
const T = preload("res://shared/ui/design/tokens.gd")
const Type = preload("res://shared/ui/design/typography.gd")
const Kit = preload("res://shared/ui/design/kit.gd")
var faction_id := -1
var title := ""
var title_label: Label
var orb: TextureRect
var text_scale := 1.0
var common_font := 32
var stacked := false
var catalogue_density := false
func configure(id: int, value: String, texture: Texture2D, accent: Color) -> void:
	faction_id = id; title = value; tooltip_text = value.replace("\n"," ")
	focus_mode = Control.FOCUS_ALL; toggle_mode = true; mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	add_theme_stylebox_override("normal",Kit.box(T.SURFACE.lerp(accent,0.12),accent.lightened(0.12)))
	add_theme_stylebox_override("hover",Kit.box(T.SURFACE.lerp(accent,0.24),T.TEXT,2))
	add_theme_stylebox_override("pressed",Kit.box(T.SURFACE.lerp(accent,0.30),T.TEXT,3))
	add_theme_stylebox_override("focus",Kit.box(Color(0,0,0,0),T.FOCUS,3))
	orb = Kit.icon_slot(texture,0); add_child(orb)
	title_label = Kit.label(title,"title"); title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE; add_child(title_label)
	resized.connect(arrange); custom_minimum_size.y = 128
func _short_catalogue() -> bool:
	var extent := get_viewport_rect().size
	return catalogue_density and extent.y<600 and extent.x>extent.y
func text_rect() -> Vector2:
	return Vector2(maxf(1,size.x - (84 if catalogue_density and size.x < 320 else 144)),80 if catalogue_density and size.x < 320 else 96)
func preferred_font() -> int:
	if _short_catalogue():return roundi(20*text_scale)
	return Type.tile_size(get_theme_font("font"),title,text_rect(),text_scale)
func arrange() -> void:
	if title_label == null: return
	var font := get_theme_font("font")
	if _short_catalogue():
		var fs := roundi(20*text_scale)
		var available := maxf(1,size.x-84)
		var lines := Type.lines(font,title,available,fs)
		var text_height := font.get_height(fs)*lines.size()+8
		custom_minimum_size.y=maxf(80,text_height+16)
		orb.position=Vector2(8,12);orb.size=Vector2(56,56)
		title_label.add_theme_font_size_override("font_size",fs)
		title_label.text="\n".join(lines)
		title_label.position=Vector2(76,8);title_label.size=Vector2(available,text_height)
		return
	var floor_size := roundi(20 * text_scale)
	stacked = not Type.fits(font,title,text_rect(),floor_size)
	var fs := common_font
	var available := size.x - 32 if stacked else text_rect().x
	var lines := Type.lines(font,title,available,fs)
	var text_height := maxf(font.get_height(fs)*lines.size()+8,48)
	var compact := catalogue_density and size.x < 320
	var height := 32 + 80 + 16 + text_height if stacked else maxf(104 if compact else 128,24+text_height if compact else 32+text_height)
	if not is_equal_approx(custom_minimum_size.y,height): custom_minimum_size.y = height
	title_label.add_theme_font_size_override("font_size",fs); title_label.text = "\n".join(lines)
	title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if stacked:
		orb.position = Vector2(16,16); orb.size = Vector2(80,80)
		title_label.position = Vector2(16,112); title_label.size = Vector2(available,text_height)
	elif compact:
		orb.position = Vector2(12,16); orb.size = Vector2(48,48)
		title_label.position = Vector2(72,12); title_label.size = Vector2(available,maxf(80,text_height))
	else:
		orb.position = Vector2(16,16); orb.size = Vector2(96,96)
		title_label.position = Vector2(128,16); title_label.size = Vector2(available,maxf(96,text_height))
