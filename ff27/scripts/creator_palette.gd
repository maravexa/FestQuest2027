extends Control
## Modal palette anchored to the creator inspector so the model stays in view.
var _apply_choice: Callable

const HIERARCHY := preload("res://shared/ui/design/editor_hierarchy.gd")
const OPTION := preload("res://ff27/scripts/creator_option.gd")
const OVERLAYS := preload("res://shared/ui/overlay_host.gd")

var inspector: Control
var _panel := PanelContainer.new()
var _title: Label
var _grid := GridContainer.new()
var _dye_grid := GridContainer.new()
var _natural_heading: Label
var _dye_heading: Label
var _scroll: ScrollContainer
var _tiles: Array[Button] = []


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hide()
	add_child(_panel)
	var style := HIERARCHY.group_style(OPTION.ACCENT)
	style.bg_color = Color("#141E2A")
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 20
	_panel.add_theme_stylebox_override("panel", style)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	_panel.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	_title = UITextStandard.make_label(UITextStandard.Role.SUBTITLE, "",
		{"context": OPTION.CONTEXT, "color": HIERARCHY.heading_color(OPTION.ACCENT)})
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	var close := MenuActionButton.make("Close", hide, {"context": OPTION.CONTEXT, "compact": true, "min_width": 90})
	close.size_flags_horizontal = Control.SIZE_SHRINK_END
	header.add_child(close)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	column.add_child(_scroll)
	var groups := VBoxContainer.new()
	groups.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	groups.add_theme_constant_override("separation", 10)
	_scroll.add_child(groups)
	_natural_heading = _add_group(groups, "Natural", _grid)
	_dye_heading = _add_group(groups, "Rainbow Dyes", _dye_grid)
	inspector.item_rect_changed.connect(_layout)
	OVERLAYS.own(self, true, inspector)


func _add_group(groups: VBoxContainer, title: String, grid: GridContainer) -> Label:
	var heading := UITextStandard.make_label(UITextStandard.Role.BODY, title,
		{"context": OPTION.CONTEXT, "color": HIERARCHY.heading_color(OPTION.ACCENT)})
	groups.add_child(heading)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	groups.add_child(grid)
	return heading


func open(title: String, palette: Array[Dictionary], selected: int, opener: Button, apply_choice: Callable,
		order: Array[int] = [], grouped: bool = false) -> void:
	_apply_choice = apply_choice
	for tile in _tiles:
		tile.get_parent().remove_child(tile)
		tile.queue_free()
	_tiles.clear()
	_title.text = title
	_tiles.resize(palette.size())
	# Other picker users (garments and brows) retain a single grid.
	var indices := order.duplicate()
	if indices.is_empty():
		for index in palette.size():
			indices.append(index)
	_natural_heading.visible = grouped
	_dye_heading.visible = grouped
	_dye_grid.visible = grouped
	for index in indices:
		var entry := palette[index]
		var tile := Button.new()
		tile.custom_minimum_size = Vector2(100, UITouch.button_height(102))
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tile.accessibility_name = str(entry.name)
		tile.toggle_mode = true
		tile.set_pressed_no_signal(index == selected)
		var content := VBoxContainer.new()
		tile.add_child(content)
		content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		content.offset_left = 7
		content.offset_top = 7
		content.offset_right = -7
		content.offset_bottom = -6
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var swatch := ColorRect.new()
		swatch.color = entry.color
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		swatch.size_flags_vertical = Control.SIZE_EXPAND_FILL
		content.add_child(swatch)
		var label := UITextStandard.make_label(UITextStandard.Role.BODY,
			("✓  " if index == selected else "") + str(entry.name),
			{"context": OPTION.CONTEXT, "base_size": 17, "color": HIERARCHY.VALUE})
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		tile.tooltip_text = str(entry.name)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(label)
		var active_style := HIERARCHY.group_style(OPTION.ACCENT)
		active_style.bg_color = Color("#25413F")
		tile.add_theme_stylebox_override("pressed", active_style)
		var ring := StyleBoxFlat.new()
		ring.draw_center = false
		ring.border_color = PanelButtonFocus.RING_COLOR
		ring.set_border_width_all(3)
		tile.add_theme_stylebox_override("focus", ring)
		tile.pressed.connect(_choose.bind(index))
		var grid := _dye_grid if grouped and entry.get("dyed", false) else _grid
		grid.add_child(tile)
		_tiles[index] = tile
	opener.grab_focus()
	show()
	_layout()
	var focused := _tiles[maxi(selected, 0)]
	_scroll.scroll_vertical = 0
	focused.grab_focus()
	_reveal_focus.call_deferred(focused)


func _reveal_focus(focused: Button) -> void:
	if visible and is_instance_valid(focused) and focused.has_focus():
		_scroll.ensure_control_visible(focused)


func _layout() -> void:
	if not visible:
		return
	var area := inspector.get_global_rect()
	_grid.columns = clampi(int((area.size.x - 50) / 140), 1, 4)
	_dye_grid.columns = _grid.columns
	_panel.position = area.position
	_panel.size = area.size


func _choose(index: int) -> void:
	_apply_choice.call(index)
	hide()


func _input(event: InputEvent) -> void:
	if visible and OVERLAYS.is_active(self) and event.is_action_pressed(&"ui_cancel"):
		hide()
		get_viewport().set_input_as_handled()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		hide()
		accept_event()
