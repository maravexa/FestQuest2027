class_name VirtualAssetGrid
extends Control
## Responsive catalogue window. Identity and focus outlive recycled buttons.
signal cell_bound(entry: AssetEntry, button: Button)
signal cell_released(button: Button)
signal window_changed
signal item_pressed(entry: AssetEntry)
var cell_size := Vector2(72, 72)
var gap := 6.0
var _items: Array[AssetEntry] = []
var _bound: Dictionary = {}
var _free: Array[Button] = []
var _columns := 1
var _token := 0
var _focus_path := ""
var _last_window := Vector2i(-1, -1)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree():
			_apply_window(Vector2i.ZERO)
		_last_window = Vector2i(-1, -1))

func set_items(items: Array[AssetEntry]) -> void:
	_apply_window(Vector2i.ZERO)
	_items = items
	_last_window = Vector2i(-1, -1)
	_layout()
	# Reserve geometry before the parent container's deferred first layout.
	size = Vector2(maxf(size.x, cell_size.x), maxf(size.y, custom_minimum_size.y))
	if is_inside_tree():
		_process(0.0)

func _layout() -> void:
	var cols := maxi(1, int((size.x + gap) / (cell_size.x + gap)))
	if cols != _columns:
		_apply_window(Vector2i.ZERO)
		_columns = cols
		_last_window = Vector2i(-1, -1)
	custom_minimum_size = Vector2(cell_size.x, ceilf(float(_items.size()) / _columns) * (cell_size.y + gap))

func _process(_delta: float) -> void:
	_layout()
	var window := _visible_window()
	if window != _last_window:
		_last_window = window
		_apply_window(window)

func _visible_window() -> Vector2i:
	if not is_visible_in_tree() or _items.is_empty() or get_viewport() == null:
		return Vector2i.ZERO
	var visible := get_viewport_rect()
	var ancestor := get_parent()
	while ancestor != null:
		if ancestor is ScrollContainer:
			visible = visible.intersection(ancestor.get_global_rect())
		ancestor = ancestor.get_parent()
	visible = visible.intersection(get_global_rect())
	if not visible.has_area():
		return Vector2i.ZERO
	var stride := cell_size.y + gap
	var first := maxi(0, int(floorf((visible.position.y - global_position.y) / stride)) - 1)
	var last := int(ceilf((visible.end.y - global_position.y) / stride)) + 1
	return Vector2i(mini(first * _columns, _items.size()), mini(last * _columns, _items.size()))

func _apply_window(window: Vector2i) -> void:
	for index: Variant in _bound.keys():
		if int(index) < window.x or int(index) >= window.y:
			var button: Button = _bound[index]
			if button.has_focus():
				button.release_focus()
			cell_released.emit(button)
			button.icon = null
			button.set_meta("asset_token", -1)
			button.hide()
			_free.append(button)
			_bound.erase(index)
	for index: int in range(window.x, window.y):
		if _bound.has(index):
			continue
		var button: Button = _free.pop_back() if not _free.is_empty() else _make_button()
		_bound[index] = button
		_token += 1
		button.set_meta("asset_token", _token)
		button.set_meta("asset_index", index)
		button.tooltip_text = _items[index].name
		button.position = Vector2((index % _columns) * (cell_size.x + gap), (index / _columns) * (cell_size.y + gap))
		button.size = cell_size
		button.show()
		cell_bound.emit(_items[index], button)
		if not _focus_path.is_empty() and _identity(_items[index]) == _focus_path:
			button.grab_focus()
	# Shrinking a viewport also shrinks the pool, so repeated rotations cannot retain its peak.
	while _free.size() > _columns * 2:
		_free.pop_back().queue_free()
	window_changed.emit()

func _make_button() -> Button:
	var button := Button.new()
	button.expand_icon = true
	button.custom_minimum_size = cell_size
	button.add_theme_constant_override("icon_max_width", int(cell_size.x))
	button.pressed.connect(func() -> void:
		var index := int(button.get_meta("asset_index", -1))
		if index >= 0 and index < _items.size():
			item_pressed.emit(_items[index]))
	button.focus_entered.connect(func() -> void:
		var index := int(button.get_meta("asset_index", -1))
		if index >= 0 and index < _items.size():
			_focus_path = _identity(_items[index]))
	button.gui_input.connect(_navigate.bind(button))
	add_child(button)
	return button

func _navigate(event: InputEvent, button: Button) -> void:
	var step := 0
	if event.is_action_pressed("ui_down"): step = _columns
	elif event.is_action_pressed("ui_up"): step = -_columns
	elif event.is_action_pressed("ui_right"): step = 1
	elif event.is_action_pressed("ui_left"): step = -1
	if step == 0 or _items.is_empty(): return
	button.accept_event()
	var index := clampi(int(button.get_meta("asset_index", 0)) + step, 0, _items.size() - 1)
	_focus_path = _identity(_items[index])
	var ancestor := get_parent()
	while ancestor != null:
		if ancestor is ScrollContainer:
			var top: float = global_position.y - ancestor.global_position.y + ancestor.scroll_vertical + (index / _columns) * (cell_size.y + gap)
			if top < ancestor.scroll_vertical:
				ancestor.scroll_vertical = int(top)
			elif top + cell_size.y > ancestor.scroll_vertical + ancestor.size.y:
				ancestor.scroll_vertical = int(top + cell_size.y - ancestor.size.y)
			break
		ancestor = ancestor.get_parent()
	if _bound.has(index): _bound[index].grab_focus()

func _identity(entry: AssetEntry) -> String:
	if not entry.path.is_empty(): return entry.path
	if entry.card_id != &"": return "card:" + String(entry.card_id)
	if entry.character_id != &"": return "character:" + String(entry.character_id)
	return "%s:%s:%s" % [entry.mod_id, entry.asset_type, entry.name]

func live_cell_count() -> int:
	return _bound.size() + _free.size()
