## Arena title and Quick Play host. Shared menu geometry/styles own presentation;
## this controller owns stable selections, admission and deepest-first navigation.
class_name IAMainController
extends PanelContainer

## Game modes Icon Arena ships (display order matches IAModeRegistry.mode_ids()).
const MODES: Array[String] = ["Deathmatch", "Capture the Flag (Prototype)", "Control (Prototype)"]

## The match scene PLAY instantiates (mirrors EIMainController.MATCH_PATH).
const MATCH_PATH: String = "res://icon_arena/scenes/ia_match.tscn"

var season_filter: Array = [Constants.Season.S25]
var context: Dictionary = {}

var _menu: Control = null
var _setup: Control = null
var _operative_name: Label
var _operative_opt: OptionButton
var _view_opt: OptionButton
var _start: Button
var _admission: Label
var _quickplay: Button
var _mode_opt: OptionButton = null
var _map_opt: OptionButton = null
var _profile_bar: ProfileBar = null
var _mods_instance: Control = null
## The live match instance (IAMatchController) while a match is running; null otherwise.
var _match_instance: Node = null
## The full-screen tabbed Map/Card Editor (EditorTabHost) while open; null otherwise.
var _editor_instance: Control = null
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
	IconArenaSaveManager.roster_changed.connect(func(_ids: Array) -> void: _refresh_operatives())
	_show_main()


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
	dialog.setup("Leave Icon Arena?", "Your roster and progress are already saved.", "Leave", "Stay")
	dialog.confirmed.connect(func() -> void: GameLayerMgr.pop_layer())
	add_child(dialog)
	dialog.popup()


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

	var play_btn := _menu_button("QUICK PLAY")
	_quickplay = play_btn
	play_btn.configure({"accent": MenuStyle.QUICK_PLAY_SILVER})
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

	var editor_btn := _menu_button("MAP EDITOR")
	editor_btn.configure({"accent": MenuStyle.DEV_TOOL_GREEN})
	editor_btn.pressed.connect(_open_map_editor)
	column.add_child(editor_btn)
	_main_buttons.append(editor_btn)

	var help_btn := _menu_button("HELP")
	help_btn.pressed.connect(func() -> void: load("res://icon_arena/scripts/ui/ia_help_menu.gd").open_for(self))
	column.add_child(help_btn)
	_main_buttons.append(help_btn)

	var exit_btn := _menu_button("EXIT")
	MenuStyle.style_exit_button(exit_btn)
	exit_btn.pressed.connect(_confirm_exit_game)
	column.add_child(exit_btn)




# ---------------------------------------------------------------------------
# Play setup (mode + map → bootstrap)
# ---------------------------------------------------------------------------

func _build_setup_screen() -> void:
	var parts := _menu_frame()
	_setup = parts[0]
	var column: VBoxContainer = parts[1]
	var title := Label.new()
	title.text = "QUICK PLAY"
	UITextStandard.attach(title, UITextStandard.Role.TITLE, {"context": &"arena_menu", "base_size": 44})
	column.add_child(title)
	_operative_opt = ThemedDropdown.make(&"arena_menu")
	column.add_child(_labeled_row("Operative", _operative_opt))
	_operative_name = Label.new()
	_operative_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITextStandard.attach(_operative_name, UITextStandard.Role.BODY, {"context": &"arena_menu", "base_size": 22})
	column.add_child(_operative_name)
	_operative_opt.resized.connect(_refresh_admission)
	column.add_child(_labeled_row("Mode", _make_mode_option()))
	column.add_child(_labeled_row("Map", _make_map_option()))
	_view_opt = ThemedDropdown.make(&"arena_menu")
	_view_opt.add_item("Third-person", 0)
	_view_opt.add_item("First-person", 1)
	column.add_child(_labeled_row("View", _view_opt))
	_admission = Label.new()
	_admission.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UITextStandard.attach(_admission, UITextStandard.Role.BODY, {"context": &"arena_menu", "base_size": 22})
	column.add_child(_admission)
	var roster := MenuActionButton.make("SQUAD ROSTER", func() -> void: _profile_bar.open_editor(EditorNavBar.View.DECK_BUILDER), {"context": &"arena_menu"})
	column.add_child(roster)
	_start = MenuActionButton.make("START", _on_deploy_pressed, {"context": &"arena_menu"})
	_start.configure({"accent": MenuStyle.QUICK_PLAY_SILVER})
	_setup.actions.add_child(_start)
	_setup.actions.add_child(MenuActionButton.make("BACK", _show_main, {"context": &"arena_menu"}))
	_mode_opt.item_selected.connect(func(_i: int) -> void: _refresh_admission())
	_map_opt.item_selected.connect(func(_i: int) -> void: _refresh_admission())
	_operative_opt.item_selected.connect(func(_i: int) -> void: _refresh_admission())
	_refresh_operatives()

func _refresh_operatives() -> void:
	if _operative_opt == null: return
	var selected := _selected_operative()
	_operative_opt.clear()
	for card: CardDefinition in IconArenaSaveManager.resolve_roster():
		_operative_opt.add_item(card.card_name)
		_operative_opt.set_item_metadata(_operative_opt.item_count - 1, card.id)
		if card.id == selected: _operative_opt.selected = _operative_opt.item_count - 1
	_refresh_admission()

func _selected_operative() -> StringName:
	return StringName(_operative_opt.get_item_metadata(_operative_opt.selected)) if _operative_opt != null and _operative_opt.selected >= 0 else &""

func _refresh_admission() -> void:
	if _start == null: return
	_operative_name.text = _operative_opt.get_item_text(_operative_opt.selected) if _operative_opt.selected >= 0 else ""
	var name_width := _operative_opt.get_theme_font("font").get_string_size(_operative_name.text, HORIZONTAL_ALIGNMENT_LEFT, -1, _operative_opt.get_theme_font_size("font_size")).x
	_operative_name.visible = name_width > maxf(0, _operative_opt.size.x - 48)
	_start.disabled = _selected_operative() == &"" or _map_opt.item_count == 0
	if _start.disabled:
		_admission.text = "Choose an owned Season 25 Icon in Squad Roster before starting."
	else:
		var selected_map := IAMapLibrary.get_map_def(_selected_map_id())
		var bots := maxi(1, selected_map.spawns.size() - 1) if selected_map != null else 0
		_admission.text = "%d AI opponents · First to 10 kills · Five-minute limit. Walk over ability orbs to collect weapons." % bots if _selected_mode_id() == &"deathmatch" else "Prototype mode · Practice only · Exit through Pause."



func _make_mode_option() -> OptionButton:
	_mode_opt = ThemedDropdown.make(&"arena_menu")
	_populate_mode_option()
	return _mode_opt

func _selected_mode_id() -> StringName:
	return StringName(_mode_opt.get_item_metadata(_mode_opt.selected)) if _mode_opt != null and _mode_opt.selected >= 0 else &"deathmatch"

func _populate_mode_option() -> void:
	var previous := _selected_mode_id()
	_mode_opt.clear()
	for id: StringName in IAModeRegistry.mode_ids():
		_mode_opt.add_item(IAModeRegistry.display_name(id))
		_mode_opt.set_item_metadata(_mode_opt.item_count - 1, id)
		if id == previous: _mode_opt.selected = _mode_opt.item_count - 1


func _make_map_option() -> OptionButton:
	_map_opt = ThemedDropdown.make(&"arena_menu")
	_populate_map_option()
	return _map_opt


## Fill the map dropdown from IAMapLibrary (each item carries its map id as metadata). Called on build
## and again after the editor closes so a freshly authored map appears.
func _populate_map_option() -> void:
	if _map_opt == null:
		return
	var previous := _selected_map_id()
	_map_opt.clear()
	for m: IAMapDef in IAMapLibrary.get_maps():
		_map_opt.add_item(m.display_name)
		_map_opt.set_item_metadata(_map_opt.item_count - 1, m.id)
	if _map_opt.item_count > 0:
		_map_opt.selected = 0
		for i: int in _map_opt.item_count:
			if StringName(_map_opt.get_item_metadata(i)) == previous: _map_opt.selected = i


# ---------------------------------------------------------------------------
# Screen switching
# ---------------------------------------------------------------------------

func _show_main() -> void:
	_menu.visible = true
	_setup.visible = false
	if _quickplay != null: _quickplay.grab_focus.call_deferred()
	if _profile_bar != null:
		_profile_bar.visible = true


func _show_setup() -> void:
	_populate_mode_option()
	_populate_map_option()
	_refresh_operatives()
	_operative_opt.grab_focus.call_deferred()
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
# Launch the match
# ---------------------------------------------------------------------------

## DEPLOY: launch the real IAMatchController with the selected mode + map (mirrors EI's _start_match).
func _on_deploy_pressed() -> void:
	if _match_instance != null:
		return
	_refresh_admission()
	if _start.disabled: return
	var cfg := {"mode_id": _selected_mode_id(), "map_id": _selected_map_id(), "operative_id": _selected_operative(), "view_mode": _view_opt.selected}
	var admission_error := IAMatchController.admission_error(cfg)
	if admission_error != "":
		_admission.text = admission_error
		return
	var scene: PackedScene = load(MATCH_PATH)
	if scene == null:
		push_warning("IAMainController: could not load ia_match.tscn")
		return
	_menu.visible = false
	_setup.visible = false
	if _profile_bar != null:
		_profile_bar.visible = false
	_match_instance = scene.instantiate()
	add_child(_match_instance)
	_match_instance.match_finished.connect(_on_match_finished)
	_match_instance.setup_failed.connect(func(reason: String) -> void:
		_match_instance.queue_free()
		_match_instance = null
		_show_setup()
		_admission.text = reason)
	_match_instance.setup(cfg)


## The map id selected in the setup dropdown (falls back to the library default).
func _selected_map_id() -> StringName:
	if _map_opt != null and _map_opt.selected >= 0:
		return StringName(_map_opt.get_item_metadata(_map_opt.selected))
	var def: IAMapDef = IAMapLibrary.default_map()
	return def.id if def != null else IAMapLibrary.PROVING_GROUND_ID


func _on_match_finished(map_id: StringName, won: bool) -> void:
	if _match_instance != null:
		_match_instance.queue_free()
		_match_instance = null
	_show_main()


# ---------------------------------------------------------------------------
# Map editor (full-screen tabbed sub-screen, mirrors TD / EI)
# ---------------------------------------------------------------------------

## Opens the Map Editor as a full-screen sub-screen with two tabs (Map Editor + the shared Card
## Editor), replacing the menu like the other sub-screens do.
func _open_map_editor() -> void:
	if _editor_instance != null:
		return
	_menu.visible = false
	_setup.visible = false
	if _profile_bar != null:
		_profile_bar.visible = false
	var host := EditorTabHost.new()
	host.primary_editor = IAMapEditor.new()
	host.primary_label = "MAP EDITOR"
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
	# A map may have been authored — refresh the setup dropdown so it shows up.
	_populate_map_option()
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
## the bare main menu so the caller pops the whole Icon Arena layer.
func handle_back() -> bool:
	# A live match owns its own Esc / pause flow (delegate; it leaves via match_finished, not here).
	if _match_instance != null:
		if _match_instance.has_method("handle_back"):
			return _match_instance.handle_back()
		return true
	# The tabbed Map/Card Editor is a full-screen sub-screen; Esc closes it back to the menu.
	if _editor_instance != null:
		_editor_instance.request_close()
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
	UITextStandard.attach(l, UITextStandard.Role.BODY, {"context": &"arena_menu", "base_size": 22})
	l.add_theme_color_override("font_color", Color.WHITE)
	row.add_child(l)
	control.custom_minimum_size = Vector2(320, 56)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row


## Builds a centered content column inside a margined frame. Returns [frame, column].
func _menu_frame() -> Array:
	var shell := preload("res://shared/ui/mini_game_menu_shell.gd").new()
	add_child(shell)
	return [shell, shell.body]

func _menu_button(text: String) -> Button:
	return MenuActionButton.make(text, Callable(), {"context": &"arena_menu", "min_height": 64, "font_size": 30})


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
