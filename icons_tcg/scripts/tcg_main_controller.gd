## TCGMainController — entry point menu for Icons TCG launched through the CyberGIRL.
## Attached to icons_tcg/scenes/tcg_main.tscn.
##
## Back-navigation contract:
##   - Implements setup(context: Dictionary) — called by GameLayerMgr after instantiation.
##   - Uses GameLayerMgr.pop_layer() to go back — never queue_free() itself.
##   - Never directly references the parent layer — communicates via signals or autoloads only.
class_name TCGMainController
extends PanelContainer

const BRACKET_SELECTOR_PATH: String = "res://icons_tcg/scenes/bracket_selector.tscn"
const CARD_BATTLE_PATH: String = "res://icons_tcg/scenes/card_battle.tscn"
const SANDBOX_BATTLE_PATH: String = "res://icons_tcg/scenes/sandbox_battle.tscn"
const GUILD_SELECT_PATH: String = "res://icons_tcg/scenes/guild_select.tscn"
const DECK_BUILDER_PATH: String = "res://icons_tcg/scenes/deck_builder.tscn"
const CARD_EDITOR_PATH: String = "res://icons_tcg/scenes/card_editor.tscn"

## The six faction starter decks offered on first run (one per S25 guild).
const STARTER_DECKS: Array[Dictionary] = [
	{"name": "Fury of the Empress", "faction": "Imperial Legion",
		"path": "res://shared/data/decks/starter_decks/imperial_legion_starter.tres"},
	{"name": "Arcane Academy", "faction": "Mages Guild",
		"path": "res://shared/data/decks/starter_decks/mages_guild_starter.tres"},
	{"name": "Wild Growth", "faction": "Trashfighters",
		"path": "res://shared/data/decks/starter_decks/trashfighters_starter.tres"},
	{"name": "Magical Music", "faction": "Bards College",
		"path": "res://shared/data/decks/starter_decks/bards_college_starter.tres"},
	{"name": "Scrumptious Sizzle", "faction": "Gourmet Guild",
		"path": "res://shared/data/decks/starter_decks/gourmet_guild_starter.tres"},
	{"name": "Dark Shadows", "faction": "Shadow Legion",
		"path": "res://shared/data/decks/starter_decks/shadow_legion_starter.tres"},
]

## Context passed by GameLayerMgr when this scene was pushed.
var context: Dictionary = {}

## Season filter extracted from context.
var season_filter: Array = [Constants.Season.S25, Constants.Season.S26, Constants.Season.S27]

## Stored config for Play Again.
var _last_match_config: Dictionary = {}

## Whether the current/next battle should use sandbox mode.
var _sandbox_mode: bool = false

@onready var _title_label: Label = $CenterContainer/ContentColumn/TitleLabel
@onready var _quickplay_btn: Button = $CenterContainer/ContentColumn/QuickplayButton
@onready var _sandbox_btn: Button = $CenterContainer/ContentColumn/SandboxButton
@onready var _deck_builder_btn: Button = $CenterContainer/ContentColumn/DeckBuilderButton
@onready var _card_editor_btn: Button = $CenterContainer/ContentColumn/CardEditorButton
@onready var _back_btn: Button = $CenterContainer/ContentColumn/BackButton
@onready var _menu_container: CenterContainer = $CenterContainer

## Top-bar widgets (built in code, overlaid on the title screen).
var _profile_row: HBoxContainer = null
var _profile_pic: TextureRect = null
var _profile_name_label: Label = null
var _doubloon_button: Button = null

## Active child scenes.
var _guild_select_instance: Control = null
var _battle_instance: Control = null
var _deck_builder_instance: Control = null
var _card_editor_instance: Control = null

## First-run / popup overlays (built on demand).
var _first_run_overlay: Control = null
var _picture_picker: Control = null
var _doubloon_editor: Control = null

func _ready() -> void:
	_setup_tcg_menu_styling()
	_setup_top_bar()
	_quickplay_btn.pressed.connect(_on_quickplay_pressed)
	_sandbox_btn.pressed.connect(_on_sandbox_pressed)
	_deck_builder_btn.pressed.connect(_on_deck_builder_pressed)
	_card_editor_btn.pressed.connect(_on_card_editor_pressed)
	_back_btn.pressed.connect(_on_back_pressed)

	CurrencyMgr.doubloons_changed.connect(_on_doubloons_changed)
	ProfileMgr.profile_created.connect(_on_profile_changed)
	ProfileMgr.profile_deleted.connect(_on_profile_deleted)
	ProfileMgr.profile_picture_changed.connect(_on_profile_picture_changed)

	_refresh_top_bar()
	# First run: no profile yet → prompt for a username + starter deck before play.
	if not ProfileMgr.has_profile():
		_show_first_run()

# ---------------------------------------------------------------------------
# Top bar: profile (left) + doubloon counter button (right)
# ---------------------------------------------------------------------------

## Builds the title-screen top bar. The root is a PanelContainer (fits children to
## full-rect), so the bar is wrapped in a plain Control overlay whose anchors hold.
func _setup_top_bar() -> void:
	var overlay: Control = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)

	var bar: HBoxContainer = HBoxContainer.new()
	bar.anchor_left = 0.0
	bar.anchor_right = 1.0
	bar.anchor_top = 0.0
	bar.anchor_bottom = 0.0
	bar.offset_left = 16.0
	bar.offset_right = -16.0
	bar.offset_top = 14.0
	bar.add_theme_constant_override("separation", 10)
	overlay.add_child(bar)

	# --- Left: profile picture + username (a clickable row → profile dropdown) ---
	_profile_row = HBoxContainer.new()
	_profile_row.add_theme_constant_override("separation", 8)
	_profile_row.mouse_filter = Control.MOUSE_FILTER_STOP
	_profile_row.tooltip_text = "Profile options"
	_profile_row.gui_input.connect(_on_profile_row_input)
	bar.add_child(_profile_row)
	var profile_row: HBoxContainer = _profile_row

	# Small square avatar.
	var pic_frame: PanelContainer = PanelContainer.new()
	var frame_style: StyleBoxFlat = StyleBoxFlat.new()
	frame_style.bg_color = Color(0.12, 0.12, 0.18, 1.0)
	frame_style.border_color = Color(0.5, 0.5, 0.6, 0.9)
	frame_style.set_border_width_all(2)
	frame_style.set_corner_radius_all(4)
	pic_frame.add_theme_stylebox_override("panel", frame_style)
	pic_frame.custom_minimum_size = Vector2(40, 40)
	pic_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	profile_row.add_child(pic_frame)

	_profile_pic = TextureRect.new()
	_profile_pic.custom_minimum_size = Vector2(36, 36)
	_profile_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_profile_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_profile_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pic_frame.add_child(_profile_pic)

	_profile_name_label = Label.new()
	_profile_name_label.add_theme_font_size_override("font_size", 20)
	_profile_name_label.add_theme_color_override("font_color", Color.WHITE)
	_profile_name_label.add_theme_constant_override("outline_size", 3)
	_profile_name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_profile_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_profile_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	profile_row.add_child(_profile_name_label)

	# --- Spacer pushes the doubloon counter to the right ---
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(spacer)

	# --- Right: doubloon counter (a dev button — click to edit the total) ---
	_doubloon_button = Button.new()
	_doubloon_button.flat = true
	_doubloon_button.focus_mode = Control.FOCUS_NONE
	_doubloon_button.tooltip_text = "Edit doubloons (dev)"
	_doubloon_button.add_theme_font_size_override("font_size", 22)
	_doubloon_button.add_theme_color_override("font_color", Color("#FFD24A"))
	_doubloon_button.add_theme_color_override("font_hover_color", Color("#FFE89A"))
	_doubloon_button.add_theme_color_override("font_focus_color", Color("#FFD24A"))
	_doubloon_button.add_theme_constant_override("outline_size", 3)
	_doubloon_button.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_doubloon_button.pressed.connect(_on_doubloon_button_pressed)
	bar.add_child(_doubloon_button)

func _refresh_top_bar() -> void:
	_refresh_doubloon_display()
	_refresh_profile_display()

func _on_doubloons_changed(_new_amount: int) -> void:
	_refresh_doubloon_display()

func _refresh_doubloon_display() -> void:
	if _doubloon_button != null:
		_doubloon_button.text = "Doubloons: %d" % CurrencyMgr.get_doubloons_raw()

func _refresh_profile_display() -> void:
	if _profile_name_label == null:
		return
	_profile_name_label.text = ProfileMgr.get_username() if ProfileMgr.has_profile() else "—"
	var pic_id: StringName = ProfileMgr.get_profile_picture()
	var tex: Texture2D = CardDatabase.get_card_texture(pic_id) if pic_id != &"" else null
	_profile_pic.texture = tex

func _on_profile_changed(_username: String) -> void:
	_refresh_top_bar()

func _on_profile_deleted() -> void:
	_refresh_top_bar()
	# Back to first-run so a fresh account can be created.
	_show_first_run()

func _on_profile_picture_changed(_card_id: StringName) -> void:
	_refresh_profile_display()

func _setup_tcg_menu_styling() -> void:
	# Black background
	MenuStyle.apply_black_background(self)

	# Title — large, centered
	MenuStyle.style_heading(_title_label, "ICONS & MINIONS", 36)

	# Menu buttons — large, uniform width, centered
	for btn: Button in [_quickplay_btn, _sandbox_btn, _deck_builder_btn, _card_editor_btn, _back_btn]:
		MenuStyle.style_menu_button(btn, 22, 350, 50)

## Called by GameLayerMgr immediately after instantiation.
func setup(ctx: Dictionary) -> void:
	context = ctx
	if ctx.has("season_filter"):
		season_filter = ctx["season_filter"]

## Builds the season filter, appending MOD if any mods are loaded.
func _build_season_filter() -> Array:
	var seasons: Array = season_filter.duplicate()
	var mod_loader := get_node_or_null("/root/ModLoader")
	if mod_loader and mod_loader.get_loaded_mods().size() > 0:
		if not seasons.has(Constants.Season.MOD):
			seasons.append(Constants.Season.MOD)
	return seasons

# ---------------------------------------------------------------------------
# Button handlers
# ---------------------------------------------------------------------------

func _on_quickplay_pressed() -> void:
	_sandbox_mode = false
	_show_guild_select()

func _on_sandbox_pressed() -> void:
	_sandbox_mode = true
	_show_guild_select()

func _on_deck_builder_pressed() -> void:
	_show_deck_builder()

func _on_card_editor_pressed() -> void:
	_show_card_editor()

func _on_back_pressed() -> void:
	GameLayerMgr.pop_layer()

# ---------------------------------------------------------------------------
# Deck builder flow
# ---------------------------------------------------------------------------

func _show_deck_builder() -> void:
	_menu_container.visible = false

	var db_scene: PackedScene = load(DECK_BUILDER_PATH)
	if db_scene == null:
		push_warning("TCGMainController: could not load deck_builder.tscn")
		_menu_container.visible = true
		return

	_deck_builder_instance = db_scene.instantiate()
	add_child(_deck_builder_instance)
	_deck_builder_instance.back_requested.connect(_on_deck_builder_back)

func _on_deck_builder_back() -> void:
	if _deck_builder_instance:
		_deck_builder_instance.queue_free()
		_deck_builder_instance = null
	_menu_container.visible = true

# ---------------------------------------------------------------------------
# Card editor flow
# ---------------------------------------------------------------------------

func _show_card_editor() -> void:
	_menu_container.visible = false

	var ce_scene: PackedScene = load(CARD_EDITOR_PATH)
	if ce_scene == null:
		push_warning("TCGMainController: could not load card_editor.tscn")
		_menu_container.visible = true
		return

	_card_editor_instance = ce_scene.instantiate()
	add_child(_card_editor_instance)
	_card_editor_instance.back_requested.connect(_on_card_editor_back)

func _on_card_editor_back() -> void:
	if _card_editor_instance:
		_card_editor_instance.queue_free()
		_card_editor_instance = null
	_menu_container.visible = true

# ---------------------------------------------------------------------------
# Guild selection flow
# ---------------------------------------------------------------------------

func _show_guild_select() -> void:
	_menu_container.visible = false

	var gs_scene: PackedScene = load(GUILD_SELECT_PATH)
	if gs_scene == null:
		push_warning("TCGMainController: could not load guild_select.tscn")
		_menu_container.visible = true
		return

	# Quickplay shows only Season 25; Sandbox shows all available seasons.
	var select_filter: Array = (
		[Constants.Season.S25] if not _sandbox_mode
		else _build_season_filter()
	)

	_guild_select_instance = gs_scene.instantiate()
	# Set season_filter BEFORE add_child() so _build_ui() in _ready() uses the correct value.
	_guild_select_instance.season_filter = select_filter
	add_child(_guild_select_instance)
	_guild_select_instance.start_match_requested.connect(_on_guild_select_start)
	_guild_select_instance.back_requested.connect(_on_guild_select_back)

func _on_guild_select_back() -> void:
	if _guild_select_instance:
		_guild_select_instance.queue_free()
		_guild_select_instance = null
	_menu_container.visible = true

func _on_guild_select_start(config: Dictionary) -> void:
	_last_match_config = config

	if _guild_select_instance:
		_guild_select_instance.queue_free()
		_guild_select_instance = null

	_start_battle(config)

# ---------------------------------------------------------------------------
# Battle flow
# ---------------------------------------------------------------------------

func _start_battle(config: Dictionary) -> void:
	_menu_container.visible = false

	var battle_path: String = SANDBOX_BATTLE_PATH if _sandbox_mode else CARD_BATTLE_PATH
	var battle_scene: PackedScene = load(battle_path)
	if battle_scene == null:
		push_warning("TCGMainController: could not load card_battle.tscn")
		_menu_container.visible = true
		return

	_battle_instance = battle_scene.instantiate()
	add_child(_battle_instance)

	var player_deck: DeckDefinition = config["player_deck"]
	var opponent_deck: DeckDefinition = config["opponent_deck"]
	var ai_personality: AIPersonality = config["ai_personality"]
	var player_guild: Constants.GuildFaction = config["player_guild"]
	var opponent_guild: Constants.GuildFaction = config["opponent_guild"]
	var sf: Array = config.get("season_filter", _build_season_filter())
	var board_theme: String = context.get("board_theme", "")
	if board_theme.is_empty():
		board_theme = "cyber" if Constants.Season.S27 in sf else "parchment"

	_battle_instance.setup_match(
		player_deck, opponent_deck, ai_personality, sf,
		player_guild, opponent_guild, board_theme
	)
	_battle_instance.match_finished.connect(_on_battle_finished)

	# Quickplay-vs-AI wins pay out doubloons at match-end; the battle invokes this
	# provider and shows the amount on its post-game screen. Sandbox matches are
	# excluded. Tournament matches never reach this path.
	if not _sandbox_mode:
		(_battle_instance as CardBattleController).reward_provider = _award_quickplay_doubloons

func _on_battle_finished(_result: String, action: String) -> void:
	# Doubloons for a won Quickplay-vs-AI match are awarded at match-end via the
	# battle's reward_provider (see _award_quickplay_doubloons), so the win is paid
	# out and shown on the post-game screen the moment the match concludes.
	if _battle_instance:
		_battle_instance.queue_free()
		_battle_instance = null

	match action:
		"play_again":
			# Reuse the originally selected decks so the rematch plays the same curated
			# starter decks. setup_match() builds fresh shuffled card instances from the
			# DeckDefinition each time, so the matchup is identical but freshly dealt.
			var config: Dictionary = _last_match_config.duplicate()
			# Fresh AI personality
			var ai_personality: AIPersonality = AIPersonality.new()
			var modes: Array = Constants.AIPersonalityMode.values()
			ai_personality.mode = modes[randi() % modes.size()]
			ai_personality.difficulty_tier = 2
			ai_personality.personality_id = &"quickplay_ai"
			config["ai_personality"] = ai_personality
			_last_match_config = config
			_start_battle(config)
		"change_guild":
			_show_guild_select()
		_:
			_menu_container.visible = true

## Grants doubloons for a won Quickplay match, scaled by the player's remaining HP,
## and returns the amount awarded so the post-game screen can display it. Returns 0
## (awarding nothing) unless the just-finished match was a victory. Wired as the
## battle's reward_provider and invoked the moment the match concludes.
func _award_quickplay_doubloons(_result: String, match_manager: TCGMatchManager) -> int:
	if match_manager == null or match_manager.board_state == null:
		return 0
	if match_manager.match_state != TCGMatchManager.MatchState.VICTORY:
		return 0

	var hp: int = maxi(match_manager.board_state.player_hp, 0)
	var max_hp: int = Constants.PLAYER_MAX_HP
	var hp_pct: float = (float(hp) / float(max_hp)) * 100.0 if max_hp > 0 else 0.0

	# Health tiers, checked high-to-low. The 15-25 base reward applies at full
	# health (plus a 25 bonus); each lower tier narrows toward the 15-20 floor.
	var reward: int
	if hp >= max_hp:
		reward = randi_range(15, 25) + 25
	elif hp_pct > 80.0:
		reward = randi_range(25, 30)
	elif hp_pct > 40.0:
		reward = randi_range(20, 25)
	else:
		reward = randi_range(15, 20)

	CurrencyMgr.add_doubloons(reward)
	return reward

# ---------------------------------------------------------------------------
# Modal overlay helper
# ---------------------------------------------------------------------------

## Builds a full-screen modal: a dim click-blocking background with a centered dark
## panel. Returns {overlay: Control, content: VBoxContainer}; the caller fills content
## and frees overlay when done.
func _make_modal(panel_min: Vector2) -> Dictionary:
	var overlay: Control = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)

	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.72)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(dim)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = panel_min
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.1, 0.15, 1.0)
	style.border_color = Color(0.4, 0.4, 0.5, 0.9)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 24
	style.content_margin_right = 24
	style.content_margin_top = 20
	style.content_margin_bottom = 20
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)

	var content: VBoxContainer = VBoxContainer.new()
	content.add_theme_constant_override("separation", 14)
	panel.add_child(content)

	return {"overlay": overlay, "content": content}

# ---------------------------------------------------------------------------
# First-run prompt: username + starter deck
# ---------------------------------------------------------------------------

func _show_first_run() -> void:
	if _first_run_overlay != null:
		return
	var modal: Dictionary = _make_modal(Vector2(580, 0))
	_first_run_overlay = modal["overlay"]
	var content: VBoxContainer = modal["content"]

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "Welcome, Challenger", 30)
	content.add_child(title)

	var subtitle: Label = Label.new()
	subtitle.text = "Create your profile. Your username saves your unlocked cards, " \
		+ "custom decks, custom cards, and doubloons."
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 14)
	subtitle.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	content.add_child(subtitle)

	var name_label: Label = Label.new()
	name_label.text = "Username"
	name_label.add_theme_font_size_override("font_size", 16)
	name_label.add_theme_color_override("font_color", Color.WHITE)
	content.add_child(name_label)

	var name_edit: LineEdit = LineEdit.new()
	name_edit.placeholder_text = "Enter a username"
	name_edit.max_length = 24
	name_edit.add_theme_font_size_override("font_size", 18)
	content.add_child(name_edit)

	var deck_label: Label = Label.new()
	deck_label.text = "Choose your starter deck"
	deck_label.add_theme_font_size_override("font_size", 16)
	deck_label.add_theme_color_override("font_color", Color.WHITE)
	content.add_child(deck_label)

	var deck_grid: GridContainer = GridContainer.new()
	deck_grid.columns = 2
	deck_grid.add_theme_constant_override("h_separation", 8)
	deck_grid.add_theme_constant_override("v_separation", 8)
	content.add_child(deck_grid)

	var status: Label = Label.new()
	status.add_theme_font_size_override("font_size", 13)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.add_theme_color_override("font_color", Color("#CCAA33"))

	var confirm: Button = Button.new()
	confirm.text = "Start Playing"
	MenuStyle.style_menu_button(confirm, 18, 320, 48)
	confirm.disabled = true

	var selected: Array[int] = [-1]
	var deck_buttons: Array[Button] = []
	for i: int in STARTER_DECKS.size():
		var info: Dictionary = STARTER_DECKS[i]
		var btn: Button = Button.new()
		btn.toggle_mode = true
		btn.text = "%s\n%s" % [info["name"], info["faction"]]
		MenuStyle.style_menu_button(btn, 15, 260, 58)
		var idx: int = i
		btn.pressed.connect(func() -> void:
			selected[0] = idx
			for j: int in deck_buttons.size():
				deck_buttons[j].button_pressed = (j == idx)
			confirm.disabled = name_edit.text.strip_edges().is_empty() or selected[0] < 0
		)
		deck_buttons.append(btn)
		deck_grid.add_child(btn)

	name_edit.text_changed.connect(func(_t: String) -> void:
		confirm.disabled = name_edit.text.strip_edges().is_empty() or selected[0] < 0
	)

	confirm.pressed.connect(func() -> void:
		var uname: String = name_edit.text.strip_edges()
		if uname.is_empty():
			status.text = "Enter a username first."
			return
		if selected[0] < 0:
			status.text = "Pick a starter deck."
			return
		ProfileMgr.create_profile(uname, STARTER_DECKS[selected[0]]["path"])
		_close_first_run()
	)

	content.add_child(confirm)
	content.add_child(status)
	name_edit.grab_focus()

func _close_first_run() -> void:
	if _first_run_overlay != null:
		_first_run_overlay.queue_free()
		_first_run_overlay = null

# ---------------------------------------------------------------------------
# Profile dropdown (change picture / delete account)
# ---------------------------------------------------------------------------

func _on_profile_row_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_open_profile_dropdown()

func _open_profile_dropdown() -> void:
	if not ProfileMgr.has_profile():
		_show_first_run()
		return
	var menu: PopupMenu = PopupMenu.new()
	menu.add_item("Change Profile Picture", 0)
	menu.add_separator()
	menu.add_item("Delete Account", 1)
	add_child(menu)
	menu.id_pressed.connect(func(id: int) -> void:
		if id == 0:
			_show_picture_picker()
		elif id == 1:
			_confirm_delete_account()
	)
	menu.popup_hide.connect(menu.queue_free)
	var below: Vector2 = _profile_row.get_screen_position() + Vector2(0, _profile_row.size.y + 4)
	menu.position = Vector2i(below)
	menu.popup()

# ---------------------------------------------------------------------------
# Profile picture picker (any card image)
# ---------------------------------------------------------------------------

func _show_picture_picker() -> void:
	if _picture_picker != null:
		return
	var modal: Dictionary = _make_modal(Vector2(780, 580))
	_picture_picker = modal["overlay"]
	var content: VBoxContainer = modal["content"]

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "Choose Profile Picture", 24)
	content.add_child(title)

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(720, 460)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(scroll)

	var grid: GridContainer = GridContainer.new()
	grid.columns = 8
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)

	for card: CardDefinition in CardDatabase.get_all_cards():
		var tex: Texture2D = CardDatabase.get_card_texture(card.id)
		if tex == null:
			continue
		var btn: Button = Button.new()
		btn.custom_minimum_size = Vector2(80, 80)
		btn.tooltip_text = card.card_name
		btn.icon = tex
		btn.expand_icon = true
		var cid: StringName = card.id
		btn.pressed.connect(func() -> void:
			ProfileMgr.set_profile_picture(cid)
			_close_picture_picker()
		)
		grid.add_child(btn)

	var cancel: Button = Button.new()
	cancel.text = "Cancel"
	MenuStyle.style_menu_button(cancel, 16, 160, 40)
	cancel.pressed.connect(_close_picture_picker)
	content.add_child(cancel)

func _close_picture_picker() -> void:
	if _picture_picker != null:
		_picture_picker.queue_free()
		_picture_picker = null

# ---------------------------------------------------------------------------
# Delete account (with a second confirmation prompt)
# ---------------------------------------------------------------------------

func _confirm_delete_account() -> void:
	var dialog: ConfirmationDialog = ConfirmationDialog.new()
	dialog.title = "Delete Account"
	dialog.dialog_text = ("Permanently delete '%s'?\n\nThis erases your unlocked cards, "
		+ "custom decks, custom cards, and doubloons.\n"
		+ "This cannot be undone.") % ProfileMgr.get_username()
	dialog.ok_button_text = "Delete Forever"
	dialog.get_cancel_button().text = "Cancel"
	add_child(dialog)
	dialog.confirmed.connect(ProfileMgr.delete_active_profile)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered()

# ---------------------------------------------------------------------------
# Dev doubloon editor
# ---------------------------------------------------------------------------

func _on_doubloon_button_pressed() -> void:
	if not ProfileMgr.has_profile():
		_show_first_run()
		return
	if _doubloon_editor != null:
		return
	var modal: Dictionary = _make_modal(Vector2(440, 0))
	_doubloon_editor = modal["overlay"]
	var content: VBoxContainer = modal["content"]

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "Edit Doubloons", 22)
	content.add_child(title)

	var hint: Label = Label.new()
	hint.text = "Set your doubloon total to test currency-gated features."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	content.add_child(hint)

	var edit: LineEdit = LineEdit.new()
	edit.text = str(CurrencyMgr.get_doubloons_raw())
	edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	edit.add_theme_font_size_override("font_size", 20)
	content.add_child(edit)

	var quick: HBoxContainer = HBoxContainer.new()
	quick.alignment = BoxContainer.ALIGNMENT_CENTER
	quick.add_theme_constant_override("separation", 6)
	for amt: int in [-100, 100, 1000]:
		var qbtn: Button = Button.new()
		qbtn.text = "%+d" % amt
		MenuStyle.style_menu_button(qbtn, 14, 86, 34)
		var delta: int = amt
		qbtn.pressed.connect(func() -> void:
			edit.text = str(maxi(edit.text.to_int() + delta, 0))
		)
		quick.add_child(qbtn)
	var zero_btn: Button = Button.new()
	zero_btn.text = "0"
	MenuStyle.style_menu_button(zero_btn, 14, 60, 34)
	zero_btn.pressed.connect(func() -> void: edit.text = "0")
	quick.add_child(zero_btn)
	content.add_child(quick)

	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)

	var set_btn: Button = Button.new()
	set_btn.text = "Set"
	MenuStyle.style_menu_button(set_btn, 16, 130, 40)
	set_btn.pressed.connect(func() -> void:
		CurrencyMgr.set_doubloons(maxi(edit.text.to_int(), 0))
		_close_doubloon_editor()
	)
	row.add_child(set_btn)

	var cancel: Button = Button.new()
	cancel.text = "Cancel"
	MenuStyle.style_menu_button(cancel, 16, 130, 40)
	cancel.pressed.connect(_close_doubloon_editor)
	row.add_child(cancel)

	content.add_child(row)
	edit.grab_focus()

func _close_doubloon_editor() -> void:
	if _doubloon_editor != null:
		_doubloon_editor.queue_free()
		_doubloon_editor = null
