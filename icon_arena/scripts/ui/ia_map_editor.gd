## IAMapEditor — a dev-tool for editing Icon Arena arena maps and saving them to core.
##
## Mirrors TDMapEditor's drop-in pattern: a Map dropdown picks which arena to edit; the body edits the
## ground size, the box-cover obstacle list, the spawn points, the command-post markers, the default
## mode, and the default loadout. "Save to Core" writes the edited IAMapDef to
## icon_arena/data/maps/<id>.tres and reloads IAMapLibrary so the change is live.
##
## Works both as an EditorTabHost primary editor (embedded = true: the host owns the chrome / Close /
## Esc) and — via open_for(host) — as a stand-alone overlay on its own high CanvasLayer. The structure
## intentionally matches TDMapEditor so the two stay parallel.
class_name IAMapEditor
extends Control

signal closed

## Set by EditorTabHost before add_child(): drop our own backdrop / frame / Close button when embedded.
var embedded: bool = false

var _host: Node = null
var _def: IAMapDef = null

# Widgets.
var _map_opt: OptionButton = null
var _status: Label = null
var _name_edit: LineEdit = null
var _ground_x: SpinBox = null
var _ground_z: SpinBox = null
var _mode_opt: OptionButton = null
var _active_weapon_opt: OptionButton = null
var _holstered_weapon_opt: OptionButton = null
## Editable text lists (one entry per line) for the vector lists, kept simple for the bootstrap.
var _obstacles_edit: TextEdit = null
var _spawns_edit: TextEdit = null
var _posts_edit: TextEdit = null
var _flags_edit: TextEdit = null


static func open_for(host: Node) -> IAMapEditor:
	var editor := IAMapEditor.new()
	editor._host = host
	var layer := CanvasLayer.new()
	layer.name = "IAMapEditorLayer"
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
	var maps: Array[IAMapDef] = IAMapLibrary.get_maps()
	if not maps.is_empty():
		_load_map(maps[0].id)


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

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_child(scroll)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	scroll.add_child(body)

	# Name.
	_name_edit = LineEdit.new()
	_name_edit.custom_minimum_size = Vector2(280.0, 0.0)
	_name_edit.text_changed.connect(_on_name_changed)
	body.add_child(_labeled("Display name", _name_edit))

	# Ground size.
	_ground_x = _make_spin(10.0, 400.0, 1.0)
	_ground_z = _make_spin(10.0, 400.0, 1.0)
	var ground_row := HBoxContainer.new()
	ground_row.add_theme_constant_override("separation", 8)
	ground_row.add_child(_mini_label("X:"))
	ground_row.add_child(_ground_x)
	ground_row.add_child(_mini_label("Z:"))
	ground_row.add_child(_ground_z)
	body.add_child(_labeled("Ground size", ground_row))

	# Default mode.
	_mode_opt = ThemedDropdown.make(&"arena_menu")
	for mid: StringName in IAModeRegistry.mode_ids():
		_mode_opt.add_item(IAModeRegistry.display_name(mid))
		_mode_opt.set_item_metadata(_mode_opt.item_count - 1, mid)
	body.add_child(_labeled("Default mode", _mode_opt))

	# Default loadout (active + holstered weapon).
	_active_weapon_opt = _make_weapon_option()
	_holstered_weapon_opt = _make_weapon_option()
	body.add_child(_labeled("Loadout — active", _active_weapon_opt))
	body.add_child(_labeled("Loadout — holstered", _holstered_weapon_opt))

	# Vector lists (one "x,y,z" per line; obstacles add a size as "x,y,z|sx,sy,sz").
	_obstacles_edit = _make_text_area()
	body.add_child(_labeled_block("Obstacles (pos x,y,z | size sx,sy,sz — one per line)", _obstacles_edit))
	_spawns_edit = _make_text_area()
	body.add_child(_labeled_block("Spawns (x,y,z — first is the player; one per line)", _spawns_edit))
	_posts_edit = _make_text_area()
	body.add_child(_labeled_block("Command posts (x,y,z — one per line)", _posts_edit))
	_flags_edit = _make_text_area()
	body.add_child(_labeled_block("Flags (x,y,z — one per line)", _flags_edit))


## Builds the editor's outer container; returns the node the content VBox parents to. Matches
## TDMapEditor: embedded = a plain full-rect panel (host owns chrome); standalone = dimmed inset frame.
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
	title.text = "ICON ARENA — MAP EDITOR"
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color("#2ECC71"))
	bar.add_child(title)

	bar.add_child(_mini_label("Map:"))
	_map_opt = ThemedDropdown.make(&"arena_menu")
	_map_opt.custom_minimum_size = Vector2(220.0, 0.0)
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

	if not embedded:
		var close := Button.new()
		close.text = "Close (Esc)"
		close.pressed.connect(_on_close_pressed)
		bar.add_child(close)
	return bar


func _make_weapon_option() -> OptionButton:
	var opt: OptionButton = ThemedDropdown.make(&"arena_menu")
	for wid: StringName in IAWeaponLibrary.weapon_ids():
		opt.add_item(String(wid))
		opt.set_item_metadata(opt.item_count - 1, wid)
	return opt


# ---------------------------------------------------------------------------
# Map load / dropdown
# ---------------------------------------------------------------------------

func _on_name_changed(text: String) -> void:
	if _def != null:
		_def.display_name = text
	if _map_opt != null and _map_opt.selected >= 0:
		_map_opt.set_item_text(_map_opt.selected, text)


func _populate_maps() -> void:
	_map_opt.clear()
	for m: IAMapDef in IAMapLibrary.get_maps():
		_map_opt.add_item(m.display_name)
		_map_opt.set_item_metadata(_map_opt.item_count - 1, m.id)


func _on_map_selected(idx: int) -> void:
	_load_map(StringName(_map_opt.get_item_metadata(idx)))


func _load_map(map_id: StringName) -> void:
	_def = IAMapLibrary.get_map_def(map_id)
	if _def == null:
		return
	for i: int in _map_opt.item_count:
		if StringName(_map_opt.get_item_metadata(i)) == map_id:
			_map_opt.select(i)
			break
	_name_edit.text = _def.display_name
	_ground_x.value = _def.ground_size.x
	_ground_z.value = _def.ground_size.y
	_select_mode(_def.default_mode)
	_select_loadout()
	_obstacles_edit.text = _obstacles_to_text(_def.obstacles)
	_spawns_edit.text = _vectors_to_text(_def.spawns)
	_posts_edit.text = _vectors_to_text(_def.command_posts)
	_flags_edit.text = _vectors_to_text(_def.flags)
	_set_status("")


func _select_mode(mode_id: StringName) -> void:
	for i: int in _mode_opt.item_count:
		if StringName(_mode_opt.get_item_metadata(i)) == mode_id:
			_mode_opt.select(i)
			return
	_mode_opt.select(0)


func _select_loadout() -> void:
	var active_id: StringName = _def.default_loadout[0] if _def.default_loadout.size() > 0 else IAWeaponLibrary.RIFLE_ID
	var holster_id: StringName = _def.default_loadout[1] if _def.default_loadout.size() > 1 else IAWeaponLibrary.PISTOL_ID
	_select_weapon(_active_weapon_opt, active_id)
	_select_weapon(_holstered_weapon_opt, holster_id)


func _select_weapon(opt: OptionButton, weapon_id: StringName) -> void:
	for i: int in opt.item_count:
		if StringName(opt.get_item_metadata(i)) == weapon_id:
			opt.select(i)
			return
	opt.select(0)


# ---------------------------------------------------------------------------
# Save
# ---------------------------------------------------------------------------

func _on_save_pressed() -> void:
	if _def == null:
		return
	# Pull edits back into the def.
	_def.display_name = _name_edit.text
	_def.ground_size = Vector2(_ground_x.value, _ground_z.value)
	if _mode_opt.selected >= 0:
		_def.default_mode = StringName(_mode_opt.get_item_metadata(_mode_opt.selected))
	var loadout: Array[StringName] = []
	if _active_weapon_opt.selected >= 0:
		loadout.append(StringName(_active_weapon_opt.get_item_metadata(_active_weapon_opt.selected)))
	if _holstered_weapon_opt.selected >= 0:
		loadout.append(StringName(_holstered_weapon_opt.get_item_metadata(_holstered_weapon_opt.selected)))
	_def.default_loadout = loadout
	_def.obstacles = _text_to_obstacles(_obstacles_edit.text)
	_def.spawns = _text_to_vectors(_spawns_edit.text)
	_def.command_posts = _text_to_vectors(_posts_edit.text)
	_def.flags = _text_to_vectors(_flags_edit.text)

	var path: String = IAMapLibrary.map_def_path(_def.id)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = ResourceSaver.save(_def, path)
	if err != OK:
		_set_status("Save failed (error %d). Project files may be read-only." % err, false)
		return
	IAMapLibrary.reload()
	_populate_maps()
	_load_map(_def.id)
	_set_status("Saved to core ✓", true)


# ---------------------------------------------------------------------------
# Vector-list text <-> data
# ---------------------------------------------------------------------------

func _vectors_to_text(vecs: Array) -> String:
	var lines: PackedStringArray = PackedStringArray()
	for v: Variant in vecs:
		var vec: Vector3 = v
		lines.append("%s,%s,%s" % [_fmt(vec.x), _fmt(vec.y), _fmt(vec.z)])
	return "\n".join(lines)


func _text_to_vectors(text: String) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for raw: String in text.split("\n", false):
		var v: Vector3 = _parse_vec3(raw.strip_edges())
		if not is_nan(v.x):
			out.append(v)
	return out


func _obstacles_to_text(obstacles: Array) -> String:
	var lines: PackedStringArray = PackedStringArray()
	for o: Variant in obstacles:
		var spec: Dictionary = o
		var pos: Vector3 = spec.get("pos", Vector3.ZERO)
		var sz: Vector3 = spec.get("size", Vector3(2.0, 2.0, 2.0))
		lines.append("%s,%s,%s | %s,%s,%s" % [_fmt(pos.x), _fmt(pos.y), _fmt(pos.z), _fmt(sz.x), _fmt(sz.y), _fmt(sz.z)])
	return "\n".join(lines)


func _text_to_obstacles(text: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw: String in text.split("\n", false):
		var line: String = raw.strip_edges()
		if line == "":
			continue
		var parts: PackedStringArray = line.split("|")
		var pos: Vector3 = _parse_vec3(parts[0].strip_edges())
		if is_nan(pos.x):
			continue
		var sz: Vector3 = Vector3(2.0, 2.0, 2.0)
		if parts.size() > 1:
			var parsed: Vector3 = _parse_vec3(parts[1].strip_edges())
			if not is_nan(parsed.x):
				sz = parsed
		out.append({"pos": pos, "size": sz})
	return out


## Parse an "x,y,z" triple to a Vector3, or Vector3(NAN,...) when malformed.
func _parse_vec3(s: String) -> Vector3:
	var parts: PackedStringArray = s.split(",")
	if parts.size() != 3:
		return Vector3(NAN, NAN, NAN)
	return Vector3(float(parts[0]), float(parts[1]), float(parts[2]))


func _fmt(f: float) -> String:
	return String.num(f, 2)


# ---------------------------------------------------------------------------
# Small helpers / layout
# ---------------------------------------------------------------------------

func _labeled(text: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(200.0, 0.0)
	l.add_theme_color_override("font_color", Color(0.78, 0.82, 0.88))
	row.add_child(l)
	row.add_child(control)
	return row


func _labeled_block(text: String, control: Control) -> VBoxContainer:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", Color(0.78, 0.82, 0.88))
	col.add_child(l)
	col.add_child(control)
	return col


func _make_spin(lo: float, hi: float, step: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.custom_minimum_size = Vector2(110.0, 0.0)
	return s


func _make_text_area() -> TextEdit:
	var t := TextEdit.new()
	t.custom_minimum_size = Vector2(420.0, 90.0)
	return t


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
	# Embedded, Esc is routed by the host menu's handle_back(); only the standalone overlay self-handles.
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
