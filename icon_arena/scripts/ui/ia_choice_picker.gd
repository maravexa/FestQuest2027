extends ImagePickerGrid
## Arena supplies choices and labels; the existing picker owns artwork, recycled cells,
## stable selection, scrolling and controller navigation. No independent grid implementation.
var entries: Array[AssetEntry] = []
var show_art := false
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
	return "No owned operatives. Add one in Squad Roster."

func _apply_special_thumbnail(entry: AssetEntry, _button: Button) -> bool:
	return entry.card_id == &""

func _bind_cell(entry: AssetEntry, button: Button) -> void:
	super._bind_cell(entry, button)
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	button.add_theme_constant_override("icon_max_width", 84 if show_art else 0)
	MenuStyle.style_menu_button(button, 22, 0, 0)
	button.custom_minimum_size = thumb_size
	var selected := button.get_theme_stylebox("pressed").duplicate() as StyleBoxFlat
	selected.border_color = MenuStyle.ACTIVE_TAB_GOLD
	selected.set_border_width_all(2)
	button.add_theme_stylebox_override("pressed", selected)
	button.add_theme_stylebox_override("hover_pressed", selected)
	button.toggle_mode = true
	button.text = ""
	var label := button.get_node_or_null("ChoiceName") as Label
	if label == null:
		label = Label.new()
		label.name = "ChoiceName"
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.add_child(label)
		UITextStandard.attach(label, UITextStandard.Role.BODY, {"context": &"arena_menu", "base_size": 22})
	label.text = entry.name
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.offset_left = 10
	label.offset_right = -10
	label.offset_top = 92 if show_art else 8
	label.offset_bottom = -8
	button.tooltip_text = entry.name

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
	var points := UITextStandard.size_for(UITextStandard.Role.BODY, self, 1.0, 22)
	var width := minf(maxf(220, points * 10), maxf(size.x, 1))
	var key := "%s:%s:%s" % [width, points, entries.size()]
	if key == _layout_key: return
	_layout_key = key
	var height := float(points * 2 + 20)
	var font := ThemeDB.fallback_font
	for entry: AssetEntry in entries:
		height = maxf(height, font.get_multiline_string_size(entry.name, HORIZONTAL_ALIGNMENT_CENTER, width - 20, points).y + 24)
	if show_art: height += 92
	thumb_size = Vector2(width, height)
	_grid._apply_window(Vector2i.ZERO)
	_grid.cell_size = thumb_size
	_grid._last_window = Vector2i(-1,-1)
	# Recycled buttons retain old minima unless the host updates them with the cell geometry.
	for button: Button in _grid._free: button.custom_minimum_size = thumb_size
