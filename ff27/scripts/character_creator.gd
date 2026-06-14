## CharacterCreator — the "create your character" screen reached from the main menu. Offers the two
## playable Universal Base characters (The Hero / The Heroine) on a static 3D preview (starts facing
## the character; rotate manually with Q / E, and toggle the framing Full Body → Portrait → Face) and
## lets the player fully customise their look — hairstyle, eyebrow style, and hair / eye / skin colour
## — with a live preview. The chosen character and its cosmetics are saved to PlayerCharacter and become the
## body (and look) the player walks around as in every overworld scene. The other roster characters
## are NPC-only bodies and are not offered here. Built in code (like MainMenu) for styling consistency.
class_name CharacterCreator
extends Control

const MAIN_MENU_SCENE: String = "res://ff27/scenes/main_menu.tscn"

## Manual model-rotation speed (radians/sec) while Q / E are held. The preview no longer
## auto-rotates — it starts facing the character and the player turns it themselves.
const MANUAL_ROTATE_SPEED: float = 1.6

## The three preview framings the zoom button cycles. Each entry parks the camera at a height `y`
## (looking straight ahead, so that height is screen-centred) and a distance `z` from the model:
## the whole body, a chest-up portrait, and a tight face/neck close-up. The model stands with its
## feet near y ≈ -0.9 and head near y ≈ +0.9.
const ZOOM_VIEWS: Array[Dictionary] = [
	{"label": "Full Body", "y": 0.0,  "z": 3.4},
	{"label": "Portrait",  "y": 0.45, "z": 1.5},
	{"label": "Face",      "y": 0.72, "z": 0.85},
]

## The currently highlighted roster index (not committed until "Select").
var _index: int = 0
var _entries: Array[Dictionary] = []

## The in-progress cosmetics for the highlighted character (loaded from PlayerCharacter when the
## character changes; committed on Select).
var _working: Dictionary = {}

var _preview_viewport: SubViewport = null
var _preview_camera: Camera3D = null
var _preview_model: Node3D = null
var _zoom_index: int = 0
var _zoom_label: Label = null
var _name_label: Label = null
var _index_label: Label = null
var _desc_label: Label = null
var _status_label: Label = null
var _char_buttons: Array[Button] = []

# Cosmetic option controls (value text + colour swatch where applicable).
var _cosmetics_panel: Control = null
var _hair_value: Label = null
var _brows_value: Label = null
var _haircol_value: Label = null
var _haircol_swatch: ColorRect = null
var _eyecol_value: Label = null
var _eyecol_swatch: ColorRect = null
var _skin_value: Label = null
var _skin_swatch: ColorRect = null


func _ready() -> void:
	# Arriving from the menu (mouse already free) or returning here — make sure the cursor is visible.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_entries = CharacterRoster.playable()
	_build_ui()
	_select_character(_initial_index())


func _process(delta: float) -> void:
	# No auto-turntable — the player rotates the model manually with Q / E (physical-key positions,
	# so the binding is keyboard-layout independent). The view starts facing the character.
	if _preview_model == null or not is_instance_valid(_preview_model):
		return
	var turn: float = 0.0
	if Input.is_physical_key_pressed(KEY_Q):
		turn += 1.0
	if Input.is_physical_key_pressed(KEY_E):
		turn -= 1.0
	if turn != 0.0:
		_preview_model.rotation.y += turn * MANUAL_ROTATE_SPEED * delta


## The index of the currently-saved character within the playable list (0 when not found).
func _initial_index() -> int:
	var sel: StringName = PlayerCharacter.get_selected_id()
	for i: int in range(_entries.size()):
		if _entries[i].get("id", &"") == sel:
			return i
	return 0


func _build_ui() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.color = Color(0.06, 0.06, 0.09)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)

	var root: VBoxContainer = VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 14)
	root.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(root)

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "CREATE YOUR CHARACTER", 56)
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	root.add_child(title)

	# Middle row:  ◀   [ 3D preview + labels ]   ▶   [ appearance panel ]
	var mid: HBoxContainer = HBoxContainer.new()
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_theme_constant_override("separation", 24)
	root.add_child(mid)

	var prev_btn: Button = Button.new()
	prev_btn.text = "◀"
	MenuStyle.style_menu_button(prev_btn, 36, 70, 70)
	prev_btn.pressed.connect(_on_prev)
	mid.add_child(prev_btn)

	var preview_col: VBoxContainer = VBoxContainer.new()
	preview_col.alignment = BoxContainer.ALIGNMENT_CENTER
	preview_col.add_theme_constant_override("separation", 6)
	mid.add_child(preview_col)

	var frame: PanelContainer = PanelContainer.new()
	MenuStyle.apply_popup_panel(frame)
	preview_col.add_child(frame)

	var svc: SubViewportContainer = SubViewportContainer.new()
	svc.stretch = true
	svc.custom_minimum_size = Vector2(320, 420)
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

	_name_label = Label.new()
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.add_theme_font_size_override("font_size", 28)
	_name_label.add_theme_color_override("font_color", Color.WHITE)
	preview_col.add_child(_name_label)

	_index_label = Label.new()
	_index_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_index_label.add_theme_font_size_override("font_size", 15)
	_index_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.7))
	preview_col.add_child(_index_label)

	_desc_label = Label.new()
	_desc_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_desc_label.custom_minimum_size = Vector2(360, 44)
	_desc_label.add_theme_font_size_override("font_size", 16)
	_desc_label.add_theme_color_override("font_color", Color(0.72, 0.76, 0.85))
	preview_col.add_child(_desc_label)

	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 14)
	_status_label.add_theme_color_override("font_color", Color(0.9, 0.6, 0.3))
	preview_col.add_child(_status_label)

	# Current framing caption (Full Body → Portrait → Face). Cycled by scrolling over the preview.
	_zoom_label = Label.new()
	_zoom_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zoom_label.add_theme_font_size_override("font_size", 16)
	_zoom_label.add_theme_color_override("font_color", Color(0.8, 0.84, 0.92))
	preview_col.add_child(_zoom_label)
	_refresh_zoom_label()

	var rotate_hint: Label = Label.new()
	rotate_hint.text = "Scroll to zoom · Q / E to rotate"
	rotate_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rotate_hint.add_theme_font_size_override("font_size", 13)
	rotate_hint.add_theme_color_override("font_color", Color(0.55, 0.6, 0.7))
	preview_col.add_child(rotate_hint)

	var next_btn: Button = Button.new()
	next_btn.text = "▶"
	MenuStyle.style_menu_button(next_btn, 36, 70, 70)
	next_btn.pressed.connect(_on_next)
	mid.add_child(next_btn)

	mid.add_child(_build_cosmetics_panel())

	# Direct-pick row: one button per playable character (The Hero / The Heroine).
	var pick_row: HBoxContainer = HBoxContainer.new()
	pick_row.alignment = BoxContainer.ALIGNMENT_CENTER
	pick_row.add_theme_constant_override("separation", 10)
	root.add_child(pick_row)
	for i: int in range(_entries.size()):
		var b: Button = Button.new()
		b.text = str(_entries[i].get("display_name", ""))
		MenuStyle.style_menu_button(b, 18, 170, 44)
		b.pressed.connect(_on_pick.bind(i))
		pick_row.add_child(b)
		_char_buttons.append(b)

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


## Builds the appearance panel (the column of option cyclers) and stores references to its value
## labels / swatches. Returns the panel so the caller can drop it into the layout.
func _build_cosmetics_panel() -> Control:
	var panel: PanelContainer = PanelContainer.new()
	MenuStyle.apply_popup_panel(panel)
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)

	var heading: Label = Label.new()
	MenuStyle.style_heading(heading, "APPEARANCE", 22)
	col.add_child(heading)

	var hair: Dictionary = _add_cycler(col, "Hair", &"hair", false)
	_hair_value = hair["value"]
	var haircol: Dictionary = _add_cycler(col, "Hair Color", &"hair_color", true)
	_haircol_value = haircol["value"]
	_haircol_swatch = haircol["swatch"]
	var brows: Dictionary = _add_cycler(col, "Eyebrows", &"brows", false)
	_brows_value = brows["value"]
	var eyecol: Dictionary = _add_cycler(col, "Eye Color", &"eye_color", true)
	_eyecol_value = eyecol["value"]
	_eyecol_swatch = eyecol["swatch"]
	var skin: Dictionary = _add_cycler(col, "Skin Tone", &"skin", true)
	_skin_value = skin["value"]
	_skin_swatch = skin["swatch"]

	_cosmetics_panel = panel
	return panel


## Builds one "◀ value ▶" option row for cosmetic axis `axis`, optionally with a colour swatch to the
## left of the value. Returns { "value": Label, "swatch": ColorRect|null } so the caller can update it.
func _add_cycler(parent: VBoxContainer, title: String, axis: StringName, with_swatch: bool) -> Dictionary:
	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)

	var name_lbl: Label = Label.new()
	name_lbl.text = title
	name_lbl.custom_minimum_size = Vector2(104, 0)
	name_lbl.add_theme_font_size_override("font_size", 16)
	name_lbl.add_theme_color_override("font_color", Color(0.72, 0.76, 0.85))
	row.add_child(name_lbl)

	var prev: Button = Button.new()
	prev.text = "◀"
	MenuStyle.style_menu_button(prev, 16, 34, 30)
	prev.pressed.connect(_on_cosmetic_cycle.bind(axis, -1))
	row.add_child(prev)

	var swatch: ColorRect = null
	if with_swatch:
		swatch = ColorRect.new()
		swatch.custom_minimum_size = Vector2(22, 22)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(swatch)

	var value: Label = Label.new()
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.custom_minimum_size = Vector2(104, 0)
	value.add_theme_font_size_override("font_size", 16)
	value.add_theme_color_override("font_color", Color.WHITE)
	row.add_child(value)

	var next: Button = Button.new()
	next.text = "▶"
	MenuStyle.style_menu_button(next, 16, 34, 30)
	next.pressed.connect(_on_cosmetic_cycle.bind(axis, 1))
	row.add_child(next)

	return {"value": value, "swatch": swatch}


## Switches the highlighted character: loads its saved cosmetics, rebuilds the preview, and refreshes
## the labels + appearance controls.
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


## Frees the old preview body and builds the highlighted character, then applies the working cosmetics.
func _rebuild_preview() -> void:
	var entry: Dictionary = _entries[_index]
	if _preview_model != null and is_instance_valid(_preview_model):
		_preview_model.queue_free()
	_preview_model = Node3D.new()
	_preview_model.name = "PreviewModel"
	PlayerAvatar.build_entry(_preview_model, entry)
	# Start facing the camera (which sits on +Z): the character art's front is its +Z, so no spin needed.
	_preview_model.rotation.y = 0.0
	_preview_viewport.add_child(_preview_model)
	_apply_preview_cosmetics()


## Re-applies the working cosmetics to the (already built) preview model — no rebuild, so cosmetic
## tweaks update instantly.
func _apply_preview_cosmetics() -> void:
	if _preview_model != null and is_instance_valid(_preview_model):
		PlayerAvatar.apply_cosmetics(_preview_model, _working)


## Scroll wheel over the preview steps through the framings: wheel up zooms IN (toward the Face
## close-up), wheel down zooms OUT (toward Full Body). Clamped at the ends.
func _on_preview_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_step_zoom(1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_step_zoom(-1)


## Moves the framing by `dir` (+1 = closer, -1 = wider), clamped to the ZOOM_VIEWS range, then re-parks
## the camera and updates the caption. No-op at the ends.
func _step_zoom(dir: int) -> void:
	var next: int = clampi(_zoom_index + dir, 0, ZOOM_VIEWS.size() - 1)
	if next == _zoom_index:
		return
	_zoom_index = next
	_apply_zoom()
	_refresh_zoom_label()


## Parks the preview camera at the current framing's height + distance. Looks straight ahead (no
## tilt), so the framing's `y` height is screen-centred on the model.
func _apply_zoom() -> void:
	if _preview_camera == null:
		return
	var view: Dictionary = ZOOM_VIEWS[_zoom_index]
	_preview_camera.position = Vector3(0.0, float(view["y"]), float(view["z"]))


## Updates the framing caption to the current zoom level.
func _refresh_zoom_label() -> void:
	if _zoom_label != null:
		_zoom_label.text = "View: %s" % str(ZOOM_VIEWS[_zoom_index]["label"])


## Updates the name / index / description / status labels and the character-button highlight.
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
	if _cosmetics_panel != null:
		_cosmetics_panel.visible = bool(entry.get("playable", false))
	for i: int in range(_char_buttons.size()):
		var color: Color = Color(1.0, 0.85, 0.4) if i == _index else Color.WHITE
		_char_buttons[i].add_theme_color_override("font_color", color)


## Updates the appearance panel's value labels and swatches to match the working cosmetics.
func _refresh_cosmetics_ui() -> void:
	var hair_idx: int = CosmeticsCatalog.hair_index_of(_working.get("hair", &"none"))
	_hair_value.text = str(CosmeticsCatalog.HAIR[hair_idx]["display_name"])
	var brow_idx: int = CosmeticsCatalog.brow_index_of(_working.get("brows", &"default"))
	_brows_value.text = str(CosmeticsCatalog.BROWS[brow_idx]["display_name"])

	var hc: int = int(_working.get("hair_color", 0))
	_haircol_value.text = str(CosmeticsCatalog.HAIR_COLORS[hc]["name"])
	_haircol_swatch.color = CosmeticsCatalog.HAIR_COLORS[hc]["color"]

	var ec: int = int(_working.get("eye_color", 0))
	_eyecol_value.text = str(CosmeticsCatalog.EYE_COLORS[ec]["name"])
	_eyecol_swatch.color = CosmeticsCatalog.EYE_COLORS[ec]["color"]

	var sk: int = int(_working.get("skin", 0))
	_skin_value.text = str(CosmeticsCatalog.SKIN_TONES[sk]["name"])
	_skin_swatch.color = CosmeticsCatalog.SKIN_TONES[sk]["color"]


## Cycles cosmetic axis `axis` by `dir` (±1), updates the working cosmetics, and live-applies to the
## preview.
func _on_cosmetic_cycle(axis: StringName, dir: int) -> void:
	match axis:
		&"hair":
			_working["hair"] = _cycle_id(CosmeticsCatalog.HAIR, _working.get("hair", &"none"), dir)
		&"brows":
			_working["brows"] = _cycle_id(CosmeticsCatalog.BROWS, _working.get("brows", &"default"), dir)
		&"hair_color":
			_working["hair_color"] = wrapi(int(_working.get("hair_color", 0)) + dir, 0, CosmeticsCatalog.HAIR_COLORS.size())
		&"eye_color":
			_working["eye_color"] = wrapi(int(_working.get("eye_color", 0)) + dir, 0, CosmeticsCatalog.EYE_COLORS.size())
		&"skin":
			_working["skin"] = wrapi(int(_working.get("skin", 0)) + dir, 0, CosmeticsCatalog.SKIN_TONES.size())
	_refresh_cosmetics_ui()
	_apply_preview_cosmetics()


## The id one step (`dir`) from `current` in an option list (wraps around).
func _cycle_id(list: Array[Dictionary], current: StringName, dir: int) -> StringName:
	var idx: int = 0
	for i: int in range(list.size()):
		if list[i]["id"] == current:
			idx = i
			break
	idx = wrapi(idx + dir, 0, list.size())
	return list[idx]["id"]


func _on_prev() -> void:
	_select_character(_index - 1)


func _on_next() -> void:
	_select_character(_index + 1)


func _on_pick(i: int) -> void:
	_select_character(i)


## Commits the highlighted character and its cosmetics as the saved selection, then returns to the
## main menu.
func _on_select() -> void:
	var entry: Dictionary = _entries[_index]
	var id: StringName = entry.get("id", &"")
	PlayerCharacter.set_selected_id(id)
	PlayerCharacter.set_cosmetics(id, _working)
	_go_back()


func _on_back() -> void:
	_go_back()


func _go_back() -> void:
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)
