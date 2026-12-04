## CharacterCreator — the "create your character" screen reached from the main menu. Offers the two
## playable Universal Base characters (The Hero / The Heroine) and is split into two equal panels:
##
##   LEFT  — just the live 3D preview of the character (rotate with Q / E, scroll to reframe Full Body →
##           Portrait → Face) plus a small dropdown beneath it listing every animation the character's
##           rig can play; picking one previews it on the model.
##   RIGHT — two tabs:
##           • Appearance — hairstyle / eyebrow cyclers and the three colour axes (hair / eyes / skin),
##             each with a palette cycler AND a colour-picker swatch whose popup carries a hex field, so
##             the player can pick any colour, not just a preset.
##           • Clothing   — every equipable gear piece, grouped by body slot; equipping one shows it on
##             the character live so you can see how it looks while worn.
##
## The chosen character, its cosmetics (incl. custom colours) and the worn loadout are committed on
## "Select" (to PlayerCharacter + EquipmentMgr) and become the body the player walks around as in every
## overworld scene. The other roster characters are NPC-only bodies and are not offered here. Built in
## code (like MainMenu) for styling consistency.
class_name CharacterCreator
extends Control

const MAIN_MENU_SCENE: String = "res://ff27/scenes/main_menu.tscn"

## The per-profile custom-content mod the "Save Mod" action writes characters into (shared with the
## Card Editor's custom cards — it's one "my custom content" mod folder per profile, and a valid
## shareable mod on its own). Mod character ids become "mod__custom_cards_<raw_id>".
const CUSTOM_MOD_ID: String = "_custom_cards"
## Where "Save to Core" writes CharacterDef .tres files (matches CharacterRegistry.CORE_DIR).
const CORE_DIR: String = "res://shared/data/characters/"
## Where "Export Mod" drops the shareable .zip.
const EXPORT_DIR: String = "user://exports/"

## Manual model-rotation speed (radians/sec) while Q / E are held. The preview no longer
## auto-rotates — it starts facing the character and the player turns it themselves.
const MANUAL_ROTATE_SPEED: float = 1.6

## Continuous preview zoom — no locked stops. The camera looks straight ahead (no tilt) and slides
## between two framings as `_zoom` runs 0 → 1: full body (low, far) → a tight face/neck close-up
## (high, near). The model stands with its feet near y ≈ -0.9 and head near y ≈ +0.9, so the height
## climbs as we zoom in to keep the framing centred. The wheel nudges the target; `_process` eases
## the camera toward it for a smooth zoom.
const ZOOM_FAR: Dictionary = {"y": 0.0, "z": 2.8}     # full body incl. feet, comfortable margin (zoom = 0)
const ZOOM_NEAR: Dictionary = {"y": 0.73, "z": 0.55}  # head + shoulders, crown near the top (zoom = 1)
## How much one wheel notch moves the zoom target, and how fast the camera eases toward it.
const ZOOM_STEP: float = 0.09
const ZOOM_SMOOTH: float = 12.0

## Click-drag head look-at. Dragging the preview moves a small target the head turns to face, so the
## character "looks around"; releasing eases the gaze back to LOOK_REST — a relaxed gaze tilted
## slightly DOWN (the target sits below the viewer's eyeline), so the character isn't staring straight
## up at the player (which read uncanny). The target sits in front of the head at LOOK_REST (model
## space) and the drag offsets it within ±LOOK_MAX. Lower LOOK_REST.y to look further down.
const LOOK_REST: Vector3 = Vector3(0.0, 0.5, 2.0)
const LOOK_SENS: float = 0.004
const LOOK_MAX: float = 1.0
const LOOK_RETURN_SPEED: float = 8.0

## The currently highlighted roster index (not committed until "Select").
var _index: int = 0
var _entries: Array[Dictionary] = []

## The in-progress cosmetics for the highlighted character (loaded from PlayerCharacter when the
## character changes; committed on Select).
var _working: Dictionary = {}

## The in-progress worn loadout ({ slot_int: item_id }), seeded from EquipmentMgr and committed on
## Select. Character-independent (gear is one global set), so it carries across character switches.
var _working_loadout: Dictionary = {}
## Worn-garment colourways, parallel to _working_loadout: { slot_int: palette_id }. Per character (saved
## into CharacterDef.loadout_palettes), so mages of different elements share base garments, differ by tint.
var _working_loadout_palettes: Dictionary = {}

# ── 3D preview ───────────────────────────────────────────────────────────────────────────────────
var _preview_viewport: SubViewport = null
var _preview_camera: Camera3D = null
var _preview_model: Node3D = null
var _animator: HumanoidAnimator = null
var _ik: HumanoidIK = null
## Continuous zoom: current (animated) + wheel-set target (0 = full body, 1 = face close-up).
var _zoom: float = 0.0
var _zoom_target: float = 0.0
## Head look-at: the draggable target node the head turns toward + its current offset from LOOK_REST.
var _look_target: Node3D = null
var _look_offset: Vector2 = Vector2.ZERO

# ── Left-panel labels / dropdown ─────────────────────────────────────────────────────────────────
var _name_label: Label = null
var _index_label: Label = null
var _desc_label: Label = null
var _status_label: Label = null
var _anim_dropdown: OptionButton = null
## The clip currently previewing in the dropdown — re-issued on animation_finished so one-shots loop.
var _preview_clip: String = ""

# ── Right-panel tabs ─────────────────────────────────────────────────────────────────────────────
var _tab_appearance_btn: Button = null
var _tab_clothing_btn: Button = null
var _appearance_content: Control = null
var _clothing_content: Control = null

# ── Appearance controls ──────────────────────────────────────────────────────────────────────────
var _hair_value: Label = null
var _brows_value: Label = null
var _eyes_value: Label = null
var _lips_value: Label = null
## axis ("hair_color" / "eye_color" / "skin") → { "value": Label, "picker": ColorPickerButton, "hex": Label }.
var _color_refs: Dictionary = {}
## Guards the colour pickers / body sliders from echoing a programmatic set back as a user edit.
var _syncing: bool = false
## Body-shape axis key ("body_shoulders" / "body_chest" / "body_hips") → its HSlider.
var _body_refs: Dictionary = {}
## The "Feminine ⟷ Masculine" master slider that drives all three body axes together.
var _body_master: HSlider = null

# ── Clothing controls ────────────────────────────────────────────────────────────────────────────
## Clothing-tab slot rows: slot (int) → { "thumb": TextureButton, "name": Label }. Each row shows the worn
## item's thumbnail + name; clicking the thumbnail opens the grid picker. Refreshed on equip / character load.
var _clothing_rows: Dictionary = {}
## The shared 3D thumbnail renderer for clothing previews (lazily created, kept under this node).
var _outfit_thumbs: OutfitThumbnailRenderer = null
## The open clothing grid picker, if any (so we don't stack two).
var _active_clothing_picker: ClothingPickerPopup = null

## "Adjust Fit" dev/modding tool (Clothing tab): live per-item grip nudge for bone-mounted gear, written
## through GearFit (auto-saved to user://). _fit_target_id is the item currently being adjusted; _fit_spins
## holds the seven SpinBoxes (pos x/y/z, rot x/y/z, height); _fit_loading guards the load→signal feedback.
var _fit_target_option: OptionButton = null
var _fit_target_ids: Array[String] = []
var _fit_target_id: String = ""
var _fit_spins: Dictionary = {}
var _fit_status: Label = null
var _fit_reset_btn: Button = null
var _fit_loading: bool = false

# ── Tattoo paint mode (character Phase 4) ──────────────────────────────────────────────────────────
## Resolution for the live, low-res paint PREVIEW baked on the main thread during a drag (the full-res
## NATIVE bake runs in the background on commit). Small enough to stamp per motion without a hitch.
const TATTOO_PREVIEW_RES: int = 512
## The working design (canonical stroke list) painted onto the preview; persisted via the bridge into
## CharacterDefinition.tattoo and re-bakeable as a shareable .tres.
var _tattoo_design: TattooDesign = null
## The painter bound to the live preview (raycast → UV → stroke), built lazily when paint mode turns on.
var _painter: TattooPainter = null
## When true, dragging on the preview PAINTS instead of rotating the head.
var _paint_mode: bool = false
## True while a paint drag is in progress (between press and release).
var _painting_stroke: bool = false
## Low-res committed tattoo buffer (TATTOO_PREVIEW_RES) for instant live-paint feedback during a drag: the
## in-progress stroke is stamped over this each motion. Rebuilt on each commit / undo / clear; sized lazily.
var _tattoo_lo_buf: PackedByteArray = PackedByteArray()
## Generation token for the background full-res bake — a newer commit bumps it so a stale bake's result is
## dropped on arrival (latest wins).
var _tattoo_bake_gen: int = 0
## Reused low-res texture for the live drag preview (updated in place each motion, not re-created).
var _tattoo_preview_tex: ImageTexture = null
## UI refs synced by _refresh_tattoo_ui.
var _paint_toggle: Button = null
var _paint_swatch: ColorPickerButton = null
var _paint_size: HSlider = null
var _paint_brush_value: Label = null
var _paint_sym_value: Label = null

# ── Working character (identity being created / edited) ────────────────────────────────────────────
## The only base body this creator offers: the MakeHuman morph base. It's the one body whose mesh
## carries the body.* / face.* blendshapes, so the BUILD / heritage sliders actually reshape it (the
## UE-mannequin Hero/Heroine have no blendshapes — their sliders are silent). Hero/Heroine and the
## minigame example presets built on them are filtered out (see _makehuman_entries / the Base dropdown).
const CREATOR_BASE: StringName = &"makehuman"

## The base rig the working character is built on. Always CREATOR_BASE here; cosmetics + loadout carry
## over when switching between the MakeHuman-based saved characters.
var _working_base: StringName = CREATOR_BASE
## Editable identity, written into the saved CharacterDef on Save Mod / Save to Core.
var _working_name: String = ""
var _working_desc: String = ""
## The tier of the highlighted character (&"builtin" / &"core" / &"mod"). Drives which actions are
## available (e.g. Delete only for mod; the add-only guard for core).
var _working_source: StringName = &"builtin"
## The CharacterDef being edited when the highlighted character is custom (core / mod); null when it's
## a built-in (a Save then creates a brand-new custom character).
var _working_def: CharacterDef = null

# ── Identity controls (right panel, above the tabs) ─────────────────────────────────────────────────
var _name_input: LineEdit = null
var _desc_input: LineEdit = null
var _base_dropdown: OptionButton = null
## Parallel to _base_dropdown items: the base rig id for each option.
var _base_ids: Array[StringName] = []

# ── Action bar ──────────────────────────────────────────────────────────────────────────────────────
var _edit_btn: Button = null
var _save_mod_btn: Button = null
var _save_core_btn: Button = null
var _export_btn: Button = null
var _delete_btn: Button = null
var _action_status: Label = null


func _ready() -> void:
	# Arriving from the menu (mouse already free) or returning here — make sure the cursor is visible.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_entries = _makehuman_entries()
	_working_loadout = EquipmentMgr.get_equipped()
	_working_loadout_palettes = EquipmentMgr.get_palettes()
	_build_ui()
	_select_character(_initial_index())
	_show_tab(true)


func _process(delta: float) -> void:
	if _preview_model == null or not is_instance_valid(_preview_model):
		return
	_update_zoom(delta)
	_update_look_return(delta)
	# Manual turntable — the player rotates the model with Q / E (physical-key positions, so it's
	# keyboard-layout independent). Skipped while typing a code into a colour picker's hex field so
	# those keys don't also spin the model.
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return
	var turn: float = 0.0
	if Input.is_physical_key_pressed(KEY_Q):
		turn += 1.0
	if Input.is_physical_key_pressed(KEY_E):
		turn -= 1.0
	if turn != 0.0:
		_preview_model.rotation.y += turn * MANUAL_ROTATE_SPEED * delta


## PageUp / PageDown cycle the preview animation — a keyboard shortcut for the dropdown, so you can
## flip through the rig's clips without opening it. Physical keycodes (keyboard-layout independent),
## and ignored while a colour picker's hex field is focused so the keys don't fight typing.
func _unhandled_key_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if get_viewport().gui_get_focus_owner() is LineEdit:
		return
	match key.physical_keycode:
		KEY_PAGEUP:
			_cycle_animation(-1)
			get_viewport().set_input_as_handled()
		KEY_PAGEDOWN:
			_cycle_animation(1)
			get_viewport().set_input_as_handled()


## Eases the camera toward the current zoom target each frame, for a smooth continuous zoom.
func _update_zoom(delta: float) -> void:
	if is_equal_approx(_zoom, _zoom_target):
		return
	_zoom = lerpf(_zoom, _zoom_target, clampf(ZOOM_SMOOTH * delta, 0.0, 1.0))
	if absf(_zoom_target - _zoom) < 0.001:
		_zoom = _zoom_target
	_apply_zoom()


## Eases the head gaze back to level once the drag is released (mouse button up).
func _update_look_return(delta: float) -> void:
	if _look_offset == Vector2.ZERO or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return
	_look_offset = _look_offset.lerp(Vector2.ZERO, clampf(LOOK_RETURN_SPEED * delta, 0.0, 1.0))
	if _look_offset.length() < 0.001:
		_look_offset = Vector2.ZERO
	_apply_look()


## The index of the currently-saved character within the playable list (0 when not found).
func _initial_index() -> int:
	var sel: StringName = PlayerCharacter.get_selected_id()
	for i: int in range(_entries.size()):
		if _entries[i].get("id", &"") == sel:
			return i
	return 0


# ──────────────────────────────────────────────────────────────────────────────────────────────────
# UI construction
# ──────────────────────────────────────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.color = Color(0.06, 0.06, 0.09)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 26)
	margin.add_theme_constant_override("margin_right", 26)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	add_child(margin)

	var root: VBoxContainer = VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	margin.add_child(root)

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "CREATE YOUR CHARACTER", 42)
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	root.add_child(title)

	# The two equal halves — left preview, right options.
	var split: HBoxContainer = HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 16)
	root.add_child(split)

	# Left: the preview panel, which now fills the FULL height of the split (the action/footer buttons
	# moved into the right column below, so nothing under the split shortens the preview).
	split.add_child(_build_left_panel())

	# Right: a column holding the options panel (expands) with the action + footer buttons pinned to
	# its bottom and pushed to the right edge.
	var right_col: VBoxContainer = VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 10)
	split.add_child(right_col)
	var right_panel: Control = _build_right_panel()
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_col.add_child(right_panel)

	# Action bar: New / Edit / Save Mod / Save to Core / Export / Delete (mod-only). Right-aligned.
	var actions: HBoxContainer = HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 10)
	right_col.add_child(actions)

	var new_btn: Button = Button.new()
	new_btn.text = "+ New"
	new_btn.tooltip_text = "Start a fresh character on the default base body."
	MenuStyle.style_menu_button(new_btn, 16, 110, 44)
	new_btn.pressed.connect(_on_new)
	actions.add_child(new_btn)

	_edit_btn = Button.new()
	_edit_btn.text = "Edit…"
	_edit_btn.tooltip_text = "Load an existing saved character (Core or Mod) to edit; a following Save overwrites it in place."
	MenuStyle.style_menu_button(_edit_btn, 16, 100, 44)
	_edit_btn.pressed.connect(_on_edit)
	actions.add_child(_edit_btn)

	_save_mod_btn = Button.new()
	_save_mod_btn.text = "Save Mod"
	_save_mod_btn.tooltip_text = "Save as a shareable mod character (persists across restarts)."
	MenuStyle.style_menu_button(_save_mod_btn, 16, 125, 44)
	_save_mod_btn.pressed.connect(_on_save_mod)
	actions.add_child(_save_mod_btn)

	_save_core_btn = Button.new()
	_save_core_btn.text = "Save to Core"
	_save_core_btn.tooltip_text = "Commit this character into the game's core assets (add-only)."
	MenuStyle.style_menu_button(_save_core_btn, 16, 150, 44)
	_save_core_btn.pressed.connect(_on_save_core)
	actions.add_child(_save_core_btn)

	_export_btn = Button.new()
	_export_btn.text = "Export Mod"
	_export_btn.tooltip_text = "Export your custom characters as a shareable .zip."
	MenuStyle.style_menu_button(_export_btn, 16, 135, 44)
	_export_btn.pressed.connect(_on_export)
	actions.add_child(_export_btn)

	_delete_btn = Button.new()
	_delete_btn.text = "Delete"
	_delete_btn.tooltip_text = "Delete this mod character (core and built-in characters can't be deleted)."
	MenuStyle.style_menu_button(_delete_btn, 16, 110, 44)
	_delete_btn.pressed.connect(_on_delete)
	actions.add_child(_delete_btn)

	# Transient status line for the actions (right-aligned, under the action bar).
	_action_status = Label.new()
	_action_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_action_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_action_status.add_theme_font_size_override("font_size", 14)
	_action_status.add_theme_color_override("font_color", Color(0.7, 0.8, 0.7))
	right_col.add_child(_action_status)

	# Footer: Select / Back — right-aligned at the bottom of the right column.
	var footer: HBoxContainer = HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	footer.add_theme_constant_override("separation", 16)
	right_col.add_child(footer)

	var select_btn: Button = Button.new()
	select_btn.text = "Start Game" if OverworldBootParams.creator_starts_overworld else "Select"
	select_btn.tooltip_text = "Play as this character."
	MenuStyle.style_menu_button(select_btn)
	MenuStyle.style_start_button(select_btn)
	select_btn.pressed.connect(_on_select)
	footer.add_child(select_btn)

	var back_btn: Button = Button.new()
	back_btn.text = "Back"
	MenuStyle.style_menu_button(back_btn)
	MenuStyle.style_back_button(back_btn)
	back_btn.pressed.connect(_on_back)
	footer.add_child(back_btn)


## The LEFT half: the framed 3D preview (fills) with the character name + switch arrows above it and
## the animations dropdown below it.
func _build_left_panel() -> Control:
	var panel: PanelContainer = PanelContainer.new()
	MenuStyle.apply_popup_panel(panel)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	panel.add_child(col)

	# Name + ◀ ▶ character switch.
	var header: HBoxContainer = HBoxContainer.new()
	header.alignment = BoxContainer.ALIGNMENT_CENTER
	header.add_theme_constant_override("separation", 12)
	col.add_child(header)

	var prev_btn: Button = Button.new()
	prev_btn.text = "◀"
	MenuStyle.style_menu_button(prev_btn, 24, 52, 52)
	prev_btn.pressed.connect(_on_prev)
	header.add_child(prev_btn)

	_name_label = Label.new()
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.add_theme_font_size_override("font_size", 28)
	_name_label.add_theme_color_override("font_color", Color.WHITE)
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_name_label)

	var next_btn: Button = Button.new()
	next_btn.text = "▶"
	MenuStyle.style_menu_button(next_btn, 24, 52, 52)
	next_btn.pressed.connect(_on_next)
	header.add_child(next_btn)

	_index_label = Label.new()
	_index_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_index_label.add_theme_font_size_override("font_size", 14)
	_index_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.7))
	col.add_child(_index_label)

	# The 3D viewport (fills the rest of the column).
	var frame: PanelContainer = PanelContainer.new()
	MenuStyle.apply_popup_panel(frame)
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(frame)

	var svc: SubViewportContainer = SubViewportContainer.new()
	svc.stretch = true
	svc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	svc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	svc.custom_minimum_size = Vector2(280, 360)
	# Let the scroll wheel fall through the 3D viewport to the frame, which drives the zoom.
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(svc)
	frame.gui_input.connect(_on_preview_gui_input)

	_preview_viewport = SubViewport.new()
	_preview_viewport.own_world_3d = true
	_preview_viewport.transparent_bg = true
	_preview_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_preview_viewport.msaa_3d = Viewport.MSAA_2X
	svc.add_child(_preview_viewport)

	var env: WorldEnvironment = WorldEnvironment.new()
	var environment: Environment = Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.55, 0.55, 0.62)
	environment.ambient_light_energy = 1.0
	env.environment = environment
	_preview_viewport.add_child(env)

	var light: DirectionalLight3D = DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-40.0, 35.0, 0.0)
	light.light_energy = 1.2
	_preview_viewport.add_child(light)

	_preview_camera = Camera3D.new()
	_preview_camera.fov = 45.0
	_preview_camera.current = true
	_preview_viewport.add_child(_preview_camera)
	_apply_zoom()  # park the camera at the current framing (full body by default)

	# (The per-character description caption was removed — it showed dev-oriented flavour text under
	# the preview; _desc_label stays null and its setters no-op.)
	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 13)
	_status_label.add_theme_color_override("font_color", Color(0.9, 0.6, 0.3))
	col.add_child(_status_label)

	var hint: Label = Label.new()
	hint.text = "Scroll to zoom · drag to look around · Q / E to rotate · PgUp / PgDn for animations"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	col.add_child(hint)

	# The animations dropdown — every clip the character's rig can play.
	var anim_row: HBoxContainer = HBoxContainer.new()
	anim_row.alignment = BoxContainer.ALIGNMENT_CENTER
	anim_row.add_theme_constant_override("separation", 8)
	col.add_child(anim_row)

	var anim_label: Label = Label.new()
	anim_label.text = "Animation"
	anim_label.add_theme_font_size_override("font_size", 16)
	anim_label.add_theme_color_override("font_color", Color(0.72, 0.76, 0.85))
	anim_row.add_child(anim_label)

	_anim_dropdown = ThemedDropdown.new()
	_anim_dropdown.add_theme_font_size_override("font_size", 16)
	_anim_dropdown.custom_minimum_size = Vector2(200, 36)
	_anim_dropdown.fit_to_longest_item = false
	_anim_dropdown.tooltip_text = "PgUp / PgDn cycles animations"
	_anim_dropdown.item_selected.connect(_on_anim_selected)
	anim_row.add_child(_anim_dropdown)

	return panel


## The RIGHT half: a two-tab panel (Appearance / Clothing).
func _build_right_panel() -> Control:
	var panel: PanelContainer = PanelContainer.new()
	MenuStyle.apply_popup_panel(panel)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)

	# Identity strip (Name / Description / Base body) — always visible above the tabs.
	col.add_child(_build_identity_section())
	col.add_child(HSeparator.new())

	# Tab bar.
	var tabs: HBoxContainer = HBoxContainer.new()
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	tabs.add_theme_constant_override("separation", 10)
	col.add_child(tabs)

	_tab_appearance_btn = Button.new()
	_tab_appearance_btn.text = "Appearance"
	MenuStyle.style_menu_button(_tab_appearance_btn, 20, 200, 46)
	_tab_appearance_btn.pressed.connect(_show_tab.bind(true))
	tabs.add_child(_tab_appearance_btn)

	_tab_clothing_btn = Button.new()
	_tab_clothing_btn.text = "Clothing"
	MenuStyle.style_menu_button(_tab_clothing_btn, 20, 200, 46)
	_tab_clothing_btn.pressed.connect(_show_tab.bind(false))
	tabs.add_child(_tab_clothing_btn)

	# Tab contents (both built once, toggled by visibility).
	_appearance_content = _build_appearance_content()
	_appearance_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_appearance_content)

	_clothing_content = _build_clothing_content()
	_clothing_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_clothing_content)

	return panel


## The identity strip: the working character's Name + Description fields and a Base body selector
## (which built-in rig — Hero / Heroine — the character is built on). Edits flow into the working
## character and are persisted by Save Mod / Save to Core.
func _build_identity_section() -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)

	col.add_child(_subheading("IDENTITY"))

	# Name.
	var name_row: HBoxContainer = HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 8)
	col.add_child(name_row)
	var name_lbl: Label = Label.new()
	name_lbl.text = "Name"
	name_lbl.custom_minimum_size = Vector2(92, 0)
	name_lbl.add_theme_font_size_override("font_size", 16)
	name_lbl.add_theme_color_override("font_color", Color(0.72, 0.76, 0.85))
	name_row.add_child(name_lbl)
	_name_input = LineEdit.new()
	_name_input.placeholder_text = "Character name"
	_name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_input.add_theme_font_size_override("font_size", 16)
	_name_input.text_changed.connect(_on_name_changed)
	name_row.add_child(_name_input)

	# Description.
	var desc_row: HBoxContainer = HBoxContainer.new()
	desc_row.add_theme_constant_override("separation", 8)
	col.add_child(desc_row)
	var desc_lbl: Label = Label.new()
	desc_lbl.text = "Description"
	desc_lbl.custom_minimum_size = Vector2(92, 0)
	desc_lbl.add_theme_font_size_override("font_size", 16)
	desc_lbl.add_theme_color_override("font_color", Color(0.72, 0.76, 0.85))
	desc_row.add_child(desc_lbl)
	_desc_input = LineEdit.new()
	_desc_input.placeholder_text = "A short description"
	_desc_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_desc_input.add_theme_font_size_override("font_size", 16)
	_desc_input.text_changed.connect(_on_desc_changed)
	desc_row.add_child(_desc_input)

	# Base body.
	var base_row: HBoxContainer = HBoxContainer.new()
	base_row.add_theme_constant_override("separation", 8)
	col.add_child(base_row)
	var base_lbl: Label = Label.new()
	base_lbl.text = "Base body"
	base_lbl.custom_minimum_size = Vector2(92, 0)
	base_lbl.add_theme_font_size_override("font_size", 16)
	base_lbl.add_theme_color_override("font_color", Color(0.72, 0.76, 0.85))
	base_row.add_child(base_lbl)
	_base_dropdown = ThemedDropdown.new()
	_base_dropdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_base_dropdown.add_theme_font_size_override("font_size", 16)
	_base_ids.clear()
	for entry: Dictionary in CharacterRoster.builtin_all():
		# Only the MakeHuman morph base is offered (the UE-mannequin Hero/Heroine have no BUILD sliders).
		if entry.get("id", &"") != CREATOR_BASE:
			continue
		var bid: StringName = entry.get("id", &"")
		_base_dropdown.add_item(str(entry.get("display_name", String(bid))))
		_base_ids.append(bid)
	_base_dropdown.item_selected.connect(_on_base_selected)
	base_row.add_child(_base_dropdown)

	return col


## Appearance tab: hairstyle / eyebrow style cyclers, then the three colour axes (palette cycler +
## colour picker w/ hex). Scrolls when it can't fit.
func _build_appearance_content() -> Control:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var col: VBoxContainer = VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 8)
	scroll.add_child(col)

	# STYLE + COLOUR on one line per feature (style cycler first, then its colour). Eyebrow colour is its
	# own axis, decoupled from hair. Skin has no style, so it stays a colour-only row.
	col.add_child(_subheading("APPEARANCE"))
	var hair_row: Dictionary = _add_appearance_row(col, "Hair", &"hair", "hair_color")
	_hair_value = hair_row["style"]
	_color_refs["hair_color"] = hair_row["color"]
	var brow_row: Dictionary = _add_appearance_row(col, "Brows", &"brows", "brow_color")
	_brows_value = brow_row["style"]
	_color_refs["brow_color"] = brow_row["color"]
	var eye_row: Dictionary = _add_appearance_row(col, "Eyes", &"eye_style", "eye_color")
	_eyes_value = eye_row["style"]
	_color_refs["eye_color"] = eye_row["color"]
	var lip_row: Dictionary = _add_appearance_row(col, "Lips", &"lip_style", "lip_color")
	_lips_value = lip_row["style"]
	_color_refs["lip_color"] = lip_row["color"]
	_color_refs["skin"] = _add_color_axis(col, "Skin", "skin")

	col.add_child(_subheading("BUILD"))
	# Master gender macro: MorphComposer uses it to set the granular region DEFAULTS (it reshapes the body
	# live), while the per-region sliders below offset on top. It no longer overwrites the region sliders.
	_body_master = _add_body_slider(col, "Feminine ⟷ Masculine", CosmeticsCatalog.BODY_MASTER_KEY)
	_body_refs[CosmeticsCatalog.BODY_MASTER_KEY] = _body_master
	# Granular per-region offset sliders (shoulders / chest / hips); 0.5 = follow the gender default.
	for axis: Dictionary in CosmeticsCatalog.BODY_AXES:
		_body_refs[str(axis["key"])] = _add_body_slider(col, str(axis["name"]), str(axis["key"]))
	# Body-composition sliders (weight / muscle); independent of gender.
	for axis: Dictionary in CosmeticsCatalog.BODY_COMP_AXES:
		_body_refs[str(axis["key"])] = _add_body_slider(col, str(axis["name"]), str(axis["key"]))

	var build_hint: Label = Label.new()
	build_hint.text = "Middle = neutral. Master sets the gendered default; per-region sliders fine-tune. Worn clothing follows."
	build_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	build_hint.add_theme_font_size_override("font_size", 13)
	build_hint.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	col.add_child(build_hint)

	# Heritage / ethnicity (additive — slide from base toward each heritage; 0 = none).
	col.add_child(_subheading("HERITAGE"))
	for axis: Dictionary in CosmeticsCatalog.ETHNICITY_AXES:
		_body_refs[str(axis["key"])] = _add_body_slider(col, str(axis["name"]), str(axis["key"]))

	# Face-sculpt sliders (the baked face.* morphs).
	col.add_child(_subheading("FACE"))
	for axis: Dictionary in CosmeticsCatalog.FACE_AXES:
		_body_refs[str(axis["key"])] = _add_body_slider(col, str(axis["name"]), str(axis["key"]))

	# Skeletal scale (bones/skeleton, not morphs): overall size, vertical-only height, split arm + leg length.
	col.add_child(_subheading("PROPORTIONS"))
	for axis: Dictionary in CosmeticsCatalog.SKELETAL_AXES:
		_body_refs[str(axis["key"])] = _add_body_slider(col, str(axis["name"]), str(axis["key"]))

	var prop_hint: Label = Label.new()
	prop_hint.text = "Overall Scale resizes the whole body; Height stretches vertically only (width is the Weight slider above)."
	prop_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prop_hint.add_theme_font_size_override("font_size", 13)
	prop_hint.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	col.add_child(prop_hint)

	var hint: Label = Label.new()
	hint.text = "◀ ▶ steps presets · the swatch opens a colour picker with a hex field."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	col.add_child(hint)

	_build_tattoo_section(col)

	return scroll


## TATTOO paint-mode controls (character Phase 4): a paint-mode toggle, brush / colour / size / layer,
## symmetry, and undo / clear. With paint mode on, dragging on the preview stamps strokes into the working
## TattooDesign; the preview re-bakes + re-composites live. The design persists into CharacterDefinition.tattoo
## (via CharacterDefinitionBridge) and exports as a shareable .tres.
func _build_tattoo_section(col: VBoxContainer) -> void:
	col.add_child(_subheading("TATTOO"))

	_paint_toggle = Button.new()
	_paint_toggle.toggle_mode = true
	_paint_toggle.text = "Paint Mode: Off"
	MenuStyle.style_menu_button(_paint_toggle, 15, 0, 34)
	_paint_toggle.toggled.connect(_on_paint_mode_toggled)
	col.add_child(_paint_toggle)

	# Brush cycler.
	var brush_row: HBoxContainer = HBoxContainer.new()
	brush_row.add_theme_constant_override("separation", 6)
	col.add_child(brush_row)
	var blbl: Label = Label.new()
	blbl.text = "Brush"
	blbl.custom_minimum_size = Vector2(70, 0)
	blbl.add_theme_color_override("font_color", Color(0.72, 0.76, 0.85))
	brush_row.add_child(blbl)
	var bprev: Button = Button.new()
	bprev.text = "◀"
	MenuStyle.style_menu_button(bprev, 14, 30, 28)
	bprev.pressed.connect(_on_brush_cycle.bind(-1))
	brush_row.add_child(bprev)
	_paint_brush_value = Label.new()
	_paint_brush_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_paint_brush_value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_paint_brush_value.add_theme_color_override("font_color", Color.WHITE)
	brush_row.add_child(_paint_brush_value)
	var bnext: Button = Button.new()
	bnext.text = "▶"
	MenuStyle.style_menu_button(bnext, 14, 30, 28)
	bnext.pressed.connect(_on_brush_cycle.bind(1))
	brush_row.add_child(bnext)

	# Colour + size.
	var col_row: HBoxContainer = HBoxContainer.new()
	col_row.add_theme_constant_override("separation", 6)
	col.add_child(col_row)
	var clbl: Label = Label.new()
	clbl.text = "Ink"
	clbl.custom_minimum_size = Vector2(70, 0)
	clbl.add_theme_color_override("font_color", Color(0.72, 0.76, 0.85))
	col_row.add_child(clbl)
	_paint_swatch = ColorPickerButton.new()
	_paint_swatch.custom_minimum_size = Vector2(56, 28)
	_paint_swatch.color = Color.BLACK
	_paint_swatch.color_changed.connect(_on_ink_color_changed)
	col_row.add_child(_paint_swatch)
	_paint_size = HSlider.new()
	_paint_size.min_value = 0.005
	_paint_size.max_value = 0.08
	_paint_size.step = 0.005
	_paint_size.value = 0.02
	_paint_size.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_paint_size.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col_row.add_child(_paint_size)

	# Symmetry cycler.
	var sym_row: HBoxContainer = HBoxContainer.new()
	sym_row.add_theme_constant_override("separation", 6)
	col.add_child(sym_row)
	var slbl: Label = Label.new()
	slbl.text = "Symmetry"
	slbl.custom_minimum_size = Vector2(70, 0)
	slbl.add_theme_color_override("font_color", Color(0.72, 0.76, 0.85))
	sym_row.add_child(slbl)
	var sym_btn: Button = Button.new()
	MenuStyle.style_menu_button(sym_btn, 14, 0, 28)
	sym_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sym_btn.pressed.connect(_on_symmetry_cycle)
	sym_row.add_child(sym_btn)
	_paint_sym_value = Label.new()
	_paint_sym_value.add_theme_color_override("font_color", Color.WHITE)
	sym_btn.add_child(_paint_sym_value)
	_paint_sym_value.set_anchors_preset(Control.PRESET_CENTER)

	# Undo / Clear.
	var act_row: HBoxContainer = HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 6)
	col.add_child(act_row)
	var undo_btn: Button = Button.new()
	undo_btn.text = "Undo Stroke"
	MenuStyle.style_menu_button(undo_btn, 14, 0, 30)
	undo_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	undo_btn.pressed.connect(_on_tattoo_undo)
	act_row.add_child(undo_btn)
	var clear_btn: Button = Button.new()
	clear_btn.text = "Clear"
	MenuStyle.style_menu_button(clear_btn, 14, 0, 30)
	clear_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clear_btn.pressed.connect(_on_tattoo_clear)
	act_row.add_child(clear_btn)

	var tip: Label = Label.new()
	tip.text = "Turn Paint Mode on, then drag on the character to ink. Tattoos ride morphs and show in portraits."
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tip.add_theme_font_size_override("font_size", 13)
	tip.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	col.add_child(tip)

	_refresh_tattoo_ui()


## The brushes the paint UI cycles through (id + label).
const _PAINT_BRUSHES: Array[Dictionary] = [
	{"id": &"pen", "name": "Pen"},
	{"id": &"marker", "name": "Marker"},
	{"id": &"spray", "name": "Spray"},
	{"id": &"stamp", "name": "Stamp"},
]
var _paint_brush_index: int = 0
var _paint_symmetry: int = 0  # TattooPainter.SymmetryAxis


## Ensures the working TattooDesign exists (lazy — most characters have none).
func _ensure_tattoo_design() -> void:
	if _tattoo_design == null:
		_tattoo_design = TattooDesign.new()


## Ensures the painter exists and is bound to the CURRENT preview model + camera + working design (rebinds
## after a preview rebuild). Returns false when there's no rigged preview to paint on.
func _ensure_painter() -> bool:
	if _preview_model == null or not is_instance_valid(_preview_model):
		return false
	_ensure_tattoo_design()
	if _painter == null:
		_painter = TattooPainter.new()
		add_child(_painter)
	_painter.begin_paint(_tattoo_design, _preview_model, _preview_camera)
	_painter.brush = _PAINT_BRUSHES[_paint_brush_index]["id"]
	_painter.color = _paint_swatch.color if _paint_swatch != null else Color.BLACK
	_painter.size = _paint_size.value if _paint_size != null else 0.02
	_painter.symmetry = _paint_symmetry
	return true


func _on_paint_mode_toggled(on: bool) -> void:
	_paint_mode = on
	if on:
		_ensure_painter()
	if _paint_toggle != null:
		_paint_toggle.text = "Paint Mode: On" if on else "Paint Mode: Off"


func _on_brush_cycle(dir: int) -> void:
	_paint_brush_index = wrapi(_paint_brush_index + dir, 0, _PAINT_BRUSHES.size())
	if _painter != null:
		_painter.brush = _PAINT_BRUSHES[_paint_brush_index]["id"]
	_refresh_tattoo_ui()


func _on_ink_color_changed(_c: Color) -> void:
	if _painter != null:
		_painter.color = _paint_swatch.color


func _on_symmetry_cycle() -> void:
	_paint_symmetry = wrapi(_paint_symmetry + 1, 0, 3)  # OFF / AXIS_U / AXIS_V
	if _painter != null:
		_painter.symmetry = _paint_symmetry
	_refresh_tattoo_ui()


func _on_tattoo_undo() -> void:
	if _painter != null:
		_painter.undo()
		_repaint_tattoo()


func _on_tattoo_clear() -> void:
	if _tattoo_design != null:
		_tattoo_design.strokes.clear()
		_repaint_tattoo()


## Syncs the paint UI labels/state.
func _refresh_tattoo_ui() -> void:
	if _paint_brush_value != null:
		_paint_brush_value.text = str(_PAINT_BRUSHES[_paint_brush_index]["name"])
	if _paint_sym_value != null:
		_paint_sym_value.text = ["Off", "Left/Right", "Top/Bottom"][_paint_symmetry]


## Commits the working design to the preview skin: rebuilds the low-res base + shows it immediately (so the
## just-finished stroke is visible at once), then bakes the full-res texture on a JobSystem worker and swaps
## the crisp result in when it returns. Called on stroke end / undo / clear / preview rebuild — NEVER per drag
## frame (that is _preview_tattoo_live). The background bake is why even a large design never freezes the UI.
func _repaint_tattoo() -> void:
	if _preview_model == null or not is_instance_valid(_preview_model):
		return
	if _tattoo_design == null or _tattoo_design.is_empty():
		_tattoo_lo_buf = TattooBaker.blank_bytes(TATTOO_PREVIEW_RES)
		_tattoo_bake_gen += 1  # supersede any in-flight bake (its stale result is dropped on arrival)
		HumanoidSkin.clear_tattoo(_preview_model)
		return
	# Low-res base, shown instantly as a stopgap until the crisp bake lands.
	_tattoo_lo_buf = TattooBaker.bake_bytes(_tattoo_design, TATTOO_PREVIEW_RES)
	HumanoidSkin.update_tattoo_texture(_preview_model, TattooBaker.bytes_to_texture(_tattoo_lo_buf, TATTOO_PREVIEW_RES))
	# Full-res bake in the background (latest generation wins). Snapshot the strokes so the worker never reads
	# the design while a later edit mutates it.
	_tattoo_bake_gen += 1
	var gen: int = _tattoo_bake_gen
	var strokes: Array[Dictionary] = _tattoo_design.ordered_strokes()
	var res: int = TattooBaker.NATIVE_RESOLUTION
	# Pure compute (no self / scene tree — just static raster on the snapshot), so it is safe on a worker.
	var compute: Callable = func() -> Variant:
		return TattooBaker.bake_strokes(strokes, res)
	JobSystem.submit_streaming(compute, _on_tattoo_baked.bind(res, gen))


## Background full-res bake completion (main thread, via JobSystem.pump). Swaps the crisp texture onto the
## preview skin unless a newer commit superseded this bake (gen mismatch) or the preview is gone.
func _on_tattoo_baked(result: Variant, res: int, gen: int) -> void:
	if gen != _tattoo_bake_gen or _preview_model == null or not is_instance_valid(_preview_model):
		return
	if result is PackedByteArray:
		HumanoidSkin.update_tattoo_texture(_preview_model, TattooBaker.bytes_to_texture(result as PackedByteArray, res))


## Live, low-res paint feedback DURING a drag: stamps the in-progress stroke over the committed low-res base
## and composites it immediately (no background round-trip, no full re-bake). Cheap enough to run per motion.
func _preview_tattoo_live() -> void:
	if _preview_model == null or not is_instance_valid(_preview_model) or _painter == null:
		return
	var open: Array[Dictionary] = _painter.open_stroke_dicts()
	if open.is_empty():
		return
	# Lazily (re)build the committed low-res base — covers first use and any design change since.
	if _tattoo_lo_buf.size() != TATTOO_PREVIEW_RES * TATTOO_PREVIEW_RES * 4:
		_tattoo_lo_buf = TattooBaker.bake_bytes(_tattoo_design, TATTOO_PREVIEW_RES)
	var buf: PackedByteArray = TattooBaker.stamp_stroke_bytes(_tattoo_lo_buf, open, TATTOO_PREVIEW_RES)
	_tattoo_preview_tex = TattooBaker.bytes_into_texture(_tattoo_preview_tex, buf, TATTOO_PREVIEW_RES)
	HumanoidSkin.update_tattoo_texture(_preview_model, _tattoo_preview_tex)


## Clothing tab: every equipable gear piece grouped by body slot, each a toggle that shows the piece
## worn on the live preview.
func _build_clothing_content() -> Control:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var col: VBoxContainer = VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 6)
	scroll.add_child(col)

	var intro: Label = Label.new()
	intro.text = "Tap a slot's preview to choose what your character wears."
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.add_theme_font_size_override("font_size", 14)
	intro.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	col.add_child(intro)

	# One row per slot: a clickable thumbnail of the worn item + its name. The grid picker (opened on tap)
	# carries the full per-category choices, so the tab itself stays compact and readable. Slots in display
	# order: head → torso → hands → legs → feet, then weapons / neck / back.
	var slot_order: Array[int] = [
		EquipmentData.Slot.HELMET, EquipmentData.Slot.ARMOR, EquipmentData.Slot.LEGS,
		EquipmentData.Slot.SUIT, EquipmentData.Slot.HANDS, EquipmentData.Slot.FEET,
		EquipmentData.Slot.WEAPON, EquipmentData.Slot.OFFHAND, EquipmentData.Slot.TWO_HANDED,
		EquipmentData.Slot.AMULET, EquipmentData.Slot.QUIVER,
	]
	_clothing_rows.clear()
	for slot: int in slot_order:
		col.add_child(_make_clothing_row(slot))

	col.add_child(_build_fit_panel())
	_refresh_fit_targets()
	return scroll


## One Clothing-tab slot row: a framed thumbnail of the worn item (click → grid picker) with the slot name
## and worn-item name to its right. Registered in _clothing_rows so equip / character-load refreshes it.
func _make_clothing_row(slot: int) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)

	var frame: PanelContainer = PanelContainer.new()
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = Color(0.12, 0.12, 0.16, 0.95)
	sb.set_corner_radius_all(6)
	sb.set_border_width_all(2)
	sb.border_color = Color(0.4, 0.42, 0.52)
	frame.add_theme_stylebox_override("panel", sb)
	frame.custom_minimum_size = Vector2(72, 72)
	var thumb: TextureButton = TextureButton.new()
	thumb.custom_minimum_size = Vector2(68, 68)
	thumb.ignore_texture_size = true
	thumb.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	thumb.pressed.connect(_open_clothing_picker.bind(slot))
	frame.add_child(thumb)
	row.add_child(frame)

	var txt: VBoxContainer = VBoxContainer.new()
	txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	txt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	txt.add_theme_constant_override("separation", 2)
	var slot_lbl: Label = Label.new()
	slot_lbl.text = str(EquipmentData.SLOT_NAMES.get(slot, ""))
	slot_lbl.add_theme_font_size_override("font_size", 12)
	slot_lbl.add_theme_color_override("font_color", Color(0.6, 0.64, 0.74))
	txt.add_child(slot_lbl)
	var item_lbl: Label = Label.new()
	item_lbl.add_theme_font_size_override("font_size", 16)
	item_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	item_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	txt.add_child(item_lbl)

	# Colourway scroller (◀ Default ▶): only shown for a dyeable (skinned) garment. Flips the worn item's
	# ClothingPalette without a per-colour item — one base garment serves every element tint.
	var pal_row: HBoxContainer = HBoxContainer.new()
	pal_row.add_theme_constant_override("separation", 6)
	pal_row.visible = false
	var pal_prev: Button = Button.new()
	pal_prev.text = "◀"
	pal_prev.focus_mode = Control.FOCUS_NONE
	pal_prev.custom_minimum_size = Vector2(28, 0)
	pal_prev.pressed.connect(_on_palette_cycle.bind(slot, -1))
	pal_row.add_child(pal_prev)
	var pal_lbl: Label = Label.new()
	pal_lbl.text = "Default"
	pal_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pal_lbl.custom_minimum_size = Vector2(110, 0)
	pal_lbl.add_theme_font_size_override("font_size", 13)
	pal_lbl.add_theme_color_override("font_color", Color(0.7, 0.74, 0.84))
	pal_row.add_child(pal_lbl)
	var pal_next: Button = Button.new()
	pal_next.text = "▶"
	pal_next.focus_mode = Control.FOCUS_NONE
	pal_next.custom_minimum_size = Vector2(28, 0)
	pal_next.pressed.connect(_on_palette_cycle.bind(slot, 1))
	pal_row.add_child(pal_next)
	txt.add_child(pal_row)
	row.add_child(txt)

	_clothing_rows[slot] = {"thumb": thumb, "name": item_lbl, "pal_row": pal_row, "pal_label": pal_lbl}
	_refresh_clothing_row(slot)
	return row


## The shared outfit-thumbnail renderer, created on first use and parented here so its SubViewport ticks.
func _thumb_renderer() -> OutfitThumbnailRenderer:
	if _outfit_thumbs == null or not is_instance_valid(_outfit_thumbs):
		_outfit_thumbs = OutfitThumbnailRenderer.new()
		add_child(_outfit_thumbs)
	return _outfit_thumbs


## Syncs one slot row to the working loadout: the worn item's name (rarity-coloured) + its thumbnail, or a
## "None" tile when the slot is empty. The thumbnail render is async (fire-and-forget; cached after first).
func _refresh_clothing_row(slot: int) -> void:
	if not _clothing_rows.has(slot):
		return
	var refs: Dictionary = _clothing_rows[slot]
	var item_lbl: Label = refs["name"]
	var thumb: TextureButton = refs["thumb"]
	var pal_row: HBoxContainer = refs.get("pal_row")
	var id: String = str(_working_loadout.get(slot, ""))
	if id == "":
		item_lbl.text = "— None —"
		item_lbl.add_theme_color_override("font_color", Color(0.62, 0.64, 0.72))
		thumb.texture_normal = null
		if pal_row != null:
			pal_row.visible = false
		return
	var item: Dictionary = ItemDatabase.get_item(id)
	item_lbl.text = str(item.get("name", id))
	item_lbl.add_theme_color_override("font_color", ItemDatabase.get_rarity_color(item.get("rarity", 0)))
	_assign_thumbnail(thumb, id)
	# The colourway scroller shows only for dyeable (skinned) garments.
	if pal_row != null:
		pal_row.visible = EquipmentData.is_skinned(id)
		if pal_row.visible:
			_refresh_palette_label(slot)


## Sets a slot's colourway-scroller label to the worn palette's display name (or "Default").
func _refresh_palette_label(slot: int) -> void:
	if not _clothing_rows.has(slot):
		return
	var lbl: Label = _clothing_rows[slot].get("pal_label")
	if lbl == null:
		return
	var pid: String = str(_working_loadout_palettes.get(slot, ""))
	if pid == "":
		lbl.text = "Default"
		return
	var p: ClothingPalette = ClothingPaletteRegistry.get_palette(StringName(pid))
	lbl.text = p.display_name if p != null else "Default"


## The colourway options for a dyeable slot: "" (Default) followed by every registered palette id.
func _palette_options() -> Array:
	var out: Array = [""]
	for p: ClothingPalette in ClothingPaletteRegistry.all_palettes():
		out.append(String(p.id))
	return out


## Cycles the worn colourway for `slot` and re-applies it live (no rebuild — repaints the worn garment).
func _on_palette_cycle(slot: int, dir: int) -> void:
	var opts: Array = _palette_options()
	if opts.size() <= 1:
		return
	var cur: String = str(_working_loadout_palettes.get(slot, ""))
	var idx: int = opts.find(cur)
	if idx < 0:
		idx = 0
	idx = wrapi(idx + dir, 0, opts.size())
	var pid: String = str(opts[idx])
	if pid == "":
		_working_loadout_palettes.erase(slot)
	else:
		_working_loadout_palettes[slot] = pid
	_refresh_palette_label(slot)
	_apply_preview_loadout()


## Awaits the renderer and swaps the rendered thumbnail in (guards against the row being freed mid-render).
func _assign_thumbnail(target: TextureButton, id: String) -> void:
	var tex: Texture2D = await _thumb_renderer().render_thumbnail(id, 68)
	if is_instance_valid(target):
		target.texture_normal = tex


## Opens the grid picker for `slot`: every item whose slot matches, plus a leading "None". Picking an item
## equips it (or clears the slot) and refreshes the row.
func _open_clothing_picker(slot: int) -> void:
	if _active_clothing_picker != null and is_instance_valid(_active_clothing_picker):
		return
	var entries: Array = [{"id": "", "name": "None", "color": Color(0.7, 0.72, 0.8)}]
	for id: String in EquipmentData.all_ids():
		if EquipmentData.slot_for(id) != slot:
			continue
		var item: Dictionary = ItemDatabase.get_item(id)
		entries.append({"id": id, "name": str(item.get("name", id)),
				"color": ItemDatabase.get_rarity_color(item.get("rarity", 0))})
	var popup: ClothingPickerPopup = ClothingPickerPopup.new()
	popup.set_anchors_preset(Control.PRESET_FULL_RECT)
	_active_clothing_picker = popup
	add_child(popup)
	popup.item_picked.connect(_on_clothing_item_picked.bind(slot))
	popup.dismissed.connect(_close_clothing_picker)
	popup.setup(str(EquipmentData.SLOT_NAMES.get(slot, "")), entries,
			str(_working_loadout.get(slot, "")), _thumb_renderer())


func _on_clothing_item_picked(id: String, slot: int) -> void:
	# A different (or no) garment in a slot drops that slot's colourway; evicted conflicting slots too.
	if id == "" or id != str(_working_loadout.get(slot, "")):
		_working_loadout_palettes.erase(slot)
	if id == "":
		_working_loadout.erase(slot)
	else:
		# Clear any mutually-exclusive slots (SUIT ↔ top/bottom, TWO_HANDED ↔ weapon/off-hand).
		for s: int in EquipmentData.conflicting_slots(slot):
			_working_loadout.erase(s)
			_working_loadout_palettes.erase(s)
		_working_loadout[slot] = id
	_close_clothing_picker()
	_apply_preview_loadout()
	# Refresh the picked row plus every slot it conflicts with (any may have been evicted).
	_refresh_clothing_row(slot)
	for s: int in EquipmentData.conflicting_slots(slot):
		_refresh_clothing_row(s)
	_refresh_fit_targets()  # the worn rigid-gear set changed → re-sync the Adjust Fit picker.
	_apply_combat_idle()    # equipping/removing held gear flips the preview to the sword idle / back.


func _close_clothing_picker() -> void:
	if _active_clothing_picker != null and is_instance_valid(_active_clothing_picker):
		_active_clothing_picker.queue_free()
	_active_clothing_picker = null


## ---- "Adjust Fit" tool (dev / modding) --------------------------------------------------------------
## Live nudge for bone-mounted gear that doesn't sit right in the hand. Core gear is normalised so it
## needs none of this, but modded weapons (modelled diagonally / off-origin) do — and the dev can fine-
## tune a core piece here too. Edits write through GearFit (auto-saved to user://, layered over the
## EquipmentData defaults) and rebuild the preview live, so the value you dial is exactly what ships.

## Builds the collapsible "Adjust Fit" section: a target picker (the currently-worn rigid pieces) + seven
## SpinBoxes (position x/y/z metres, rotation x/y/z degrees, height metres) + a Reset-to-default button.
func _build_fit_panel() -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)

	var sep: HSeparator = HSeparator.new()
	box.add_child(sep)
	box.add_child(_subheading("Adjust Fit (held / worn gear)"))

	var hint: Label = Label.new()
	hint.text = "Nudge how the selected gear sits in the hand. Core gear is pre-aligned — this is mainly for modded gear. Saved automatically."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	box.add_child(hint)

	_fit_target_option = ThemedDropdown.make()
	_fit_target_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fit_target_option.item_selected.connect(_on_fit_target_selected)
	box.add_child(_fit_target_option)

	_fit_spins.clear()
	box.add_child(_make_fit_row("Position", "px", "py", "pz", -1.0, 1.0, 0.01))
	box.add_child(_make_fit_row("Rotation", "rx", "ry", "rz", -180.0, 180.0, 1.0))
	# Height (metres, fitted) + Scale (extra multiplier) share a row, each labelled.
	var hrow: HBoxContainer = HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 6)
	hrow.add_child(_fit_axis_label("Height"))
	hrow.add_child(_make_fit_spin("h", 0.0, 4.0, 0.01))
	hrow.add_child(_fit_axis_label("Scale"))
	hrow.add_child(_make_fit_spin("s", 0.05, 10.0, 0.05, "×"))
	box.add_child(hrow)

	_fit_reset_btn = Button.new()
	_fit_reset_btn.text = "Reset to default"
	_fit_reset_btn.pressed.connect(_on_fit_reset)
	box.add_child(_fit_reset_btn)

	_fit_status = Label.new()
	_fit_status.add_theme_font_size_override("font_size", 12)
	_fit_status.add_theme_color_override("font_color", Color(0.5, 0.7, 0.55))
	box.add_child(_fit_status)
	return box


## One labelled triple-SpinBox row (e.g. Position x/y/z), registering each spin in _fit_spins under `kx`/`ky`/`kz`.
## Each spin shows an X / Y / Z prefix so the axis being edited is unambiguous.
func _make_fit_row(label: String, kx: String, ky: String, kz: String, lo: float, hi: float, step: float) -> Control:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.add_child(_fit_axis_label(label))
	row.add_child(_make_fit_spin(kx, lo, hi, step, "X"))
	row.add_child(_make_fit_spin(ky, lo, hi, step, "Y"))
	row.add_child(_make_fit_spin(kz, lo, hi, step, "Z"))
	return row


## A fixed-width row caption (e.g. "Position", "Height") for the fit controls.
func _fit_axis_label(text: String) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.custom_minimum_size = Vector2(56, 0)
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color(0.6, 0.64, 0.74))
	return lbl


## A single fit SpinBox, registered in _fit_spins[key]; value changes route to _on_fit_value_changed. The
## `prefix` (e.g. "X" / "Y" / "Z" / "×") labels which axis / quantity the box drives.
func _make_fit_spin(key: String, lo: float, hi: float, step: float, prefix: String = "") -> SpinBox:
	var spin: SpinBox = SpinBox.new()
	spin.min_value = lo
	spin.max_value = hi
	spin.step = step
	spin.prefix = prefix
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin.value_changed.connect(_on_fit_value_changed)
	_fit_spins[key] = spin
	return spin


## Rebuilds the target picker from the worn loadout's rigid (bone-mounted) pieces — the only ones with a
## grip fit to nudge (skinned outfits deform with the body instead). Disables the controls when none are
## worn. Called after the panel is built and whenever the loadout changes.
func _refresh_fit_targets() -> void:
	if _fit_target_option == null:
		return
	_fit_target_ids.clear()
	for slot: Variant in _working_loadout:
		var id: String = str(_working_loadout[slot])
		if not EquipmentData.entry_for(id).is_empty():  # rigid (has an EQUIPMENT entry) — skinned outfits return {}
			_fit_target_ids.append(id)
	_fit_target_option.clear()
	for id: String in _fit_target_ids:
		_fit_target_option.add_item(str(ItemDatabase.get_item(id).get("name", id)))
	var have: bool = not _fit_target_ids.is_empty()
	_fit_target_option.disabled = not have
	_set_fit_controls_enabled(have)
	if not have:
		_fit_target_id = ""
		_fit_status.text = "Equip a weapon, shield or amulet to adjust its fit."
		return
	# Keep the current target selected if it's still worn, else fall back to the first.
	var idx: int = _fit_target_ids.find(_fit_target_id)
	if idx < 0:
		idx = 0
	_fit_target_option.select(idx)
	_on_fit_target_selected(idx)


## Enables / disables the spin rows + reset button (greyed out when nothing nudgeable is worn).
func _set_fit_controls_enabled(on: bool) -> void:
	for key: Variant in _fit_spins:
		(_fit_spins[key] as SpinBox).editable = on
	if _fit_reset_btn != null:
		_fit_reset_btn.disabled = not on


## A target was picked: remember it and load its current fit into the spin boxes.
func _on_fit_target_selected(idx: int) -> void:
	if idx < 0 or idx >= _fit_target_ids.size():
		return
	_fit_target_id = _fit_target_ids[idx]
	_load_fit_into_spins(_fit_target_id)


## Pushes `item_id`'s effective fit (GearFit: defaults + any override) into the spin boxes, guarding the
## value_changed feedback so loading doesn't re-write the override.
func _load_fit_into_spins(item_id: String) -> void:
	var fit: Dictionary = GearFit.get_fit(item_id)
	var pos: Vector3 = fit["pos"]
	var rot: Vector3 = fit["rot"]
	_fit_loading = true
	(_fit_spins["px"] as SpinBox).value = pos.x
	(_fit_spins["py"] as SpinBox).value = pos.y
	(_fit_spins["pz"] as SpinBox).value = pos.z
	(_fit_spins["rx"] as SpinBox).value = rot.x
	(_fit_spins["ry"] as SpinBox).value = rot.y
	(_fit_spins["rz"] as SpinBox).value = rot.z
	(_fit_spins["h"] as SpinBox).value = float(fit["height"])
	(_fit_spins["s"] as SpinBox).value = float(fit["scale"])
	_fit_loading = false
	_update_fit_status()


## A spin box changed: gather all seven, save the override through GearFit, and rebuild the held visual live.
func _on_fit_value_changed(_v: float) -> void:
	if _fit_loading or _fit_target_id == "":
		return
	var pos := Vector3((_fit_spins["px"] as SpinBox).value, (_fit_spins["py"] as SpinBox).value, (_fit_spins["pz"] as SpinBox).value)
	var rot := Vector3((_fit_spins["rx"] as SpinBox).value, (_fit_spins["ry"] as SpinBox).value, (_fit_spins["rz"] as SpinBox).value)
	var height: float = (_fit_spins["h"] as SpinBox).value
	var scale: float = (_fit_spins["s"] as SpinBox).value
	GearFit.set_fit(_fit_target_id, pos, rot, height, scale)
	_apply_preview_loadout()
	_update_fit_status()


## Reverts the current target to its EquipmentData default (drops the override) and reloads the spins.
func _on_fit_reset() -> void:
	if _fit_target_id == "":
		return
	GearFit.clear_fit(_fit_target_id)
	_load_fit_into_spins(_fit_target_id)
	_apply_preview_loadout()


## Shows whether the current target carries a saved (custom) fit or is on the convention default.
func _update_fit_status() -> void:
	if _fit_status == null:
		return
	if _fit_target_id == "":
		_fit_status.text = ""
	elif GearFit.has_override(_fit_target_id):
		_fit_status.text = "Custom fit saved."
	else:
		_fit_status.text = "Using default (normalised) fit."


## A small section sub-heading label.
func _subheading(text: String) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 16)
	lbl.add_theme_color_override("font_color", Color(0.85, 0.78, 0.45))
	return lbl


## Builds one "◀ value ▶" cycler for a STYLE axis (hair / eyebrows). Returns its value Label.
func _add_style_cycler(parent: VBoxContainer, title: String, axis: StringName) -> Label:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)

	var name_lbl: Label = Label.new()
	name_lbl.text = title
	name_lbl.custom_minimum_size = Vector2(92, 0)
	name_lbl.add_theme_font_size_override("font_size", 16)
	name_lbl.add_theme_color_override("font_color", Color(0.72, 0.76, 0.85))
	row.add_child(name_lbl)

	var prev: Button = Button.new()
	prev.text = "◀"
	MenuStyle.style_menu_button(prev, 15, 32, 30)
	prev.pressed.connect(_on_style_cycle.bind(axis, -1))
	row.add_child(prev)

	var value: Label = Label.new()
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.custom_minimum_size = Vector2(120, 0)
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.add_theme_font_size_override("font_size", 16)
	value.add_theme_color_override("font_color", Color.WHITE)
	row.add_child(value)

	var next: Button = Button.new()
	next.text = "▶"
	MenuStyle.style_menu_button(next, 15, 32, 30)
	next.pressed.connect(_on_style_cycle.bind(axis, 1))
	row.add_child(next)

	return value


## Builds one body-shape slider row (name + HSlider over [0, 1], centred at NEUTRAL). `key` is the
## cosmetics key it edits ("body_shoulders" etc.), or "" for the master Feminine⟷Masculine slider.
## Returns the HSlider so refresh can sync it.
func _add_body_slider(parent: VBoxContainer, title: String, key: String) -> HSlider:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)

	var name_lbl: Label = Label.new()
	name_lbl.text = title
	name_lbl.custom_minimum_size = Vector2(150, 0)
	name_lbl.add_theme_font_size_override("font_size", 15)
	# The master slider reads a touch brighter than its dependent per-region sliders.
	name_lbl.add_theme_color_override("font_color", Color(0.85, 0.82, 0.6) if key == "" else Color(0.72, 0.76, 0.85))
	row.add_child(name_lbl)

	var slider: HSlider = HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.01
	slider.value = CosmeticsCatalog.BODY_NEUTRAL
	slider.custom_minimum_size = Vector2(150, 0)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value_changed.connect(_on_body_slider.bind(key))
	row.add_child(slider)

	return slider


## Builds one colour-axis row: a name, a palette cycler (◀ value ▶), a ColorPickerButton swatch whose
## popup carries a hex field, and a hex mirror label. Returns its control references for refresh.
func _add_color_axis(parent: VBoxContainer, title: String, axis: String) -> Dictionary:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	parent.add_child(row)

	var name_lbl: Label = Label.new()
	name_lbl.text = title
	name_lbl.custom_minimum_size = Vector2(48, 0)
	name_lbl.add_theme_font_size_override("font_size", 16)
	name_lbl.add_theme_color_override("font_color", Color(0.72, 0.76, 0.85))
	row.add_child(name_lbl)

	var prev: Button = Button.new()
	prev.text = "◀"
	MenuStyle.style_menu_button(prev, 14, 30, 28)
	prev.pressed.connect(_on_color_cycle.bind(axis, -1))
	row.add_child(prev)

	var value: Label = Label.new()
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.custom_minimum_size = Vector2(84, 0)
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.add_theme_font_size_override("font_size", 14)
	value.add_theme_color_override("font_color", Color.WHITE)
	row.add_child(value)

	var next: Button = Button.new()
	next.text = "▶"
	MenuStyle.style_menu_button(next, 14, 30, 28)
	next.pressed.connect(_on_color_cycle.bind(axis, 1))
	row.add_child(next)

	var picker: ColorPickerButton = ColorPickerButton.new()
	picker.custom_minimum_size = Vector2(56, 28)
	picker.edit_alpha = false
	picker.color_changed.connect(_on_color_picked.bind(axis))
	row.add_child(picker)

	var hex: Label = Label.new()
	hex.add_theme_font_size_override("font_size", 13)
	hex.add_theme_color_override("font_color", Color(0.82, 0.82, 0.9))
	hex.custom_minimum_size = Vector2(70, 0)
	hex.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(hex)

	return {"value": value, "picker": picker, "hex": hex}


## Builds one APPEARANCE row: a STYLE cycler (◀ value ▶) then a COLOUR control (◀ value ▶ + swatch) on the
## SAME line, style first. `style_axis` is the style cycler's axis (hair / brows / eye_style); `color_axis`
## the colour axis (hair_color / brow_color / eye_color). Returns { "style": <Label>, "color": <refs> } so
## refresh can sync both. (Compact — no inline hex label; the swatch popup still carries the hex field.)
func _add_appearance_row(parent: VBoxContainer, title: String, style_axis: StringName, color_axis: String) -> Dictionary:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 5)
	parent.add_child(row)

	var name_lbl: Label = Label.new()
	name_lbl.text = title
	name_lbl.custom_minimum_size = Vector2(64, 0)
	name_lbl.add_theme_font_size_override("font_size", 15)
	name_lbl.add_theme_color_override("font_color", Color(0.72, 0.76, 0.85))
	row.add_child(name_lbl)

	# Style cycler: ◀ value ▶
	var sprev: Button = Button.new()
	sprev.text = "◀"
	MenuStyle.style_menu_button(sprev, 14, 28, 28)
	sprev.pressed.connect(_on_style_cycle.bind(style_axis, -1))
	row.add_child(sprev)
	var sval: Label = Label.new()
	sval.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sval.custom_minimum_size = Vector2(74, 0)
	sval.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sval.add_theme_font_size_override("font_size", 13)
	sval.add_theme_color_override("font_color", Color.WHITE)
	row.add_child(sval)
	var snext: Button = Button.new()
	snext.text = "▶"
	MenuStyle.style_menu_button(snext, 14, 28, 28)
	snext.pressed.connect(_on_style_cycle.bind(style_axis, 1))
	row.add_child(snext)

	# Colour control: ◀ value ▶ + swatch (the swatch's popup carries the hex field).
	var cprev: Button = Button.new()
	cprev.text = "◀"
	MenuStyle.style_menu_button(cprev, 14, 26, 28)
	cprev.pressed.connect(_on_color_cycle.bind(color_axis, -1))
	row.add_child(cprev)
	var cval: Label = Label.new()
	cval.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cval.custom_minimum_size = Vector2(58, 0)
	cval.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cval.add_theme_font_size_override("font_size", 13)
	cval.add_theme_color_override("font_color", Color.WHITE)
	row.add_child(cval)
	var cnext: Button = Button.new()
	cnext.text = "▶"
	MenuStyle.style_menu_button(cnext, 14, 26, 28)
	cnext.pressed.connect(_on_color_cycle.bind(color_axis, 1))
	row.add_child(cnext)
	var picker: ColorPickerButton = ColorPickerButton.new()
	picker.custom_minimum_size = Vector2(44, 26)
	picker.edit_alpha = false
	picker.color_changed.connect(_on_color_picked.bind(color_axis))
	row.add_child(picker)

	return {"style": sval, "color": {"value": cval, "picker": picker, "hex": null}}


# ──────────────────────────────────────────────────────────────────────────────────────────────────
# Character switching + preview
# ──────────────────────────────────────────────────────────────────────────────────────────────────

## The creator's roster: only characters built on the MakeHuman base (CREATOR_BASE) — the makehuman
## built-in itself plus any saved core/mod character whose base_id is makehuman. Drops the UE-mannequin
## Hero/Heroine and the minigame example presets (festival_hero / ei_warlord / td_commander) built on them.
func _makehuman_entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e: Dictionary in CharacterRoster.playable():
		var base: StringName = StringName(str(e.get("base_id", e.get("id", &""))))
		if base == CREATOR_BASE:
			out.append(e)
	return out


## Switches the highlighted character: loads its saved cosmetics, rebuilds the preview, and refreshes
## the labels + appearance controls. The worn loadout is character-independent and left untouched.
func _select_character(i: int) -> void:
	if _entries.is_empty():
		return
	var n: int = _entries.size()
	_index = ((i % n) + n) % n
	_load_working_from_entry(_entries[_index])
	_rebuild_preview()
	_refresh_character()
	_refresh_cosmetics_ui()
	_refresh_clothing_ui()
	_refresh_identity_ui()
	_refresh_action_states()


## Seeds the working character (identity, base, cosmetics, loadout, source) from a roster entry. For
## a built-in the working char IS that base rig (source builtin, no def); for a custom character it
## loads the backing CharacterDef so edits / Save / Delete target it.
func _load_working_from_entry(entry: Dictionary) -> void:
	var id: StringName = entry.get("id", &"")
	_working = PlayerCharacter.get_cosmetics(id)
	_working_name = str(entry.get("display_name", ""))
	_working_desc = str(entry.get("description", ""))
	_working_source = StringName(str(entry.get("source", "builtin")))
	_working_def = CharacterRegistry.get_def(id)  # null for a built-in
	if _working_def != null:
		_working_base = _working_def.base_id
		if not _working_def.loadout.is_empty():
			_working_loadout = _working_def.loadout.duplicate()
		_working_loadout_palettes = _working_def.loadout_palettes.duplicate()
	else:
		# A built-in entry is itself a base rig — a FRESH template. Start it on a random preset skin tone
		# (clearing any custom hex) so a new character isn't always the same default colour. A saved custom
		# character keeps its chosen skin (it has a def, so this branch is skipped).
		_working_base = id
		_working["skin"] = randi() % CosmeticsCatalog.SKIN_TONES.size()
		_working["hair_color"] = randi() % CosmeticsCatalog.HAIR_COLORS.size()
		_working["eye_color"] = randi() % CosmeticsCatalog.EYE_COLORS.size()
		_working.erase("skin_hex")
		_working.erase("hair_color_hex")
		_working.erase("eye_color_hex")


## Frees the old preview body and builds the highlighted character, then applies the working cosmetics
## and worn loadout and repopulates the animations dropdown.
func _rebuild_preview() -> void:
	# Build the body from the working BASE rig (so changing the Base body dropdown rebuilds it); a
	# custom character borrows its base rig's GLB + placement. Falls back to the highlighted entry.
	var entry: Dictionary = CharacterRoster.get_builtin(_working_base)
	if entry.is_empty():
		entry = _entries[_index]
	if _preview_model != null and is_instance_valid(_preview_model):
		_preview_model.queue_free()
	_preview_model = Node3D.new()
	_preview_model.name = "PreviewModel"
	_animator = PlayerAvatar.build_entry(_preview_model, entry)
	# Start facing the camera (which sits on +Z): the character art's front is its +Z, so no spin needed.
	_preview_model.rotation.y = 0.0
	_preview_viewport.add_child(_preview_model)
	_apply_preview_cosmetics()
	_apply_preview_loadout()
	_populate_animations()
	_setup_head_look()
	_repaint_tattoo()  # re-composite any painted tattoo onto the freshly-built preview skin.


## Re-applies the working cosmetics to the (already built) preview model — no rebuild, so cosmetic
## tweaks update instantly.
func _apply_preview_cosmetics() -> void:
	if _preview_model != null and is_instance_valid(_preview_model):
		PlayerAvatar.apply_cosmetics(_preview_model, _working)


## Re-applies ONLY the colour tints to the preview (no hair/brow re-attach) — used for live colour
## edits, which fire rapidly while a colour picker is dragged.
func _apply_preview_tint() -> void:
	if _preview_model != null and is_instance_valid(_preview_model):
		PlayerAvatar.retint_cosmetics(_preview_model, _working)


## Re-applies the working worn loadout (+ colourways) to the (already built) preview model.
func _apply_preview_loadout() -> void:
	if _preview_model != null and is_instance_valid(_preview_model):
		PlayerAvatar.apply_loadout(_preview_model, _working_loadout, _working_loadout_palettes)


## Re-applies ONLY the body-shape bone scaling to the preview (no hair/brow/tint) — used for live
## body-slider dragging, which fires rapidly while a slider is moved.
func _apply_preview_body() -> void:
	if _preview_model != null and is_instance_valid(_preview_model):
		PlayerAvatar.apply_body_shape(_preview_model, _working)


## Attaches head look-at IK to the freshly-built rig plus a small target the head turns toward, so a
## left-drag on the preview makes the character look around (the default gaze rests slightly downward,
## LOOK_REST, so the character isn't angled up at the player). No-op on a body with no skeleton (the
## procedural placeholder). The old IK/target are freed with the previous preview model, so this just
## rewires for the new one.
func _setup_head_look() -> void:
	_ik = null
	_look_target = null
	_look_offset = Vector2.ZERO
	if _animator == null:
		return
	var skel: Skeleton3D = _animator.get_skeleton()
	if skel == null:
		return
	_look_target = Node3D.new()
	_look_target.name = "LookTarget"
	_look_target.position = LOOK_REST
	_preview_model.add_child(_look_target)
	_ik = HumanoidIK.attach(skel, _look_target)
	if _ik != null:
		_ik.set_look_enabled(true)


## Positions the head's look target from the current drag offset (no-op without a target).
func _apply_look() -> void:
	if _look_target != null and is_instance_valid(_look_target):
		_look_target.position = LOOK_REST + Vector3(_look_offset.x, _look_offset.y, 0.0)


## Repopulates the animations dropdown from the current character's rig and starts it on Idle. Disabled
## (with a placeholder entry) when the body can't animate — e.g. a character whose GLB isn't present.
func _populate_animations() -> void:
	_anim_dropdown.clear()
	_preview_clip = ""
	var player: AnimationPlayer = _animator.get_player() if _animator != null else null
	if player == null:
		_anim_dropdown.add_item("No animations")
		_anim_dropdown.disabled = true
		return

	# Collect playable clips (skip the importer's "RESET" pose), shown by a friendly name but driven
	# by their real rig name (kept in item metadata).
	var clips: Array[String] = []
	for n: String in player.get_animation_list():
		if n == "RESET":
			continue
		clips.append(n)
	if clips.is_empty():
		_anim_dropdown.add_item("No animations")
		_anim_dropdown.disabled = true
		return
	clips.sort()
	_anim_dropdown.disabled = false
	for i: int in range(clips.size()):
		_anim_dropdown.add_item(_pretty_clip_name(clips[i]), i)
		_anim_dropdown.set_item_metadata(i, clips[i])

	# Preselect the rig's Idle clip (what attach() already started), else the first entry.
	var idle: String = str(_animator.resolved_clips().get(HumanoidClipMap.IDLE, ""))
	var sel: int = 0
	for i: int in range(clips.size()):
		if clips[i] == idle:
			sel = i
			break
	_anim_dropdown.select(sel)
	_preview_clip = str(_anim_dropdown.get_item_metadata(sel))
	_animator.play_named(_preview_clip)
	# Loop the chosen clip in the preview: re-issue it when a one-shot finishes (looping clips never
	# emit this). The signal auto-disconnects when the old player is freed on a character switch.
	if not player.animation_finished.is_connected(_on_preview_anim_finished):
		player.animation_finished.connect(_on_preview_anim_finished)
	# If the freshly-built character is already holding gear, open on the sword idle instead of neutral.
	_apply_combat_idle()


## A clip's display name: the part after any "library/" or "Armature|" prefix, spaced + title-cased.
func _pretty_clip_name(raw: String) -> String:
	var s: String = raw
	var bar: int = s.rfind("|")
	if bar >= 0:
		s = s.substr(bar + 1)
	var slash: int = s.rfind("/")
	if slash >= 0:
		s = s.substr(slash + 1)
	s = s.replace("_", " ").strip_edges()
	return s.capitalize() if s != "" else raw


# ──────────────────────────────────────────────────────────────────────────────────────────────────
# Label / control refresh
# ──────────────────────────────────────────────────────────────────────────────────────────────────

## Updates the name / index / description / status labels.
func _refresh_character() -> void:
	_name_label.text = _working_name if _working_name != "" else "Unnamed"
	_index_label.text = "%d / %d  ·  %s" % [_index + 1, _entries.size(), _source_label()]
	if CharacterRoster.model_exists(_working_base):
		_status_label.text = ""
	else:
		var missing: String = str(CharacterRoster.get_builtin(_working_base).get("glb", "")).get_file()
		_status_label.text = "Placeholder body — model file not found (%s)" % missing


## A short tag for the highlighted character's tier, shown next to the index.
func _source_label() -> String:
	match _working_source:
		&"core":
			return "Core"
		&"mod":
			return "Mod"
		_:
			return "Built-in"


## Updates the appearance tab's style values + colour axes to match the working cosmetics.
func _refresh_cosmetics_ui() -> void:
	var hair_idx: int = CosmeticsCatalog.hair_index_of(_working.get("hair", &"none"))
	_hair_value.text = str(CosmeticsCatalog.HAIR[hair_idx]["display_name"])
	var brow_idx: int = CosmeticsCatalog.brow_index_of(_working.get("brows", &"default"))
	_brows_value.text = str(CosmeticsCatalog.BROWS[brow_idx]["display_name"])
	var eye_idx: int = CosmeticsCatalog.eye_style_index_of(_working.get("eye_style", &"human"))
	_eyes_value.text = str(CosmeticsCatalog.EYE_STYLES[eye_idx]["display_name"])
	var lip_idx: int = CosmeticsCatalog.lip_style_index_of(_working.get("lip_style", &"nude"))
	_lips_value.text = str(CosmeticsCatalog.LIP_STYLES[lip_idx]["display_name"])
	_refresh_color_axis("hair_color")
	_refresh_color_axis("brow_color")
	_refresh_color_axis("eye_color")
	_refresh_color_axis("lip_color")
	_refresh_color_axis("skin")
	_refresh_body_sliders()


## Syncs the body-shape sliders (and the master) to the working cosmetics, under the _syncing guard so
## the programmatic set doesn't echo back through _on_body_slider as a user edit.
func _refresh_body_sliders() -> void:
	_syncing = true
	for key: Variant in _body_refs:
		(_body_refs[key] as HSlider).value = float(_working.get(str(key), CosmeticsCatalog.BODY_NEUTRAL))
	_syncing = false


## Updates one colour axis's value label, swatch and hex mirror to the working cosmetics. The swatch
## is set under the _syncing guard so it doesn't echo back as a fresh custom pick.
func _refresh_color_axis(axis: String) -> void:
	var palette: Array[Dictionary] = _palette_for(axis)
	if palette.is_empty():
		return
	var idx: int = clampi(int(_working.get(axis, 0)), 0, palette.size() - 1)
	var hex: String = str(_working.get(axis + "_hex", ""))
	var refs: Dictionary = _color_refs[axis]
	var value: Label = refs["value"]
	var picker: ColorPickerButton = refs["picker"]
	var hex_lbl: Label = refs["hex"]  # null on the compact appearance rows (no inline hex label)

	var eff: Color
	if hex != "" and Color.html_is_valid(hex):
		eff = Color.html(hex)
		value.text = "Custom"
	else:
		eff = palette[idx]["color"]
		value.text = str(palette[idx]["name"])

	_syncing = true
	picker.color = eff
	_syncing = false
	if hex_lbl != null:
		hex_lbl.text = "#" + eff.to_html(false)


## Re-syncs every Clothing-tab slot row to the working loadout (worn item name + thumbnail, or None).
func _refresh_clothing_ui() -> void:
	for slot: Variant in _clothing_rows:
		_refresh_clothing_row(int(slot))
	_refresh_fit_targets()  # keep the Adjust Fit picker in sync with the (re)loaded worn gear.


# ──────────────────────────────────────────────────────────────────────────────────────────────────
# Input handlers
# ──────────────────────────────────────────────────────────────────────────────────────────────────

## Switches the right panel between the Appearance and Clothing tabs.
func _show_tab(appearance: bool) -> void:
	_appearance_content.visible = appearance
	_clothing_content.visible = not appearance
	_style_tab(_tab_appearance_btn, appearance)
	_style_tab(_tab_clothing_btn, not appearance)


## Highlights the active tab button (gold text) and dims the inactive one.
func _style_tab(btn: Button, active: bool) -> void:
	btn.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4) if active else Color(0.7, 0.7, 0.78))


## Cycles a STYLE axis (hair / eyebrows) by `dir`, updates the working cosmetics, and live-applies.
func _on_style_cycle(axis: StringName, dir: int) -> void:
	match axis:
		&"hair":
			_working["hair"] = _cycle_id(CosmeticsCatalog.HAIR, _working.get("hair", &"none"), dir)
		&"brows":
			_working["brows"] = _cycle_id(CosmeticsCatalog.BROWS, _working.get("brows", &"default"), dir)
		&"eye_style":
			_working["eye_style"] = _cycle_id(CosmeticsCatalog.EYE_STYLES, _working.get("eye_style", &"human"), dir)
		&"lip_style":
			_working["lip_style"] = _cycle_id(CosmeticsCatalog.LIP_STYLES, _working.get("lip_style", &"nude"), dir)
	_refresh_cosmetics_ui()
	_apply_preview_cosmetics()


## Cycles a COLOUR axis through its palette by `dir`. Picking a preset CLEARS any custom hex override,
## so the cycler is also the "reset to a preset" control.
func _on_color_cycle(axis: String, dir: int) -> void:
	var palette: Array[Dictionary] = _palette_for(axis)
	if palette.is_empty():
		return
	_working[axis] = wrapi(int(_working.get(axis, 0)) + dir, 0, palette.size())
	_working[axis + "_hex"] = ""
	_refresh_color_axis(axis)
	_apply_preview_tint()


## Stores a freely-picked colour as a custom hex override for `axis` (ignored while syncing the swatch
## programmatically) and live-applies it.
func _on_color_picked(color: Color, axis: String) -> void:
	if _syncing:
		return
	_working[axis + "_hex"] = "#" + color.to_html(false)
	_refresh_color_axis(axis)
	_apply_preview_tint()


## Body-shape slider moved. `key` == "" is the master: it drives all three region values (and their
## sliders) together. A per-region slider updates just its value and re-derives the master display.
## Either way the working cosmetics change and the preview body reshapes live. Ignored while syncing.
func _on_body_slider(value: float, key: String) -> void:
	if _syncing or key == "":
		return
	# Every BUILD/PROPORTIONS slider drives exactly its own cosmetics key now (the master is just the gender
	# macro — MorphComposer reshapes the regions from it, so dragging it does not move the region sliders).
	_working[key] = value
	_apply_preview_body()


## Plays the dropdown-selected clip on the preview model.
func _on_anim_selected(index: int) -> void:
	if _animator == null:
		return
	var clip: String = str(_anim_dropdown.get_item_metadata(index))
	if clip == "":
		return
	_preview_clip = clip
	_animator.play_named(clip)


## Re-issues the chosen preview clip when a one-shot finishes, so it loops for study (looping clips
## never reach here).
func _on_preview_anim_finished(_anim_name: StringName) -> void:
	if _animator == null or _preview_clip == "":
		return
	_animator.play_named(_preview_clip)


## Steps the animation dropdown by `dir` (wrapping) and plays the newly-selected clip. The keyboard
## (PageUp / PageDown) shortcut for the dropdown. No-op when the body can't animate. `select()` doesn't
## emit `item_selected`, so the play is driven through `_on_anim_selected` explicitly.
func _cycle_animation(dir: int) -> void:
	if _animator == null or _anim_dropdown.disabled or _anim_dropdown.item_count == 0:
		return
	var next: int = wrapi(_anim_dropdown.selected + dir, 0, _anim_dropdown.item_count)
	_anim_dropdown.select(next)
	_on_anim_selected(next)


## Held-gear → combat stance: equipping a weapon, shield or two-hander switches the preview to the rig's
## "Sword Idle" clip so the pose matches the gear; clearing all held gear reverts to the neutral Idle.
## No-op when the rig can't animate or lacks the target clip (a sparse rig just keeps its current pose).
## Keeps the animation dropdown in sync. Called after equip changes and after the clip list (re)populates.
func _apply_combat_idle() -> void:
	if _animator == null or _anim_dropdown == null or _anim_dropdown.disabled:
		return
	var clip: String = ""
	if _has_held_gear():
		clip = _find_clip_by_tail("sword_idle")
	if clip == "":  # no held gear, or the rig has no Sword_Idle clip → fall back to the neutral idle.
		clip = str(_animator.resolved_clips().get(HumanoidClipMap.IDLE, ""))
	_select_preview_clip(clip)


## True when the working loadout holds anything in a hand (weapon / off-hand / two-handed).
func _has_held_gear() -> bool:
	for slot: Variant in _working_loadout:
		match int(slot):
			EquipmentData.Slot.WEAPON, EquipmentData.Slot.OFFHAND, EquipmentData.Slot.TWO_HANDED:
				return true
	return false


## The full rig clip name whose friendly tail (post "library/" / "Armature|") matches `keyword` (lower,
## underscored — e.g. "sword_idle"), or "" when the rig has no such clip.
func _find_clip_by_tail(keyword: String) -> String:
	for i: int in range(_anim_dropdown.item_count):
		var full: String = str(_anim_dropdown.get_item_metadata(i))
		if _pretty_clip_name(full).to_lower().replace(" ", "_") == keyword:
			return full
	return ""


## Selects `full_clip` in the dropdown and plays it (no-op if it isn't in the list). Keeps _preview_clip in
## sync so the one-shot re-issue loop stays on this clip.
func _select_preview_clip(full_clip: String) -> void:
	if full_clip == "":
		return
	for i: int in range(_anim_dropdown.item_count):
		if str(_anim_dropdown.get_item_metadata(i)) == full_clip:
			_anim_dropdown.select(i)
			_preview_clip = full_clip
			_animator.play_named(full_clip)
			return


## The palette array for a colour axis, or [] for an unknown axis.
func _palette_for(axis: String) -> Array[Dictionary]:
	match axis:
		"hair_color":
			return CosmeticsCatalog.HAIR_COLORS
		"brow_color":
			return CosmeticsCatalog.HAIR_COLORS  # brows reuse the natural hair-colour range, own index
		"eye_color":
			return CosmeticsCatalog.EYE_COLORS
		"lip_color":
			return CosmeticsCatalog.LIPSTICK_COLORS
		"skin":
			return CosmeticsCatalog.SKIN_TONES
	return []


## The id one step (`dir`) from `current` in an option list (wraps around).
func _cycle_id(list: Array[Dictionary], current: StringName, dir: int) -> StringName:
	var idx: int = 0
	for i: int in range(list.size()):
		if list[i]["id"] == current:
			idx = i
			break
	idx = wrapi(idx + dir, 0, list.size())
	return list[idx]["id"]


# ── Preview framing & head look-at ───────────────────────────────────────────────────────────────

## Mouse over the preview: the wheel nudges the continuous zoom target (eased to it in _process), and
## a left-drag turns the character's head to look around (eased back to level on release).
func _on_preview_gui_input(event: InputEvent) -> void:
	# Paint mode: left-drag inks the character (raycast → UV → stroke) instead of rotating the head.
	if _paint_mode and _handle_paint_input(event):
		return
	if event is InputEventMouseButton and event.pressed:
		# Clicking the preview drops keyboard focus from any Adjust Fit text box, so Q / E (rotate),
		# PgUp / PgDn (animations) and the look-drag work again instead of typing into the spin box.
		get_viewport().gui_release_focus()
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom_target = clampf(_zoom_target + ZOOM_STEP, 0.0, 1.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom_target = clampf(_zoom_target - ZOOM_STEP, 0.0, 1.0)
	elif event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		# Drag the head to look around: right/up drag moves the gaze right/up so the head follows the
		# cursor. Clamped to ±LOOK_MAX; eased back to centre in _process once the button is released.
		_look_offset.x = clampf(_look_offset.x + event.relative.x * LOOK_SENS, -LOOK_MAX, LOOK_MAX)
		_look_offset.y = clampf(_look_offset.y - event.relative.y * LOOK_SENS, -LOOK_MAX, LOOK_MAX)
		_apply_look()


## Handles a paint gesture on the preview: left press starts a stroke, left drag extends it (resolving the
## UV under the cursor) with a live low-res preview each motion, release commits + bakes (full-res, in the
## background). Returns true when it consumed the event (so the caller skips the rotate/look path). Left
## button only — wheel-zoom still works in paint mode.
func _handle_paint_input(event: InputEvent) -> bool:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if not _ensure_painter():
				return false
			_painting_stroke = true
			_painter.begin_stroke()
			_painter.extend_stroke(event.position)
			_preview_tattoo_live()
			return true
		else:
			if _painting_stroke:
				_painter.end_stroke()
				_painting_stroke = false
				_repaint_tattoo()
			return true
	elif event is InputEventMouseMotion and _painting_stroke and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		_painter.extend_stroke(event.position)
		_preview_tattoo_live()
		return true
	return false


## Parks the preview camera at the current (continuous) zoom: interpolates height + distance between
## the full-body and face framings, looking straight ahead so the framing stays screen-centred.
func _apply_zoom() -> void:
	if _preview_camera == null:
		return
	var y: float = lerpf(float(ZOOM_FAR["y"]), float(ZOOM_NEAR["y"]), _zoom)
	var z: float = lerpf(float(ZOOM_FAR["z"]), float(ZOOM_NEAR["z"]), _zoom)
	_preview_camera.position = Vector3(0.0, y, z)


# ── Navigation ───────────────────────────────────────────────────────────────────────────────────

func _on_prev() -> void:
	_select_character(_index - 1)


func _on_next() -> void:
	_select_character(_index + 1)


## Commits the highlighted character, its cosmetics and the worn loadout as the saved selection, then
## returns to the main menu. The loadout is pushed to EquipmentMgr so the created character carries it
## into the overworld (visual-only equipment, no inventory cost).
func _on_select() -> void:
	# Commit the WORKING character: a saved custom character selects by its own id; an unsaved working
	# look (including a freshly-started "New") applies to its base rig — a named, persistent character
	# requires Save Mod / Save to Core first, which adds it to the roster and reselects it.
	var id: StringName = _working_def.id if _working_def != null else _working_base
	PlayerCharacter.set_selected_id(id)
	PlayerCharacter.set_cosmetics(id, _working)
	_commit_loadout()
	if OverworldBootParams.creator_starts_overworld:
		OverworldBootParams.creator_starts_overworld = false
		OverworldBootParams.initial_map_id = FestQuestMapLayer.START_MAP
		if get_tree().change_scene_to_file("res://ff27/scenes/overworld.tscn") != OK:
			OverworldBootParams.clear()
		return
	_go_back()


## Replaces EquipmentMgr's loadout with the working try-on set.
func _commit_loadout() -> void:
	EquipmentMgr.clear()
	for slot: Variant in _working_loadout:
		EquipmentMgr.equip(str(_working_loadout[slot]))


# ──────────────────────────────────────────────────────────────────────────────────────────────────
# Identity editing
# ──────────────────────────────────────────────────────────────────────────────────────────────────

## Syncs the identity controls (Name / Description / Base body) to the working character.
func _refresh_identity_ui() -> void:
	if _name_input != null:
		_name_input.text = _working_name
	if _desc_input != null:
		_desc_input.text = _working_desc
	if _base_dropdown != null:
		for i: int in range(_base_ids.size()):
			if _base_ids[i] == _working_base:
				_base_dropdown.select(i)
				break


## Enables / disables the action buttons for the highlighted character's tier. Delete is mod-only
## (core / built-in characters can't be removed in-editor); Save Mod / Export need an active profile.
func _refresh_action_states() -> void:
	if _delete_btn != null:
		_delete_btn.disabled = _working_source != &"mod"
	var has_profile: bool = _profile() != null
	if _save_mod_btn != null:
		_save_mod_btn.disabled = not has_profile
	if _export_btn != null:
		_export_btn.disabled = not has_profile


func _on_name_changed(text: String) -> void:
	_working_name = text
	if _name_label != null:
		_name_label.text = text if text != "" else "Unnamed"


func _on_desc_changed(text: String) -> void:
	_working_desc = text
	if _desc_label != null:
		_desc_label.text = text


## Switches the working character's base rig: rebuilds the preview body (cosmetics + loadout re-apply)
## and refreshes the placeholder note.
func _on_base_selected(index: int) -> void:
	if index < 0 or index >= _base_ids.size():
		return
	_working_base = _base_ids[index]
	_rebuild_preview()
	_refresh_character()


# ──────────────────────────────────────────────────────────────────────────────────────────────────
# Actions: New / Edit / Save Mod / Save to Core / Export / Delete
# ──────────────────────────────────────────────────────────────────────────────────────────────────

## Resets the working character to a blank preset on the default base rig.
func _on_new() -> void:
	_working_source = &"builtin"
	_working_def = null
	_working_base = CREATOR_BASE
	_working_name = ""
	_working_desc = ""
	_working = CosmeticsCatalog.default_for(_working_base)
	_working_loadout = {}
	_working_loadout_palettes = {}
	_rebuild_preview()
	_refresh_character()
	_refresh_cosmetics_ui()
	_refresh_clothing_ui()
	_refresh_identity_ui()
	_refresh_action_states()
	_set_action_status("New character — customise, then Save Mod or Save to Core.", true)


## Opens a picker of the existing file-backed characters — the developer's Save-to-Core .tres files
## and any saved Mod characters — and jumps the creator to the chosen one so its cosmetics / loadout
## load for editing; a following Save to Core / Save Mod then overwrites that same file in place. The
## built-in base rigs aren't listed: they're not editable files (Saving from one creates a NEW
## character built on it). Re-scans the core folder first so a .tres added on disk this session shows.
func _on_edit() -> void:
	CharacterRegistry.reload_core()
	_entries = CharacterRoster.playable()
	var menu: PopupMenu = PopupMenu.new()
	for i: int in range(_entries.size()):
		var src: StringName = StringName(str(_entries[i].get("source", "builtin")))
		if src != &"core" and src != &"mod":
			continue
		var tag: String = "Core" if src == &"core" else "Mod"
		var nm: String = str(_entries[i].get("display_name", "Unnamed"))
		# The item id IS the index into _entries, so id_pressed selects it directly.
		menu.add_item("%s  ·  %s" % [nm, tag], i)
	if menu.item_count == 0:
		menu.queue_free()
		_set_action_status("No saved characters to edit yet — Save to Core or Save Mod first.", false)
		return
	add_child(menu)
	menu.id_pressed.connect(_on_edit_pick)
	menu.popup_hide.connect(menu.queue_free)
	menu.position = Vector2i(_edit_btn.get_screen_position() + Vector2(0.0, _edit_btn.size.y + 4.0))
	menu.popup()


## Selects the character chosen in the Edit picker (the menu item id is its index in _entries) and
## notes that a following Save overwrites it. _select_character loads its backing CharacterDef into the
## working state, so Save to Core / Save Mod targets the same file (see _existing_core_id / _on_save_mod).
func _on_edit_pick(index: int) -> void:
	if index < 0 or index >= _entries.size():
		return
	_select_character(index)
	_set_action_status("Editing '%s' — adjust it, then Save to Core / Save Mod to overwrite." % _working_name.strip_edges(), true)


## Saves the working character as a shareable mod character (per-profile custom-content mod), then
## reloads the mod so it's live and selects it in the switcher.
## Save Mod — asks which modpack to file the character under (the same ModpackPicker every editor
## uses), then writes it there.
func _on_save_mod() -> void:
	if not _require_name():
		return
	if _profile() == null:
		_set_action_status("No active profile — can't save a mod character.", false)
		return
	var picker := ModpackPicker.new()
	picker.setup("Save Character to Modpack", "characters.json")
	picker.chosen.connect(func(mod_id: String, dir: String) -> void:
		picker.queue_free()
		_save_mod_character_to(mod_id, dir))
	picker.canceled.connect(func() -> void: picker.queue_free())
	add_child(picker)
	picker.popup()


## Writes the working character into `dir` (a modpack directory) and hot-reloads that pack.
func _save_mod_character_to(mod_id: String, dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)

	var raw_id: String = _existing_mod_raw_id()
	var entry: Dictionary = _working_to_json(raw_id)
	var all_chars: Array = _load_existing_custom_characters(dir)
	all_chars = all_chars.filter(func(c: Dictionary) -> bool: return c.get("id", "") != raw_id)
	all_chars.append(entry)
	_save_json_file(dir + "characters.json", all_chars)
	_ensure_custom_manifest(dir, mod_id)

	# Reload the pack so CharacterRegistry picks up the change (re-registers cards too).
	var mod_loader: Node = get_node_or_null("/root/ModLoader")
	if mod_loader != null:
		mod_loader.reload_mod(mod_id, dir)

	_reselect_after_save(StringName("mod_%s_%s" % [mod_id, raw_id]))
	_set_action_status("Saved mod character '%s'." % _working_name.strip_edges(), true)


## Saves the working character into the game core as a CharacterDef .tres (add-only). Overwrites in
## place when editing an existing core character, else writes a fresh id.
func _on_save_core() -> void:
	if not _require_name():
		return
	var id: String = _existing_core_id()
	var path: String = CORE_DIR + id + ".tres"
	var def: CharacterDef = _build_working_def(id)
	def.source = &"core"
	def.tres_path = path

	DirAccess.make_dir_recursive_absolute(CORE_DIR)
	var err: int = ResourceSaver.save(def, path)
	if err != OK:
		_set_action_status("Save to core failed (error %d). Project files may be read-only." % err, false)
		push_warning("CharacterCreator: save to core failed (error %d) for %s" % [err, path])
		return

	CharacterRegistry.register_core(def)
	# Drop the catalog's CHARACTER index so the Card Editor's 3D grid (AssetCatalog-backed) re-includes
	# this character on its next open without a restart — mirrors how an image Upload invalidates IMAGE.
	AssetCatalog.invalidate(AssetCatalog.AssetType.CHARACTER)
	_reselect_after_save(StringName(id))
	_set_action_status("Saved core character '%s' → %s" % [def.display_name, path.get_file()], true)


## Exports the per-profile custom-content mod as a shareable .zip under user://exports/.
func _on_export() -> void:
	var profile: Node = _profile()
	if profile == null:
		_set_action_status("No active profile — nothing to export.", false)
		return
	var dir: String = profile.get_custom_cards_dir()
	if not FileAccess.file_exists(dir + "characters.json"):
		_set_action_status("No custom characters to export yet — Save Mod first.", false)
		return
	DirAccess.make_dir_recursive_absolute(EXPORT_DIR)
	var zip_path: String = EXPORT_DIR + "festquest_custom_%d.zip" % int(Time.get_unix_time_from_system())
	if _zip_dir(dir, zip_path):
		_set_action_status("Exported mod → %s" % ProjectSettings.globalize_path(zip_path), true)
	else:
		_set_action_status("Export failed.", false)


## Deletes the highlighted MOD character from the custom-content mod, reloads, and falls back to the
## first character. Core and built-in characters can't be deleted here.
func _on_delete() -> void:
	if _working_source != &"mod" or _working_def == null:
		_set_action_status("Only mod characters can be deleted.", false)
		return
	var profile: Node = _profile()
	if profile == null:
		_set_action_status("No active profile.", false)
		return
	var dir: String = profile.get_custom_cards_dir()
	var raw_id: String = _existing_mod_raw_id()
	var all_chars: Array = _load_existing_custom_characters(dir)
	all_chars = all_chars.filter(func(c: Dictionary) -> bool: return c.get("id", "") != raw_id)
	_save_json_file(dir + "characters.json", all_chars)

	var mod_loader: Node = get_node_or_null("/root/ModLoader")
	if mod_loader != null:
		mod_loader.reload_mod(CUSTOM_MOD_ID, dir)

	_entries = CharacterRoster.playable()
	_select_character(0)
	_set_action_status("Deleted character.", true)


# ──────────────────────────────────────────────────────────────────────────────────────────────────
# Action helpers
# ──────────────────────────────────────────────────────────────────────────────────────────────────

## Re-pulls the roster and highlights the just-saved character (by id) so it shows as the selection.
func _reselect_after_save(id: StringName) -> void:
	# Make the just-saved look authoritative. PlayerCharacter.get_cosmetics() prefers a per-id cosmetics
	# OVERRIDE over the CharacterDef's cosmetics, so a stale override (written by an earlier Select with a
	# different look) would otherwise shadow what we just saved — both here on reselect AND in the overworld
	# (the character would load full-masc / neutral-face / neutral-proportions regardless of the saved .tres).
	# Syncing the override to the saved working set keeps the two single-sourced. (Persistence bug fix.)
	if CharacterRoster.is_playable(id):
		PlayerCharacter.set_cosmetics(id, _working)
	_entries = CharacterRoster.playable()
	for i: int in range(_entries.size()):
		if _entries[i].get("id", &"") == id:
			_select_character(i)
			return
	# Not found (shouldn't happen): refresh in place.
	_select_character(_index)


## True (with a status message on failure) when the working character has a name to save under.
func _require_name() -> bool:
	if _working_name.strip_edges() == "":
		_set_action_status("Enter a name before saving.", false)
		return false
	return true


## Builds a CharacterDef from the current working state under the given id.
func _build_working_def(id: String) -> CharacterDef:
	var def: CharacterDef = CharacterDef.new()
	def.id = StringName(id)
	def.display_name = _working_name.strip_edges()
	def.description = _working_desc.strip_edges()
	def.base_id = _working_base
	def.season = Constants.Season.MOD
	def.cosmetics = CosmeticsCatalog.normalize(_working)
	def.loadout = _working_loadout.duplicate()
	def.loadout_palettes = _working_loadout_palettes.duplicate()
	return def


## The working character serialised to a characters.json entry under `raw_id`.
func _working_to_json(raw_id: String) -> Dictionary:
	var loadout_json: Dictionary = {}
	for slot: Variant in _working_loadout:
		loadout_json[str(slot)] = str(_working_loadout[slot])
	var palettes_json: Dictionary = {}
	for slot: Variant in _working_loadout_palettes:
		palettes_json[str(slot)] = str(_working_loadout_palettes[slot])
	return {
		"id": raw_id,
		"display_name": _working_name.strip_edges(),
		"description": _working_desc.strip_edges(),
		"base_id": String(_working_base),
		"season": "MOD",
		"cosmetics": CosmeticsCatalog.normalize(_working),
		"loadout": loadout_json,
		"loadout_palettes": palettes_json,
	}


## The raw (un-prefixed) id for a mod save: the existing mod character's id when editing one, else a
## fresh id derived from the name.
func _existing_mod_raw_id() -> String:
	if _working_source == &"mod" and _working_def != null:
		var prefix: String = "mod_%s_" % _working_def.mod_id
		return String(_working_def.id).trim_prefix(prefix)
	return _sanitized_id()


## The id for a core save: the existing core character's id when editing one, else a fresh id.
func _existing_core_id() -> String:
	if _working_source == &"core" and _working_def != null:
		return String(_working_def.id)
	return _sanitized_id()


## A filesystem-safe id derived from the working name (mirrors the Card Editor's generator).
func _sanitized_id() -> String:
	var raw_id: String = _working_name.strip_edges().to_lower().replace(" ", "_")
	var clean: String = ""
	for c: String in raw_id:
		if c.is_valid_identifier() or c == "_":
			clean += c
	return clean if clean != "" else "custom_%d" % Time.get_ticks_msec()


## Loads the custom-content mod's characters.json as an array (empty when absent / malformed).
func _load_existing_custom_characters(dir: String) -> Array:
	var path: String = dir + "characters.json"
	if not FileAccess.file_exists(path):
		return []
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return []
	var text: String = file.get_as_text()
	file.close()
	var json: JSON = JSON.new()
	if json.parse(text) != OK:
		return []
	return json.data if json.data is Array else []


## Writes a mod.json manifest when the pack has none — a pack created from the Mods menu already has
## a correct one, and stamping over it would rename someone's pack on first save. Only
## ModLoader.KNOWN_MANIFEST_KEYS are written: the old manifest carried `description` / `season`,
## which are not in the schema and logged an "Unknown mod.json key" warning on every load.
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
		push_warning("CharacterCreator: cannot write '%s'" % path)
		return
	file.store_string(JSON.stringify(data, "  "))
	file.close()


## Recursively zips `src_dir` into `zip_path` for a shareable mod. Returns false on failure.
func _zip_dir(src_dir: String, zip_path: String) -> bool:
	var packer: ZIPPacker = ZIPPacker.new()
	if packer.open(zip_path) != OK:
		return false
	_zip_add_dir(packer, src_dir, "")
	packer.close()
	return true


## Adds every file under `dir` to the open packer, prefixing entry names with `rel` (recurses).
func _zip_add_dir(packer: ZIPPacker, dir: String, rel: String) -> void:
	var da: DirAccess = DirAccess.open(dir)
	if da == null:
		return
	da.list_dir_begin()
	var name: String = da.get_next()
	while name != "":
		if not name.begins_with("."):
			var full: String = dir + name
			var entry: String = rel + name
			if da.current_is_dir():
				_zip_add_dir(packer, full + "/", entry + "/")
			else:
				var f: FileAccess = FileAccess.open(full, FileAccess.READ)
				if f != null:
					var bytes: PackedByteArray = f.get_buffer(f.get_length())
					f.close()
					packer.start_file(entry)
					packer.write_file(bytes)
					packer.close_file()
		name = da.get_next()
	da.list_dir_end()


## The active ProfileMgr when a profile exists, else null. Reached by node path (its global
## identifier is unreliable due to an autoload cyclic dependency — see ProfileMgr / the Card Editor).
func _profile() -> Node:
	var p: Node = get_node_or_null("/root/ProfileMgr")
	if p != null and p.has_method("has_profile") and p.has_profile():
		return p
	return null


## Shows a transient action-status message (green ok / amber on failure).
func _set_action_status(message: String, ok: bool) -> void:
	if _action_status == null:
		return
	_action_status.text = message
	_action_status.add_theme_color_override("font_color", Color("#66CC66") if ok else Color("#CCAA33"))


func _on_back() -> void:
	_go_back()


func _go_back() -> void:
	OverworldBootParams.creator_starts_overworld = false
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)
