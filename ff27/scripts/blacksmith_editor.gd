## BlacksmithEditor — the permutation-driven weapon assembler. Pick a weapon type (sword / axe / spear /
## hammer / bow), choose one component variety per slot (handle / guard / blade / head / grip / bow /
## string), preview the assembled weapon live, then SAVE it. It is the weapon analogue of the Clothing
## Editor: WeaponAssembler builds the preview the SAME way the live player does (WYSIWYG), and the parts
## reassemble in place (the split kept source coords).
##
## Two modes (same UI):
##   • DEV (crafting_mode = false): every component variety is offered; "Save to Core" writes a
##     WeaponBlueprint .tres under res://shared/data/weapons/blueprints/ (immediately equippable).
##   • FORGE (crafting_mode = true): only components the player OWNS are offered; "Forge" consumes them
##     via BlacksmithManager and grants the weapon; a Disassemble panel breaks owned gear into components.
##
## Opened as a self-freeing CanvasLayer overlay via open_for() (DEV), or embedded into the overworld
## Blacksmith station / CyberGIRL hub via open_crafting() (FORGE).
class_name BlacksmithEditor
extends Control

signal closed

## Where a Save-to-Core blueprint .tres lands (mirrors WeaponBlueprintRegistry's scan dir).
const CORE_BLUEPRINTS_DIR: String = "res://shared/data/weapons/blueprints/"

## Orbit-preview tuning (mirrors ClothingEditor).
const ORBIT_SENS: float = 0.01
const PITCH_MIN: float = -1.4
const PITCH_MAX: float = 1.4
const ZOOM_STEP: float = 0.88

## "None" sentinel for an unselected optional class.
const NONE_ID: String = ""

# ── Mode + working state ───────────────────────────────────────────────────────────────────────────
var _crafting_mode: bool = false
var _weapon_type: StringName = &""
## component_class(String) -> chosen component_id(String) ("" = none, for optional classes).
var _selection: Dictionary = {}
var _name: String = ""

# ── Preview ────────────────────────────────────────────────────────────────────────────────────────
var _viewport: SubViewport = null
var _cam: Camera3D = null
var _world_root: Node3D = null
var _yaw: float = 0.6
var _pitch: float = -0.1
var _distance: float = 3.0
var _focus: Vector3 = Vector3.ZERO

# ── UI refs ──────────────────────────────────────────────────────────────────────────────────────
var _type_list: ItemList = null
var _class_box: VBoxContainer = null
var _class_options: Dictionary = {}   ## class(String) -> OptionButton
## Parallel to each OptionButton's item index -> component_id(String).
var _class_ids: Dictionary = {}       ## class(String) -> Array[String]
var _name_input: LineEdit = null
var _action_btn: Button = null
var _disassemble_box: VBoxContainer = null
var _status: Label = null
var _building_ui: bool = false

# ── Nudge tool (DEV only): live per-component position / rotation / scale, saved to the .tres ──────
var _nudge_target: OptionButton = null      ## which selected component the nudge edits
var _nudge_classes: Array[String] = []      ## parallel to _nudge_target items -> component_class
var _nudge_spins: Dictionary = {}           ## "pos_x".."rot_z" / "scale" -> SpinBox
var _nudge_loading: bool = false            ## guards programmatic spin writes from re-applying


# ── Lifecycle ────────────────────────────────────────────────────────────────────────────────────

## Opens the DEV editor as a high CanvasLayer overlay over `host` (host paused), like ClothingEditor.
static func open_for(host: Node) -> BlacksmithEditor:
	return _mount(host, false)


## Opens the FORGE (player crafting) variant as an overlay over `host` — owned-only components + Forge +
## Disassemble. Used by the overworld Blacksmith station and the CyberGIRL hub.
static func open_crafting(host: Node) -> BlacksmithEditor:
	return _mount(host, true)


## Instantiates the editor, sets its mode BEFORE it enters the tree (so _ready builds the right UI), then
## adds it on a high CanvasLayer over `host`.
static func _mount(host: Node, crafting: bool) -> BlacksmithEditor:
	var editor: BlacksmithEditor = (load("res://ff27/scenes/blacksmith_editor.tscn") as PackedScene).instantiate() as BlacksmithEditor
	editor._crafting_mode = crafting
	var layer := CanvasLayer.new()
	layer.name = "BlacksmithEditorLayer"
	layer.layer = 200
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.add_child(editor)
	host.get_viewport().add_child(layer)
	return editor


func _ready() -> void:
	_building_ui = true
	_build_ui()
	_building_ui = false
	var types: Array[StringName] = BlacksmithDatabase.weapon_types()
	if not types.is_empty():
		_type_list.select(0)
		_select_weapon_type(types[0])
	if _crafting_mode:
		_refresh_disassemble_list()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_on_close()


# ── UI construction ──────────────────────────────────────────────────────────────────────────────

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
	MenuStyle.style_heading(title, "BLACKSMITH" if _crafting_mode else "BLACKSMITH EDITOR", 26)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(title)
	var close_btn := Button.new()
	close_btn.text = "Close"
	MenuStyle.style_back_button(close_btn)
	close_btn.pressed.connect(_on_close)
	bar.add_child(close_btn)
	return bar


func _build_left_panel() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(220, 0)
	var lbl := Label.new()
	lbl.text = "Weapon type"
	col.add_child(lbl)
	_type_list = ItemList.new()
	_type_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for t: StringName in BlacksmithDatabase.weapon_types():
		_type_list.add_item(String(t).capitalize())
	_type_list.item_selected.connect(_on_type_selected)
	col.add_child(_type_list)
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
	env.background_color = Color(0.10, 0.11, 0.14)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.52, 0.58)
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
	scroll.custom_minimum_size = Vector2(300, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col)

	var comp_lbl := Label.new()
	comp_lbl.text = "Components"
	col.add_child(comp_lbl)
	_class_box = VBoxContainer.new()
	_class_box.add_theme_constant_override("separation", 6)
	col.add_child(_class_box)

	col.add_child(HSeparator.new())

	if not _crafting_mode:
		var name_lbl := Label.new()
		name_lbl.text = "Weapon name"
		col.add_child(name_lbl)
		_name_input = LineEdit.new()
		_name_input.placeholder_text = "My Sword"
		_name_input.text_changed.connect(func(t: String) -> void: _name = t)
		col.add_child(_name_input)

	_action_btn = Button.new()
	_action_btn.text = "Forge Weapon" if _crafting_mode else "Save to Core"
	MenuStyle.style_start_button(_action_btn)
	_action_btn.pressed.connect(_on_action)
	col.add_child(_action_btn)

	if not _crafting_mode:
		_build_nudge_panel(col)

	if _crafting_mode:
		col.add_child(HSeparator.new())
		var dis_lbl := Label.new()
		dis_lbl.text = "Disassemble gear → components"
		col.add_child(dis_lbl)
		_disassemble_box = VBoxContainer.new()
		_disassemble_box.add_theme_constant_override("separation", 4)
		col.add_child(_disassemble_box)

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_status)
	return scroll


# ── Nudge tool (DEV): live position / rotation / scale per selected component, saved to its .tres ────

## Builds the nudge panel: a target picker (which selected component) + Pos/Rot/Scale spinboxes + a
## "Save Component to Core" button. Edits the component's `socket` (Transform3D) and `fit_scale` live in
## the preview; Save writes the component .tres so the alignment sticks (the register script's bulk
## defaults; re-running it overwrites nudges, so nudge is the last authoring step).
func _build_nudge_panel(col: VBoxContainer) -> void:
	col.add_child(HSeparator.new())
	var lbl := Label.new()
	lbl.text = "Adjust component (nudge)"
	col.add_child(lbl)
	_nudge_target = OptionButton.new()
	_nudge_target.item_selected.connect(func(_i: int) -> void: _load_nudge())
	col.add_child(_nudge_target)
	col.add_child(_make_nudge_row("Pos", "pos", -3.0, 3.0, 0.01))
	col.add_child(_make_nudge_row("Rot°", "rot", -180.0, 180.0, 5.0))
	var srow := HBoxContainer.new()
	var sl := Label.new()
	sl.text = "Scale"
	sl.custom_minimum_size = Vector2(34, 0)
	srow.add_child(sl)
	srow.add_child(_make_nudge_spin("scale", 0.05, 6.0, 0.05))
	col.add_child(srow)
	var save_btn := Button.new()
	save_btn.text = "Save Component to Core"
	MenuStyle.style_menu_button(save_btn, 13, 240, 32)
	save_btn.pressed.connect(_on_nudge_save)
	col.add_child(save_btn)
	var reset_btn := Button.new()
	reset_btn.text = "Reset (reload from disk)"
	MenuStyle.style_menu_button(reset_btn, 12, 240, 26)
	reset_btn.pressed.connect(_on_nudge_reset)
	col.add_child(reset_btn)


func _make_nudge_row(caption: String, prefix: String, min_v: float, max_v: float, step: float) -> HBoxContainer:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = caption
	l.custom_minimum_size = Vector2(34, 0)
	row.add_child(l)
	for ax: String in ["x", "y", "z"]:
		row.add_child(_make_nudge_spin("%s_%s" % [prefix, ax], min_v, max_v, step))
	return row


func _make_nudge_spin(key: String, min_v: float, max_v: float, step: float) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = min_v
	s.max_value = max_v
	s.step = step
	s.custom_minimum_size = Vector2(66, 0)
	s.value_changed.connect(func(_v: float) -> void: _on_nudge_changed())
	_nudge_spins[key] = s
	return s


## Rebuilds the target dropdown from the current selection's MESH components (the procedural grip has no
## socket, so it is skipped), preserving the prior pick, then loads its values into the spinboxes.
func _refresh_nudge_targets() -> void:
	if _nudge_target == null:
		return
	var prev: String = ""
	if _nudge_target.selected >= 0 and _nudge_target.selected < _nudge_classes.size():
		prev = _nudge_classes[_nudge_target.selected]
	_nudge_target.clear()
	_nudge_classes.clear()
	for cls: StringName in BlacksmithDatabase.classes_for(_weapon_type):
		var cid: String = str(_selection.get(String(cls), NONE_ID))
		if cid == NONE_ID:
			continue
		var comp: WeaponComponent = WeaponComponentRegistry.get_component(StringName(cid))
		if comp == null or comp.procedural != &"":
			continue
		_nudge_target.add_item("%s: %s" % [String(cls).capitalize(), comp.display_name])
		_nudge_classes.append(String(cls))
	var idx: int = _nudge_classes.find(prev)
	if idx < 0 and not _nudge_classes.is_empty():
		idx = 0
	if idx >= 0:
		_nudge_target.select(idx)
	_load_nudge()


## The WeaponComponent the nudge currently targets (the registry's live instance, so edits show in the
## preview immediately), or null.
func _selected_nudge_component() -> WeaponComponent:
	if _nudge_target == null:
		return null
	var i: int = _nudge_target.selected
	if i < 0 or i >= _nudge_classes.size():
		return null
	var cid: String = str(_selection.get(_nudge_classes[i], NONE_ID))
	if cid == NONE_ID:
		return null
	return WeaponComponentRegistry.get_component(StringName(cid))


func _load_nudge() -> void:
	var comp: WeaponComponent = _selected_nudge_component()
	if comp == null or _nudge_spins.is_empty():
		return
	_nudge_loading = true
	var pos: Vector3 = comp.socket.origin
	var rot: Vector3 = comp.socket.basis.get_euler()
	_nudge_spins["pos_x"].value = pos.x
	_nudge_spins["pos_y"].value = pos.y
	_nudge_spins["pos_z"].value = pos.z
	_nudge_spins["rot_x"].value = rad_to_deg(rot.x)
	_nudge_spins["rot_y"].value = rad_to_deg(rot.y)
	_nudge_spins["rot_z"].value = rad_to_deg(rot.z)
	_nudge_spins["scale"].value = comp.fit_scale
	_nudge_loading = false


## Applies the spinbox values to the targeted component's socket + fit_scale and rebuilds the preview.
func _on_nudge_changed() -> void:
	if _nudge_loading or _building_ui:
		return
	var comp: WeaponComponent = _selected_nudge_component()
	if comp == null:
		return
	var pos := Vector3(_nudge_spins["pos_x"].value, _nudge_spins["pos_y"].value, _nudge_spins["pos_z"].value)
	var rot := Vector3(
		deg_to_rad(_nudge_spins["rot_x"].value),
		deg_to_rad(_nudge_spins["rot_y"].value),
		deg_to_rad(_nudge_spins["rot_z"].value))
	comp.socket = Transform3D(Basis.from_euler(rot), pos)
	comp.fit_scale = float(_nudge_spins["scale"].value)
	_build_preview()


func _on_nudge_save() -> void:
	var comp: WeaponComponent = _selected_nudge_component()
	if comp == null:
		_set_status("No component selected to nudge.", false)
		return
	var path: String = WeaponComponentRegistry.COMPONENTS_DIR + String(comp.id) + ".tres"
	var err: int = ResourceSaver.save(comp, path)
	if err != OK:
		_set_status("Save component failed (error %d). Project files may be read-only." % err, false)
		push_warning("BlacksmithEditor: component save failed (error %d) for %s" % [err, comp.id])
		return
	WeaponComponentRegistry.reload()
	_build_preview()
	_set_status("Saved component '%s' → %s" % [comp.display_name, path.get_file()], true)


func _on_nudge_reset() -> void:
	WeaponComponentRegistry.reload()
	_build_preview()
	_load_nudge()
	_set_status("Reloaded components from disk (nudges discarded).", true)


# ── Weapon-type + component selection ──────────────────────────────────────────────────────────────

func _on_type_selected(index: int) -> void:
	var types: Array[StringName] = BlacksmithDatabase.weapon_types()
	if index >= 0 and index < types.size():
		_select_weapon_type(types[index])


## Rebuilds the per-class variety pickers for `weapon_type` and seeds a default selection, then previews.
func _select_weapon_type(weapon_type: StringName) -> void:
	_weapon_type = weapon_type
	_selection.clear()
	for child: Node in _class_box.get_children():
		child.queue_free()
	_class_options.clear()
	_class_ids.clear()

	for cls: StringName in BlacksmithDatabase.classes_for(weapon_type):
		_build_class_row(weapon_type, cls)

	_build_preview()
	_update_action_enabled()
	_refresh_nudge_targets()


func _build_class_row(weapon_type: StringName, cls: StringName) -> void:
	var row := VBoxContainer.new()
	var required: bool = BlacksmithDatabase.is_required(weapon_type, cls)
	var lbl := Label.new()
	lbl.text = "%s%s" % [String(cls).capitalize(), "" if required else " (optional)"]
	lbl.add_theme_font_size_override("font_size", 13)
	row.add_child(lbl)

	var opt := OptionButton.new()
	var ids: Array[String] = []
	# Optional classes can be left out.
	if not required:
		opt.add_item("None")
		ids.append(NONE_ID)
	for comp: WeaponComponent in WeaponComponentRegistry.by_class(cls, weapon_type):
		if _crafting_mode and not _owns_component(comp.id):
			continue  # forge: offer only owned components.
		opt.add_item(comp.display_name)
		ids.append(String(comp.id))

	# Real (non-None) component count: total minus the leading "None" entry on optional classes.
	var real_count: int = ids.size() - (0 if required else 1)
	if real_count <= 0 and required:
		# A required class with nothing available (forge with no owned parts) — show a disabled marker.
		opt.add_item("(none owned)")
		opt.disabled = true
		ids.append(NONE_ID)

	# Default: first real component (skip the leading "None" entry on optional classes). The grip is the
	# exception — it defaults to None (the player adds a grip deliberately, per-weapon) rather than auto-
	# selecting the first grip variety.
	var default_index: int = 0
	if not required and real_count > 0 and cls != &"grip":
		default_index = 1
	opt.select(default_index)
	_selection[String(cls)] = ids[default_index]
	opt.item_selected.connect(_on_class_changed.bind(String(cls)))
	_class_options[String(cls)] = opt
	_class_ids[String(cls)] = ids
	row.add_child(opt)
	_class_box.add_child(row)


func _on_class_changed(index: int, cls: String) -> void:
	var ids: Array = _class_ids.get(cls, [])
	if index >= 0 and index < ids.size():
		_selection[cls] = ids[index]
	_build_preview()
	_update_action_enabled()
	_refresh_nudge_targets()


# ── Preview ────────────────────────────────────────────────────────────────────────────────────────

func _build_preview() -> void:
	if _world_root == null:
		return
	for child: Node in _world_root.get_children():
		child.queue_free()
	var bp: WeaponBlueprint = _working_blueprint(&"__preview")
	var root: Node3D = WeaponAssembler.assemble(bp)
	if root != null:
		_world_root.add_child(root)
	_frame_camera()


## A transient blueprint from the current type + selection (used for the preview and as the save source).
func _working_blueprint(id: StringName) -> WeaponBlueprint:
	var bp := WeaponBlueprint.new()
	bp.id = id
	bp.display_name = _name.strip_edges()
	bp.weapon_type = _weapon_type
	var t: Dictionary = BlacksmithDatabase.template(_weapon_type)
	bp.slot = int(t.get("slot", 0))
	bp.attach = t.get("attach", &"RightHand")
	bp.model_height = float(t.get("model_height", 0.8))
	var comps: Dictionary = {}
	for cls: Variant in _selection:
		var cid: String = str(_selection[cls])
		if cid != NONE_ID:
			comps[String(cls)] = cid
	bp.components = comps
	return bp


func _frame_camera() -> void:
	var aabb: AABB = GlbLibrary.merged_aabb(_world_root)
	_focus = aabb.get_center()
	var diag: float = aabb.size.length()
	_distance = maxf(0.4, diag * 2.0)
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


# ── Actions: Save (dev) / Forge (crafting) ─────────────────────────────────────────────────────────

func _on_action() -> void:
	if _crafting_mode:
		_forge()
	else:
		_save_core()


## True when every required class has a real component chosen (so the weapon can be built).
func _selection_complete() -> bool:
	for cls: StringName in BlacksmithDatabase.classes_for(_weapon_type):
		if BlacksmithDatabase.is_required(_weapon_type, cls):
			if str(_selection.get(String(cls), NONE_ID)) == NONE_ID:
				return false
	return true


func _update_action_enabled() -> void:
	if _action_btn != null:
		_action_btn.disabled = not _selection_complete()


func _save_core() -> void:
	if not _selection_complete():
		_set_status("Choose a component for every required slot first.", false)
		return
	if _name.strip_edges() == "":
		_set_status("Enter a weapon name before saving.", false)
		return
	var id: String = _sanitized_id()
	var path: String = CORE_BLUEPRINTS_DIR + id + ".tres"
	DirAccess.make_dir_recursive_absolute(CORE_BLUEPRINTS_DIR)
	var bp: WeaponBlueprint = _working_blueprint(StringName(id))
	var err: int = ResourceSaver.save(bp, path)
	if err != OK:
		_set_status("Save to core failed (error %d). Project files may be read-only." % err, false)
		push_warning("BlacksmithEditor: save to core failed (error %d) for %s" % [err, id])
		return
	WeaponBlueprintRegistry.reload()
	_set_status("Saved weapon '%s' → %s" % [_name.strip_edges(), path.get_file()], true)


func _forge() -> void:
	if not _selection_complete():
		_set_status("Choose a component for every required slot first.", false)
		return
	var comps: Dictionary = _working_blueprint(&"__forge").components
	var new_id: String = BlacksmithManager.forge(_weapon_type, comps)
	if new_id == "":
		_set_status("Forge failed — you don't have all the chosen components.", false)
		return
	_set_status("Forged a weapon! Added to your inventory.", true)
	_select_weapon_type(_weapon_type)  # refresh owned-only pickers (components were consumed)
	_refresh_disassemble_list()


# ── Disassembly (crafting mode) ────────────────────────────────────────────────────────────────────

func _refresh_disassemble_list() -> void:
	if _disassemble_box == null:
		return
	for child: Node in _disassemble_box.get_children():
		child.queue_free()
	var any: bool = false
	for item_id: String in BlacksmithDatabase.DISASSEMBLY:
		var qty: int = InventoryManager.get_quantity(item_id)
		if qty <= 0:
			continue
		any = true
		var btn := Button.new()
		var def: Dictionary = ItemDatabase.get_item(item_id)
		btn.text = "Break down %s (x%d)" % [str(def.get("name", item_id)), qty]
		MenuStyle.style_menu_button(btn, 14, 240, 36)
		btn.pressed.connect(_on_disassemble.bind(item_id))
		_disassemble_box.add_child(btn)
	if not any:
		var lbl := Label.new()
		lbl.text = "No disassemblable gear in your inventory."
		lbl.add_theme_font_size_override("font_size", 12)
		_disassemble_box.add_child(lbl)


func _on_disassemble(item_id: String) -> void:
	if BlacksmithManager.disassemble(item_id):
		var def: Dictionary = ItemDatabase.get_item(item_id)
		_set_status("Broke down %s into components." % str(def.get("name", item_id)), true)
		_select_weapon_type(_weapon_type)  # newly-owned components appear in the pickers
		_refresh_disassemble_list()
	else:
		_set_status("Couldn't disassemble that item.", false)


# ── Helpers ──────────────────────────────────────────────────────────────────────────────────────

func _owns_component(id: StringName) -> bool:
	return InventoryManager.get_quantity(String(id)) > 0


func _sanitized_id() -> String:
	var base: String = _name.strip_edges().to_lower()
	var out: String = ""
	for c: String in base:
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9"):
			out += c
		elif c == " " or c == "-" or c == "_":
			out += "_"
	if out == "":
		out = "weapon"
	return "bp_custom_" + out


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
