extends ImagePickerGrid
## Shared virtual picker and shared Artwork subscriptions; Arena only owns cell presentation.
var entries: Array[AssetEntry] = []
var preferred_cell_width := 280.0
var art_height := 230.0
var fixed_tile_height := 0.0
var max_tile_height := 0.0
var stretch_single := false
var fit_columns := 0
var _layout_key := ""

func _init() -> void:
	_show_upload = false

func set_choices(values: Array) -> void:
	entries.assign(values)
	if not entries.any(func(e: AssetEntry) -> bool: return e.path == _selected_path):
		_selected_path = entries[0].path if not entries.is_empty() else ""
	_layout_key = ""
	if is_inside_tree(): _fill_grid()

func selected_id() -> StringName:
	return StringName(_selected_path)

func focus_selected() -> void:
	if _grid == null: return
	_grid._focus_path = _selected_path
	for cell: Dictionary in _cells:
		if cell.path == _selected_path: cell.button.grab_focus(); return

func _row_entries() -> Array[AssetEntry]:
	return entries

func _empty_text() -> String:
	return "No owned operatives. Open Squad Roster to choose one."

func _build_header() -> void:
	pass

func _apply_special_thumbnail(entry: AssetEntry, button: Button) -> bool:
	# The base picker cancels artwork_token on recycling; retain its async service,
	# but put the result in a cover-cropped art surface, not Button's tiny icon slot.
	var token := int(button.get_meta("asset_token"))
	var target: WeakRef = weakref(button)
	_artwork = Artwork.shared()
	var receive := func(texture: Texture2D) -> void:
		var live := target.get_ref() as Button
		if live != null and not live.is_queued_for_deletion() and int(live.get_meta("asset_token", -1)) == token:
			live.get_node("Artwork").texture = texture
	var subscription: int = _artwork.subscribe(_artwork_reference(entry), self, receive)
	button.set_meta("artwork_token", subscription)
	button.set_meta("model_token", subscription)
	return true

func _bind_cell(entry: AssetEntry, button: Button) -> void:
	MenuStyle.style_menu_button(button, 28, 0, 0)
	button.custom_minimum_size = thumb_size
	var selected := button.get_theme_stylebox("pressed").duplicate() as StyleBoxFlat
	selected.border_color = MenuStyle.ACTIVE_TAB_GOLD
	selected.set_border_width_all(4)
	button.add_theme_stylebox_override("pressed", selected)
	button.add_theme_stylebox_override("hover_pressed", selected)
	button.toggle_mode = true
	button.text = ""
	var art := button.get_node_or_null("Artwork") as TextureRect
	if art == null:
		art = TextureRect.new()
		art.name = "Artwork"
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		button.add_child(art)
		var shade := Panel.new()
		shade.name = "NameShade"
		shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var box := StyleBoxFlat.new()
		box.bg_color = Color(0.015, 0.02, 0.025, 0.94)
		shade.add_theme_stylebox_override("panel", box)
		button.add_child(shade)
		var label := Label.new()
		label.name = "ChoiceName"
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		button.add_child(label)
		UITextStandard.attach(label, UITextStandard.Role.BODY, {"context": &"arena_menu", "base_size": 28})
	art.texture = null
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.offset_left = 4
	art.offset_top = 4
	art.offset_right = -4
	art.offset_bottom = -4
	var label: Label = button.get_node("ChoiceName")
	label.text = entry.name
	var points := label.get_theme_font_size("font_size")
	var font := label.get_theme_font("font")
	var label_height := maxf(points * 2 + 20, font.get_multiline_string_size(entry.name, HORIZONTAL_ALIGNMENT_CENTER, thumb_size.x - 32, points).y + 20)
	if max_tile_height > 0.0:
		label_height = minf(label_height, thumb_size.y - 8)
		var line_height := font.get_height(points) + label.get_theme_constant("line_spacing")
		label.max_lines_visible = maxi(1, floori(label_height / line_height))
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	for control: Control in [button.get_node("NameShade"), label]:
		control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		control.anchor_top = 1
		control.offset_top = -label_height - 4
		control.offset_left = 4 if control != label else 16
		control.offset_right = -4 if control != label else -16
		control.offset_bottom = -4
	button.tooltip_text = entry.name
	super._bind_cell(entry, button)

func _release_cell(button: Button) -> void:
	var art := button.get_node_or_null("Artwork") as TextureRect
	if art != null: art.texture = null
	super._release_cell(button)

func _highlight() -> void:
	super._highlight()
	for cell: Dictionary in _cells:
		cell.button.modulate = Color.WHITE
		cell.button.set_pressed_no_signal(cell.path == _selected_path)
		var label: Label = cell.button.get_node("ChoiceName")
		label.modulate = MenuStyle.ACTIVE_TAB_GOLD if cell.path == _selected_path else Color.WHITE

func _process(delta: float) -> void:
	super._process(delta)
	if _grid == null: return
	var points := UITextStandard.size_for(UITextStandard.Role.BODY, self, 1.0, 28)
	# Match live role overrides too; geometry follows the same metrics as the labels.
	var theme_style := UIThemeMgr.get_text_style(&"arena_menu", &"text_body")
	if theme_style != null and theme_style.font_size > 0: points = theme_style.font_size
	var width := minf(maxf(preferred_cell_width, points * 9), maxf(size.x, 1))
	if stretch_single: width = maxf(size.x, 1)
	elif fit_columns > 0: width = maxf(1.0, floorf((size.x - 16 * (fit_columns - 1)) / fit_columns))
	var key := "%s:%s:%s" % [width, points, entries.size()]
	if key == _layout_key: return
	_layout_key = key
	var height := float(points * 2 + 20)
	for entry: AssetEntry in entries:
		height = maxf(height, ThemeDB.fallback_font.get_multiline_string_size(entry.name, HORIZONTAL_ALIGNMENT_CENTER, width - 32, points).y + 20)
	# A summary preview reserves a bounded tile; long names consume more of its
	# overlay instead of stretching the whole ready screen. Preserve some visible art.
	var tile_height := maxf(fixed_tile_height, height + 120) if fixed_tile_height > 0 else art_height + height
	if max_tile_height > 0.0: tile_height = minf(tile_height, max_tile_height)
	thumb_size = Vector2(width, tile_height)
	_grid._apply_window(Vector2i.ZERO)
	_grid.gap = 16
	_grid.cell_size = thumb_size
	_grid._last_window = Vector2i(-1,-1)
	for button: Button in _grid._free: button.custom_minimum_size = thumb_size
	if _empty_label != null:
		_empty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		UITextStandard.attach(_empty_label, UITextStandard.Role.BODY, {"context": &"arena_menu", "base_size": 28})
