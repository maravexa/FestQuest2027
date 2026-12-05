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
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	column.add_child(scroll)
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_grid.add_theme_constant_override("h_separation", 8)
	_grid.add_theme_constant_override("v_separation", 8)
	scroll.add_child(_grid)
	inspector.item_rect_changed.connect(_layout)
	OVERLAYS.own(self, true, inspector)


func open(title: String, palette: Array[Dictionary], selected: int, opener: Button, apply_choice: Callable) -> void:
	_apply_choice = apply_choice
	for tile in _tiles:
		_grid.remove_child(tile)
		tile.queue_free()
	_tiles.clear()
	_title.text = title
	for index in palette.size():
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
		_grid.add_child(tile)
		_tiles.append(tile)
	opener.grab_focus()
	show()
	_layout()
	_tiles[maxi(selected, 0)].grab_focus()


func _layout() -> void:
	if not visible:
		return
	var area := inspector.get_global_rect()
	_grid.columns = clampi(int((area.size.x - 50) / 140), 1, 4)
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
