## EIFactionEditor — a dev-tool overlay for live-editing Empire Icon factions and saving to core.
##
## Scoped to Empire Icon. Reached from the EI main menu ("FACTION EDITOR"). Mirrors the shared 3D
## Object Editor's drop-in pattern: EIFactionEditor.open_for(host) puts it on a dedicated high
## CanvasLayer that runs while the tree is paused; Esc / Close frees it.
##
## Two dropdowns drive it — a FACTION picker and an OBJECT picker (buildings, ships, faction identity
## & colors, and the faction's unit / gear / god-ability cards). Each object opens a live edit form on
## the left and a 3D + 2D preview on the right. Edits mutate the cached EILibrary defs / EIFactionDef in
## place (so they are live immediately); "Save to Core" writes the edited resource(s) to .tres under
## empire_icon/data/ via ResourceSaver and reloads EILibrary so the change persists. Card objects hand
## off to the shared Card Editor (which owns card save-to-core) via the host's open_card_editor().
class_name EIFactionEditor
extends Control

## Editor categories surfaced in the object dropdown.
enum Kind { BUILDING, SHIP, IDENTITY, UNIT, GEAR, GOD }

## res:// directory editor-imported profile images are written to.
const THUMBS_DIR: String = "res://empire_icon/assets/thumbs/"
const IMAGE_SIZE: int = 512

## res:// roots the profile-image picker scans for existing codebase pictures. The "Upload" button
## writes into THUMBS_DIR (under the first root), so uploads show up here on the next open; the shared
## art (assets/, including card_art/) and the FF27 art are also pulled in so a building/ship portrait
## can be picked from any picture already in the project. ImageLibrary dedups across roots.
const IMAGE_SCAN_ROOTS: Array[String] = [
	"res://empire_icon/assets/",
	"res://assets/",
	"res://ff27/assets/",
]

# Viewer tuning (mirrors the shared Object Editor's orbit feel).
const ORBIT_SENS: float = 0.01
const PAN_SENS: float = 0.0016
const ZOOM_STEP: float = 0.88
const PITCH_MIN: float = -1.45
const PITCH_MAX: float = 1.45
const TURNTABLE_SPEED: float = 0.6

signal closed

## When true the editor is mounted inside the EditorTabHost (the "Faction Editor" tab) rather than as
## a stand-alone overlay: it drops the dimmed backdrop / inset frame / own Close button (the host owns
## the chrome) and fills its tab. Set by the host before add_child() so _ready() / _build_ui() see it.
var embedded: bool = false
## The EditorTabHost, when embedded — so "Edit in Card Editor →" can jump to the Card Editor tab.
var _tab_host: Node = null

var _host: Node = null
var _faction: int = Constants.GuildFaction.IMPERIAL_LEGION

# Top-bar widgets.
var _faction_opt: OptionButton = null
var _object_opt: OptionButton = null
var _save_btn: Button = null
var _status: Label = null

# Object dropdown backing entries (parallel to the popup items; separators carry kind = -1).
var _object_entries: Array[Dictionary] = []
var _current_entry: Dictionary = {}

# Left form host.
var _form_box: VBoxContainer = null

# Right preview.
var _viewer_panel: Panel = null
var _viewport: SubViewport = null
var _cam: Camera3D = null
var _model_root: Node3D = null
var _model: Node3D = null
var _image_rect: TextureRect = null
var _image_caption: Label = null
# The per-object asset sections that live on the right pane: the 3D-model section sits directly under
# the 3D preview, the profile-image section directly under the 2D picture. Rebuilt per selected object.
var _model_assets_box: VBoxContainer = null
var _image_assets_box: VBoxContainer = null

# Orbit state.
var _yaw: float = 0.6
var _pitch: float = -0.32
var _distance: float = 6.0
var _focus: Vector3 = Vector3.ZERO
var _dist_min: float = 0.5
var _dist_max: float = 60.0
var _turntable: bool = true

# Lazy dialogs.
var _file_dialog: FileDialog = null

# Active object's profile-image editing state, shared between the LEFT-pane picker grid (select +
# Upload, under the stats) and the RIGHT-pane Apply / Clear buttons.
var _img_get_thumb: Callable = Callable()    # () -> String : the object's current profile-image path
var _img_set_thumb: Callable = Callable()    # (String) -> void : write the object's profile-image path
var _img_base_name: String = ""              # base filename for an Upload's imported picture
var _img_selected_path: String = ""          # the grid thumbnail currently chosen (committed by Apply)
var _img_path_label: Label = null            # right-pane label showing the APPLIED image path
var _img_grid: FlowContainer = null          # left-pane thumbnail grid (rebuilt per object / after upload)
var _img_grid_cells: Array[Dictionary] = []  # {button, path} so the selection can be re-highlighted

# Cached codebase image scan (so switching objects doesn't re-walk the disk each time); the flag forces
# a rescan after an Upload so the freshly imported picture shows up in the grid.
var _image_scan: Array[Dictionary] = []
var _image_scanned: bool = false


## Drop-in entry point: instance on a dedicated high CanvasLayer (above the EI menu / pause) that runs
## while the tree is paused. Returns the editor instance.
static func open_for(host: Node) -> EIFactionEditor:
	var editor := EIFactionEditor.new()
	editor._host = host
	var layer := CanvasLayer.new()
	layer.name = "EIFactionEditorLayer"
	layer.layer = 200
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.add_child(editor)
	host.get_viewport().add_child(layer)
	return editor


## Called by the EditorTabHost when embedded so "Edit in Card Editor →" can switch tabs (instead of
## closing this overlay and reopening the editor through the menu's ProfileBar).
func set_tab_host(host: Node) -> void:
	_tab_host = host


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	_populate_factions()
	_populate_objects()
	if not _object_entries.is_empty():
		_select_first_real_object()


# ---------------------------------------------------------------------------
# UI construction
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

	# Left: the edit form (scrollable).
	var form_scroll := ScrollContainer.new()
	form_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form_scroll.size_flags_stretch_ratio = 1.2
	form_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(form_scroll)
	_form_box = VBoxContainer.new()
	_form_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_form_box.add_theme_constant_override("separation", 8)
	form_scroll.add_child(_form_box)

	# Right: previews + per-object asset sections.
	body.add_child(_build_preview_column())


## Builds the editor's outer container and returns the node the content VBox should be parented to.
## Embedded (inside the EditorTabHost tab) it's a plain full-rect panel; standalone it keeps the dimmed
## backdrop + inset, rounded frame that made it read as a floating overlay.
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
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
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
	title.text = "EMPIRE ICON — FACTION EDITOR"
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color("#E0C341"))
	bar.add_child(title)

	var tag := Label.new()
	tag.text = "dev tool"
	tag.add_theme_color_override("font_color", Color(0.6, 0.6, 0.7))
	bar.add_child(tag)

	bar.add_child(_spacer())

	bar.add_child(_mini_label("Faction:"))
	_faction_opt = OptionButton.new()
	_faction_opt.custom_minimum_size = Vector2(190, 0)
	_faction_opt.item_selected.connect(_on_faction_selected)
	bar.add_child(_faction_opt)

	bar.add_child(_mini_label("Object:"))
	_object_opt = OptionButton.new()
	_object_opt.custom_minimum_size = Vector2(240, 0)
	_object_opt.item_selected.connect(_on_object_selected)
	bar.add_child(_object_opt)

	bar.add_child(_spacer())

	_status = Label.new()
	_status.add_theme_color_override("font_color", Color(0.6, 0.7, 0.6))
	bar.add_child(_status)

	_save_btn = Button.new()
	_save_btn.text = "Save to Core"
	MenuStyle.style_save_to_core_button(_save_btn)
	_save_btn.pressed.connect(_on_save_pressed)
	bar.add_child(_save_btn)

	# Embedded, the EditorTabHost owns the Close button; standalone keeps its own.
	if not embedded:
		var close := Button.new()
		close.text = "Close (Esc)"
		close.pressed.connect(_on_close_pressed)
		bar.add_child(close)
	return bar


## The right pane, top → bottom: the 3D preview (the expanding top half), the 3D-model assets section
## (the model DROPDOWN), the 2D picture, then the profile-image controls (Apply / Clear — the picker grid
## itself lives on the LEFT, under the stats). The two asset boxes are rebuilt per selected object
## (buildings / ships get editable model + image; identity & cards leave them empty).
func _build_preview_column() -> Control:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_stretch_ratio = 1.0
	col.add_theme_constant_override("separation", 8)

	# Top half: the live 3D preview.
	_viewer_panel = Panel.new()
	_viewer_panel.custom_minimum_size = Vector2(320, 260)
	_viewer_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_viewer_panel.clip_contents = true
	_viewer_panel.gui_input.connect(_on_viewer_input)
	col.add_child(_viewer_panel)

	var svc := SubViewportContainer.new()
	svc.set_anchors_preset(Control.PRESET_FULL_RECT)
	svc.stretch = true
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_viewer_panel.add_child(svc)

	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = false
	_viewport.msaa_3d = Viewport.MSAA_2X
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	svc.add_child(_viewport)
	_build_viewer_scene()

	var hint := Label.new()
	hint.text = "Drag to orbit · wheel to zoom · double-click to reset"
	hint.add_theme_color_override("font_color", Color(0.55, 0.58, 0.66))
	hint.add_theme_font_size_override("font_size", 12)
	col.add_child(hint)

	# Directly under the 3D preview: the 3D-model assets section (Change 3D model…).
	_model_assets_box = VBoxContainer.new()
	_model_assets_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_model_assets_box.add_theme_constant_override("separation", 6)
	col.add_child(_model_assets_box)

	# The 2D picture preview.
	_image_caption = Label.new()
	_image_caption.text = "2D picture"
	_image_caption.add_theme_color_override("font_color", Color(0.7, 0.72, 0.8))
	col.add_child(_image_caption)

	_image_rect = TextureRect.new()
	_image_rect.custom_minimum_size = Vector2(0, 150)
	_image_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_image_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	col.add_child(_image_rect)

	# Directly under the 2D picture: the profile-image assets section (the applied path + Apply / Clear
	# buttons; the thumbnail-grid PICKER itself lives in the left form pane, under the stats).
	_image_assets_box = VBoxContainer.new()
	_image_assets_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_image_assets_box.add_theme_constant_override("separation", 6)
	col.add_child(_image_assets_box)
	return col


func _build_viewer_scene() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.10, 0.11, 0.14)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.52, 0.58)
	env.ambient_light_energy = 1.0
	var we := WorldEnvironment.new()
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

	_model_root = Node3D.new()
	_model_root.name = "ModelRoot"
	_viewport.add_child(_model_root)
	_update_camera()


# ---------------------------------------------------------------------------
# Faction + object dropdowns
# ---------------------------------------------------------------------------

func _populate_factions() -> void:
	_faction_opt.clear()
	for i: int in EILibrary.S25_GUILDS.size():
		var g: int = EILibrary.S25_GUILDS[i]
		_faction_opt.add_item(EILibrary.faction_def(g).display_name, g)
		_faction_opt.set_item_metadata(i, g)
	_faction_opt.selected = 0
	_faction = EILibrary.S25_GUILDS[0]


func _on_faction_selected(idx: int) -> void:
	_faction = int(_faction_opt.get_item_metadata(idx))
	_populate_objects()
	_select_first_real_object()


## Rebuild the object dropdown for the current faction (buildings, ships, identity, then the faction's
## unit / gear / god-ability cards).
func _populate_objects() -> void:
	_object_opt.clear()
	_object_entries.clear()

	_add_group("— BUILDINGS —")
	for def: EIBuildingDef in EILibrary.building_defs():
		_add_object(EILibrary.display_name_for(def, _faction), {"kind": Kind.BUILDING, "id": def.id})

	_add_group("— SHIPS —")
	for sdef: EIShipDef in EILibrary.ship_defs():
		_add_object(sdef.display_name, {"kind": Kind.SHIP, "id": sdef.id})

	_add_group("— IDENTITY —")
	_add_object("Faction Identity & Colors", {"kind": Kind.IDENTITY})

	var cards: Array[CardDefinition] = _faction_cards()
	_add_card_group("— UNITS —", cards, [Constants.CardClass.MINION, Constants.CardClass.ICON], Kind.UNIT)
	_add_card_group("— RESEARCH / GEAR —", cards, [Constants.CardClass.GEAR], Kind.GEAR)
	_add_card_group("— GOD ABILITIES —", cards, [Constants.CardClass.SPECIAL], Kind.GOD)


func _faction_cards() -> Array[CardDefinition]:
	var out: Array[CardDefinition] = []
	for c: CardDefinition in CardDatabase.get_all_cards():
		if c.season == Constants.Season.S25 and c.faction == _faction:
			out.append(c)
	out.sort_custom(func(a: CardDefinition, b: CardDefinition) -> bool:
		if a.rarity != b.rarity:
			return a.rarity < b.rarity
		return a.card_name.naturalnocasecmp_to(b.card_name) < 0)
	return out


func _add_card_group(title: String, cards: Array[CardDefinition], classes: Array, kind: int) -> void:
	var added: bool = false
	for c: CardDefinition in cards:
		if c.card_class in classes:
			if not added:
				_add_group(title)
				added = true
			var label: String = c.card_name if not c.card_name.is_empty() else str(c.id)
			_add_object("   " + label, {"kind": kind, "card_id": c.id})


func _add_group(title: String) -> void:
	_object_opt.add_separator(title)
	_object_entries.append({"kind": -1})


func _add_object(label: String, entry: Dictionary) -> void:
	_object_opt.add_item(label)
	_object_entries.append(entry)


func _select_first_real_object() -> void:
	for i: int in _object_entries.size():
		if int(_object_entries[i].get("kind", -1)) != -1:
			_object_opt.select(i)
			_on_object_selected(i)
			return


func _on_object_selected(idx: int) -> void:
	if idx < 0 or idx >= _object_entries.size():
		return
	var entry: Dictionary = _object_entries[idx]
	if int(entry.get("kind", -1)) == -1:
		return  # a separator — ignore
	_current_entry = entry
	_show_object(entry)


# ---------------------------------------------------------------------------
# Per-object forms
# ---------------------------------------------------------------------------

func _show_object(entry: Dictionary) -> void:
	_clear_form()
	_clear_asset_sections()  # buildings / ships repopulate the right-pane asset sections below
	_set_status("")
	match int(entry["kind"]):
		Kind.BUILDING:
			_build_building_form(EILibrary.building_def(entry["id"]))
		Kind.SHIP:
			_build_ship_form(EILibrary.ship_def(entry["id"]))
		Kind.IDENTITY:
			_build_identity_form(EILibrary.faction_def(_faction))
		_:
			_build_card_form(CardDatabase.get_card(entry["card_id"]), int(entry["kind"]))


func _build_building_form(def: EIBuildingDef) -> void:
	if def == null:
		return
	_form_box.add_child(_section("Building — %s" % str(def.id)))

	var fd: EIFactionDef = EILibrary.faction_def(_faction)
	var name_edit := LineEdit.new()
	name_edit.text = EILibrary.display_name_for(def, _faction)
	name_edit.text_changed.connect(func(t: String) -> void:
		fd.building_names[String(def.id)] = t
		_refresh_current_object_label())
	_form_box.add_child(_labeled("Display name (this faction)", name_edit))

	_form_box.add_child(_section("Resource cost"))
	for kind: int in EILibrary.ALL_RESOURCES:
		_form_box.add_child(_labeled(String(EILibrary.RESOURCE_NAMES[kind]), _cost_spin(def.cost, kind)))

	_form_box.add_child(_section("Stats"))
	_form_box.add_child(_labeled("Max HP", _int_spin(def.hp, 1, 100000, func(v: int) -> void: def.hp = v)))
	_form_box.add_child(_labeled("Footprint", _float_spin(def.footprint, 0.5, 20.0, 0.05, func(v: float) -> void: def.footprint = v)))
	_form_box.add_child(_labeled("Build labour", _float_spin(def.build_cost, 1.0, 1000.0, 1.0, func(v: float) -> void: def.build_cost = v)))
	_form_box.add_child(_labeled("Max level", _int_spin(def.max_level, 1, 8, func(v: int) -> void: def.max_level = v)))
	_form_box.add_child(_labeled("Population provided", _int_spin(def.pop_provided, 0, 50, func(v: int) -> void: def.pop_provided = v)))
	if def.garrison_kind != EIBuildingDef.Garrison.NONE:
		_form_box.add_child(_labeled("Garrison capacity", _int_spin(def.garrison_capacity, 0, 50, func(v: int) -> void: def.garrison_capacity = v)))
	if def.attack_range > 0.0:
		_form_box.add_child(_labeled("Attack range", _float_spin(def.attack_range, 0.0, 40.0, 0.5, func(v: float) -> void: def.attack_range = v)))
		_form_box.add_child(_labeled("Projectile damage", _int_spin(def.projectile_damage, 0, 1000, func(v: int) -> void: def.projectile_damage = v)))
	if def.food_per_harvest > 0:
		_form_box.add_child(_labeled("Food per harvest", _int_spin(def.food_per_harvest, 0, 1000, func(v: int) -> void: def.food_per_harvest = v)))

	_build_asset_sections(
		func() -> String: return EILibrary.building_model_path(def.id, _faction, 1),
		func(p: String) -> void: fd.building_model_overrides[String(def.id)] = p,
		func() -> String: return EILibrary.building_thumb_path(def.id, _faction),
		func(p: String) -> void: fd.building_thumb_overrides[String(def.id)] = p,
		"%s_%s" % [EILibrary.faction_key(_faction), str(def.id)])

	_preview_model(EILibrary.building_model_path(def.id, _faction, 1), def.model_shape, EILibrary.faction_fill_color(_faction))
	_set_image_from_path(EILibrary.building_thumb_path(def.id, _faction))


func _build_ship_form(sdef: EIShipDef) -> void:
	if sdef == null:
		return
	_form_box.add_child(_section("Ship — %s" % str(sdef.id)))

	var name_edit := LineEdit.new()
	name_edit.text = sdef.display_name
	name_edit.text_changed.connect(func(t: String) -> void:
		sdef.display_name = t
		_refresh_current_object_label())
	_form_box.add_child(_labeled("Display name", name_edit))

	_form_box.add_child(_section("Resource cost"))
	for kind: int in EILibrary.ALL_RESOURCES:
		_form_box.add_child(_labeled(String(EILibrary.RESOURCE_NAMES[kind]), _cost_spin(sdef.cost, kind)))

	_form_box.add_child(_section("Stats"))
	_form_box.add_child(_labeled("Max HP", _int_spin(sdef.hp, 1, 100000, func(v: int) -> void: sdef.hp = v)))
	_form_box.add_child(_labeled("Build time (s)", _float_spin(sdef.build_time, 1.0, 120.0, 1.0, func(v: float) -> void: sdef.build_time = v)))
	_form_box.add_child(_labeled("Population cost", _int_spin(sdef.pop_cost, 0, 50, func(v: int) -> void: sdef.pop_cost = v)))
	_form_box.add_child(_labeled("Garrison capacity", _int_spin(sdef.garrison_capacity, 0, 50, func(v: int) -> void: sdef.garrison_capacity = v)))
	_form_box.add_child(_labeled("Attack range", _float_spin(sdef.attack_range, 0.0, 40.0, 0.5, func(v: float) -> void: sdef.attack_range = v)))
	_form_box.add_child(_labeled("Projectile damage", _int_spin(sdef.projectile_damage, 0, 1000, func(v: int) -> void: sdef.projectile_damage = v)))
	if sdef.can_fish:
		_form_box.add_child(_labeled("Fish capacity", _int_spin(sdef.fish_capacity, 0, 1000, func(v: int) -> void: sdef.fish_capacity = v)))

	_build_asset_sections(
		func() -> String: return EILibrary.ship_model_path(sdef.id),
		func(p: String) -> void: sdef.model_path = p,
		func() -> String: return sdef.thumbnail_path,
		func(p: String) -> void: sdef.thumbnail_path = p,
		"ship_%s" % str(sdef.id))

	_preview_model(EILibrary.ship_model_path(sdef.id), sdef.model_shape, EILibrary.faction_fill_color(_faction))
	_set_image_from_path(sdef.thumbnail_path)


func _build_identity_form(fd: EIFactionDef) -> void:
	if fd == null:
		return
	_form_box.add_child(_section("Faction Identity & Colors"))

	var name_edit := LineEdit.new()
	name_edit.text = fd.display_name
	name_edit.text_changed.connect(func(t: String) -> void:
		fd.display_name = t
		_faction_opt.set_item_text(_faction_opt.selected, t))
	_form_box.add_child(_labeled("Display name", name_edit))

	var fill_pick := ColorPickerButton.new()
	fill_pick.custom_minimum_size = Vector2(0, 30)
	fill_pick.color = fd.fill_color
	fill_pick.color_changed.connect(func(c: Color) -> void:
		fd.fill_color = c
		_preview_model(EILibrary.building_model_path(&"command_center", _faction, 1), 2, c))
	_form_box.add_child(_labeled("Primary color (building 'Main')", fill_pick))

	var sec_pick := ColorPickerButton.new()
	sec_pick.custom_minimum_size = Vector2(0, 30)
	sec_pick.color = fd.secondary_color
	sec_pick.color_changed.connect(func(c: Color) -> void:
		fd.secondary_color = c
		_preview_model(EILibrary.building_model_path(&"command_center", _faction, 1), 2, fd.fill_color))
	_form_box.add_child(_labeled("Secondary color (building 'Secondary')", sec_pick))

	var edge_pick := ColorPickerButton.new()
	edge_pick.custom_minimum_size = Vector2(0, 30)
	edge_pick.color = fd.edge_color
	edge_pick.color_changed.connect(func(c: Color) -> void: fd.edge_color = c)
	_form_box.add_child(_labeled("Edge color (EI-local)", edge_pick))

	var art_opt := OptionButton.new()
	art_opt.add_item("IL")
	art_opt.add_item("TF")
	art_opt.selected = 1 if fd.art_code == "TF" else 0
	art_opt.item_selected.connect(func(i: int) -> void:
		fd.art_code = "TF" if i == 1 else "IL"
		_preview_model(EILibrary.building_model_path(&"command_center", _faction, 1), 2, fd.fill_color))
	_form_box.add_child(_labeled("Building art set", art_opt))

	var note := Label.new()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_color_override("font_color", Color(0.6, 0.62, 0.7))
	note.text = "Primary/Secondary repaint the building art's 'Main'/'Secondary' material slots at load, so one model serves every faction. Color edits stay local to Empire Icon (they do not change the game-wide guild colors)."
	_form_box.add_child(note)

	_preview_model(EILibrary.building_model_path(&"command_center", _faction, 1), 2, fd.fill_color)
	_set_image_from_path("")


func _build_card_form(card: CardDefinition, kind: int) -> void:
	if card == null:
		return
	_form_box.add_child(_section("%s — %s" % [_kind_title(kind), card.card_name]))

	_form_box.add_child(_read_row("ID", str(card.id)))
	_form_box.add_child(_read_row("Rarity", Constants.Rarity.keys()[card.rarity]))
	_form_box.add_child(_read_row("Class", Constants.CardClass.keys()[card.card_class]))
	_form_box.add_child(_read_row("Stats", "HP %d · ATK %d · DEF %d · SPD %d" % [card.hp, card.attack, card.defense, card.speed]))

	var note := Label.new()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_color_override("font_color", Color(0.6, 0.62, 0.7))
	note.text = "Units, gear (research) and god abilities are cards. Edit their stats, art and abilities — and save to core — in the Card Editor."
	_form_box.add_child(note)

	var edit_btn := Button.new()
	edit_btn.text = "Edit in Card Editor →"
	edit_btn.pressed.connect(func() -> void:
		var id: StringName = card.id
		# Embedded, jump to the sibling Card Editor tab; standalone, hand off through the host menu.
		if embedded and _tab_host != null and _tab_host.has_method("switch_to_card"):
			_tab_host.switch_to_card(id)
		elif _host != null and _host.has_method("open_card_editor"):
			_on_close_pressed()
			_host.call("open_card_editor", id)
		else:
			_set_status("No card editor host available.", false))
	_form_box.add_child(edit_btn)

	_preview_card(card)
	var tex: Texture2D = CardDatabase.get_card_texture(card.id)
	_image_caption.text = "Card art"
	_image_rect.texture = tex


# ---------------------------------------------------------------------------
# Asset sections (shared by building + ship forms)
#
# The 3D-model section + the profile-image Apply/Clear controls sit on the RIGHT pane (under the 3D
# preview / 2D picture, see _build_preview_column); the profile-image PICKER grid sits on the LEFT form
# pane, under the stats. Each is rebuilt per selected object; identity & card objects leave them empty.
# ---------------------------------------------------------------------------

func _build_asset_sections(get_model: Callable, set_model: Callable, get_thumb: Callable, set_thumb: Callable, base_name: String) -> void:
	_clear_asset_sections()

	# Remember the active object's profile-image accessors so the LEFT-pane picker grid and the RIGHT-pane
	# Apply / Clear buttons all act on the same object; pre-select the currently applied image.
	_img_get_thumb = get_thumb
	_img_set_thumb = set_thumb
	_img_base_name = base_name
	_img_selected_path = String(get_thumb.call())

	# 3D-model assets — directly under the 3D preview. A DROPDOWN of every GLB in the library (plus a
	# "(default model)" revert that clears the override), pre-selected to the current model.
	_model_assets_box.add_child(_section("Assets — 3D Model"))
	var model_lbl := Label.new()
	model_lbl.text = _short_path(String(get_model.call()))
	model_lbl.add_theme_color_override("font_color", Color(0.7, 0.72, 0.8))
	model_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var model_opt := OptionButton.new()
	_fill_model_dropdown(model_opt, String(get_model.call()))
	model_opt.item_selected.connect(func(idx: int) -> void:
		set_model.call(String(model_opt.get_item_metadata(idx)))
		model_lbl.text = _short_path(String(get_model.call()))
		_preview_model(String(get_model.call()), 2, EILibrary.faction_fill_color(_faction)))
	_model_assets_box.add_child(_labeled("3D model", model_opt))
	_model_assets_box.add_child(model_lbl)

	# Profile-image controls — directly under the 2D picture: the applied path + Apply / Clear. (The
	# picker grid that chooses WHICH image lives on the left, under the stats — see _build_left_image_library.)
	_image_assets_box.add_child(_section("Assets — Profile Image"))
	_img_path_label = Label.new()
	_img_path_label.text = _short_path(String(get_thumb.call()))
	_img_path_label.add_theme_color_override("font_color", Color(0.7, 0.72, 0.8))
	_img_path_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	var apply_btn := Button.new()
	apply_btn.text = "Apply profile image"
	apply_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	apply_btn.pressed.connect(_apply_profile_image)
	btn_row.add_child(apply_btn)
	var clear_btn := Button.new()
	clear_btn.text = "Clear profile image"
	clear_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clear_btn.pressed.connect(_clear_profile_image)
	btn_row.add_child(clear_btn)
	_image_assets_box.add_child(btn_row)
	_image_assets_box.add_child(_img_path_label)

	# Profile-image PICKER — on the LEFT form pane, beneath the stats.
	_build_left_image_library()


## The profile-image PICKER, moved into the LEFT form pane (beneath the stats): an "Upload…" button that
## imports a NEW picture off the OS file browser into the codebase, above a thumbnail GRID of pictures
## already in the codebase. Clicking a thumbnail SELECTS it (highlighted + previewed); the right-pane
## "Apply profile image" commits the selection, "Clear profile image" removes it.
func _build_left_image_library() -> void:
	_form_box.add_child(_section("Profile Image Library"))
	var note := Label.new()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_color_override("font_color", Color(0.6, 0.62, 0.7))
	note.text = "Pick a picture, then press 'Apply profile image' (right). Upload… imports a new one."
	_form_box.add_child(note)

	var upload := Button.new()
	upload.text = "Upload…"
	upload.pressed.connect(func() -> void:
		_open_image_dialog(func(src: String) -> void:
			var dest: String = _import_image(src, _img_base_name)
			if dest == "":
				_set_status("Could not import image.", false)
				return
			_image_scanned = false  # force a rescan so the freshly imported picture appears
			_fill_left_image_grid()
			_select_image(dest)))
	_form_box.add_child(upload)

	_img_grid = FlowContainer.new()
	_img_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_img_grid.add_theme_constant_override("h_separation", 6)
	_img_grid.add_theme_constant_override("v_separation", 6)
	_form_box.add_child(_img_grid)
	_fill_left_image_grid()


## (Re)build the left-pane thumbnail grid from the cached codebase image scan. Each thumbnail SELECTS its
## res:// path on click (committed by Apply); the active selection is highlighted.
func _fill_left_image_grid() -> void:
	if _img_grid == null or not is_instance_valid(_img_grid):
		return
	for c: Node in _img_grid.get_children():
		c.queue_free()
	_img_grid_cells.clear()
	var images: Array[Dictionary] = _scanned_images()
	if images.is_empty():
		var empty := Label.new()
		empty.text = "No pictures in the codebase yet — use Upload… to add one."
		empty.add_theme_color_override("font_color", Color(0.7, 0.72, 0.8))
		_img_grid.add_child(empty)
		return
	for m: Dictionary in images:
		var path: String = String(m["path"])
		var tex: Texture2D = EILibrary.load_image_texture(path)
		if tex == null:
			continue
		var tb := TextureButton.new()
		tb.texture_normal = tex
		tb.ignore_texture_size = true
		tb.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		tb.custom_minimum_size = Vector2(72, 72)
		tb.tooltip_text = String(m["name"])
		tb.pressed.connect(_select_image.bind(path))
		_img_grid.add_child(tb)
		_img_grid_cells.append({"button": tb, "path": path})
	_highlight_selected_image()


## The codebase image scan, cached (so switching objects doesn't re-walk the disk); rescanned after an
## Upload sets _image_scanned = false.
func _scanned_images() -> Array[Dictionary]:
	if not _image_scanned:
		_image_scan = ImageLibrary.scan_images(IMAGE_SCAN_ROOTS)
		_image_scanned = true
	return _image_scan


## Select (but don't yet commit) a library picture as the candidate profile image: highlight it in the
## grid and show it in the 2D preview. "Apply profile image" commits it to the object.
func _select_image(path: String) -> void:
	_img_selected_path = path
	_highlight_selected_image()
	_set_image_from_path(path)


## Brighten the selected thumbnail and dim the rest (no dimming when nothing is selected).
func _highlight_selected_image() -> void:
	for cell: Dictionary in _img_grid_cells:
		var tb: TextureButton = cell["button"]
		if not is_instance_valid(tb):
			continue
		if _img_selected_path == "" or String(cell["path"]) == _img_selected_path:
			tb.modulate = Color(1.0, 1.0, 1.0, 1.0)
		else:
			tb.modulate = Color(0.5, 0.5, 0.55, 1.0)


## Commit the selected library picture as the object's profile image (the "Apply profile image" button).
func _apply_profile_image() -> void:
	if not _img_set_thumb.is_valid():
		return
	if _img_selected_path == "":
		_set_status("Pick a picture from the library first.", false)
		return
	_img_set_thumb.call(_img_selected_path)
	if _img_path_label != null and is_instance_valid(_img_path_label):
		_img_path_label.text = _short_path(_img_selected_path)
	_set_image_from_path(_img_selected_path)
	_set_status("Profile image applied — Save to Core to persist.", true)


## Clear the object's profile image completely (the "Clear profile image" button) — the HUD build button
## falls back to the 3D thumbnail / pictograph.
func _clear_profile_image() -> void:
	if not _img_set_thumb.is_valid():
		return
	_img_set_thumb.call("")
	_img_selected_path = ""
	_highlight_selected_image()
	if _img_path_label != null and is_instance_valid(_img_path_label):
		_img_path_label.text = _short_path("")
	_set_image_from_path("")
	_set_status("Profile image cleared — Save to Core to persist.", true)


## Populate a 3D-model dropdown: a "(default model)" revert (clears the override → ""), then every GLB in
## the library; pre-selects the entry whose path matches `current`.
func _fill_model_dropdown(opt: OptionButton, current: String) -> void:
	opt.clear()
	opt.add_item("(default model)")
	opt.set_item_metadata(0, "")
	var sel: int = 0
	for m: Dictionary in GlbLibrary.scan_models():
		var path: String = String(m["path"])
		var idx: int = opt.item_count
		opt.add_item("%s  (%s)" % [String(m["name"]), String(m["category"])])
		opt.set_item_metadata(idx, path)
		if path == current:
			sel = idx
	opt.select(sel)


## Empties both right-pane asset sections and forgets the per-object image state (called before every
## object load; identity & cards keep them empty since they have no editable model / profile image). The
## left-pane picker grid lives in _form_box, so _clear_form() frees it — this just drops the dangling ref.
func _clear_asset_sections() -> void:
	if _model_assets_box != null:
		for c: Node in _model_assets_box.get_children():
			c.queue_free()
	if _image_assets_box != null:
		for c: Node in _image_assets_box.get_children():
			c.queue_free()
	_img_get_thumb = Callable()
	_img_set_thumb = Callable()
	_img_selected_path = ""
	_img_path_label = null
	_img_grid = null
	_img_grid_cells.clear()


# ---------------------------------------------------------------------------
# Save to core
# ---------------------------------------------------------------------------

func _on_save_pressed() -> void:
	if _current_entry.is_empty():
		return
	var kind: int = int(_current_entry.get("kind", -1))
	var err: int = OK
	match kind:
		Kind.BUILDING:
			err = _save_resource(EILibrary.building_def(_current_entry["id"]), EILibrary.building_def_path(_current_entry["id"]))
			if err == OK:
				err = _save_resource(EILibrary.faction_def(_faction), EILibrary.faction_def_path(_faction))
		Kind.SHIP:
			err = _save_resource(EILibrary.ship_def(_current_entry["id"]), EILibrary.ship_def_path(_current_entry["id"]))
		Kind.IDENTITY:
			err = _save_resource(EILibrary.faction_def(_faction), EILibrary.faction_def_path(_faction))
		_:
			_set_status("Cards save through the Card Editor (use the button above).", false)
			return
	if err != OK:
		_set_status("Save failed (error %d). Project files may be read-only." % err, false)
		return
	# Reload so the on-disk overrides become the live defs, then rebind the dropdown labels + form.
	var sel_idx: int = _object_opt.selected
	EILibrary.reload()
	_populate_objects()
	if sel_idx >= 0 and sel_idx < _object_entries.size():
		_object_opt.select(sel_idx)
		_on_object_selected(sel_idx)
	_set_status("Saved to core ✓", true)


func _save_resource(res: Resource, path: String) -> int:
	if res == null:
		return ERR_INVALID_PARAMETER
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	return ResourceSaver.save(res, path)


## Copy an external image into res://empire_icon/assets/thumbs/<base_name>.png (resized square).
## Returns the res:// destination path, or "" on failure.
func _import_image(src_path: String, base_name: String) -> String:
	var img := Image.new()
	if img.load(src_path) != OK:
		return ""
	img.resize(IMAGE_SIZE, IMAGE_SIZE, Image.INTERPOLATE_LANCZOS)
	DirAccess.make_dir_recursive_absolute(THUMBS_DIR)
	var dest: String = THUMBS_DIR + base_name + ".png"
	if img.save_png(dest) != OK:
		return ""
	return dest


# ---------------------------------------------------------------------------
# 3D / 2D preview
# ---------------------------------------------------------------------------

func _preview_model(path: String, fallback_shape: int, fill: Color) -> void:
	_clear_model()
	var model: Node3D = ModelMeshBuilder.build_fitted(path, 0.0, 3.0, 1.0) if path != "" else null
	if model == null:
		model = UnitModelFactory.build_primitive(fallback_shape, fill, EILibrary.faction_edge_color(_faction), 1.6, 0.9)
	else:
		# Show the faction recolor live in the preview. The form mutates the cached EIFactionDef in place,
		# so painting from its CURRENT (unsaved) colors makes the color pickers WYSIWYG.
		var fd: EIFactionDef = EILibrary.faction_def(_faction)
		EIFactionPainter.paint_with(model, fd.fill_color, fd.secondary_color)
	_model = model
	_model_root.add_child(model)
	_frame_model(GlbLibrary.merged_aabb(model))


func _preview_card(card: CardDefinition) -> void:
	_clear_model()
	_model = UnitModelFactory.build(card)
	_model_root.add_child(_model)
	_frame_model(GlbLibrary.merged_aabb(_model))


func _clear_model() -> void:
	if _model != null and is_instance_valid(_model):
		_model.queue_free()
	_model = null


func _frame_model(aabb: AABB) -> void:
	var diag: float = maxf(aabb.size.length(), 0.5)
	_focus = aabb.position + aabb.size * 0.5
	_distance = diag * 1.5
	_dist_min = diag * 0.15
	_dist_max = diag * 8.0
	_yaw = 0.6
	_pitch = -0.32
	_update_camera()


func _update_camera() -> void:
	if _cam == null:
		return
	var basis := Basis.from_euler(Vector3(_pitch, _yaw, 0.0))
	_cam.position = _focus + basis * Vector3(0.0, 0.0, _distance)
	_cam.look_at(_focus, Vector3.UP)
	_cam.near = maxf(0.01, _distance * 0.01)
	_cam.far = _distance * 4.0 + 100.0


func _on_viewer_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			return
		if mb.double_click:
			if _model != null:
				_frame_model(GlbLibrary.merged_aabb(_model))
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_distance = clampf(_distance * ZOOM_STEP, _dist_min, _dist_max)
			_update_camera()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_distance = clampf(_distance / ZOOM_STEP, _dist_min, _dist_max)
			_update_camera()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_turntable = false
			_yaw -= mm.relative.x * ORBIT_SENS
			_pitch = clampf(_pitch - mm.relative.y * ORBIT_SENS, PITCH_MIN, PITCH_MAX)
			_update_camera()
		elif mm.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			var basis := Basis.from_euler(Vector3(_pitch, _yaw, 0.0))
			_focus += basis * Vector3(-mm.relative.x, mm.relative.y, 0.0) * _distance * PAN_SENS
			_update_camera()


func _process(delta: float) -> void:
	if _turntable and _cam != null:
		_yaw += TURNTABLE_SPEED * delta
		_update_camera()


func _set_image_from_path(path: String) -> void:
	_image_caption.text = "Profile image"
	_image_rect.texture = EILibrary.load_image_texture(path)


# ---------------------------------------------------------------------------
# Small form helpers
# ---------------------------------------------------------------------------

func _clear_form() -> void:
	for c: Node in _form_box.get_children():
		c.queue_free()


func _section(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 16)
	l.add_theme_color_override("font_color", Color("#3FE0B0"))
	return l


func _labeled(text: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(170, 0)
	row.add_child(l)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row


func _read_row(label: String, value: String) -> HBoxContainer:
	var v := Label.new()
	v.text = value
	v.add_theme_color_override("font_color", Color(0.82, 0.85, 0.9))
	return _labeled(label, v)


func _int_spin(value: int, lo: int, hi: int, setter: Callable) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = 1
	s.value = value
	s.value_changed.connect(func(v: float) -> void: setter.call(int(v)))
	return s


func _float_spin(value: float, lo: float, hi: float, step: float, setter: Callable) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.value_changed.connect(func(v: float) -> void: setter.call(v))
	return s


## A SpinBox bound to one resource entry of a cost Dictionary (erases the key when set to 0 so cost
## captions stay clean).
func _cost_spin(cost: Dictionary, kind: int) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = 0
	s.max_value = 100000
	s.step = 5
	s.value = int(cost.get(kind, 0))
	s.value_changed.connect(func(v: float) -> void:
		if int(v) <= 0:
			cost.erase(kind)
		else:
			cost[kind] = int(v))
	return s


func _refresh_current_object_label() -> void:
	var idx: int = _object_opt.selected
	if idx < 0 or idx >= _object_entries.size():
		return
	var entry: Dictionary = _object_entries[idx]
	match int(entry.get("kind", -1)):
		Kind.BUILDING:
			_object_opt.set_item_text(idx, EILibrary.display_name_for(EILibrary.building_def(entry["id"]), _faction))
		Kind.SHIP:
			_object_opt.set_item_text(idx, EILibrary.ship_def(entry["id"]).display_name)


func _kind_title(kind: int) -> String:
	match kind:
		Kind.UNIT: return "Unit"
		Kind.GEAR: return "Research / Gear"
		Kind.GOD: return "God Ability"
		_: return "Card"


func _short_path(path: String) -> String:
	return "(none)" if path == "" else path.get_file()


func _mini_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", Color(0.65, 0.68, 0.75))
	return l


func _spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c


func _set_status(text: String, ok: bool = true) -> void:
	if _status == null:
		return
	_status.text = text
	_status.add_theme_color_override("font_color", Color(0.5, 0.8, 0.5) if ok else Color(0.9, 0.5, 0.5))


# ---------------------------------------------------------------------------
# Image upload dialog (the picker's "Upload…" imports a NEW picture off the OS file browser)
# ---------------------------------------------------------------------------

func _open_image_dialog(on_pick: Callable) -> void:
	if _file_dialog == null:
		_file_dialog = FileDialog.new()
		_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_file_dialog.filters = PackedStringArray(["*.png ; PNG", "*.jpg, *.jpeg ; JPEG", "*.webp ; WebP"])
		_file_dialog.size = Vector2i(640, 480)
		add_child(_file_dialog)
	for c: Dictionary in _file_dialog.file_selected.get_connections():
		_file_dialog.file_selected.disconnect(c["callable"])
	_file_dialog.file_selected.connect(func(p: String) -> void: on_pick.call(p))
	_file_dialog.popup_centered()


# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	# Embedded, Esc is routed by the host menu's handle_back() (so it closes the whole tabbed editor),
	# like the other menu sub-screens; only the standalone overlay handles its own Esc.
	if embedded:
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_close_pressed()


func _on_close_pressed() -> void:
	_clear_model()
	closed.emit()
	var parent: Node = get_parent()
	if parent is CanvasLayer:
		parent.queue_free()
	else:
		queue_free()
