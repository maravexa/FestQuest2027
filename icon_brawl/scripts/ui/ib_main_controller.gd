## Icon Brawl entry menu. Shared profile and shop UI edits favorites; match selectors use unlocks.
class_name IBMainController
extends PanelContainer

## The Phase-3 match scene (a bare Control + IBMatchController; the world is built in code).
const MATCH_PATH: String = "res://icon_brawl/scenes/ib_match.tscn"
const Roster = preload("res://icon_brawl/data/ib_fighter_roster.gd")
const LanSession = preload("res://icon_brawl/scripts/net/ib_lan_session.gd")
const LAN_BROWSER_PATH := "res://icon_brawl/scripts/ui/ib_lan_lobby.gd"
const AudioPresentation = preload("res://icon_brawl/scripts/render/ib_audio_presenter.gd")

var _return_music: StringName

var _lan: LanSession
var _lan_lobby: Control
var _campaign: Control

var season_filter: Array = [Constants.Season.S25]
var context: Dictionary = {}

var _menu: Control = null
var _setup: Control = null
var _stage_opt: OptionButton = null
var _fighter_picker: VBoxContainer
var _opponent_picker: VBoxContainer
var _fighter_id: StringName = &""
var _opponent_id: StringName = &""
const PLAYER_COLOR := Color("55aaff")
const OPPONENT_COLOR := Color("ff8855")
var _player_build: OptionButton
var _build_pages: Array[int]=[0,0]
var _foe_build: OptionButton
var _rules_opt: OptionButton
var _local_versus := false
var _setup_title: Label
var _local_hint: Label
var _seat_headings: Array[Label] = []
var _ai_opt: OptionButton
var _fight_button: Button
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
	_return_music = AudioMgr.current_music()
	AudioPresentation.register_music()
	AudioMgr.play_music(AudioPresentation.MENU)
	MenuStyle.apply_black_background(self)
	_lan = LanSession.new()
	_lan.name = "BrawlLAN"
	add_child(_lan)
	_lan.launch_requested.connect(_start_match)
	_build_main_menu()
	_build_setup_screen()
	_setup.visible = false
	_profile_bar = _make_profile_bar()
	add_child(_profile_bar)

	UIThemeMgr.theme_changed.connect(_on_theme_changed)
	_apply_theme()
	Input.joy_connection_changed.connect(_on_local_pad_connection)
	CardCollectionMgr.collection_reloaded.connect(_refresh_open_fighter_choices)
	CardCollectionMgr.card_added.connect(func(_id: StringName, _source: String) -> void: _refresh_open_fighter_choices())
	CardCollectionMgr.card_removed.connect(func(_id: StringName) -> void: _refresh_open_fighter_choices())


func _exit_tree() -> void:
	if AudioMgr.current_music() not in [AudioPresentation.MENU, AudioPresentation.MATCH]:
		return
	if _return_music.is_empty():
		AudioMgr.stop_music()
	else:
		AudioMgr.play_music(_return_music)


func setup(ctx: Dictionary) -> void:
	context = ctx
	if ctx.has("season_filter"):
		season_filter = ctx["season_filter"]


## Reuse the shared card browser and profile editor for the player's fighter favorites.
func _make_profile_bar() -> ProfileBar:
	var bar := ProfileBar.new()
	bar.configure_roster(
		IconBrawlSaveManager.get_favorites,
		IconBrawlSaveManager.set_favorites,
		IconBrawlSaveManager.DECK_SIZE,
		"FAVORITE FIGHTERS",
		season_filter)
	bar.roster_favorites = true
	bar.editor_closed.connect(_refresh_open_fighter_choices)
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
	if GameLayerMgr.standalone_return_scene == "res://icons_mini/scenes/mini_main.tscn":
		GameLayerMgr.pop_layer()
		return
	var dialog: StyledConfirmDialog = StyledConfirmDialog.new()
	dialog.setup("Leave Icon Brawl?", "Your favorites and progress are already saved.", "Leave", "Stay")
	dialog.confirmed.connect(func() -> void: GameLayerMgr.pop_layer())
	add_child(dialog)
	dialog.popup()


# ---------------------------------------------------------------------------
# Main menu (PLAY / MODS / STAGE EDITOR / EXIT)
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
	# ICON in Icons & Minions purple/gold, BRAWL in orange — matches UIThemeMgr.TITLE_WORDS[&"brawl_menu"].
	MenuStyle.style_heading_word(icon_word, "ICON", Color("#8E44AD"), MenuStyle.COIN_GOLD, 16, 108)
	title_row.add_child(icon_word)
	var brawl_word := Label.new()
	MenuStyle.style_heading_word(brawl_word, "BRAWL", Color("#E67E22"), Color.WHITE, 16, 108)
	title_row.add_child(brawl_word)
	# Left-to-right order must match UIThemeMgr.TITLE_WORDS[&"brawl_menu"] (title_word_0..1).
	_title_words.assign([icon_word, brawl_word])

	_main_buttons = preload("res://shared/ui/mini_game_primary_menu.gd").populate(column, &"brawl_menu",
		_show_campaign,
		_show_setup,
		_show_lan,
		_show_mods)


# ---------------------------------------------------------------------------
# Play setup (stage → bootstrap)
# ---------------------------------------------------------------------------

func _build_setup_screen() -> void:
	var parts := _menu_frame()
	_setup = parts[0]
	var column: VBoxContainer = parts[1]
	column.size_flags_stretch_ratio = 8.0

	var title := Label.new()
	_setup_title = title
	MenuStyle.style_heading(title, "BRAWL", 72)
	column.add_child(title)
	column.add_theme_constant_override("separation", 10)
	column.add_child(_labeled_row("Stage", _make_stage_option()))
	var seats := HBoxContainer.new()
	seats.size_flags_vertical = Control.SIZE_EXPAND_FILL
	seats.add_theme_constant_override("separation", 24)
	column.add_child(seats)
	_fighter_picker = _make_fighter_picker("PLAYER", PLAYER_COLOR, true, seats)
	_opponent_picker = _make_fighter_picker("OPPONENT", OPPONENT_COLOR, false, seats)
	_player_build = ThemedDropdown.make(&"brawl_menu")
	_foe_build = ThemedDropdown.make(&"brawl_menu")
	_player_build.item_selected.connect(_select_build_page.bind(0))
	_foe_build.item_selected.connect(_select_build_page.bind(1))
	_player_build.custom_minimum_size.y=44;_foe_build.custom_minimum_size.y=44
	_fighter_picker.get_parent().add_child(_player_build)
	_opponent_picker.get_parent().add_child(_foe_build)
	_rules_opt = ThemedDropdown.make(&"brawl_menu")
	for label: String in ["Standard · 3 stocks · 3 minutes", "Quick · 1 stock · 1 minute", "Training · unlimited"]:
		_rules_opt.add_item(label)
	column.add_child(_labeled_row("Rules", _rules_opt))
	_ai_opt = ThemedDropdown.make(&"brawl_menu")
	for label: String in ["Easy", "Normal", "Hard", "Expert"]: _ai_opt.add_item(label)
	_ai_opt.selected = 1
	column.add_child(_labeled_row("AI", _ai_opt))

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 24)
	column.add_child(buttons)

	var play := Button.new()
	_fight_button = play
	play.text = "FIGHT"
	MenuStyle.style_menu_button(play, 26, 240, 60)
	MenuStyle.style_start_button(play)
	play.pressed.connect(_on_fight_pressed)
	buttons.add_child(play)
	_local_hint = Label.new()
	_local_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITextStandard.attach(_local_hint, UITextStandard.Role.BODY, {"context": &"brawl_menu"})
	column.add_child(_local_hint)
	_local_hint.hide()



func _make_fighter_picker(title: String, color: Color, player: bool, parent: Control) -> VBoxContainer:
	var seat := VBoxContainer.new()
	seat.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(seat)
	var heading := Label.new()
	heading.text = title
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITextStandard.attach(heading, UITextStandard.Role.SUBTITLE, {"context": &"brawl_menu", "keep_color": true})
	heading.add_theme_color_override("font_color", color)
	seat.add_child(heading)
	_seat_headings.append(heading)
	var picker = load("res://icon_brawl/scripts/ui/ib_fighter_picker.gd").new()
	picker.configure_catalog("", false, false)
	picker.size_flags_vertical = Control.SIZE_EXPAND_FILL
	seat.add_child(picker)
	picker._search.placeholder_text = "Search fighters…"
	picker._search.hide()
	picker.footer.hide()
	picker.entry_picked.connect(func(entry: Dictionary) -> void:
		if player: _fighter_id = StringName(entry.key)
		else: _opponent_id = StringName(entry.key)
		picker.set_selection(str(entry.key))
		_style_fighter_selection(picker, color)
		_refresh_build_choices())
	picker.tiles_rebuilt.connect(_style_fighter_selection.bind(picker, color))
	return picker

func _style_fighter_selection(picker: VBoxContainer, color: Color) -> void:
	for tile: Button in picker.get_visible_entry_buttons():
		var selected: bool = str(tile.get_meta("entry").key) == picker.current_key
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.05, 0.06, 0.09)
		style.border_color = color if selected else Color(0.25, 0.27, 0.3)
		style.set_border_width_all(7 if selected else 2)
		tile.add_theme_stylebox_override("normal", style)
		var focused := style.duplicate() as StyleBoxFlat
		focused.bg_color = Color.TRANSPARENT
		focused.border_color = color.lightened(0.4)
		focused.set_border_width_all(3)
		tile.add_theme_stylebox_override("focus", focused)
		# Keep the seat border visible around the art inset, including hover/press.
		for state: String in ["hover", "pressed"]:
			tile.add_theme_stylebox_override(state, style)
		var picture: TextureRect = tile.get_child(0)
		picture.offset_left = 8; picture.offset_top = 8
		picture.offset_right = -8; picture.offset_bottom = -8

func _refresh_open_fighter_choices() -> void:
	if is_queued_for_deletion():
		return
	if _setup.visible:
		_refresh_fighter_choices()
		_refresh_local_setup()
	if is_instance_valid(_campaign):
		_campaign.set_fighters(_fighter_entries(IconBrawlSaveManager.unlocked_fighters()))
	if is_instance_valid(_lan_lobby):
		_lan_lobby.set_fighters(_lan_fighter_entries())


func _refresh_fighter_choices() -> void:
	var roster := IconBrawlSaveManager.unlocked_fighters()
	var ids: Array[StringName] = []
	for card: CardDefinition in roster:
		ids.append(card.id)
	var entries := _fighter_entries(roster)
	if _fighter_id not in ids: _fighter_id = ids[0] if not ids.is_empty() else &""
	if _opponent_id not in ids: _opponent_id = ids[mini(1, ids.size()-1)] if not ids.is_empty() else &""
	_fighter_picker.current_key = str(_fighter_id)
	_opponent_picker.current_key = str(_opponent_id)
	_fighter_picker.set_entries(entries, true)
	_opponent_picker.set_entries(entries, true)
	_refresh_build_choices()
	_fight_button.disabled = ids.is_empty()
	_fight_button.text = "FIGHT" if not ids.is_empty() else "UNLOCK FIGHTERS IN THE SHOP"


func _fighter_entries(roster: Array[CardDefinition]) -> Array:
	var entries: Array = []
	for card: CardDefinition in roster:
		# Detached one-card display decks reuse Quickplay art loading and controller navigation.
		var display := DeckDefinition.new()
		display.deck_name = card.card_name
		display.card_ids = [card.id]
		display.profile_card_id = card.id
		display.set_meta("use_local_portrait", true)
		entries.append({"key": str(card.id), "deck": display, "label": card.card_name,
			"group_key": -1, "group_label": "Fighters", "seasons": [card.season]})
	return entries


func _select_build_page(index: int, seat: int) -> void:
	var field: OptionButton=[_player_build,_foe_build][seat]
	var data: Variant=field.get_item_metadata(index)
	if data is Dictionary:
		_build_pages[seat]=int(data.page)
		_refresh_build_choices()

func _refresh_build_choices() -> void:
	if _player_build==null or _foe_build==null:return
	var library=preload("res://icon_brawl/data/ib_fighter_library.gd")
	var definitions: Array[Dictionary]=library.definitions()
	for seat: int in 2:
		var field: OptionButton=[_player_build,_foe_build][seat]
		var card_id: StringName=[_fighter_id,_opponent_id][seat]
		var previous: Variant=field.get_item_metadata(field.selected) if field.selected>=0 else ""
		if previous is Dictionary:previous=""
		var builds: Array[Dictionary]=[]
		for data: Dictionary in definitions:
			if str(data.card_id)==str(card_id):builds.append(data)
		var pages:=maxi(1,ceili(float(builds.size())/6.0));_build_pages[seat]=clampi(_build_pages[seat],0,pages-1)
		field.clear();field.add_item("Card moves");field.set_item_metadata(0,"")
		for i: int in range(_build_pages[seat]*6,mini(builds.size(),(_build_pages[seat]+1)*6)):
			var data: Dictionary=builds[i]
			field.add_item(data.name);field.set_item_metadata(field.item_count-1,data.id)
			if data.id==previous:field.selected=field.item_count-1
		if _build_pages[seat]>0:
			field.add_item("Previous builds…");field.set_item_metadata(field.item_count-1,{"page":_build_pages[seat]-1})
		if _build_pages[seat]+1<pages:
			field.add_item("More builds…");field.set_item_metadata(field.item_count-1,{"page":_build_pages[seat]+1})

func _open_fighter_editor() -> void:
	if _editor_instance!=null:return
	_menu.hide();_setup.hide()
	if _profile_bar!=null:_profile_bar.hide()
	_editor_instance=load("res://icon_brawl/scripts/ui/ib_fighter_editor.gd").new()
	add_child(_editor_instance)
	_editor_instance.closed.connect(_on_editor_closed)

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

func _show_campaign() -> void:
	if is_instance_valid(_campaign):
		return
	_menu.hide()
	_campaign = preload("res://icon_brawl/scripts/ui/ib_campaign.gd").new()
	add_child(_campaign)
	move_child(_profile_bar, -1)
	_campaign.configure(_fighter_entries(IconBrawlSaveManager.unlocked_fighters()), _fighter_id)
	_campaign.encounter_selected.connect(_start_campaign_match)


func _start_campaign_match(player: StringName, opponent: StringName, difficulty: int) -> void:
	_campaign.hide()
	_start_match({"fighter_id": player, "opponent_id": opponent, "campaign": true,
		"ai_difficulty": difficulty, "stage_id": &"ib_skybridge"})


func _close_campaign() -> void:
	_campaign.hide()
	_campaign.queue_free()
	_campaign = null
	_show_main()
	_main_buttons[0].grab_focus()


func _lan_fighter_entries() -> Array:
	return _fighter_entries(IconBrawlSaveManager.unlocked_fighters().filter(Roster.is_core_icon))


func _show_lan() -> void:
	if is_instance_valid(_lan_lobby):
		return
	_menu.hide()
	_lan_lobby = load(LAN_BROWSER_PATH).new()
	_lan_lobby.profile_bar_factory = _make_profile_bar
	_lan_lobby.configure(_lan, _lan_fighter_entries())
	_lan_lobby.closed.connect(_close_lan_lobby)
	_lan_lobby.local_versus_requested.connect(_show_local_versus)
	_profile_bar.hide()
	add_child(_lan_lobby)


func _close_lan_lobby() -> void:
	if is_instance_valid(_lan_lobby):
		_lan_lobby.hide()
		_lan_lobby.queue_free()
		_lan_lobby = null
	_lan.close()
	_show_main()
	# The picker overlay releases focus when it leaves the tree.
	await get_tree().process_frame
	if _menu.is_visible_in_tree():
		_main_buttons[2].grab_focus()


func _show_main() -> void:
	_menu.visible = true
	_setup.visible = false
	if not _main_buttons.is_empty(): _main_buttons[0].grab_focus()
	if _profile_bar != null:
		_profile_bar.visible = true


func _show_local_versus() -> void:
	_close_lan_lobby()
	_show_setup(true)


func _on_local_pad_connection(_device: int, _connected: bool) -> void:
	if _local_versus and _setup.visible:
		_refresh_local_setup()


func _show_setup(local_versus := false) -> void:
	_local_versus = local_versus
	_setup_title.text = "LOCAL VERSUS" if local_versus else "BRAWL"
	_seat_headings[0].text = "PLAYER 1" if local_versus else "PLAYER"
	_seat_headings[1].text = "PLAYER 2" if local_versus else "OPPONENT"
	_ai_opt.get_parent().visible = not local_versus
	_rules_opt.set_item_disabled(2, local_versus)
	if local_versus and _rules_opt.selected == 2:
		_rules_opt.select(0)
	_local_hint.visible = local_versus
	_menu.visible = false
	_refresh_fighter_choices()
	_refresh_local_setup()
	_setup.visible = true
	_focus_fighter_grid.call_deferred()
	if _profile_bar != null:
		_profile_bar.visible = true


func _refresh_local_setup() -> void:
	if not _local_versus:
		return
	var has_pad := not Input.get_connected_joypads().is_empty()
	_local_hint.text = "Player 1 uses the keyboard. Player 2 uses the first connected controller." if has_pad else "Connect a controller for Player 2."
	_fight_button.disabled = _fighter_id == &"" or _opponent_id == &"" or not has_pad


func _focus_fighter_grid() -> void:
	var tiles: Array[Button] = _fighter_picker.get_visible_entry_buttons()
	if not tiles.is_empty(): tiles[0].grab_focus()

func _show_mods() -> void:
	_menu.visible = false
	if _profile_bar != null:
		_profile_bar.visible = false
	var mods := UnifiedMods.new()
	mods.configure_roster(
		IconBrawlSaveManager.get_favorites,
		IconBrawlSaveManager.set_favorites,
		IconBrawlSaveManager.DECK_SIZE,
		"FAVORITE FIGHTERS",
		season_filter)
	mods.roster_favorites = true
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
	_main_buttons.back().grab_focus.call_deferred()


func _on_fight_pressed() -> void:
	if _fighter_id == &"" or _opponent_id == &"": return
	var local_pad := -1
	if _local_versus:
		var pads := Input.get_connected_joypads()
		if pads.is_empty():
			_refresh_local_setup()
			return
		local_pad = pads[0]
	var stage_id: StringName = &"ib_skybridge"
	if _stage_opt != null and _stage_opt.selected >= 0:
		var meta: Variant = _stage_opt.get_item_metadata(_stage_opt.selected)
		if meta != null:
			stage_id = StringName(meta)
	_start_match({
		"stage_id": stage_id,
		"season_filter": season_filter,
		"fighter_id": _fighter_id,
		"opponent_id": _opponent_id,
		"fighter_definition": preload("res://icon_brawl/data/ib_fighter_library.gd").get_definition(str(_player_build.get_item_metadata(_player_build.selected))),
		"opponent_definition": preload("res://icon_brawl/data/ib_fighter_library.gd").get_definition(str(_foe_build.get_item_metadata(_foe_build.selected))),
		"stocks": 1 if _rules_opt.selected == 1 else 3,
		"time_limit": 60 if _rules_opt.selected == 1 else 180,
		"training": _rules_opt.selected == 2 and not _local_versus,
		"local_pad": local_pad,
		"ai_difficulty": _ai_opt.selected + 1,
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
	if is_instance_valid(_lan_lobby): _lan_lobby.hide()
	_match_instance = scene.instantiate()
	_match_instance.rematch_requested.connect(_rematch)
	add_child(_match_instance)
	_match_instance.setup(config)
	_match_instance.match_finished.connect(_on_match_finished)


func _rematch(cfg: Dictionary) -> void:
	if _match_instance != null:
		remove_child(_match_instance)
		_match_instance.queue_free()
		_match_instance = null
	if int(cfg.get("local_pad", -1)) >= 0 and int(cfg.local_pad) not in Input.get_connected_joypads():
		AudioMgr.play_music(AudioPresentation.MENU)
		_show_setup(true)
		return
	_start_match.call_deferred(cfg)


func _on_match_finished(stage_id: StringName, won: bool) -> void:
	AudioMgr.play_music(AudioPresentation.MENU)
	if _match_instance != null:
		_match_instance.queue_free()
		_match_instance = null
	if is_instance_valid(_lan_lobby):
		_close_lan_lobby()
	elif is_instance_valid(_campaign):
		_campaign.show()
		_profile_bar.show()
		_campaign._fighter_button.grab_focus()
	else:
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
	if is_instance_valid(_lan_lobby):
		return _lan_lobby.handle_back()
	if is_instance_valid(_campaign):
		if not _campaign.consume_back():
			_close_campaign()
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
	control.custom_minimum_size = Vector2(500, 44)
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
