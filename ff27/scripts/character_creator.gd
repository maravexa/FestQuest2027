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

## Manual model-rotation speed (radians/sec) while Q / E are held. The preview no longer
## auto-rotates — it starts facing the character and the player turns it themselves.
const MANUAL_ROTATE_SPEED: float = 1.6

## Continuous preview zoom — no locked stops. The camera looks straight ahead (no tilt) and slides
## between two framings as `_zoom` runs 0 → 1: full body (low, far) → a tight face/neck close-up
## (high, near). The model stands with its feet near y ≈ -0.9 and head near y ≈ +0.9, so the height
## climbs as we zoom in to keep the framing centred. The wheel nudges the target; `_process` eases
## the camera toward it for a smooth zoom.
const ZOOM_FAR: Dictionary = {"y": 0.0, "z": 3.4}     # full body (zoom = 0)
const ZOOM_NEAR: Dictionary = {"y": 0.72, "z": 0.85}  # face close-up (zoom = 1)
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
## axis ("hair_color" / "eye_color" / "skin") → { "value": Label, "picker": ColorPickerButton, "hex": Label }.
var _color_refs: Dictionary = {}
## Guards the colour pickers from echoing a programmatic colour set back as a custom override.
var _syncing: bool = false

# ── Clothing controls ────────────────────────────────────────────────────────────────────────────
## One entry per gear button: { "btn": Button, "slot": int, "id": String, "color": Color }.
## "id" == "" marks the per-slot "None" button.
var _clothing_buttons: Array[Dictionary] = []


func _ready() -> void:
	# Arriving from the menu (mouse already free) or returning here — make sure the cursor is visible.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_entries = CharacterRoster.playable()
	_working_loadout = EquipmentMgr.get_equipped()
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

	split.add_child(_build_left_panel())
	split.add_child(_build_right_panel())

	# Footer: Select / Back
	var footer: HBoxContainer = HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 16)
	root.add_child(footer)

	var select_btn: Button = Button.new()
	select_btn.text = "Select"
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

	# Captions under the preview.
	_desc_label = Label.new()
	_desc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc_label.custom_minimum_size = Vector2(0, 36)
	_desc_label.add_theme_font_size_override("font_size", 15)
	_desc_label.add_theme_color_override("font_color", Color(0.72, 0.76, 0.85))
	col.add_child(_desc_label)

	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 13)
	_status_label.add_theme_color_override("font_color", Color(0.9, 0.6, 0.3))
	col.add_child(_status_label)

	var hint: Label = Label.new()
	hint.text = "Scroll to zoom · drag to look around · Q / E to rotate · PgUp / PgDn for animations"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(0.55, 0.6, 0.7))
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

	_anim_dropdown = OptionButton.new()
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

	col.add_child(_subheading("STYLE"))
	_hair_value = _add_style_cycler(col, "Hair", &"hair")
	_brows_value = _add_style_cycler(col, "Eyebrows", &"brows")

	col.add_child(_subheading("COLORS"))
	_color_refs["hair_color"] = _add_color_axis(col, "Hair", "hair_color")
	_color_refs["eye_color"] = _add_color_axis(col, "Eyes", "eye_color")
	_color_refs["skin"] = _add_color_axis(col, "Skin", "skin")

	var hint: Label = Label.new()
	hint.text = "◀ ▶ steps presets · the swatch opens a colour picker with a hex field."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(0.55, 0.6, 0.7))
	col.add_child(hint)

	return scroll


## Clothing tab: every equipable gear piece grouped by body slot, each a toggle that shows the piece
## worn on the live preview.
func _build_clothing_content() -> Control:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var col: VBoxContainer = VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 8)
	scroll.add_child(col)

	var intro: Label = Label.new()
	intro.text = "Equip a piece to see it worn on your character."
	intro.add_theme_font_size_override("font_size", 14)
	intro.add_theme_color_override("font_color", Color(0.55, 0.6, 0.7))
	col.add_child(intro)

	# Bucket every wearable id by its slot, preserving catalogue order.
	var buckets: Dictionary = {}
	for id: String in EquipmentData.all_ids():
		var slot: int = EquipmentData.slot_for(id)
		if not buckets.has(slot):
			buckets[slot] = []
		buckets[slot].append(id)

	# Body slots in display order (mirrors EquipmentData.Slot).
	var slot_order: Array[int] = [
		EquipmentData.Slot.WEAPON, EquipmentData.Slot.OFFHAND, EquipmentData.Slot.HELMET,
		EquipmentData.Slot.ARMOR, EquipmentData.Slot.AMULET, EquipmentData.Slot.QUIVER,
	]
	for slot: int in slot_order:
		col.add_child(_subheading(str(EquipmentData.SLOT_NAMES.get(slot, ""))))

		var flow: HFlowContainer = HFlowContainer.new()
		flow.add_theme_constant_override("h_separation", 6)
		flow.add_theme_constant_override("v_separation", 6)
		col.add_child(flow)

		# A "None" toggle that clears the slot, then one per piece.
		flow.add_child(_make_gear_button(slot, "", "— None —", Color(0.72, 0.74, 0.8)))
		for id: String in buckets.get(slot, []):
			var item: Dictionary = ItemDatabase.get_item(id)
			var nm: String = str(item.get("name", id))
			var rarity_col: Color = ItemDatabase.get_rarity_color(item.get("rarity", 0))
			flow.add_child(_make_gear_button(slot, id, nm, rarity_col))

	return scroll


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


## Builds one gear toggle for the Clothing tab and registers it for highlight refresh.
func _make_gear_button(slot: int, id: String, label: String, color: Color) -> Button:
	var b: Button = Button.new()
	b.text = label
	b.clip_text = true
	MenuStyle.style_menu_button(b, 15, 132, 38)
	b.pressed.connect(_on_gear_pressed.bind(slot, id))
	_clothing_buttons.append({"btn": b, "slot": slot, "id": id, "color": color})
	return b


# ──────────────────────────────────────────────────────────────────────────────────────────────────
# Character switching + preview
# ──────────────────────────────────────────────────────────────────────────────────────────────────

## Switches the highlighted character: loads its saved cosmetics, rebuilds the preview, and refreshes
## the labels + appearance controls. The worn loadout is character-independent and left untouched.
func _select_character(i: int) -> void:
	if _entries.is_empty():
		return
	var n: int = _entries.size()
	_index = ((i % n) + n) % n
	var entry: Dictionary = _entries[_index]
	_working = PlayerCharacter.get_cosmetics(entry.get("id", &""))
	_rebuild_preview()
	_refresh_character()
	_refresh_cosmetics_ui()
	_refresh_clothing_ui()


## Frees the old preview body and builds the highlighted character, then applies the working cosmetics
## and worn loadout and repopulates the animations dropdown.
func _rebuild_preview() -> void:
	var entry: Dictionary = _entries[_index]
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


## Re-applies the working worn loadout to the (already built) preview model.
func _apply_preview_loadout() -> void:
	if _preview_model != null and is_instance_valid(_preview_model):
		PlayerAvatar.apply_loadout(_preview_model, _working_loadout)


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
	var entry: Dictionary = _entries[_index]
	var id: StringName = entry.get("id", &"")
	_name_label.text = str(entry.get("display_name", ""))
	_index_label.text = "%d / %d" % [_index + 1, _entries.size()]
	_desc_label.text = str(entry.get("description", ""))
	if CharacterRoster.model_exists(id):
		_status_label.text = ""
	else:
		var missing: String = str(entry.get("glb", "")).get_file()
		_status_label.text = "Placeholder body — model file not found (%s)" % missing


## Updates the appearance tab's style values + colour axes to match the working cosmetics.
func _refresh_cosmetics_ui() -> void:
	var hair_idx: int = CosmeticsCatalog.hair_index_of(_working.get("hair", &"none"))
	_hair_value.text = str(CosmeticsCatalog.HAIR[hair_idx]["display_name"])
	var brow_idx: int = CosmeticsCatalog.brow_index_of(_working.get("brows", &"default"))
	_brows_value.text = str(CosmeticsCatalog.BROWS[brow_idx]["display_name"])
	_refresh_color_axis("hair_color")
	_refresh_color_axis("eye_color")
	_refresh_color_axis("skin")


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
	var hex_lbl: Label = refs["hex"]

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
	hex_lbl.text = "#" + eff.to_html(false)


## Updates every gear button's highlight to the current worn loadout (active = the piece in that slot,
## or "None" when the slot is empty).
func _refresh_clothing_ui() -> void:
	for e: Dictionary in _clothing_buttons:
		var slot: int = e["slot"]
		var id: String = e["id"]
		var active: bool = (not _working_loadout.has(slot)) if id == "" else (_working_loadout.get(slot, "") == id)
		_style_gear_button(e["btn"], active, e["color"])


## Styles a gear toggle: a gold-bordered "lit" look when it's the active choice for its slot, else the
## plain menu-button style tinted by the piece's rarity colour.
func _style_gear_button(b: Button, active: bool, base_color: Color) -> void:
	MenuStyle.style_menu_button(b, 15, 132, 38)
	if active:
		var sb: StyleBoxFlat = (b.get_theme_stylebox("normal") as StyleBoxFlat).duplicate() as StyleBoxFlat
		sb.bg_color = Color(0.22, 0.20, 0.10, 0.95)
		sb.border_color = Color(1.0, 0.82, 0.35)
		sb.set_border_width_all(2)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb)
		b.add_theme_stylebox_override("focus", sb)
		b.add_theme_color_override("font_color", Color(1.0, 0.9, 0.6))
	else:
		b.add_theme_color_override("font_color", base_color)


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


## Equips / unequips a gear piece in the working loadout and live-applies it to the preview. The "None"
## button (id == "") clears the slot; equipping a piece replaces whatever shared its slot.
func _on_gear_pressed(slot: int, id: String) -> void:
	if id == "":
		_working_loadout.erase(slot)
	elif _working_loadout.get(slot, "") == id:
		_working_loadout.erase(slot)
	else:
		_working_loadout[slot] = id
	_apply_preview_loadout()
	_refresh_clothing_ui()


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


## The palette array for a colour axis, or [] for an unknown axis.
func _palette_for(axis: String) -> Array[Dictionary]:
	match axis:
		"hair_color":
			return CosmeticsCatalog.HAIR_COLORS
		"eye_color":
			return CosmeticsCatalog.EYE_COLORS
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
	if event is InputEventMouseButton and event.pressed:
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
	var entry: Dictionary = _entries[_index]
	var id: StringName = entry.get("id", &"")
	PlayerCharacter.set_selected_id(id)
	PlayerCharacter.set_cosmetics(id, _working)
	_commit_loadout()
	_go_back()


## Replaces EquipmentMgr's loadout with the working try-on set.
func _commit_loadout() -> void:
	EquipmentMgr.clear()
	for slot: Variant in _working_loadout:
		EquipmentMgr.equip(str(_working_loadout[slot]))


func _on_back() -> void:
	_go_back()


func _go_back() -> void:
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)
