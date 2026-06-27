## ShipBuilderEditor — the procedural pirate-ship assembler, the ship analogue of the BlacksmithEditor.
## Pick a hull ARCHETYPE (sloop / schooner / brigantine / frigate / galleon), choose a rigging part per
## socket (masts / flags / figurehead / cannons / wheel / lantern), tint the sails and hull, preview the
## assembled ship live, then SAVE it. ShipAssembler builds the preview the SAME way the moored Boat does
## (WYSIWYG).
##
## DEV mode (the only mode this round): every part variety is offered and "Save to Core" writes a
## ShipBlueprint .tres under res://shared/data/ships/blueprints/ (immediately moorable + selectable). The
## player unlock / build economy is a later phase (a crafting_mode flag, mirroring BlacksmithEditor).
##
## Opened as a self-freeing CanvasLayer overlay via open_for(), like the other dev editors.
class_name ShipBuilderEditor
extends Control

signal closed

const CORE_BLUEPRINTS_DIR: String = "res://shared/data/ships/blueprints/"

## Orbit-preview tuning (mirrors BlacksmithEditor).
const ORBIT_SENS: float = 0.01
const PITCH_MIN: float = -1.4
const PITCH_MAX: float = 1.4
const ZOOM_STEP: float = 0.88

const NONE_ID: String = ""

## The two dev tabs: BUILD authors a blueprint; SOCKETS nudges the selected hull's rigging mount points.
enum Mode { BUILD, SOCKETS }

# ── Working state ───────────────────────────────────────────────────────────────────────────────────
var _mode: int = Mode.BUILD
var _hull: ShipHull = null
## socket_id(String) -> chosen part_id(String) ("" = none).
var _selection: Dictionary = {}
var _name: String = ""
var _sail_color: Color = Color(0.93, 0.90, 0.82)
var _hull_color: Color = Color(0.46, 0.33, 0.20)
var _tint_hull: bool = false

# ── Sockets-tab state ───────────────────────────────────────────────────────────────────────────────
var _socket_id: String = ""
## spin key(String) -> SpinBox.
var _socket_spins: Dictionary = {}
var _socket_loading: bool = false

# ── Preview ─────────────────────────────────────────────────────────────────────────────────────────
var _viewport: SubViewport = null
var _cam: Camera3D = null
var _world_root: Node3D = null
var _yaw: float = 0.6
var _pitch: float = -0.2
var _distance: float = 3.0
var _focus: Vector3 = Vector3.ZERO

# ── UI refs ─────────────────────────────────────────────────────────────────────────────────────────
var _hull_list: ItemList = null
var _stats_label: Label = null
var _socket_box: VBoxContainer = null
var _socket_options: Dictionary = {}   ## socket_id(String) -> OptionButton
var _socket_ids_for: Dictionary = {}    ## socket_id(String) -> Array[String] (part ids in dropdown order)
var _name_input: LineEdit = null
var _status: Label = null
var _build_panel: VBoxContainer = null
var _sockets_panel: VBoxContainer = null
var _socket_picker: OptionButton = null
var _mode_build_btn: Button = null
var _mode_sockets_btn: Button = null


# ── Lifecycle ─────────────────────────────────────────────────────────────────────────────────────

## Opens the editor as a high CanvasLayer overlay over `host` (host paused), like the other dev editors.
static func open_for(host: Node) -> ShipBuilderEditor:
	var editor: ShipBuilderEditor = (load("res://shared/ui/ship_builder/ship_builder_editor.tscn") as PackedScene).instantiate() as ShipBuilderEditor
	var layer := CanvasLayer.new()
	layer.name = "ShipBuilderEditorLayer"
	layer.layer = 200
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.add_child(editor)
	host.get_viewport().add_child(layer)
	return editor


func _ready() -> void:
	_build_ui()
	var hulls: Array[ShipHull] = ShipRegistry.all_hulls()
	if not hulls.is_empty():
		_hull_list.select(0)
		_select_hull(hulls[0])
	else:
		_set_status("No ship hulls found under %s." % ShipRegistry.HULLS_DIR, false)


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_on_close()


# ── UI construction ───────────────────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.05, 0.05, 0.08, 0.6)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var frame := PanelContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 24
	frame.offset_top = 24
	frame.offset_right = -24
	frame.offset_bottom = -24
	MenuStyle.apply_popup_panel(frame)
	add_child(frame)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	frame.add_child(root)

	root.add_child(_build_top_bar())
	root.add_child(HSeparator.new())

	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)
	body.add_child(_build_left_panel())
	body.add_child(_build_preview_panel())
	body.add_child(_build_controls_panel())


func _build_top_bar() -> Control:
	var bar := HBoxContainer.new()
	var title := Label.new()
	MenuStyle.style_heading(title, "SHIP BUILDER", 26)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(title)

	# Dev tab toggle: Build (blueprint) | Sockets (nudge mount points).
	_mode_build_btn = Button.new()
	_mode_build_btn.text = "Build"
	_mode_build_btn.toggle_mode = true
	_mode_build_btn.button_pressed = true
	_mode_build_btn.pressed.connect(_on_mode_pressed.bind(Mode.BUILD))
	bar.add_child(_mode_build_btn)
	_mode_sockets_btn = Button.new()
	_mode_sockets_btn.text = "Sockets"
	_mode_sockets_btn.toggle_mode = true
	_mode_sockets_btn.pressed.connect(_on_mode_pressed.bind(Mode.SOCKETS))
	bar.add_child(_mode_sockets_btn)

	var close_btn := Button.new()
	close_btn.text = "Close"
	MenuStyle.style_back_button(close_btn)
	close_btn.pressed.connect(_on_close)
	bar.add_child(close_btn)
	return bar


func _on_mode_pressed(mode: int) -> void:
	_mode = mode
	_mode_build_btn.button_pressed = mode == Mode.BUILD
	_mode_sockets_btn.button_pressed = mode == Mode.SOCKETS
	if _build_panel != null:
		_build_panel.visible = mode == Mode.BUILD
	if _sockets_panel != null:
		_sockets_panel.visible = mode == Mode.SOCKETS
	if mode == Mode.SOCKETS:
		_refresh_socket_picker()
	_build_preview()


func _build_left_panel() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(220, 0)
	var lbl := Label.new()
	lbl.text = "Hull archetype"
	col.add_child(lbl)
	_hull_list = ItemList.new()
	_hull_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for h: ShipHull in ShipRegistry.all_hulls():
		_hull_list.add_item(h.display_name)
	_hull_list.item_selected.connect(_on_hull_selected)
	col.add_child(_hull_list)

	_stats_label = Label.new()
	_stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stats_label.add_theme_font_size_override("font_size", 12)
	_stats_label.add_theme_color_override("font_color", Color(0.7, 0.74, 0.82))
	col.add_child(_stats_label)
	return col


func _build_preview_panel() -> Control:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_stretch_ratio = 1.6

	var frame := PanelContainer.new()
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(frame)

	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	svc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	svc.gui_input.connect(_on_viewer_input)
	frame.add_child(svc)

	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = false
	_viewport.msaa_3d = Viewport.MSAA_2X
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	svc.add_child(_viewport)

	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.16, 0.22, 0.30)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.54, 0.6)
	env.ambient_light_energy = 1.0
	we.environment = env
	_viewport.add_child(we)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-45.0, 40.0, 0.0)
	key.light_energy = 1.15
	_viewport.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20.0, -130.0, 0.0)
	fill.light_energy = 0.45
	_viewport.add_child(fill)

	_cam = Camera3D.new()
	_cam.fov = 45.0
	_cam.current = true
	_viewport.add_child(_cam)

	_world_root = Node3D.new()
	_world_root.name = "PreviewRoot"
	_viewport.add_child(_world_root)

	var hint := Label.new()
	hint.text = "Drag to orbit · wheel to zoom"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.55, 0.55, 0.62))
	col.add_child(hint)
	return col


func _build_controls_panel() -> Control:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(320, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col)

	_build_panel = _build_blueprint_panel()
	col.add_child(_build_panel)
	_sockets_panel = _build_sockets_panel()
	_sockets_panel.visible = false
	col.add_child(_sockets_panel)

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_status)
	return scroll


## The BUILD tab: rigging pickers + colours + name + Save-to-Core (blueprint authoring).
func _build_blueprint_panel() -> VBoxContainer:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var rig_lbl := Label.new()
	rig_lbl.text = "Rigging"
	col.add_child(rig_lbl)
	_socket_box = VBoxContainer.new()
	_socket_box.add_theme_constant_override("separation", 6)
	col.add_child(_socket_box)

	col.add_child(HSeparator.new())

	var colour_lbl := Label.new()
	colour_lbl.text = "Colours"
	col.add_child(colour_lbl)

	var sail_row := HBoxContainer.new()
	var sail_caption := Label.new()
	sail_caption.text = "Sails"
	sail_caption.custom_minimum_size = Vector2(110, 0)
	sail_row.add_child(sail_caption)
	var sail_picker := ColorPickerButton.new()
	sail_picker.custom_minimum_size = Vector2(0, 28)
	sail_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sail_picker.color = _sail_color
	sail_picker.color_changed.connect(_on_sail_color_changed)
	sail_row.add_child(sail_picker)
	col.add_child(sail_row)

	var tint_check := CheckBox.new()
	tint_check.text = "Tint hull"
	tint_check.button_pressed = _tint_hull
	tint_check.toggled.connect(_on_tint_hull_toggled)
	col.add_child(tint_check)

	var hull_row := HBoxContainer.new()
	var hull_caption := Label.new()
	hull_caption.text = "Hull"
	hull_caption.custom_minimum_size = Vector2(110, 0)
	hull_row.add_child(hull_caption)
	var hull_picker := ColorPickerButton.new()
	hull_picker.custom_minimum_size = Vector2(0, 28)
	hull_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hull_picker.color = _hull_color
	hull_picker.color_changed.connect(_on_hull_color_changed)
	hull_row.add_child(hull_picker)
	col.add_child(hull_row)

	col.add_child(HSeparator.new())

	var name_lbl := Label.new()
	name_lbl.text = "Ship name"
	col.add_child(name_lbl)
	_name_input = LineEdit.new()
	_name_input.placeholder_text = "My Galleon"
	_name_input.text_changed.connect(func(t: String) -> void: _name = t)
	col.add_child(_name_input)

	var save_btn := Button.new()
	save_btn.text = "Save to Core"
	MenuStyle.style_start_button(save_btn)
	save_btn.pressed.connect(_save_core)
	col.add_child(save_btn)
	return col


## The SOCKETS tab: pick a socket on the current hull and nudge its position / rotation / scale, then
## save the hull back to its .tres. This is what defines where rigging mounts on each archetype — and the
## hook for modders adding new hull archetypes. The preview shows the hull FULLY rigged so every mount is
## visible as you dial it in.
func _build_sockets_panel() -> VBoxContainer:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var lbl := Label.new()
	lbl.text = "Socket"
	col.add_child(lbl)
	_socket_picker = OptionButton.new()
	_socket_picker.item_selected.connect(_on_socket_picked)
	col.add_child(_socket_picker)

	var hint := Label.new()
	hint.text = "Along: stern↔bow · Across: port↔starboard · Up: keel↔mast"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.6, 0.62, 0.7))
	col.add_child(hint)

	col.add_child(_socket_spin_row("Position", "along", "across", "up", -1.2, 1.2, 0.01))
	col.add_child(_socket_spin_row("Rotation", "pitch", "yaw", "roll", -180.0, 180.0, 1.0))

	var scale_row := HBoxContainer.new()
	var scale_cap := Label.new()
	scale_cap.text = "Scale"
	scale_cap.custom_minimum_size = Vector2(70, 0)
	scale_row.add_child(scale_cap)
	scale_row.add_child(_make_socket_spin("scale", 0.1, 4.0, 0.05))
	col.add_child(scale_row)

	var save_hull_btn := Button.new()
	save_hull_btn.text = "Save Hull to Core"
	MenuStyle.style_start_button(save_hull_btn)
	save_hull_btn.pressed.connect(_save_hull)
	col.add_child(save_hull_btn)
	return col


## A labelled 3-axis spinbox row (e.g. Position along/across/up), each spin keyed for load/read.
func _socket_spin_row(label: String, ka: String, kb: String, kc: String, lo: float, hi: float, step: float) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var cap := Label.new()
	cap.text = label
	cap.custom_minimum_size = Vector2(70, 0)
	row.add_child(cap)
	row.add_child(_make_socket_spin(ka, lo, hi, step))
	row.add_child(_make_socket_spin(kb, lo, hi, step))
	row.add_child(_make_socket_spin(kc, lo, hi, step))
	return row


func _make_socket_spin(key: String, lo: float, hi: float, step: float) -> SpinBox:
	var spin := SpinBox.new()
	spin.min_value = lo
	spin.max_value = hi
	spin.step = step
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin.value_changed.connect(_on_socket_spin_changed)
	_socket_spins[key] = spin
	return spin


# ── Hull + socket selection ─────────────────────────────────────────────────────────────────────

func _on_hull_selected(index: int) -> void:
	var hulls: Array[ShipHull] = ShipRegistry.all_hulls()
	if index >= 0 and index < hulls.size():
		_select_hull(hulls[index])


## Rebuilds the per-socket pickers for `hull`, defaulting each to its first matching part, then previews.
func _select_hull(hull: ShipHull) -> void:
	_hull = hull
	_selection.clear()
	for child: Node in _socket_box.get_children():
		child.queue_free()
	_socket_options.clear()
	_socket_ids_for.clear()

	for socket_id: String in hull.ordered_socket_ids():
		_build_socket_row(socket_id)

	_refresh_socket_picker()
	_update_stats()
	_build_preview()


func _build_socket_row(socket_id: String) -> void:
	var socket_class: String = _hull.socket_class(socket_id)
	var row := VBoxContainer.new()
	var lbl := Label.new()
	lbl.text = "%s  (%s)" % [_socket_caption(socket_id), socket_class]
	lbl.add_theme_font_size_override("font_size", 13)
	row.add_child(lbl)

	var opt := OptionButton.new()
	var ids: Array[String] = []
	# Rigging is optional decoration — every socket can be left empty.
	opt.add_item("None")
	ids.append(NONE_ID)
	for part: ShipPart in ShipRegistry.parts_for_class(socket_class):
		opt.add_item(part.display_name)
		ids.append(String(part.id))

	# Default to the first real part (index 1) so a freshly-picked archetype previews fully rigged.
	var default_index: int = 1 if ids.size() > 1 else 0
	opt.select(default_index)
	_selection[socket_id] = ids[default_index]
	opt.item_selected.connect(_on_socket_changed.bind(socket_id))
	_socket_options[socket_id] = opt
	_socket_ids_for[socket_id] = ids
	row.add_child(opt)
	_socket_box.add_child(row)


func _on_socket_changed(index: int, socket_id: String) -> void:
	var ids: Array = _socket_ids_for.get(socket_id, [])
	if index >= 0 and index < ids.size():
		_selection[socket_id] = ids[index]
	_build_preview()


## Turns "mast_fore" → "Mast Fore" for the picker label.
func _socket_caption(socket_id: String) -> String:
	return socket_id.replace("_", " ").capitalize()


func _update_stats() -> void:
	if _stats_label == null or _hull == null:
		return
	_stats_label.text = "Masts: %d\nHull HP: %d\nStorage: %d\nLength: %.0f" % [
		_hull.mast_count, _hull.base_hp, _hull.storage_capacity, _hull.hull_length]


# ── Colour controls ──────────────────────────────────────────────────────────────────────────────

func _on_sail_color_changed(c: Color) -> void:
	_sail_color = c
	_build_preview()


func _on_hull_color_changed(c: Color) -> void:
	_hull_color = c
	if _tint_hull:
		_build_preview()


func _on_tint_hull_toggled(on: bool) -> void:
	_tint_hull = on
	_build_preview()


# ── Preview ────────────────────────────────────────────────────────────────────────────────────────

func _build_preview() -> void:
	if _world_root == null or _hull == null:
		return
	for child: Node in _world_root.get_children():
		child.queue_free()
	var bp: ShipBlueprint = _full_rig_blueprint(&"__preview") if _mode == Mode.SOCKETS else _working_blueprint(&"__preview")
	var root: Node3D = ShipAssembler.assemble(bp)
	if root != null:
		_world_root.add_child(root)
	_frame_camera()


## A blueprint that fills EVERY socket with its first matching part — the SOCKETS-tab preview, so every
## mount point is visible while nudging. Uses the current colours.
func _full_rig_blueprint(id: StringName) -> ShipBlueprint:
	var bp := ShipBlueprint.new()
	bp.id = id
	bp.hull_id = _hull.id
	var parts: Dictionary = {}
	for socket_id: String in _hull.ordered_socket_ids():
		var matches: Array[ShipPart] = ShipRegistry.parts_for_class(_hull.socket_class(socket_id))
		if not matches.is_empty():
			parts[socket_id] = String(matches[0].id)
	bp.parts = parts
	bp.tint_hull = _tint_hull
	bp.hull_color = _hull_color
	bp.sail_color = _sail_color
	return bp


# ── Sockets tab ──────────────────────────────────────────────────────────────────────────────────

func _refresh_socket_picker() -> void:
	if _socket_picker == null or _hull == null:
		return
	_socket_picker.clear()
	for socket_id: String in _hull.ordered_socket_ids():
		_socket_picker.add_item(_socket_caption(socket_id))
	var ids: Array[String] = _hull.ordered_socket_ids()
	if ids.is_empty():
		_socket_id = ""
		return
	_socket_picker.select(0)
	_socket_id = ids[0]
	_load_socket_into_spins()


func _on_socket_picked(index: int) -> void:
	var ids: Array[String] = _hull.ordered_socket_ids()
	if index >= 0 and index < ids.size():
		_socket_id = ids[index]
		_load_socket_into_spins()


func _load_socket_into_spins() -> void:
	if _hull == null or _socket_id == "":
		return
	var o: Dictionary = _hull.get_socket_offset(_socket_id)
	_socket_loading = true
	(_socket_spins["along"] as SpinBox).value = o["along"]
	(_socket_spins["across"] as SpinBox).value = o["across"]
	(_socket_spins["up"] as SpinBox).value = o["up"]
	(_socket_spins["pitch"] as SpinBox).value = o["pitch_deg"]
	(_socket_spins["yaw"] as SpinBox).value = o["yaw_deg"]
	(_socket_spins["roll"] as SpinBox).value = o["roll_deg"]
	(_socket_spins["scale"] as SpinBox).value = o["scale"]
	_socket_loading = false


func _on_socket_spin_changed(_v: float) -> void:
	if _socket_loading or _hull == null or _socket_id == "":
		return
	_hull.set_socket_offset(_socket_id,
		(_socket_spins["along"] as SpinBox).value,
		(_socket_spins["across"] as SpinBox).value,
		(_socket_spins["up"] as SpinBox).value,
		(_socket_spins["pitch"] as SpinBox).value,
		(_socket_spins["yaw"] as SpinBox).value,
		(_socket_spins["roll"] as SpinBox).value,
		(_socket_spins["scale"] as SpinBox).value)
	_build_preview()


## Writes the (live-edited) hull back to its source .tres, so the nudged socket offsets become the
## archetype's defaults for every ship built on it.
func _save_hull() -> void:
	if _hull == null:
		_set_status("Select a hull first.", false)
		return
	var path: String = _hull.resource_path
	if path == "":
		_set_status("This hull has no source path to save to.", false)
		return
	var err: int = ResourceSaver.save(_hull, path)
	if err != OK:
		_set_status("Save hull failed (error %d). Project files may be read-only." % err, false)
		push_warning("ShipBuilderEditor: save hull failed (error %d) for %s" % [err, path])
		return
	_set_status("Saved hull sockets → %s" % path.get_file(), true)


## A transient blueprint from the current hull + selection + colours (the preview + save source).
func _working_blueprint(id: StringName) -> ShipBlueprint:
	var bp := ShipBlueprint.new()
	bp.id = id
	bp.display_name = _name.strip_edges()
	bp.hull_id = _hull.id
	var parts: Dictionary = {}
	for socket_id: Variant in _selection:
		var pid: String = str(_selection[socket_id])
		if pid != NONE_ID:
			parts[String(socket_id)] = pid
	bp.parts = parts
	bp.tint_hull = _tint_hull
	bp.hull_color = _hull_color
	bp.sail_color = _sail_color
	return bp


func _frame_camera() -> void:
	var aabb: AABB = GlbLibrary.merged_aabb(_world_root)
	_focus = aabb.get_center()
	var diag: float = aabb.size.length()
	_distance = maxf(0.5, diag * 1.6)
	_update_camera()


func _update_camera() -> void:
	if _cam == null:
		return
	var basis: Basis = Basis.from_euler(Vector3(_pitch, _yaw, 0.0))
	_cam.position = _focus + basis * Vector3(0.0, 0.0, _distance)
	_cam.look_at(_focus, Vector3.UP)
	_cam.near = maxf(0.01, _distance * 0.01)
	_cam.far = _distance * 4.0 + 100.0


func _on_viewer_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_distance = maxf(0.3, _distance * ZOOM_STEP)
			_update_camera()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_distance = _distance / ZOOM_STEP
			_update_camera()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_yaw -= mm.relative.x * ORBIT_SENS
			_pitch = clampf(_pitch - mm.relative.y * ORBIT_SENS, PITCH_MIN, PITCH_MAX)
			_update_camera()


# ── Save (dev) ─────────────────────────────────────────────────────────────────────────────────────

func _save_core() -> void:
	if _hull == null:
		_set_status("Select a hull archetype first.", false)
		return
	if _name.strip_edges() == "":
		_set_status("Enter a ship name before saving.", false)
		return
	var id: String = _sanitized_id()
	var path: String = CORE_BLUEPRINTS_DIR + id + ".tres"
	DirAccess.make_dir_recursive_absolute(CORE_BLUEPRINTS_DIR)
	var bp: ShipBlueprint = _working_blueprint(StringName(id))
	var err: int = ResourceSaver.save(bp, path)
	if err != OK:
		_set_status("Save to core failed (error %d). Project files may be read-only." % err, false)
		push_warning("ShipBuilderEditor: save to core failed (error %d) for %s" % [err, id])
		return
	ShipRegistry.reload()
	_set_status("Saved ship '%s' → %s" % [_name.strip_edges(), path.get_file()], true)


func _sanitized_id() -> String:
	var base: String = _name.strip_edges().to_lower()
	var out: String = ""
	for c: String in base:
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9"):
			out += c
		elif c == " " or c == "-" or c == "_":
			out += "_"
	if out == "":
		out = "ship"
	return "ship_custom_" + out


func _set_status(text: String, ok: bool) -> void:
	if _status == null:
		return
	_status.text = text
	_status.add_theme_color_override("font_color", Color(0.4, 0.85, 0.4) if ok else Color(0.9, 0.75, 0.3))


func _on_close() -> void:
	closed.emit()
	var layer: Node = get_parent()
	if layer is CanvasLayer:
		layer.queue_free()
	else:
		queue_free()
