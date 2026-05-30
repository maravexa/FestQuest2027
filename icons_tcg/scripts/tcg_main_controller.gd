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
const CAMPAIGN_PATH: String = "res://icons_tcg/scenes/campaign_main.tscn"

## Context passed by GameLayerMgr when this scene was pushed.
var context: Dictionary = {}

## Season filter extracted from context.
var season_filter: Array = [Constants.Season.S25, Constants.Season.S26, Constants.Season.S27]

## Stored config for Play Again.
var _last_match_config: Dictionary = {}

## Whether the current/next battle should use sandbox mode.
var _sandbox_mode: bool = false

@onready var _title_label: Label = $CenterContainer/ContentColumn/TitleLabel
@onready var _campaign_btn: Button = $CenterContainer/ContentColumn/CampaignButton
@onready var _quickplay_btn: Button = $CenterContainer/ContentColumn/QuickplayButton
@onready var _sandbox_btn: Button = $CenterContainer/ContentColumn/SandboxButton
@onready var _deck_builder_btn: Button = $CenterContainer/ContentColumn/DeckBuilderButton
@onready var _card_editor_btn: Button = $CenterContainer/ContentColumn/CardEditorButton
@onready var _back_btn: Button = $CenterContainer/ContentColumn/BackButton
@onready var _menu_container: CenterContainer = $CenterContainer

## The shared profile/doubloon top bar overlay.
var _profile_bar: ProfileBar = null

## Active child scenes.
var _guild_select_instance: Control = null
var _battle_instance: Control = null
var _deck_builder_instance: Control = null
var _card_editor_instance: Control = null
var _campaign_instance: Control = null

func _ready() -> void:
	_setup_tcg_menu_styling()
	_profile_bar = ProfileBar.new()
	add_child(_profile_bar)
	_campaign_btn.pressed.connect(_on_campaign_pressed)
	_quickplay_btn.pressed.connect(_on_quickplay_pressed)
	_sandbox_btn.pressed.connect(_on_sandbox_pressed)
	_deck_builder_btn.pressed.connect(_on_deck_builder_pressed)
	_card_editor_btn.pressed.connect(_on_card_editor_pressed)
	_back_btn.pressed.connect(_on_back_pressed)

	# First run: no profile yet → prompt for a username + starter deck before play.
	_profile_bar.check_first_run()

func _setup_tcg_menu_styling() -> void:
	# Black background
	MenuStyle.apply_black_background(self)

	# Title — large, centered (tripled: 36 → 108)
	MenuStyle.style_heading(_title_label, "ICONS & MINIONS", 108)

	# Menu buttons — large, uniform width, centered
	for btn: Button in [_campaign_btn, _quickplay_btn, _sandbox_btn, _deck_builder_btn, _card_editor_btn, _back_btn]:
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

func _on_campaign_pressed() -> void:
	_show_campaign()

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
# Campaign flow
# ---------------------------------------------------------------------------

func _show_campaign() -> void:
	_menu_container.visible = false

	var camp_scene: PackedScene = load(CAMPAIGN_PATH)
	if camp_scene == null:
		push_warning("TCGMainController: could not load campaign_main.tscn")
		_menu_container.visible = true
		return

	_campaign_instance = camp_scene.instantiate()
	add_child(_campaign_instance)
	_campaign_instance.back_requested.connect(_on_campaign_back)

func _on_campaign_back() -> void:
	if _campaign_instance:
		_campaign_instance.queue_free()
		_campaign_instance = null
	_menu_container.visible = true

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
