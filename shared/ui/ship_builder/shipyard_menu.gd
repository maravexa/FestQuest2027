## ShipyardMenu — the PLAYER-facing pirate-ship economy: buy hull archetypes with Credits, name each
## ship, and upgrade its rigging (masts / sails / flags / cannons / figurehead / wheel / lantern). The
## ship counterpart of the Blacksmith's forge mode. All ownership + spending lives in ShipyardManager;
## this is just its UI. The player starts with no ships and buys their first hull here.
##
## Opened as a self-freeing CanvasLayer overlay via open_for(), like the dev editors. ShipAssembler builds
## the preview the SAME way the moored Boat does (WYSIWYG).
class_name ShipyardMenu
extends Control

signal closed

## Orbit-preview tuning (mirrors ShipBuilderEditor).
const ORBIT_SENS: float = 0.01
const PITCH_MIN: float = -1.4
const PITCH_MAX: float = 1.4
const ZOOM_STEP: float = 0.88
const NONE_ID: String = ""

# ── State ───────────────────────────────────────────────────────────────────────────────────────────
var _buy_mode: bool = false
var _selected_ship_id: StringName = &""
var _buy_hull: ShipHull = null

# ── Preview ─────────────────────────────────────────────────────────────────────────────────────────
var _viewport: SubViewport = null
var _cam: Camera3D = null
var _world_root: Node3D = null
var _yaw: float = 0.6
var _pitch: float = -0.2
var _distance: float = 3.0
var _focus: Vector3 = Vector3.ZERO

# ── UI refs ─────────────────────────────────────────────────────────────────────────────────────────
var _fleet_list: ItemList = null
var _credits_label: Label = null
var _fleet_panel: VBoxContainer = null
var _buy_panel: VBoxContainer = null
var _name_input: LineEdit = null
var _buy_name_input: LineEdit = null
var _buy_list: ItemList = null
var _buy_button: Button = null
var _upgrade_box: VBoxContainer = null
var _ship_stats: Label = null
var _status: Label = null
## socket_id(String) -> OptionButton / Array[String] of part ids (parallel to the dropdown).
var _upgrade_options: Dictionary = {}
var _upgrade_ids: Dictionary = {}


# ── Lifecycle ─────────────────────────────────────────────────────────────────────────────────────

## The mouse mode in force when the menu opened (captured on the overworld, already visible on the
## title screen). Restored on close so the overworld camera regains the cursor it had.
var _prev_mouse_mode: int = Input.MOUSE_MODE_VISIBLE


static func open_for(host: Node) -> ShipyardMenu:
	var menu: ShipyardMenu = (load("res://shared/ui/ship_builder/shipyard_menu.tscn") as PackedScene).instantiate() as ShipyardMenu
	var layer := CanvasLayer.new()
	layer.name = "ShipyardMenuLayer"
	layer.layer = 200
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.add_child(menu)
	host.get_viewport().add_child(layer)
	return menu


func _ready() -> void:
	# Free the cursor so the menu is clickable (the overworld captures it for the camera); the prior
	# mode is restored in _exit_tree. Works for every caller (title screen cursor is already visible).
	_prev_mouse_mode = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_ui()
	ShipyardManager.ship_purchased.connect(_on_ship_purchased)
	ShipyardManager.ship_changed.connect(_on_ship_changed)
	ShipyardManager.purchase_failed.connect(_on_purchase_failed)
	CurrencyMgr.credits_changed.connect(_on_credits_changed)
	_update_credits()
	_refresh_fleet_list()
	if ShipyardManager.owns_any():
		_select_ship(ShipyardManager.owned_ships()[0].id)
	else:
		_enter_buy_mode()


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
	MenuStyle.style_heading(title, "SHIPYARD", 26)
	bar.add_child(title)
	_credits_label = Label.new()
	_credits_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_credits_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_credits_label.add_theme_color_override("font_color", Color(0.95, 0.85, 0.45))
	bar.add_child(_credits_label)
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
	lbl.text = "Your Fleet"
	col.add_child(lbl)
	_fleet_list = ItemList.new()
	_fleet_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_fleet_list.item_selected.connect(_on_fleet_selected)
	col.add_child(_fleet_list)
	var buy_new := Button.new()
	buy_new.text = "+ Buy New Ship"
	MenuStyle.style_menu_button(buy_new, 16, 200, 36)
	buy_new.pressed.connect(_enter_buy_mode)
	col.add_child(buy_new)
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
	return col


func _build_controls_panel() -> Control:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(320, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col)

	_fleet_panel = _build_fleet_panel()
	col.add_child(_fleet_panel)
	_buy_panel = _build_buy_panel()
	col.add_child(_buy_panel)

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_status)
	return scroll


## Right panel when a fleet ship is selected: rename, stats, per-socket rigging upgrades, colours.
func _build_fleet_panel() -> VBoxContainer:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var name_lbl := Label.new()
	name_lbl.text = "Ship name"
	col.add_child(name_lbl)
	_name_input = LineEdit.new()
	_name_input.placeholder_text = "The Black Pearl"
	_name_input.text_submitted.connect(_on_rename_submitted)
	_name_input.focus_exited.connect(func() -> void: _on_rename_submitted(_name_input.text))
	col.add_child(_name_input)

	_ship_stats = Label.new()
	_ship_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_ship_stats.add_theme_font_size_override("font_size", 12)
	_ship_stats.add_theme_color_override("font_color", Color(0.7, 0.74, 0.82))
	col.add_child(_ship_stats)

	col.add_child(HSeparator.new())
	var up_lbl := Label.new()
	up_lbl.text = "Upgrades"
	col.add_child(up_lbl)
	_upgrade_box = VBoxContainer.new()
	_upgrade_box.add_theme_constant_override("separation", 6)
	col.add_child(_upgrade_box)
	return col


## Right panel when buying: hull archetype list (priced), name field, Buy button.
func _build_buy_panel() -> VBoxContainer:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var lbl := Label.new()
	lbl.text = "Choose a hull"
	col.add_child(lbl)
	_buy_list = ItemList.new()
	_buy_list.custom_minimum_size = Vector2(0, 200)
	_buy_list.item_selected.connect(_on_buy_hull_selected)
	col.add_child(_buy_list)
	for h: ShipHull in ShipRegistry.all_hulls():
		_buy_list.add_item("%s — %d Cr  (HP %d · Hold %d · %d masts)" % [
			h.display_name, h.cost, h.base_hp, h.storage_capacity, h.mast_count])

	var name_lbl := Label.new()
	name_lbl.text = "Name your ship"
	col.add_child(name_lbl)
	_buy_name_input = LineEdit.new()
	_buy_name_input.placeholder_text = "The Black Pearl"
	col.add_child(_buy_name_input)

	_buy_button = Button.new()
	_buy_button.text = "Buy"
	MenuStyle.style_start_button(_buy_button)
	_buy_button.pressed.connect(_on_buy_pressed)
	col.add_child(_buy_button)
	return col


# ── Fleet view ────────────────────────────────────────────────────────────────────────────────────

func _refresh_fleet_list() -> void:
	_fleet_list.clear()
	var fleet: Array[ShipBlueprint] = ShipyardManager.owned_ships()
	for i: int in range(fleet.size()):
		_fleet_list.add_item(fleet[i].display_name)
		if not _buy_mode and fleet[i].id == _selected_ship_id:
			_fleet_list.select(i)


func _on_fleet_selected(index: int) -> void:
	var fleet: Array[ShipBlueprint] = ShipyardManager.owned_ships()
	if index >= 0 and index < fleet.size():
		_select_ship(fleet[index].id)


func _select_ship(ship_id: StringName) -> void:
	_buy_mode = false
	_selected_ship_id = ship_id
	_fleet_panel.visible = true
	_buy_panel.visible = false
	# Sync the fleet list selection to this ship.
	var fleet: Array[ShipBlueprint] = ShipyardManager.owned_ships()
	for i: int in range(fleet.size()):
		if fleet[i].id == ship_id:
			_fleet_list.select(i)
			break
	_rebuild_fleet_panel()
	_build_preview()


## Rebuilds the rename field, stats and per-socket upgrade pickers from the selected ship's live state.
func _rebuild_fleet_panel() -> void:
	var bp: ShipBlueprint = ShipyardManager.get_ship(_selected_ship_id)
	if bp == null:
		return
	var hull: ShipHull = ShipRegistry.get_hull(bp.hull_id)
	_name_input.text = bp.display_name
	if hull != null:
		_ship_stats.text = "%s · HP %d · Hold %d · %d masts" % [
			hull.display_name, hull.base_hp, hull.storage_capacity, hull.mast_count]

	for child: Node in _upgrade_box.get_children():
		child.queue_free()
	_upgrade_options.clear()
	_upgrade_ids.clear()
	if hull == null:
		return
	for socket_id: String in hull.ordered_socket_ids():
		_build_upgrade_row(bp, hull, socket_id)


func _build_upgrade_row(bp: ShipBlueprint, hull: ShipHull, socket_id: String) -> void:
	var socket_class: String = hull.socket_class(socket_id)
	var row := VBoxContainer.new()
	var lbl := Label.new()
	lbl.text = socket_id.replace("_", " ").capitalize()
	lbl.add_theme_font_size_override("font_size", 13)
	row.add_child(lbl)

	var opt := ThemedDropdown.make()
	var ids: Array[String] = []
	opt.add_item("None")
	ids.append(NONE_ID)
	var installed: String = bp.part_for(socket_id)
	var select_index: int = 0
	for part: ShipPart in ShipRegistry.parts_for_class(socket_class):
		var label: String = part.display_name if part.cost <= 0 else "%s — %d Cr" % [part.display_name, part.cost]
		opt.add_item(label)
		ids.append(String(part.id))
		if String(part.id) == installed:
			select_index = ids.size() - 1
	opt.select(select_index)
	opt.item_selected.connect(_on_upgrade_changed.bind(socket_id))
	_upgrade_options[socket_id] = opt
	_upgrade_ids[socket_id] = ids
	row.add_child(opt)
	_upgrade_box.add_child(row)


func _on_upgrade_changed(index: int, socket_id: String) -> void:
	var ids: Array = _upgrade_ids.get(socket_id, [])
	if index < 0 or index >= ids.size():
		return
	var part_id: String = str(ids[index])
	if part_id == NONE_ID:
		ShipyardManager.remove_part(_selected_ship_id, socket_id)
		_set_status("Removed fitting.", true)
	else:
		# install_part spends Credits + emits ship_changed (refreshes us) or purchase_failed (reverts).
		if ShipyardManager.install_part(_selected_ship_id, socket_id, StringName(part_id)):
			_set_status("Upgrade installed.", true)
	# Snap pickers back to the ship's actual state (covers a refused purchase).
	_rebuild_fleet_panel()
	_build_preview()


func _on_rename_submitted(text: String) -> void:
	if _buy_mode or _selected_ship_id == &"":
		return
	if ShipyardManager.rename_ship(_selected_ship_id, text):
		_refresh_fleet_list()
		var fleet: Array[ShipBlueprint] = ShipyardManager.owned_ships()
		for i: int in range(fleet.size()):
			if fleet[i].id == _selected_ship_id:
				_fleet_list.select(i)
				break


# ── Buy view ──────────────────────────────────────────────────────────────────────────────────────

func _enter_buy_mode() -> void:
	_buy_mode = true
	_fleet_panel.visible = false
	_buy_panel.visible = true
	if _buy_list.item_count > 0:
		_buy_list.select(0)
		_on_buy_hull_selected(0)


func _on_buy_hull_selected(index: int) -> void:
	var hulls: Array[ShipHull] = ShipRegistry.all_hulls()
	if index < 0 or index >= hulls.size():
		return
	_buy_hull = hulls[index]
	_buy_button.text = "Buy for %d Credits" % _buy_hull.cost
	_buy_button.disabled = not ShipyardManager.can_afford(_buy_hull.cost)
	_preview_buy_hull()


func _on_buy_pressed() -> void:
	if _buy_hull == null:
		return
	var new_id: StringName = ShipyardManager.buy_hull(_buy_hull.id, _buy_name_input.text)
	if new_id != &"":
		_buy_name_input.text = ""
		# _on_ship_purchased selects the new ship.


# ── ShipyardManager signal hooks ───────────────────────────────────────────────────────────────────

func _on_ship_purchased(ship_id: StringName) -> void:
	_refresh_fleet_list()
	_set_status("Ship purchased! Name it and fit it out.", true)
	_select_ship(ship_id)


func _on_ship_changed(_ship_id: StringName) -> void:
	# Upgrade / rename refresh: the fleet-list labels may have changed (rename) — the upgrade pickers and
	# preview are refreshed by the action handler itself.
	_refresh_fleet_list()


func _on_purchase_failed(reason: String) -> void:
	_set_status(reason, false)


func _on_credits_changed(_amount: int) -> void:
	_update_credits()
	if _buy_mode and _buy_hull != null:
		_buy_button.disabled = not ShipyardManager.can_afford(_buy_hull.cost)


func _update_credits() -> void:
	_credits_label.text = "Credits: %d" % CurrencyMgr.get_credits()


# ── Preview ────────────────────────────────────────────────────────────────────────────────────────

func _build_preview() -> void:
	if _world_root == null:
		return
	for child: Node in _world_root.get_children():
		child.queue_free()
	var bp: ShipBlueprint = null
	if _buy_mode:
		if _buy_hull != null:
			bp = ShipyardManager.preview_base_blueprint(_buy_hull.id)
	else:
		bp = ShipRegistry.get_blueprint(_selected_ship_id)
	if bp == null:
		return
	var root: Node3D = ShipAssembler.assemble(bp)
	if root != null:
		_world_root.add_child(root)
	_frame_camera()


func _preview_buy_hull() -> void:
	_build_preview()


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


# ── Helpers ───────────────────────────────────────────────────────────────────────────────────────

func _set_status(text: String, ok: bool) -> void:
	if _status == null:
		return
	_status.text = text
	_status.add_theme_color_override("font_color", Color(0.4, 0.85, 0.4) if ok else Color(0.9, 0.55, 0.4))


func _on_close() -> void:
	closed.emit()
	var layer: Node = get_parent()
	if layer is CanvasLayer:
		layer.queue_free()
	else:
		queue_free()


## Restore the mouse mode the menu took over (so the overworld camera recaptures the cursor). Runs on
## every removal path — close button, ESC, or the layer being freed.
func _exit_tree() -> void:
	Input.mouse_mode = _prev_mouse_mode
