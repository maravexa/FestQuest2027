## MainMenu — the game's title screen (run/main_scene). A standard RPG start menu: working
## entries (Continue / Enter the Overworld / Procedural Map Test / Quit) plus greyed-out stubs
## for features still under development. Buttons hand the chosen start mode to the overworld
## scene through OverworldBootParams, since change_scene_to_file() takes no arguments.
class_name MainMenu
extends Control

const OVERWORLD_SCENE: String = "res://ff27/scenes/overworld.tscn"
const CHARACTER_CREATOR_SCENE: String = "res://ff27/scenes/character_creator.tscn"

var _seed_input: LineEdit = null


func _ready() -> void:
	# Gameplay captures the mouse; arriving here (first boot or quit-to-menu) must free it.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_ui()


func _build_ui() -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.color = Color(0.06, 0.06, 0.09)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	center.add_child(column)

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "FESTQUEST 2027", 72)
	title.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	column.add_child(title)

	var subtitle: Label = Label.new()
	MenuStyle.style_heading(subtitle, "— Overworld —", 22)
	subtitle.add_theme_color_override("font_color", Color(0.6, 0.6, 0.7))
	column.add_child(subtitle)

	column.add_child(_make_spacer(24))

	var continue_btn: Button = _add_button(column, "Continue")
	if FF27SaveManager.has_save(FF27SaveManager.AUTO_SAVE_SLOT):
		continue_btn.pressed.connect(_on_continue_pressed)
	else:
		continue_btn.disabled = true
		continue_btn.tooltip_text = "No save found"
		MenuStyle.style_disabled_button(continue_btn)

	_add_stub_button(column, "New Game")

	var overworld_btn: Button = _add_button(column, "Enter the Overworld")
	MenuStyle.style_start_button(overworld_btn)
	overworld_btn.pressed.connect(_on_enter_overworld_pressed)

	var character_btn: Button = _add_button(column, "Character Creator")
	character_btn.pressed.connect(_on_character_creator_pressed)

	var procgen_btn: Button = _add_button(column, "Procedural Map Test")
	procgen_btn.pressed.connect(_on_procedural_pressed)

	var infinite_btn: Button = _add_button(column, "Infinite Map Test")
	infinite_btn.pressed.connect(_on_infinite_pressed)
	column.add_child(_make_seed_row())

	_add_stub_button(column, "Load Game")
	_add_stub_button(column, "Settings")
	_add_stub_button(column, "Credits")

	column.add_child(_make_spacer(16))

	var quit_btn: Button = _add_button(column, "Quit")
	MenuStyle.style_exit_button(quit_btn)
	quit_btn.pressed.connect(_on_quit_pressed)


func _add_button(parent: Control, text: String) -> Button:
	var btn: Button = Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn)
	parent.add_child(btn)
	return btn


## A greyed-out placeholder for a menu entry that exists in the design but isn't built yet.
func _add_stub_button(parent: Control, text: String) -> Button:
	var btn: Button = _add_button(parent, "%s  (Under Development)" % text)
	btn.disabled = true
	btn.tooltip_text = "Under Development"
	MenuStyle.style_disabled_button(btn)
	return btn


## Optional seed entry for the procedural map test: digits only, blank = random seed.
func _make_seed_row() -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)

	var label: Label = Label.new()
	label.text = "Seed (optional):"
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.7))
	row.add_child(label)

	_seed_input = LineEdit.new()
	_seed_input.placeholder_text = "random"
	_seed_input.custom_minimum_size = Vector2(160, 0)
	_seed_input.max_length = 10
	_seed_input.text_changed.connect(_on_seed_text_changed)
	row.add_child(_seed_input)
	return row


## Keeps the seed field numeric without blocking typing: strips anything that isn't a digit.
func _on_seed_text_changed(new_text: String) -> void:
	var digits: String = ""
	for ch: String in new_text:
		if ch >= "0" and ch <= "9":
			digits += ch
	if digits != new_text:
		var caret: int = _seed_input.caret_column
		_seed_input.text = digits
		_seed_input.caret_column = mini(caret, digits.length())


func _make_spacer(height: int) -> Control:
	var spacer: Control = Control.new()
	spacer.custom_minimum_size = Vector2(0, height)
	return spacer


func _on_continue_pressed() -> void:
	OverworldBootParams.auto_load_save = true
	_start_overworld()


func _on_enter_overworld_pressed() -> void:
	OverworldBootParams.initial_map_id = &"festival"
	_start_overworld()


func _on_character_creator_pressed() -> void:
	get_tree().change_scene_to_file(CHARACTER_CREATOR_SCENE)


func _on_procedural_pressed() -> void:
	OverworldBootParams.initial_map_id = ProceduralMapRegistry.make_overworld_id(_seed_from_input())
	_start_overworld()


func _on_infinite_pressed() -> void:
	OverworldBootParams.initial_map_id = ProceduralMapRegistry.make_infinite_id(_seed_from_input())
	_start_overworld()


## The seed field's value, or a random seed when it's blank.
func _seed_from_input() -> int:
	var text: String = _seed_input.text.strip_edges()
	return int(text) if text.is_valid_int() else (randi() % 1000000000)


func _start_overworld() -> void:
	get_tree().change_scene_to_file(OVERWORLD_SCENE)


func _on_quit_pressed() -> void:
	get_tree().quit()
