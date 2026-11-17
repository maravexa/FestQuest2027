## IconsTD menu, qualified run launch, roster and editor navigation.
class_name TDMainController
extends PanelContainer

const RunSession = preload("res://icons_td/scripts/data/td_run_session.gd")
const Roster = preload("res://icons_td/scripts/data/td_roster_policy.gd")
const TDParticlePreview = preload("res://icons_td/scripts/ui/td_particle_tower_preview.gd")

const CAMPAIGN_PATH: String = "res://icons_td/scenes/td_campaign.tscn"
const LEVEL_SELECT_PATH: String = "res://icons_td/scenes/td_level_select.tscn"
const BATTLE_PATH: String = "res://icons_td/scenes/td_battle.tscn"

## IconsTD is scoped to Season 25.
var context: Dictionary = {}

@onready var _icons_word: Label = $Frame/Row/ContentColumn/TitleRow/IconsWord
@onready var _td_word: Label = $Frame/Row/ContentColumn/TitleRow/TDWord
@onready var _campaign_btn: Button = $Frame/Row/ContentColumn/CampaignButton
@onready var _quickplay_btn: Button = $Frame/Row/ContentColumn/QuickplayButton
@onready var _mods_btn: Button = $Frame/Row/ContentColumn/ModsButton
@onready var _menu_container: Control = $Frame

## The title row's word-tiles (ICONS / TD), themed from the td_menu UITheme in _apply_theme().
var _title_words: Array[Label] = []

var _recovered_spoils: Control
var _profile_bar: ProfileBar = null
var _campaign_instance: Control = null
var _level_select_instance: Control = null
var _mods_instance: Control = null
var _battle_instance: Control = null
## The tabbed Map Editor / Card Editor screen (EditorTabHost), shown as a full-screen sub-screen.
var _editor_instance: Control = null
var _editor_menu: StyledConfirmDialog
var _map_editor_button: Button = null
var _particle_editor_button: Button = null
var _particle_editor_instance: Control = null

func _ready() -> void:
	preload("res://shared/ui/design/main_menu_layout.gd").install.call_deferred(self)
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

	DevTools.button_visible_changed.connect(_on_devtools_changed)
	DevTools.deck_editor_enabled_changed.connect(_on_devtools_changed)
	DevTools.card_editor_enabled_changed.connect(_on_devtools_changed)
	IconsTDSaveManager.persistence_failed.connect(_on_persistence_failed)

	UIThemeMgr.theme_changed.connect(_on_theme_changed)
	_apply_theme()


## Shared roster UI receives the same class limits and eligibility as persistence and launch.
func _make_profile_bar() -> ProfileBar:
	var bar := ProfileBar.new()
	bar.configure_roster(
		Callable(IconsTDSaveManager, "get_deck"),
		Callable(IconsTDSaveManager, "set_deck"),
		IconsTDSaveManager.DECK_SIZE,
		"TD LOADOUT",
		Roster.SEASONS,
		{Constants.CardClass.ICON: Roster.ICON_LIMIT, Constants.CardClass.SPECIAL: Roster.SPECIAL_LIMIT},
		Roster.is_eligible, IconsTDSaveManager)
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
	var buttons: Array[Button] = [_campaign_btn, _quickplay_btn, _mods_btn]
	for btn: Button in buttons:
		MenuStyle.style_menu_button(btn)
		btn.size_flags_horizontal = Control.SIZE_FILL
		btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2.ZERO
		btn.clip_text = true
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	# MODS wears the shared orange mod badge — every route into mod content is orange the way every
	# developer tool is green. Theme-proof (MenuStyle.SEMANTIC_COLOR_META), so it stays in the themed
	# button list without being repainted.
	MenuStyle.style_mod_button(_mods_btn)
	MenuStyle.style_campaign_button(_campaign_btn)
	MenuStyle.style_quick_play_button(_quickplay_btn)


## A single title action owns all TD authoring routes.
func _open_editor_menu() -> void:
	if not DevTools.is_dev_tools_enabled() or is_instance_valid(_editor_menu): return
	_editor_menu = StyledConfirmDialog.new()
	_editor_menu.setup("EDITOR", "", "CLOSE", "")
	_editor_menu._message_label.hide()
	_editor_menu._cancel_button.hide()
	var choices := VBoxContainer.new()
	choices.add_theme_constant_override("separation", 16)
	for spec: Array in [["MAP / CARD EDITOR", _open_map_editor], ["PARTICLE EDITOR", _open_particle_editor]]:
		var button := Button.new()
		button.text = spec[0]
		MenuStyle.style_menu_button(button, 26, 360, 64)
		MenuStyle.style_dev_tool_button(button)
		button.pressed.connect(func() -> void:
			_close_editor_menu()
			(spec[1] as Callable).call_deferred())
		choices.add_child(button)
	_editor_menu.set_custom_content(choices)
	_editor_menu.confirmed.connect(_close_editor_menu)
	_editor_menu.canceled.connect(_close_editor_menu)
	add_child(_editor_menu)
	_editor_menu.popup()

func _close_editor_menu() -> void:
	if is_instance_valid(_editor_menu): _editor_menu.queue_free()
	_editor_menu = null


func _on_devtools_changed(_enabled: bool) -> void:
	if not DevTools.is_dev_tools_enabled(): _close_editor_menu()
	if _map_editor_button != null:
		_map_editor_button.visible = DevTools.is_dev_tools_enabled()
	if _particle_editor_button != null:
		_particle_editor_button.visible = DevTools.is_dev_tools_enabled()

func _open_particle_editor() -> void:
	if not DevTools.is_dev_tools_enabled() or (_particle_editor_instance != null and is_instance_valid(_particle_editor_instance)):
		return
	var editor: GDScript = load("res://shared/ui/particle_editor/particle_editor.gd") as GDScript
	if editor == null:
		return
	_particle_editor_instance = editor.open_for(self, &"icons_td", _particle_icon_cards(),
		Callable(), Callable(), _make_particle_tower_preview) as Control
	_particle_editor_instance.tree_exited.connect(_forget_particle_editor.bind(weakref(_particle_editor_instance)), CONNECT_DEFERRED)

## Overlay ownership reparents the editor once; tree_exited alone is not destruction.
func _forget_particle_editor(reference: WeakRef) -> void:
	var editor = reference.get_ref()
	if is_instance_valid(editor) and editor.is_inside_tree(): return
	if not is_instance_valid(_particle_editor_instance) or _particle_editor_instance == editor:
		_particle_editor_instance = null

func _particle_icon_cards() -> Array:
	return CardDatabase.get_all_cards().filter(func(card: CardDefinition) -> bool:
		return card.card_class == Constants.CardClass.ICON)

func _make_particle_tower_preview(definition: CardDefinition) -> Control:
	return TDParticlePreview.new().setup(definition)

func _on_persistence_failed(reason: String) -> void:
	if _battle_instance != null:
		return  # The battle owns retry-save and leave-unsaved decisions.
	var dialog := StyledConfirmDialog.new()
	dialog.setup("TD progress not saved", reason, "Close", "Close")
	add_child(dialog)
	dialog.popup()


## Opens the Map Editor as a full-screen sub-screen with two tabs (Map Editor + the shared Card
## Editor), mirroring how Campaign / Quick Play replace the menu rather than floating over it.
func _open_map_editor() -> void:
	if not DevTools.is_dev_tools_enabled() or _editor_instance != null:
		return
	_menu_container.visible = false
	if _profile_bar != null:
		_profile_bar.visible = false
	var host := EditorTabHost.new()
	host.content_scale = 1.0
	host.adaptive_tools = true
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

# ---------------------------------------------------------------------------
# Button handlers
# ---------------------------------------------------------------------------

func _on_campaign_pressed() -> void:
	if not _resume_spoils(): _show_campaign()

func _resume_spoils() -> bool:
	if is_instance_valid(_recovered_spoils): return true
	var run := IconsTDSaveManager.pending_spoils()
	if run.is_empty(): return false
	_menu_container.hide()
	_profile_bar.hide()
	var overlay := preload("res://icons_td/scripts/ui/td_result_overlay.gd").new()
	_recovered_spoils = overlay
	add_child(overlay)
	overlay.setup(true, {"context": &"td_play", "tabbed": true, "show_retry": false,
		"review_empty": "Campaign progress is already saved.", "rewards_empty": "Recover your saved spoils."})
	overlay.configure_spoils(run, 0)
	overlay.continue_requested.connect(_close_recovered_spoils)
	return true

func _close_recovered_spoils() -> void:
	if not is_instance_valid(_recovered_spoils): return
	if not _recovered_spoils.flush_spoils(): return
	_recovered_spoils.queue_free()
	_recovered_spoils = null
	_menu_container.show()
	_profile_bar.show()
	_campaign_btn.grab_focus.call_deferred()

func _on_quickplay_pressed() -> void:
	_show_level_select()

func _on_mods_pressed() -> void:
	_show_mods()

## Asks before leaving Icons TD, then leaves. Wired to the ✕, Esc at the bare title, and the
## EXIT menu item — one action, one behaviour.
func _confirm_exit_game() -> void:
	if GameLayerMgr.standalone_return_scene == "res://icons_mini/scenes/mini_main.tscn":
		_on_back_pressed()
		return
	var dialog: StyledConfirmDialog = StyledConfirmDialog.new()
	var detail: String = "Your committed roster and Campaign progress are saved."
	if not IconsTDSaveManager.get_last_error().is_empty():
		detail = IconsTDSaveManager.get_last_error()
	dialog.setup("Leave Icons TD?", detail, "Leave", "Stay")
	dialog.confirmed.connect(_on_back_pressed)
	add_child(dialog)
	dialog.popup()

func _on_back_pressed() -> void:
	GameLayerMgr.pop_layer()

## Esc/back hook invoked by the CyberGIRL — backs out the deepest open sub-screen, or
## returns false (the bare main menu is showing) so the CyberGIRL pops the whole layer.
func handle_back() -> bool:
	if is_instance_valid(_recovered_spoils):
		_close_recovered_spoils()
		return true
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
	_campaign_instance.level_selected.connect(_on_level_selected.bind("campaign"))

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
	_level_select_instance.level_selected.connect(_on_level_selected.bind("quickplay"))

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
		"TD LOADOUT",
		Roster.SEASONS,
		{Constants.CardClass.ICON: Roster.ICON_LIMIT, Constants.CardClass.SPECIAL: Roster.SPECIAL_LIMIT},
		Roster.is_eligible, IconsTDSaveManager)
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
	_mods_btn.grab_focus.call_deferred()


func _on_level_selected(level_id: StringName, mode: String = "quickplay") -> void:
	var def: TDMapDef = _campaign_instance.get_bounty(level_id) if mode == "campaign" and _campaign_instance != null else TDLevelLibrary.get_level(level_id)
	if mode == "quickplay" and _level_select_instance != null:
		def = _level_select_instance.get_level(level_id)
	if def == null:
		push_warning("TDMainController: unknown level '%s'" % level_id)
		return
	_start_battle(def, mode)

func _start_battle(def: TDMapDef, mode: String = "quickplay") -> void:
	if _battle_instance != null or def == null:
		return
	if def.id in TDCampaignCatalog.all_ids() and not IconsTDSaveManager.is_season_unlocked(def.season): return
	var loadout: Array[CardDefinition] = _resolve_tower_deck()
	var has_icon: bool = false
	for card: CardDefinition in loadout:
		if card.card_class == Constants.CardClass.ICON:
			has_icon = true
			break
	if not has_icon:
		var dialog := StyledConfirmDialog.new()
		dialog.setup("Choose an Icon", "Your TD loadout needs at least one owned, unlocked TD Icon. Open DECK to choose a tower before starting.", "Close", "Close")
		add_child(dialog)
		dialog.popup()
		return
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
	var session := RunSession.new()
	var modded := RunSession.has_td_mods()
	for card: CardDefinition in loadout:
		if card.season == Constants.Season.MOD: modded = true
	session.begin(def.id, mode, false, modded, def.opponent_id)
	_battle_instance.setup(def, loadout, session)
	_battle_instance.match_finished.connect(_on_battle_finished)

## Launch only owned eligible cards. An empty roster can use owned starter Icons.
func _resolve_tower_deck() -> Array[CardDefinition]:
	var ids: Array[StringName] = IconsTDSaveManager.get_deck()
	if ids.is_empty():
		ids = Roster.starter_ids()
	return Roster.resolve(ids)

func _on_battle_finished(_level_id: StringName, _won: bool, _stars: int) -> void:
	# The battle's session commits before presenting results; this callback only navigates.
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
		if _campaign_instance.has_method("reroll_bounties"):
			_campaign_instance.reroll_bounties()
	elif _level_select_instance != null:
		_level_select_instance.visible = true
		if _level_select_instance.has_method("refresh"):
			_level_select_instance.refresh()
	else:
		_menu_container.visible = true
