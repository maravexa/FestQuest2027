## Edits a working MakeHuman character with a live wardrobe and animation preview.
class_name CharacterCreator
extends Control

const TEXT_CONTEXT := &"main_title"
const HIERARCHY := preload("res://shared/ui/design/editor_hierarchy.gd")
const OPTION := preload("res://ff27/scripts/creator_option.gd")
const PALETTE := preload("res://ff27/scripts/creator_palette.gd")
const ACCENT := OPTION.ACCENT
const SAFE := preload("res://shared/ui/design/safe_region.gd")
const KEYBOARD := preload("res://shared/ui/keyboard_viewport.gd")
const OVERLAYS := preload("res://shared/ui/overlay_host.gd")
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
const ZOOM_FAR: Dictionary = {"y": -0.11, "z": 2.95}     # full body incl. feet, comfortable margin (zoom = 0)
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

## The highlighted character's wardrobe ({ slot_int: item_id }), resolved by EquipmentMgr and
## committed together with its colourways on Select.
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
var _zoom: float = 0.78
var _zoom_target: float = 0.78
## Head look-at: the draggable target node the head turns toward + its current offset from LOOK_REST.
var _look_target: Node3D = null
var _look_offset: Vector2 = Vector2.ZERO

# ── Left-panel labels / dropdown ─────────────────────────────────────────────────────────────────
var _name_label: Label = null
var _index_label: Label = null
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
var _unavailable_tattoo: Variant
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
var _displayed_tattoo: Texture2D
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
const CREATOR_BASE: StringName = PlayerCharacter.DEFAULT_CREATOR_RIG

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


# ── Action bar ──────────────────────────────────────────────────────────────────────────────────────
var _edit_btn: Button = null
var _save_mod_btn: Button = null
var _save_core_btn: Button = null
var _export_btn: Button = null
var _delete_btn: Button = null
var _action_status: Label = null
var _margin: MarginContainer
var _preview_panel: Control
var _inspector: Control
var _preview_frame: Control
var _section_picker: ThemedDropdown
var _sections: Array[VBoxContainer] = []
var _tab_focus: Dictionary = {}
var _section_focus: Dictionary = {}
var _appearance_active := true
var _active_section := 0
var _compact := false
var _compact_preview := false
var _preview_toggle: Button
var _preview_interact: Button
var _actions_open: Button
var _actions_panel: Control
var _hint: Label
var _input_mode := &"keyboard"
var _last_focus: WeakRef
var _active_color_popup: PopupPanel
var _keyboard_height := 0.0
var _reticle: Label
var _reticle_uv := Vector2(0.5, 0.45)
var _preview_editing := false
var _reticle_stroke := false
var _pad_preview_axes: Dictionary = {}
var _last_nav_from_stick := false
var _stick_repeat := ActionNavigation.new()
var _stick_direction := Vector2i.ZERO
var _rail := VBoxContainer.new()
var _category_buttons: Array[Button] = []
var _feature_pairs: Array[BoxContainer] = []
var _appearance_body := HBoxContainer.new()
var _palette: PALETTE
var _portrait_sections: Array[int] = []
var _portrait_view := true
var _portrait_zoom := 0.78
var _body_zoom := 0.0
var _section_scroll: Dictionary = {}
var _base_label: Label


func _ready() -> void:
	# Arriving from the menu (mouse already free) or returning here — make sure the cursor is visible.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_entries = _makehuman_entries()
	_build_ui()
	_select_character(_initial_index())
	_show_tab(true)
	_bind_text_roles(self)
	_update_hint()
	get_viewport().gui_focus_changed.connect(_remember_focus)
	resized.connect(_layout)
	_layout.call_deferred()
	_focus_or.call_deferred(_tab_appearance_btn, null)


func _process(delta: float) -> void:
	if _preview_model == null or not is_instance_valid(_preview_model):
		return
	_update_zoom(delta)
	_update_look_return(delta)
	_repeat_stick_navigation(delta)
	var keyboard_height: float = KEYBOARD.covered_height(self)
	if not is_equal_approx(_keyboard_height, keyboard_height):
		_keyboard_height = keyboard_height
		_layout()
		_reveal_focus.call_deferred(get_viewport().gui_get_focus_owner())
	if _modal_or_text_active():
		return
	if _preview_editing:
		_move_reticle(delta)
		return
	var turn := float(Input.is_physical_key_pressed(KEY_Q)) - float(Input.is_physical_key_pressed(KEY_E))
	if _input_mode == &"pad" and _preview_has_focus():
		turn -= _preview_axis(JOY_AXIS_RIGHT_X)
		var zoom := _preview_axis(JOY_AXIS_TRIGGER_RIGHT) - _preview_axis(JOY_AXIS_TRIGGER_LEFT)
		_zoom_preview(zoom * delta * 0.8)
	if turn != 0.0:
		_rotate_preview(turn * MANUAL_ROTATE_SPEED * delta)


func _preview_axis(axis: int) -> float:
	var value: float = _pad_preview_axes.get(axis, 0.0)
	return value if absf(value) > 0.25 else 0.0


func _repeat_stick_navigation(delta: float) -> void:
	if not _last_nav_from_stick or _preview_editing or is_instance_valid(_active_color_popup):
		_stick_direction = Vector2i.ZERO
		_stick_repeat.sample(Vector2.ZERO, delta)
		return
	var input := Input.get_vector(&"ui_left", &"ui_right", &"ui_up", &"ui_down", 0.35)
	var next := _stick_repeat.sample(input, delta)
	if input.length() <= 0.35:
		_stick_direction = Vector2i.ZERO
	if next == Vector2i.ZERO:
		return
	# Godot moves focus on the first native motion event. Add only the held repeat.
	if next == _stick_direction:
		var direction := InputEventAction.new()
		match next:
			Vector2i.LEFT: direction.action = &"ui_left"
			Vector2i.RIGHT: direction.action = &"ui_right"
			Vector2i.UP: direction.action = &"ui_up"
			Vector2i.DOWN: direction.action = &"ui_down"
		direction.pressed = true
		get_viewport().push_input(direction, true)
		var release := direction.duplicate() as InputEventAction
		release.pressed = false
		get_viewport().push_input(release, true)
	_stick_direction = next


func _input(event: InputEvent) -> void:
	if event is InputEventJoypadMotion and (event.is_action(&"ui_left") or event.is_action(&"ui_right") or event.is_action(&"ui_up") or event.is_action(&"ui_down")):
		_last_nav_from_stick = true
	elif event is InputEventJoypadButton or event is InputEventKey or event is InputEventMouseButton:
		_last_nav_from_stick = false
	if event is InputEventJoypadMotion and event.axis in [JOY_AXIS_RIGHT_X, JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]:
		_pad_preview_axes[event.axis] = event.axis_value
	if event is InputEventJoypadButton and event.pressed or event is InputEventJoypadMotion and absf(event.axis_value) > 0.55:
		_set_input_mode(&"pad")
	elif event is InputEventScreenTouch or event is InputEventMouseButton and event.device == InputEvent.DEVICE_ID_EMULATION:
		_set_input_mode(&"touch")
	elif event is InputEventMouseButton and event.pressed:
		_set_input_mode(&"mouse")
	elif event is InputEventKey and event.pressed:
		_set_input_mode(&"keyboard")
	if _route_text_entry(event) or _modal_or_text_active():
		return
	if _preview_editing:
		if event is InputEventMouseButton and event.pressed:
			_leave_preview_edit()
		elif _route_reticle_input(event):
			get_viewport().set_input_as_handled()
			return
	if not event.is_pressed() or event.is_echo() or _paint_mode:
		return
	var keyboard_tabs: bool = event is InputEventKey and event.ctrl_pressed and event.keycode == KEY_TAB
	var pad_tabs: bool = event is InputEventJoypadButton and event.button_index in [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER]
	if keyboard_tabs or pad_tabs:
		_show_tab(not _appearance_active, true)
		get_viewport().set_input_as_handled()


func _route_text_entry(event: InputEvent) -> bool:
	if OVERLAYS.blocked(self) or is_instance_valid(_active_color_popup):
		return false
	var field := get_viewport().gui_get_focus_owner() as LineEdit
	if field != _name_input and field != _desc_input or not is_instance_valid(field):
		return false
	if event.is_action_pressed(&"ui_cancel") and field.is_editing():
		field.text = str(field.get_meta(&"pre_edit_text", field.text))
		field.text_changed.emit(field.text)
		field.unedit()
	elif event is InputEventJoypadButton and event.is_action(&"ui_accept"):
		if not event.pressed:
			get_viewport().set_input_as_handled()
			return true
		if field.is_editing():
			field.unedit()
		else:
			field.edit()
	else:
		return false
	get_viewport().set_input_as_handled()
	return true


func _route_reticle_input(event: InputEvent) -> bool:
	if event.is_action_pressed(&"ui_cancel"):
		_leave_preview_edit()
		return true
	if event.is_action(&"ui_accept"):
		if _paint_mode:
			var pressed := event.is_action_pressed(&"ui_accept")
			if pressed != _reticle_stroke:
				_reticle_stroke = pressed
				_handle_paint_input(_reticle_button(pressed))
		return true
	return event.is_action(&"ui_left") or event.is_action(&"ui_right") or event.is_action(&"ui_up") or event.is_action(&"ui_down") or event.is_action(&"ui_focus_next") or event.is_action(&"ui_focus_prev")


func _unhandled_input(event: InputEvent) -> void:
	if _actions_panel.visible and OVERLAYS.is_active(_actions_panel) and event.is_action_pressed(&"ui_cancel"):
		_actions_panel.hide()
		get_viewport().set_input_as_handled()
		return
	if OVERLAYS.blocked(self) or is_instance_valid(_active_color_popup):
		return
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		if _compact and _compact_preview:
			_switch_compact_view()
		elif _paint_mode:
			_paint_toggle.button_pressed = false
			_paint_toggle.grab_focus()
		else:
			_on_back()
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_PAGEUP:
				_cycle_animation(-1)
			KEY_PAGEDOWN:
				_cycle_animation(1)
			_:
				return
		get_viewport().set_input_as_handled()


func _modal_or_text_active() -> bool:
	var field := get_viewport().gui_get_focus_owner() as LineEdit
	return OVERLAYS.blocked(self) or is_instance_valid(_active_color_popup) or field != null and field.is_editing()


func _set_input_mode(mode: StringName) -> void:
	if _input_mode != mode:
		_input_mode = mode
		_update_hint()
	if mode in [&"pad", &"keyboard"] and not _modal_or_text_active() and get_viewport().gui_get_focus_owner() == null:
		var previous: Control = _last_focus.get_ref() if _last_focus != null else null
		_focus_or(previous, _preview_toggle if _compact_preview else _tab_appearance_btn)


func _update_hint() -> void:
	if _hint == null:
		return
	if is_instance_valid(_palette) and _palette.visible:
		match _input_mode:
			&"pad": _hint.text = "D-pad / stick  Move    Confirm  Apply preset    Back  Close"
			&"keyboard": _hint.text = "Arrows  Move    Enter  Apply preset    Esc  Close"
			_: _hint.text = "Choose a preset to apply it."
		return
	if _preview_editing:
		_hint.text = "Move target · Confirm to paint · Back to exit" if _paint_mode else "Move target · Back to exit"
		return
	match _input_mode:
		&"pad":
			_hint.text = "D-pad / stick  Move    LB / RB  Tabs    Confirm  Open    Back  Close"
			if _preview_has_focus():
				_hint.text = "Right stick  Rotate    Triggers  Zoom    Back  Close"
		&"touch":
			_hint.text = "Drag the model to paint" if _paint_mode else "Drag the model to look around"
		&"mouse":
			_hint.text = "Wheel  Zoom    Drag model  Paint" if _paint_mode else "Wheel  Zoom    Drag model  Look"
		_:
			_hint.text = "Tab / arrows  Move    Ctrl+Tab  Tabs    Q / E  Rotate    Esc  Back"


func _focus_or(control: Control, fallback: Control) -> void:
	if is_instance_valid(control) and control.is_visible_in_tree() and control.focus_mode != Control.FOCUS_NONE and not (control is BaseButton and control.disabled):
		control.grab_focus()
	elif is_instance_valid(fallback) and fallback.is_visible_in_tree():
		fallback.grab_focus()


func _remember_focus(control: Control) -> void:
	if not is_ancestor_of(control) or OVERLAYS.blocked(self):
		return
	_last_focus = weakref(control)
	if _appearance_content.is_ancestor_of(control):
		_tab_focus[true] = weakref(control)
		_section_focus[_active_section] = weakref(control)
	elif _clothing_content.is_ancestor_of(control):
		_tab_focus[false] = weakref(control)
	_update_hint()
	_reveal_focus.call_deferred(control)


func _reveal_focus(control: Control) -> void:
	if not is_instance_valid(control) or not control.is_visible_in_tree():
		return
	var parent: Node = control.get_parent()
	while parent != null and parent != self:
		if parent is ScrollContainer:
			parent.ensure_control_visible(control)
			return
		parent = parent.get_parent()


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
	var backdrop := ColorRect.new()
	backdrop.color = Color("#101019")
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)

	_margin = MarginContainer.new()
	_margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 12)
	_margin.add_child(root)
	var header := HBoxContainer.new()
	root.add_child(header)
	var title := Label.new()
	title.text = "Character Creator"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UITextStandard.attach(title, UITextStandard.Role.TITLE, {"context": TEXT_CONTEXT, "base_size": 36, "color": HIERARCHY.heading_color(ACCENT)})
	header.add_child(title)
	_actions_open = _action("Character actions", _open_actions)
	header.add_child(_actions_open)

	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 16)
	root.add_child(split)
	_preview_panel = _build_left_panel()
	_preview_panel.size_flags_stretch_ratio = 1.1
	split.add_child(_preview_panel)
	_inspector = _build_right_panel()
	_inspector.size_flags_stretch_ratio = 0.9
	split.add_child(_inspector)

	_action_status = Label.new()
	_action_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_action_status.hide()
	root.add_child(_action_status)
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	root.add_child(footer)
	_hint = Label.new()
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer.add_child(_hint)
	_preview_toggle = _action("Preview", _switch_compact_view)
	_preview_toggle.hide()
	footer.add_child(_preview_toggle)
	footer.add_child(_action("Back", _on_back))
	var primary := "Start Game" if OverworldBootParams.creator_starts_overworld else "Select"
	footer.add_child(_action(primary, _on_select, Color("#70dfaa")))
	_build_actions()
	_palette = PALETTE.new()
	_palette.inspector = _inspector
	add_child(_palette)
	_palette.visibility_changed.connect(_update_hint)


func _action(label: String, callback: Callable, accent: Color = Color.TRANSPARENT) -> Button:
	var button := MenuActionButton.make(label, callback, {"context": TEXT_CONTEXT, "accent": accent,
		"font_size": 18, "min_height": 56, "compact": true})
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return button


func _build_actions() -> void:
	_actions_panel = Control.new()
	_actions_panel.hide()
	_actions_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_actions_panel)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_actions_panel.hide())
	_actions_panel.add_child(dim)
	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_actions_panel.add_child(center)
	var panel := PanelContainer.new()
	MenuStyle.apply_popup_panel(panel)
	center.add_child(panel)
	var options := VBoxContainer.new()
	options.custom_minimum_size.x = 320
	panel.add_child(options)
	options.add_child(_subheading("Character actions"))
	_add_character_action(options, "New character", _on_new)
	_edit_btn = _add_character_action(options, "Edit saved character", _on_edit)
	_save_mod_btn = _add_character_action(options, "Save to Modpack", _on_save_mod)
	_save_core_btn = _add_character_action(options, "Save to Core", _on_save_core)
	_export_btn = _add_character_action(options, "Export Modpack", _on_export)
	_delete_btn = _add_character_action(options, "Delete character", _on_delete)
	options.add_child(_action("Close", _actions_panel.hide))
	OVERLAYS.own(_actions_panel, true, self)


func _add_character_action(parent: VBoxContainer, label: String, callback: Callable) -> Button:
	var button := _action(label, func() -> void:
		_actions_panel.hide()
		_actions_open.grab_focus()
		callback.call())
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(button)
	return button


func _open_actions() -> void:
	if _preview_editing:
		_leave_preview_edit()
	_actions_open.grab_focus()
	_actions_panel.show()


func _layout() -> void:
	if _margin == null:
		return
	var inset := SAFE.insets(self)
	_margin.add_theme_constant_override("margin_left", 24 + roundi(inset.x))
	_margin.add_theme_constant_override("margin_right", 24 + roundi(inset.z))
	_margin.add_theme_constant_override("margin_top", 16 + roundi(inset.y))
	_margin.add_theme_constant_override("margin_bottom", 16 + roundi(maxf(inset.w, _keyboard_height)))
	_compact = size.x - inset.x - inset.z < 1250 or size.y - inset.y - maxf(inset.w, _keyboard_height) < 790
	if not _compact:
		_compact_preview = false
	var previous := get_viewport().gui_get_focus_owner()
	if _preview_editing and _compact and not _compact_preview:
		_leave_preview_edit()
	_preview_panel.visible = not _compact or _compact_preview
	_inspector.visible = not _compact_preview
	_preview_toggle.visible = _compact
	_preview_toggle.text = "Edit" if _compact_preview else "Preview"
	_layout_categories()
	if previous != null and not previous.is_visible_in_tree():
		_focus_or(_preview_toggle, _tab_appearance_btn)


func _switch_compact_view() -> void:
	if _preview_editing:
		_leave_preview_edit()
	_compact_preview = not _compact_preview
	_layout()
	if _compact_preview:
		_preview_interact.grab_focus()
	else:
		_restore_tab_focus()


func _bind_text_roles(parent: Node) -> void:
	for child: Node in parent.get_children():
		if child is Label and not child.has_node(^"UITextResponder"):
			var role := UITextStandard.Role.CAPTION if child.get_theme_font_size("font_size") < 15 else UITextStandard.Role.BODY
			UITextStandard.attach(child, role, {"context": TEXT_CONTEXT, "keep_color": child.has_theme_color_override("font_color")})
		if child is LineEdit:
			UITextStandard.attach(child, UITextStandard.Role.BODY, {"context": TEXT_CONTEXT})
		if child is Control and child.focus_mode != Control.FOCUS_NONE and not child is TextureButton:
			var ring := StyleBoxFlat.new()
			ring.draw_center = false
			ring.border_color = PanelButtonFocus.RING_COLOR
			ring.set_border_width_all(2)
			ring.set_corner_radius_all(6)
			child.add_theme_stylebox_override("focus", ring)
		_bind_text_roles(child)


func _shell() -> PanelContainer:
	var panel := PanelContainer.new()
	var shell := StyleBoxFlat.new()
	shell.bg_color = Color("#101722")
	shell.set_corner_radius_all(8)
	shell.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", shell)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return panel


## The LEFT half: the framed 3D preview (fills) with the character name + switch arrows above it and
## the animations dropdown below it.
func _build_left_panel() -> Control:
	var panel := _shell()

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
	_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITextStandard.attach(_name_label, UITextStandard.Role.SUBTITLE, {"context": TEXT_CONTEXT})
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
	_preview_frame = frame
	_preview_frame.resized.connect(_apply_zoom)
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(frame)

	# A neutral studio backdrop separates dark hair and clothing from the preview frame.
	var studio := TextureRect.new()
	var gradient := GradientTexture2D.new()
	gradient.gradient = Gradient.new()
	gradient.gradient.colors = PackedColorArray([Color("#465260"), Color("#18212B")])
	gradient.fill = GradientTexture2D.FILL_RADIAL
	gradient.fill_from = Vector2(0.50, 0.40)
	gradient.fill_to = Vector2(1.04, 1.0)
	studio.texture = gradient
	studio.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	studio.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(studio)

	var svc: SubViewportContainer = SubViewportContainer.new()
	svc.stretch = true
	svc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	svc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Keep preview controls and the footer reachable at the largest UI scales.
	svc.custom_minimum_size = Vector2(260, 96)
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
	light.rotation_degrees = Vector3(-30.0, 25.0, 0.0)
	light.light_energy = 1.2
	_preview_viewport.add_child(light)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-12, -40, 0)
	fill.light_energy = 0.55
	_preview_viewport.add_child(fill)

	_preview_camera = Camera3D.new()
	_preview_camera.fov = 45.0
	_preview_camera.current = true
	_preview_viewport.add_child(_preview_camera)
	_apply_zoom()

	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 13)
	_status_label.add_theme_color_override("font_color", Color(0.9, 0.6, 0.3))
	col.add_child(_status_label)

	_status_label.hide()
	var toolbar := HBoxContainer.new()
	toolbar.alignment = BoxContainer.ALIGNMENT_CENTER
	toolbar.add_theme_constant_override("separation", 8)
	col.add_child(toolbar)
	for entry: Dictionary in [
		{"label": "↶", "tip": "Rotate left", "callback": _rotate_preview.bind(0.35)},
		{"label": "↷", "tip": "Rotate right", "callback": _rotate_preview.bind(-0.35)},
		{"label": "−", "tip": "Zoom out", "callback": _zoom_preview.bind(-ZOOM_STEP)},
		{"label": "+", "tip": "Zoom in", "callback": _zoom_preview.bind(ZOOM_STEP)},
	]:
		var button := _action(entry.label, entry.callback)
		button.tooltip_text = entry.tip
		button.accessibility_name = entry.tip
		(button as MenuActionButton).minimum_width = 48
		toolbar.add_child(button)

	_preview_interact = _action("Look", _enter_preview_edit)
	toolbar.add_child(_preview_interact)
	var anim_row := HBoxContainer.new()
	col.add_child(anim_row)
	var anim_label := UITextStandard.make_label(UITextStandard.Role.BODY, "Animation", {"context": TEXT_CONTEXT, "color": HIERARCHY.FIELD_LABEL})
	anim_row.add_child(anim_label)
	_anim_dropdown = ThemedDropdown.make(TEXT_CONTEXT)
	(_anim_dropdown as ThemedDropdown).arrows_open_popup = false
	(_anim_dropdown as ThemedDropdown).prefer_selected_match = true
	_anim_dropdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_anim_dropdown.add_theme_font_size_override("font_size", 16)
	_anim_dropdown.custom_minimum_size = Vector2(200, 36)
	_anim_dropdown.fit_to_longest_item = false
	_anim_dropdown.tooltip_text = "PgUp / PgDn cycles animations"
	_anim_dropdown.item_selected.connect(_on_anim_selected)
	anim_row.add_child(_anim_dropdown)
	_reticle = Label.new()
	_reticle.text = "+"
	_reticle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reticle.hide()
	svc.add_child(_reticle)

	return panel


## The RIGHT half: a two-tab panel (Appearance / Clothing).
func _build_right_panel() -> Control:
	var panel := _shell()

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	panel.add_child(col)

	# Tab bar.
	var tabs: HBoxContainer = HBoxContainer.new()
	tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	tabs.add_theme_constant_override("separation", 10)
	col.add_child(tabs)

	_tab_appearance_btn = _action("Appearance", _show_tab.bind(true))
	_tab_appearance_btn.toggle_mode = true
	_tab_appearance_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_child(_tab_appearance_btn)

	_tab_clothing_btn = _action("Clothing", _show_tab.bind(false))
	_tab_clothing_btn.toggle_mode = true
	_tab_clothing_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_child(_tab_clothing_btn)

	# Expose every appearance category beside its settings. On narrow inspectors
	# the same category model switches to the existing searchable dropdown.
	_section_picker = ThemedDropdown.make(TEXT_CONTEXT)
	_section_picker.arrows_open_popup = false
	_section_picker.prefer_selected_match = true
	_section_picker.item_selected.connect(_show_section)
	col.add_child(_section_picker)
	_appearance_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_appearance_body.add_theme_constant_override("separation", 12)
	col.add_child(_appearance_body)
	_rail.custom_minimum_size.x = 144
	_rail.add_theme_constant_override("separation", 5)
	_rail.add_child(_subheading("Categories"))
	_appearance_body.add_child(_rail)
	_appearance_content = _build_appearance_content()
	_appearance_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_appearance_body.add_child(_appearance_content)
	_appearance_body.resized.connect(_layout_categories)
	_clothing_content = _build_clothing_content()
	_clothing_content.hide()
	_clothing_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_clothing_content)

	return panel


func _layout_categories() -> void:
	var previous := get_viewport().gui_get_focus_owner()
	var was_in_rail := previous != null and _rail.is_ancestor_of(previous)
	var usable_height := size.y - _margin.get_theme_constant("margin_top") - _margin.get_theme_constant("margin_bottom")
	var show_rail := _appearance_body.size.x >= 690 and usable_height >= 600
	_rail.visible = show_rail
	_section_picker.visible = _appearance_active and not show_rail
	if _inspector != null and _inspector.is_visible_in_tree() and _appearance_active:
		if not show_rail and was_in_rail:
			_section_picker.grab_focus()
		elif show_rail and previous == _section_picker:
			_category_buttons[_active_section].grab_focus()
	for pair in _feature_pairs:
		pair.vertical = _appearance_body.size.x - (160 if show_rail else 0) < 470


## The identity strip: the working character's Name + Description fields and a Base body selector
## (which built-in rig — Hero / Heroine — the character is built on). Edits flow into the working
## character and are persisted by Save Mod / Save to Core.
func _build_identity_section() -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)

	# Name.
	var name_row: HBoxContainer = HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 8)
	col.add_child(name_row)
	var name_lbl: Label = Label.new()
	name_lbl.text = "Name"
	name_lbl.custom_minimum_size = Vector2(92, 0)
	name_lbl.add_theme_font_size_override("font_size", 16)
	name_lbl.add_theme_color_override("font_color", HIERARCHY.FIELD_LABEL)
	name_row.add_child(name_lbl)
	_name_input = LineEdit.new()
	_name_input.placeholder_text = "Character name"
	_name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_input.add_theme_font_size_override("font_size", 16)
	_name_input.accessibility_name = "Name"
	_name_input.editing_toggled.connect(func(editing: bool) -> void:
		if editing:
			_name_input.set_meta(&"pre_edit_text", _name_input.text))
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
	desc_lbl.add_theme_color_override("font_color", HIERARCHY.FIELD_LABEL)
	desc_row.add_child(desc_lbl)
	_desc_input = LineEdit.new()
	_desc_input.placeholder_text = "A short description"
	_desc_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_desc_input.add_theme_font_size_override("font_size", 16)
	_desc_input.accessibility_name = "Description"
	_desc_input.editing_toggled.connect(func(editing: bool) -> void:
		if editing:
			_desc_input.set_meta(&"pre_edit_text", _desc_input.text))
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
	base_lbl.add_theme_color_override("font_color", HIERARCHY.FIELD_LABEL)
	base_row.add_child(base_lbl)
	_base_label = Label.new()
	_base_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_base_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	base_row.add_child(_base_label)

	return col


## The active appearance category scrolls independently of its navigation and the model.
func _build_appearance_content() -> Control:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	var col: VBoxContainer = VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 8)
	scroll.add_child(col)

	# Each feature owns its style and color. Skin has only a tone.
	_group(_add_section(col, "Identity"), "Character details").add_child(_build_identity_section())
	var fields := _add_section(col, "Style and color", true)
	var hair_row: Dictionary = _add_appearance_row(fields, "Hair", &"hair", "hair_color")
	_hair_value = hair_row["style"]
	_color_refs["hair_color"] = hair_row["color"]
	var brow_row: Dictionary = _add_appearance_row(fields, "Brows", &"brows", "brow_color")
	_brows_value = brow_row["style"]
	_color_refs["brow_color"] = brow_row["color"]
	var eye_row: Dictionary = _add_appearance_row(fields, "Eyes", &"eye_style", "eye_color")
	_eyes_value = eye_row["style"]
	_color_refs["eye_color"] = eye_row["color"]
	var lip_row: Dictionary = _add_appearance_row(fields, "Lips", &"lip_style", "lip_color")
	_lips_value = lip_row["style"]
	_color_refs["lip_color"] = lip_row["color"]
	_color_refs["skin"] = _add_color_axis(_group(fields, "Skin"), "Tone", "skin", "Skin tone")

	fields = _group(_add_section(col, "Build"), "Body shape")
	# Master gender macro: MorphComposer uses it to set the granular region DEFAULTS (it reshapes the body
	# live), while the per-region sliders below offset on top. It no longer overwrites the region sliders.
	_body_master = _add_body_slider(fields, "Feminine ⟷ Masculine", CosmeticsCatalog.BODY_MASTER_KEY)
	_body_refs[CosmeticsCatalog.BODY_MASTER_KEY] = _body_master
	# Granular per-region offset sliders (shoulders / chest / hips); 0.5 = follow the gender default.
	for axis: Dictionary in CosmeticsCatalog.BODY_AXES:
		_body_refs[str(axis["key"])] = _add_body_slider(fields, str(axis["name"]), str(axis["key"]))
	# Body-composition sliders (weight / muscle); independent of gender.
	fields = _group(_sections.back(), "Composition")
	for axis: Dictionary in CosmeticsCatalog.BODY_COMP_AXES:
		_body_refs[str(axis["key"])] = _add_body_slider(fields, str(axis["name"]), str(axis["key"]))

	var build_hint: Label = Label.new()
	build_hint.text = "Middle = neutral. Master sets the gendered default; per-region sliders fine-tune. Worn clothing follows."
	build_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	build_hint.add_theme_font_size_override("font_size", 13)
	build_hint.add_theme_color_override("font_color", HIERARCHY.HELP)
	fields.add_child(build_hint)

	# Heritage / ethnicity (additive — slide from base toward each heritage; 0 = none).
	fields = _group(_add_section(col, "Heritage"), "Ancestry blend")
	for axis: Dictionary in CosmeticsCatalog.ETHNICITY_AXES:
		_body_refs[str(axis["key"])] = _add_body_slider(fields, str(axis["name"]), str(axis["key"]))

	# Face-sculpt sliders (the baked face.* morphs).
	fields = _group(_add_section(col, "Face", true), "Facial features")
	for axis: Dictionary in CosmeticsCatalog.FACE_AXES:
		_body_refs[str(axis["key"])] = _add_body_slider(fields, str(axis["name"]), str(axis["key"]))

	# Skeletal scale (bones/skeleton, not morphs): overall size, vertical-only height, split arm + leg length.
	fields = _group(_add_section(col, "Proportions"), "Skeletal proportions")
	for axis: Dictionary in CosmeticsCatalog.SKELETAL_AXES:
		_body_refs[str(axis["key"])] = _add_body_slider(fields, str(axis["name"]), str(axis["key"]))

	var prop_hint: Label = Label.new()
	prop_hint.text = "Overall Scale resizes the whole body; Height stretches vertically only (width is the Weight slider above)."
	prop_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prop_hint.add_theme_font_size_override("font_size", 13)
	prop_hint.add_theme_color_override("font_color", HIERARCHY.HELP)
	fields.add_child(prop_hint)

	_build_tattoo_section(_group(_add_section(col, "Tattoo"), "Tattoo brush"))
	_section_picker.select(1)
	_show_section(1)
	return scroll


## One section model backs the category rail and the compact dropdown.
func _add_section(parent: VBoxContainer, title: String, portrait: bool = false) -> VBoxContainer:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 10)
	var index := _sections.size()
	if portrait:
		_portrait_sections.append(index)
	var button := Button.new()
	button.text = title
	button.toggle_mode = true
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size.y = UITouch.button_height(48)
	UITextStandard.attach(button, UITextStandard.Role.HEADER, {"context": TEXT_CONTEXT, "base_size": 18})
	button.pressed.connect(_show_section.bind(index))
	_category_buttons.append(button)
	_rail.add_child(button)
	_section_picker.add_item(title)
	_sections.append(section)
	parent.add_child(section)
	return section


func _show_section(index: int) -> void:
	if index < 0 or index >= _sections.size():
		return
	var scroll := _sections[index].get_parent().get_parent() as ScrollContainer
	_section_scroll[_active_section] = scroll.scroll_vertical
	_active_section = index
	_section_picker.select(index)
	_frame_category()
	if index != _sections.size() - 1 and _paint_mode:
		_paint_toggle.button_pressed = false
	for i: int in range(_sections.size()):
		_sections[i].visible = i == index
		_style_category(_category_buttons[i], i == index)
	scroll.set_deferred("scroll_vertical", _section_scroll.get(index, 0))
	if _section_picker.has_focus():
		var previous: WeakRef = _section_focus.get(index)
		_focus_or(previous.get_ref() if previous != null else null, _section_picker)


## Selection keeps its raised fill and mint rail when the gold focus outline moves.
func _style_category(button: Button, active: bool) -> void:
	button.set_pressed_no_signal(active)
	var normal := HIERARCHY.group_style(ACCENT)
	normal.border_width_left = 5 if active else 0
	normal.bg_color = Color("#294340") if active else Color("#18202D")
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		var box := normal.duplicate() as StyleBoxFlat
		if state.begins_with("hover"):
			box.bg_color = box.bg_color.lightened(0.10)
		button.add_theme_stylebox_override(state, box)
	for state in ["font_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(state, HIERARCHY.VALUE if active else HIERARCHY.FIELD_LABEL)


func _group(parent: VBoxContainer, title: String) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", HIERARCHY.group_style(ACCENT))
	parent.add_child(panel)
	var fields := VBoxContainer.new()
	fields.add_theme_constant_override("separation", 5)
	panel.add_child(fields)
	fields.add_child(_subheading(title))
	return fields


func _build_tattoo_section(col: VBoxContainer) -> void:

	_paint_toggle = Button.new()
	_paint_toggle.toggle_mode = true
	_paint_toggle.text = "Paint Mode: Off"
	MenuStyle.style_menu_button(_paint_toggle, 15, 0, 34)
	_paint_toggle.toggled.connect(_on_paint_mode_toggled)
	col.add_child(_paint_toggle)

	var brush := OPTION.new()
	brush.configure("Brush")
	brush.add_step("◀", "Previous brush", _on_brush_cycle.bind(-1))
	brush.add_step("▶", "Next brush", _on_brush_cycle.bind(1))
	_paint_brush_value = brush.value
	col.add_child(brush)

	# Colour + size.
	var col_row: HBoxContainer = HBoxContainer.new()
	col_row.add_theme_constant_override("separation", 6)
	col.add_child(col_row)
	var clbl: Label = Label.new()
	clbl.text = "Ink"
	clbl.custom_minimum_size = Vector2(70, 0)
	clbl.add_theme_color_override("font_color", HIERARCHY.FIELD_LABEL)
	col_row.add_child(clbl)
	_paint_swatch = ColorPickerButton.new()
	_wire_color_popup(_paint_swatch)
	_paint_swatch.color = Color.BLACK
	_paint_swatch.color_changed.connect(_on_ink_color_changed)
	col_row.add_child(_paint_swatch)
	col_row.add_child(UITextStandard.make_label(UITextStandard.Role.BODY, "Size", {"context": TEXT_CONTEXT, "color": HIERARCHY.FIELD_LABEL}))
	_paint_size = HSlider.new()
	_paint_size.min_value = 0.005
	_paint_size.max_value = 0.08
	_paint_size.step = 0.005
	_paint_size.value = 0.02
	_paint_size.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_paint_size.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col_row.add_child(_paint_size)

	var symmetry := OPTION.new()
	symmetry.configure("Symmetry")
	symmetry.add_step("◀", "Previous symmetry", _on_symmetry_cycle.bind(-1))
	symmetry.add_step("▶", "Next symmetry", _on_symmetry_cycle.bind(1))
	_paint_sym_value = symmetry.value
	col.add_child(symmetry)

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
	tip.add_theme_color_override("font_color", HIERARCHY.HELP)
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
func _reset_painter() -> void:
	if is_instance_valid(_painter):
		_painter.queue_free()
	_painter = null
	_painting_stroke = false
	_reticle_stroke = false


func _saved_cosmetics() -> Dictionary:
	var cosmetics := CosmeticsCatalog.normalize(_working)
	if _tattoo_design != null and not _tattoo_design.is_empty():
		cosmetics["tattoo"] = _tattoo_design.to_json()
	elif _tattoo_design == null and _unavailable_tattoo != null:
		cosmetics["tattoo"] = _unavailable_tattoo
	return cosmetics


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
	_preview_interact.text = "Paint" if on else "Look"
	_update_hint()


func _on_brush_cycle(dir: int) -> void:
	_paint_brush_index = wrapi(_paint_brush_index + dir, 0, _PAINT_BRUSHES.size())
	if _painter != null:
		_painter.brush = _PAINT_BRUSHES[_paint_brush_index]["id"]
	_refresh_tattoo_ui()


func _on_ink_color_changed(_c: Color) -> void:
	if _painter != null:
		_painter.color = _paint_swatch.color


func _on_symmetry_cycle(direction: int) -> void:
	_paint_symmetry = wrapi(_paint_symmetry + direction, 0, 3)  # OFF / AXIS_U / AXIS_V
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
		_displayed_tattoo = null
		HumanoidSkin.clear_tattoo(_preview_model)
		return
	# Low-res base, shown instantly as a stopgap until the crisp bake lands.
	_tattoo_lo_buf = TattooBaker.bake_bytes(_tattoo_design, TATTOO_PREVIEW_RES)
	_display_tattoo(TattooBaker.bytes_to_texture(_tattoo_lo_buf, TATTOO_PREVIEW_RES))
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
		_display_tattoo(TattooBaker.bytes_to_texture(result as PackedByteArray, res))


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
	_display_tattoo(_tattoo_preview_tex)


func _display_tattoo(texture: Texture2D) -> void:
	_displayed_tattoo = texture
	HumanoidSkin.update_tattoo_texture(_preview_model, texture)


## Clothing tab: every equipable gear piece grouped by body slot, each a toggle that shows the piece
## worn on the live preview.
func _build_clothing_content() -> Control:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	var col: VBoxContainer = VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 6)
	scroll.add_child(col)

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
	var group: VBoxContainer
	for slot: int in slot_order:
		match slot:
			EquipmentData.Slot.HELMET: group = _group(col, "Clothing and armor")
			EquipmentData.Slot.WEAPON: group = _group(col, "Weapons")
			EquipmentData.Slot.AMULET: group = _group(col, "Accessories")
		group.add_child(_make_clothing_row(slot))

	var fit: VBoxContainer = preload("res://shared/ui/editor_section.gd").add(col, "Adjust Fit")
	(fit.get_parent().get_child(0) as Button).button_pressed = false
	fit.add_child(_build_fit_panel())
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
	thumb.accessibility_name = str(EquipmentData.SLOT_NAMES.get(slot, "Clothing slot"))
	thumb.custom_minimum_size = Vector2(68, 68)
	thumb.ignore_texture_size = true
	thumb.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	thumb.pressed.connect(_open_clothing_picker.bind(slot))
	frame.add_child(thumb)
	var focus_box := sb.duplicate() as StyleBoxFlat
	focus_box.border_color = PanelButtonFocus.RING_COLOR
	focus_box.set_border_width_all(3)
	thumb.focus_entered.connect(func() -> void: frame.add_theme_stylebox_override("panel", focus_box))
	thumb.focus_exited.connect(func() -> void: frame.add_theme_stylebox_override("panel", sb))
	row.add_child(frame)

	var txt: VBoxContainer = VBoxContainer.new()
	txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	txt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	txt.add_theme_constant_override("separation", 2)
	var slot_lbl: Label = Label.new()
	slot_lbl.text = str(EquipmentData.SLOT_NAMES.get(slot, ""))
	slot_lbl.add_theme_font_size_override("font_size", 12)
	slot_lbl.add_theme_color_override("font_color", HIERARCHY.FIELD_LABEL)
	txt.add_child(slot_lbl)
	var item_lbl: Label = Label.new()
	item_lbl.add_theme_font_size_override("font_size", 16)
	item_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	item_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	txt.add_child(item_lbl)

	var dye := OPTION.new()
	dye.configure("Colorway")
	dye.hide()
	var swatch := ColorRect.new()
	swatch.custom_minimum_size = Vector2(36, 24)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dye.summary.add_child(swatch)
	dye.add_step("◀", "Previous colorway", _on_palette_cycle.bind(slot, -1))
	var opener := dye.add_step("▦  Presets", "Colorway presets", _open_dyes.bind(slot))
	dye.add_step("▶", "Next colorway", _on_palette_cycle.bind(slot, 1))
	txt.add_child(dye)
	row.add_child(txt)

	_clothing_rows[slot] = {"thumb": thumb, "name": item_lbl, "pal_row": dye, "pal_label": dye.value,
		"swatch": swatch, "opener": opener}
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
	var pal_row: Control = refs.get("pal_row")
	var id: String = str(_working_loadout.get(slot, ""))
	thumb.set_meta(&"outfit_requested", id)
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
	if _clothing_content != null and _clothing_content.visible:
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
	var palette := ClothingPaletteRegistry.get_palette(StringName(pid)) if pid != "" else null
	lbl.text = palette.display_name if palette != null else "Default"
	var swatch := _clothing_rows[slot].swatch as ColorRect
	swatch.visible = palette != null
	if palette:
		swatch.color = palette.main


## The colourway options for a dyeable slot: "" (Default) followed by every registered palette id.
func _palette_options() -> Array:
	var out: Array = [""]
	for p: ClothingPalette in ClothingPaletteRegistry.all_palettes():
		out.append(String(p.id))
	return out


func _open_dyes(slot: int) -> void:
	var options := _palette_options()
	var choices: Array[Dictionary] = [{"name": "Default", "color": Color.TRANSPARENT}]
	for index in range(1, options.size()):
		var dye := ClothingPaletteRegistry.get_palette(options[index])
		choices.append({"name": dye.display_name, "color": dye.main})
	var selected := options.find(str(_working_loadout_palettes.get(slot, "")))
	var title := str(EquipmentData.SLOT_NAMES.get(slot, "Garment")) + " colorway"
	_palette.open(title, choices, selected, _clothing_rows[slot].opener,
		func(index: int) -> void: _apply_dye(slot, options[index]))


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
	_apply_dye(slot, str(opts[idx]))


func _apply_dye(slot: int, pid: String) -> void:
	if pid == "":
		_working_loadout_palettes.erase(slot)
	else:
		_working_loadout_palettes[slot] = pid
	_refresh_palette_label(slot)
	_apply_preview_loadout()


## Awaits the renderer and swaps the rendered thumbnail in (guards against the row being freed mid-render).
func _assign_thumbnail(target: TextureButton, id: String) -> void:
	var tex: Texture2D = await _thumb_renderer().render_thumbnail(id, 68)
	if is_instance_valid(target) and target.get_meta(&"outfit_requested", "") == id:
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
	(_clothing_rows[slot].thumb as Control).grab_focus()
	add_child(popup)
	OVERLAYS.own(popup, true, self)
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
		_active_clothing_picker.hide()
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
	hint.add_theme_color_override("font_color", HIERARCHY.HELP)
	box.add_child(hint)

	_fit_target_option = ThemedDropdown.make(TEXT_CONTEXT)
	(_fit_target_option as ThemedDropdown).arrows_open_popup = false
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
	lbl.add_theme_color_override("font_color", HIERARCHY.FIELD_LABEL)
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
	return UITextStandard.make_label(UITextStandard.Role.SECTION, text, {
		"context": TEXT_CONTEXT, "base_size": 18, "color": HIERARCHY.heading_color(ACCENT)})


func _add_style_cycler(parent: Container, axis: StringName, feature: String) -> Label:
	var card := OPTION.new()
	card.configure("Style")
	parent.add_child(card)
	card.add_step("◀", "Previous " + feature + " style", _on_style_cycle.bind(axis, -1))
	card.add_step("▶", "Next " + feature + " style", _on_style_cycle.bind(axis, 1))
	return card.value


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
	name_lbl.add_theme_color_override("font_color", HIERARCHY.FIELD_LABEL)
	row.add_child(name_lbl)

	var slider: HSlider = HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.01
	slider.value = CosmeticsCatalog.BODY_NEUTRAL
	slider.custom_minimum_size = Vector2(150, UITouch.button_height(44))
	slider.accessibility_name = title
	slider.scrollable = false
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value_changed.connect(_on_body_slider.bind(key))
	row.add_child(slider)
	var amount := Label.new()
	amount.custom_minimum_size.x = 46
	var update := func(value: float) -> void: amount.text = "%d%%" % roundi(value * 100.0)
	update.call(slider.value)
	slider.value_changed.connect(update)
	row.add_child(amount)

	return slider


## Color presets and a separate custom swatch share the same value line.
func _add_color_axis(parent: Container, label: String, axis: String, title: String) -> Dictionary:
	var card := OPTION.new()
	card.configure(label)
	parent.add_child(card)
	var picker := ColorPickerButton.new()
	_wire_color_popup(picker)
	picker.custom_minimum_size = Vector2(UITouch.min_target(48), UITouch.button_height(34))
	picker.edit_alpha = false
	picker.accessibility_name = "Custom " + title.to_lower()
	picker.color_changed.connect(_on_color_picked.bind(axis))
	card.summary.add_child(picker)
	card.track_focus(picker)
	card.add_step("◀", "Previous " + title.to_lower(), _on_color_cycle.bind(axis, -1))
	var opener := card.add_step("▦  Presets", title + " presets", _open_palette.bind(axis))
	card.add_step("▶", "Next " + title.to_lower(), _on_color_cycle.bind(axis, 1))
	return {"value": card.value, "picker": picker, "opener": opener, "title": title}


func _open_palette(axis: String) -> void:
	var refs := _color_refs[axis] as Dictionary
	var selected := int(_working.get(axis, 0)) if str(_working.get(axis + "_hex", "")).is_empty() else -1
	_palette.open(refs.title, _palette_for(axis), selected, refs.opener, _select_preset.bind(axis),
		_preset_order(axis), axis == "hair_color")


func _add_appearance_row(parent: VBoxContainer, title: String, style_axis: StringName, color_axis: String) -> Dictionary:
	var fields := _group(parent, title)
	var pair := BoxContainer.new()
	pair.add_theme_constant_override("separation", 8)
	fields.add_child(pair)
	_feature_pairs.append(pair)
	var style := _add_style_cycler(pair, style_axis, title.to_lower())
	var color := _add_color_axis(pair, "Color", color_axis, title + " color")
	return {"style": style, "color": color}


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
## the labels + appearance controls, including the selected character’s wardrobe.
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
	var stored_tattoo: Variant = _working.get("tattoo")
	_tattoo_design = TattooDesign.from_json(stored_tattoo)
	_unavailable_tattoo = stored_tattoo if _tattoo_design == null else null
	_working.erase("tattoo")
	_reset_painter()
	_working_name = str(entry.get("display_name", ""))
	_working_desc = str(entry.get("description", ""))
	_working_source = StringName(str(entry.get("source", "builtin")))
	var wardrobe := EquipmentMgr.starter_wardrobe_for(id)
	_working_loadout = wardrobe.equipped
	_working_loadout_palettes = wardrobe.palettes
	_working_def = CharacterRegistry.get_def(id)  # null for a built-in
	if _working_def != null:
		_working_base = _working_def.base_id
	else:
		# A built-in entry is itself a base rig — a FRESH template. Start it on a random preset skin tone
		# (clearing any custom hex) so a new character isn't always the same default colour. A saved custom
		# character keeps its chosen skin (it has a def, so this branch is skipped).
		_working_base = id
		if PlayerCharacter.has_cosmetics_override(id):
			return
		_working["skin"] = randi() % CosmeticsCatalog.SKIN_TONES.size()
		var natural_hair := _preset_order("hair_color")
		var first_dye := 0
		while first_dye < natural_hair.size() and not CosmeticsCatalog.HAIR_COLORS[natural_hair[first_dye]].get("dyed", false):
			first_dye += 1
		_working["hair_color"] = natural_hair[randi_range(0, first_dye - 1)]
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
	_reset_painter()
	_displayed_tattoo = null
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
	_apply_zoom()


## Re-applies the working cosmetics to the (already built) preview model — no rebuild, so cosmetic
## tweaks update instantly.
func _apply_preview_cosmetics() -> void:
	if _preview_model != null and is_instance_valid(_preview_model):
		if _displayed_tattoo != null:
			HumanoidSkin.clear_tattoo(_preview_model)
		PlayerAvatar.apply_cosmetics(_preview_model, _working)
		if _displayed_tattoo != null:
			HumanoidSkin.apply_tattoo(_preview_model, _displayed_tattoo)


## Re-applies ONLY the colour tints to the preview (no hair/brow re-attach) — used for live colour
## edits, which fire rapidly while a colour picker is dragged.
func _apply_preview_tint() -> void:
	if _preview_model != null and is_instance_valid(_preview_model):
		if _displayed_tattoo != null:
			HumanoidSkin.clear_tattoo(_preview_model)
		PlayerAvatar.retint_cosmetics(_preview_model, _working)
		if _displayed_tattoo != null:
			HumanoidSkin.apply_tattoo(_preview_model, _displayed_tattoo)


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
		_status_label.hide()
	else:
		var missing: String = str(CharacterRoster.get_builtin(_working_base).get("glb", "")).get_file()
		_status_label.show()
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


## Updates the color name, swatch and its exact-hex tooltip. The swatch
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
	picker.tooltip_text = "Custom color · #" + eff.to_html(false)


## Re-syncs every Clothing-tab slot row to the working loadout (worn item name + thumbnail, or None).
func _refresh_clothing_ui() -> void:
	for slot: Variant in _clothing_rows:
		_refresh_clothing_row(int(slot))
	_refresh_fit_targets()  # keep the Adjust Fit picker in sync with the (re)loaded worn gear.


# ──────────────────────────────────────────────────────────────────────────────────────────────────
# Input handlers
# ──────────────────────────────────────────────────────────────────────────────────────────────────

## Switches the right panel between the Appearance and Clothing tabs.
func _show_tab(appearance: bool, restore_focus: bool = false) -> void:
	if not appearance and _paint_mode:
		_paint_toggle.button_pressed = false
	_appearance_active = appearance
	_frame_category()
	_appearance_body.visible = appearance
	_clothing_content.visible = not appearance
	_layout_categories()
	_tab_appearance_btn.set_pressed_no_signal(appearance)
	_tab_clothing_btn.set_pressed_no_signal(not appearance)
	_style_category(_tab_appearance_btn, appearance)
	_style_category(_tab_clothing_btn, not appearance)
	if not appearance:
		_refresh_clothing_ui()
	if restore_focus:
		if _compact_preview:
			_compact_preview = false
			_layout()
		_restore_tab_focus()


func _restore_tab_focus() -> void:
	var previous: WeakRef = _tab_focus.get(_appearance_active)
	_focus_or(previous.get_ref() if previous != null else null,
		_tab_appearance_btn if _appearance_active else _tab_clothing_btn)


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
	var order := _preset_order(axis)
	var current := order.find(int(_working.get(axis, 0)))
	_select_preset(order[wrapi(current + dir, 0, order.size())], axis)


func _select_preset(index: int, axis: String) -> void:
	_working[axis] = index
	_working[axis + "_hex"] = ""
	_refresh_color_axis(axis)
	_apply_preview_tint()


## Stores a freely-picked colour as a custom hex override for `axis` (ignored while syncing the swatch
## programmatically) and live-applies it.
func _on_color_picked(color: Color, axis: String) -> void:
	if _syncing:
		return
	var hex := "#" + color.to_html(false)
	var current := str(_working.get(axis + "_hex", ""))
	if current.is_empty():
		var preset: Color = _palette_for(axis)[int(_working.get(axis, 0))].color
		current = "#" + preset.to_html(false)
	# The native picker can echo the current RGB on dismissal. Preserve preset identity.
	if hex.nocasecmp_to(current) == 0:
		return
	_working[axis + "_hex"] = hex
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
	_apply_zoom()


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


## Display order is separate from stored indices. Arrows and the swatch picker use the same order.
func _preset_order(axis: String) -> Array[int]:
	var entries := _palette_for(axis)
	var order: Array[int] = []
	for index in entries.size():
		order.append(index)
	if axis == "hair_color":
		order.sort_custom(func(a: int, b: int) -> bool:
			var a_dyed: bool = entries[a].get("dyed", false)
			var b_dyed: bool = entries[b].get("dyed", false)
			return a < b if a_dyed == b_dyed else not a_dyed)
	elif axis == "skin":
		order.sort_custom(func(a: int, b: int) -> bool:
			return b != 0 and (a == 0 or entries[a].color.get_luminance() > entries[b].color.get_luminance()))
	return order


## The palette array for a colour axis, or [] for an unknown axis.
func _palette_for(axis: String) -> Array[Dictionary]:
	match axis:
		"hair_color":
			return CosmeticsCatalog.HAIR_COLORS
		"brow_color":
			return CosmeticsCatalog.HAIR_COLORS.slice(0, CosmeticsCatalog.BROW_PALETTE_SIZE)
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
		if event.button_index == MOUSE_BUTTON_LEFT:
			_preview_interact.grab_focus()
		elif event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_zoom_preview(ZOOM_STEP if event.button_index == MOUSE_BUTTON_WHEEL_UP else -ZOOM_STEP)
			_preview_frame.accept_event()
	elif event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		# Drag the head to look around: right/up drag moves the gaze right/up so the head follows the
		# cursor. Clamped to ±LOOK_MAX; eased back to centre in _process once the button is released.
		_look_offset.x = clampf(_look_offset.x + event.relative.x * LOOK_SENS, -LOOK_MAX, LOOK_MAX)
		_look_offset.y = clampf(_look_offset.y - event.relative.y * LOOK_SENS, -LOOK_MAX, LOOK_MAX)
		_apply_look()


func _wire_color_popup(button: ColorPickerButton) -> void:
	button.custom_minimum_size = Vector2(UITouch.min_target(56), UITouch.button_height(48))
	button.pressed.connect(func() -> void: _active_color_popup = button.get_popup())
	button.popup_closed.connect(func() -> void:
		_active_color_popup = null
		_focus_or(button, _tab_appearance_btn))


func _rotate_preview(amount: float) -> void:
	if _preview_model != null:
		_preview_model.rotation.y += amount


## Keep the player's zoom separately for face work and whole-body changes.
func _frame_category() -> void:
	var portrait := _appearance_active and _active_section in _portrait_sections
	if portrait == _portrait_view:
		return
	if _portrait_view:
		_portrait_zoom = _zoom_target
	else:
		_body_zoom = _zoom_target
	_portrait_view = portrait
	_zoom_target = _portrait_zoom if portrait else _body_zoom


func _zoom_preview(amount: float) -> void:
	_zoom_target = clampf(_zoom_target + amount, 0.0, 1.0)


func _preview_has_focus() -> bool:
	var control := get_viewport().gui_get_focus_owner()
	return control != null and _preview_panel.is_ancestor_of(control)


func _enter_preview_edit() -> void:
	_preview_editing = true
	_preview_interact.grab_focus()
	_reticle.show()
	_place_reticle()
	_update_hint()


func _leave_preview_edit() -> void:
	if _reticle_stroke:
		_reticle_stroke = false
		_handle_paint_input(_reticle_button(false))
	_preview_editing = false
	_reticle.hide()
	_update_hint()
	_focus_or(_preview_interact, _tab_appearance_btn)


func _move_reticle(delta: float) -> void:
	var direction := Input.get_vector(&"ui_left", &"ui_right", &"ui_up", &"ui_down")
	_reticle_uv = (_reticle_uv + direction * delta * 0.6).clamp(Vector2(0.02, 0.02), Vector2(0.98, 0.98))
	_place_reticle()
	if _reticle_stroke and _painting_stroke and direction != Vector2.ZERO:
		_painter.extend_stroke(_reticle_uv * Vector2(_preview_viewport.size))
		_preview_tattoo_live()
	elif not _paint_mode:
		_look_offset = Vector2(_reticle_uv.x - 0.5, 0.5 - _reticle_uv.y) * 2.0
		_apply_look()


func _place_reticle() -> void:
	var container := _reticle.get_parent() as Control
	_reticle.position = _reticle_uv * container.size - _reticle.size * 0.5


func _reticle_button(pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.position = _reticle_uv * Vector2(_preview_viewport.size)
	return event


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
	var size_axis := float(_working.get("body_scale", 0.5))
	var height_axis := float(_working.get("body_height", 0.5))
	var leg_axis := float(_working.get("body_leg", 0.5))
	var head_axis := float(_working.get("head_size", 0.5))
	var range_scale := HumanoidBodyShape.SKELETAL_NORM_RANGE * 2.0
	var body_height := (1.0 + (size_axis - 0.5) * range_scale) * (1.0 + (height_axis - 0.5) * range_scale)
	body_height *= 1.0 + (leg_axis - 0.5) * range_scale * 0.5
	var head_scale := lerpf(1.0, HumanoidBodyShape.HEAD_MAX_SCALE, maxf(0.0, head_axis * 2.0 - 1.0))
	var low_center: float = ZOOM_FAR.y + (body_height - 1.0) * 0.9
	var high_center: float = ZOOM_NEAR.y + (body_height - 1.0) * 1.55
	var distance: float = lerpf(ZOOM_FAR.z * body_height + (head_scale - 1.0) * 0.25,
		ZOOM_NEAR.z * head_scale, _zoom)
	var aspect := _preview_frame.size.x / maxf(1.0, _preview_frame.size.y)
	if aspect > 0.0:
		distance *= maxf(1.0, 0.72 / aspect)
	_preview_camera.position = Vector3(0.0, lerpf(low_center, high_center, _zoom), distance)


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
	PlayerCharacter.set_cosmetics(id, _saved_cosmetics())
	EquipmentMgr.commit_creator_wardrobe(id, _working_loadout, _working_loadout_palettes)
	if OverworldBootParams.creator_starts_overworld:
		MainMenu.creator_return_focus = ""
		OverworldBootParams.creator_starts_overworld = false
		OverworldBootParams.initial_map_id = FestQuestMapLayer.START_MAP
		LoadingScreen.boot_overworld(get_tree(),"res://ff27/scenes/overworld.tscn")
		return
	_go_back()


# ──────────────────────────────────────────────────────────────────────────────────────────────────
# Identity editing
# ──────────────────────────────────────────────────────────────────────────────────────────────────

## Syncs the identity controls (Name / Description / Base body) to the working character.
func _refresh_identity_ui() -> void:
	if _name_input != null:
		_name_input.text = _working_name
	if _desc_input != null:
		_desc_input.text = _working_desc
	if _base_label != null:
		_base_label.text = str(CharacterRoster.get_builtin(_working_base).get("display_name", _working_base))



## Enables / disables the action buttons for the highlighted character's tier. Delete is mod-only
## (core / built-in characters can't be removed in-editor); Save Mod / Export need an active profile.
func _refresh_action_states() -> void:
	if _delete_btn != null:
		_delete_btn.disabled = _working_source != &"mod" or _working_def == null or _writable_pack_dir(_working_def.mod_id).is_empty()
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
	_tattoo_design = null
	_unavailable_tattoo = null
	var wardrobe := EquipmentMgr.starter_wardrobe_for(_working_base, false)
	_working_loadout = wardrobe.equipped
	_working_loadout_palettes = wardrobe.palettes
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
	_entries = _makehuman_entries()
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
	menu.popup_hide.connect(func() -> void:
		menu.queue_free()
		_focus_or.call_deferred(_actions_open, _tab_appearance_btn))
	menu.popup_centered_clamped(Vector2i(460, 1), 0.8)
	menu.set_focused_item(0)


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
		picker.hide()
		picker.queue_free()
		_save_mod_character_to(mod_id, dir))
	picker.canceled.connect(func() -> void:
		picker.hide()
		picker.queue_free())
	add_child(picker)
	OVERLAYS.own(picker, true, self)
	picker.popup()


## Writes the working character into `dir` (a modpack directory) and hot-reloads that pack.
func _save_mod_character_to(mod_id: String, dir: String) -> void:
	var path := dir.path_join("characters.json")
	var chars: Variant = _read_character_list(path)
	if chars == null:
		_set_action_status("Could not read characters in %s. The file was preserved." % mod_id, false)
		return

	var same_pack := _working_source == &"mod" and _working_def != null and _working_def.mod_id == mod_id
	var raw_id := _existing_mod_raw_id() if same_pack else _unused_mod_id(chars)
	var entry: Dictionary = _working_to_json(raw_id)
	var previous := _character_index(chars, raw_id)
	if previous >= 0:
		# Known fields belong to the editor. Keep fields owned by other tools.
		chars[previous].merge(entry, true)
	else:
		chars.append(entry)
	var error := _ensure_custom_manifest(dir, mod_id)
	if error == OK:
		error = _write_json(path, chars)
	if error != OK:
		_set_action_status("Could not save to %s · %s" % [mod_id, error_string(error)], false)
		return
	ModLoader.reload_mod(mod_id, dir.trim_suffix("/") + "/")
	_reselect_after_save(StringName("mod_%s_%s" % [mod_id, raw_id]))
	_set_action_status("Saved %s to %s." % [_working_name.strip_edges(), mod_id], true)


## Saves the working character into the game core as a CharacterDef .tres (add-only). Overwrites in
## place when editing an existing core character, else writes a fresh id.
func _on_save_core() -> void:
	if not _require_name():
		return
	var id: String = _existing_core_id()
	var path := _working_def.tres_path if _working_source == &"core" and _working_def != null else CORE_DIR.path_join(id + ".tres")
	if _working_source != &"core":
		var stem := id
		var suffix := 2
		while FileAccess.file_exists(path):
			id = "%s_%d" % [stem, suffix]
			path = CORE_DIR.path_join(id + ".tres")
			suffix += 1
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
	var mod_id := _working_def.mod_id if _working_source == &"mod" and _working_def != null else CUSTOM_MOD_ID
	var dir := _writable_pack_dir(mod_id)
	if dir.is_empty() or not FileAccess.file_exists(dir.path_join("characters.json")):
		_set_action_status("No writable character pack to export.", false)
		return
	var error := DirAccess.make_dir_recursive_absolute(EXPORT_DIR)
	var zip_path := EXPORT_DIR.path_join("%s_%d_%d.zip" % [mod_id.validate_filename(), int(Time.get_unix_time_from_system()), Time.get_ticks_msec()])
	if error == OK and _zip_dir(dir.trim_suffix("/") + "/", zip_path):
		_set_action_status("Exported %s to %s." % [mod_id, zip_path], true)
	else:
		_set_action_status("Could not export %s." % mod_id, false)


func _on_delete() -> void:
	if _working_source != &"mod" or _working_def == null:
		return
	var mod_id := _working_def.mod_id
	var dir := _writable_pack_dir(mod_id)
	if dir.is_empty():
		_set_action_status("This character's pack is read-only.", false)
		return
	var raw_id := _existing_mod_raw_id()
	var dialog := StyledConfirmDialog.new()
	dialog.setup("Delete character", "Delete %s from %s?" % [_working_def.display_name, mod_id], "Delete")
	dialog.confirmed.connect(func() -> void:
		dialog.queue_free()
		_delete_from_pack(mod_id, dir, raw_id))
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup()


func _delete_from_pack(mod_id: String, dir: String, raw_id: String) -> void:
	var path := dir.path_join("characters.json")
	var chars: Variant = _read_character_list(path)
	var index := _character_index(chars, raw_id) if chars != null else -1
	if index < 0:
		_set_action_status("Could not find that character in %s." % mod_id, false)
		return
	chars.remove_at(index)
	var error := _write_json(path, chars)
	if error != OK:
		_set_action_status("Could not update %s · %s" % [mod_id, error_string(error)], false)
		return
	ModLoader.reload_mod(mod_id, dir.trim_suffix("/") + "/")
	_entries = _makehuman_entries()
	_select_character(0)
	_set_action_status("Deleted character from %s." % mod_id, true)


func _writable_pack_dir(mod_id: String) -> String:
	if mod_id == CUSTOM_MOD_ID:
		var profile := _profile()
		return profile.get_custom_cards_dir() if profile != null else ""
	for pack: Dictionary in ModLoader.get_writable_modpacks():
		var path: String = pack.path
		if pack.mod_id == mod_id and path.begins_with("user://"):
			return path
	return ""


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
		PlayerCharacter.set_cosmetics(id, _saved_cosmetics())
	_entries = _makehuman_entries()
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
		if not _appearance_active:
			_show_tab(true)
		_section_picker.select(0)
		_show_section(0)
		if _compact_preview:
			_compact_preview = false
			_layout()
		_name_input.grab_focus()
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
	def.cosmetics = _saved_cosmetics()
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
		"cosmetics": _saved_cosmetics(),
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


## A malformed existing file is an error. A genuinely absent list starts empty.
func _read_character_list(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return []
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	return parsed if parsed is Array else null


func _character_index(chars: Array, raw_id: String) -> int:
	for i in range(chars.size()):
		if chars[i] is Dictionary and str(chars[i].get("id", "")) == raw_id:
			return i
	return -1


func _unused_mod_id(chars: Array) -> String:
	var stem := _sanitized_id()
	var id := stem
	var suffix := 2
	while _character_index(chars, id) >= 0:
		id = "%s_%d" % [stem, suffix]
		suffix += 1
	return id


func _ensure_custom_manifest(dir: String, mod_id: String) -> Error:
	var path := dir.path_join("mod.json")
	if FileAccess.file_exists(path):
		return OK
	return _write_json(path, {"mod_id": mod_id, "name": "My Custom Content" if mod_id == CUSTOM_MOD_ID else mod_id,
		"author": "Player", "version": "1.0.0", "games": []})


func _write_json(path: String, data: Variant) -> Error:
	var error := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if error != OK:
		return error
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(data, "  "))
	file.flush()
	error = file.get_error()
	file.close()
	return DirAccess.rename_absolute(temporary, path) if error == OK else error


## Recursively zips `src_dir` into `zip_path` for a shareable mod. Returns false on failure.
func _zip_dir(src_dir: String, zip_path: String) -> bool:
	var packer := ZIPPacker.new()
	if packer.open(zip_path) != OK:
		return false
	var error := _zip_add_dir(packer, src_dir, "")
	var close_error := packer.close()
	if error == OK and close_error == OK:
		return true
	DirAccess.remove_absolute(zip_path)
	return false


func _zip_add_dir(packer: ZIPPacker, dir: String, relative: String) -> Error:
	var handle := DirAccess.open(dir)
	if handle == null:
		return DirAccess.get_open_error()
	for name: String in handle.get_directories():
		if not name.begins_with("."):
			var error := _zip_add_dir(packer, dir.path_join(name), relative.path_join(name))
			if error != OK:
				return error
	for name: String in handle.get_files():
		if name.begins_with(".") or name.ends_with(".tmp"):
			continue
		var file := FileAccess.open(dir.path_join(name), FileAccess.READ)
		if file == null:
			return FileAccess.get_open_error()
		var bytes := file.get_buffer(file.get_length())
		var error := packer.start_file(relative.path_join(name))
		if error != OK:
			return error
		error = packer.write_file(bytes)
		var close_error := packer.close_file()
		if error != OK or close_error != OK:
			return error if error != OK else close_error
	return OK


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
	_action_status.show()
	_action_status.add_theme_color_override("font_color", Color("#66CC66") if ok else Color("#CCAA33"))


func _on_back() -> void:
	_go_back()


func _go_back() -> void:
	OverworldBootParams.creator_starts_overworld = false
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)
