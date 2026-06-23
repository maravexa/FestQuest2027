## IAMainController — entry-point menu for Icon Arena, launched through the CyberGIRL. Mirrors
## EIMainController: a title screen (PLAY / MODS / MAP EDITOR / EXIT) with the shared Icons & Minions
## ProfileBar on top (doubloons + profile picture/banner + SHOP + a DECK button that open the SAME
## deck builder / shop the TCG uses, here in roster mode limited to an 8-Icon squad). PLAY opens the
## mode/map setup; MODS opens the shared Mods screen.
##
## PHASE 1 SCAFFOLD: PLAY's launch and the MAP EDITOR open placeholder "bootstrap pending" screens —
## the real IAMatchController and IAMapEditor land in Phase 2. The menu, theming, ProfileBar roster,
## Mods, and dev console are fully wired now. Back-navigation contract matches EI: setup(context),
## GameLayerMgr.pop_layer() to leave, never queue_free()s itself.
class_name IAMainController
extends PanelContainer

## Game modes Icon Arena will ship (Phase 2 implements them; here they populate the setup dropdown).
const MODES: Array[String] = ["Deathmatch", "Capture the Flag", "Control"]

var season_filter: Array = [Constants.Season.S25]
var context: Dictionary = {}

var _menu: Control = null
var _setup: Control = null
var _mode_opt: OptionButton = null
var _map_opt: OptionButton = null
var _profile_bar: ProfileBar = null
var _mods_instance: Control = null
var _stub_instance: Control = null
## Main-menu plain buttons (play / mods / map editor), re-themed from the arena_menu UITheme.
var _main_buttons: Array[Button] = []
## The title row's word-tiles (ICON / ARENA), themed from the arena_menu UITheme in _apply_theme().
var _title_words: Array[Label] = []


func _ready() -> void:
	MenuStyle.apply_black_background(self)
	_build_main_menu()
	_build_setup_screen()
	_setup.visible = false
	_profile_bar = _make_profile_bar()
	add_child(_profile_bar)

	UIThemeMgr.theme_changed.connect(_on_theme_changed)
	_apply_theme()


func setup(ctx: Dictionary) -> void:
	context = ctx
	if ctx.has("season_filter"):
		season_filter = ctx["season_filter"]


## Builds the shared Icons & Minions top bar, wired so its SHOP and DECK buttons open the SAME deck
## builder/shop the TCG uses — here in roster mode against Icon Arena's 8-Icon squad.
func _make_profile_bar() -> ProfileBar:
	var bar := ProfileBar.new()
	bar.configure_roster(
		Callable(IconArenaSaveManager, "get_deck"),
		Callable(IconArenaSaveManager, "set_deck"),
		IconArenaSaveManager.DECK_SIZE,
		"SQUAD ROSTER",
		season_filter)
	bar.game_context = DevCheats.Game.ICON_ARENA
	return bar


# ---------------------------------------------------------------------------
# Main menu (PLAY / MODS / MAP EDITOR / EXIT)
# ---------------------------------------------------------------------------

func _build_main_menu() -> void:
	var parts := _menu_frame()
	_menu = parts[0]
	var column: VBoxContainer = parts[1]

	var title_row := HBoxContainer.new()
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(title_row)
	var icon_word := Label.new()
	# ICON in Icons & Minions purple/gold, ARENA in green — matches UIThemeMgr.TITLE_WORDS[&"arena_menu"].
	MenuStyle.style_heading_word(icon_word, "ICON", Color("#8E44AD"), MenuStyle.COIN_GOLD, 16, 108)
	title_row.add_child(icon_word)
	var arena_word := Label.new()
	MenuStyle.style_heading_word(arena_word, "ARENA", Color("#2ECC71"), Color.WHITE, 16, 108)
	title_row.add_child(arena_word)
	# Left-to-right order must match UIThemeMgr.TITLE_WORDS[&"arena_menu"] (title_word_0..1).
	_title_words.assign([icon_word, arena_word])

	var play_btn := _menu_button("PLAY")
	play_btn.pressed.connect(_show_setup)
	column.add_child(play_btn)
	_main_buttons.append(play_btn)

	var mods_btn := _menu_button("MODS")
	mods_btn.pressed.connect(_show_mods)
	column.add_child(mods_btn)
	_main_buttons.append(mods_btn)

	var editor_btn := _menu_button("MAP EDITOR")
	editor_btn.pressed.connect(_open_map_editor)
	column.add_child(editor_btn)
	_main_buttons.append(editor_btn)

	var exit_btn := _menu_button("EXIT")
	MenuStyle.style_exit_button(exit_btn)
	exit_btn.pressed.connect(func() -> void: GameLayerMgr.pop_layer())
	column.add_child(exit_btn)

	MenuStyle.normalize_button_fonts([play_btn, mods_btn, editor_btn, exit_btn], 120, 16, 0.85)


# ---------------------------------------------------------------------------
# Play setup (mode + map → bootstrap)
# ---------------------------------------------------------------------------

func _build_setup_screen() -> void:
	var parts := _menu_frame()
	_setup = parts[0]
	var column: VBoxContainer = parts[1]

	var title := Label.new()
	MenuStyle.style_heading(title, "DEPLOY", 72)
	column.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Field your squad of Icons. Pick a mode and a map."
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 22)
	subtitle.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	column.add_child(subtitle)

	column.add_child(_labeled_row("Mode", _make_mode_option()))
	column.add_child(_labeled_row("Map", _make_map_option()))

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 24)
	column.add_child(buttons)

	var play := Button.new()
	play.text = "DEPLOY"
	MenuStyle.style_menu_button(play, 26, 240, 60)
	MenuStyle.style_start_button(play)
	play.pressed.connect(_on_deploy_pressed)
	buttons.add_child(play)

	var back := Button.new()
	back.text = "BACK"
	MenuStyle.style_menu_button(back, 26, 240, 60)
	MenuStyle.style_back_button(back)
	back.pressed.connect(_show_main)
	buttons.add_child(back)


func _make_mode_option() -> OptionButton:
	_mode_opt = ThemedDropdown.make(&"arena_menu")
	for i: int in MODES.size():
		_mode_opt.add_item(MODES[i], i)
	_mode_opt.selected = 0
	return _mode_opt


func _make_map_option() -> OptionButton:
	_map_opt = ThemedDropdown.make(&"arena_menu")
	# Phase 1 placeholder; Phase 2's ia_map_library populates this from real land maps.
	_map_opt.add_item("Proving Ground", 0)
	_map_opt.selected = 0
	return _map_opt


# ---------------------------------------------------------------------------
# Screen switching
# ---------------------------------------------------------------------------

func _show_main() -> void:
	_menu.visible = true
	_setup.visible = false
	if _profile_bar != null:
		_profile_bar.visible = true


func _show_setup() -> void:
	_menu.visible = false
	_setup.visible = true
	if _profile_bar != null:
		_profile_bar.visible = true


func _show_mods() -> void:
	_menu.visible = false
	if _profile_bar != null:
		_profile_bar.visible = false
	var mods := UnifiedMods.new()
	mods.configure_roster(
		Callable(IconArenaSaveManager, "get_deck"),
		Callable(IconArenaSaveManager, "set_deck"),
		IconArenaSaveManager.DECK_SIZE,
		"SQUAD ROSTER",
		season_filter)
	mods.game_context = DevCheats.Game.ICON_ARENA
	mods.game_id = &"icon_arena"
	_mods_instance = mods
	add_child(_mods_instance)
	_mods_instance.back_requested.connect(_on_mods_back)


func _on_mods_back() -> void:
	if _mods_instance != null:
		_mods_instance.queue_free()
		_mods_instance = null
	_show_main()


# ---------------------------------------------------------------------------
# Phase-1 stub screens (replaced by IAMatchController / IAMapEditor in Phase 2)
# ---------------------------------------------------------------------------

func _on_deploy_pressed() -> void:
	var mode_name: String = MODES[clampi(_mode_opt.selected, 0, MODES.size() - 1)]
	_show_stub("MATCH BOOTSTRAP",
		"Icon Arena match code arrives in Phase 2.\nSelected mode: %s." % mode_name)


func _open_map_editor() -> void:
	_show_stub("MAP EDITOR",
		"The Icon Arena map editor arrives in Phase 2.")


## Full-screen placeholder with a title, a body line, and a BACK button. Replaces the menu like the
## real sub-screens will, so the navigation flow is already correct before Phase 2 fills it in.
func _show_stub(title: String, body: String) -> void:
	if _stub_instance != null:
		return
	_menu.visible = false
	_setup.visible = false
	if _profile_bar != null:
		_profile_bar.visible = false

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(panel)
	add_child(panel)
	_stub_instance = panel

	var column := VBoxContainer.new()
	column.set_anchors_preset(Control.PRESET_FULL_RECT)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 24)
	panel.add_child(column)

	var heading := Label.new()
	MenuStyle.style_heading(heading, title, 64)
	column.add_child(heading)

	var body_label := Label.new()
	body_label.text = body
	body_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body_label.add_theme_font_size_override("font_size", 24)
	body_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	column.add_child(body_label)

	var back := Button.new()
	back.text = "BACK"
	MenuStyle.style_menu_button(back, 26, 240, 60)
	MenuStyle.style_back_button(back)
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back.pressed.connect(_close_stub)
	column.add_child(back)


func _close_stub() -> void:
	if _stub_instance != null:
		_stub_instance.queue_free()
		_stub_instance = null
	_show_main()


# ---------------------------------------------------------------------------
# Back routing
# ---------------------------------------------------------------------------

## Esc routing for a STANDALONE (title-screen) launch — mirrors EIMainController. Gated on the
## CyberGIRL being absent so the hosted path never double-handles Esc.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel") or GameLayerMgr.cyber_girl_visible:
		return
	get_viewport().set_input_as_handled()
	if not handle_back():
		GameLayerMgr.pop_layer()


## Esc/back hook from the CyberGIRL. Drills out the deepest open screen first; returns false only at
## the bare main menu so the caller pops the whole Icon Arena layer.
func handle_back() -> bool:
	if _stub_instance != null:
		_close_stub()
		return true
	if _profile_bar != null and _profile_bar.handle_back():
		return true
	if _mods_instance != null:
		_on_mods_back()
		return true
	if _setup != null and _setup.visible:
		_show_main()
		return true
	return false


# ---------------------------------------------------------------------------
# Layout helpers (mirror EIMainController's Frame → Row → ContentColumn shape)
# ---------------------------------------------------------------------------

func _labeled_row(text: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(120, 0)
	l.add_theme_font_size_override("font_size", 26)
	l.add_theme_color_override("font_color", Color.WHITE)
	row.add_child(l)
	control.custom_minimum_size = Vector2(320, 44)
	row.add_child(control)
	return row


## Builds a centered content column inside a margined frame. Returns [frame, column].
func _menu_frame() -> Array:
	var frame := MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_constant_override("margin_left", 48)
	frame.add_theme_constant_override("margin_right", 48)
	frame.add_theme_constant_override("margin_top", 150)
	frame.add_theme_constant_override("margin_bottom", 48)
	add_child(frame)

	var row := HBoxContainer.new()
	frame.add_child(row)

	var left_spacer := Control.new()
	left_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_spacer.size_flags_stretch_ratio = 1.0
	row.add_child(left_spacer)

	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = 3.0
	column.add_theme_constant_override("separation", 24)
	row.add_child(column)

	var right_spacer := Control.new()
	right_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_spacer.size_flags_stretch_ratio = 1.0
	row.add_child(right_spacer)

	return [frame, column]


func _menu_button(text: String) -> Button:
	var btn := Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn)
	btn.size_flags_horizontal = Control.SIZE_FILL
	btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2.ZERO
	btn.clip_text = true
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	return btn


## Re-themes the main menu (background + plain buttons + title words) from the arena_menu UITheme.
func _on_theme_changed(context_id: StringName) -> void:
	if context_id == &"arena_menu":
		_apply_theme()


func _apply_theme() -> void:
	var t: UITheme = UIThemeMgr.get_theme(&"arena_menu")
	MenuStyle.apply_themed_background(self, t)
	for btn: Button in _main_buttons:
		if is_instance_valid(btn):
			MenuStyle.apply_button_theme(btn, t)
	# Title words (ICON / ARENA) restyle from the per-word title_word_<i> styles.
	for i: int in _title_words.size():
		if is_instance_valid(_title_words[i]):
			MenuStyle.apply_title_word_theme(_title_words[i], UIThemeMgr.get_text_style(&"arena_menu", StringName("title_word_%d" % i)))
