## EIMainController — entry-point menu for Empire Icon, launched through the CyberGIRL. Mirrors
## TDMainController: a title screen (SKIRMISH / MODS / EXIT) with the shared Icons & Minions ProfileBar
## on top (doubloons + profile picture/banner + SHOP + a DECK button that open the SAME deck builder /
## shop the TCG uses, here in roster mode limited to 4 Icons). SKIRMISH opens the faction/map setup; MODS opens the shared
## Mods screen. Back-navigation contract: setup(context), GameLayerMgr.pop_layer() to leave, never
## queue_free()s itself. UI is built in code (the .tscn is a bare PanelContainer).
class_name EIMainController
extends PanelContainer

const Session = preload("res://empire_icon/scripts/persistence/ei_session_coordinator.gd")

const MATCH_PATH: String = "res://empire_icon/scenes/ei_match.tscn"

## The six Season 25 playable guilds.
const S25_GUILDS: Array[int] = [
	Constants.GuildFaction.IMPERIAL_LEGION,
	Constants.GuildFaction.MAGES_GUILD,
	Constants.GuildFaction.TRASHFIGHTERS,
	Constants.GuildFaction.BARDS_COLLEGE,
	Constants.GuildFaction.GOURMET_GUILD,
	Constants.GuildFaction.SHADOW_LEGION,
]

var season_filter: Array = [Constants.Season.S25]
var context: Dictionary = {}

var _menu: Control = null
var _setup: Control = null
var _faction_opt: OptionButton = null
var _map_opt: OptionButton = null
var _opp_opt: OptionButton = null
var _profile_bar: ProfileBar = null
var _mods_instance: Control = null
var _match_instance: Control = null
var _help_instance: Control = null
var _recovery_dialog: StyledConfirmDialog
## The tabbed Faction Editor / Research Trees / Card Editor screen (EditorTabHost), full-screen sub-screen.
var _editor_instance: Control = null
## Main-menu plain buttons (skirmish, mods) re-themed from the empire_menu UITheme.
var _main_buttons: Array[Button] = []
## The title row's word-tiles (EMPIRE / ICON), themed from the empire_menu UITheme in _apply_theme().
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
	resized.connect(_resize_menu)
	_resize_menu()


func setup(ctx: Dictionary) -> void:
	context = ctx
	if ctx.has("season_filter"):
		season_filter = ctx["season_filter"]


## Builds the shared Icons & Minions top bar, wired so its SHOP and DECK buttons open the SAME deck
## builder/shop the TCG uses — here in roster mode against Empire Icon's 4-hero Icon deck.
func _make_profile_bar() -> ProfileBar:
	var bar := ProfileBar.new()
	bar.configure_roster(
		Callable(EmpireIconSaveManager, "get_hero_deck"),
		Callable(EmpireIconSaveManager, "set_hero_deck"),
		EmpireIconSaveManager.HERO_DECK_SIZE,
		"HERO DECK",
		season_filter)
	bar.game_context = DevCheats.Game.EMPIRE_ICON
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
	if GameLayerMgr.standalone_return_scene == "res://icons_mini/scenes/mini_main.tscn":
		GameLayerMgr.pop_layer()
		return
	var dialog: StyledConfirmDialog = StyledConfirmDialog.new()
	dialog.setup("Leave Empire Icon?", "Your roster and progress are already saved.", "Leave", "Stay")
	dialog.confirmed.connect(func() -> void: GameLayerMgr.pop_layer())
	add_child(dialog)
	dialog.popup()


# ---------------------------------------------------------------------------
# Main menu (SKIRMISH / MODS / EXIT)
# ---------------------------------------------------------------------------

func _build_main_menu() -> void:
	var parts := _menu_frame()
	_menu = parts[0]
	var column: VBoxContainer = parts[1]

	var title_row := HBoxContainer.new()
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(title_row)
	var empire_word := Label.new()
	MenuStyle.style_heading_word(empire_word, "EMPIRE", Color("#E0C341"), Color("#6B5A12"), 16, 108)
	title_row.add_child(empire_word)
	var icon_word := Label.new()
	MenuStyle.style_heading_word(icon_word, "ICON", Color("#3FE0B0"), Color.WHITE, 16, 108)
	title_row.add_child(icon_word)
	# Left-to-right order must match UIThemeMgr.TITLE_WORDS[&"empire_menu"] (title_word_0..1).
	_title_words.assign([empire_word, icon_word])

	var skirmish_btn := _menu_button("SKIRMISH")
	MenuStyle.style_quick_play_button(skirmish_btn)
	skirmish_btn.pressed.connect(_show_setup)
	column.add_child(skirmish_btn)
	_main_buttons.append(skirmish_btn)

	var help_btn := _menu_button("HELP")
	help_btn.pressed.connect(_open_help)
	column.add_child(help_btn)
	_main_buttons.append(help_btn)

	var mods_btn := _menu_button("MODS")
	# MODS wears the shared orange mod badge (MenuStyle.style_mod_button) — every route into
	# mod content is orange the way every developer tool is green.
	MenuStyle.style_mod_button(mods_btn)
	mods_btn.pressed.connect(_show_mods)
	column.add_child(mods_btn)
	_main_buttons.append(mods_btn)

	var editor_btn := _menu_button("FACTION EDITOR")
	MenuStyle.style_dev_tool_button(editor_btn)
	editor_btn.pressed.connect(_open_faction_editor)
	column.add_child(editor_btn)
	_main_buttons.append(editor_btn)

	var exit_btn := _menu_button("EXIT")
	MenuStyle.style_exit_button(exit_btn)
	exit_btn.pressed.connect(func() -> void: GameLayerMgr.pop_layer())
	column.add_child(exit_btn)

	MenuStyle.normalize_button_fonts([skirmish_btn, mods_btn, editor_btn, exit_btn], 120, 16, 0.85)


# ---------------------------------------------------------------------------
# Skirmish setup (faction + map → Play)
# ---------------------------------------------------------------------------

func _build_setup_screen() -> void:
	var parts := _menu_frame()
	_setup = parts[0]
	var column: VBoxContainer = parts[1]

	var title := Label.new()
	MenuStyle.style_heading(title, "SKIRMISH", 72)
	column.add_child(title)



	column.add_child(_labeled_row("Faction", _make_faction_option()))
	column.add_child(_labeled_row("Map", _make_map_option()))
	column.add_child(_labeled_row("Opponents", _make_opponents_option()))

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 24)
	column.add_child(buttons)

	var play := Button.new()
	play.text = "PLAY"
	MenuStyle.style_menu_button(play, 26, 240, 60)
	MenuStyle.style_start_button(play)
	play.pressed.connect(_on_play_pressed)
	buttons.add_child(play)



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


func _make_faction_option() -> OptionButton:
	_faction_opt = ThemedDropdown.make(&"empire_menu")
	for guild: int in S25_GUILDS:
		_faction_opt.add_item(Constants.GUILD_DISPLAY_NAMES.get(guild, "Guild %d" % guild), guild)
	var saved: int = EmpireIconSaveManager.get_faction()
	var idx: int = S25_GUILDS.find(saved)
	_faction_opt.selected = maxi(idx, 0)
	return _faction_opt


func _make_map_option() -> OptionButton:
	_map_opt = ThemedDropdown.make(&"empire_menu")
	var i: int = 0
	for m: Dictionary in EILibrary.maps():
		_map_opt.add_item(m.get("display_name", "Map"), i)
		i += 1
	_map_opt.selected = 0
	return _map_opt


## Number of AI opponents. 1 keeps the classic duel; FASTEST8 (and the ring placement on the classic
## maps) can seat more. Capped at the S25 guild count minus the player, since each faction is a distinct
## guild — so up to 5 rivals (6 guilds total) even though the map draws all 8 spokes.
func _make_opponents_option() -> OptionButton:
	_opp_opt = ThemedDropdown.make(&"empire_menu")
	var max_opp: int = S25_GUILDS.size() - 1
	for n: int in range(1, max_opp + 1):
		_opp_opt.add_item("%d opponent%s" % [n, "" if n == 1 else "s"], n)
	_opp_opt.selected = 0  # default: 1 opponent
	return _opp_opt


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
		Callable(EmpireIconSaveManager, "get_hero_deck"),
		Callable(EmpireIconSaveManager, "set_hero_deck"),
		EmpireIconSaveManager.HERO_DECK_SIZE,
		"HERO DECK",
		season_filter)
	mods.game_context = DevCheats.Game.EMPIRE_ICON
	mods.game_id = &"empire_icon"
	_mods_instance = mods
	add_child(_mods_instance)
	_mods_instance.back_requested.connect(_on_mods_back)


func _on_mods_back() -> void:
	if _mods_instance != null:
		_mods_instance.queue_free()
		_mods_instance = null
	_show_main()


# ---------------------------------------------------------------------------
# Faction Editor (dev tool)
# ---------------------------------------------------------------------------

## Opens the Faction Editor as a full-screen sub-screen with three tabs (Faction Editor + Research
## Trees + the shared Card Editor), mirroring how Skirmish / Mods replace the menu rather than floating
## over it.
func _open_faction_editor() -> void:
	if _editor_instance != null:
		return
	_menu.visible = false
	if _setup != null:
		_setup.visible = false
	if _profile_bar != null:
		_profile_bar.visible = false
	var host := EditorTabHost.new()
	host.primary_editor = EIFactionEditor.new()
	host.primary_label = "FACTION EDITOR"
	# A sibling tab for authoring each faction's research tree (per building + level).
	host.extra_editors = [{"editor": EIResearchTreeEditor.new(), "label": "RESEARCH TREES"}]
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


## Hand-off target for the Faction Editor's "Edit in Card Editor" button: opens the shared Icons & Minions
## card editor (through this menu's ProfileBar) already focused on the given card.
func open_card_editor(card_id: StringName) -> void:
	if _profile_bar != null:
		_profile_bar.visible = true
		_profile_bar.open_editor(EditorNavBar.View.CARD_EDITOR, card_id)


# ---------------------------------------------------------------------------
# Launch
# ---------------------------------------------------------------------------

func _on_play_pressed() -> void:
	if is_instance_valid(_recovery_dialog) or is_instance_valid(_match_instance): return
	if not ProfileMgr.has_profile():
		_show_recovery_notice("Select a profile before starting an Empire skirmish.")
		return
	var loaded: Dictionary = Session.read_current()
	if int(loaded.get("error", FAILED)) != OK:
		_show_recovery_notice(str(loaded.get("message", "Empire recovery could not be read. Its files have been preserved.")))
		return
	if not bool(loaded.get("found", false)):
		_launch_new_match()
		return
	var valid: Dictionary = Session.validate_loaded(loaded)
	if not valid.ok:
		_show_recovery_notice(str(valid.error))
		return
	var dialog := StyledConfirmDialog.new()
	_recovery_dialog = dialog
	dialog.setup("Resume Empire skirmish?", "A saved skirmish is available for this profile. Resume it, or discard it and start with the current setup.", "Discard and Start", "Cancel")
	dialog.setup_alt("Resume")
	add_child(dialog)
	dialog.alt_chosen.connect(func() -> void:
		dialog.queue_free()
		_start_match({"recovery": loaded}))
	dialog.confirmed.connect(func() -> void:
		dialog.queue_free()
		var discarded: Dictionary = Session.discard(loaded)
		if int(discarded.get("error", FAILED)) == OK: _launch_new_match()
		else: _show_recovery_notice(str(discarded.get("message", "Empire recovery could not be discarded."))))
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup()

func _show_recovery_notice(message: String) -> void:
	var dialog := StyledConfirmDialog.new()
	_recovery_dialog = dialog
	dialog.setup("Empire recovery", message, "Close", "Close")
	add_child(dialog)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup()

func _launch_new_match() -> void:
	var player_faction: int = S25_GUILDS[clampi(_faction_opt.selected, 0, S25_GUILDS.size() - 1)]
	EmpireIconSaveManager.set_faction(player_faction)
	var maps: Array = EILibrary.maps()
	var m: Dictionary = maps[clampi(_map_opt.selected, 0, maps.size() - 1)]

	# Enemies = N distinct S25 guilds (≠ player), each with a random personality. N comes from the
	# Opponents selector; it's clamped to how many rival guilds actually exist.
	var enemy_pool: Array = S25_GUILDS.filter(func(g): return g != player_faction)
	enemy_pool.shuffle()
	var opponents: int = clampi(_opp_opt.get_selected_id() if _opp_opt != null else 1, 1, enemy_pool.size())
	var enemy_factions: Array = enemy_pool.slice(0, opponents)
	var ai_personalities: Array = []
	for _i in range(enemy_factions.size()):
		ai_personalities.append(randi() % 5)

	var config := {
		"map_id": m.get("id", &"ei_island_verdant"),
		"player_faction": player_faction,
		"enemy_factions": enemy_factions,
		"hero_deck": _resolve_hero_deck(player_faction),
		"ai_personalities": ai_personalities,
	}
	_start_match(config)


## Resolve the player's saved hero deck to CardDefinitions (filtered to the faction). The faction
## state auto-fills from the guild's rare/exotic icons if this is empty.
func _resolve_hero_deck(faction: int) -> Array:
	return EmpireIconSaveManager.resolve_roster().filter(func(card: CardDefinition) -> bool: return card.faction == faction)


func _start_match(config: Dictionary) -> void:
	var scene: PackedScene = load(MATCH_PATH)
	if scene == null:
		push_warning("EIMainController: could not load ei_match.tscn")
		return
	_menu.visible = false
	_setup.visible = false
	if _profile_bar != null:
		_profile_bar.visible = false
	_match_instance = scene.instantiate()
	add_child(_match_instance)
	_match_instance.match_finished.connect(_on_match_finished)
	_match_instance.setup_failed.connect(_on_match_setup_failed)
	_match_instance.setup(config)


func _on_match_setup_failed(message: String) -> void:
	if _match_instance != null:
		_match_instance.queue_free()
		_match_instance = null
	_show_setup()
	_show_recovery_notice(message)

func _on_match_finished(_map_id: StringName, _won: bool) -> void:
	if _match_instance != null:
		_match_instance.queue_free()
		_match_instance = null
	_show_main()


## Esc routing for a STANDALONE (title-screen) launch. Launched via change_scene_to_file there is no
## CyberGIRL in the tree to route Esc to handle_back() — that path only exists when this menu is
## pushed as a CyberGIRL layer (CyberGirlController calls get_active_layer().handle_back()). So a
## stray Esc did nothing: notably it left the player with no keyboard way to bring up the skirmish's
## pause menu. Feed ui_cancel through the SAME handle_back() (which delegates into the live match), and
## when nothing is open back out one level like the CyberGIRL would (pop_layer → the title screen).
## Gated on the CyberGIRL being absent so the hosted path never double-handles Esc.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel") or GameLayerMgr.cyber_girl_visible:
		return
	get_viewport().set_input_as_handled()
	if not handle_back():
		_confirm_exit_game()


## Esc/back hook from the CyberGIRL (and the standalone _unhandled_input above). Drills out the
## deepest open screen first; returns false only at the bare main menu so the caller pops the whole
## Empire Icon layer.
func handle_back() -> bool:
	if is_instance_valid(_recovery_dialog) and _recovery_dialog.visible:
		_recovery_dialog.queue_free()
		return true
	if is_instance_valid(_help_instance):
		_help_instance.queue_free()
		_help_instance = null
		return true
	if _match_instance != null:
		if _match_instance.has_method("handle_back"):
			return _match_instance.handle_back()
		return true
	# The tabbed Faction/Card Editor is a full-screen sub-screen; Esc closes it back to the menu.
	if _editor_instance != null:
		_editor_instance.request_close()
		return true
	# Let ESC dismiss an open bar overlay (shop / deck builder / profile prefs) first.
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
# Layout helpers (mirror td_main.tscn's Frame → Row → ContentColumn shape)
# ---------------------------------------------------------------------------

## Builds a centered content column inside a margined frame. Returns [frame, column]: the frame
## (MarginContainer) fills this PanelContainer and is the visibility toggle; the column holds content.
func _menu_frame() -> Array:
	var frame := MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_constant_override("margin_left", 48)
	frame.add_theme_constant_override("margin_right", 48)
	frame.add_theme_constant_override("margin_top", int(ProfileBar.BAR_BOTTOM + 16))
	frame.add_theme_constant_override("margin_bottom", 48)
	add_child(frame)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	frame.add_child(scroll)
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(row)

	var left_spacer := Control.new()
	left_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_spacer.size_flags_stretch_ratio = 1.0
	row.add_child(left_spacer)

	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.size_flags_stretch_ratio = 3.0
	column.add_theme_constant_override("separation", 12)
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


## Re-themes the main menu (background + plain buttons) from the empire_menu UITheme. The exit
## button and the transient setup screen keep their semantic styling.
func _on_theme_changed(context_id: StringName) -> void:
	if context_id == &"empire_menu":
		_apply_theme()


func _apply_theme() -> void:
	var t: UITheme = UIThemeMgr.get_theme(&"empire_menu")
	MenuStyle.apply_themed_background(self, t)
	for btn: Button in _main_buttons:
		if is_instance_valid(btn):
			MenuStyle.apply_button_theme(btn, t)
	# Title words (EMPIRE / ICON) restyle from the per-word title_word_<i> styles.
	for i: int in _title_words.size():
		if is_instance_valid(_title_words[i]):
			MenuStyle.apply_title_word_theme(_title_words[i], UIThemeMgr.get_text_style(&"empire_menu", StringName("title_word_%d" % i)))
	_resize_menu()


func _resize_menu() -> void:
	var heading_px: int = mini(108, maxi(32, int(size.x / 12.0)))
	for word: Label in _title_words:
		word.add_theme_font_size_override("font_size", heading_px)
	for button: Button in _main_buttons:
		button.add_theme_font_size_override("font_size", mini(48, maxi(24, int(size.x / 22.0))))


func _open_help() -> void:
	if is_instance_valid(_help_instance): return
	_help_instance = load("res://empire_icon/scripts/ui/ei_help_menu.gd").open_for(self)
