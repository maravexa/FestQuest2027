## TDMapEditor — a dev-tool overlay for editing IconsTD maps and saving them to core.
##
## Scoped to IconsTD; reached from the TD main menu ("MAP EDITOR"). Mirrors the shared 3D Object
## Editor's drop-in pattern: TDMapEditor.open_for(host) parents it on a dedicated high CanvasLayer
## (layer 200, PROCESS_MODE_ALWAYS) that runs while the tree is paused; Esc / Close frees it.
##
## A Map dropdown picks which level to edit; the big grid in the center paints path squares vs tower
## squares and per-cell color / texture overrides (left-click applies the active tool, right-click
## erases). "Save to Core" writes the edited TDMapDef to icons_td/data/maps/<id>.tres and reloads
## TDLevelLibrary so the change is live. Towers are Icons — edit those in the Card Editor / deck builder.
class_name TDMapEditor
extends Control

enum Tool { PATH, COLOR, TEXTURE, CLEAR }

signal closed

## When true the editor is mounted inside the EditorTabHost (the "Map Editor" tab) rather than as a
## stand-alone overlay: it drops the dimmed backdrop / inset frame / own Close button (the host owns
## the chrome) and fills its tab. Set by the host before add_child() so _ready() / _build_ui() see it.
var embedded: bool = false

var _host: Node = null
var _def: TDMapDef = null

# Live edit state.
var _path_set: Dictionary = {}          # "x,y" → true
var _path_dirty: bool = false
var _orig_path: Array[Vector2i] = []
var _path_warn: bool = false
var _tex_resolved: Dictionary = {}      # "x,y" → Texture2D (for the grid)

var _tool: int = Tool.PATH
var _paint_color: Color = Color(0.55, 0.4, 0.25)
var _tex_path: String = ""
var _tex: Texture2D = null

# Widgets.
var _map_opt: OptionButton = null
var _grid: TDMapGrid = null
var _name_edit: LineEdit = null
var _cols_spin: SpinBox = null
var _rows_spin: SpinBox = null
var _hp_spin: SpinBox = null
var _ess_spin: SpinBox = null
var _color_pick: ColorPickerButton = null
var _path_def_pick: ColorPickerButton = null
var _tower_def_pick: ColorPickerButton = null
var _tex_label: Label = null
var _status: Label = null
var _warn_label: Label = null
var _file_dialog: FileDialog = null


static func open_for(host: Node) -> TDMapEditor:
	var editor := TDMapEditor.new()
	editor._host = host
	var layer := CanvasLayer.new()
	layer.name = "TDMapEditorLayer"
	layer.layer = 200
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.add_child(editor)
	host.get_viewport().add_child(layer)
	return editor


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	_populate_maps()
	var levels: Array[Dictionary] = TDLevelLibrary.get_levels()
	if not levels.is_empty():
		_load_map(levels[0]["id"])


# ---------------------------------------------------------------------------
# UI
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	var host_panel: Control = _build_chrome()

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	host_panel.add_child(root)

	root.add_child(_build_top_bar())
	root.add_child(HSeparator.new())

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	root.add_child(body)

	# Create the grid first so the tools panel's color-picker callbacks can safely reference it.
	_grid = TDMapGrid.new()
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_grid.cell_painted.connect(_on_cell_painted)

	# Left: tools.
	var tools_scroll := ScrollContainer.new()
	tools_scroll.custom_minimum_size = Vector2(280, 0)
	tools_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(tools_scroll)
	tools_scroll.add_child(_build_tools_panel())

	# Right: the grid.
	body.add_child(_grid)


## Builds the editor's outer container and returns the node the content VBox should be parented to.
## Embedded (inside the EditorTabHost tab) it's a plain full-rect panel; standalone it keeps the
## dimmed backdrop + inset, rounded frame that made it read as a floating overlay.
func _build_chrome() -> Control:
	if embedded:
		var panel := PanelContainer.new()
		panel.set_anchors_preset(Control.PRESET_FULL_RECT)
		var esb := StyleBoxFlat.new()
		esb.bg_color = Color(0.09, 0.10, 0.13, 1.0)
		esb.set_content_margin_all(14)
		panel.add_theme_stylebox_override("panel", esb)
		add_child(panel)
		return panel

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.04, 0.05, 0.07, 0.92)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)

	var frame := PanelContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 24
	frame.offset_top = 24
	frame.offset_right = -24
	frame.offset_bottom = -24
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.10, 0.13, 1.0)
	sb.border_color = Color(0.30, 0.34, 0.42)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(14)
	frame.add_theme_stylebox_override("panel", sb)
	add_child(frame)
	return frame


func _build_top_bar() -> Control:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)

	var title := Label.new()
	title.text = "ICONS TD — MAP EDITOR"
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color("#3FE0B0"))
	bar.add_child(title)

	bar.add_child(_mini_label("Map:"))
	_map_opt = OptionButton.new()
	_map_opt.custom_minimum_size = Vector2(220, 0)
	_map_opt.item_selected.connect(_on_map_selected)
	bar.add_child(_map_opt)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)

	_status = Label.new()
	_status.add_theme_color_override("font_color", Color(0.6, 0.7, 0.6))
	bar.add_child(_status)

	var save := Button.new()
	save.text = "Save to Core"
	MenuStyle.style_save_to_core_button(save)
	save.pressed.connect(_on_save_pressed)
	bar.add_child(save)

	# Embedded, the EditorTabHost owns the Close button; standalone keeps its own.
	if not embedded:
		var close := Button.new()
		close.text = "Close (Esc)"
		close.pressed.connect(_on_close_pressed)
		bar.add_child(close)
	return bar


func _build_tools_panel() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.custom_minimum_size = Vector2(260, 0)

	box.add_child(_section("Paint tool"))
	var tool_opt := OptionButton.new()
	tool_opt.add_item("Path / Tower square")
	tool_opt.add_item("Cell color")
	tool_opt.add_item("Cell texture")
	tool_opt.add_item("Clear cell style")
	tool_opt.item_selected.connect(func(i: int) -> void: _tool = i)
	box.add_child(tool_opt)

	var help := Label.new()
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_color_override("font_color", Color(0.6, 0.62, 0.7))
	help.text = "Left-click applies · right-click erases. Path = the lane creeps walk; everything else is a buildable tower square."
	box.add_child(help)

	box.add_child(_section("Cell color"))
	_color_pick = ColorPickerButton.new()
	_color_pick.custom_minimum_size = Vector2(0, 30)
	_color_pick.color = _paint_color
	_color_pick.color_changed.connect(func(c: Color) -> void: _paint_color = c)
	box.add_child(_color_pick)

	box.add_child(_section("Cell texture"))
	var tex_btn := Button.new()
	tex_btn.text = "Choose texture…"
	tex_btn.pressed.connect(_open_texture_dialog)
	box.add_child(tex_btn)
	_tex_label = Label.new()
	_tex_label.text = "(none)"
	_tex_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tex_label.add_theme_color_override("font_color", Color(0.7, 0.72, 0.8))
	box.add_child(_tex_label)

	box.add_child(_section("Map defaults"))
	_path_def_pick = ColorPickerButton.new()
	_path_def_pick.custom_minimum_size = Vector2(0, 28)
	_path_def_pick.color = TDMapGrid.COLOR_PATH
	_path_def_pick.color_changed.connect(func(c: Color) -> void:
		_grid.path_color = c
		_grid.queue_redraw())
	box.add_child(_labeled("Path color", _path_def_pick))
	_tower_def_pick = ColorPickerButton.new()
	_tower_def_pick.custom_minimum_size = Vector2(0, 28)
	_tower_def_pick.color = TDMapGrid.COLOR_BUILD
	_tower_def_pick.color_changed.connect(func(c: Color) -> void:
		_grid.tower_color = c
		_grid.queue_redraw())
	box.add_child(_labeled("Tower color", _tower_def_pick))

	box.add_child(_section("Map settings"))
	_name_edit = LineEdit.new()
	_name_edit.text_changed.connect(func(t: String) -> void:
		if _def != null:
			_def.display_name = t
			_map_opt.set_item_text(_map_opt.selected, t))
	box.add_child(_labeled("Name", _name_edit))
	_cols_spin = _int_spin(14, 4, 40, func(v: int) -> void: _resize_grid(v, _def.rows))
	box.add_child(_labeled("Columns", _cols_spin))
	_rows_spin = _int_spin(9, 4, 30, func(v: int) -> void: _resize_grid(_def.cols, v))
	box.add_child(_labeled("Rows", _rows_spin))
	_hp_spin = _int_spin(20, 1, 999, func(v: int) -> void: _def.base_hp = v)
	box.add_child(_labeled("Base HP", _hp_spin))
	_ess_spin = _int_spin(8, 0, 999, func(v: int) -> void: _def.start_essence = v)
	box.add_child(_labeled("Start essence", _ess_spin))

	_warn_label = Label.new()
	_warn_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_warn_label.add_theme_color_override("font_color", Color(0.9, 0.7, 0.4))
	box.add_child(_warn_label)
	return box


# ---------------------------------------------------------------------------
# Map load / dropdown
# ---------------------------------------------------------------------------

func _populate_maps() -> void:
	_map_opt.clear()
	for lvl: Dictionary in TDLevelLibrary.get_levels():
		_map_opt.add_item(String(lvl.get("display_name", "Map")))
		_map_opt.set_item_metadata(_map_opt.item_count - 1, lvl["id"])


func _on_map_selected(idx: int) -> void:
	_load_map(_map_opt.get_item_metadata(idx))


func _load_map(level_id: StringName) -> void:
	_def = TDLevelLibrary.get_map_def(level_id)
	if _def == null:
		return
	# Select the dropdown entry for this id.
	for i: int in _map_opt.item_count:
		if StringName(_map_opt.get_item_metadata(i)) == level_id:
			_map_opt.select(i)
			break
	# Rebuild edit state from the def.
	_path_set.clear()
	for c: Vector2i in _def.path:
		_path_set[_key(c)] = true
	_orig_path = _def.path.duplicate()
	_path_dirty = false
	_tex_resolved.clear()
	for k: Variant in _def.cell_textures:
		var tex: Texture2D = _load_texture(String(_def.cell_textures[k]))
		if tex != null:
			_tex_resolved[String(k)] = tex
	# Wire the grid to the def's live dictionaries (color edits write straight through).
	_grid.cols = _def.cols
	_grid.rows = _def.rows
	_grid.path_set = _path_set
	_grid.cell_colors = _def.cell_colors
	_grid.cell_tex = _tex_resolved
	_grid.path_color = _def.path_color if _def.path_color.a > 0.0 else TDMapGrid.COLOR_PATH
	_grid.tower_color = _def.tower_color if _def.tower_color.a > 0.0 else TDMapGrid.COLOR_BUILD
	# Reflect settings widgets.
	_name_edit.text = _def.display_name
	_cols_spin.set_value_no_signal(_def.cols)
	_rows_spin.set_value_no_signal(_def.rows)
	_hp_spin.set_value_no_signal(_def.base_hp)
	_ess_spin.set_value_no_signal(_def.start_essence)
	_path_def_pick.color = _grid.path_color
	_tower_def_pick.color = _grid.tower_color
	_refresh_path_markers()
	_set_status("")
	_grid.queue_redraw()


# ---------------------------------------------------------------------------
# Painting
# ---------------------------------------------------------------------------

func _on_cell_painted(cell: Vector2i, button: int) -> void:
	var key: String = _key(cell)
	var add: bool = button == MOUSE_BUTTON_LEFT
	match _tool:
		Tool.PATH:
			if add:
				_path_set[key] = true
			else:
				_path_set.erase(key)
			_path_dirty = true
			_refresh_path_markers()
		Tool.COLOR:
			if add:
				_def.cell_colors[key] = _paint_color
			else:
				_def.cell_colors.erase(key)
		Tool.TEXTURE:
			if add and _tex != null:
				_def.cell_textures[key] = _tex_path
				_tex_resolved[key] = _tex
			else:
				_def.cell_textures.erase(key)
				_tex_resolved.erase(key)
		Tool.CLEAR:
			_def.cell_colors.erase(key)
			_def.cell_textures.erase(key)
			_tex_resolved.erase(key)
	_grid.queue_redraw()


## Recompute the ordered path (for the spawn/base markers + the warning) and push the ends to the grid.
func _refresh_path_markers() -> void:
	var ordered: Array[Vector2i] = _order_path()
	if ordered.is_empty():
		_grid.spawn_cell = Vector2i(-1, -1)
		_grid.base_cell = Vector2i(-1, -1)
	else:
		_grid.spawn_cell = ordered[0]
		_grid.base_cell = ordered[ordered.size() - 1]
	_warn_label.text = "⚠ Path is not a single connected lane — creeps may not walk it correctly." if _path_warn else ""


# ---------------------------------------------------------------------------
# Path ordering (set of painted cells → an ordered entry→exit lane)
# ---------------------------------------------------------------------------

## Traces the painted path cells into an ordered chain (entry → exit). Sets _path_warn when the cells
## don't form a single simple lane (branches / disconnected), but still returns a best-effort order.
func _order_path() -> Array[Vector2i]:
	_path_warn = false
	var cells: Array[Vector2i] = []
	var setd: Dictionary = {}
	for k: Variant in _path_set:
		var c: Vector2i = _parse_key(String(k))
		cells.append(c)
		setd[c] = true
	if cells.size() <= 1:
		return cells

	# Degree of each cell within the path set (4-neighborhood).
	var endpoints: Array[Vector2i] = []
	for c: Vector2i in cells:
		var deg: int = 0
		for n: Vector2i in _neighbors(c):
			if setd.has(n):
				deg += 1
		if deg == 1:
			endpoints.append(c)

	var start: Vector2i
	if endpoints.is_empty():
		_path_warn = true  # a loop (or tangle) — no clear ends
		start = _top_left(cells)
	else:
		start = _top_left(endpoints)

	# Greedy walk from the chosen start, always stepping to the first unvisited neighbor.
	var ordered: Array[Vector2i] = []
	var visited: Dictionary = {}
	var cur: Vector2i = start
	while true:
		ordered.append(cur)
		visited[cur] = true
		var next_found: bool = false
		var nxt: Vector2i = cur
		for n: Vector2i in _neighbors(cur):
			if setd.has(n) and not visited.has(n):
				nxt = n
				next_found = true
				break
		if not next_found:
			break
		cur = nxt
	if ordered.size() != cells.size():
		_path_warn = true  # branches / disconnected cells the walk couldn't reach
	return ordered


func _neighbors(c: Vector2i) -> Array[Vector2i]:
	return [c + Vector2i(1, 0), c + Vector2i(-1, 0), c + Vector2i(0, 1), c + Vector2i(0, -1)]


## The top-left-most cell (smallest row, then column) — the deterministic lane entry.
func _top_left(cells: Array[Vector2i]) -> Vector2i:
	var best: Vector2i = cells[0]
	for c: Vector2i in cells:
		if c.y < best.y or (c.y == best.y and c.x < best.x):
			best = c
	return best


# ---------------------------------------------------------------------------
# Grid resize
# ---------------------------------------------------------------------------

func _resize_grid(new_cols: int, new_rows: int) -> void:
	if _def == null:
		return
	_def.cols = new_cols
	_def.rows = new_rows
	_grid.cols = new_cols
	_grid.rows = new_rows
	# Drop any painted data that now falls outside the grid.
	_prune_out_of_bounds(_path_set, new_cols, new_rows)
	_prune_out_of_bounds(_def.cell_colors, new_cols, new_rows)
	_prune_out_of_bounds(_def.cell_textures, new_cols, new_rows)
	_prune_out_of_bounds(_tex_resolved, new_cols, new_rows)
	_path_dirty = true
	_refresh_path_markers()
	_grid.queue_redraw()


func _prune_out_of_bounds(d: Dictionary, c: int, r: int) -> void:
	for k: Variant in d.keys():
		var cell: Vector2i = _parse_key(String(k))
		if cell.x < 0 or cell.y < 0 or cell.x >= c or cell.y >= r:
			d.erase(k)


# ---------------------------------------------------------------------------
# Save
# ---------------------------------------------------------------------------

func _on_save_pressed() -> void:
	if _def == null:
		return
	_def.path = _order_path() if _path_dirty else _orig_path.duplicate()
	var path: String = TDLevelLibrary.map_def_path(_def.id)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = ResourceSaver.save(_def, path)
	if err != OK:
		_set_status("Save failed (error %d). Project files may be read-only." % err, false)
		return
	_orig_path = _def.path.duplicate()
	_path_dirty = false
	TDLevelLibrary.reload()
	_populate_maps()
	_load_map(_def.id)
	_set_status("Saved to core ✓", true)


# ---------------------------------------------------------------------------
# Texture picker
# ---------------------------------------------------------------------------

func _open_texture_dialog() -> void:
	if _file_dialog == null:
		_file_dialog = FileDialog.new()
		_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_file_dialog.access = FileDialog.ACCESS_RESOURCES
		_file_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp, *.svg ; Images"])
		_file_dialog.size = Vector2i(640, 480)
		add_child(_file_dialog)
		_file_dialog.file_selected.connect(_on_texture_chosen)
	_file_dialog.popup_centered()


func _on_texture_chosen(path: String) -> void:
	var tex: Texture2D = _load_texture(path)
	if tex == null:
		_set_status("Could not load texture.", false)
		return
	_tex_path = path
	_tex = tex
	_tex_label.text = path.get_file()
	if _tool != Tool.TEXTURE:
		_set_status("Texture set — switch the tool to 'Cell texture' to paint it.")


func _load_texture(path: String) -> Texture2D:
	if path == "":
		return null
	if ResourceLoader.exists(path):
		var t: Texture2D = ResourceLoader.load(path) as Texture2D
		if t != null:
			return t
	var img := Image.new()
	if img.load(path) == OK:
		return ImageTexture.create_from_image(img)
	return null


# ---------------------------------------------------------------------------
# Small helpers
# ---------------------------------------------------------------------------

func _key(cell: Vector2i) -> String:
	return "%d,%d" % [cell.x, cell.y]


func _parse_key(k: String) -> Vector2i:
	var parts: PackedStringArray = k.split(",")
	if parts.size() != 2:
		return Vector2i(-1, -1)
	return Vector2i(int(parts[0]), int(parts[1]))


func _section(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 15)
	l.add_theme_color_override("font_color", Color("#E0C341"))
	return l


func _labeled(text: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(110, 0)
	row.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row


func _int_spin(value: int, lo: int, hi: int, setter: Callable) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 1
	s.value = value
	s.value_changed.connect(func(v: float) -> void: setter.call(int(v)))
	return s


func _mini_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", Color(0.65, 0.68, 0.75))
	return l


func _set_status(text: String, ok: bool = true) -> void:
	if _status == null:
		return
	_status.text = text
	_status.add_theme_color_override("font_color", Color(0.5, 0.8, 0.5) if ok else Color(0.9, 0.5, 0.5))


func _input(event: InputEvent) -> void:
	# Embedded, Esc is routed by the host menu's handle_back() (so it closes the whole tabbed editor),
	# exactly like the other menu sub-screens; only the standalone overlay handles its own Esc.
	if embedded:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_close_pressed()


func _on_close_pressed() -> void:
	closed.emit()
	var parent: Node = get_parent()
	if parent is CanvasLayer:
		parent.queue_free()
	else:
		queue_free()
