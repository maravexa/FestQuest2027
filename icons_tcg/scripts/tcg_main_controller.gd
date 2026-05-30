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

## Top-right doubloon total readout (built in code).
var _doubloon_label: Label = null

## Active child scenes.
var _guild_select_instance: Control = null
var _battle_instance: Control = null
var _deck_builder_instance: Control = null
var _card_editor_instance: Control = null

func _ready() -> void:
	_setup_tcg_menu_styling()
	_setup_doubloon_display()
	_quickplay_btn.pressed.connect(_on_quickplay_pressed)
	_sandbox_btn.pressed.connect(_on_sandbox_pressed)
	_deck_builder_btn.pressed.connect(_on_deck_builder_pressed)
	_card_editor_btn.pressed.connect(_on_card_editor_pressed)
	_back_btn.pressed.connect(_on_back_pressed)

## Builds a white doubloon-total readout anchored to the top-right corner.
## The root is a PanelContainer (a Container that fits all children to full-rect),
## so the label is wrapped in a plain Control overlay whose anchors are respected.
func _setup_doubloon_display() -> void:
	var overlay: Control = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)

	_doubloon_label = Label.new()
	_doubloon_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_doubloon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# Anchor to the top-right corner with a small inset.
	_doubloon_label.anchor_left = 1.0
	_doubloon_label.anchor_right = 1.0
	_doubloon_label.anchor_top = 0.0
	_doubloon_label.anchor_bottom = 0.0
	_doubloon_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_doubloon_label.offset_left = -320.0
	_doubloon_label.offset_right = -16.0
	_doubloon_label.offset_top = 16.0
	# White text so it reads against the black title-screen background.
	_doubloon_label.add_theme_font_size_override("font_size", 22)
	_doubloon_label.add_theme_color_override("font_color", Color.WHITE)
	_doubloon_label.add_theme_constant_override("outline_size", 3)
	_doubloon_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	overlay.add_child(_doubloon_label)

	_refresh_doubloon_display()
	CurrencyMgr.doubloons_changed.connect(_on_doubloons_changed)

func _on_doubloons_changed(_new_amount: int) -> void:
	_refresh_doubloon_display()

func _refresh_doubloon_display() -> void:
	if _doubloon_label == null:
		return
	_doubloon_label.text = "Doubloons: %d" % CurrencyMgr.get_doubloons_raw()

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
