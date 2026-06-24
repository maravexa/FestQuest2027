## TDMapToolsPanel — the left-hand tools sidebar for the IconsTD Map Editor.
##
## Builds and owns the paint-tool picker, the cell-color / cell-texture controls, the map-default
## colors, and the map-settings spinboxes — the bulk of the editor's UI construction. It owns the
## pure input state (the active tool + paint color, read by the editor while painting) and writes
## the simple settings straight onto the bound TDMapDef / TDMapGrid, exactly as the inline callbacks
## did. For actions that need the editor's wider state it emits signals (open the texture dialog,
## resize the grid, rename — which also retitles the dropdown).
class_name TDMapToolsPanel
extends ScrollContainer

## Paint tools, in dropdown order. The editor reads `tool` while dispatching a painted cell.
enum Tool { PATH, COLOR, TEXTURE, CLEAR }

signal texture_requested
signal grid_resize_requested(cols: int, rows: int)
signal name_changed(text: String)

## Active paint tool + color — read by TDMapEditor._on_cell_painted.
var tool: int = Tool.PATH
var paint_color: Color = Color(0.55, 0.4, 0.25)

## Bound by the editor (the document + canvas the settings write through).
var _def: TDMapDef = null
var _grid: TDMapGrid = null

# Widgets the editor reflects a loaded map into.
var _color_pick: ColorPickerButton = null
var _path_def_pick: ColorPickerButton = null
var _tower_def_pick: ColorPickerButton = null
var _name_edit: LineEdit = null
var _cols_spin: SpinBox = null
var _rows_spin: SpinBox = null
var _hp_spin: SpinBox = null
var _ess_spin: SpinBox = null
var _tex_label: Label = null
var _warn_label: Label = null

func _init() -> void:
	custom_minimum_size = Vector2(280, 0)
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_build())

## Points the panel at the document + canvas its settings mutate. Call before reflect().
func bind(def: TDMapDef, grid: TDMapGrid) -> void:
	_def = def
	_grid = grid

## Pushes a freshly loaded map's values into the widgets (no callbacks fire).
func reflect() -> void:
	if _def == null:
		return
	_name_edit.text = _def.display_name
	_cols_spin.set_value_no_signal(_def.cols)
	_rows_spin.set_value_no_signal(_def.rows)
	_hp_spin.set_value_no_signal(_def.base_hp)
	_ess_spin.set_value_no_signal(_def.start_essence)
	if _grid != null:
		_path_def_pick.color = _grid.path_color
		_tower_def_pick.color = _grid.tower_color

func set_texture_label(text: String) -> void:
	_tex_label.text = text

func set_warning(text: String) -> void:
	_warn_label.text = text

func _build() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.custom_minimum_size = Vector2(260, 0)

	box.add_child(_section("Paint tool"))
	var tool_opt := ThemedDropdown.make(&"td_menu")
	tool_opt.add_item("Path / Tower square")
	tool_opt.add_item("Cell color")
	tool_opt.add_item("Cell texture")
	tool_opt.add_item("Clear cell style")
	tool_opt.item_selected.connect(func(i: int) -> void: tool = i)
	box.add_child(tool_opt)

	var help := Label.new()
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_color_override("font_color", Color(0.6, 0.62, 0.7))
	help.text = "Left-click applies · right-click erases. Path = the lane creeps walk; everything else is a buildable tower square."
	box.add_child(help)

	box.add_child(_section("Cell color"))
	_color_pick = ColorPickerButton.new()
	_color_pick.custom_minimum_size = Vector2(0, 30)
	_color_pick.color = paint_color
	_color_pick.color_changed.connect(func(c: Color) -> void: paint_color = c)
	box.add_child(_color_pick)

	box.add_child(_section("Cell texture"))
	var tex_btn := Button.new()
	tex_btn.text = "Choose texture…"
	tex_btn.pressed.connect(func() -> void: texture_requested.emit())
	box.add_child(tex_btn)
	_tex_label = Label.new()
	_tex_label.text = "(none)"
	_tex_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tex_label.add_theme_color_override("font_color", Color(0.7, 0.72, 0.8))
	box.add_child(_tex_label)

	box.add_child(_section("Map defaults"))
	_path_def_pick = ColorPickerButton.new()
	_path_def_pick.custom_minimum_size = Vector2(0, 28)
	_path_def_pick.color = TDPalette.PATH
	_path_def_pick.color_changed.connect(func(c: Color) -> void:
		if _grid != null:
			_grid.path_color = c
			_grid.queue_redraw())
	box.add_child(_labeled("Path color", _path_def_pick))
	_tower_def_pick = ColorPickerButton.new()
	_tower_def_pick.custom_minimum_size = Vector2(0, 28)
	_tower_def_pick.color = TDPalette.BUILD
	_tower_def_pick.color_changed.connect(func(c: Color) -> void:
		if _grid != null:
			_grid.tower_color = c
			_grid.queue_redraw())
	box.add_child(_labeled("Tower color", _tower_def_pick))

	box.add_child(_section("Map settings"))
	_name_edit = LineEdit.new()
	_name_edit.text_changed.connect(func(t: String) -> void:
		if _def != null:
			_def.display_name = t
			name_changed.emit(t))
	box.add_child(_labeled("Name", _name_edit))
	# Spinbox setters fire only after a map is bound, so they assume _def — exactly as before.
	_cols_spin = _int_spin(14, 4, 40, func(v: int) -> void: grid_resize_requested.emit(v, _def.rows))
	box.add_child(_labeled("Columns", _cols_spin))
	_rows_spin = _int_spin(9, 4, 30, func(v: int) -> void: grid_resize_requested.emit(_def.cols, v))
	box.add_child(_labeled("Rows", _rows_spin))
	_hp_spin = _int_spin(20, 1, 999, func(v: int) -> void: _def.base_hp = v)
	box.add_child(_labeled("Base HP", _hp_spin))
	_ess_spin = _int_spin(100, 0, 9999, func(v: int) -> void: _def.start_essence = v)
	box.add_child(_labeled("Start essence", _ess_spin))

	_warn_label = Label.new()
	_warn_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_warn_label.add_theme_color_override("font_color", Color(0.9, 0.7, 0.4))
	box.add_child(_warn_label)
	return box

# --- Small form builders ----------------------------------------------------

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
