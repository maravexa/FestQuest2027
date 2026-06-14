## CharacterCreator — the "choose your character" screen reached from the main menu. Shows a
## rotating 3D preview of each CharacterRoster character and lets the player pick one; the choice is
## saved to PlayerCharacter and becomes the body the player walks around as in every overworld
## scene. Built in code (like MainMenu) for styling consistency with the rest of the menus.
class_name CharacterCreator
extends Control

const MAIN_MENU_SCENE: String = "res://ff27/scenes/main_menu.tscn"

## Turntable speed for the preview model (radians/sec).
const SPIN_SPEED: float = 0.6

## The currently highlighted roster index (not yet committed until "Select").
var _index: int = 0
var _entries: Array[Dictionary] = []

var _preview_viewport: SubViewport = null
var _preview_model: Node3D = null
var _name_label: Label = null
var _index_label: Label = null
var _desc_label: Label = null
var _status_label: Label = null
var _pick_buttons: Array[Button] = []


func _ready() -> void:
	# Arriving from the menu (mouse already free) or returning here — make sure the cursor is visible.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_entries = CharacterRoster.all()
	_index = CharacterRoster.index_of(PlayerCharacter.get_selected_id())
	_build_ui()
	_refresh()


func _process(delta: float) -> void:
	# Slow turntable so the previewed character reads in 3D.
	if _preview_model != null and is_instance_valid(_preview_model):
		_preview_model.rotation.y += SPIN_SPEED * delta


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
	MenuStyle.style_heading(title, "CHOOSE YOUR CHARACTER", 56)
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	root.add_child(title)

	# Middle row:  ◀   [ 3D preview + labels ]   ▶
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
	frame.add_child(svc)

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

	var cam: Camera3D = Camera3D.new()
	cam.position = Vector3(0.0, 0.1, 4.0)
	cam.fov = 45.0
	cam.current = true
	_preview_viewport.add_child(cam)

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

	var next_btn: Button = Button.new()
	next_btn.text = "▶"
	MenuStyle.style_menu_button(next_btn, 36, 70, 70)
	next_btn.pressed.connect(_on_next)
	mid.add_child(next_btn)

	# Direct-pick row: one numbered button per character.
	var pick_row: HBoxContainer = HBoxContainer.new()
	pick_row.alignment = BoxContainer.ALIGNMENT_CENTER
	pick_row.add_theme_constant_override("separation", 6)
	root.add_child(pick_row)
	for i: int in range(_entries.size()):
		var b: Button = Button.new()
		b.text = str(i + 1)
		MenuStyle.style_menu_button(b, 18, 46, 40)
		b.pressed.connect(_on_pick.bind(i))
		pick_row.add_child(b)
		_pick_buttons.append(b)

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


## Rebuilds the preview model and updates the labels + pick-row highlight for the current index.
func _refresh() -> void:
	if _entries.is_empty():
		return
	var n: int = _entries.size()
	_index = ((_index % n) + n) % n
	var entry: Dictionary = _entries[_index]

	# Swap the previewed body for the highlighted character.
	if _preview_model != null and is_instance_valid(_preview_model):
		_preview_model.queue_free()
	_preview_model = Node3D.new()
	_preview_model.name = "PreviewModel"
	PlayerAvatar.build_entry(_preview_model, entry)
	_preview_model.rotation.y = PI  # start facing the camera (the humanoid's front is toward -Z)
	_preview_viewport.add_child(_preview_model)

	var id: StringName = entry.get("id", &"")
	_name_label.text = str(entry.get("display_name", ""))
	_index_label.text = "%d / %d" % [_index + 1, n]
	_desc_label.text = str(entry.get("description", ""))
	if CharacterRoster.model_exists(id):
		_status_label.text = ""
	else:
		var missing: String = str(entry.get("glb", "")).get_file()
		_status_label.text = "Placeholder body — model file not found (%s)" % missing

	# Highlight the current pick button.
	for i: int in range(_pick_buttons.size()):
		var color: Color = Color(1.0, 0.85, 0.4) if i == _index else Color.WHITE
		_pick_buttons[i].add_theme_color_override("font_color", color)


func _on_prev() -> void:
	_index -= 1
	_refresh()


func _on_next() -> void:
	_index += 1
	_refresh()


func _on_pick(i: int) -> void:
	_index = i
	_refresh()


## Commits the highlighted character as the saved selection, then returns to the main menu.
func _on_select() -> void:
	var entry: Dictionary = _entries[_index]
	var id: StringName = entry.get("id", &"")
	PlayerCharacter.set_selected_id(id)
	_go_back()


func _on_back() -> void:
	_go_back()


func _go_back() -> void:
	get_tree().change_scene_to_file(MAIN_MENU_SCENE)
