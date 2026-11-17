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
var _operative_picker: ImagePickerGrid
var _operative_preview: ImagePickerGrid
var _roster_screen: Control
var _options_screen: Control
var _match_options: Button
var _summary_title: Label
var _summary_map: Label
var _summary_rules: Label
var _summary_view: Label
var _roster_action: Button
var _options_body: VBoxContainer
var _view_buttons: Array[Button] = []
var _mode_buttons: Dictionary = {}
var _map_buttons: Dictionary = {}
var _mode_id: StringName = &"deathmatch"
var _map_id: StringName = IAMapLibrary.PROVING_GROUND_ID
var _view_mode := 0
var _start: Button
var _admission: Label
var _quickplay: Button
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
	var shell := preload("res://shared/ui/mini_game_menu_shell.gd").new()
	shell.preferred_width = 1100
	shell.width_ratio = 0.62
	shell.actions.hide()
	add_child(shell)
	var parts: Array = [shell, shell.body]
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

	_main_buttons = preload("res://shared/ui/mini_game_primary_menu.gd").populate(column, &"arena_menu",
		func() -> void: preload("res://shared/ui/mini_game_mode_placeholder.gd").open_for(self, "Icon Arena", "CAMPAIGN", &"arena_menu"),
		_show_setup,
		func() -> void: preload("res://shared/ui/mini_game_mode_placeholder.gd").open_for(self, "Icon Arena", "MULTIPLAYER", &"arena_menu"),
		_show_mods)
	_quickplay = _main_buttons[1]


# ---------------------------------------------------------------------------
# Play setup (mode + map → bootstrap)
# ---------------------------------------------------------------------------

func _build_setup_screen() -> void:
	var parts := _menu_frame()
	_setup = parts[0]
	_setup.preferred_width = 1240
	_setup._fit()
	var column: VBoxContainer = parts[1]
	column.add_child(_setup_label("QUICK PLAY", UITextStandard.Role.DISPLAY))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 32)
	column.add_child(row)
	var operative := VBoxContainer.new()
	operative.custom_minimum_size.x = 420
	operative.add_theme_constant_override("separation", 16)
	row.add_child(operative)
	operative.add_child(_setup_label("OPERATIVE", UITextStandard.Role.HEADER))
	_operative_preview = preload("res://icon_arena/scripts/ui/ia_choice_picker.gd").new()
	_operative_preview.fixed_tile_height = 350
	_operative_preview.stretch_single = true
	operative.add_child(_operative_preview)
	_operative_preview.image_selected.connect(func(_id: String) -> void: _show_operatives())
	_roster_action = _setup_action("CHANGE OPERATIVE", _show_operatives)
	operative.add_child(_roster_action)
	var summary := VBoxContainer.new()
	summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.add_theme_constant_override("separation", 14)
	row.add_child(summary)
	summary.add_child(_setup_label("SOLO MATCH", UITextStandard.Role.HEADER))
	_summary_title = _setup_label("Deathmatch", UITextStandard.Role.DISPLAY)
	summary.add_child(_summary_title)
	_summary_map = _setup_label("", UITextStandard.Role.SUBTITLE)
	summary.add_child(_summary_map)
	_summary_rules = _setup_label("", UITextStandard.Role.BODY)
	summary.add_child(_summary_rules)
	_summary_view = _setup_label("", UITextStandard.Role.BODY)
	summary.add_child(_summary_view)
	_match_options = _setup_action("MATCH OPTIONS", _show_options)
	summary.add_child(_match_options)
	var help := _setup_action("CONTROLS", func() -> void: load("res://icon_arena/scripts/ui/ia_help_menu.gd").open_for(self))
	summary.add_child(help)
	_admission = _setup_label("", UITextStandard.Role.BODY)
	column.add_child(_admission)
	_setup.actions.add_child(_setup_action("BACK", _show_main))
	_start = _setup_action("START", _on_deploy_pressed)
	_start.configure({"accent": MenuStyle.DEV_TOOL_GREEN, "min_height": 80, "font_size": 36})
	_setup.actions.add_child(_start)

	parts = _menu_frame()
	_roster_screen = parts[0]
	_roster_screen.preferred_width = 1536
	_roster_screen._fit()
	column = parts[1]
	column.add_child(_setup_label("CHOOSE OPERATIVE", UITextStandard.Role.DISPLAY))
	_operative_picker = preload("res://icon_arena/scripts/ui/ia_choice_picker.gd").new()
	_operative_picker.fit_columns = 4
	_operative_picker.art_height = 152
	_operative_picker.max_tile_height = 348
	column.add_child(_operative_picker)
	_operative_picker.image_selected.connect(func(_id: String) -> void: _refresh_admission(); _return_to_setup(_roster_action))
	_roster_screen.actions.add_child(_setup_action("BACK", func() -> void: _return_to_setup(_roster_action)))
	_roster_screen.actions.add_child(_setup_action("SQUAD ROSTER", func() -> void: _profile_bar.open_editor(EditorNavBar.View.DECK_BUILDER)))
	_roster_screen.hide()

	parts = _menu_frame()
	_options_screen = parts[0]
	_options_screen.preferred_width = 1000
	_options_screen._fit()
	_options_body = parts[1]
	_options_screen.actions.add_child(_setup_action("DONE", func() -> void: _return_to_setup(_match_options)))
	_options_screen.hide()
	_refresh_operatives()

func _setup_label(value: String, role: UITextStandard.Role) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Menu text has a larger authored role size than dense editor text; the shared
	# binding still owns short-window/handheld compensation and theme updates.
	var base := 28 if role == UITextStandard.Role.BODY else 32 if role == UITextStandard.Role.SUBTITLE else 24 if role == UITextStandard.Role.HEADER else 48
	UITextStandard.attach(label, role, {"context": &"arena_menu", "base_size": base})
	return label

func _setup_action(label: String, action: Callable) -> MenuActionButton:
	return MenuActionButton.make(label, action, {"context": &"arena_menu", "font_size": 28, "min_height": 72, "max_label_width": 800})

func _choice(id: String, label: String, card_id: StringName = &"") -> AssetEntry:
	var entry := AssetEntry.new()
	entry.path = id
	entry.name = label
	entry.card_id = card_id
	return entry

func _refresh_operatives() -> void:
	if _operative_picker == null: return
	var choices: Array[AssetEntry] = []
	for card: CardDefinition in IconArenaSaveManager.resolve_roster():
		choices.append(_choice(String(card.id), card.card_name, card.id))
	_operative_picker.set_choices(choices)
	_refresh_admission()

func _selected_operative() -> StringName:
	return _operative_picker.selected_id() if _operative_picker != null else &""

func _refresh_admission() -> void:
	if _start == null or _operative_picker == null: return
	var maps := IAMapLibrary.get_maps()
	if not maps.any(func(m: IAMapDef) -> bool: return m.id == _map_id):
		_map_id = maps[0].id if not maps.is_empty() else &""
	if not _mode_id in IAModeRegistry.mode_ids(): _mode_id = &"deathmatch"
	_start.disabled = _selected_operative() == &"" or _map_id == &""
	var selected: Array[AssetEntry] = []
	for entry: AssetEntry in _operative_picker.entries:
		if entry.path == String(_selected_operative()): selected.append(entry)
	_operative_preview.set_choices(selected)
	_roster_action.text = "CHANGE OPERATIVE" if not selected.is_empty() else "CHOOSE OPERATIVE"
	_summary_title.text = IAModeRegistry.display_name(_mode_id)
	var map := IAMapLibrary.get_map_def(_map_id)
	_summary_map.text = map.display_name if map != null else "No arena available"
	var bots := maxi(1, IAMapLibrary.opponent_spawns(map).size()) if map != null else 0
	_summary_rules.text = "%d AI opponents\n10 kills to win · 5-minute limit" % bots if _mode_id == &"deathmatch" else "%d AI opponents\nPractice only · No progression\nLeave the match through Pause" % bots
	_summary_view.text = "Third-person camera" if _view_mode == 0 else "First-person camera"
	_admission.text = "Choose an owned Season 25 Icon in Squad Roster before starting." if _selected_operative() == &"" else "No arena is available." if _map_id == &"" else "Walk over glowing weapon pickups to collect abilities."

func _selected_mode_id() -> StringName:
	return _mode_id

func _show_operatives() -> void:
	_setup.hide()
	_roster_screen.show()
	_operative_picker.focus_selected.call_deferred()
	if _operative_picker.entries.is_empty(): _roster_screen.actions.get_child(1).grab_focus.call_deferred()

func _show_options() -> void:
	for child: Node in _options_body.get_children():
		_options_body.remove_child(child)
		child.queue_free()
	_mode_buttons.clear()
	_map_buttons.clear()
	_view_buttons.clear()
	_options_body.add_child(_setup_label("MATCH OPTIONS", UITextStandard.Role.DISPLAY))
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 24)
	_options_body.add_child(columns)
	var choices := VBoxContainer.new()
	choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choices.add_theme_constant_override("separation", 12)
	columns.add_child(choices)
	var modes := VBoxContainer.new()
	modes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	modes.add_theme_constant_override("separation", 12)
	columns.add_child(modes)
	choices.add_child(_setup_label("CAMERA", UITextStandard.Role.HEADER))
	for value: int in 2:
		var button := _setup_action("THIRD PERSON" if value == 0 else "FIRST PERSON", func() -> void: _select_view(value))
		choices.add_child(button)
		_view_buttons.append(button)
	choices.add_child(_setup_label("ARENA", UITextStandard.Role.HEADER))
	_add_arena_choices(choices)
	modes.add_child(_setup_label("MODE", UITextStandard.Role.HEADER))
	var deathmatch := _setup_action("DEATHMATCH", func() -> void: _mode_id = &"deathmatch"; _refresh_option_states())
	modes.add_child(deathmatch)
	_mode_buttons[&"deathmatch"] = deathmatch
	var practice := VBoxContainer.new()
	practice.add_theme_constant_override("separation", 12)
	var practice_toggle := _setup_action("PRACTICE MODES", func() -> void: practice.visible = not practice.visible)
	modes.add_child(practice_toggle)
	modes.add_child(practice)
	practice.add_child(_setup_label("Prototype modes have no match victory or progression. Exit through Pause.", UITextStandard.Role.BODY))
	for id: StringName in IAModeRegistry.mode_ids():
		if id == &"deathmatch": continue
		var button := _setup_action(IAModeRegistry.display_name(id), func() -> void: _mode_id = id; _refresh_option_states())
		practice.add_child(button)
		_mode_buttons[id] = button
	practice.visible = _mode_id != &"deathmatch"
	_refresh_option_states()
	_setup.hide()
	_options_screen.show()
	_view_buttons[_view_mode].grab_focus.call_deferred()

func _add_arena_choices(parent: VBoxContainer) -> void:
	var maps := IAMapLibrary.get_maps()
	if maps.size() > 3:
		var picker := ThemedDropdown.make(&"arena_menu")
		picker.custom_minimum_size.y = 72
		for map: IAMapDef in maps:
			picker.add_item(map.display_name)
			if map.id == _map_id:
				picker.select(picker.item_count - 1)
		picker.item_selected.connect(func(index: int) -> void: _map_id = maps[index].id; _refresh_option_states())
		parent.add_child(picker)
		return
	for map: IAMapDef in maps:
		if maps.size() == 1:
			parent.add_child(_setup_label(map.display_name, UITextStandard.Role.SUBTITLE))
		else:
			var button := _setup_action(map.display_name, func() -> void: _map_id = map.id; _refresh_option_states())
			parent.add_child(button)
			_map_buttons[map.id] = button

func _select_view(value: int) -> void:
	_view_mode = clampi(value, 0, 1)
	_refresh_option_states()

func _refresh_option_states() -> void:
	for value: int in _view_buttons.size(): _option_state(_view_buttons[value], _view_mode == value)
	for id: StringName in _mode_buttons: _option_state(_mode_buttons[id], _mode_id == id)
	for id: StringName in _map_buttons: _option_state(_map_buttons[id], _map_id == id)
	_refresh_admission()

func _option_state(button: MenuActionButton, selected: bool) -> void:
	button.toggle_mode = true
	button.set_pressed_no_signal(selected)
	button.configure({"accent": MenuStyle.ACTIVE_TAB_GOLD if selected else Color.WHITE})

func _return_to_setup(focus: Control) -> void:
	_roster_screen.hide()
	_options_screen.hide()
	_setup.show()
	_refresh_admission()
	focus.grab_focus.call_deferred()


# ---------------------------------------------------------------------------
# Screen switching
# ---------------------------------------------------------------------------

func _show_main() -> void:
	_roster_screen.hide()
	_options_screen.hide()
	_menu.visible = true
	_setup.visible = false
	if _quickplay != null: _quickplay.grab_focus.call_deferred()
	if _profile_bar != null:
		_profile_bar.visible = true


func _show_setup() -> void:
	_refresh_operatives()
	_roster_screen.hide()
	_options_screen.hide()
	(_roster_action if _start.disabled else _start).grab_focus.call_deferred()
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
	_main_buttons.back().grab_focus.call_deferred()


func _on_deploy_pressed() -> void:
	if _match_instance != null:
		return
	_refresh_admission()
	if _start.disabled: return
	var cfg := {"mode_id": _selected_mode_id(), "map_id": _selected_map_id(), "operative_id": _selected_operative(), "view_mode": _view_mode}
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


## Stable map identity shared by the ready screen, options and admission.
func _selected_map_id() -> StringName:
	return _map_id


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
	# A map may have been authored — refresh the ready summary.
	_refresh_admission()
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
	if _roster_screen != null and _roster_screen.visible:
		_return_to_setup(_roster_action)
		return true
	if _options_screen != null and _options_screen.visible:
		_return_to_setup(_match_options)
		return true
	if _setup != null and _setup.visible:
		_show_main()
		return true
	return false


# ---------------------------------------------------------------------------
# Layout helpers (mirror EIMainController's Frame → Row → ContentColumn shape)
# ---------------------------------------------------------------------------

func _menu_frame() -> Array:
	var shell := preload("res://shared/ui/mini_game_menu_shell.gd").new(false)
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
