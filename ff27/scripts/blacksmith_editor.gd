## BlacksmithEditor — the permutation-driven weapon assembler. Pick a weapon type from the TOP TABS, set
## one component per class from the BOTTOM COMPONENT BAR (a big 3D-preview button per class with ◀ ▶ arrows
## to cycle and a click-to-open grid picker), watch the assembled weapon update live in the centre preview,
## and read the per-component stats + a live windrose of the weapon's totals in the RIGHT panel.
##
## Two modes (same UI):
##   • DEV (crafting_mode = false): every component variety is offered; "Save to Core" writes a
##     WeaponBlueprint .tres under res://shared/data/weapons/blueprints/. A nudge tool tunes placement.
##   • FORGE (crafting_mode = true): only components the player OWNS are offered; "Forge" consumes them
##     via BlacksmithManager and grants the weapon; a Disassemble panel breaks owned gear into components.
##
## Opened as a self-freeing CanvasLayer overlay via open_for() (DEV) or open_crafting() (FORGE).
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

## Windrose axes + per-axis ceilings for the weapon-totals chart (right panel).
const WR_AXES: Array = ["DMG", "DEF", "REACH", "CRIT", "DURA", "SPD"]
const WR_MAX: Array = [50.0, 30.0, 20.0, 30.0, 50.0, 24.0]

# ── Mode + working state ───────────────────────────────────────────────────────────────────────────
var _crafting_mode: bool = false
var _weapon_type: StringName = &""
## component_class(String) -> chosen component_id(String) ("" = none, for optional classes).
var _selection: Dictionary = {}
var _name: String = ""

# ── Centre preview ─────────────────────────────────────────────────────────────────────────────────
var _viewport: SubViewport = null
var _cam: Camera3D = null
var _world_root: Node3D = null
var _yaw: float = 0.6
var _pitch: float = -0.1
var _distance: float = 3.0
var _focus: Vector3 = Vector3.ZERO

# ── UI refs ──────────────────────────────────────────────────────────────────────────────────────
var _type_tabs: HBoxContainer = null
var _type_buttons: Dictionary = {}   ## weapon_type(String) -> Button
var _bottom_bar: HBoxContainer = null
## class(String) -> { panel, viewport, world, cam, name_label, ids:Array[String], index:int }
var _class_widgets: Dictionary = {}
var _name_input: LineEdit = null
var _windrose: WindroseChart = null
var _stats_box: VBoxContainer = null
var _action_btn: Button = null
var _disassemble_box: VBoxContainer = null
var _status: Label = null
var _building_ui: bool = false
var _grid_overlay: Control = null    ## active component-picker overlay (DEV/forge), or null

# ── Nudge tool (DEV only) ──────────────────────────────────────────────────────────────────────────
var _nudge_target: OptionButton = null
var _nudge_classes: Array[String] = []
var _nudge_spins: Dictionary = {}
var _nudge_loading: bool = false


# ── Lifecycle ────────────────────────────────────────────────────────────────────────────────────

static func open_for(host: Node) -> BlacksmithEditor:
	return _mount(host, false)


static func open_crafting(host: Node) -> BlacksmithEditor:
	return _mount(host, true)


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
		_select_weapon_type(types[0])
	if _crafting_mode:
		_refresh_disassemble_list()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		if _grid_overlay != null:
			_close_grid_picker()
		else:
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
	root.add_theme_constant_override("separation", 6)
	frame.add_child(root)

	# Thin top bar: weapon-type tabs + Close.
	root.add_child(_build_top_tabs())
	root.add_child(HSeparator.new())

	# Body: centre preview + right panel.
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 12)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)
	body.add_child(_build_preview_panel())
	body.add_child(_build_right_panel())

	# Bottom: the component bar.
	root.add_child(HSeparator.new())
	root.add_child(_build_bottom_bar())


## The thin top bar: a tab button per weapon type (left) + the Close button (right).
func _build_top_tabs() -> Control:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	_type_tabs = HBoxContainer.new()
	_type_tabs.add_theme_constant_override("separation", 4)
	_type_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for t: StringName in BlacksmithDatabase.weapon_types():
		var btn := Button.new()
		btn.text = String(t).capitalize()
		btn.toggle_mode = true
		MenuStyle.style_menu_button(btn, 15, 120, 34)
		btn.pressed.connect(_on_type_tab.bind(t))
		_type_tabs.add_child(btn)
		_type_buttons[String(t)] = btn
	bar.add_child(_type_tabs)
	var close_btn := Button.new()
	close_btn.text = "Close"
	MenuStyle.style_back_button(close_btn)
	close_btn.pressed.connect(_on_close)
	bar.add_child(close_btn)
	return bar


func _build_preview_panel() -> Control:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_stretch_ratio = 1.7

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
	_populate_world(_viewport)
	_cam = _viewport.get_node("Cam") as Camera3D
	_world_root = _viewport.get_node("PreviewRoot") as Node3D

	var hint := Label.new()
	hint.text = "Drag to orbit · wheel to zoom"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.55, 0.55, 0.62))
	col.add_child(hint)
	return col


## Fills a SubViewport with the shared lighting rig + a camera ("Cam") + a content root ("PreviewRoot").
## Reused by the centre preview and every bottom-bar thumbnail.
func _populate_world(vp: SubViewport) -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.10, 0.11, 0.14)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.52, 0.58)
	env.ambient_light_energy = 1.0
	we.environment = env
	vp.add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-45.0, 40.0, 0.0)
	key.light_energy = 1.15
	vp.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20.0, -130.0, 0.0)
	fill.light_energy = 0.45
	vp.add_child(fill)
	var cam := Camera3D.new()
	cam.name = "Cam"
	cam.fov = 45.0
	cam.current = true
	vp.add_child(cam)
	var content := Node3D.new()
	content.name = "PreviewRoot"
	vp.add_child(content)


## The right panel: Weapon name → windrose (weapon totals) → per-component stat tables → nudge → Save.
func _build_right_panel() -> Control:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(320, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col)

	# Weapon name (top of the panel).
	if not _crafting_mode:
		var name_lbl := Label.new()
		name_lbl.text = "Weapon name"
		col.add_child(name_lbl)
		_name_input = LineEdit.new()
		_name_input.placeholder_text = "My Sword"
		_name_input.text_changed.connect(func(t: String) -> void:
			_name = t)
		col.add_child(_name_input)
	else:
		var heading := Label.new()
		MenuStyle.style_heading(heading, "FORGE", 22)
		col.add_child(heading)

	# Windrose of the weapon's total stats.
	var wr_lbl := Label.new()
	wr_lbl.text = "Weapon balance"
	col.add_child(wr_lbl)
	_windrose = WindroseChart.new()
	_windrose.custom_minimum_size = Vector2(0, 230)
	col.add_child(_windrose)

	col.add_child(HSeparator.new())

	# Per-component stat tables (filled per selection).
	_stats_box = VBoxContainer.new()
	_stats_box.add_theme_constant_override("separation", 8)
	col.add_child(_stats_box)

	col.add_child(HSeparator.new())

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


## The bottom component bar — one big 3D-preview button per class is built per weapon type in
## _select_weapon_type(); this just creates the host row.
func _build_bottom_bar() -> Control:
	_bottom_bar = HBoxContainer.new()
	_bottom_bar.add_theme_constant_override("separation", 18)
	_bottom_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	_bottom_bar.custom_minimum_size = Vector2(0, 150)
	return _bottom_bar


# ── Weapon-type selection ──────────────────────────────────────────────────────────────────────────

func _on_type_tab(weapon_type: StringName) -> void:
	_select_weapon_type(weapon_type)


## Rebuilds the bottom component bar for `weapon_type`, seeds a default selection, then refreshes views.
func _select_weapon_type(weapon_type: StringName) -> void:
	_weapon_type = weapon_type
	_selection.clear()
	# Toggle the matching tab.
	for k: Variant in _type_buttons:
		(_type_buttons[k] as Button).button_pressed = (String(k) == String(weapon_type))

	# Rebuild the bottom-bar widgets.
	for child: Node in _bottom_bar.get_children():
		child.queue_free()
	_class_widgets.clear()
	for cls: StringName in BlacksmithDatabase.classes_for(weapon_type):
		_build_class_widget(weapon_type, cls)

	_refresh_views()
	_refresh_nudge_targets()


## Builds one bottom-bar class widget: ◀ [big 3D-preview panel + name] ▶, with its option list + default.
func _build_class_widget(weapon_type: StringName, cls: StringName) -> void:
	var required: bool = BlacksmithDatabase.is_required(weapon_type, cls)
	var ids: Array[String] = []
	if not required:
		ids.append(NONE_ID)
	# Some slots (side1/side2, end1/end2) share a pool: resolve the slot to its component_class so one
	# shared head/end record offers in every position it fits.
	for comp: WeaponComponent in WeaponComponentRegistry.by_class(BlacksmithDatabase.class_for_slot(cls), weapon_type):
		if _crafting_mode and not _owns_component(comp.id):
			continue
		ids.append(String(comp.id))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)

	var left := Button.new()
	left.text = "◀"
	MenuStyle.style_menu_button(left, 16, 30, 30)
	left.pressed.connect(_cycle_class.bind(cls, -1))
	row.add_child(left)

	# The big preview "button" (a clickable panel: 3D thumbnail + class/name label).
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(132, 150)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.gui_input.connect(_on_class_panel_input.bind(cls))
	var pcol := VBoxContainer.new()
	pcol.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(pcol)
	var cls_lbl := Label.new()
	cls_lbl.text = String(cls).capitalize() + ("" if required else " (opt)")
	cls_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cls_lbl.add_theme_font_size_override("font_size", 12)
	cls_lbl.add_theme_color_override("font_color", Color(0.6, 0.62, 0.7))
	cls_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pcol.add_child(cls_lbl)

	var thumb_svc := SubViewportContainer.new()
	thumb_svc.stretch = true
	thumb_svc.custom_minimum_size = Vector2(118, 100)
	thumb_svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pcol.add_child(thumb_svc)
	var thumb_vp := SubViewport.new()
	thumb_vp.own_world_3d = true
	thumb_vp.transparent_bg = true
	thumb_vp.msaa_3d = Viewport.MSAA_2X
	thumb_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	thumb_svc.add_child(thumb_vp)
	_populate_world(thumb_vp)

	var name_lbl := Label.new()
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.add_theme_font_size_override("font_size", 12)
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pcol.add_child(name_lbl)
	row.add_child(panel)

	var right := Button.new()
	right.text = "▶"
	MenuStyle.style_menu_button(right, 16, 30, 30)
	right.pressed.connect(_cycle_class.bind(cls, 1))
	row.add_child(right)

	_bottom_bar.add_child(row)

	# Default selection: first real component (index after the optional leading None).
	var default_index: int = 0
	if not required and ids.size() > 1:
		default_index = 1
	_class_widgets[String(cls)] = {
		"viewport": thumb_vp,
		"world": thumb_vp.get_node("PreviewRoot") as Node3D,
		"cam": thumb_vp.get_node("Cam") as Camera3D,
		"name_label": name_lbl,
		"ids": ids,
		"index": default_index,
	}
	_selection[String(cls)] = ids[default_index] if not ids.is_empty() else NONE_ID


func _cycle_class(cls: StringName, dir: int) -> void:
	var w: Dictionary = _class_widgets.get(String(cls), {})
	var ids: Array = w.get("ids", [])
	if ids.is_empty():
		return
	var idx: int = (int(w["index"]) + dir + ids.size()) % ids.size()
	_set_class_index(cls, idx)


func _set_class_index(cls: StringName, idx: int) -> void:
	var w: Dictionary = _class_widgets.get(String(cls), {})
	var ids: Array = w.get("ids", [])
	if ids.is_empty() or idx < 0 or idx >= ids.size():
		return
	w["index"] = idx
	_selection[String(cls)] = str(ids[idx])
	_refresh_views()
	_refresh_nudge_targets()


func _on_class_panel_input(event: InputEvent, cls: StringName) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_grid_picker(cls)


# ── Grid picker (click a big button → choose from a grid) ──────────────────────────────────────────

func _open_grid_picker(cls: StringName) -> void:
	_close_grid_picker()
	var w: Dictionary = _class_widgets.get(String(cls), {})
	var ids: Array = w.get("ids", [])
	if ids.is_empty():
		return

	var overlay := Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.02, 0.04, 0.7)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed:
			_close_grid_picker())
	overlay.add_child(dim)

	var frame := PanelContainer.new()
	frame.set_anchors_preset(Control.PRESET_CENTER)
	frame.custom_minimum_size = Vector2(620, 460)
	MenuStyle.apply_popup_panel(frame)
	overlay.add_child(frame)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 8)
	frame.add_child(vb)
	var title := Label.new()
	MenuStyle.style_heading(title, "Choose %s" % String(cls).capitalize(), 20)
	vb.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 380)
	vb.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)

	for i: int in range(ids.size()):
		var id: String = str(ids[i])
		var cell := Button.new()
		cell.custom_minimum_size = Vector2(140, 52)
		cell.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if id == NONE_ID:
			cell.text = "— None —"
		else:
			var comp: WeaponComponent = WeaponComponentRegistry.get_component(StringName(id))
			cell.text = comp.display_name if comp != null else id
			if comp != null:
				cell.add_theme_color_override("font_color", _component_swatch(comp))
		cell.pressed.connect(func() -> void:
			_set_class_index(cls, i)
			_close_grid_picker())
		grid.add_child(cell)

	add_child(overlay)
	_grid_overlay = overlay


func _close_grid_picker() -> void:
	if _grid_overlay != null:
		_grid_overlay.queue_free()
		_grid_overlay = null


## A representative colour for a component (its first dye surface's albedo), for the grid label tint.
func _component_swatch(comp: WeaponComponent) -> Color:
	var surfaces: Dictionary = comp.material_maps.get("surfaces", {})
	for k: Variant in surfaces:
		var albedo: String = str((surfaces[k] as Dictionary).get("albedo", ""))
		if albedo != "":
			return Color.html(albedo)
	return Color(0.85, 0.85, 0.9)


# ── Refresh: preview + thumbnails + stats + windrose + action enable ───────────────────────────────

func _refresh_views() -> void:
	_build_preview()
	_update_thumbnails()
	_update_stats_panel()
	_update_windrose()
	_update_action_enabled()


func _update_thumbnails() -> void:
	for key: Variant in _class_widgets:
		var cls := StringName(key)
		var w: Dictionary = _class_widgets[key]
		var world: Node3D = w["world"]
		if world == null:
			continue
		for child: Node in world.get_children():
			child.queue_free()
		var name_lbl: Label = w["name_label"]
		var id: String = str(_selection.get(String(cls), NONE_ID))
		if id == NONE_ID:
			name_lbl.text = "None"
			continue
		var comp: WeaponComponent = WeaponComponentRegistry.get_component(StringName(id))
		name_lbl.text = comp.display_name if comp != null else id
		var root: Node3D = _single_component_root(cls, id)
		if root != null:
			world.add_child(root)
			_frame_thumb(w, root)


## Builds a Node3D holding just one component (via the assembler, so it dyes/seats exactly as in a weapon).
func _single_component_root(cls: StringName, id: String) -> Node3D:
	var bp := WeaponBlueprint.new()
	bp.weapon_type = _weapon_type
	bp.components = {String(cls): id}
	return WeaponAssembler.assemble(bp)


func _frame_thumb(w: Dictionary, root: Node3D) -> void:
	var cam: Camera3D = w["cam"]
	if cam == null:
		return
	var aabb: AABB = GlbLibrary.merged_aabb(root)
	var center: Vector3 = aabb.get_center()
	var dist: float = maxf(0.3, aabb.size.length() * 1.7)
	var basis: Basis = Basis.from_euler(Vector3(-0.25, 0.7, 0.0))
	cam.position = center + basis * Vector3(0.0, 0.0, dist)
	cam.look_at(center, Vector3.UP)
	cam.near = maxf(0.01, dist * 0.01)
	cam.far = dist * 4.0 + 50.0


# ── Stats panel + windrose ─────────────────────────────────────────────────────────────────────────

func _update_stats_panel() -> void:
	if _stats_box == null:
		return
	for child: Node in _stats_box.get_children():
		child.queue_free()
	for cls: StringName in BlacksmithDatabase.classes_for(_weapon_type):
		var id: String = str(_selection.get(String(cls), NONE_ID))
		if id == NONE_ID:
			continue
		var comp: WeaponComponent = WeaponComponentRegistry.get_component(StringName(id))
		if comp == null:
			continue
		var title := Label.new()
		title.text = "%s — %s" % [String(cls).capitalize(), comp.display_name]
		title.add_theme_font_size_override("font_size", 15)
		title.add_theme_color_override("font_color", Color(0.92, 0.78, 0.42))
		_stats_box.add_child(title)
		for r: Array in _component_stat_lines(comp):
			_stats_box.add_child(_stat_row(str(r[0]), str(r[1])))
		var note: String = comp.composition_note()
		if note != "":
			var nl := Label.new()
			nl.text = "● " + note
			nl.add_theme_font_size_override("font_size", 12)
			nl.add_theme_color_override("font_color", Color(0.55, 0.85, 0.95))
			_stats_box.add_child(nl)


func _stat_row(label: String, value: String) -> Control:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color(0.7, 0.72, 0.78))
	row.add_child(l)
	var v := Label.new()
	v.text = value
	v.add_theme_font_size_override("font_size", 13)
	row.add_child(v)
	return row


## The display stat rows for a component, by class.
func _component_stat_lines(comp: WeaponComponent) -> Array:
	match comp.component_class:
		&"blade":
			return [
				["Damage", "%d" % int(round(comp.effective_offense()))],
				["Reach", str(comp.reach)],
				["Crit", str(comp.effective_crit())],
				["Durability", str(comp.durability)],
				["Weight", str(comp.weight)],
				["Edge (S/P/C)", "%d / %d / %d" % [comp.slash_pct, comp.pierce_pct, comp.chop_pct]],
			]
		&"guard":
			var rows: Array = [["Defense", str(comp.defense)], ["Durability", str(comp.durability)],
				["Weight", str(comp.weight)]]
			if comp.speed != 0:
				rows.append(["Speed", str(comp.speed)])
			return rows
		&"handle":
			return [
				["Speed", str(comp.speed)], ["Durability", str(comp.durability)],
				["Crit", str(comp.crit)], ["Balance", str(comp.balance)], ["Weight", str(comp.weight)],
			]
		_:
			return [["Offense", str(comp.offense)], ["Durability", str(comp.durability)]]


## Sums the selected components into the windrose axes (offense scaled by composition dmg_mult).
func _update_windrose() -> void:
	if _windrose == null:
		return
	var dmg: float = 0.0
	var deff: int = 0
	var spd: int = 0
	var reach: int = 0
	var crit: int = 0
	var dur: int = 0
	for cls: StringName in BlacksmithDatabase.classes_for(_weapon_type):
		var id: String = str(_selection.get(String(cls), NONE_ID))
		if id == NONE_ID:
			continue
		var c: WeaponComponent = WeaponComponentRegistry.get_component(StringName(id))
		if c == null:
			continue
		dmg += c.effective_offense()
		deff += c.defense
		spd += c.speed
		reach += c.reach
		crit += c.effective_crit()
		dur += c.durability
	var speed_axis: float = maxf(0.0, 24.0 + float(spd))   # base 24, blade penalties cut into it
	var values: Array = [dmg, float(deff), float(reach), float(crit), float(dur), speed_axis]
	_windrose.set_axes_series(WR_AXES,
		[{"label": "Weapon", "color": Color(0.92, 0.74, 0.34), "values": values}],
		{"axis_max": WR_MAX})


# ── Nudge tool (DEV): live position / rotation / scale per selected component, saved to its .tres ────

func _build_nudge_panel(col: VBoxContainer) -> void:
	col.add_child(HSeparator.new())
	var lbl := Label.new()
	lbl.text = "Adjust component (nudge)"
	col.add_child(lbl)
	_nudge_target = OptionButton.new()
	_nudge_target.item_selected.connect(func(_i: int) -> void:
		_load_nudge())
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
	s.value_changed.connect(func(_v: float) -> void:
		_on_nudge_changed())
	_nudge_spins[key] = s
	return s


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
	_update_thumbnails()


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
	_refresh_views()
	_set_status("Saved component '%s' → %s" % [comp.display_name, path.get_file()], true)


func _on_nudge_reset() -> void:
	WeaponComponentRegistry.reload()
	_refresh_views()
	_load_nudge()
	_set_status("Reloaded components from disk (nudges discarded).", true)


# ── Centre preview ─────────────────────────────────────────────────────────────────────────────────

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
	bp.model_pos = BlacksmithDatabase.HELD_GRIP_NUDGE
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
