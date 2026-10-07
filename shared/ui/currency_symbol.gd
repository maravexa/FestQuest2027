extends Control
## Reusable mod currency symbol. Missing icon paths use the standard Doubloon coin.
## Hosts supply presentation metadata; this control has no mod or balance dependencies.
var _definition: Dictionary = {}
var _coin: Control
var _overlay: Label

func configure(definition: Dictionary) -> void:
	if _definition == definition and is_instance_valid(_coin):
		return
	_definition = definition.duplicate(true)
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var path := str(_definition.get("icon_path", ""))
	var texture := load(path) as Texture2D if not path.is_empty() and ResourceLoader.exists(path) else null
	if texture != null:
		var picture := TextureRect.new()
		picture.texture = texture
		picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_coin = picture
	else:
		_coin = MenuStyle.make_coin(1, Color.BLACK, 2.0)
	_coin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_coin)
	_coin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay = Label.new()
	_overlay.text = str(_definition.get("symbol_overlay", ""))
	_overlay.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_theme_color_override("font_color", Color.BLACK)
	add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tooltip_text = str(_definition.get("name", "Doubloons"))
	_resize_symbol()

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_resize_symbol()

func _resize_symbol() -> void:
	if is_instance_valid(_coin) and _coin is Panel:
		var diameter := minf(size.x, size.y)
		var style := _coin.get_theme_stylebox("panel") as StyleBoxFlat
		style.set_corner_radius_all(int(round(diameter / 2.0)))
		style.set_border_width_all(maxi(2, int(round(diameter / 13.0 * 2.0))))
	if is_instance_valid(_overlay):
		var diameter := minf(size.x, size.y)
		_overlay.add_theme_font_size_override("font_size", maxi(1, int(diameter * 0.8)))
		# Lowercase glyphs carry more empty ascent than descent. Optical centering
		# needs a small upward shift even though the Label's box is mathematically centred.
		var lift := roundf(diameter * 0.08)
		_overlay.offset_top = -lift
		_overlay.offset_bottom = -lift
