## IBMainController — entry-point menu for Icon Brawl, launched through the CyberGIRL. Mirrors
## EIMainController / IAMainController: a title screen (PLAY / MODS / STAGE EDITOR / EXIT) with the
## shared Icons & Minions ProfileBar on top (doubloons + profile + SHOP + a DECK button that open the
## SAME deck builder / shop the TCG uses, here in roster mode limited to an 8-Icon fighter roster).
## PLAY opens the stage setup; MODS opens the shared Mods screen.
##
## PHASE 3: PLAY launches the real IBMatchController (a nested-SubViewport 2.5D platform fighter) and
## the STAGE EDITOR opens the real IBStageEditor inside the shared EditorTabHost. The menu, theming,
## ProfileBar roster, Mods, and dev console were wired in Phase 1. Back-navigation contract matches EI:
## setup(context), GameLayerMgr.pop_layer() to leave, delegate Esc into the live match / editor, never
## queue_free()s itself.
class_name IBMainController
extends PanelContainer

## The Phase-3 match scene (a bare Control + IBMatchController; the world is built in code).
const MATCH_PATH: String = "res://icon_brawl/scenes/ib_match.tscn"

var season_filter: Array = [Constants.Season.S25]
var context: Dictionary = {}

var _menu: Control = null
var _setup: Control = null
var _stage_opt: OptionButton = null
var _profile_bar: ProfileBar = null
var _mods_instance: Control = null
## The live match (IBMatchController) while a fight is in progress; null at the menu.
var _match_instance: Control = null
## The tabbed Stage/Card editor (EditorTabHost) while the editor is open; null at the menu.
var _editor_instance: Control = null
## Main-menu plain buttons (play / mods / stage editor), re-themed from the brawl_menu UITheme.
var _main_buttons: Array[Button] = []
## The title row's word-tiles (ICON / BRAWL), themed from the brawl_menu UITheme in _apply_theme().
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
## builder/shop the TCG uses — here in roster mode against Icon Brawl's 8-Icon fighter roster.
func _make_profile_bar() -> ProfileBar:
	var bar := ProfileBar.new()
	bar.configure_roster(
		Callable(IconBrawlSaveManager, "get_deck"),
		Callable(IconBrawlSaveManager, "set_deck"),
		IconBrawlSaveManager.DECK_SIZE,
		"FIGHTER ROSTER",
		season_filter)
	bar.game_context = DevCheats.Game.ICON_BRAWL
	# The red ✕ — the unified back control (see ExitButton). Routed through the same
	# deepest-first walk Esc uses (handle_back), so ✕ / Esc / the EXIT menu item are one
	# behaviour: the setup screen steps back to the title, the bare title pops the layer.
	bar.exit_action = func() -> void:
		if not handle_back():
			_confirm_exit_game()
	return bar

## Asks before leaving the whole mini-game (the ✕ / Esc at the bare title). Menus inside it back
## out instantly; only the three big exits prompt (game / match / editor).
func _confirm_exit_game() -> void:
	var dialog: StyledConfirmDialog = StyledConfirmDialog.new()
	dialog.setup("Leave Icon Brawl?", "Your roster and progress are already saved.", "Leave", "Stay")
	dialog.confirmed.connect(func() -> void: GameLayerMgr.pop_layer())
	add_child(dialog)
	dialog.popup()


# ---------------------------------------------------------------------------
# Main menu (PLAY / MODS / STAGE EDITOR / EXIT)
# ---------------------------------------------------------------------------

func _build_main_menu() -> void:
	var parts := _menu_frame()
	_menu = parts[0]
	var column: VBoxContainer = parts[1]

	var title_row := HBoxContainer.new()
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(title_row)
	var icon_word := Label.new()
	# ICON in Icons & Minions purple/gold, BRAWL in orange — matches UIThemeMgr.TITLE_WORDS[&"brawl_menu"].
	MenuStyle.style_heading_word(icon_word, "ICON", Color("#8E44AD"), MenuStyle.COIN_GOLD, 16, 108)
	title_row.add_child(icon_word)
	var brawl_word := Label.new()
	MenuStyle.style_heading_word(brawl_word, "BRAWL", Color("#E67E22"), Color.WHITE, 16, 108)
	title_row.add_child(brawl_word)
	# Left-to-right order must match UIThemeMgr.TITLE_WORDS[&"brawl_menu"] (title_word_0..1).
	_title_words.assign([icon_word, brawl_word])

	var play_btn := _menu_button("PLAY")
	MenuStyle.style_quick_play_button(play_btn)
	play_btn.pressed.connect(_show_setup)
	column.add_child(play_btn)
	_main_buttons.append(play_btn)

	var mods_btn := _menu_button("MODS")
	# MODS wears the shared orange mod badge (MenuStyle.style_mod_button) — every route into
	# mod content is orange the way every developer tool is green.
	MenuStyle.style_mod_button(mods_btn)
	mods_btn.pressed.connect(_show_mods)
	column.add_child(mods_btn)
	_main_buttons.append(mods_btn)

	var editor_btn := _menu_button("STAGE EDITOR")
	MenuStyle.style_dev_tool_button(editor_btn)
	editor_btn.pressed.connect(_open_stage_editor)
	column.add_child(editor_btn)
	_main_buttons.append(editor_btn)

	var exit_btn := _menu_button("EXIT")
	MenuStyle.style_exit_button(exit_btn)
	exit_btn.pressed.connect(func() -> void: GameLayerMgr.pop_layer())
	column.add_child(exit_btn)

	MenuStyle.normalize_button_fonts([play_btn, mods_btn, editor_btn, exit_btn], 120, 16, 0.85)


# ---------------------------------------------------------------------------
# Play setup (stage → bootstrap)
# ---------------------------------------------------------------------------

func _build_setup_screen() -> void:
	var parts := _menu_frame()
	_setup = parts[0]
	var column: VBoxContainer = parts[1]

	var title := Label.new()
	MenuStyle.style_heading(title, "BRAWL", 72)
	column.add_child(title)

	var subtitle := Label.new()
	subtitle.text = "Pick your fighters from the roster and a stage."
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 22)
	subtitle.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	column.add_child(subtitle)

	column.add_child(_labeled_row("Stage", _make_stage_option()))

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 24)
	column.add_child(buttons)

	var play := Button.new()
	play.text = "FIGHT"
	MenuStyle.style_menu_button(play, 26, 240, 60)
	MenuStyle.style_start_button(play)
	play.pressed.connect(_on_fight_pressed)
	buttons.add_child(play)



func _make_stage_option() -> OptionButton:
	_stage_opt = ThemedDropdown.make(&"brawl_menu")
	# Populate from the real stage library (code default + any Save-to-Core stages). Each item carries
	# its stage id as metadata so FIGHT can launch the chosen stage.
	for s: IBStageDef in IBStageLibrary.stages():
		_stage_opt.add_item(s.display_name)
		_stage_opt.set_item_metadata(_stage_opt.item_count - 1, s.id)
	if _stage_opt.item_count > 0:
		_stage_opt.selected = 0
	return _stage_opt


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
		Callable(IconBrawlSaveManager, "get_deck"),
		Callable(IconBrawlSaveManager, "set_deck"),
		IconBrawlSaveManager.DECK_SIZE,
		"FIGHTER ROSTER",
		season_filter)
	mods.game_context = DevCheats.Game.ICON_BRAWL
	mods.game_id = &"icon_brawl"
	_mods_instance = mods
	add_child(_mods_instance)
	_mods_instance.back_requested.connect(_on_mods_back)


func _on_mods_back() -> void:
	if _mods_instance != null:
		_mods_instance.queue_free()
		_mods_instance = null
	_show_main()


# ---------------------------------------------------------------------------
# Match launch (FIGHT → the live IBMatchController over a nested SubViewport)
# ---------------------------------------------------------------------------

func _on_fight_pressed() -> void:
	var stage_id: StringName = &"ib_skybridge"
	if _stage_opt != null and _stage_opt.selected >= 0:
		var meta: Variant = _stage_opt.get_item_metadata(_stage_opt.selected)
		if meta != null:
			stage_id = StringName(meta)
	_start_match({
		"stage_id": stage_id,
		"season_filter": season_filter,
	})


func _start_match(config: Dictionary) -> void:
	if _match_instance != null:
		return
	var scene: PackedScene = load(MATCH_PATH)
	if scene == null:
		push_warning("IBMainController: could not load ib_match.tscn")
		return
	_menu.visible = false
	_setup.visible = false
	if _profile_bar != null:
		_profile_bar.visible = false
	_match_instance = scene.instantiate()
	add_child(_match_instance)
	_match_instance.setup(config)
	_match_instance.match_finished.connect(_on_match_finished)


func _on_match_finished(stage_id: StringName, won: bool) -> void:
	IconBrawlSaveManager.record_result(stage_id, won)
	if won:
		# Re-evaluate achievements so a first campaign win pops its unlock immediately.
		get_node("/root/AchievementMgr").check_all()
	if _match_instance != null:
		_match_instance.queue_free()
		_match_instance = null
	_show_main()


# ---------------------------------------------------------------------------
# Stage editor (the real IBStageEditor inside the shared EditorTabHost)
# ---------------------------------------------------------------------------

func _open_stage_editor() -> void:
	if _editor_instance != null:
		return
	_menu.visible = false
	_setup.visible = false
	if _profile_bar != null:
		_profile_bar.visible = false
	var host := EditorTabHost.new()
	host.primary_editor = IBStageEditor.new()
	host.primary_label = "STAGE EDITOR"
	# The unified top bar rides on the editor too (its ✕ = close); the host builds it
	# from the same factory every other screen on this menu uses.
	host.make_profile_bar = _make_profile_bar
	_editor_instance = host
	add_child(host)
	host.closed.connect(_on_editor_closed)


func _on_editor_closed() -> void:
	if _editor_instance != null:
		_editor_instance.queue_free()
		_editor_instance = null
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
		_confirm_exit_game()


## Esc/back hook from the CyberGIRL. Drills out the deepest open screen first; returns false only at
## the bare main menu so the caller pops the whole Icon Brawl layer.
func handle_back() -> bool:
	# A live match owns Esc first: delegate so it closes its pause menu / end screen rather than
	# dropping the player straight out of the fight.
	if _match_instance != null:
		if _match_instance.has_method("handle_back"):
			return _match_instance.handle_back()
		return true
	# The tabbed Stage/Card editor is a full-screen sub-screen; Esc closes it back to the menu.
	if _editor_instance != null:
		if _editor_instance.has_method("request_close"):
			_editor_instance.request_close()
		else:
			_on_editor_closed()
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
	frame.add_theme_constant_override("margin_top", int(ProfileBar.BAR_BOTTOM + 16))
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


## Re-themes the main menu (background + plain buttons + title words) from the brawl_menu UITheme.
func _on_theme_changed(context_id: StringName) -> void:
	if context_id == &"brawl_menu":
		_apply_theme()


func _apply_theme() -> void:
	var t: UITheme = UIThemeMgr.get_theme(&"brawl_menu")
	MenuStyle.apply_themed_background(self, t)
	for btn: Button in _main_buttons:
		if is_instance_valid(btn):
			MenuStyle.apply_button_theme(btn, t)
	# Title words (ICON / BRAWL) restyle from the per-word title_word_<i> styles.
	for i: int in _title_words.size():
		if is_instance_valid(_title_words[i]):
			MenuStyle.apply_title_word_theme(_title_words[i], UIThemeMgr.get_text_style(&"brawl_menu", StringName("title_word_%d" % i)))
