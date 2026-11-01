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

signal closed

## When true the editor is mounted inside the EditorTabHost (the "Map Editor" tab) rather than as a
## stand-alone overlay: it drops the dimmed backdrop / inset frame / own Close button (the host owns
## the chrome) and fills its tab. Set by the host before add_child() so _ready() / _build_ui() see it.
var embedded: bool = false

const MapValidation = preload("res://icons_td/scripts/util/td_map_validation.gd")

var _saved_snapshot: Dictionary = {}
var _discard_dialog: StyledConfirmDialog = null
var _sidebars: Array[CollapsiblePanel] = []
var _compact_layout: bool = false

var _host: Node = null
var _def: TDMapDef = null

# Live edit state.
var _path_set: Dictionary = {}          # "x,y" → true
var _path_dirty: bool = false
var _orig_path: Array[Vector2i] = []
var _path_warn: bool = false
var _tex_resolved: Dictionary = {}      # "x,y" → Texture2D (for the grid)

# The active texture chosen via the file dialog (the editor owns the dialog; the panel owns the
# tool + paint color).
var _tex_path: String = ""
var _tex: Texture2D = null

# Widgets.
var _map_opt: OptionButton = null
var _grid: TDMapGrid = null
## The left-hand tools sidebar (paint tool, colors, textures, map settings).
var _tools: TDMapToolsPanel = null
## The right-hand wave editor (creep faction + per-wave creep groups).
var _wave_editor: TDWaveEditorPanel = null
var _status: Label = null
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
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	resized.connect(_adapt_layout)
	_adapt_layout.call_deferred()
	_populate_maps()
	var levels: Array[TDMapDef] = TDLevelLibrary.get_levels()
	if not levels.is_empty():
		_load_map(levels[0].id)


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

	# Left: the tools sidebar (its own widget). Painting + texture + resize route back through signals.
	_tools = TDMapToolsPanel.new()
	_tools.texture_requested.connect(_open_texture_dialog)
	_tools.grid_resize_requested.connect(_resize_grid)
	_tools.name_changed.connect(_on_name_changed)
	body.add_child(_tools)

	# Middle: the grid.
	body.add_child(_grid)

	# Right: the wave editor (creep faction + per-wave creep groups).
	_wave_editor = TDWaveEditorPanel.new()
	body.add_child(_wave_editor)

	# Both sidebars fold to slim slices (see CollapsiblePanel) — together they pin 620 px of
	# width, and the grid is what an editor session actually needs room for.
	_sidebars.assign([CollapsiblePanel.wrap(_tools, true), CollapsiblePanel.wrap(_wave_editor, false)])
	for index in 2:
		var selected: int = index
		_sidebars[index]._toggle.pressed.connect(func() -> void:
			if minf(size.x,get_viewport_rect().size.x) < 700 and not _sidebars[selected].is_collapsed():
				_sidebars[1-selected].set_collapsed(true))


## Builds the editor's outer container and returns the node the content VBox should be parented to.
## Embedded (inside the EditorTabHost tab) it's a plain full-rect panel; standalone it keeps the
## dimmed backdrop + inset, rounded frame that made it read as a floating overlay.
func _build_chrome() -> Control:
	if embedded:
		var panel := PanelContainer.new()
		panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var esb := StyleBoxFlat.new()
		esb.bg_color = Color(0.09, 0.10, 0.13, 1.0)
		esb.set_content_margin_all(14)
		panel.add_theme_stylebox_override("panel", esb)
		add_child(panel)
		return panel

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.04, 0.05, 0.07, 0.92)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)

	var frame := PanelContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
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
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 16
	frame.offset_top = 16
	frame.offset_right = -16
	frame.offset_bottom = -16
	return frame


func _build_top_bar() -> Control:
	var bar := HFlowContainer.new()
	bar.add_theme_constant_override("h_separation", 10)
	bar.add_theme_constant_override("v_separation", 8)

	var title := EditorWidgets.title_label("MAP EDITOR", Color("#3FE0B0"))
	title.custom_minimum_size = Vector2(220,56)
	bar.add_child(title)

	var map_caption := _mini_label("Map:")
	map_caption.custom_minimum_size.x = 56
	bar.add_child(map_caption)
	_map_opt = ThemedDropdown.make(&"td_menu")
	_map_opt.custom_minimum_size = Vector2(220, 0)
	_map_opt.item_selected.connect(_on_map_selected)
	bar.add_child(_map_opt)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)

	_status = EditorWidgets.status_label()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size.x = 200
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
	preload("res://shared/ui/design/form_adapter.gd").apply.call_deferred(bar)
	return bar


# ---------------------------------------------------------------------------
# Map load / dropdown
# ---------------------------------------------------------------------------

## Renames the current map's dropdown entry to match the tools panel's Name field.
func _on_name_changed(text: String) -> void:
	if _map_opt != null:
		_map_opt.set_item_text(_map_opt.selected, text)

func _populate_maps() -> void:
	_map_opt.clear()
	for lvl: TDMapDef in TDLevelLibrary.get_levels():
		if not TDLevelLibrary.mod_id_for(lvl.id).is_empty():
			continue  # This editor writes core overrides; mod packages own their source maps.
		_map_opt.add_item(lvl.display_name)
		_map_opt.set_item_metadata(_map_opt.item_count - 1, lvl.id)


func _on_map_selected(idx: int) -> void:
	var next_id: StringName = _map_opt.get_item_metadata(idx)
	if _def != null:
		for i: int in _map_opt.item_count:
			if StringName(_map_opt.get_item_metadata(i)) == _def.id:
				_map_opt.select(i)
	request_document_change(func() -> void: _load_map(next_id))


func request_document_change(action: Callable) -> void:
	if not is_dirty():
		action.call()
		return
	if is_instance_valid(_discard_dialog):
		return
	_discard_dialog = StyledConfirmDialog.new()
	_discard_dialog.setup("Discard map changes?", "This map has unsaved edits.", "Discard", "Keep Editing")
	var dialog := _discard_dialog
	dialog.confirmed.connect(func() -> void:
		_discard_dialog = null
		dialog.queue_free()
		action.call())
	dialog.canceled.connect(func() -> void:
		_discard_dialog = null
		dialog.queue_free())
	get_viewport().add_child(dialog)
	dialog.popup()


func is_dirty() -> bool:
	return _def != null and _document_snapshot() != _saved_snapshot


func _document_snapshot() -> Dictionary:
	var state: Dictionary = MapValidation.snapshot(_def)
	state["painted_path"] = _path_set.duplicate()
	return state


func _adapt_layout() -> void:
	var available := minf(size.x,get_viewport_rect().size.x)
	if _wave_editor != null: _wave_editor.custom_minimum_size.x = clampf(available-112,240,340)
	if _tools != null: _tools.custom_minimum_size.x = clampf(available-112,240,280)
	var compact: bool = available < 1050.0
	if compact == _compact_layout:
		return
	_compact_layout = compact
	for sidebar: CollapsiblePanel in _sidebars:
		sidebar.set_collapsed(compact)


func _exit_tree() -> void:
	if is_instance_valid(_discard_dialog):
		_discard_dialog.queue_free()


func _load_map(level_id: StringName) -> void:
	var loaded: TDMapDef = TDLevelLibrary.get_map_def(level_id)
	if loaded == null:
		_set_status("Could not load map. Your current edits are still open.", false)
		return
	_def = loaded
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
	_grid.path_color = _def.path_color if _def.path_color.a > 0.0 else TDPalette.PATH
	_grid.tower_color = _def.tower_color if _def.tower_color.a > 0.0 else TDPalette.BUILD
	# Reflect settings into the tools panel.
	_tools.bind(_def, _grid)
	_tools.reflect()
	# Reflect the wave table + creep faction into the wave editor (normalizes legacy flat waves).
	if _wave_editor != null:
		_wave_editor.bind(_def)
	_refresh_path_markers()
	_set_status("")
	_grid.queue_redraw()
	_saved_snapshot = _document_snapshot()


# ---------------------------------------------------------------------------
# Painting
# ---------------------------------------------------------------------------

func _on_cell_painted(cell: Vector2i, button: int) -> void:
	var key: String = _key(cell)
	var add: bool = button == MOUSE_BUTTON_LEFT
	match _tools.tool:
		TDMapToolsPanel.Tool.PATH:
			if add:
				_path_set[key] = true
			else:
				_path_set.erase(key)
			_path_dirty = true
			_refresh_path_markers()
		TDMapToolsPanel.Tool.COLOR:
			if add:
				_def.cell_colors[key] = _tools.paint_color
			else:
				_def.cell_colors.erase(key)
		TDMapToolsPanel.Tool.TEXTURE:
			if add and _tex != null:
				_def.cell_textures[key] = _tex_path
				_tex_resolved[key] = _tex
			else:
				_def.cell_textures.erase(key)
				_tex_resolved.erase(key)
		TDMapToolsPanel.Tool.CLEAR:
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
	_tools.set_warning("⚠ Path is not a single connected lane — creeps may not walk it correctly." if _path_warn else "")


# ---------------------------------------------------------------------------
# Path ordering (set of painted cells → an ordered entry→exit lane)
# ---------------------------------------------------------------------------

## Traces the painted path cells into an ordered chain (entry → exit) via the pure TDPathTracer,
## recording _path_warn when the cells don't form a single connected lane.
func _order_path() -> Array[Vector2i]:
	# Repainting an unchanged lane must preserve its authored spawn-to-base direction.
	if _orig_path.size() == _path_set.size():
		var unchanged: bool = true
		for cell: Vector2i in _orig_path:
			if not _path_set.has(_key(cell)):
				unchanged = false
				break
		if unchanged:
			_path_warn = false
			return _orig_path.duplicate()
	var cells: Array[Vector2i] = []
	for k: Variant in _path_set:
		cells.append(_parse_key(String(k)))
	var result: Dictionary = TDPathTracer.trace(cells)
	_path_warn = bool(result["warn"])
	return result["ordered"]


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
	var result: Dictionary = save_to_path(TDLevelLibrary.map_def_path(_def.id))
	_set_status(String(result.message), bool(result.ok))
	if bool(result.ok):
		TDLevelLibrary.reload()
		_populate_maps()
		for i: int in _map_opt.item_count:
			if StringName(_map_opt.get_item_metadata(i)) == _def.id:
				_map_opt.select(i)


## Validate a copy and replace the destination only after its temporary resource is complete.
## Public so checks and alternate document destinations use the same write boundary.
func save_to_path(path: String) -> Dictionary:
	if _def == null:
		return {"ok": false, "message": "No map is loaded."}
	var candidate := _def.duplicate(true) as TDMapDef
	candidate.path = _order_path() if _path_dirty else _orig_path.duplicate()
	var errors: Array[String] = MapValidation.errors(candidate)
	if _path_dirty and _path_warn:
		errors.push_front("Paint one connected lane without branches or loops.")
	if not errors.is_empty():
		return {"ok": false, "message": "\n".join(errors)}
	if path.get_extension() != "tres":
		return {"ok": false, "message": "Map destination must be a .tres resource."}
	var err: int = DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if err != OK or not DirAccess.dir_exists_absolute(path.get_base_dir()):
		return {"ok": false, "message": "Could not open the destination folder (error %d)." % err}
	var temporary: String = path.get_basename() + ".saving.tres"
	err = ResourceSaver.save(candidate, temporary)
	if err == OK:
		err = DirAccess.rename_absolute(temporary, path)
	if err != OK:
		DirAccess.remove_absolute(temporary)
		return {"ok": false, "message": "Save failed (error %d). Your edits are still open." % err}
	_def.path = candidate.path.duplicate()
	_orig_path = candidate.path.duplicate()
	_path_dirty = false
	_saved_snapshot = _document_snapshot()
	return {"ok": true, "message": "Saved map ✓"}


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
	_tools.set_texture_label(path.get_file())
	if _tools.tool != TDMapToolsPanel.Tool.TEXTURE:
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


func _mini_label(text: String) -> Label:
	return EditorWidgets.mini_label(text)



func _set_status(text: String, ok: bool = true) -> void:
	EditorWidgets.set_status(_status, text, ok)



func _input(event: InputEvent) -> void:
	# Embedded, Esc is routed by the host menu's handle_back() (so it closes the whole tabbed editor),
	# exactly like the other menu sub-screens; only the standalone overlay handles its own Esc.
	if embedded:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_close_pressed()


func _on_close_pressed() -> void:
	request_document_change(_close_document)


func _close_document() -> void:
	closed.emit()
	var parent: Node = get_parent()
	if parent is CanvasLayer:
		parent.queue_free()
	else:
		queue_free()
