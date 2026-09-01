## TDMainController — entry-point menu for IconsTD, launched through the CyberGIRL.
## Attached to icons_td/scenes/td_main.tscn. Mirrors TCGMainController's structure and
## back-navigation contract (setup(context), GameLayerMgr.pop_layer() to leave, never
## queue_free()s itself), trimmed to IconsTD's four options: Campaign, Quick Play, Mods,
## Exit. The top bar (doubloons + profile + SHOP + DECK + dev console) and the Mods screen are
## now the shared Icons & Minions ProfileBar / UnifiedMods, so IconsTD looks identical to Empire Icon.
class_name TDMainController
extends PanelContainer

const CAMPAIGN_PATH: String = "res://icons_td/scenes/td_campaign.tscn"
const LEVEL_SELECT_PATH: String = "res://icons_td/scenes/td_level_select.tscn"
const BATTLE_PATH: String = "res://icons_td/scenes/td_battle.tscn"

## IconsTD is scoped to Season 25.
var season_filter: Array = [Constants.Season.S25]
var context: Dictionary = {}

@onready var _icons_word: Label = $Frame/Row/ContentColumn/TitleRow/IconsWord
@onready var _td_word: Label = $Frame/Row/ContentColumn/TitleRow/TDWord
@onready var _campaign_btn: Button = $Frame/Row/ContentColumn/CampaignButton
@onready var _quickplay_btn: Button = $Frame/Row/ContentColumn/QuickplayButton
@onready var _mods_btn: Button = $Frame/Row/ContentColumn/ModsButton
@onready var _exit_btn: Button = $Frame/Row/ContentColumn/ExitButton
@onready var _menu_container: Control = $Frame

## The title row's word-tiles (ICONS / TD), themed from the td_menu UITheme in _apply_theme().
var _title_words: Array[Label] = []

var _profile_bar: ProfileBar = null
var _campaign_instance: Control = null
var _level_select_instance: Control = null
var _mods_instance: Control = null
var _battle_instance: Control = null
## The tabbed Map Editor / Card Editor screen (EditorTabHost), shown as a full-screen sub-screen.
var _editor_instance: Control = null

func _ready() -> void:
	# Menu music, matching TCGMainController: this is the IconsTD root, the one screen every route
	# into and back out of the layer passes through. play_music() no-ops on the track already
	# playing, so the loop rides across the menus and across returning from a level rather than
	# restarting each time (TDBattleController._exit_tree hands it back after a match).
	AudioMgr.play_music(&"menu")
	_setup_styling()
	_profile_bar = _make_profile_bar()
	add_child(_profile_bar)
	_campaign_btn.pressed.connect(_on_campaign_pressed)
	_quickplay_btn.pressed.connect(_on_quickplay_pressed)
	_mods_btn.pressed.connect(_on_mods_pressed)
	_exit_btn.pressed.connect(_on_back_pressed)
	_add_map_editor_button()

	UIThemeMgr.theme_changed.connect(_on_theme_changed)
	_apply_theme()


## Builds the shared Icons & Minions top bar, wired so its SHOP and DECK buttons open the SAME deck
## builder/shop the TCG uses — here in roster mode against IconsTD's 8-Icon tower roster.
func _make_profile_bar() -> ProfileBar:
	var bar := ProfileBar.new()
	bar.configure_roster(
		Callable(IconsTDSaveManager, "get_deck"),
		Callable(IconsTDSaveManager, "set_deck"),
		IconsTDSaveManager.DECK_SIZE,
		"TOWER ROSTER",
		season_filter)
	bar.game_context = DevCheats.Game.ICONS_TD
	# The red ✕ — same action as the menu's EXIT item: leave Icons TD, behind a confirmation.
	# Leaving the whole mini-game is one of the three exits that prompt (game / match / editor);
	# every menu INSIDE it backs out instantly.
	bar.exit_action = _confirm_exit_game
	return bar

func _setup_styling() -> void:
	MenuStyle.apply_black_background(self)
	# ICONS in purple/gold, TD in cyber-green/white — distinct from Icons & Minions' palette.
	MenuStyle.style_heading_word(_icons_word, "ICONS", Color("#8E44AD"), MenuStyle.COIN_GOLD, 16, 108)
	MenuStyle.style_heading_word(_td_word, "TD", Color("#3FE0B0"), Color.WHITE, 16, 108)
	# Left-to-right order must match UIThemeMgr.TITLE_WORDS[&"td_menu"] (title_word_0..1).
	_title_words.assign([_icons_word, _td_word])
	var buttons: Array[Button] = [_campaign_btn, _quickplay_btn, _mods_btn, _exit_btn]
	for btn: Button in buttons:
		MenuStyle.style_menu_button(btn)
		btn.size_flags_horizontal = Control.SIZE_FILL
		btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2.ZERO
		btn.clip_text = true
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	MenuStyle.style_exit_button(_exit_btn)
	# MODS wears the shared orange mod badge — every route into mod content is orange the way every
	# developer tool is green. Theme-proof (MenuStyle.SEMANTIC_COLOR_META), so it stays in the themed
	# button list without being repainted.
	MenuStyle.style_mod_button(_mods_btn)
	MenuStyle.normalize_button_fonts(buttons, 120, 16, 0.85)


## Adds the dev-tool MAP EDITOR button into the menu column (just above EXIT), styled like the rest.
func _add_map_editor_button() -> void:
	var btn := Button.new()
	btn.text = "MAP EDITOR"
	MenuStyle.style_menu_button(btn)
	btn.size_flags_horizontal = Control.SIZE_FILL
	btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2.ZERO
	btn.clip_text = true
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var col: Node = _exit_btn.get_parent()
	col.add_child(btn)
	col.move_child(btn, _exit_btn.get_index())
	btn.pressed.connect(_open_map_editor)
	MenuStyle.normalize_button_fonts([_campaign_btn, _quickplay_btn, _mods_btn, btn, _exit_btn], 120, 16, 0.85)


## Opens the Map Editor as a full-screen sub-screen with two tabs (Map Editor + the shared Card
## Editor), mirroring how Campaign / Quick Play replace the menu rather than floating over it.
func _open_map_editor() -> void:
	if _editor_instance != null:
		return
	_menu_container.visible = false
	if _profile_bar != null:
		_profile_bar.visible = false
	var host := EditorTabHost.new()
	host.primary_editor = TDMapEditor.new()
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
	_menu_container.visible = true
	if _profile_bar != null:
		_profile_bar.visible = true


## Re-themes the menu (background + plain buttons) from the td_menu UITheme. Exit keeps its
## semantic red; normalize_button_fonts owns the font sizes, so this only recolours.
func _on_theme_changed(context_id: StringName) -> void:
	if context_id == &"td_menu":
		_apply_theme()


func _apply_theme() -> void:
	var t: UITheme = UIThemeMgr.get_theme(&"td_menu")
	MenuStyle.apply_themed_background(self, t)
	for btn: Button in [_campaign_btn, _quickplay_btn, _mods_btn]:
		MenuStyle.apply_button_theme(btn, t)
	# Title words (ICONS / TD) restyle from the per-word title_word_<i> styles.
	for i: int in _title_words.size():
		MenuStyle.apply_title_word_theme(_title_words[i], UIThemeMgr.get_text_style(&"td_menu", StringName("title_word_%d" % i)))


## Called by GameLayerMgr immediately after instantiation.
func setup(ctx: Dictionary) -> void:
	context = ctx
	if ctx.has("season_filter"):
		season_filter = ctx["season_filter"]

# ---------------------------------------------------------------------------
# Button handlers
# ---------------------------------------------------------------------------

func _on_campaign_pressed() -> void:
	_show_campaign()

func _on_quickplay_pressed() -> void:
	_show_level_select()

func _on_mods_pressed() -> void:
	_show_mods()

## Asks before leaving Icons TD, then leaves. Wired to the ✕, Esc at the bare title, and the
## EXIT menu item — one action, one behaviour.
func _confirm_exit_game() -> void:
	var dialog: StyledConfirmDialog = StyledConfirmDialog.new()
	dialog.setup("Leave Icons TD?", "Your roster and progress are already saved.", "Leave", "Stay")
	dialog.confirmed.connect(_on_back_pressed)
	add_child(dialog)
	dialog.popup()

func _on_back_pressed() -> void:
	GameLayerMgr.pop_layer()

## Esc/back hook invoked by the CyberGIRL — backs out the deepest open sub-screen, or
## returns false (the bare main menu is showing) so the CyberGIRL pops the whole layer.
func handle_back() -> bool:
	if _battle_instance != null:
		return true  # the battle owns its own Esc / forfeit flow
	# The tabbed Map/Card Editor is a full-screen sub-screen; Esc closes it back to the menu.
	if _editor_instance != null:
		_editor_instance.request_close()
		return true
	# Let ESC dismiss an open bar overlay (shop / deck builder / profile prefs) first.
	if _profile_bar != null and _profile_bar.handle_back():
		return true
	if _level_select_instance != null:
		_on_level_select_back()
		return true
	if _campaign_instance != null:
		_on_campaign_back()
		return true
	if _mods_instance != null:
		_on_mods_back()
		return true
	return false

# ---------------------------------------------------------------------------
# Campaign (bounty board)
# ---------------------------------------------------------------------------

func _show_campaign() -> void:
	_menu_container.visible = false
	var scene: PackedScene = load(CAMPAIGN_PATH)
	if scene == null:
		push_warning("TDMainController: could not load td_campaign.tscn")
		_menu_container.visible = true
		return
	_campaign_instance = scene.instantiate()
	add_child(_campaign_instance)
	_campaign_instance.back_requested.connect(_on_campaign_back)
	_campaign_instance.level_selected.connect(_on_level_selected)

func _on_campaign_back() -> void:
	if _campaign_instance:
		_campaign_instance.queue_free()
		_campaign_instance = null
	_menu_container.visible = true

# ---------------------------------------------------------------------------
# Quick Play (level select)
# ---------------------------------------------------------------------------

func _show_level_select() -> void:
	_menu_container.visible = false
	var scene: PackedScene = load(LEVEL_SELECT_PATH)
	if scene == null:
		push_warning("TDMainController: could not load td_level_select.tscn")
		_menu_container.visible = true
		return
	_level_select_instance = scene.instantiate()
	add_child(_level_select_instance)
	_level_select_instance.back_requested.connect(_on_level_select_back)
	_level_select_instance.level_selected.connect(_on_level_selected)

func _on_level_select_back() -> void:
	if _level_select_instance:
		_level_select_instance.queue_free()
		_level_select_instance = null
	_menu_container.visible = true

# ---------------------------------------------------------------------------
# Mods
# ---------------------------------------------------------------------------

func _show_mods() -> void:
	_menu_container.visible = false
	if _profile_bar != null:
		_profile_bar.visible = false  # UnifiedMods hosts its own bar; avoid a double bar.
	var mods := UnifiedMods.new()
	mods.configure_roster(
		Callable(IconsTDSaveManager, "get_deck"),
		Callable(IconsTDSaveManager, "set_deck"),
		IconsTDSaveManager.DECK_SIZE,
		"TOWER ROSTER",
		season_filter)
	mods.game_context = DevCheats.Game.ICONS_TD
	mods.game_id = &"icons_td"
	_mods_instance = mods
	add_child(_mods_instance)
	_mods_instance.back_requested.connect(_on_mods_back)

func _on_mods_back() -> void:
	if _mods_instance:
		_mods_instance.queue_free()
		_mods_instance = null
	_menu_container.visible = true
	if _profile_bar != null:
		_profile_bar.visible = true

# ---------------------------------------------------------------------------
# Battle
# ---------------------------------------------------------------------------

func _on_level_selected(level_id: StringName) -> void:
	var def: TDMapDef = TDLevelLibrary.get_level(level_id)
	if def == null:
		push_warning("TDMainController: unknown level '%s'" % level_id)
		return
	_start_battle(def)

func _start_battle(def: TDMapDef) -> void:
	# Hide whichever menu is open and the top bar for the duration of the match.
	if _campaign_instance != null:
		_campaign_instance.visible = false
	if _level_select_instance != null:
		_level_select_instance.visible = false
	_menu_container.visible = false
	if _profile_bar != null:
		_profile_bar.visible = false

	var scene: PackedScene = load(BATTLE_PATH)
	if scene == null:
		push_warning("TDMainController: could not load td_battle.tscn")
		_restore_after_battle()
		return
	_battle_instance = scene.instantiate()
	add_child(_battle_instance)
	_battle_instance.setup(def, _resolve_tower_deck())
	_battle_instance.match_finished.connect(_on_battle_finished)

## The Icons the player fields as towers: their saved IconsTD deck, falling back to all
## unlocked S25 Icons (and finally to every S25 Icon in the database) so the game is always
## playable even before a deck has been built.
func _resolve_tower_deck() -> Array[CardDefinition]:
	var result: Array[CardDefinition] = []
	for id: StringName in IconsTDSaveManager.get_deck():
		var card: CardDefinition = CardDatabase.get_card(id)
		if card != null:
			result.append(card)
	if not result.is_empty():
		return result
	# Fallback 1: unlocked S25 Icons.
	for card: CardDefinition in CardCollectionMgr.get_available_cards(season_filter):
		if card != null and card.card_class == Constants.CardClass.ICON:
			result.append(card)
		if result.size() >= IconsTDSaveManager.DECK_SIZE:
			break
	if not result.is_empty():
		return result
	# Fallback 2: any S25 Icon (dev convenience on a fresh profile with nothing unlocked).
	for card: CardDefinition in CardDatabase.query([Constants.Season.S25], [], &""):
		if card != null and card.card_class == Constants.CardClass.ICON:
			result.append(card)
		if result.size() >= IconsTDSaveManager.DECK_SIZE:
			break
	return result

func _on_battle_finished(level_id: StringName, won: bool, stars: int) -> void:
	if won:
		IconsTDSaveManager.record_clear(level_id, stars)
		# Re-evaluate achievements so a first campaign win pops its unlock immediately.
		get_node("/root/AchievementMgr").check_all()
	if _battle_instance:
		_battle_instance.queue_free()
		_battle_instance = null
	_restore_after_battle()

func _restore_after_battle() -> void:
	if _profile_bar != null:
		_profile_bar.visible = true
	# Return to whichever screen launched the battle.
	if _campaign_instance != null:
		_campaign_instance.visible = true
		if _campaign_instance.has_method("refresh"):
			_campaign_instance.refresh()
	elif _level_select_instance != null:
		_level_select_instance.visible = true
		if _level_select_instance.has_method("refresh"):
			_level_select_instance.refresh()
	else:
		_menu_container.visible = true
