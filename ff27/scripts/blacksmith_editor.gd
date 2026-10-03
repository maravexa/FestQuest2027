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

## Picker hover-comparison stats: [label, WeaponComponent field, higher_is_better]. Higher damage/range
## is better; higher spread/reload/weight is worse. Drives the green/red colouring vs the slotted part.
const STAT_COMPARE: Array = [
	["Damage", "offense", true], ["Defense", "defense", true], ["Speed", "speed", true],
	["Reach", "reach", true], ["Durability", "durability", true], ["Crit", "crit", true],
	["Range", "range_bonus", true], ["Accuracy", "accuracy", true],
	["Reload", "reload_mod", false], ["Spread", "spread", false], ["Weight", "weight", false],
]
## Fields shown as signed deltas (the ranged contributions) rather than absolute values.
const _SIGNED_STATS: Array = ["range_bonus", "reload_mod", "accuracy", "spread"]

# ── Mode + working state ───────────────────────────────────────────────────────────────────────────
var _crafting_mode: bool = false
## The selected TAB (BlacksmithDatabase category key). `_weapon_type` is the live family within it — for a
## firearm category it tracks the chosen barrel's family; for melee/bow it equals the category's one member.
var _category: StringName = &""
var _weapon_type: StringName = &""
## Ammo-tab sub-section: &"arrows" (head/shaft/fletching assembly) or &"bullets" (the musket-ball/cannonball
## /rum/junk catalogue). Empty until the Ammo tab is first opened.
var _ammo_mode: StringName = &""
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
## Mannequin (the selected character posing with the weapon) + its animation preview.
var _show_mannequin: bool = false
var _mannequin_animator: HumanoidAnimator = null
var _anim_dropdown: OptionButton = null
var _preview_clip: String = ""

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
var _picker_tooltip: Control = null  ## the floating hover comparison table inside the grid picker, or null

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
	var cats: Array[Dictionary] = BlacksmithDatabase.categories()
	if not cats.is_empty():
		_select_category(StringName(cats[0]["key"]))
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
	for cat: Dictionary in BlacksmithDatabase.categories():
		var key: StringName = StringName(cat["key"])
		var btn := Button.new()
		btn.text = str(cat["label"])
		btn.toggle_mode = true
		MenuStyle.style_menu_button(btn, 15, 120, 34)
		btn.pressed.connect(_on_category_tab.bind(key))
		_type_tabs.add_child(btn)
		_type_buttons[String(key)] = btn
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

	# Mannequin toggle + animation picker: bring out the selected character to pose / animate with the weapon.
	var mann_row := HBoxContainer.new()
	mann_row.add_theme_constant_override("separation", 8)
	mann_row.alignment = BoxContainer.ALIGNMENT_CENTER
	var mann_btn := Button.new()
	mann_btn.text = "Show Mannequin"
	mann_btn.toggle_mode = true
	MenuStyle.style_menu_button(mann_btn, 13, 150, 30)
	mann_btn.toggled.connect(_on_mannequin_toggled)
	mann_row.add_child(mann_btn)
	var anim_lbl := Label.new()
	anim_lbl.text = "Animation"
	anim_lbl.add_theme_font_size_override("font_size", 12)
	mann_row.add_child(anim_lbl)
	_anim_dropdown = ThemedDropdown.make()
	_anim_dropdown.custom_minimum_size = Vector2(180, 0)
	_anim_dropdown.disabled = true
	_anim_dropdown.item_selected.connect(_on_mannequin_anim_selected)
	mann_row.add_child(_anim_dropdown)
	col.add_child(mann_row)

	var hint := Label.new()
	hint.text = "Drag to orbit · wheel to zoom"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	col.add_child(hint)
	return col


## Fills a SubViewport with the shared lighting rig + a camera ("Cam") + a content root ("PreviewRoot").
## Reused by the centre preview and every bottom-bar thumbnail.
func _populate_world(vp: SubViewport) -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.07, 0.07, 0.08)   # darker neutral grey for the preview window
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = UITextStandard.COLOR_MUTED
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
	# Twice as wide as before (320 → 640) so the stat columns are no longer clipped on the right edge.
	scroll.custom_minimum_size = Vector2(640, 0)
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


## The bottom component bar — one big 3D-preview button per class is built per category in
## _rebuild_bottom_bar(). Wrapped in a horizontal ScrollContainer so the now double-width widgets never
## clip off-screen on a 4-slot weapon / narrow window.
func _build_bottom_bar() -> Control:
	var scroll := ScrollContainer.new()
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, 168)
	_bottom_bar = HBoxContainer.new()
	_bottom_bar.add_theme_constant_override("separation", 18)
	_bottom_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	_bottom_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bottom_bar.custom_minimum_size = Vector2(0, 150)
	scroll.add_child(_bottom_bar)
	return scroll


# ── Weapon-type selection ──────────────────────────────────────────────────────────────────────────

func _on_category_tab(category: StringName) -> void:
	_select_category(category)


## Switches to a tab CATEGORY: seeds the default family, clears the selection, and rebuilds the bottom
## component bar. The Ammo category is special-cased (it builds ammo, not a hand weapon).
func _select_category(category: StringName) -> void:
	_category = category
	_selection.clear()
	# Toggle the matching tab.
	for k: Variant in _type_buttons:
		(_type_buttons[k] as Button).button_pressed = (String(k) == String(category))
	if category == &"ammo":
		_build_ammo_tab()
		return
	var members: Array[StringName] = BlacksmithDatabase.category_members(category)
	_weapon_type = members[0] if not members.is_empty() else category
	_rebuild_bottom_bar()


## (Re)builds the bottom component bar for the current `_weapon_type`, preserving any existing `_selection`
## (so a barrel change that flips the family — and the sights list — keeps the other slots), then refreshes.
func _rebuild_bottom_bar() -> void:
	for child: Node in _bottom_bar.get_children():
		child.queue_free()
	_class_widgets.clear()
	for cls: StringName in BlacksmithDatabase.classes_for(_weapon_type):
		_build_class_widget(_weapon_type, cls)
	_refresh_views()
	_refresh_nudge_targets()


## The component ids offered for `cls` in the current category: a firearm BARREL pools every member
## family's barrels (so one Pistols/Musket/Special tab shows all its barrels); every other class filters by
## the live `_weapon_type`. Leading NONE for optional classes. Owned-only in crafting mode.
func _class_option_ids(cls: StringName) -> Array[String]:
	var ids: Array[String] = []
	if not BlacksmithDatabase.is_required(_weapon_type, cls):
		ids.append(NONE_ID)
	var members: Array[StringName] = BlacksmithDatabase.category_members(_category)
	var comps: Array[WeaponComponent] = []
	if cls == &"barrel" and members.size() > 1:
		var seen: Dictionary = {}
		for fam: StringName in members:
			for comp: WeaponComponent in WeaponComponentRegistry.by_class(&"barrel", fam):
				if not seen.has(comp.id):
					seen[comp.id] = true
					comps.append(comp)
	else:
		comps = WeaponComponentRegistry.by_class(BlacksmithDatabase.class_for_slot(cls), _weapon_type)
	for comp: WeaponComponent in comps:
		if _crafting_mode and not _owns_component(comp.id):
			continue
		ids.append(String(comp.id))
	return ids


## The weapon family implied by the currently-selected barrel (its first weapon_families entry), or &""
## when no barrel is chosen / it carries no family. Drives the firearm-category family switch.
func _family_for_selected_barrel() -> StringName:
	var bid: String = str(_selection.get("barrel", NONE_ID))
	if bid == NONE_ID:
		return &""
	var comp: WeaponComponent = WeaponComponentRegistry.get_component(StringName(bid))
	if comp == null or comp.weapon_families.is_empty():
		return &""
	return comp.weapon_families[0]


# ── Ammo tab (Arrows assembly + Bullets catalogue) ───────────────────────────────────────────────────

## Builds the Ammo tab: a leading Arrows | Bullets toggle, then either the arrow component assembly
## (head/shaft/fletching — forges to an arrow) or the read-only catalogue of bullet/charge ammo (musket
## balls, cannonball, rum, junk), so ALL projectile ammo lives under this one tab.
func _build_ammo_tab() -> void:
	_weapon_type = &"arrow"
	if _ammo_mode == &"":
		_ammo_mode = &"arrows"
	for child: Node in _bottom_bar.get_children():
		child.queue_free()
	_class_widgets.clear()
	_bottom_bar.add_child(_build_ammo_mode_toggle())
	if _ammo_mode == &"bullets":
		_build_bullet_cards()
		_refresh_views()        # no class widgets → the weapon-assembly views render neutral/empty
		return
	# Arrows: the normal head / shaft / fletching assembly (forges into an arrow).
	for cls: StringName in BlacksmithDatabase.classes_for(&"arrow"):
		_build_class_widget(&"arrow", cls)
	_refresh_views()
	_refresh_nudge_targets()


## The Arrows | Bullets sub-section selector for the Ammo tab.
func _build_ammo_mode_toggle() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	for mode: StringName in [&"arrows", &"bullets"]:
		var btn := Button.new()
		btn.text = String(mode).capitalize()
		btn.toggle_mode = true
		btn.button_pressed = (_ammo_mode == mode)
		MenuStyle.style_menu_button(btn, 15, 120, 40)
		btn.pressed.connect(_set_ammo_mode.bind(mode))
		box.add_child(btn)
	return box


func _set_ammo_mode(mode: StringName) -> void:
	if mode == _ammo_mode:
		return
	_ammo_mode = mode
	_selection.clear()
	_build_ammo_tab()


## Builds the read-only bullet/charge catalogue (every non-arrow ammo family) as info cards in the bottom
## bar: name + family + magnitude + damage split + any rider + cost, so the player can compare rounds.
func _build_bullet_cards() -> void:
	for ammo: AmmoDefinition in AmmoRegistry.all_ammo():
		if ammo.ammo_family == &"arrow":
			continue   # arrows live in the Arrows sub-section
		_bottom_bar.add_child(_build_bullet_card(ammo))


func _build_bullet_card(ammo: AmmoDefinition) -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(190, 152)
	MenuStyle.apply_popup_panel(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	panel.add_child(col)
	var title := Label.new()
	title.text = ammo.display_name
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", Color(0.92, 0.78, 0.42))
	col.add_child(title)
	col.add_child(_compact_stat_row("Family", String(ammo.ammo_family).capitalize()))
	col.add_child(_compact_stat_row("Power", str(ammo.base_magnitude)))
	col.add_child(_compact_stat_row("S/P/C/B", "%d/%d/%d/%d" % [ammo.slash_pct, ammo.pierce_pct, ammo.chop_pct, ammo.blunt_pct]))
	var rider: String = _ammo_rider_note(ammo)
	if rider != "":
		col.add_child(_compact_stat_row("Rider", rider))
	if ammo.fouls_rifling:
		col.add_child(_compact_stat_row("Note", "fouls rifling"))
	col.add_child(_compact_stat_row("Cost", "%dc" % ammo.credit_cost))
	return panel


## A short label for an ammo round's rider (silver / fire / explode), or "" when it carries none.
func _ammo_rider_note(ammo: AmmoDefinition) -> String:
	if ammo.silver:
		return "silver"
	if ammo.burn_per_tick > 0.0:
		return "fire"
	if ammo.explode_radius > 0.0:
		return "splash"
	return ""


## Builds one bottom-bar class widget — a DOUBLE-WIDTH picture button: ◀ [ image + name | live stats ] ▶.
## The left half 3D-previews the component (click opens the grid picker); the right half lists its stats.
func _build_class_widget(weapon_type: StringName, cls: StringName) -> void:
	var required: bool = BlacksmithDatabase.is_required(weapon_type, cls)
	var ids: Array[String] = _class_option_ids(cls)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)

	var left := Button.new()
	left.text = "◀"
	MenuStyle.style_menu_button(left, 16, 30, 30)
	left.pressed.connect(_cycle_class.bind(cls, -1))
	row.add_child(left)

	# The big preview "button" — double-width: 3D thumbnail + name on the LEFT, the component's stats on
	# the RIGHT. Clicking anywhere on it opens the grid picker.
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(268, 152)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.gui_input.connect(_on_class_panel_input.bind(cls))
	var phb := HBoxContainer.new()
	phb.add_theme_constant_override("separation", 6)
	phb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(phb)

	# Left half: class label, 3D thumbnail, component name.
	var pcol := VBoxContainer.new()
	pcol.custom_minimum_size = Vector2(120, 0)
	pcol.mouse_filter = Control.MOUSE_FILTER_IGNORE
	phb.add_child(pcol)
	var cls_lbl := Label.new()
	cls_lbl.text = String(cls).capitalize() + ("" if required else " (opt)")
	cls_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cls_lbl.add_theme_font_size_override("font_size", 12)
	cls_lbl.add_theme_color_override("font_color", Color(0.6, 0.62, 0.7))
	cls_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pcol.add_child(cls_lbl)

	var thumb_svc := SubViewportContainer.new()
	thumb_svc.stretch = true
	thumb_svc.custom_minimum_size = Vector2(118, 94)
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

	# Right half: the selected component's stat list (filled per selection in _update_thumbnails).
	var stats_box := VBoxContainer.new()
	stats_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stats_box.add_theme_constant_override("separation", 1)
	stats_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	phb.add_child(stats_box)

	row.add_child(panel)

	var right := Button.new()
	right.text = "▶"
	MenuStyle.style_menu_button(right, 16, 30, 30)
	right.pressed.connect(_cycle_class.bind(cls, 1))
	row.add_child(right)

	_bottom_bar.add_child(row)

	# Default: keep the current selection if it is still offered (a family/sights refresh preserves the
	# other slots); else the first real component (index after the optional leading None).
	var default_index: int = 0
	if not required and ids.size() > 1:
		default_index = 1
	var found: int = ids.find(str(_selection.get(String(cls), "")))
	if found >= 0:
		default_index = found
	_class_widgets[String(cls)] = {
		"viewport": thumb_vp,
		"world": thumb_vp.get_node("PreviewRoot") as Node3D,
		"cam": thumb_vp.get_node("Cam") as Camera3D,
		"name_label": name_lbl,
		"stats_box": stats_box,
		"ids": ids,
		"index": default_index,
	}
	_selection[String(cls)] = ids[default_index] if not ids.is_empty() else NONE_ID
	# A firearm barrel fixes the live family (sights list + archetype). The barrel widget is built before
	# the optional sights widget, so updating it here flows into the rest of this rebuild pass.
	if cls == &"barrel":
		var fam: StringName = _family_for_selected_barrel()
		if fam != &"":
			_weapon_type = fam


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
	# A firearm barrel that flips the family changes the sights list + archetype → rebuild the bar (which
	# preserves the other selections). Otherwise just refresh the live views.
	if cls == &"barrel":
		var fam: StringName = _family_for_selected_barrel()
		if fam != &"" and fam != _weapon_type:
			_weapon_type = fam
			_rebuild_bottom_bar()
			return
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
		grid.add_child(_build_picker_cell(cls, str(ids[i]), i))

	add_child(overlay)
	_grid_overlay = overlay


## One grid-picker cell — a PICTURE button (3D component thumbnail + name) mirroring the bottom-bar button
## it opens from. Hovering it pops a stat table comparing the option to the currently-slotted component,
## colour-coded green (better) / red (worse). Clicking selects it.
func _build_picker_cell(cls: StringName, id: String, index: int) -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(140, 132)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	MenuStyle.apply_popup_panel(panel)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(col)
	if id == NONE_ID:
		var none := Label.new()
		none.text = "— None —"
		none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		none.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		none.custom_minimum_size = Vector2(132, 118)
		none.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(none)
	else:
		col.add_child(_build_static_thumb(cls, id, Vector2(132, 96)))
		var comp: WeaponComponent = WeaponComponentRegistry.get_component(StringName(id))
		var nl := Label.new()
		nl.text = comp.display_name if comp != null else id
		nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		nl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		nl.add_theme_font_size_override("font_size", 12)
		nl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if comp != null:
			nl.add_theme_color_override("font_color", _component_swatch(comp))
		col.add_child(nl)
	panel.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_set_class_index(cls, index)
			_close_grid_picker())
	if id != NONE_ID:
		panel.mouse_entered.connect(_show_picker_tooltip.bind(cls, id, panel))
		panel.mouse_exited.connect(_hide_picker_tooltip)
	return panel


## A static 3D thumbnail control showing one component `id` (assembled + dyed exactly as in a weapon). Used
## by the grid-picker cells; mirrors the bottom-bar thumbnail look.
func _build_static_thumb(cls: StringName, id: String, size: Vector2) -> Control:
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.custom_minimum_size = size
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_2X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	svc.add_child(vp)
	_populate_world(vp)
	if id != NONE_ID:
		var root: Node3D = _single_component_root(cls, id)
		if root != null:
			(vp.get_node("PreviewRoot") as Node3D).add_child(root)
			_frame_thumb({"cam": vp.get_node("Cam") as Camera3D}, root)
	return svc


## Pops the hover comparison table for `id` next to the hovered `anchor` cell (flipping left near the edge).
func _show_picker_tooltip(cls: StringName, id: String, anchor: Control) -> void:
	_hide_picker_tooltip()
	if _grid_overlay == null:
		return
	var comp: WeaponComponent = WeaponComponentRegistry.get_component(StringName(id))
	if comp == null:
		return
	var tip := PanelContainer.new()
	MenuStyle.apply_popup_panel(tip)
	tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 1)
	box.custom_minimum_size = Vector2(150, 0)
	tip.add_child(box)
	var head := Label.new()
	head.text = comp.display_name
	head.add_theme_font_size_override("font_size", 13)
	head.add_theme_color_override("font_color", Color(0.92, 0.78, 0.42))
	box.add_child(head)
	for row: Array in _comparison_rows(cls, comp):
		box.add_child(_colored_stat_row(str(row[0]), str(row[1]), row[2] as Color))
	_grid_overlay.add_child(tip)
	tip.reset_size()
	var pos: Vector2 = anchor.global_position + Vector2(anchor.size.x + 6.0, 0.0)
	if pos.x + tip.size.x > get_viewport_rect().size.x - 8.0:
		pos.x = anchor.global_position.x - tip.size.x - 6.0
	tip.global_position = pos
	_picker_tooltip = tip


func _hide_picker_tooltip() -> void:
	if _picker_tooltip != null:
		_picker_tooltip.queue_free()
		_picker_tooltip = null


## Stat rows for a picker option, each coloured vs the currently-slotted component of the same class: green
## when the option is BETTER on that stat, red when WORSE, neutral when equal / no current pick.
func _comparison_rows(cls: StringName, other: WeaponComponent) -> Array:
	var cur: WeaponComponent = WeaponComponentRegistry.get_component(StringName(str(_selection.get(String(cls), ""))))
	var green := Color(0.45, 0.85, 0.45)
	var red := Color(0.9, 0.42, 0.42)
	var neutral := Color(0.78, 0.8, 0.85)
	var rows: Array = []
	for spec: Array in STAT_COMPARE:
		var field: String = str(spec[1])
		var ov: int = int(other.get(field))
		var cv: int = int(cur.get(field)) if cur != null else 0
		if ov == 0 and cv == 0:
			continue   # stat irrelevant to both
		var color: Color = neutral
		if cur != null and ov != cv:
			color = green if ((ov > cv) == bool(spec[2])) else red
		var text: String = ("%+d" % ov) if _SIGNED_STATS.has(field) else str(ov)
		rows.append([str(spec[0]), text, color])
	return rows


## A label:value row with a coloured value (the picker comparison + any other tinted readout).
func _colored_stat_row(label: String, value: String, color: Color) -> Control:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", Color(0.7, 0.72, 0.78))
	row.add_child(l)
	var v := Label.new()
	v.text = value
	v.add_theme_font_size_override("font_size", 12)
	v.add_theme_color_override("font_color", color)
	row.add_child(v)
	return row


func _close_grid_picker() -> void:
	_picker_tooltip = null   # freed with the overlay below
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
		var comp: WeaponComponent = null
		if id != NONE_ID:
			comp = WeaponComponentRegistry.get_component(StringName(id))
		name_lbl.text = "None" if comp == null else comp.display_name
		_fill_widget_stats(w.get("stats_box"), comp)
		if comp == null:
			continue
		var root: Node3D = _single_component_root(cls, id)
		if root != null:
			world.add_child(root)
			_frame_thumb(w, root)


## Fills a bottom-bar widget's right-hand stat column for `comp` ("—" when none). Compact rows.
func _fill_widget_stats(box: VBoxContainer, comp: WeaponComponent) -> void:
	if box == null:
		return
	for child: Node in box.get_children():
		child.queue_free()
	if comp == null:
		var none := Label.new()
		none.text = "—"
		none.add_theme_font_size_override("font_size", 12)
		none.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
		none.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_child(none)
		return
	for r: Array in _component_stat_lines(comp):
		box.add_child(_compact_stat_row(str(r[0]), str(r[1])))


## A small label:value row for the bottom-bar widget stat column (mouse-transparent so clicks open the picker).
func _compact_stat_row(label: String, value: String) -> Control:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := Label.new()
	l.text = label
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.add_theme_font_size_override("font_size", 12)
	l.add_theme_color_override("font_color", Color(0.66, 0.68, 0.74))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(l)
	var v := Label.new()
	v.text = value
	v.add_theme_font_size_override("font_size", 12)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(v)
	return row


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
			# A gun grip carries the ranged stats (reload / accuracy / …); a melee handle does not.
			if _is_ranged_part(comp):
				return _ranged_stat_lines(comp)
			return [
				["Speed", str(comp.speed)], ["Durability", str(comp.durability)],
				["Crit", str(comp.crit)], ["Balance", str(comp.balance)], ["Weight", str(comp.weight)],
			]
		&"barrel", &"sights":
			return _ranged_stat_lines(comp)
		_:
			return [["Offense", str(comp.offense)], ["Durability", str(comp.durability)]]


## True when a component carries ranged contributions (firearm barrels/sights/grips), so the editor shows
## the range/reload/accuracy/spread view instead of the melee one.
func _is_ranged_part(comp: WeaponComponent) -> bool:
	return comp.range_bonus != 0 or comp.reload_mod != 0 or comp.accuracy != 0 or comp.spread != 0


## The firearm stat rows (barrel / sights / gun grip): damage + the four ranged contributions + bulk.
func _ranged_stat_lines(comp: WeaponComponent) -> Array:
	var rows: Array = []
	if comp.offense != 0:
		rows.append(["Damage", str(comp.offense)])
	rows.append(["Range", "%+d" % comp.range_bonus])
	rows.append(["Reload", "%+d" % comp.reload_mod])
	rows.append(["Accuracy", "%+d" % comp.accuracy])
	rows.append(["Spread", "%+d" % comp.spread])
	rows.append(["Durability", str(comp.durability)])
	if comp.weight != 0:
		rows.append(["Weight", str(comp.weight)])
	return rows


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
	_nudge_target = ThemedDropdown.make()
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
	_mannequin_animator = null
	# With the mannequin out (and not on the read-only Ammo tab) the character holds the weapon in hand;
	# otherwise the weapon shows alone, laid on its side.
	if _show_mannequin and _category != &"ammo":
		_build_mannequin_preview()
	else:
		var bp: WeaponBlueprint = _working_blueprint(&"__preview")
		var root: Node3D = WeaponAssembler.assemble(bp)
		if root != null:
			# Lay the weapon on its side — long axis horizontal, grip to the LEFT, barrel/blade to the right.
			root.rotation_degrees = Vector3(0.0, 0.0, -90.0)
			_world_root.add_child(root)
	_frame_camera()


## Builds the selected character (mannequin) holding the assembled weapon in the right hand, then refreshes
## the animation picker from the rig's clips. Degrades to the weapon alone if the character can't build.
func _build_mannequin_preview() -> void:
	var model_root := Node3D.new()
	model_root.name = "Mannequin"
	# The editor overlay runs while the game tree is paused — keep the rig's AnimationPlayer ticking so the
	# pose animation actually plays in the preview.
	model_root.process_mode = Node.PROCESS_MODE_ALWAYS
	_world_root.add_child(model_root)
	_mannequin_animator = PlayerAvatar.build_player(model_root)
	# Seat the assembled weapon in the right hand exactly as the live overworld does (fit + held-grip pose).
	var rh: Node = model_root.find_child("RightHand", true, false)
	if rh is Node3D:
		var bp: WeaponBlueprint = _working_blueprint(&"__mannequin")
		var weapon: Node3D = WeaponAssembler.assemble(bp)
		if weapon != null:
			ModelMeshBuilder.fit_node(weapon, bp.model_height, 0.0, 1.0)
			weapon.position = bp.model_pos
			weapon.rotation_order = EULER_ORDER_YZX
			weapon.rotation_degrees = EquipmentData.HELD_DEFAULT_ROT_RIGHT
			(rh as Node3D).add_child(weapon)
	_refresh_anim_dropdown()


## Repopulates the animation picker with the mannequin rig's clips (Rest + every baked clip), and starts
## the current / idle pose. Disabled + empty when there is no mannequin / no rig.
func _refresh_anim_dropdown() -> void:
	if _anim_dropdown == null:
		return
	_anim_dropdown.clear()
	var player: AnimationPlayer = _mannequin_animator.get_player() if _mannequin_animator != null else null
	if player == null:
		_anim_dropdown.disabled = true
		_preview_clip = ""
		return
	_anim_dropdown.disabled = false
	_anim_dropdown.add_item("— Rest —")
	_anim_dropdown.set_item_metadata(_anim_dropdown.item_count - 1, "")
	if not player.animation_finished.is_connected(_on_preview_finished):
		player.animation_finished.connect(_on_preview_finished)
	var want: int = 0
	for clip: String in player.get_animation_list():
		_anim_dropdown.add_item(clip)
		_anim_dropdown.set_item_metadata(_anim_dropdown.item_count - 1, clip)
		if clip == _preview_clip:
			want = _anim_dropdown.item_count - 1
	# Default to the previously-chosen clip if it survived the rebuild, else a sensible idle.
	if want == 0 and _preview_clip == "":
		for i: int in range(_anim_dropdown.item_count):
			if String(_anim_dropdown.get_item_text(i)).to_lower().contains("idle"):
				want = i
				break
	_anim_dropdown.select(want)
	_on_mannequin_anim_selected(want)


func _on_mannequin_toggled(on: bool) -> void:
	_show_mannequin = on
	if not on and _anim_dropdown != null:
		_anim_dropdown.clear()
		_anim_dropdown.disabled = true
	_build_preview()


func _on_mannequin_anim_selected(index: int) -> void:
	if _anim_dropdown == null or index < 0 or index >= _anim_dropdown.item_count:
		return
	_preview_clip = str(_anim_dropdown.get_item_metadata(index))
	if _mannequin_animator == null:
		return
	if _preview_clip == "":
		if _mannequin_animator.get_player() != null:
			_mannequin_animator.get_player().stop()
	else:
		_mannequin_animator.play_named(_preview_clip)


## A non-looping preview clip just ended — re-issue it so the pose animation repeats for study.
func _on_preview_finished(anim_name: StringName) -> void:
	if _preview_clip != "" and String(anim_name) == _preview_clip and _mannequin_animator != null:
		_mannequin_animator.play_named(_preview_clip)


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
	_select_category(_category)  # refresh owned-only pickers (components were consumed)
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
		_select_category(_category)  # newly-owned components appear in the pickers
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
