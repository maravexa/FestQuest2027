## ClothingEditor — a dev tool that turns ONE shipped garment into many: pick a base OutfitItem, dye it in
## up to three colour roles (MAIN / ALT / ACCENT), tune finish (metallic / roughness / glow), scale and
## skin-offset, preview it live on a mannequin (any created character) or floating on its own, then save it
## as a NEW OutfitItem variant — to the game core (an OutfitItem + OutfitDefinition .tres pair) or to the
## per-profile custom mod (an outfits.json entry). It is the wardrobe analogue of the Character Creator:
## load a base, customise, Save to Core / Save to Mod.
##
## The variant reuses the base garment's mesh (same `mesh_paths`) and only changes its `material_maps` /
## `fit_scale` / `skin_offset`, so a dozen palettes cost one GLB. The dye math is the SHARED ClothingDyer
## (also the runtime equip path), so what the preview shows is exactly what the game renders.
##
## Opened as a self-freeing CanvasLayer overlay (like ObjectEditor / CutsceneEditor) via open_for().
class_name ClothingEditor
extends Control

signal closed

## Where a Save-to-Core variant's two .tres land (mirrors OutfitItemRegistry / OutfitRegistry scan dirs).
const CORE_ITEMS_DIR: String = "res://shared/data/outfits/items/"
const CORE_OUTFITS_DIR: String = "res://shared/data/outfits/"
## The per-profile custom-content mod a Save-to-Mod variant joins (shared with the Character Creator).
const CUSTOM_MOD_ID: String = "_custom_cards"

## Orbit-preview tuning.
const ORBIT_SENS: float = 0.01
const PITCH_MIN: float = -1.4
const PITCH_MAX: float = 1.4
const ZOOM_STEP: float = 0.88
const DEFAULT_SKIN_OFFSET: float = 0.005

## Dye-role display order + labels (keys match ClothingDyer.ROLE_KEYS values).
const ROLE_ROWS: Array[Dictionary] = [
	{"key": "main", "role": ClothingDyer.Role.MAIN, "label": "Main"},
	{"key": "alt", "role": ClothingDyer.Role.ALT, "label": "Alt"},
	{"key": "accent", "role": ClothingDyer.Role.ACCENT, "label": "Accent"},
]

## What the editor is dyeing — a worn garment (OutfitItem) or a hairstyle (CosmeticItem). The dye/finish
## UI, preview rig and ClothingDyer pipeline are identical; only the base list, preview build and save
## targets switch.
const TARGET_GARMENT: int = 0
const TARGET_HAIR: int = 1
## Core dir for hairstyle/eyebrow CosmeticItem .tres (scanned by CosmeticsCatalog).
const CORE_COSMETICS_DIR: String = "res://shared/data/cosmetics/"

# ── Base + working state ─────────────────────────────────────────────────────────────────────────────
var _target: int = TARGET_GARMENT
var _items: Array[OutfitItem] = []
var _cosmetics: Array[CosmeticItem] = []
var _base_item: OutfitItem = null
var _base_cosmetic: CosmeticItem = null
## Dyeable surfaces of the current base (ClothingDyer.inspect output).
var _surfaces: Array[Dictionary] = []
## surface_key(String) → ClothingDyer.Role.
var _roles: Dictionary = {}
## role_key(String) → Color.
var _colors: Dictionary = {"main": Color.WHITE, "alt": Color.WHITE, "accent": Color.WHITE}
## role_key(String) → { metallic, roughness, emission: Color, emission_energy }.
var _finish: Dictionary = {}
var _fit_scale: float = 1.0
var _skin_offset: float = DEFAULT_SKIN_OFFSET
var _name: String = ""
var _desc: String = ""

## Texture-tint recipe: how the garment_tint shader recolours regions WITHIN a surface (vs a flat multiply).
## "off" = flat dye. The recipe applies to every surface of the garment.
var _tint_mode: String = "off"
var _tint_split_lo: float = 0.33
var _tint_split_hi: float = 0.66
var _tint_mask_path: String = ""
var _tint_stripe_count: float = 6.0
var _tint_stripe_axis: int = 0
var _tint_stripe_width: float = 0.5
var _tint_stripe_roles: int = 2
var _tint_mode_option: OptionButton = null
var _tint_params_box: VBoxContainer = null

# ── Preview ──────────────────────────────────────────────────────────────────────────────────────────
var _mannequin_mode: bool = true
var _char_ids: Array[StringName] = []
var _char_id: StringName = &""
var _viewport: SubViewport = null
var _cam: Camera3D = null
var _world_root: Node3D = null
var _preview_model: Node3D = null
var _floating_root: Node3D = null
var _yaw: float = 0.5
var _pitch: float = -0.15
var _distance: float = 3.0
var _focus: Vector3 = Vector3.ZERO

# ── UI refs ──────────────────────────────────────────────────────────────────────────────────────────
var _item_list: ItemList = null
var _char_option: OptionButton = null
var _mode_toggle: CheckButton = null
var _target_toggle: CheckButton = null
var _surface_rows: VBoxContainer = null
var _role_block: Dictionary = {}
var _role_swatch: Dictionary = {}
var _role_metal: Dictionary = {}
var _role_rough: Dictionary = {}
var _role_glow: Dictionary = {}
var _role_glow_energy: Dictionary = {}
var _scale_slider: HSlider = null
var _offset_slider: HSlider = null
var _name_input: LineEdit = null
var _desc_input: LineEdit = null
var _status: Label = null
var _building_ui: bool = false


# ── Lifecycle ────────────────────────────────────────────────────────────────────────────────────────

## Instantiates the editor inside a dedicated high CanvasLayer over `host` (running while the host is
## paused), mirroring ObjectEditor.open_for. Returns the editor.
static func open_for(host: Node) -> ClothingEditor:
	var editor: ClothingEditor = (load("res://ff27/scenes/clothing_editor.tscn") as PackedScene).instantiate() as ClothingEditor
	var layer := CanvasLayer.new()
	layer.name = "ClothingEditorLayer"
	layer.layer = 200
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	layer.add_child(editor)
	host.get_viewport().add_child(layer)
	return editor


func _ready() -> void:
	_building_ui = true  # suppress change handlers while controls are first created + seeded.
	_reset_finish()
	_build_ui()
	_reload_bases()
	_populate_item_list()
	_populate_characters()
	_building_ui = false
	_select_first_base()


## (Re)loads the base lists for both targets from their registries.
func _reload_bases() -> void:
	_items = OutfitItemRegistry.all_items()
	_cosmetics = CosmeticsCatalog.cosmetic_items(CosmeticItem.CATEGORY_HAIR)


## Selects the first base of the current target, or reports an empty library.
func _select_first_base() -> void:
	if _item_list.item_count > 0:
		_item_list.select(0)
		_select_base(0)
	else:
		_base_item = null
		_base_cosmetic = null
		var where: String = CORE_COSMETICS_DIR if _is_hair() else CORE_ITEMS_DIR
		_set_status("No base %s found under %s." % ["hairstyles" if _is_hair() else "garments", where], false)


func _is_hair() -> bool:
	return _target == TARGET_HAIR


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and (event as InputEventKey).keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_on_close()


# ── UI construction ──────────────────────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

	var backdrop := ColorRect.new()
	backdrop.color = Color(0.05, 0.05, 0.08, 0.6)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP  # swallow clicks meant for the host below.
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

	root.add_child(HSeparator.new())
	root.add_child(_build_bottom_bar())


func _build_top_bar() -> Control:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)

	var title := Label.new()
	MenuStyle.style_heading(title, "CLOTHING EDITOR", 26)
	bar.add_child(title)

	var tag := Label.new()
	tag.text = "dev tool · dye & finish garment variants"
	tag.add_theme_font_size_override("font_size", 14)
	tag.add_theme_color_override("font_color", Color(0.6, 0.6, 0.7))
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(tag)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)

	var close_btn := Button.new()
	close_btn.text = "Close (Esc)"
	MenuStyle.style_back_button(close_btn)
	close_btn.pressed.connect(_on_close)
	bar.add_child(close_btn)
	return bar


func _build_left_panel() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(260, 0)
	col.add_theme_constant_override("separation", 6)

	col.add_child(_section_label("Base item"))

	var search := LineEdit.new()
	search.placeholder_text = "Filter…"
	search.text_changed.connect(_on_search_changed)
	col.add_child(search)

	_item_list = ItemList.new()
	_item_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_item_list.item_selected.connect(_select_base)
	col.add_child(_item_list)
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
	hint.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	col.add_child(hint)
	return col


func _build_controls_panel() -> Control:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(320, 0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 6)
	scroll.add_child(col)

	# Target — garment vs hairstyle.
	col.add_child(_section_label("Target"))
	_target_toggle = CheckButton.new()
	_target_toggle.text = "Hair (off = garment)"
	_target_toggle.button_pressed = _is_hair()
	_target_toggle.toggled.connect(_on_target_toggled)
	col.add_child(_target_toggle)

	# Preview mode.
	col.add_child(_section_label("Preview"))
	_mode_toggle = CheckButton.new()
	_mode_toggle.text = "Mannequin (off = floating)"
	_mode_toggle.button_pressed = _mannequin_mode
	_mode_toggle.toggled.connect(_on_mode_toggled)
	col.add_child(_mode_toggle)

	_char_option = ThemedDropdown.make()
	_char_option.item_selected.connect(_on_character_selected)
	col.add_child(_char_option)

	# Dye roles.
	col.add_child(_section_label("Dye"))
	for row: Dictionary in ROLE_ROWS:
		_build_role_block(col, String(row["key"]), String(row["label"]))

	# Surface → role mapping.
	col.add_child(_section_label("Surfaces"))
	_surface_rows = VBoxContainer.new()
	_surface_rows.add_theme_constant_override("separation", 4)
	col.add_child(_surface_rows)

	# Texture tint — recolour regions WITHIN a surface (so a black trim / a stripe takes a DIFFERENT role
	# colour than the base cloth), instead of one flat multiply.
	col.add_child(_section_label("Texture Tint"))
	_tint_mode_option = ThemedDropdown.make()
	_tint_mode_option.add_item("Off — flat tint", 0)
	_tint_mode_option.add_item("Luminance (auto: light=Main, dark=Alt)", 1)
	_tint_mode_option.add_item("Mask (RGB → Main/Alt/Accent)", 2)
	_tint_mode_option.add_item("Stripes (procedural)", 3)
	_tint_mode_option.item_selected.connect(_on_tint_mode_selected)
	col.add_child(_tint_mode_option)
	_tint_params_box = VBoxContainer.new()
	_tint_params_box.add_theme_constant_override("separation", 4)
	col.add_child(_tint_params_box)

	# Fit.
	col.add_child(_section_label("Fit"))
	_scale_slider = _add_slider(col, "Scale", 0.7, 1.4, 0.01, 1.0, _on_scale_changed)
	_offset_slider = _add_slider(col, "Skin offset (mm)", 0.0, 30.0, 1.0, DEFAULT_SKIN_OFFSET * 1000.0, _on_offset_changed)

	# Identity.
	col.add_child(_section_label("Variant identity"))
	_name_input = LineEdit.new()
	_name_input.placeholder_text = "Variant name"
	_name_input.text_changed.connect(func(t: String) -> void: _name = t)
	col.add_child(_name_input)
	_desc_input = LineEdit.new()
	_desc_input.placeholder_text = "Description (optional)"
	_desc_input.text_changed.connect(func(t: String) -> void: _desc = t)
	col.add_child(_desc_input)
	return scroll


## A role block: header + colour swatch + metallic / roughness sliders + glow colour & energy. Wrapped in
## its own container so _update_role_availability can grey the whole block out when no surface uses the role.
func _build_role_block(parent: VBoxContainer, key: String, label: String) -> void:
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", 2)
	parent.add_child(block)
	_role_block[key] = block

	var header := HBoxContainer.new()
	var name_lbl := Label.new()
	name_lbl.text = label
	name_lbl.custom_minimum_size = Vector2(64, 0)
	header.add_child(name_lbl)
	var swatch := ColorPickerButton.new()
	swatch.custom_minimum_size = Vector2(120, 26)
	swatch.color = _colors[key]
	swatch.color_changed.connect(_on_role_color_changed.bind(key))
	header.add_child(swatch)
	_role_swatch[key] = swatch
	block.add_child(header)

	_role_metal[key] = _add_slider(block, "  metallic", 0.0, 1.0, 0.05, 0.0, _on_finish_changed.bind(key))
	_role_rough[key] = _add_slider(block, "  roughness", 0.0, 1.0, 0.05, 1.0, _on_finish_changed.bind(key))

	var glow_row := HBoxContainer.new()
	var glow_lbl := Label.new()
	glow_lbl.text = "  glow"
	glow_lbl.custom_minimum_size = Vector2(120, 0)
	glow_row.add_child(glow_lbl)
	var glow := ColorPickerButton.new()
	glow.custom_minimum_size = Vector2(80, 22)
	glow.color = Color.BLACK
	glow.color_changed.connect(_on_finish_changed.bind(key))
	glow_row.add_child(glow)
	_role_glow[key] = glow
	block.add_child(glow_row)
	_role_glow_energy[key] = _add_slider(block, "  glow energy", 0.0, 3.0, 0.1, 0.0, _on_finish_changed.bind(key))


func _build_bottom_bar() -> Control:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)

	var save_core := Button.new()
	save_core.text = "Save to Core"
	MenuStyle.style_start_button(save_core)
	save_core.pressed.connect(_on_save_core)
	bar.add_child(save_core)

	var save_mod := Button.new()
	save_mod.text = "Save to Mod"
	MenuStyle.style_menu_button(save_mod, 18, 160, 44)
	save_mod.pressed.connect(_on_save_mod)
	bar.add_child(save_mod)

	# Save just the Main/Alt/Accent colours + finish as a reusable ClothingPalette (a "tint code" any base
	# garment can wear) — geometry-independent, so it works regardless of which base is loaded.
	var save_pal := Button.new()
	save_pal.text = "Save Palette"
	save_pal.tooltip_text = "Save the current Main/Alt/Accent colours + finish as a reusable colourway (core)"
	MenuStyle.style_menu_button(save_pal, 18, 150, 44)
	save_pal.pressed.connect(_on_save_palette)
	bar.add_child(save_pal)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)

	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 14)
	bar.add_child(_status)
	return bar


# ── Small UI helpers ─────────────────────────────────────────────────────────────────────────────────

func _section_label(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text.to_upper()
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color(0.85, 0.72, 0.4))
	return lbl


## A labelled HSlider row; returns the slider. `on_change` receives the new float value.
func _add_slider(parent: VBoxContainer, label: String, lo: float, hi: float, step: float, value: float, on_change: Callable) -> HSlider:
	var row := HBoxContainer.new()
	var lbl := Label.new()
	lbl.text = label
	lbl.custom_minimum_size = Vector2(120, 0)
	row.add_child(lbl)
	var slider := HSlider.new()
	slider.min_value = lo
	slider.max_value = hi
	slider.step = step
	slider.value = value
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.custom_minimum_size = Vector2(120, 0)
	slider.value_changed.connect(func(v: float) -> void: on_change.call(v))
	row.add_child(slider)
	parent.add_child(row)
	return slider


func _set_status(text: String, ok: bool) -> void:
	if _status == null:
		return
	_status.text = text
	_status.add_theme_color_override("font_color", Color("#66CC66") if ok else Color("#CCAA33"))


# ── Population ───────────────────────────────────────────────────────────────────────────────────────

func _populate_item_list(filter: String = "") -> void:
	_item_list.clear()
	var needle: String = filter.strip_edges().to_lower()
	var bases: Array = (_cosmetics as Array) if _is_hair() else (_items as Array)
	for base: Resource in bases:
		var item_name: String = base.get("display_name")
		if item_name == "":
			item_name = String(base.get("id"))
		if needle == "" or needle in item_name.to_lower():
			var idx: int = _item_list.add_item(item_name)
			_item_list.set_item_metadata(idx, base)


func _populate_characters() -> void:
	_char_option.clear()
	_char_ids.clear()
	for entry: Dictionary in CharacterRoster.playable():
		var id: StringName = entry.get("id", &"")
		if id == &"":
			continue
		_char_option.add_item(str(entry.get("display_name", String(id))))
		_char_ids.append(id)
	if not _char_ids.is_empty():
		_char_id = _char_ids[0]


# ── Base selection / inspection ──────────────────────────────────────────────────────────────────────

func _select_base(list_index: int) -> void:
	var meta: Variant = _item_list.get_item_metadata(list_index)
	_base_item = meta as OutfitItem if meta is OutfitItem else null
	_base_cosmetic = meta as CosmeticItem if meta is CosmeticItem else null
	if not _has_base():
		return
	_inspect_and_seed()
	_fit_scale = _base_fit_scale()
	_skin_offset = _base_skin_offset()
	_name = "%s Variant" % _base_display_name()
	_desc = ""
	_sync_controls_from_state()
	_rebuild_surface_rows()
	_update_role_availability()
	_build_preview()
	_set_status("Loaded '%s' — %d dyeable surface(s)." % [_base_display_name(), _surfaces.size()], true)


func _has_base() -> bool:
	return _base_item != null or _base_cosmetic != null


## The base's display name (falls back to its id).
func _base_display_name() -> String:
	if _is_hair():
		if _base_cosmetic == null:
			return ""
		return _base_cosmetic.display_name if _base_cosmetic.display_name != "" else String(_base_cosmetic.id)
	if _base_item == null:
		return ""
	return _base_item.display_name if _base_item.display_name != "" else String(_base_item.id)


## The base garment / hair mesh path to inspect + (in floating mode) preview.
func _base_glb_path() -> String:
	if _is_hair():
		return CosmeticsCatalog.cosmetic_glb_path(_base_cosmetic) if _base_cosmetic != null else ""
	return _base_item.mesh_paths[0] if (_base_item != null and not _base_item.mesh_paths.is_empty()) else ""


## The base's already-saved dye map (so re-opening a variant restores its sliders).
func _base_maps() -> Dictionary:
	if _is_hair():
		return _base_cosmetic.material_maps if _base_cosmetic != null else {}
	return _base_item.material_maps if _base_item != null else {}


func _base_fit_scale() -> float:
	if _is_hair():
		return _base_cosmetic.fit_scale if _base_cosmetic != null else 1.0
	return _base_item.fit_scale if _base_item != null else 1.0


func _base_skin_offset() -> float:
	if not _is_hair() and _base_item != null and _base_item.skin_offset >= 0.0:
		return _base_item.skin_offset
	return DEFAULT_SKIN_OFFSET


## Inspects the base garment's surfaces, seeds default role assignment + swatch colours from its imported
## materials. A garment with no convention-named surface gets its first surface as MAIN, so the Main swatch
## always does something.
func _inspect_and_seed() -> void:
	_surfaces = []
	_roles = {}
	var probe: Node3D = _instance_garment()
	if probe != null:
		_surfaces = ClothingDyer.inspect(probe)
		probe.queue_free()
	var has_main: bool = false
	for s: Dictionary in _surfaces:
		var role: int = int(s["suggested_role"])
		_roles[String(s["key"])] = role
		if role == ClothingDyer.Role.MAIN:
			has_main = true
	if not has_main and not _surfaces.is_empty():
		_roles[String(_surfaces[0]["key"])] = ClothingDyer.Role.MAIN
	# Seed each role's swatch from the first surface that carries it.
	_colors = {"main": Color.WHITE, "alt": Color.WHITE, "accent": Color.WHITE}
	for s: Dictionary in _surfaces:
		var rk: String = String(ClothingDyer.ROLE_KEYS.get(int(_roles.get(String(s["key"]), 0)), ""))
		if rk != "" and _colors[rk] == Color.WHITE and s["base_color"] is Color:
			_colors[rk] = s["base_color"]
	_reset_finish()
	# If the chosen base is itself a saved dye variant, restore its exact role / colour / finish so it's
	# re-editable rather than re-seeded from the (undyed) imported materials.
	var saved: Dictionary = ClothingDyer.read_dye(_base_maps())
	if not (saved["roles"] as Dictionary).is_empty():
		for k: Variant in saved["roles"]:
			_roles[String(k)] = int(saved["roles"][k])
	if not (saved["colors"] as Dictionary).is_empty():
		for rk2: Variant in saved["colors"]:
			_colors[String(rk2)] = saved["colors"][rk2]
	if not (saved["finish"] as Dictionary).is_empty():
		for rk3: Variant in saved["finish"]:
			_finish[String(rk3)] = saved["finish"][rk3]
	# Restore the texture-tint recipe (all surfaces share one, so read the first); else reset to flat.
	_tint_mode = "off"
	_tint_mask_path = ""
	for k4: Variant in saved.get("tint", {}):
		var r: Dictionary = saved["tint"][k4]
		_tint_mode = str(r.get("mode", "off"))
		_tint_split_lo = float(r.get("split_lo", _tint_split_lo))
		_tint_split_hi = float(r.get("split_hi", _tint_split_hi))
		_tint_mask_path = str(r.get("mask_path", ""))
		_tint_stripe_count = float(r.get("stripe_count", _tint_stripe_count))
		_tint_stripe_axis = int(r.get("stripe_axis", _tint_stripe_axis))
		_tint_stripe_width = float(r.get("stripe_width", _tint_stripe_width))
		_tint_stripe_roles = int(r.get("stripe_role_count", _tint_stripe_roles))
		break


func _reset_finish() -> void:
	_finish = {}
	for key: String in ["main", "alt", "accent"]:
		_finish[key] = {"metallic": 0.0, "roughness": 1.0, "emission": Color.BLACK, "emission_energy": 0.0}


## A standalone instance of the base garment / hair mesh (for inspection + floating preview). Base items
## (garment glbs and conformed hair glbs) are imported, so they load as a PackedScene.
func _instance_garment() -> Node3D:
	var path: String = _base_glb_path()
	if path == "":
		return null
	var packed: PackedScene = load(path) as PackedScene
	if packed == null:
		push_warning("ClothingEditor: base mesh '%s' did not load." % path)
		return null
	return packed.instantiate() as Node3D


# ── Preview ──────────────────────────────────────────────────────────────────────────────────────────

func _build_preview() -> void:
	if _preview_model != null and is_instance_valid(_preview_model):
		_preview_model.queue_free()
	_preview_model = null
	_floating_root = null
	if not _has_base():
		return

	if _mannequin_mode and _char_id != &"":
		_preview_model = Node3D.new()
		_preview_model.name = "Mannequin"
		var entry: Dictionary = CharacterRoster.get_by_id(_char_id)
		PlayerAvatar.build_entry(_preview_model, entry)
		_world_root.add_child(_preview_model)
		var cos: Dictionary = PlayerCharacter.get_cosmetics(_char_id).duplicate()
		# Start from the character's DEFAULT clothing so the dyed item sits in context; rebuilding on every
		# change means the default set comes back the moment we stop overriding a slot (e.g. switch to Hair).
		var loadout: Dictionary = _char_loadout(_char_id)
		if _is_hair():
			# Wear the base hairstyle at neutral (Natural) colour so the baseline is the undyed hair; the
			# working dye is painted on top by _repaint. The default clothing stays as worn.
			cos["hair"] = _base_cosmetic.id
			cos["hair_color"] = 0
			cos.erase("hair_color_hex")
		else:
			# Swap the default body outfit for the garment we're dyeing; rigid gear (helmet, weapon, …)
			# stays. Dropping any skinned default outfit avoids two overlapping outfits regardless of how
			# the loadout keys the body slot.
			loadout = _without_skinned_outfits(loadout)
			loadout[OutfitDefinition.SLOT_ARMOR] = String(_base_item.id)
		PlayerAvatar.apply_cosmetics(_preview_model, cos)
		PlayerAvatar.apply_body_shape(_preview_model, cos)
		PlayerAvatar.apply_loadout(_preview_model, loadout)
	else:
		_floating_root = _instance_garment()
		if _floating_root != null:
			_floating_root.scale = Vector3.ONE * _fit_scale
			_preview_model = _floating_root
			_world_root.add_child(_preview_model)

	_frame_camera()
	_repaint()


## The meshes to dye: in mannequin mode only the worn garment parts (HumanoidOutfit prefix) or the worn
## hair (Cosmetic_Hair prefix), so the body / skin is never recoloured; in floating mode every mesh.
func _garment_meshes() -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if _preview_model == null or not is_instance_valid(_preview_model):
		return out
	if _mannequin_mode:
		if _is_hair():
			for n: Node in _preview_model.find_children("%sHair*" % HumanoidCosmetics.COSMETIC_PREFIX, "MeshInstance3D", true, false):
				out.append(n as MeshInstance3D)
		else:
			# Only the garment we're editing — its nodes are "CharOutfit_<id>_<part>" — so the default
			# clothing worn alongside it is never recoloured.
			var prefix: String = "%s%s_" % [HumanoidOutfit.OUTFIT_PREFIX, String(_base_item.id)]
			for n: Node in _preview_model.find_children("%s*" % HumanoidOutfit.OUTFIT_PREFIX, "MeshInstance3D", true, false):
				if n.name.begins_with(prefix):
					out.append(n as MeshInstance3D)
	else:
		if _preview_model is MeshInstance3D:
			out.append(_preview_model as MeshInstance3D)
		for n: Node in _preview_model.find_children("*", "MeshInstance3D", true, false):
			out.append(n as MeshInstance3D)
	return out


## Rebuilds the live material_maps from the working dye state and applies it to the garment meshes.
func _repaint() -> void:
	ClothingDyer.apply_to_meshes(_garment_meshes(), _working_material_maps())


func _working_material_maps() -> Dictionary:
	return ClothingDyer.build_material_maps(_roles, _colors, _finish, _tint_for_surfaces())


## The texture-tint recipe applied to every surface of the garment ({} = flat dye). The shader uses all
## three role colours per region, so the recipe carries only the MODE + structural params (colours come
## from _colors / the palette).
func _tint_for_surfaces() -> Dictionary:
	if _tint_mode == "off" or _tint_mode == "":
		return {}
	var recipe: Dictionary = {"mode": _tint_mode}
	if _tint_mode == "luminance":
		recipe["split_lo"] = _tint_split_lo
		recipe["split_hi"] = _tint_split_hi
	elif _tint_mode == "mask":
		var path: String = _resolved_mask_path()
		if path != "":
			recipe["mask_path"] = path
	elif _tint_mode == "stripes":
		recipe["stripe_count"] = _tint_stripe_count
		recipe["stripe_axis"] = _tint_stripe_axis
		recipe["stripe_width"] = _tint_stripe_width
		recipe["stripe_role_count"] = _tint_stripe_roles
	var out: Dictionary = {}
	for s: Dictionary in _surfaces:
		out[String(s["key"])] = recipe
	return out


## The mask texture path for mask mode: the explicit field, else an auto-detected `<garment>__tintmask.png`
## sibling of the base mesh (so dropping a mask next to the glb just works).
func _resolved_mask_path() -> String:
	if _tint_mask_path.strip_edges() != "":
		return _tint_mask_path.strip_edges()
	var base: String = _base_glb_path()
	if base == "":
		return ""
	var sibling: String = base.get_basename() + "__tintmask.png"
	return sibling if ResourceLoader.exists(sibling) else ""


func _on_tint_mode_selected(option_index: int) -> void:
	_tint_mode = ["off", "luminance", "mask", "stripes"][clampi(option_index, 0, 3)]
	_rebuild_tint_params()
	_repaint()


## Rebuilds the per-mode parameter controls under the Texture-Tint dropdown.
func _rebuild_tint_params() -> void:
	for child: Node in _tint_params_box.get_children():
		child.queue_free()
	match _tint_mode:
		"luminance":
			_add_slider(_tint_params_box, "  dark↔mid split", 0.1, 0.85, 0.02, _tint_split_lo,
					func(v: float) -> void: _set_tint_param("split_lo", v))
			_add_slider(_tint_params_box, "  mid↔light split", 0.15, 0.95, 0.02, _tint_split_hi,
					func(v: float) -> void: _set_tint_param("split_hi", v))
		"mask":
			var hint := Label.new()
			hint.text = "RGB mask: R→Main, G→Alt, B→Accent. Blank path = auto-detect a __tintmask.png sibling."
			hint.add_theme_font_size_override("font_size", 12)
			hint.add_theme_color_override("font_color", Color(0.6, 0.62, 0.7))
			hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_tint_params_box.add_child(hint)
			var path_in := LineEdit.new()
			path_in.placeholder_text = "res://…__tintmask.png"
			path_in.text = _tint_mask_path
			path_in.text_changed.connect(func(t: String) -> void: _set_tint_param("mask_path", t))
			_tint_params_box.add_child(path_in)
		"stripes":
			_add_slider(_tint_params_box, "  count", 2.0, 24.0, 1.0, _tint_stripe_count,
					func(v: float) -> void: _set_tint_param("stripe_count", v))
			_add_slider(_tint_params_box, "  width", 0.1, 0.9, 0.05, _tint_stripe_width,
					func(v: float) -> void: _set_tint_param("stripe_width", v))
			var axis := CheckButton.new()
			axis.text = "Vertical stripes (off = horizontal)"
			axis.button_pressed = _tint_stripe_axis == 1
			axis.toggled.connect(func(on: bool) -> void: _set_tint_param("stripe_axis", 1 if on else 0))
			_tint_params_box.add_child(axis)
			var three := CheckButton.new()
			three.text = "3 colours (off = 2)"
			three.button_pressed = _tint_stripe_roles == 3
			three.toggled.connect(func(on: bool) -> void: _set_tint_param("stripe_roles", 3 if on else 2))
			_tint_params_box.add_child(three)


## Applies a Texture-Tint parameter change and re-previews.
func _set_tint_param(key: String, value: Variant) -> void:
	match key:
		"split_lo":
			_tint_split_lo = float(value)
			if _tint_split_hi < _tint_split_lo + 0.05:
				_tint_split_hi = _tint_split_lo + 0.05
		"split_hi":
			_tint_split_hi = float(value)
		"mask_path":
			_tint_mask_path = str(value)
		"stripe_count":
			_tint_stripe_count = float(value)
		"stripe_width":
			_tint_stripe_width = float(value)
		"stripe_axis":
			_tint_stripe_axis = int(value)
		"stripe_roles":
			_tint_stripe_roles = int(value)
	_repaint()


## The character's default worn loadout ({slot_int: item_id}) from its CharacterDef, or {} for a built-in
## with none — the clothing the mannequin wears before we override the edited slot.
func _char_loadout(id: StringName) -> Dictionary:
	var def: CharacterDef = CharacterRegistry.get_def(id)
	return def.loadout.duplicate() if def != null else {}


## A copy of `loadout` with every skinned-outfit entry removed (keeps rigid gear) — so the dyed garment is
## the only worn outfit, no matter which slot key the default body outfit used.
func _without_skinned_outfits(loadout: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k: Variant in loadout:
		if not EquipmentData.is_skinned(str(loadout[k])):
			out[k] = loadout[k]
	return out


## Frames the camera on the ITEM being dyed (the garment / hair meshes) rather than the whole mannequin, so
## a hairstyle zooms to the head and a garment to the torso. Falls back to the whole scene when the item
## has no measurable bounds yet (e.g. an empty floating load).
func _frame_camera() -> void:
	var aabb: AABB = _item_aabb()
	if aabb.size == Vector3.ZERO:
		aabb = GlbLibrary.merged_aabb(_world_root)
	_focus = aabb.get_center()
	var diag: float = aabb.size.length()
	_distance = maxf(0.4, diag * 2.0)
	_update_camera()


## The world-space merged AABB of the meshes currently being dyed (so the camera frames just the item).
func _item_aabb() -> AABB:
	var bounds: AABB = AABB()
	var have: bool = false
	for mi: MeshInstance3D in _garment_meshes():
		if mi.mesh == null:
			continue
		var world: AABB = mi.global_transform * mi.get_aabb()
		if have:
			bounds = bounds.merge(world)
		else:
			bounds = world
			have = true
	return bounds if have else AABB()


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


# ── Control sync ─────────────────────────────────────────────────────────────────────────────────────

## Pushes the working state into the controls without triggering their change handlers (so re-selecting a
## base doesn't fire a cascade of repaints).
func _sync_controls_from_state() -> void:
	_building_ui = true
	for key: String in ["main", "alt", "accent"]:
		if _role_swatch.has(key):
			_role_swatch[key].color = _colors[key]
		var f: Dictionary = _finish[key]
		if _role_metal.has(key):
			_role_metal[key].value = float(f["metallic"])
		if _role_rough.has(key):
			_role_rough[key].value = float(f["roughness"])
		if _role_glow.has(key):
			_role_glow[key].color = f["emission"]
		if _role_glow_energy.has(key):
			_role_glow_energy[key].value = float(f["emission_energy"])
	if _scale_slider != null:
		_scale_slider.value = _fit_scale
	if _offset_slider != null:
		_offset_slider.value = _skin_offset * 1000.0
	if _name_input != null:
		_name_input.text = _name
	if _desc_input != null:
		_desc_input.text = _desc
	if _tint_mode_option != null:
		_tint_mode_option.select(["off", "luminance", "mask", "stripes"].find(_tint_mode))
		_rebuild_tint_params()
	_building_ui = false


## Rebuilds the per-surface role dropdowns for the current base.
func _rebuild_surface_rows() -> void:
	for child: Node in _surface_rows.get_children():
		child.queue_free()
	for s: Dictionary in _surfaces:
		var key: String = String(s["key"])
		var row := HBoxContainer.new()
		var lbl := Label.new()
		var nm: String = String(s["material_name"])
		lbl.text = nm if nm != "" else key
		lbl.custom_minimum_size = Vector2(150, 0)
		lbl.clip_text = true
		row.add_child(lbl)
		var opt := ThemedDropdown.make()
		opt.add_item("None", ClothingDyer.Role.NONE)
		opt.add_item("Main", ClothingDyer.Role.MAIN)
		opt.add_item("Alt", ClothingDyer.Role.ALT)
		opt.add_item("Accent", ClothingDyer.Role.ACCENT)
		opt.select(_role_option_index(int(_roles.get(key, 0))))
		opt.item_selected.connect(_on_surface_role_selected.bind(key, opt))
		row.add_child(opt)
		_surface_rows.add_child(row)


func _role_option_index(role: int) -> int:
	match role:
		ClothingDyer.Role.MAIN: return 1
		ClothingDyer.Role.ALT: return 2
		ClothingDyer.Role.ACCENT: return 3
		_: return 0


## Greys out a role block (colour + finish controls) when no surface is currently assigned to it — so a
## single-surface asset (only Main) shows Alt / Accent disabled, and assigning a surface to a role lights
## its block up dynamically.
func _update_role_availability() -> void:
	var used: Dictionary = {"main": false, "alt": false, "accent": false}
	for key: Variant in _roles:
		var rk: String = String(ClothingDyer.ROLE_KEYS.get(int(_roles[key]), ""))
		if rk != "":
			used[rk] = true
	for rk: String in ["main", "alt", "accent"]:
		var on: bool = bool(used[rk])
		if _role_block.has(rk):
			(_role_block[rk] as Control).modulate = Color(1, 1, 1, 1) if on else Color(1, 1, 1, 0.4)
		if _role_swatch.has(rk):
			(_role_swatch[rk] as ColorPickerButton).disabled = not on
		if _role_glow.has(rk):
			(_role_glow[rk] as ColorPickerButton).disabled = not on
		if _role_metal.has(rk):
			(_role_metal[rk] as HSlider).editable = on
		if _role_rough.has(rk):
			(_role_rough[rk] as HSlider).editable = on
		if _role_glow_energy.has(rk):
			(_role_glow_energy[rk] as HSlider).editable = on


# ── Change handlers ──────────────────────────────────────────────────────────────────────────────────

func _on_search_changed(text: String) -> void:
	_populate_item_list(text)


func _on_target_toggled(on: bool) -> void:
	_target = TARGET_HAIR if on else TARGET_GARMENT
	# Skin-offset is a garment-only knob (it insets the body under cloth) — hide it for hair.
	if _offset_slider != null and _offset_slider.get_parent() != null:
		(_offset_slider.get_parent() as Control).visible = not _is_hair()
	_populate_item_list()
	_select_first_base()


func _on_mode_toggled(on: bool) -> void:
	_mannequin_mode = on
	_char_option.disabled = not on
	_build_preview()


func _on_character_selected(index: int) -> void:
	if index < 0 or index >= _char_ids.size():
		return
	_char_id = _char_ids[index]
	if _mannequin_mode:
		_build_preview()


func _on_role_color_changed(color: Color, key: String) -> void:
	if _building_ui:
		return
	_colors[key] = color
	_repaint()


func _on_finish_changed(_v: Variant, key: String) -> void:
	if _building_ui:
		return
	var f: Dictionary = _finish[key]
	if _role_metal.has(key):
		f["metallic"] = _role_metal[key].value
	if _role_rough.has(key):
		f["roughness"] = _role_rough[key].value
	if _role_glow.has(key):
		f["emission"] = _role_glow[key].color
	if _role_glow_energy.has(key):
		f["emission_energy"] = _role_glow_energy[key].value
	_repaint()


func _on_surface_role_selected(option_index: int, key: String, opt: OptionButton) -> void:
	_roles[key] = opt.get_item_id(option_index)
	_update_role_availability()
	_repaint()


func _on_scale_changed(v: float) -> void:
	_fit_scale = v
	if _floating_root != null and is_instance_valid(_floating_root):
		_floating_root.scale = Vector3.ONE * _fit_scale  # cheap live nudge for floating preview.


func _on_offset_changed(v: float) -> void:
	_skin_offset = v / 1000.0


# ── Saving ───────────────────────────────────────────────────────────────────────────────────────────

## Builds a fresh OutfitItem variant of the base under `id` carrying the working dye / fit.
func _build_variant_item(id: String) -> OutfitItem:
	var item := OutfitItem.new()
	item.schema_version = OutfitItem.SCHEMA_VERSION
	item.id = StringName(id)
	item.display_name = _name.strip_edges()
	item.target_body_version = _base_item.target_body_version
	item.occupied_slots = _base_item.occupied_slots.duplicate()
	item.hide_mask = _base_item.hide_mask
	item.skin_offset = _skin_offset
	item.fit_mode = _base_item.fit_mode
	item.driven_channels = _base_item.driven_channels.duplicate()
	item.rigid_attach_bones = _base_item.rigid_attach_bones.duplicate()
	item.mesh_paths = _base_item.mesh_paths.duplicate()
	item.material_maps = _working_material_maps()
	item.fit_scale = _fit_scale
	return item


## The matching OutfitDefinition so the variant lists + equips in wardrobe pickers (mirrors what the
## wardrobe_register tool emits alongside each OutfitItem).
func _build_variant_def(id: String) -> OutfitDefinition:
	var def := OutfitDefinition.new()
	def.id = StringName(id)
	def.display_name = _name.strip_edges()
	def.description = _desc.strip_edges()
	def.slot = OutfitDefinition.SLOT_ARMOR
	def.parts = _base_item.mesh_paths.duplicate()
	def.hides = _base_item.hide_mask
	def.fit_scale = _fit_scale
	return def


func _on_save_core() -> void:
	if not _ready_to_save():
		return
	if _is_hair():
		_save_hair_core()
	else:
		_save_garment_core()


func _on_save_mod() -> void:
	if not _ready_to_save():
		return
	if _is_hair():
		_save_hair_mod()
	else:
		_save_garment_mod()


func _save_garment_core() -> void:
	var id: String = _sanitized_id()
	var item_path: String = CORE_ITEMS_DIR + id + ".tres"
	var def_path: String = CORE_OUTFITS_DIR + id + ".tres"
	DirAccess.make_dir_recursive_absolute(CORE_ITEMS_DIR)
	DirAccess.make_dir_recursive_absolute(CORE_OUTFITS_DIR)

	var err_item: int = ResourceSaver.save(_build_variant_item(id), item_path)
	var err_def: int = ResourceSaver.save(_build_variant_def(id), def_path)
	if err_item != OK or err_def != OK:
		_set_status("Save to core failed (item %d / def %d). Project files may be read-only." % [err_item, err_def], false)
		push_warning("ClothingEditor: save to core failed (item %d, def %d) for %s" % [err_item, err_def, id])
		return

	OutfitItemRegistry.reload()
	OutfitRegistry.reload_core()
	_reload_bases()
	_populate_item_list()
	_set_status("Saved core variant '%s' → %s" % [_name.strip_edges(), item_path.get_file()], true)


func _save_garment_mod() -> void:
	_pick_modpack("Save Outfit to Modpack", "outfits.json", _save_garment_mod_to)


func _save_garment_mod_to(mod_id: String, dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)

	var raw_id: String = _sanitized_id()
	var entry: Dictionary = _variant_to_json(raw_id)
	var all_outfits: Array = _load_json_array(dir + "outfits.json")
	all_outfits = all_outfits.filter(func(o: Dictionary) -> bool: return o.get("id", "") != raw_id)
	all_outfits.append(entry)
	_save_json_file(dir + "outfits.json", all_outfits)
	_reload_custom_mod(dir, mod_id)
	_set_status("Saved mod variant '%s'." % _name.strip_edges(), true)


# ── Hair variant saving ────────────────────────────────────────────────────────────────────────────

## Builds a fresh hairstyle CosmeticItem variant under `id`, reusing the base hair's glb (`file`) and
## provenance and carrying the working dye / scale.
func _build_variant_cosmetic(id: String) -> CosmeticItem:
	var ci := CosmeticItem.new()
	ci.schema_version = CosmeticItem.SCHEMA_VERSION
	ci.id = StringName(id)
	ci.display_name = _name.strip_edges()
	ci.category = CosmeticItem.CATEGORY_HAIR
	ci.file = _base_cosmetic.file
	ci.material_maps = _working_material_maps()
	ci.fit_scale = _fit_scale
	ci.license = _base_cosmetic.license
	ci.author = _base_cosmetic.author
	ci.source = _base_cosmetic.source
	return ci


func _save_hair_core() -> void:
	var id: String = _sanitized_id()
	var path: String = CORE_COSMETICS_DIR + id + ".tres"
	DirAccess.make_dir_recursive_absolute(CORE_COSMETICS_DIR)
	var err: int = ResourceSaver.save(_build_variant_cosmetic(id), path)
	if err != OK:
		_set_status("Save to core failed (error %d). Project files may be read-only." % err, false)
		push_warning("ClothingEditor: hair save to core failed (error %d) for %s" % [err, id])
		return
	CosmeticsCatalog.reload()
	_reload_bases()
	_populate_item_list()
	_set_status("Saved core hair variant '%s' → %s" % [_name.strip_edges(), path.get_file()], true)


func _save_hair_mod() -> void:
	_pick_modpack("Save Hair to Modpack", "cosmetics.json", _save_hair_mod_to)


func _save_hair_mod_to(mod_id: String, dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)

	var raw_id: String = _sanitized_id()
	var entry: Dictionary = {
		"id": raw_id,
		"display_name": _name.strip_edges(),
		"category": "hair",
		"file": _base_cosmetic.file,
		"fit_scale": _fit_scale,
		"material_maps": _working_material_maps(),
	}
	var all_cosmetics: Array = _load_json_array(dir + "cosmetics.json")
	all_cosmetics = all_cosmetics.filter(func(o: Dictionary) -> bool: return o.get("id", "") != raw_id)
	all_cosmetics.append(entry)
	_save_json_file(dir + "cosmetics.json", all_cosmetics)
	_reload_custom_mod(dir, mod_id)
	_set_status("Saved mod hair variant '%s'." % _name.strip_edges(), true)


# ── Palette saving ───────────────────────────────────────────────────────────────────────────────

## Saves the current Main/Alt/Accent colours + finish as a reusable ClothingPalette (core). Geometry-
## independent — works in any target/base — so it's the "tint code" any garment can wear via the creator.
func _on_save_palette() -> void:
	if _name.strip_edges() == "":
		_set_status("Enter a name before saving a palette.", false)
		return
	var id: String = _sanitized_id()
	var path: String = ClothingPaletteRegistry.PALETTE_DIR + id + ".tres"
	DirAccess.make_dir_recursive_absolute(ClothingPaletteRegistry.PALETTE_DIR)
	var pal := ClothingPalette.new()
	pal.schema_version = ClothingPalette.SCHEMA_VERSION
	pal.id = StringName(id)
	pal.display_name = _name.strip_edges()
	pal.main = _colors.get("main", Color.WHITE)
	pal.alt = _colors.get("alt", Color.WHITE)
	pal.accent = _colors.get("accent", Color.WHITE)
	pal.finish = _palette_finish()
	var err: int = ResourceSaver.save(pal, path)
	if err != OK:
		_set_status("Save palette failed (error %d). Project files may be read-only." % err, false)
		return
	ClothingPaletteRegistry.reload()
	_set_status("Saved palette '%s' → %s (wearable on any garment)" % [_name.strip_edges(), path.get_file()], true)


## The working finish as a palette finish dict — only roles with a non-default finish (so a colour-only
## palette stays {}). Emission is stored as a hex string (ClothingDyer reads either form).
func _palette_finish() -> Dictionary:
	var out: Dictionary = {}
	for rk: String in ["main", "alt", "accent"]:
		var f: Dictionary = _finish.get(rk, {})
		var entry: Dictionary = {}
		if float(f.get("metallic", 0.0)) > 0.0:
			entry["metallic"] = float(f["metallic"])
		if float(f.get("roughness", 1.0)) < 1.0:
			entry["roughness"] = float(f["roughness"])
		if float(f.get("emission_energy", 0.0)) > 0.0:
			entry["emission"] = (f.get("emission", Color.BLACK) as Color).to_html(false)
			entry["emission_energy"] = float(f["emission_energy"])
		if not entry.is_empty():
			out[rk] = entry
	return out


## Rewrites the custom-content mod manifest if needed and hot-reloads it so a just-saved variant is live.
func _reload_custom_mod(dir: String, mod_id: String = CUSTOM_MOD_ID) -> void:
	_ensure_custom_manifest(dir, mod_id)
	var mod_loader: Node = get_node_or_null("/root/ModLoader")
	if mod_loader != null:
		mod_loader.reload_mod(mod_id, dir)


## Opens the shared ModpackPicker and calls `on_chosen(mod_id, dir)` with the destination. Both mod
## saves in this editor (garment, hair) route through it, so "where did that go?" has one answer and
## one look across every editor in the game.
func _pick_modpack(title: String, file_name: String, on_chosen: Callable) -> void:
	if _profile() == null:
		_set_status("No active profile — can't save a mod variant.", false)
		return
	var picker := ModpackPicker.new()
	picker.setup(title, file_name)
	picker.chosen.connect(func(mod_id: String, dir: String) -> void:
		picker.queue_free()
		on_chosen.call(mod_id, dir))
	picker.canceled.connect(func() -> void: picker.queue_free())
	add_child(picker)
	picker.popup()


## A conforming outfits.json entry: OutfitDefinition fields + `conforming`/material_maps so ModLoader
## registers BOTH an OutfitDefinition (lists / equips) and a dyed OutfitItem (the Phase-2 render).
func _variant_to_json(raw_id: String) -> Dictionary:
	var slots: Array[String] = []
	for s: StringName in _base_item.occupied_slots:
		slots.append(String(s))
	var channels: Array[String] = []
	for c: StringName in _base_item.driven_channels:
		channels.append(String(c))
	return {
		"id": raw_id,
		"display_name": _name.strip_edges(),
		"description": _desc.strip_edges(),
		"slot": OutfitDefinition.SLOT_ARMOR,
		"parts": _base_item.mesh_paths.duplicate(),
		"mesh_paths": _base_item.mesh_paths.duplicate(),
		"hides": BodyRegion.to_string_array(_base_item.hide_mask),
		"slots": slots,
		"driven_channels": channels,
		"conforming": true,
		"fit_scale": _fit_scale,
		"skin_offset": _skin_offset,
		"material_maps": _working_material_maps(),
	}


func _ready_to_save() -> bool:
	if not _has_base():
		_set_status("Pick a base %s first." % ("hairstyle" if _is_hair() else "garment"), false)
		return false
	if _name.strip_edges() == "":
		_set_status("Enter a variant name before saving.", false)
		return false
	return true


func _sanitized_id() -> String:
	var raw: String = _name.strip_edges().to_lower().replace(" ", "_")
	var clean: String = ""
	for c: String in raw:
		if c.is_valid_identifier() or c == "_":
			clean += c
	return clean if clean != "" else "clothing_%d" % Time.get_ticks_msec()


func _profile() -> Node:
	var p: Node = get_node_or_null("/root/ProfileMgr")
	if p != null and p.has_method("has_profile") and p.has_profile():
		return p
	return null


## Reads a JSON file as an Array (empty when absent / malformed) — the mod content lists (outfits.json /
## cosmetics.json) we append a variant to.
func _load_json_array(path: String) -> Array:
	if not FileAccess.file_exists(path):
		return []
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return []
	var text: String = file.get_as_text()
	file.close()
	var json := JSON.new()
	if json.parse(text) != OK:
		return []
	return json.data if json.data is Array else []


## Only when the pack has none — a pack created from the Mods menu already carries a correct
## manifest. Writes only ModLoader.KNOWN_MANIFEST_KEYS; the old one carried `description` / `season`,
## which are not in the schema and logged a warning on every load.
func _ensure_custom_manifest(dir: String, mod_id: String = CUSTOM_MOD_ID) -> void:
	if FileAccess.file_exists(dir + "mod.json"):
		return
	_save_json_file(dir + "mod.json", {
		"mod_id": mod_id,
		"name": "My Custom Content" if mod_id == CUSTOM_MOD_ID else mod_id,
		"author": "Player",
		"version": "1.0.0",
		"games": [],
	})


func _save_json_file(path: String, data: Variant) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("ClothingEditor: cannot write '%s'" % path)
		return
	file.store_string(JSON.stringify(data, "  "))
	file.close()


# ── Close ────────────────────────────────────────────────────────────────────────────────────────────

func _on_close() -> void:
	closed.emit()
	var parent: Node = get_parent()
	if parent is CanvasLayer:
		parent.queue_free()
	else:
		queue_free()
