extends "res://icons_tcg/ui/deck_picker_grid.gd"
## Bounded eight-Icon roster uses Quickplay's art/tiles/input with two fixed rows.
## Unlike the full deck catalogue, this menu never needs scroll navigation.
func _layout_catalog() -> void:
	if _surface == null or _scroll == null: return
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_columns = 4
	var width := maxf(390.0, _scroll.size.x - 4.0)
	_side = maxf(90.0, (width - 30.0) / 4.0)
	_rows.clear()
	_entry_rects.clear()
	for i: int in _virtual_entries.size():
		var row := i / _columns
		var column := i % _columns
		if column == 0:
			_rows.append({"y": float(row) * (_side + 10), "height": _side, "entries": []})
		_rows.back().entries.append(_virtual_entries[i])
		_entry_rects[str(_virtual_entries[i].key)] = Rect2(column * (_side + 10), row * (_side + 10), _side, _side)
	var height := ceilf(float(_virtual_entries.size()) / 4.0) * (_side + 10)
	if _virtual_entries.is_empty():
		_rows.append({"y": 0.0, "height": 40.0, "text": "Add Icons to your roster", "color": Color.WHITE})
		height = 40
	_surface.custom_minimum_size = Vector2(0, height)
	_update_virtual_window()
