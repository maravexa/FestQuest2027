extends RefCounted
## Campaign edge arrows retain the core style without consuming poster height.
const SUBTITLE_COLOR:=Color(0.82,0.78,0.55)
const ARROW_WIDTH: float = 64.0
## Fallback arrow height, as a fraction of the season area, used only before the poster row has
## been laid out (first frame) or on a page that has no posters at all. Once the row has a real
## rect the arrows copy it exactly — see _refresh_page_arrows().
const ARROW_HEIGHT_RATIO: float = 0.55
## Height of the key-hint band under a paging arrow's glyph, and how far below the button's centre
## it starts. The arrow glyph is centred in a button as tall as a bounty poster, so anchoring the
## hint to the button's FOOT put it hundreds of pixels away from the thing it labels and left it
## hard to read; it sits just under the glyph instead. GLYPH_DROP clears the glyph's descender at
## ARROW_FONT_PX.
const ARROW_HINT_BAND: float = 22.0
const ARROW_HINT_GLYPH_DROP: float = 15.0
## Font size of the arrow glyph itself, so the hint's offset stays correct if this is retuned.
const ARROW_FONT_PX: int = 26
static func make(glyph: String, step: int, on_left: bool, key_hint: String, navigate:Callable) -> Button:
	var btn: Button = Button.new()
	btn.text = glyph
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(UITouch.min_target(ARROW_WIDTH), 0.0)
	# Anchored to one edge and vertically centred, so the arrows track any window size without
	# taking part in the column's layout at all.
	btn.anchor_left = 0.0 if on_left else 1.0
	btn.anchor_right = 0.0 if on_left else 1.0
	btn.anchor_top = 0.5
	btn.anchor_bottom = 0.5
	btn.grow_horizontal = Control.GROW_DIRECTION_END if on_left else Control.GROW_DIRECTION_BEGIN
	btn.grow_vertical = Control.GROW_DIRECTION_BOTH
	var w: float = UITouch.min_target(ARROW_WIDTH)
	btn.offset_left = 4.0 if on_left else -(w + 4.0)
	btn.offset_right = (w + 4.0) if on_left else -4.0
	btn.pressed.connect(func() -> void: navigate.call(step))
	style(btn)

	# The keyboard shortcut, on the control it triggers. It used to sit at the far ends of the
	# subtitle line — the same information, half a screen away from the button it described, and
	# printed twice per page. A child Label rather than a newline in btn.text so the hint can be
	# smaller and dimmer than the arrow, which one Button font size could not do.
	var hint:=Label.new()
	hint.text=key_hint
	UITextStandard.attach(hint,UITextStandard.Role.BODY,{"base_size":22,"keep_color":true})
	hint.add_theme_color_override("font_color",SUBTITLE_COLOR)
	hint.name = "InputHint"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# Anchored to the button's vertical CENTRE — where the glyph is — and dropped just below it,
	# rather than to the button's bottom edge, which on a poster-height button is far off the glyph.
	hint.anchor_left = 0.0
	hint.anchor_right = 1.0
	hint.anchor_top = 0.5
	hint.anchor_bottom = 0.5
	hint.offset_top = ARROW_HINT_GLYPH_DROP
	hint.offset_bottom = ARROW_HINT_GLYPH_DROP + ARROW_HINT_BAND
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(hint)
	return btn

static func style(btn: Button) -> void:
	var normal: StyleBoxFlat = StyleBoxFlat.new()
	normal.bg_color = Color(0.09, 0.09, 0.14, 0.72)
	normal.set_border_width_all(2)
	normal.border_color = SUBTITLE_COLOR.darkened(0.4)
	normal.set_corner_radius_all(6)
	var hover: StyleBoxFlat = normal.duplicate()
	hover.bg_color = Color(0.17, 0.17, 0.26, 0.92)
	hover.border_color = SUBTITLE_COLOR
	var pressed: StyleBoxFlat = normal.duplicate()
	pressed.bg_color = Color(0.05, 0.05, 0.08, 0.95)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("disabled", normal)
	btn.add_theme_font_size_override("font_size", UITouch.font_px(ARROW_FONT_PX))
	btn.add_theme_color_override("font_color", SUBTITLE_COLOR)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.15))


static func update_hints(arrows: Array, mode: String) -> void:
	for i in arrows.size():
		var arrow: Button = arrows[i]
		if not is_instance_valid(arrow):
			continue
		var hint: Label = arrow.get_node_or_null("InputHint")
		if hint == null:
			continue
		hint.text = (["L", "R"] if mode == "controller" else ["Q", "E"])[i]
		hint.visible = mode != "touch"
