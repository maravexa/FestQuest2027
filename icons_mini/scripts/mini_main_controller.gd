## MiniMainController — the Icons Mini title screen, the ROOT scene of the Icons Mini build
## (the unified mini-games product; see BuildProfile.is_icons_mini and
## docs/systems/build/icons-tcg.md → "The Icons Mini build"). Attached to
## icons_mini/scenes/mini_main.tscn.
##
## Mirrors the other layers' title screens (TDMainController et al): the shared ProfileBar on
## top, MODS and EXIT at the bottom — but a single MINI GAMES entry up top, which opens the
## game list. Each list row launches its mini-game via GameLayerMgr.launch_standalone(), so the
## game's own Exit (pop_layer on an empty stack) returns HERE rather than quitting; exiting THIS
## screen exits the program. The first-run username + starter-deck prompt rides on the ProfileBar
## (check_first_run), exactly like the Icons TCG title screen.
class_name MiniMainController
extends PanelContainer

const MINI_MAIN_SCENE: String = "res://icons_mini/scenes/mini_main.tscn"

## Every launchable mini-game, in display order: canonical id (BuildProfile.is_game_available),
## display name, the layer's main scene, and which branch it belongs to ("2D"/"3D" — the tag shown
## on the right of each list row). The build filters this table, it never widens it: a game absent
## from the running branch (mini_2d) is simply not listed.
const GAMES: Array[Dictionary] = [
	{"id": &"icons_tcg", "name": "ICONS & MINIONS", "scene": "res://icons_tcg/scenes/tcg_main.tscn", "tag": "2D"},
	{"id": &"icons_td", "name": "ICONS TD", "scene": "res://icons_td/scenes/td_main.tscn", "tag": "2D"},
	{"id": &"empire_icon", "name": "EMPIRE ICON", "scene": "res://empire_icon/scenes/ei_main.tscn", "tag": "3D"},
	{"id": &"icon_arena", "name": "ICON ARENA", "scene": "res://icon_arena/scenes/ia_main.tscn", "tag": "3D"},
	{"id": &"icon_brawl", "name": "ICON BRAWL", "scene": "res://icon_brawl/scenes/ib_main.tscn", "tag": "3D"},
]

## Tag colours for the 2D/3D badge on each game row.
const TAG_COLORS: Dictionary = {"2D": Color("#3FE0B0"), "3D": Color("#E67E22")}

@onready var _icons_word: Label = $Frame/Row/ContentColumn/TitleRow/IconsWord
@onready var _mini_word: Label = $Frame/Row/ContentColumn/TitleRow/MiniWord
@onready var _minigames_btn: Button = $Frame/Row/ContentColumn/MiniGamesButton
@onready var _mods_btn: Button = $Frame/Row/ContentColumn/ModsButton
@onready var _exit_btn: Button = $Frame/Row/ContentColumn/ExitButton
@onready var _menu_container: Control = $Frame

var _profile_bar: ProfileBar = null
## The MINI GAMES list sub-screen (built in code), or null while the title menu is showing.
var _games_instance: Control = null
var _mods_instance: Control = null


func _ready() -> void:
	# Same loop every title screen joins: play_music() no-ops on the track already playing, so
	# returning here from a mini-game rejoins the menu music instead of restarting it.
	AudioMgr.play_music(&"menu")
	_setup_styling()
	_profile_bar = ProfileBar.new()
	# The red ✕ = the EXIT item: leave the program, behind a confirmation — this screen is the
	# root, so there is nothing to pop back to. Esc backs out an open sub-screen first.
	_profile_bar.exit_action = func() -> void:
		if not handle_back():
			_confirm_exit_game()
	add_child(_profile_bar)
	_minigames_btn.pressed.connect(_show_games)
	_mods_btn.pressed.connect(_show_mods)
	_exit_btn.pressed.connect(_confirm_exit_game)
	_minigames_btn.grab_focus.call_deferred()
	# First run: no profile yet → prompt for a username + starter deck before anything launches.
	_profile_bar.check_first_run()


func _setup_styling() -> void:
	MenuStyle.apply_black_background(self)
	# ICONS in the family purple/gold; MINI in CyberGIRL cyan/white so the product reads as the
	# "all the mini-games" box rather than any one layer's brand.
	MenuStyle.style_heading_word(_icons_word, "ICONS", Color("#8E44AD"), MenuStyle.COIN_GOLD, 16, 108)
	MenuStyle.style_heading_word(_mini_word, "MINI", Color(0.0, 1.0, 1.0), Color.WHITE, 16, 108)
	var buttons: Array[Button] = [_minigames_btn, _mods_btn, _exit_btn]
	for btn: Button in buttons:
		MenuStyle.style_menu_button(btn)
		btn.size_flags_horizontal = Control.SIZE_FILL
		btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2.ZERO
		btn.clip_text = true
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	MenuStyle.style_exit_button(_exit_btn)
	MenuStyle.normalize_button_fonts(buttons, 120, 16, 0.85)


## Esc / pad-B: back out the deepest open sub-screen; at the bare title, confirm program exit
## (the one Esc here that asks, because the press ends the session).
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	if not handle_back():
		_confirm_exit_game()


## Backs out the deepest open sub-screen. Returns false when the bare title menu is showing.
func handle_back() -> bool:
	if _profile_bar != null and _profile_bar.handle_back():
		return true
	if _games_instance != null:
		_on_games_back()
		return true
	if _mods_instance != null:
		_on_mods_back()
		return true
	return false

# ---------------------------------------------------------------------------
# Mini Games list
# ---------------------------------------------------------------------------

## Builds and shows the game list: one row per mini-game this branch ships, its 2D/3D tag on the
## right, and a BACK row underneath.
func _show_games() -> void:
	if _games_instance != null:
		return
	_menu_container.visible = false

	var frame := MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_constant_override("margin_left", 48)
	frame.add_theme_constant_override("margin_top", 150)
	frame.add_theme_constant_override("margin_right", 48)
	frame.add_theme_constant_override("margin_bottom", 48)

	var row := HBoxContainer.new()
	frame.add_child(row)
	var left := Control.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(left)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = 3.0
	column.add_theme_constant_override("separation", 24)
	row.add_child(column)
	var right := Control.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(right)

	var heading := Label.new()
	MenuStyle.style_heading_word(heading, "MINI GAMES", Color("#8E44AD"), MenuStyle.COIN_GOLD, 12, 72)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(heading)

	var game_buttons: Array[Button] = []
	for info: Dictionary in GAMES:
		if not BuildProfile.is_game_available(info["id"]):
			continue
		var btn: Button = _make_game_button(info)
		column.add_child(btn)
		game_buttons.append(btn)

	var back_btn := Button.new()
	back_btn.text = "BACK"
	MenuStyle.style_menu_button(back_btn)
	back_btn.size_flags_horizontal = Control.SIZE_FILL
	back_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	back_btn.custom_minimum_size = Vector2.ZERO
	back_btn.clip_text = true
	back_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	MenuStyle.style_exit_button(back_btn)
	back_btn.pressed.connect(_on_games_back)
	column.add_child(back_btn)
	game_buttons.append(back_btn)
	MenuStyle.normalize_button_fonts(game_buttons, 96, 16, 0.85)

	_games_instance = frame
	add_child(frame)
	if game_buttons.size() > 0:
		game_buttons[0].grab_focus.call_deferred()


## One game row: the name on the button's left, the branch tag ("2D"/"3D") as a coloured badge
## anchored to its right edge.
func _make_game_button(info: Dictionary) -> Button:
	var btn := Button.new()
	btn.text = String(info["name"])
	MenuStyle.style_menu_button(btn)
	btn.size_flags_horizontal = Control.SIZE_FILL
	btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2.ZERO
	btn.clip_text = true
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var scene_path: String = String(info["scene"])
	btn.pressed.connect(func() -> void: _launch_game(scene_path))

	var tag := Label.new()
	var tag_text: String = String(info["tag"])
	tag.text = tag_text
	tag.add_theme_font_size_override("font_size", 28)
	tag.add_theme_color_override("font_color", TAG_COLORS.get(tag_text, Color.WHITE))
	tag.add_theme_color_override("font_outline_color", Color.BLACK)
	tag.add_theme_constant_override("outline_size", 6)
	# Anchor the badge to the row's right edge, vertically centred, inset from the border.
	tag.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	tag.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tag.grow_vertical = Control.GROW_DIRECTION_BOTH
	tag.offset_right = -24.0
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(tag)
	return btn


func _on_games_back() -> void:
	if _games_instance != null:
		_games_instance.queue_free()
		_games_instance = null
	_menu_container.visible = true
	_minigames_btn.grab_focus.call_deferred()


## Launches a mini-game as the ROOT scene, registering this screen as the place its Exit returns
## to: every layer's title leaves via GameLayerMgr.pop_layer(), whose empty-stack fallback
## changes scene back to standalone_return_scene — this screen. Same mechanism the full build's
## title screen uses for its mini-game buttons.
func _launch_game(scene_path: String) -> void:
	GameLayerMgr.launch_standalone(scene_path, MINI_MAIN_SCENE)

# ---------------------------------------------------------------------------
# Mods
# ---------------------------------------------------------------------------

func _show_mods() -> void:
	if _mods_instance != null:
		return
	_menu_container.visible = false
	if _profile_bar != null:
		_profile_bar.visible = false  # UnifiedMods hosts its own bar; avoid a double bar.
	var mods := UnifiedMods.new()
	_mods_instance = mods
	add_child(mods)
	mods.back_requested.connect(_on_mods_back)


func _on_mods_back() -> void:
	if _mods_instance != null:
		_mods_instance.queue_free()
		_mods_instance = null
	_menu_container.visible = true
	if _profile_bar != null:
		_profile_bar.visible = true
	_mods_btn.grab_focus.call_deferred()

# ---------------------------------------------------------------------------
# Exit
# ---------------------------------------------------------------------------

## Asks, then exits the PROGRAM — this screen is the Icons Mini root; there is no layer above it.
func _confirm_exit_game() -> void:
	var dialog: StyledConfirmDialog = StyledConfirmDialog.new()
	dialog.setup("Exit Icons Mini?", "Your progress is already saved.", "Exit", "Stay")
	dialog.confirmed.connect(func() -> void: AudioMgr.request_quit())
	add_child(dialog)
	dialog.popup()
