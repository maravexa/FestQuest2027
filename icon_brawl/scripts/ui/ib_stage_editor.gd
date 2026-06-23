## IBStageEditor — a dev tool for editing Icon Brawl stages and saving them to core.
##
## Mirrors TDMapEditor's drop-in pattern (open_for(host) on a high CanvasLayer that runs while the tree
## is paused, OR embedded inside the EditorTabHost as a primary editor) and its Save-to-Core flow
## (ResourceSaver.save → icon_brawl/data/stages/<id>.tres, then IBStageLibrary.reload()).
##
## The editor is list-based (a stage is just a handful of floating platforms): a Stage dropdown picks
## which stage to edit, a 2D top-down-on-XY preview shows the platforms + blast box + respawn marker,
## and a side panel lets you add / remove platforms, edit each platform's center/size + pass-through
## flag, set the blast bounds, and set the top respawn point. "Save to Core" writes the IBStageDef.
class_name IBStageEditor
extends Control

signal closed

## Embedded inside the EditorTabHost (the "STAGE EDITOR" tab): drop the backdrop / own Close button (the
## host owns the chrome). Set by the host before add_child() so _ready() / _build_ui() see it.
var embedded: bool = false

var _host: Node = null
var _def: IBStageDef = null

# Widgets.
var _stage_opt: OptionButton = null
var _preview: Control = null
var _list_box: VBoxContainer = null
var _status: Label = null
var _name_edit: LineEdit = null
var _blast_fields: Array[SpinBox] = []      # min_x, min_y, max_x, max_y
var _respawn_fields: Array[SpinBox] = []    # x, y
## The platform index currently selected for editing (-1 = none).
var _selected: int = -1


static func open_for(host: Node) -> IBStageEditor:
	var editor := IBStageEditor.new()
	editor._host = host
	var layer := CanvasLayer.new()
	layer.name = "IBStageEditorLayer"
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
	_populate_stages()
	var all: Array[IBStageDef] = IBStageLibrary.stages()
	if not all.is_empty():
		_load_stage(all[0].id)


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

	# Left: the platform list + blast / respawn fields, in a scroll container.
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(340.0, 0.0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", 8)
	scroll.add_child(_list_box)

	# Right: the XY preview (the same plane the side camera looks at).
	_preview = Control.new()
	_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview.draw.connect(_draw_preview)
	body.add_child(_preview)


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
	title.text = "ICON BRAWL — STAGE EDITOR"
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color("#E67E22"))
	bar.add_child(title)

	bar.add_child(_mini_label("Stage:"))
	_stage_opt = ThemedDropdown.make(&"brawl_menu")
	_stage_opt.custom_minimum_size = Vector2(200, 0)
	_stage_opt.item_selected.connect(_on_stage_selected)
	bar.add_child(_stage_opt)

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

	if not embedded:
		var close := Button.new()
		close.text = "Close (Esc)"
		close.pressed.connect(_on_close_pressed)
		bar.add_child(close)
	return bar


# ---------------------------------------------------------------------------
# Stage load / dropdown
# ---------------------------------------------------------------------------

func _populate_stages() -> void:
	_stage_opt.clear()
	for s: IBStageDef in IBStageLibrary.stages():
		_stage_opt.add_item(s.display_name)
		_stage_opt.set_item_metadata(_stage_opt.item_count - 1, s.id)


func _on_stage_selected(idx: int) -> void:
	_load_stage(StringName(_stage_opt.get_item_metadata(idx)))


func _load_stage(stage_id: StringName) -> void:
	# Duplicate so edits don't mutate the library's shared instance until Save.
	var src: IBStageDef = IBStageLibrary.get_stage(stage_id)
	if src == null:
		return
	_def = src.duplicate(true)
	for i: int in _stage_opt.item_count:
		if StringName(_stage_opt.get_item_metadata(i)) == stage_id:
			_stage_opt.select(i)
			break
	_selected = -1
	_rebuild_list()
	_set_status("")
	if _preview != null:
		_preview.queue_redraw()


# ---------------------------------------------------------------------------
# Platform list editor
# ---------------------------------------------------------------------------

func _rebuild_list() -> void:
	for child: Node in _list_box.get_children():
		child.queue_free()
	if _def == null:
		return

	# Identity.
	_list_box.add_child(_section_label("STAGE"))
	var name_row := HBoxContainer.new()
	name_row.add_child(_mini_label("Name:"))
	_name_edit = LineEdit.new()
	_name_edit.text = _def.display_name
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.text_changed.connect(func(t: String) -> void:
		_def.display_name = t
		if _stage_opt != null:
			_stage_opt.set_item_text(_stage_opt.selected, t))
	name_row.add_child(_name_edit)
	_list_box.add_child(name_row)

	# Platforms.
	_list_box.add_child(_section_label("PLATFORMS"))
	for i: int in _def.platform_count():
		_list_box.add_child(_platform_row(i))

	var add_btn := Button.new()
	add_btn.text = "+ Add platform"
	add_btn.pressed.connect(_add_platform)
	_list_box.add_child(add_btn)

	# Blast bounds.
	_list_box.add_child(_section_label("BLAST BOUNDS"))
	_blast_fields.clear()
	_list_box.add_child(_vec_row("Min", _def.blast_min, _set_blast_min, _blast_fields))
	_list_box.add_child(_vec_row("Max", _def.blast_max, _set_blast_max, _blast_fields))

	# Top respawn.
	_list_box.add_child(_section_label("TOP RESPAWN"))
	_respawn_fields.clear()
	_list_box.add_child(_vec_row("Point", _def.respawn_center, _set_respawn, _respawn_fields))


## One platform's editable row: center X/Y, half-W/half-H, pass-through toggle, select + delete.
func _platform_row(i: int) -> Control:
	var row := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.16, 0.18, 0.24) if i == _selected else Color(0.11, 0.12, 0.16)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(8)
	row.add_theme_stylebox_override("panel", sb)

	var col := VBoxContainer.new()
	row.add_child(col)

	var header := HBoxContainer.new()
	var sel := Button.new()
	sel.text = "Platform %d%s" % [i, "  (soft)" if _def.is_pass_through(i) else ""]
	sel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sel.pressed.connect(func() -> void:
		_selected = i
		_rebuild_list()
		_preview.queue_redraw())
	header.add_child(sel)
	var del := Button.new()
	del.text = "✕"
	del.pressed.connect(func() -> void: _remove_platform(i))
	header.add_child(del)
	col.add_child(header)

	var rect: Vector4 = _def.platforms[i]
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_child(_mini_label("X"))
	grid.add_child(_platform_spin(rect.x, func(v: float) -> void: _set_platform_component(i, 0, v)))
	grid.add_child(_mini_label("Y"))
	grid.add_child(_platform_spin(rect.y, func(v: float) -> void: _set_platform_component(i, 1, v)))
	grid.add_child(_mini_label("HW"))
	grid.add_child(_platform_spin(rect.z, func(v: float) -> void: _set_platform_component(i, 2, v)))
	grid.add_child(_mini_label("HH"))
	grid.add_child(_platform_spin(rect.w, func(v: float) -> void: _set_platform_component(i, 3, v)))
	col.add_child(grid)

	var soft := CheckBox.new()
	soft.text = "Pass-through (soft)"
	soft.button_pressed = _def.is_pass_through(i)
	soft.toggled.connect(func(on: bool) -> void:
		while _def.pass_through.size() <= i:
			_def.pass_through.append(false)
		_def.pass_through[i] = on
		_rebuild_list()
		_preview.queue_redraw())
	col.add_child(soft)
	return row


func _set_platform_component(i: int, comp: int, v: float) -> void:
	if i < 0 or i >= _def.platforms.size():
		return
	var r: Vector4 = _def.platforms[i]
	match comp:
		0: r.x = v
		1: r.y = v
		2: r.z = maxf(v, 0.2)
		3: r.w = maxf(v, 0.1)
	_def.platforms[i] = r
	if _preview != null:
		_preview.queue_redraw()


## Named blast/respawn setters (so the _vec_row callbacks are plain Callables, not multi-statement
## lambdas mid-argument-list — which the GDScript parser handles ambiguously).
func _set_blast_min(v: Vector2) -> void:
	if _def != null:
		_def.blast_min = v
		_preview.queue_redraw()


func _set_blast_max(v: Vector2) -> void:
	if _def != null:
		_def.blast_max = v
		_preview.queue_redraw()


func _set_respawn(v: Vector2) -> void:
	if _def != null:
		_def.respawn_center = v
		_preview.queue_redraw()


func _add_platform() -> void:
	_def.platforms.append(Vector4(0.0, 6.0, 2.5, 0.4))
	_def.pass_through.append(true)
	_selected = _def.platforms.size() - 1
	_rebuild_list()
	_preview.queue_redraw()


func _remove_platform(i: int) -> void:
	if i < 0 or i >= _def.platforms.size():
		return
	_def.platforms.remove_at(i)
	if i < _def.pass_through.size():
		_def.pass_through.remove_at(i)
	_selected = -1
	_rebuild_list()
	_preview.queue_redraw()


# ---------------------------------------------------------------------------
# XY preview (a top-down render of the stage plane: platforms + blast box + respawn)
# ---------------------------------------------------------------------------

func _draw_preview() -> void:
	if _def == null or _preview == null:
		return
	var size: Vector2 = _preview.size
	_preview.draw_rect(Rect2(Vector2.ZERO, size), Color(0.05, 0.06, 0.09))
	# World→screen: fit the blast box into the preview with a margin, flipping Y (world +Y is up).
	var wmin: Vector2 = _def.blast_min
	var wmax: Vector2 = _def.blast_max
	var span: Vector2 = (wmax - wmin)
	if span.x <= 0.0 or span.y <= 0.0:
		return
	var margin: float = 24.0
	var scale: float = minf((size.x - margin * 2.0) / span.x, (size.y - margin * 2.0) / span.y)
	var origin := Vector2(margin, margin)

	var to_screen := func(wx: float, wy: float) -> Vector2:
		return origin + Vector2((wx - wmin.x) * scale, (wmax.y - wy) * scale)

	# Blast box outline. wmax.y maps to the TOP-LEFT screen corner (Y is flipped); wmin.x is the left.
	var box_tl: Vector2 = to_screen.call(wmin.x, wmax.y)
	var box_br: Vector2 = to_screen.call(wmax.x, wmin.y)
	_preview.draw_rect(Rect2(box_tl, box_br - box_tl), Color(0.9, 0.3, 0.25), false, 2.0)

	# Platforms.
	for i: int in _def.platform_count():
		var r: Vector4 = _def.platforms[i]
		var p_tl: Vector2 = to_screen.call(r.x - r.z, r.y + r.w)
		var p_br: Vector2 = to_screen.call(r.x + r.z, r.y - r.w)
		var rect := Rect2(p_tl, p_br - p_tl)
		var col: Color = Color(0.45, 0.5, 0.62) if _def.is_pass_through(i) else Color(0.3, 0.36, 0.5)
		if i == _selected:
			col = Color(1.0, 0.7, 0.3)
		_preview.draw_rect(rect, col)

	# Respawn marker.
	var rp: Vector2 = to_screen.call(_def.respawn_center.x, _def.respawn_center.y)
	_preview.draw_circle(rp, 6.0, Color(0.4, 0.9, 1.0))


# ---------------------------------------------------------------------------
# Save
# ---------------------------------------------------------------------------

func _on_save_pressed() -> void:
	if _def == null:
		return
	# Keep the two parallel arrays the same length before persisting.
	while _def.pass_through.size() < _def.platforms.size():
		_def.pass_through.append(false)
	var path: String = IBStageLibrary.stage_def_path(_def.id)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = ResourceSaver.save(_def, path)
	if err != OK:
		_set_status("Save failed (error %d). Project files may be read-only." % err, false)
		return
	IBStageLibrary.reload()
	_populate_stages()
	_load_stage(_def.id)
	_set_status("Saved to core ✓", true)


# ---------------------------------------------------------------------------
# Small widgets / helpers
# ---------------------------------------------------------------------------

func _section_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", Color(0.7, 0.78, 0.95))
	return l


func _platform_spin(value: float, on_change: Callable) -> SpinBox:
	var sb := SpinBox.new()
	sb.min_value = -40.0
	sb.max_value = 40.0
	sb.step = 0.5
	sb.value = value
	sb.custom_minimum_size = Vector2(70.0, 0.0)
	sb.value_changed.connect(func(v: float) -> void: on_change.call(v))
	return sb


## A labelled X/Y pair of spinboxes bound to a Vector2; appends the two SpinBoxes to `out` (so the
## caller can reach them) and reports the combined Vector2 on any change.
func _vec_row(label: String, value: Vector2, on_change: Callable, out: Array[SpinBox]) -> Control:
	var row := HBoxContainer.new()
	row.add_child(_mini_label(label))
	var x := SpinBox.new()
	x.min_value = -60.0
	x.max_value = 60.0
	x.step = 0.5
	x.value = value.x
	out.append(x)
	row.add_child(x)
	var y := SpinBox.new()
	y.min_value = -60.0
	y.max_value = 60.0
	y.step = 0.5
	y.value = value.y
	out.append(y)
	row.add_child(y)
	x.value_changed.connect(func(_v: float) -> void: on_change.call(Vector2(x.value, y.value)))
	y.value_changed.connect(func(_v: float) -> void: on_change.call(Vector2(x.value, y.value)))
	return row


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
	# Embedded, Esc is routed by the host menu's handle_back(); only the standalone overlay handles Esc.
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
