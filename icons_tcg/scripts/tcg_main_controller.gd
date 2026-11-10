## TCGMainController — entry point menu for Icons TCG launched through the CyberGIRL.
## Attached to icons_tcg/scenes/tcg_main.tscn.
##
## Back-navigation contract:
##   - Implements setup(context: Dictionary) — called by GameLayerMgr after instantiation.
##   - Uses GameLayerMgr.pop_layer() to go back — never queue_free() itself.
##   - Never directly references the parent layer — communicates via signals or autoloads only.
class_name TCGMainController
extends PanelContainer

## Reaches StatsMgr through the scene tree rather than its global autoload identifier.
## StatsMgr is part of the ProfileMgr autoload cluster whose cyclic dependency makes its
## compile-time global identifier resolve non-deterministically as "Identifier not found"
## (see profile_manager.gd::_sibling for the full rationale). The /root/ lookup resolves at
## runtime — StatsMgr is always registered by the time a match controller is on screen.
func _stats() -> Node:
	return get_node("/root/StatsMgr")

func _achievements() -> Node:
	return get_node("/root/AchievementMgr")

func _profile() -> Node:
	return get_node("/root/ProfileMgr")

const BRACKET_SELECTOR_PATH: String = "res://icons_tcg/scenes/bracket_selector.tscn"
const PostMatchBatch = preload("res://icons_tcg/scripts/persistence/tcg_postmatch_batch.gd")
const TournamentRecovery = preload("res://icons_tcg/scripts/persistence/tcg_tournament_progress.gd")
var _tournament_record: Dictionary = {}
const SessionRecovery = preload("res://icons_tcg/scripts/persistence/tcg_session_coordinator.gd")
const SessionCodec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
var _resume_match_button: Button

const CARD_BATTLE_PATH: String = "res://icons_tcg/scenes/card_battle.tscn"
const GUILD_SELECT_PATH: String = "res://icons_tcg/scenes/guild_select.tscn"
const CAMPAIGN_PATH: String = "res://icons_tcg/scenes/campaign_main.tscn"
const MULTIPLAYER_BROWSER_PATH: String = "res://icons_tcg/scenes/multiplayer_browser.tscn"
const MULTIPLAYER_LOBBY_PATH: String = "res://icons_tcg/scenes/multiplayer_lobby.tscn"
const MULTIPLAYER_BATTLE_VIEW_PATH: String = "res://icons_tcg/scenes/multiplayer_battle_view.tscn"

# --- Optional sections, resolved by PATH so a product can leave them out of the pack -------------
#
# LAN multiplayer and the shared Mods screen are whole SECTIONS of this menu that not every product
# ships. The web build has neither: a browser tab cannot broadcast UDP for the server browser, cannot
# accept an inbound ENet connection, and has no filesystem for a player to install a mod pack into —
# so both are entered from nowhere there (BuildProfile.has_lan_multiplayer / has_mods_menu).
#
# Naming their classes here would resolve them at PARSE time and make the files impossible to leave
# out of the pack no matter what the preset says. That is the same rule the disable_3d seams follow
# (docs/systems/build/icons-tcg.md -> "The rule this imposes on the code"), applied to a PRODUCT axis
# instead of an engine one — and it is why the vars below are typed Node/Control rather than by class.
const MULTIPLAYER_SESSION_PATH: String = "res://icons_tcg/scripts/net/multiplayer_session.gd"
const NET_TOURNAMENT_BRIDGE_PATH: String = "res://icons_tcg/scripts/net/net_tournament_bridge.gd"
const TOURNAMENT_LEADER_PATH: String = "res://icons_tcg/scripts/tournament_leader_controller.gd"
const TOURNAMENT_CLIENT_PATH: String = "res://icons_tcg/scripts/tournament_client_controller.gd"
const UNIFIED_MODS_PATH: String = "res://shared/ui/unified_mods.gd"

## Loaded optional-section scripts, keyed by path. Cached because these are hit per screen open, and
## null-safe: a product that excluded the file gets null, which every call site below already has to
## handle since the entry point was gated before it got here.
var _optional_scripts: Dictionary = {}

func _optional_script(path: String) -> GDScript:
	if not _optional_scripts.has(path):
		_optional_scripts[path] = load(path) as GDScript
	return _optional_scripts[path] as GDScript

## Context passed by GameLayerMgr when this scene was pushed.
var context: Dictionary = {}

## Season filter extracted from context. Defaults to Season 25 alone — what a fresh profile has —
## and is narrowed to the profile's unlocked seasons by _build_season_filter() whatever a host asks
## for, so a launch context can widen this only as far as the player has actually earned.
var season_filter: Array = [Constants.Season.S25]

## Stored config for Play Again.
var _last_match_config: Dictionary = {}

## Whether the current/next battle is a Campaign match (player's active deck vs a
## random S25 AI deck). Drives post-game navigation back to the Campaign menu.
var _campaign_mode: bool = false

## Doubloon-reward multiplier for the current match (1.0 for Quickplay; the tier's
## multiplier for Campaign). Applied to the base reward in _award_match_doubloons.
var _reward_multiplier: float = 1.0

## Rarity tier id of the active Campaign match ("common"/"odd"/"rare"/"exotic"), used
## to credit the win toward the tier-unlock track. Empty outside Campaign mode.
var _campaign_tier_id: String = ""

## The season of the Campaign bounty currently being played. Each season runs its OWN copy of the
## rarity-tier unlock track, so a win has to be recorded against the season it was won in — an S26
## Common win must not advance S25's Odd tier. Set from the bounty poster; defaults to S25 for any
## path that starts a campaign match without going through the board.
var _campaign_season: int = Constants.Season.S25

## The tutorial lesson in progress ("tutorial_1" … "tutorial_5"), or "" for every other match.
## A tutorial win pays TutorialLevels.COMPLETION_DOUBLOONS and records lesson completion.
## Lessons have no bounty-track advance, defeat penalty, or post-game slot machine; Continue
## returns to the bounty board.
var _tutorial_level_id: String = ""

## The Exotic Icon the Tournament bounty poster advertised for the run in progress — guaranteed to
## the champion (outright from the Winners bracket, on a coin flip from the Losers bracket).
var _tournament_bounty_card_id: StringName = &""
var _tournament_active: bool = false
## One-based index of the player's current match, or zero outside a tournament.
var _tournament_round: int = 0

## Double-elimination tournament run (the "Tournament" Campaign tier). The run is an 8-entrant
## bracket with a single grand final and no reset: the player plays their own matches as real battles while every other match is
## auto-resolved. The bracket view is shown between matches; the run reports each player result
## back through the reward provider. Null outside a tournament.
var _tournament_run: TournamentRun = null
var _tournament_view: Control = null
var _tournament_current_match_id: StringName = &""
## Guards against folding the same match's result into the bracket twice (the reward provider
## can be reached once per match, but be defensive).
var _tournament_reported: bool = false

## Campaign loss penalty. Losing a Campaign match (any tier) deducts doubloons so players
## can't bail out of a losing match for free. The penalty is LOSS_PENALTY_FRACTION (40%) of
## the win-reward range, rolled randomly across that scaled range and then multiplied by the
## same tier multiplier a win would have used. Quickplay/Sandbox losses are never penalized.
const LOSS_PENALTY_FRACTION: float = 0.4

## Per-tier softening of the loss penalty, applied on top of LOSS_PENALTY_FRACTION and the tier
## multiplier. The Common and Rare bounties are where players grind and experiment, so a defeat
## there costs half of what the flat formula would charge; Odd / Exotic / Tournament are unscaled
## (a missing entry means 1.0). Keyed by the Campaign tier ids in CampaignMainController.TIERS.
const LOSS_PENALTY_TIER_SCALE: Dictionary = {
	"common": 0.5,
	"rare": 0.5,
}

## The full doubloon win-reward range before the tier multiplier — the floor of the lowest
## HP band and the full-health ceiling produced by _compute_base_reward (an HP-scaled 15–50).
## The loss penalty draws a random value across 40% of this same range.
const WIN_REWARD_MIN: int = 15
const WIN_REWARD_MAX: int = 50

@onready var _icons_word: Label = $Frame/Row/ContentColumn/TitleRow/IconsWord
@onready var _amp_word: Label = $Frame/Row/ContentColumn/TitleRow/AmpWord
@onready var _minions_word: Label = $Frame/Row/ContentColumn/TitleRow/MinionsWord
@onready var _campaign_btn: Button = $Frame/Row/ContentColumn/CampaignButton
@onready var _quickplay_btn: Button = $Frame/Row/ContentColumn/QuickplayButton
@onready var _multiplayer_btn: Button = $Frame/Row/ContentColumn/MultiplayerButton
@onready var _mods_btn: Button = $Frame/Row/ContentColumn/ModsButton
@onready var _exit_btn: Button = $Frame/Row/ContentColumn/ExitButton
@onready var _menu_container: Control = $Frame

## The title row's word-tiles, left-to-right, themed from the tcg_menu UITheme's title_word_<i>
## styles in _apply_theme().
var _title_words: Array[Label] = []
var _elements_title_material: ShaderMaterial = null

## The shared profile/doubloon top bar overlay.
var _profile_bar: ProfileBar = null

## Active child scenes.
var _guild_select_instance: Control = null
var _battle_instance: Control = null
var _campaign_instance: Control = null
var _mods_instance: Control = null
var _elements_instance: Control = null

## Multiplayer (LAN) flow. The session node is reparented to /root (fixed name) so RPC paths
## match across peers; it persists across the browser → lobby → battle transitions and is torn
## down when the player backs out of the multiplayer flow entirely.
var _mp_session: Node = null  # MultiplayerSession; see MULTIPLAYER_SESSION_PATH
var _mp_browser_instance: Control = null
var _mp_lobby_instance: Control = null
var _mp_battle_instance: Control = null
## LAN tournament: the orchestration bridge (reparented to /root) + the active leader/contestant
## screen. Mounted when the host presses "Start Tournament" in the lobby.
var _mp_tournament_bridge: Node = null  # NetTournamentBridge; see NET_TOURNAMENT_BRIDGE_PATH
var _mp_tournament_instance: Control = null

func _ready() -> void:
	preload("res://shared/ui/design/main_menu_layout.gd").install.call_deferred(self)
	_setup_tcg_menu_styling()
	_resume_match_button = Button.new()
	_resume_match_button.name = "ResumeMatchButton"
	_resume_match_button.text = "RESUME MATCH"
	_resume_match_button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_quickplay_btn.get_parent().add_child(_resume_match_button)
	_quickplay_btn.get_parent().move_child(_resume_match_button, _quickplay_btn.get_index())
	_resume_match_button.pressed.connect(_resume_saved_match)
	_refresh_resume_entry.call_deferred()
	_profile().profile_switched.connect(func(_id: String, _name: String): _refresh_resume_entry())
	_profile().profile_created.connect(func(_name: String): _refresh_resume_entry())
	# Menu music. Unconditional on purpose: this controller is the Icons TCG root, so it is the one
	# screen every route into the game passes through — the standalone build boots straight here,
	# and returning from a battle or the CyberGIRL lands here too. play_music() no-ops on the track
	# already playing, so the loop rides across all of that instead of restarting each time.
	AudioMgr.play_music(&"menu")
	_profile_bar = ProfileBar.new()
	# The ✕ is on EVERY screen, including this one. Here there is no parent screen to return to, so
	# it does what the menu's EXIT item does — leaves the game — and is the one ✕ in the game that
	# asks first, because the press is unrecoverable.
	#
	# Left unset in the browser: ProfileBar builds no ✕ when exit_action is invalid, and a build
	# that cannot end its own session (BuildProfile.can_quit) has nothing for the button to do.
	if BuildProfile.can_quit():
		_profile_bar.exit_action = _confirm_exit_game
	add_child(_profile_bar)
	_profile_bar.prewarm_editor.call_deferred()

	# The achievement-unlock popup floats above every Icons & Minions screen. Mounting it once
	# here (the Icons TCG root) covers the menus, the Campaign board, battles, the shop / deck
	# builder, and the Player Profile, since all of those live under this controller.
	add_child(AchievementPopup.new())

	# Opening the game is a chance to catch up any achievements already earned (e.g. on a
	# profile that progressed before this update shipped). The banner and shop-card checks here also
	# seed their already-unlocked state silently so neither replays as popups on launch.
	_achievements().check_all()
	_profile().check_banner_unlocks()
	_stats().check_shop_card_unlocks()
	_campaign_btn.pressed.connect(_on_campaign_pressed)
	_quickplay_btn.pressed.connect(_on_quickplay_pressed)
	_multiplayer_btn.pressed.connect(_on_multiplayer_pressed)
	_mods_btn.pressed.connect(_on_mods_pressed)
	# Same confirmed exit as the top bar's ✕ — one action, one behaviour, whichever control fires it.
	_exit_btn.pressed.connect(_confirm_exit_game)

	# Three menu items the browser cannot honour, hidden rather than left to fail: LAN needs a UDP
	# broadcast and an inbound ENet connection, MODS needs a filesystem to install a pack into, and
	# EXIT needs a process to end. The two that remain — CAMPAIGN and QUICKPLAY — are SIZE_EXPAND_FILL,
	# so they take the freed height rather than leaving a gap. See BuildProfile.
	_multiplayer_btn.visible = BuildProfile.has_lan_multiplayer()
	_mods_btn.visible = BuildProfile.has_mods_menu()
	_exit_btn.visible = BuildProfile.can_quit()

	UIThemeMgr.theme_changed.connect(_on_theme_changed)
	_apply_theme()

	# Seed keyboard/controller focus on the first menu button so arrows / the D-pad navigate
	# immediately (Godot's default ui_* actions already carry joypad bindings).
	_campaign_btn.grab_focus.call_deferred()


	# First run: no profile yet → prompt for a username + starter deck before play.
	_profile_bar.check_first_run()
	_profile().profile_created.connect(func(_name: String) -> void: _offer_ruleset_onboarding.call_deferred(true))
	_profile().profile_switched.connect(func(_id: String, _name: String) -> void: _offer_ruleset_onboarding.call_deferred(true))
	var mod_loader := get_node_or_null("/root/ModLoader")
	if mod_loader != null:
		mod_loader.mod_enabled_changed.connect(func(_id: StringName, enabled: bool) -> void:
			_apply_theme()
			if enabled: _offer_ruleset_onboarding.call_deferred(true))
	_offer_ruleset_onboarding.call_deferred()


## ESC / pad-B at the top menu = the EXIT button. Only while the menu itself is showing — every
## submenu and overlay is deeper in the tree, so it consumes cancel before this (the subtree root)
## is offered the press.
##
## This is the one Esc in the game that still asks. Backing out of a MENU is instant everywhere,
## because it is one keypress to undo; backing out of the TITLE screen ends the session, so it goes
## through the same confirmation the ✕ and the EXIT item use.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel") or not _menu_container.visible:
		return
	# In the browser there is nothing to confirm — Esc would open a dialog whose only outcome is a
	# frozen canvas. Leave the press unhandled so the browser's own Esc behaviour stands.
	if not BuildProfile.can_quit():
		return
	get_viewport().set_input_as_handled()
	_confirm_exit_game()

func _setup_tcg_menu_styling() -> void:
	# Black background
	MenuStyle.apply_black_background(self)

	# Title — three coloured words over transparent containers, each glyph painted in its
	# own colour with a thick text outline (font size kept at 108). The outline is doubled
	# (8 → 16) for a much heavier text border.
	# ICONS: purple text / thick gold outline. &: light-grey text / white outline.
	# MINIONS: bronze text / thick silver outline.
	MenuStyle.style_heading_word(_icons_word, "ICONS", Color("#8E44AD"), MenuStyle.COIN_GOLD, 16, 108)
	MenuStyle.style_heading_word(_amp_word, "&", Color("#C8C8C8"), Color.WHITE, 16, 108)
	MenuStyle.style_heading_word(_minions_word, "MINIONS", Color("#CD7F32"), Color("#C0C0C0"), 16, 108)
	# Left-to-right order must match UIThemeMgr.TITLE_WORDS[&"tcg_menu"] (title_word_0..2).
	_title_words.assign([_icons_word, _amp_word, _minions_word])
	_icons_word.get_parent().resized.connect(_sync_elements_title_gradient)

	# Menu buttons span the title's width and split the remaining height evenly: fill the
	# column horizontally (its width is set by the title), expand to share the vertical
	# space, and drop any fixed min size so the layout — not the text — drives their shape.
	var buttons: Array[Button] = [_campaign_btn, _quickplay_btn, _multiplayer_btn, _mods_btn, _exit_btn]
	for btn: Button in buttons:
		MenuStyle.style_menu_button(btn)
		btn.size_flags_horizontal = Control.SIZE_FILL
		btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2.ZERO
		btn.clip_text = true
		# Menu button text reads from the left edge rather than centred.
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT

	# EXIT reads as the destructive/leave action: red fill, white border + text.
	MenuStyle.style_exit_button(_exit_btn)
	# MODS wears the shared orange mod badge — every route into mod content is orange the way
	# every developer tool is green. It is theme-proof (MenuStyle.SEMANTIC_COLOR_META), so it can
	# stay in the themed button list below without being repainted.
	MenuStyle.style_mod_button(_mods_btn)
	MenuStyle.style_campaign_button(_campaign_btn)
	MenuStyle.style_quick_play_button(_quickplay_btn)
	MenuStyle.style_multiplayer_button(_multiplayer_btn)

	# Normalize the text to one responsive size shared by every button, scaled to 85%
	# (15% smaller than the previous full-size fit).
	MenuStyle.normalize_button_fonts(buttons, 40, 20, 1.0, true)


## Re-themes the menu (background + plain buttons) from the tcg_menu UITheme. Exit keeps its
## semantic red; normalize_button_fonts owns the font sizes, so this only recolours.
func _on_theme_changed(context_id: StringName) -> void:
	if context_id == &"tcg_menu":
		_apply_theme()


func _apply_theme() -> void:
	var t: UITheme = UIThemeMgr.get_theme(&"tcg_menu")
	MenuStyle.apply_themed_background(self, t)
	for btn: Button in [_campaign_btn, _quickplay_btn, _multiplayer_btn, _mods_btn, _resume_match_button]:
		if is_instance_valid(btn):
			MenuStyle.apply_button_theme(btn, t)
	# Title words (ICONS / & / MINIONS) restyle from the per-word title_word_<i> styles.
	for i: int in _title_words.size():
		MenuStyle.apply_title_word_theme(_title_words[i], UIThemeMgr.get_text_style(&"tcg_menu", StringName("title_word_%d" % i)))
	_refresh_title_brand()


## The active provider owns brand words and may supply a continuous title palette.
func _refresh_title_brand() -> void:
	var identity := TCGRulesetHost.active_provider().display_identity()
	var words: Array = identity.get("title_words", ["ICONS", "&", "MINIONS"])
	_icons_word.text = str(words[0])
	_amp_word.text = str(words[1])
	_minions_word.text = str(words[2])
	_amp_word.visible = not _amp_word.text.is_empty()
	var source: Array = identity.get("title_palette", [])
	if source.size() < 2:
		for i: int in _title_words.size():
			var label: Label = _title_words[i]
			label.material = null
			MenuStyle.apply_title_word_theme(label,
				UIThemeMgr.get_text_style(&"tcg_menu", StringName("title_word_%d" % i)))
		return
	if _elements_title_material == null:
		var gradient := Gradient.new()
		var offsets := PackedFloat32Array()
		var colors := PackedColorArray()
		for index in source.size():
			offsets.append(float(index) / float(source.size() - 1))
			colors.append(source[index])
		gradient.offsets = offsets
		gradient.colors = colors
		var palette := GradientTexture1D.new()
		palette.width = 512
		palette.gradient = gradient
		var shader := Shader.new()
		shader.code = """
shader_type canvas_item;
uniform sampler2D palette;
uniform float gradient_left = 0.0;
uniform float gradient_right = 1.0;
void fragment() {
	vec4 glyph = texture(TEXTURE, UV);
	float t = clamp((SCREEN_UV.x - gradient_left) / max(gradient_right - gradient_left, 0.0001), 0.0, 1.0);
	vec3 fill_tint = texture(palette, vec2(t, 0.5)).rgb;
	vec3 border_tint = texture(palette, vec2(1.0 - t, 0.5)).rgb;
	float outline_pass = 1.0 - step(0.5, max(COLOR.r, max(COLOR.g, COLOR.b)));
	vec3 tint = mix(fill_tint, border_tint, outline_pass);
	COLOR = vec4(tint, glyph.a * COLOR.a);
}
"""
		_elements_title_material = ShaderMaterial.new()
		_elements_title_material.shader = shader
		_elements_title_material.set_shader_parameter("palette", palette)
	_icons_word.material = _elements_title_material
	_minions_word.material = _elements_title_material
	# Theme colors act as pass markers: the shader paints the white fill marker
	# forward and the black outline marker through the reversed element palette.
	for label: Label in [_icons_word, _minions_word]:
		label.add_theme_color_override("font_color", Color.WHITE)
		label.add_theme_color_override("font_outline_color", Color.BLACK)
	_sync_elements_title_gradient.call_deferred()


func _sync_elements_title_gradient() -> void:
	if _elements_title_material == null or TCGRulesetHost.active_provider().display_identity().get("title_palette", []).is_empty() or not is_inside_tree():
		return
	var viewport_width := maxf(1.0, get_viewport_rect().size.x)
	var left := minf(_icons_word.get_global_rect().position.x, _minions_word.get_global_rect().position.x)
	var right := maxf(_icons_word.get_global_rect().end.x, _minions_word.get_global_rect().end.x)
	_elements_title_material.set_shader_parameter("gradient_left", left / viewport_width)
	_elements_title_material.set_shader_parameter("gradient_right", right / viewport_width)


## Called by GameLayerMgr immediately after instantiation.
func setup(ctx: Dictionary) -> void:
	context = ctx
	if ctx.has("season_filter"):
		season_filter = ctx["season_filter"]

## Builds the season filter: the launch context's seasons narrowed to those the profile has
## unlocked, then MOD appended if any mods are loaded AND enabled (a pack toggled off on the Mods
## screen doesn't count). Content packs carry their own load gating, so MOD is never subject to
## the season unlock track.
func _build_season_filter() -> Array:
	var seasons: Array = _stats().filter_unlocked_seasons(season_filter)
	var mod_loader := get_node_or_null("/root/ModLoader")
	if mod_loader:
		for mod: Dictionary in mod_loader.get_loaded_mods():
			if bool(mod.get("enabled", true)):
				if not seasons.has(Constants.Season.MOD):
					seasons.append(Constants.Season.MOD)
				break
	return seasons

# ---------------------------------------------------------------------------
# Button handlers
# ---------------------------------------------------------------------------

func _on_campaign_pressed() -> void:
	var provider := TCGRulesetHost.active_provider()
	if provider != TCGRulesetHost.core_provider():
		_open_provider_screen("campaign", {}, provider)
		return
	_show_campaign()

func _on_quickplay_pressed() -> void:
	_campaign_mode = false
	_tutorial_level_id = ""
	_reward_multiplier = 1.0
	_show_guild_select()

func _on_multiplayer_pressed() -> void:
	var provider := TCGRulesetHost.active_provider()
	if provider != TCGRulesetHost.core_provider():
		_open_provider_screen("multiplayer", {}, provider)
		return
	_show_multiplayer_browser()


## The active ruleset owns its child flow; the TCG root retains navigation and profile chrome.
func _open_provider_screen(mode: String, config: Dictionary = {}, provider: TCGRulesetProvider = TCGRulesetHost.active_provider()) -> void:
	if not provider.ensure_entry(self, _open_provider_screen.bind(mode, config, provider)):
		return
	if _elements_instance != null:
		return
	var screen: Control = provider.create_route(mode, config)
	if screen == null:
		return
	var contract_error := TCGRulesetProvider.screen_contract_error(screen)
	if not contract_error.is_empty():
		push_warning("Ruleset '%s' route '%s' %s." % [provider.ruleset_id(), mode, contract_error])
		TCGRulesetProvider.release_rejected_screen(screen)
		return
	_elements_instance = screen
	screen.closed.connect(_close_provider_screen.bind(screen.get_instance_id()), CONNECT_DEFERRED)
	if _guild_select_instance != null:
		_guild_select_instance.hide()
		_guild_select_instance.process_mode = Node.PROCESS_MODE_DISABLED
	_hide_current_menu()
	_profile_bar.hide()
	add_child(screen)

func _close_provider_screen(screen_id: int) -> void:
	if is_instance_valid(_elements_instance) and _elements_instance.get_instance_id() == screen_id:
		_close_elements_screen()

func _close_elements_screen() -> void:
	if _elements_instance != null:
		remove_child(_elements_instance)
		_elements_instance.queue_free()
		_elements_instance = null
	if _guild_select_instance != null:
		_guild_select_instance.show()
		_guild_select_instance.process_mode = Node.PROCESS_MODE_INHERIT
		_guild_select_instance._queue_catalog_refresh()
	else:
		_restore_after_submenu()

func _on_mods_pressed() -> void:
	_show_mods()

## EXIT. In the full build this pops the Icons TCG layer, handing control back to whatever hosts
## it — the CyberGIRL stack, or the title screen via GameLayerMgr's standalone-return fallback.
## In the portable Icons TCG standalone there is no host above this screen: it IS the root scene,
## so EXIT leaves the game.
## Asks before leaving the game, then leaves. Wired to the top bar's ✕ (see _build_ui): every other
## screen's ✕ steps back one screen and is trivially undone, but from the title screen there is
## nothing above to return to, so the press ends the session and has to be confirmed.
func _confirm_exit_game() -> void:
	if GameLayerMgr.standalone_return_scene == "res://icons_mini/scenes/mini_main.tscn":
		_on_back_pressed()
		return
	var dialog: StyledConfirmDialog = StyledConfirmDialog.new()
	var leaving: String = "Exit Icons & Minions?" if BuildProfile.is_tcg_only() else "Leave Icons & Minions?"
	dialog.setup(leaving, "Your profile and decks are already saved.", "Exit", "Stay")
	dialog.confirmed.connect(_on_back_pressed)
	add_child(dialog)
	dialog.popup()

func _on_back_pressed() -> void:
	if BuildProfile.is_tcg_only():
		AudioMgr.request_quit()
		return
	GameLayerMgr.pop_layer()

## Esc/back hook invoked by the CyberGIRL so the Escape key steps back one screen exactly like
## the on-screen Back button. Backs out whichever internal sub-screen is open — deepest first, so
## a flow launched from Mods returns to Mods — and returns true to mark Esc consumed. Returns
## false only when the bare main menu is showing, signalling the CyberGIRL to pop this whole layer
## (matching the Exit button). A live battle owns its own Esc (selection cancel), so while one is
## running this reports the event consumed without navigating away.
func handle_back() -> bool:
	if is_instance_valid(_resumed_rewards):
		_close_resumed_rewards()
		return true
	if _elements_instance != null:
		return true # Its own shared controls own match exit and nested overlays.
	if _battle_instance != null:
		return true
	# Multiplayer flow, deepest first: tournament / battle view → lobby → browser.
	if _mp_tournament_instance != null:
		_on_mp_tournament_exit()
		return true
	if _mp_battle_instance != null:
		_on_mp_battle_exit()
		return true
	if _mp_lobby_instance != null:
		_on_mp_lobby_back()
		return true
	if _mp_browser_instance != null:
		_on_mp_browser_back()
		return true
	if _guild_select_instance != null:
		_on_guild_select_back()
		return true
	# The tournament bracket overview sits on top of the (hidden) Campaign screen; backing out of
	# it leaves the tournament and returns to the Campaign board.
	if _tournament_view != null and _tournament_view.visible:
		_exit_tournament()
		return true
	if _campaign_instance != null:
		_on_campaign_back()
		return true
	if _mods_instance != null:
		_on_mods_back()
		return true
	return false

# ---------------------------------------------------------------------------
# Submenu navigation helpers — the active "menu" is the Mods submenu when it is open,
# otherwise the main menu. Sub-flows (guild select, battle, multiplayer) hide whichever is
# active and restore it when they finish, so a flow launched from Mods returns to Mods rather
# than dropping back to the main menu.
# ---------------------------------------------------------------------------

func _hide_current_menu() -> void:
	if _mods_instance != null:
		_mods_instance.visible = false
	else:
		_menu_container.visible = false

func _restore_after_submenu() -> void:
	_refresh_resume_entry()
	if _profile_bar != null:
		_profile_bar.visible = _mods_instance == null
	if _mods_instance != null:
		_mods_instance.visible = true
	else:
		_menu_container.visible = true
		# Returning to the menu re-seeds keyboard/controller focus (the submenu owned it).
		_campaign_btn.grab_focus.call_deferred()

# ---------------------------------------------------------------------------
# Mods submenu flow (the Deck/Card Editor and Dev Tools toggles are self-contained,
# handled inside UnifiedMods via DevTools)
# ---------------------------------------------------------------------------

## Opens the SHARED Mods screen — the same UnifiedMods every other mini-game shows. Icons & Minions
## used to carry its own near-identical copy (ModsController + mods.tscn), which is why a change made
## to the shared screen appeared everywhere except here; the copy is gone and this is the one screen.
func _show_mods() -> void:
	# Resolved BEFORE anything is hidden: a product that excluded the Mods screen must not be left
	# staring at a blank page. Its MODS button is hidden anyway, so this is belt and braces.
	var mods_script: GDScript = _optional_script(UNIFIED_MODS_PATH)
	if mods_script == null:
		return
	_menu_container.visible = false
	if _profile_bar != null:
		_profile_bar.visible = false  # UnifiedMods hosts its own bar; avoid a double bar.
	var mods: Control = mods_script.new()
	mods.game_context = DevCheats.Game.ICONS_MINIONS
	var ruleset := TCGRulesetHost.active_provider().ruleset_id()
	mods.game_id = &"icons_and_minions" if ruleset == &"core_tcg" else ruleset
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
# Multiplayer (LAN) flow: server browser → lobby → networked battle view
#
# The MultiplayerSession owns the ENet peer + LAN advertising for the whole flow. It is
# reparented to /root under a fixed name so every peer resolves the same RPC node path, and so
# it keeps running even while a parent layer is process-disabled. It is created lazily when the
# browser opens and torn down when the player leaves the flow entirely (browser/battle Back),
# but survives the browser → lobby → battle transitions in between.
# ---------------------------------------------------------------------------

func _ensure_mp_session() -> void:
	if _mp_session != null and is_instance_valid(_mp_session):
		return
	var session_script: GDScript = _optional_script(MULTIPLAYER_SESSION_PATH)
	if session_script == null:
		return  # product does not ship LAN multiplayer; the entry point is hidden there
	_mp_session = session_script.new()
	_mp_session.name = String(session_script.SESSION_NODE_NAME)
	get_tree().root.call_deferred("add_child", _mp_session)
	# Handle match/tournament start at the SESSION level (not just from the lobby) so a peer that
	# connects mid-match — a live-joining or reconnecting spectator — is routed straight into the
	# battle/tournament screen by the host's targeted start RPC, whatever screen they are on.
	_mp_session.version_confirmation_required.connect(_on_mp_version_confirmation)
	_mp_session.match_starting.connect(_on_mp_match_starting)
	# Fires on every peer when the host starts a tournament (parallel to match_starting for 1v1).
	_mp_session.tournament_starting.connect(_on_mp_tournament_starting)

func _on_mp_version_confirmation(peer_id: int, player_name: String, build_version: String) -> void:
	# CanvasLayer keeps late-join prompts visible over the lobby, battle and tournament alike.
	var source: Node = _mp_session
	var layer := CanvasLayer.new()
	layer.layer = 100
	source.add_child(layer)
	var dialog := StyledConfirmDialog.new()
	layer.add_child(dialog)
	dialog.setup("VERSION MISMATCH — %s" % player_name,
		source.compatibility_warning(Constants.BUILD_VERSION, build_version), "Allow Join", "Decline")
	dialog.confirmed.connect(func() -> void: source.resolve_version_check(peer_id, true))
	dialog.canceled.connect(func() -> void: source.resolve_version_check(peer_id, false))
	source.version_check_finished.connect(func(id: int) -> void:
		if id == peer_id and is_instance_valid(layer):
			layer.queue_free())
	dialog.popup()

func _teardown_mp_session() -> void:
	if _mp_session != null and is_instance_valid(_mp_session):
		_mp_session.leave()
		_mp_session.queue_free()
	_mp_session = null

func _show_multiplayer_browser() -> void:
	_hide_current_menu()
	_ensure_mp_session()

	var scene: PackedScene = load(MULTIPLAYER_BROWSER_PATH)
	if scene == null:
		push_warning("TCGMainController: could not load multiplayer_browser.tscn")
		_teardown_mp_session()
		_restore_after_submenu()
		return

	_mp_browser_instance = scene.instantiate()
	_mp_browser_instance.session = _mp_session
	add_child(_mp_browser_instance)
	_mp_browser_instance.back_requested.connect(_on_mp_browser_back)
	_mp_browser_instance.lobby_entered.connect(_show_multiplayer_lobby)

func _on_mp_browser_back() -> void:
	if _mp_browser_instance:
		_mp_browser_instance.queue_free()
		_mp_browser_instance = null
	_teardown_mp_session()
	_restore_after_submenu()

func _show_multiplayer_lobby() -> void:
	if _mp_browser_instance:
		_mp_browser_instance.queue_free()
		_mp_browser_instance = null

	var scene: PackedScene = load(MULTIPLAYER_LOBBY_PATH)
	if scene == null:
		push_warning("TCGMainController: could not load multiplayer_lobby.tscn")
		_on_mp_browser_back()
		return

	_mp_lobby_instance = scene.instantiate()
	_mp_lobby_instance.session = _mp_session
	add_child(_mp_lobby_instance)
	_mp_lobby_instance.back_requested.connect(_on_mp_lobby_back)
	# The transition into the battle is driven by the session's match_starting (wired in
	# _ensure_mp_session), so it works for a mid-match joiner too — the lobby's own match_started
	# signal is left unconnected to avoid mounting the battle twice.

func _on_mp_lobby_back() -> void:
	if _mp_lobby_instance:
		_mp_lobby_instance.queue_free()
		_mp_lobby_instance = null
	# Leaving the lobby disconnects but stays in the multiplayer flow — return to the browser.
	if _mp_session != null and is_instance_valid(_mp_session):
		_mp_session.leave()
	_show_multiplayer_browser()

## Fires on every peer when a 1v1 match starts — including, via a targeted RPC, a peer that joined
## (or rejoined) mid-match. Mounts the battle view, tearing down whichever pre-match screen the peer
## was on. Idempotent: ignored if the battle view is already up.
func _on_mp_match_starting(config: Dictionary) -> void:
	if _mp_battle_instance != null and is_instance_valid(_mp_battle_instance):
		return  # already in the battle
	if _mp_browser_instance:
		_mp_browser_instance.queue_free()
		_mp_browser_instance = null
	if _mp_lobby_instance:
		_mp_lobby_instance.queue_free()
		_mp_lobby_instance = null

	var scene: PackedScene = load(MULTIPLAYER_BATTLE_VIEW_PATH)
	if scene == null:
		push_warning("TCGMainController: could not load multiplayer_battle_view.tscn")
		_on_mp_browser_back()
		return

	_mp_battle_instance = scene.instantiate()
	_mp_battle_instance.session = _mp_session
	_mp_battle_instance.config = config
	add_child(_mp_battle_instance)
	_mp_battle_instance.exit_requested.connect(_on_mp_battle_exit)

func _on_mp_battle_exit() -> void:
	if _mp_battle_instance:
		_mp_battle_instance.queue_free()
		_mp_battle_instance = null
	_teardown_mp_session()
	_restore_after_submenu()

# ---------------------------------------------------------------------------
# LAN tournament flow (leader = host referee; everyone else = contestant/spectator)
# ---------------------------------------------------------------------------

func _ensure_mp_tournament_bridge() -> void:
	if _mp_tournament_bridge != null and is_instance_valid(_mp_tournament_bridge):
		return
	var bridge_script: GDScript = _optional_script(NET_TOURNAMENT_BRIDGE_PATH)
	if bridge_script == null:
		return
	_mp_tournament_bridge = bridge_script.new()
	_mp_tournament_bridge.name = String(bridge_script.BRIDGE_NODE_NAME)
	_mp_tournament_bridge.session = _mp_session
	# Anchored at /root (fixed name) so the RPC path matches across peers and survives a parent
	# layer being process-disabled — same pattern as the session and match bridge.
	get_tree().root.add_child(_mp_tournament_bridge)

func _teardown_mp_tournament_bridge() -> void:
	if _mp_tournament_bridge != null and is_instance_valid(_mp_tournament_bridge):
		_mp_tournament_bridge.queue_free()
	_mp_tournament_bridge = null

## Fires on every peer when the host starts a tournament. The host mounts the leader (referee)
## screen; everyone else mounts the contestant/spectator screen. Both follow the same bridge.
func _on_mp_tournament_starting(_config: Dictionary) -> void:
	if _mp_tournament_instance != null:
		return  # already in a tournament screen
	# Tear down whichever pre-tournament screen this peer was on (lobby normally; the browser too for
	# a peer that connected mid-tournament and gets the targeted start before the lobby is built).
	if _mp_browser_instance:
		_mp_browser_instance.queue_free()
		_mp_browser_instance = null
	if _mp_lobby_instance:
		_mp_lobby_instance.queue_free()
		_mp_lobby_instance = null
	_hide_current_menu()
	if _profile_bar != null:
		_profile_bar.visible = false
	_ensure_mp_tournament_bridge()

	var session_script: GDScript = _optional_script(MULTIPLAYER_SESSION_PATH)
	if _mp_session != null and session_script != null and _mp_session.role == session_script.Role.HOST:
		var leader: Control = _optional_script(TOURNAMENT_LEADER_PATH).new()
		leader.session = _mp_session
		leader.bridge = _mp_tournament_bridge
		_mp_tournament_instance = leader
		add_child(leader)
		leader.exit_requested.connect(_on_mp_tournament_exit)
	else:
		var client: Control = _optional_script(TOURNAMENT_CLIENT_PATH).new()
		client.session = _mp_session
		client.bridge = _mp_tournament_bridge
		_mp_tournament_instance = client
		add_child(client)
		client.exit_requested.connect(_on_mp_tournament_exit)

func _on_mp_tournament_exit() -> void:
	if _mp_tournament_instance:
		_mp_tournament_instance.queue_free()
		_mp_tournament_instance = null
	_teardown_mp_tournament_bridge()
	_teardown_mp_session()
	if _profile_bar != null:
		_profile_bar.visible = true
	_restore_after_submenu()

# ---------------------------------------------------------------------------
# Campaign flow
# ---------------------------------------------------------------------------

func _show_campaign(open_tutorial: bool = false) -> void:
	if is_instance_valid(_campaign_instance) and not _campaign_instance.is_queued_for_deletion():return
	_menu_container.visible = false

	var camp_scene: PackedScene = load(CAMPAIGN_PATH)
	if camp_scene == null:
		push_warning("TCGMainController: could not load campaign_main.tscn")
		_menu_container.visible = true
		return

	_campaign_instance = camp_scene.instantiate()
	# Set before add_child(): CampaignMainController chooses and builds its starting page in _ready.
	_campaign_instance.set("start_on_tutorial_page", open_tutorial)
	add_child(_campaign_instance)
	_campaign_instance.back_requested.connect(_on_campaign_back)
	_campaign_instance.tier_selected.connect(_on_campaign_tier_selected)


func show_tutorial_onboarding() -> void:
	# Profile creation can be initiated from the title or from a ProfileBar on any submenu. Clear the
	# current menu surface so opening Icons 101 never stacks a second Campaign/browser/select screen.
	if _campaign_instance != null:
		_campaign_instance.queue_free()
		_campaign_instance = null
	if _guild_select_instance != null:
		_guild_select_instance.queue_free()
		_guild_select_instance = null
	if _mp_browser_instance != null:
		_mp_browser_instance.queue_free()
		_mp_browser_instance = null
	if _mp_lobby_instance != null:
		_mp_lobby_instance.queue_free()
		_mp_lobby_instance = null
	if _mods_instance != null:
		_mods_instance.queue_free()
		_mods_instance = null
	_teardown_mp_session()
	if _profile_bar != null:
		_profile_bar.visible = true
	_show_campaign(true)

func _on_campaign_back() -> void:
	if _campaign_instance:
		_campaign_instance.queue_free()
		_campaign_instance = null
	_menu_container.visible = true

## Launches a Campaign match for the chosen tier: the player's active deck against the AI deck
## the Campaign screen rolled for that bounty, with the tier's doubloon-reward multiplier. No
## deck-selection screen — the opponent deck is inherited from the bounty, the player deck is
## their active deck.
func _on_campaign_tier_selected(tier_id: String, multiplier: float, opponent_deck: DeckDefinition, profile_card_id: StringName, season: int) -> void:
	# A "tutorial_" tier is a lesson from the board's Icons 101 page — its own flow entirely.
	if TutorialLevels.is_tutorial_tier(tier_id):
		_launch_tutorial(tier_id, opponent_deck, profile_card_id)
		return
	_tutorial_level_id = ""

	# An "xl_" tier is an S25 XL bounty: it is played with the player's active XL deck, never a
	# 40-card one. The board locks XL posters until an XL deck exists, so a null here is a defect.
	var is_xl: bool = tier_id.begins_with("xl_")
	var player_deck: DeckDefinition = DeckMgr.get_active_xl_deck() if is_xl else _resolve_player_deck()
	if player_deck == null:
		push_warning("TCGMainController: no %splayer deck available for Campaign" % ("XL " if is_xl else ""))
		return
	if opponent_deck == null:
		push_warning("TCGMainController: Campaign bounty supplied no AI deck for tier '%s'" % tier_id)
		return

	_campaign_mode = true
	_campaign_tier_id = tier_id
	_campaign_season = season
	_reward_multiplier = multiplier

	# The Tournament tier opens a double-elimination bracket instead of launching straight into a
	# match: the player picks their way through their own matches from the bracket overview.
	if tier_id.trim_prefix("xl_") == "tournament":
		# The poster's Exotic Icon is the advertised prize — remember it for the reward path.
		_tournament_bounty_card_id = profile_card_id
		_begin_tournament(player_deck, opponent_deck, profile_card_id)
		return

	_tournament_active = false
	_tournament_round = 0
	if _campaign_instance != null:
		_campaign_instance.visible = false

	var config: Dictionary = _build_campaign_config(player_deck, opponent_deck, profile_card_id)
	_last_match_config = config
	_start_battle(config)

## Launches a Tutorial lesson from the board's Icons 101 page: the player's active deck against
## the lesson's scripted trainer deck. The TutorialLevels entry travels in the match config as
## "tutorial_level", which is what makes CardBattleController stand up the hint director and the
## match manager play the deck unshuffled. Deliberately NOT campaign mode: no doubloons either
## way, no tier advance, no slot machine — see _award_match_doubloons' tutorial branch.
func _launch_tutorial(level_id: String, opponent_deck: DeckDefinition, profile_card_id: StringName) -> void:
	var level: Dictionary = TutorialLevels.get_level(level_id)
	var player_deck: DeckDefinition = _resolve_player_deck()
	if level.is_empty() or player_deck == null or opponent_deck == null:
		push_warning("TCGMainController: cannot launch tutorial '%s' (level/deck missing)" % level_id)
		return

	_campaign_mode = false
	_tournament_active = false
	_tournament_round = 0
	_campaign_tier_id = ""
	_reward_multiplier = 0.0
	_tutorial_level_id = level_id
	if _campaign_instance != null:
		_campaign_instance.visible = false

	# Difficulty tier 1: the lowest execution quality — a trainer should show mechanics off, not
	# punish. The mode is part of the lesson (an aggressive guild teaches by attacking).
	var ai_personality: AIPersonality = AIPersonality.new()
	ai_personality.mode = int(level.get("ai_mode", Constants.AIPersonalityMode.ALL_IN)) as Constants.AIPersonalityMode
	ai_personality.difficulty_tier = 1
	ai_personality.personality_id = &"tutorial_ai"
	var config: Dictionary = {
		"player_deck": player_deck,
		"opponent_deck": opponent_deck,
		"ai_personality": ai_personality,
		"player_guild": _deck_representative_guild(player_deck),
		"opponent_guild": int(level.get("guild", Constants.GuildFaction.IMPERIAL_LEGION)),
		"opponent_profile_card_id": profile_card_id,
		"season_filter": [Constants.Season.S25],
		"tutorial_level": level,
	}
	_last_match_config = config
	_start_battle(config)

## Re-shows the Campaign menu after a Campaign match ends, leaving Campaign mode. Re-rolls the
## bounties so a fresh set of opponents (and their deck previews) is shown on return.
func _return_to_campaign() -> void:
	_campaign_mode = false
	if _campaign_instance != null:
		_campaign_instance.visible = true
		_campaign_instance.reroll_bounties()
	else:
		_menu_container.visible = true

# ---------------------------------------------------------------------------
# Tournament (double-elimination) flow
# ---------------------------------------------------------------------------

## Seeds an 8-entrant double-elimination run (the human player + 7 rolled Exotic rivals) and
## shows the bracket. The single opponent the Campaign screen already rolled for the Tournament
## tier becomes the first rival; the rest are rolled from the same Tournament deck group.
func _begin_tournament(player_deck: DeckDefinition, first_opp_deck: DeckDefinition, first_profile_id: StringName) -> void:
	var existing:=TournamentRecovery.read_current()
	var live:=SessionRecovery.read_current()
	var rewards:=PostMatchBatch.read_current()
	if existing.error!=OK or live.get("error",OK)!=OK or rewards.error!=OK or existing.get("found",false) or live.get("found",false) or rewards.get("found",false):
		_session_notice("Resume or finish the existing recovery before starting another tournament. Saved files are preserved.")
		return
	_tournament_active = true
	_tournament_round = 0
	_tournament_current_match_id = &""
	_tournament_reported = false
	if _campaign_instance != null:
		_campaign_instance.visible = false

	_tournament_run = TournamentRun.new()
	_tournament_run.seed(_build_tournament_entrants(player_deck, first_opp_deck, first_profile_id))
	var saved:=TournamentRecovery.start(_tournament_run,{"campaign":{"tier":_campaign_tier_id,"season":_campaign_season,"multiplier":_reward_multiplier},"bounty":str(_tournament_bounty_card_id),"season_filter":[Constants.Season.S25]})
	if saved.error!=OK:
		_session_notice(str(saved.message))
		_exit_tournament()
		return
	_tournament_record=saved.record
	_show_tournament_bracket()

## Builds the 8 bracket entrants: the player at seed 0, then 7 AI rivals (the pre-rolled first
## opponent followed by fresh rolls from the Tournament deck group). Every entrant is guaranteed
## a non-null deck so any of the player's matchups can actually be played.
##
## The pre-rolled Campaign bounty (first_opp_deck / first_profile_id — the deck whose profile art the
## Tournament poster showed) is seated at the seed the player meets in Round 1, so the opening bracket
## match mirrors the bounty poster exactly the way every other Campaign tier does (the poster face is
## the first opponent you actually play).
func _build_tournament_entrants(player_deck: DeckDefinition, first_opp_deck: DeckDefinition, first_profile_id: StringName) -> Array:
	var ai_decks: Array = []
	var ai_pics: Array = []
	if first_opp_deck != null:
		ai_decks.append(first_opp_deck)
		ai_pics.append(first_profile_id)
	var roll_guard: int = 0
	while ai_decks.size() < 7 and roll_guard < 40:
		roll_guard += 1
		var rolled: Dictionary = {}
		if _campaign_instance != null and _campaign_instance.has_method("roll_tournament_opponent"):
			rolled = _campaign_instance.roll_tournament_opponent()
		var deck: DeckDefinition = rolled.get("deck", null)
		if deck == null:
			continue
		ai_decks.append(deck)
		ai_pics.append(rolled.get("card_id", &""))
	# Pad defensively so the bracket always has 7 rivals, even if the Tournament deck group is
	# thin — reuse the rolled decks (or the player's, as a last resort).
	while ai_decks.size() < 7:
		var fallback: DeckDefinition = ai_decks[0] if not ai_decks.is_empty() else player_deck
		ai_decks.append(fallback)
		ai_pics.append(ai_pics[0] if not ai_pics.is_empty() else &"")

	# Player at seed 0; the bounty (ai_decks[0]) takes the player's Round-1 opponent seed, the rest
	# fill the remaining seeds in roll order.
	var entrants: Array = []
	entrants.resize(8)
	entrants[0] = {
		"name": "You",
		"deck": player_deck,
		"profile_card_id": player_deck.get_profile_card_id(CardDatabase),
		"is_player": true,
		"eliminated": false,
	}
	var first_opp_seed: int = _player_first_opponent_seed()
	var rival_seeds: Array = [first_opp_seed]
	for s: int in range(1, 8):
		if s != first_opp_seed:
			rival_seeds.append(s)
	for j: int in range(7):
		var seat: int = int(rival_seeds[j])
		var rival_deck: DeckDefinition = ai_decks[j]
		entrants[seat] = {
			"name": _tournament_rival_name(rival_deck, j),
			"deck": rival_deck,
			"profile_card_id": ai_pics[j],
			"is_player": false,
			"eliminated": false,
		}
	return entrants

## The seed the player (seed 0) is paired against in the opening Winners-bracket round, read from
## TournamentRun's fixed seed pairing so the bounty can be seated there. Defaults to 7 (the standard
## 8-seed bracket pairs the top seed with the bottom seed).
func _player_first_opponent_seed() -> int:
	for pair: Array in TournamentRun.SEED_PAIRS:
		if int(pair[0]) == 0:
			return int(pair[1])
		if int(pair[1]) == 0:
			return int(pair[0])
	return 7

## A short display name for a rival, derived from its deck name (stripping any "TIER -- " prefix
## the tiered deck files carry), falling back to a numbered "Rival".
func _tournament_rival_name(deck: DeckDefinition, index: int) -> String:
	if deck != null and not deck.deck_name.strip_edges().is_empty():
		var clean: String = _strip_tournament_prefix(deck.deck_name.strip_edges())
		if not clean.is_empty():
			return clean
	return "Rival %d" % (index + 1)

## Drops the shipped decks' "TOURNAMENT - " tag from a rival's display name, leaving just the deck
## ("Bardic Flames"). Every entrant in a bracket is a tournament deck, so the tag names nothing that
## distinguishes them — it only crowds the bracket's already-narrow name slots.
##
## Matched on the leading WORD rather than on a separator: the previous attempt split on " -- " while
## the data uses a single dash, so the prefix survived on every card. Anchoring to "TOURNAMENT" also
## means a deck legitimately containing " - " keeps its whole name.
func _strip_tournament_prefix(deck_name: String) -> String:
	if not deck_name.to_lower().begins_with("tournament"):
		return deck_name
	var rest: String = deck_name.substr("tournament".length())
	# Trim whatever separator style the name used (" - ", " -- ", ": ", or just spaces).
	return rest.lstrip(" -:\t")

## (Re)shows the bracket overview. Created lazily and reused across the run; setup() refreshes
## it to the run's current state every time (after each match, after auto-resolution).
func _show_tournament_bracket() -> void:
	if _battle_instance != null:
		_battle_instance.queue_free()
		_battle_instance = null
	if _tournament_view == null:
		_tournament_view = load("res://icons_tcg/scripts/tournament_bracket_view.gd").new()
		_tournament_view.top_inset=ProfileBar.BAR_BOTTOM
		add_child(_tournament_view)
		_tournament_view.next_match_requested.connect(_on_tournament_next_match)
		_tournament_view.back_requested.connect(_on_tournament_back)
	_tournament_view.visible = true
	if _profile_bar != null:
		_profile_bar.visible = true
		move_child(_profile_bar, get_child_count()-1)
	_tournament_view.resumable=not _tournament_record.is_empty()
	_tournament_view.setup(_tournament_run)

## "Next Match" from the bracket overview (or the post-game screen) — launches the player's next
## pending match as a real battle.
func _load_tournament_record(record: Dictionary) -> bool:
	var checked:=TournamentRecovery.validate(record)
	if checked.error!=OK:_session_notice(str(checked.message));return false
	_tournament_record=record.duplicate(true);_tournament_run=checked.run
	_tournament_active=true;_campaign_mode=true
	_campaign_tier_id=str(record.context.campaign.tier);_campaign_season=int(record.context.campaign.season)
	_reward_multiplier=float(record.context.campaign.multiplier);_tournament_bounty_card_id=StringName(record.context.bounty)
	_tournament_current_match_id=StringName(record.launch.get("tournament",{}).get("match_id",""))
	_tournament_round=_tournament_run.player_matches_played()+(1 if record.phase=="match" else 0)
	_tournament_reported=false
	return true

func _tournament_config(record: Dictionary) -> Dictionary:
	var launch: Dictionary=record.launch
	var ai:=AIPersonality.new();ai.mode=int(launch.ai_mode);ai.personality_id=&"campaign_ai"
	var opponent:=SessionRecovery.deck_from(launch.opponent_deck);ai.difficulty_tier=AIPersonality.tier_for_deck(opponent)
	return {"player_deck":SessionRecovery.deck_from(launch.player_deck),"opponent_deck":opponent,"ai_personality":ai,"player_guild":int(launch.player_guild),"opponent_guild":int(launch.opponent_guild),"season_filter":launch.season_filter,"opponent_profile_card_id":StringName(launch.get("opponent_profile_card_id","")),"recovery_seed":str(launch.seed).to_int(),"tournament_run_id":record.run_id}

func _resume_tournament_record(record: Dictionary) -> void:
	if not _load_tournament_record(record):return
	_hide_current_menu()
	if record.phase=="bracket":_show_tournament_bracket()
	elif record.phase=="match":_start_battle(_tournament_config(record))

func _on_tournament_next_match() -> void:
	_begin_tournament_match()

## Back / Done from the bracket overview — leaves the tournament and returns to the Campaign.
func _on_tournament_back() -> void:
	_exit_tournament()

## Starts the player's next pending double-elim match. If none remain (champion or eliminated),
## the run is over — fall back to leaving the tournament.
func _begin_tournament_match() -> void:
	if _tournament_run == null:
		_exit_tournament()
		return
	var m: Dictionary = _tournament_run.next_player_match()
	if m.is_empty():
		_exit_tournament()
		return
	var player_deck: DeckDefinition = _tournament_run.entrants[int(m.a) if _tournament_run.entrants[int(m.a)].is_player else int(m.b)].deck if not _tournament_record.is_empty() else _resolve_player_deck()
	if player_deck == null:
		push_warning("TCGMainController: no player deck for Tournament match")
		_exit_tournament()
		return
	var opp_index: int = _tournament_run.opponent_index(m["id"])
	if opp_index < 0 or opp_index >= _tournament_run.entrants.size():
		push_warning("TCGMainController: Tournament match has no resolved opponent")
		_exit_tournament()
		return
	var opp: Dictionary = _tournament_run.entrants[opp_index]
	_tournament_current_match_id = m["id"]
	_tournament_reported = false
	_tournament_round = _tournament_run.player_matches_played() + 1

	var config: Dictionary = _build_campaign_config(player_deck, opp["deck"], opp.get("profile_card_id", &""))
	if not _tournament_record.is_empty():
		var launch:={"mode":"tournament","player_deck":SessionRecovery.deck_data(player_deck),"opponent_deck":SessionRecovery.deck_data(opp.deck),"player_guild":int(config.player_guild),"opponent_guild":int(config.opponent_guild),"season_filter":config.season_filter,"opponent_profile_card_id":str(config.opponent_profile_card_id),"board_theme":"parchment","campaign":{"tier":_campaign_tier_id,"season":_campaign_season,"faction":int(config.opponent_guild),"multiplier":_reward_multiplier}}
		var admitted:=TournamentRecovery.begin_match(str(_tournament_record.run_id),launch,int(config.ai_personality.mode))
		if admitted.error!=OK:_session_notice(str(admitted.message));return
		_tournament_record=admitted.record
		config=_tournament_config(admitted.record)
	_last_match_config = config
	if _tournament_view != null:
		_tournament_view.visible = false
	_start_battle(config)

## Leaves the tournament entirely — after the run concludes, an elimination, a forfeit, or the
## player backing out — clearing all run state and returning to the Campaign bounty board.
func _exit_tournament() -> void:
	_tournament_record={}
	_tournament_active = false
	_tournament_round = 0
	_tournament_current_match_id = &""
	_tournament_reported = false
	_tournament_run = null
	if _tournament_view != null:
		_tournament_view.queue_free()
		_tournament_view = null
	_return_to_campaign()

## Builds the post-game tournament context for the bracket-driven run. Called by the battle
## AFTER the reward provider has folded this match's result into the bracket, so champion /
## elimination / "dropped to losers" all read correctly.
func _tournament_postgame_info(result: String) -> Dictionary:
	if is_instance_valid(_battle_instance) and _battle_instance.recovery_session!=null:
		var transition: Dictionary=_battle_instance.recovery_session.context.get("terminal",{}).get("tournament_transition",{})
		if not transition.is_empty():
			var checked:=TournamentRecovery.validate(transition.after)
			if checked.error==OK:
				_tournament_run=checked.run
				_tournament_reported=true
	var won: bool = result == "victory"
	var info: Dictionary = {
		"active": true,
		"won": won,
		"match_number": _tournament_round,
		"entrants": _tournament_run.entrants.size() if _tournament_run != null else 0,
		"is_final": false,
		"champion": false,
	}
	if _tournament_run == null:
		return info

	var champion: bool = _tournament_run.player_won_tournament()
	var eliminated: bool = _tournament_run.player_eliminated()
	info["is_final"] = champion or eliminated
	info["champion"] = champion
	# Reward inputs for the slot machine: WHICH Exotic Icon the bounty advertised, and whether the
	# champion came up through the Losers bracket (which downgrades the guarantee to a coin flip).
	info["bounty_card_id"] = _tournament_bounty_card_id
	info["through_losers"] = _tournament_run.player_came_through_losers()
	if champion:
		info["status_text"] = "TOURNAMENT CHAMPION!"
		info["status_color"] = Color("#22CC22")
	elif eliminated:
		info["status_text"] = "Eliminated from the tournament."
		info["status_color"] = Color("#FF6B6B")
	elif _tournament_run.player_just_dropped_to_losers():
		info["status_text"] = "Defeated — dropped to the Losers Bracket. Fight on!"
		info["status_color"] = Color("#7E8A9A")
	elif won:
		info["status_text"] = "Victory — advancing in the bracket."
		info["status_color"] = Color("#FFD24A")
	return info

## Maps a campaign tier id ("common"/"odd"/"rare"/"exotic"/"tournament") to the key the
## post-game slot machine uses to scale its spins and reward odds. Tournament maps onto
## SlotMachineController.TOURNAMENT_TIER (its richer reel table). Defaults to COMMON.
func _tier_id_to_rarity(tier_id: String) -> int:
	# XL tiers ("xl_common"…) pay out on the same reward tables as their base tier.
	match tier_id.trim_prefix("xl_"):
		"odd":
			return Constants.Rarity.ODD
		"rare":
			return Constants.Rarity.RARE
		"exotic":
			return Constants.Rarity.EXOTIC
		"tournament":
			return SlotMachineController.TOURNAMENT_TIER
		_:
			return Constants.Rarity.COMMON

# ---------------------------------------------------------------------------
# Campaign match setup helpers
# ---------------------------------------------------------------------------

## The deck Campaign matches play with: the player's active deck, falling back to the
## first saved deck if none is marked active. Returns null when no decks exist.
func _resolve_player_deck() -> DeckDefinition:
	var deck: DeckDefinition = DeckMgr.get_active_deck()
	if deck != null:
		return deck
	var all_decks: Array[DeckDefinition] = DeckMgr.get_all_decks()
	return all_decks[0] if not all_decks.is_empty() else null

## Builds a Quickplay-style match config (player active deck vs AI deck) for Campaign. The
## opponent_profile_card_id carries the exact card the bounty poster showed so the in-match AI
## identity square displays the same face (rather than re-rolling its own), and Play Again
## preserves it through _last_match_config.
func _build_campaign_config(player_deck: DeckDefinition, opponent_deck: DeckDefinition, opponent_profile_card_id: StringName = &"") -> Dictionary:
	var ai_personality: AIPersonality = AIPersonality.new()
	var modes: Array = Constants.AIPersonalityMode.values()
	ai_personality.mode = modes[randi() % modes.size()]
	ai_personality.difficulty_tier = AIPersonality.tier_for_deck(opponent_deck)
	ai_personality.personality_id = &"campaign_ai"
	return {
		"player_deck": player_deck,
		"opponent_deck": opponent_deck,
		"ai_personality": ai_personality,
		"player_guild": _deck_representative_guild(player_deck),
		"opponent_guild": _deck_representative_guild(opponent_deck),
		"opponent_profile_card_id": opponent_profile_card_id,
		"season_filter": [Constants.Season.S25],
	}

## Picks the guild that best represents a deck (its most common card faction), used to
## drive board theme and identity styling for player decks that carry no stored guild.
func _deck_representative_guild(deck: DeckDefinition) -> Constants.GuildFaction:
	var counts: Dictionary = {}
	for cid: StringName in deck.card_ids:
		var card: CardDefinition = CardDatabase.get_card(cid)
		if card == null:
			continue
		counts[card.faction] = counts.get(card.faction, 0) + 1
	var best: Constants.GuildFaction = Constants.GuildFaction.IMPERIAL_LEGION
	var best_count: int = -1
	for guild: int in counts:
		if counts[guild] > best_count:
			best_count = counts[guild]
			best = guild as Constants.GuildFaction
	return best

## The faction of the current Campaign match's opponent, read from the active match config, or
## -1 when unknown. Used to attribute a recorded win/loss to the enemy guild for the heatmaps.
func _campaign_opponent_faction() -> int:
	return int(_last_match_config.get("opponent_guild", -1))

# ---------------------------------------------------------------------------
# Guild selection flow
# ---------------------------------------------------------------------------

func _show_guild_select() -> void:
	if is_instance_valid(_guild_select_instance) and not _guild_select_instance.is_queued_for_deletion():return
	var provider := TCGRulesetHost.active_provider()
	if not provider.ensure_entry(self, _show_guild_select):
		return
	_hide_current_menu()

	var gs_scene: PackedScene = load(GUILD_SELECT_PATH)
	if gs_scene == null:
		push_warning("TCGMainController: could not load guild_select.tscn")
		_restore_after_submenu()
		return

	# Core and mod catalogues share the same two-seat scene.
	_guild_select_instance = gs_scene.instantiate()
	var select_filter: Array = provider.configure_selector(_guild_select_instance)
	_profile_bar.hide()
	# Set season_filter BEFORE add_child() so _build_ui() in _ready() uses the correct value.
	_guild_select_instance.season_filter = select_filter
	add_child(_guild_select_instance)
	_guild_select_instance.start_match_requested.connect(_on_guild_select_start)
	_guild_select_instance.back_requested.connect(_on_guild_select_back)

func _on_guild_select_back() -> void:
	if _guild_select_instance:
		_guild_select_instance.queue_free()
		_guild_select_instance = null
	_restore_after_submenu()

func _on_guild_select_start(config: Dictionary) -> void:
	var provider := TCGRulesetHost.active_provider()
	if provider.owns_match_config(config):
		_open_provider_screen("quickplay", config, provider)
		return
	_last_match_config = config

	if _guild_select_instance:
		_guild_select_instance.queue_free()
		_guild_select_instance = null

	_start_battle(config)

# ---------------------------------------------------------------------------
# Battle flow
# ---------------------------------------------------------------------------

func _start_battle(config: Dictionary) -> void:
	var recoverable_tournament:=_tournament_active and not _tournament_record.is_empty()
	var ordinary: bool = recoverable_tournament or not _tournament_active and (not _campaign_mode or not _campaign_tier_id.is_empty())
	var resumed: Dictionary = config.get("recovery_record", {})
	if resumed.is_empty() and not _allow_new_recovery_match(config, ordinary):
		return
	# Loading a new gamemode is one of the checkpoints where new achievements can surface.
	_achievements().check_all()
	_profile().check_banner_unlocks()
	_stats().check_shop_card_unlocks()
	_hide_current_menu()
	# The profile/doubloon top bar belongs on the title and Campaign screens, not in the
	# game view — hide it for the duration of the match (restored in _on_battle_finished).
	if _profile_bar != null:
		_profile_bar.visible = false

	var battle_scene: PackedScene = load(CARD_BATTLE_PATH)
	if battle_scene == null:
		push_warning("TCGMainController: could not load card_battle.tscn")
		_restore_after_submenu()
		return

	_battle_instance = battle_scene.instantiate()
	add_child(_battle_instance)

	var player_deck: DeckDefinition = config["player_deck"]
	var opponent_deck: DeckDefinition = config["opponent_deck"]
	var ai_personality: AIPersonality = config["ai_personality"]
	var player_guild: Constants.GuildFaction = config["player_guild"]
	var opponent_guild: Constants.GuildFaction = config["opponent_guild"]
	var sf: Array = config.get("season_filter", _build_season_filter())
	var opponent_profile_card_id: StringName = config.get("opponent_profile_card_id", &"")
	var match_rules: TCGMatchRules = TCGMatchRules.from_dict(config.get("match_rules", {})) \
		if config.has("match_rules") else TCGMatchRules.standard()
	var board_theme: String = context.get("board_theme", "")
	if board_theme.is_empty():
		board_theme = "cyber" if Constants.Season.S27 in sf else "parchment"

	# TUTORIAL: must be assigned BEFORE setup_match — it decides the match manager's scripted-deck
	# flags, which have to exist before the decks are shuffled.
	_battle_instance.set("tutorial_level", config.get("tutorial_level", {}))

	_battle_instance.setup_match(
		player_deck, opponent_deck, ai_personality, sf,
		player_guild, opponent_guild, board_theme, opponent_profile_card_id,
		false, int(config.get("recovery_seed",0)), false, match_rules, _profile().get_board_background(), &"none",
		config.get("restored_manager"), config.get("restored_tutorial_state", {})
	)
	_battle_instance.match_finished.connect(_on_battle_finished)
	if ordinary and ProfileMgr.has_profile():
		var recovery_context := {
			"mode": "quickplay", "player_deck": SessionRecovery.deck_data(player_deck),
			"opponent_deck": SessionRecovery.deck_data(opponent_deck),
			"player_guild": int(player_guild), "opponent_guild": int(opponent_guild),
			"season_filter": sf, "opponent_profile_card_id": str(opponent_profile_card_id),
			"board_theme": board_theme,
		}
		if _campaign_mode:
			recovery_context.mode = "campaign"
			recovery_context.campaign = {"tier": _campaign_tier_id, "season": _campaign_season, "faction": int(opponent_guild), "multiplier": _reward_multiplier}
		if not config.get("tutorial_level", {}).is_empty():
			recovery_context.mode = "tutorial"
			recovery_context.tutorial_id = str(config.tutorial_level.id)
		if recoverable_tournament:recovery_context=_tournament_record.launch.duplicate(true)
		if not resumed.is_empty(): recovery_context = resumed.session.context.duplicate(true)
		_battle_instance.enable_session_recovery(recovery_context, resumed)
	# Runtime-only restored nodes/records must never leak into rematch configuration.
	_last_match_config = config.duplicate()
	_last_match_config.erase("restored_manager")
	_last_match_config.erase("restored_tutorial_state")
	_last_match_config.erase("recovery_record")

	# Quickplay/Campaign wins pay out doubloons at match-end; the battle invokes this
	# provider and shows the amount on its post-game screen. Tournament matches never reach
	# this path. The active multiplier (1.0 for Quickplay, the tier multiplier for Campaign)
	# is applied in the provider. A match in which the player engages the in-match Sandbox dev
	# tool clears its own reward_provider, so it never pays out (see CardBattleController).
	var battle: Variant = _battle_instance
	battle.reward_provider = _award_match_doubloons
	if ProfileMgr.has_profile(): battle.reward_batch_provider = _prepare_postmatch_rewards
	# Campaign wins open the post-game slot machine, scaled by the active tier.
	battle.is_campaign_mode = _campaign_mode
	battle.campaign_tier = _tier_id_to_rarity(_campaign_tier_id)
	# Scope the post-game slot machine's payout to this bounty's season.
	battle.campaign_season = _campaign_season if _campaign_mode else -1
	# Tournament context drives the post-game progress line, the "Proceed to Next Match"
	# button, and the all-or-nothing reward gate (see _award_match_doubloons).
	battle.tournament_active = _tournament_active
	# The double-elim run, not a linear count, decides when the player is finished — supply the
	# provider so the post-game screen reads champion / elimination / "dropped to losers".
	if _tournament_active and _tournament_run != null:
		battle.tournament_info_provider = _tournament_postgame_info

func _on_battle_finished(result: String, action: String) -> void:
	var recovered_tournament: bool=_tournament_active and is_instance_valid(_battle_instance) and _battle_instance.recovery_session!=null
	if recovered_tournament:
		var recovery: RefCounted=_battle_instance.recovery_session
		if recovery.context.has("terminal"):
			if not recovery.finish_rewards():
				_battle_instance._recovery_notice(recovery.last_error,_on_battle_finished.bind(result,action))
				return
			var advanced:=TournamentRecovery.read_current()
			if advanced.error!=OK:_session_notice(str(advanced.message));return
			_tournament_record=advanced.get("record",{})
			if advanced.get("run")!=null:_tournament_run=advanced.run
	# Ordinary results settle through reward_provider at match end. Confirmed Leave first
	# concedes the engine to HP zero, but bypasses that provider so this established forfeit
	# policy owns its one settlement (including tutorial mercy and tournament abandonment).
	if result == "forfeit" and not recovered_tournament:
		# A local leave bypasses the reward provider, so its loss is recorded here. It breaks
		# the win streak (Quickplay and Campaign) and, in Campaign, counts against the bounty.
		# A tutorial forfeit is the one free walk-away: quitting a lesson mid-read must not
		# punish the streak of a player who only came to learn.
		if _tutorial_level_id == "":
			_stats().record_match_result(false)
		if _tournament_active:
			# Quitting mid-tournament ends the run: record the forfeited match as a player loss in
			# the bracket, then score a Tournament loss. Unlike a rarity-tier Campaign match it
			# charges no doubloon penalty — the cost of losing a Tournament is forfeiting its
			# all-or-nothing reward, nothing more.
			if _tournament_run != null and not _tournament_reported and _tournament_current_match_id != &"":
				_tournament_run.report_player_result(_tournament_current_match_id, false)
				_tournament_reported = true
			_stats().record_campaign_loss(_campaign_tier_id if _campaign_tier_id != "" else "tournament",
				_campaign_opponent_faction(), _campaign_season)
		elif _campaign_mode and _campaign_tier_id != "":
			_stats().record_campaign_loss(_campaign_tier_id, _campaign_opponent_faction(),
				_campaign_season)
			# Quitting a Campaign match mid-game is still a loss, so it pays the same defeat penalty
			# (40% of the win range, scaled by tier) — otherwise forfeiting would be a free way to
			# dodge the cost of losing, which is exactly what this penalty discourages. The player
			# was warned of the cost on the quit-confirmation dialog. Clamped to their balance so it
			# can never push doubloons negative.
			var penalty: int = mini(_compute_loss_penalty(), CurrencyMgr.get_currency(str(preload("res://shared/util/game_currency.gd").for_context(0).currency_id)))
			if penalty > 0:
				CurrencyMgr.spend_doubloons(penalty, "Match loss penalty", "icons_and_minions")

	# Exiting a gamemode after a win or loss is a checkpoint for new achievements and banners: by
	# now the match's wins/losses (including the per-faction win tally that unlocks faction
	# banners), damage, and elemental tallies have all been folded into StatsMgr. A Campaign win that
	# crossed a rarity threshold also opens that rarity's cards for purchase in the shop.
	_achievements().check_all()
	_profile().check_banner_unlocks()
	_stats().check_shop_card_unlocks()

	if _battle_instance:
		_battle_instance.queue_free()
		_battle_instance = null

	# Leaving the game view — restore the top bar. If we relaunch into another battle
	# below (Play Again), _start_battle hides it again.
	if _profile_bar != null:
		_profile_bar.visible = true

	# A Tutorial lesson always returns to the bounty board (its Icons 101 page carries the
	# completion mark the match may just have earned). Handled ahead of the tournament and
	# campaign branches — a tutorial is neither, whatever flags an earlier match left behind.
	if _tutorial_level_id != "":
		_tutorial_level_id = ""
		_return_to_campaign()
		return

	# Tournament (double-elim): a forfeit (quitting mid-match) leaves the run entirely. Otherwise — a
	# played-out win or loss, whether the player advanced, dropped to the Losers bracket, was
	# eliminated, or won it all — the post-game "Continue" returns to the bracket overview. By now the
	# reward provider has folded this match's result into the run, so the bracket reflects it and
	# reveals the round it completed; the player launches the next match from there. Handled before
	# the generic Campaign branch since both set _campaign_mode.
	if _tournament_active:
		if result in ["forfeit","suspended"] or not _tournament_record.is_empty() and _tournament_record.phase in ["complete","abandoned"]:
			_exit_tournament()
		else:
			_show_tournament_bracket()
		return

	# Campaign matches return to the Campaign menu rather than the deck-select flow.
	if _campaign_mode:
		if action == "play_again":
			# Replay this bounty's matchup: reuse the originally inherited decks (fresh AI
			# personality) rather than rolling a new opponent — the next-deck roll lives on the
			# Campaign screen and only changes on return to the board.
			var cfg: Dictionary = _last_match_config.duplicate()
			var ai_personality: AIPersonality = AIPersonality.new()
			var modes: Array = Constants.AIPersonalityMode.values()
			ai_personality.mode = modes[randi() % modes.size()]
			ai_personality.difficulty_tier = AIPersonality.tier_for_deck(cfg.get("opponent_deck"))
			ai_personality.personality_id = &"campaign_ai"
			cfg["ai_personality"] = ai_personality
			_last_match_config = cfg
			_start_battle(cfg)
		else:
			_return_to_campaign()
		return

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
			ai_personality.difficulty_tier = AIPersonality.tier_for_deck(config.get("opponent_deck"))
			ai_personality.personality_id = &"quickplay_ai"
			config["ai_personality"] = ai_personality
			_last_match_config = config
			_start_battle(config)
		"change_guild":
			_show_guild_select()
		_:
			_restore_after_submenu()

## Computes the base doubloon reward for a finished match, scaled by the player's
## remaining HP. Returns 0 unless the match was a victory. The Campaign tier
## multiplier is applied on top of this in _award_match_doubloons.
func _compute_base_reward(match_manager: TCGMatchManager) -> int:
	if match_manager == null or match_manager.board_state == null:
		return 0
	if match_manager.match_state != TCGMatchManager.MatchState.VICTORY:
		return 0

	var hp: int = maxi(match_manager.board_state.player_hp, 0)
	var max_hp: int = Constants.PLAYER_MAX_HP
	var hp_pct: float = (float(hp) / float(max_hp)) * 100.0 if max_hp > 0 else 0.0

	# Health tiers, checked high-to-low. The 15-25 base reward applies at full
	# health (plus a 25 bonus); each lower tier narrows toward the 15-20 floor.
	if hp >= max_hp:
		return randi_range(15, 25) + 25
	elif hp_pct > 80.0:
		return randi_range(25, 30)
	elif hp_pct > 40.0:
		return randi_range(20, 25)
	return randi_range(15, 20)

## Grants doubloons for a won match (Quickplay or Campaign), scaling the base reward
## by the active multiplier, and returns the amount awarded so the post-game screen
## can display it. Returns 0 unless the just-finished match was a victory. Wired as
## the battle's reward_provider and invoked the moment the match concludes.
func _award_match_doubloons(_result: String, match_manager: TCGMatchManager) -> int:
	# A Tutorial lesson sits outside the CAMPAIGN economy: it feeds the lifetime stats and the win
	# streak (the match really happened), but it advances no bounty tier, records no campaign win or
	# loss — which is what keeps "First Blood" (and every faction-win achievement) a campaign
	# achievement — charges nothing on a defeat, and never spins the post-game reels.
	#
	# It does pay, though: a flat TutorialLevels.COMPLETION_DOUBLOONS on a win, returned so the
	# results screen shows it like any other purse.
	if _tutorial_level_id != "":
		if match_manager == null:
			return 0
		var tutorial_won: bool = match_manager.match_state == TCGMatchManager.MatchState.VICTORY
		_stats().record_match_stats(match_manager.get_match_stats())
		_stats().record_match_result(tutorial_won)
		if not tutorial_won:
			return 0
		_stats().record_tutorial_completed(_tutorial_level_id)
		CurrencyMgr.add_doubloons(TutorialLevels.COMPLETION_DOUBLOONS, "Tutorial completion", "icons_and_minions")
		return TutorialLevels.COMPLETION_DOUBLOONS

	# Tournament rewards depend on the completed bracket, on their own track — handle it first.
	if _tournament_active:
		return _award_tournament_match(match_manager)

	# A Campaign victory advances the rarity-tier unlock track, independent of the doubloon
	# payout (a win at 0 reward still counts toward the next tier). A defeat is scored as a loss.
	# Both are tallied against the opponent's faction for the Stats screen heatmaps.
	if match_manager != null:
		var won: bool = match_manager.match_state == TCGMatchManager.MatchState.VICTORY
		if _campaign_mode and _campaign_tier_id != "":
			if won:
				_stats().record_campaign_win(_campaign_tier_id, _campaign_opponent_faction(),
					_campaign_season)
			elif match_manager.match_state == TCGMatchManager.MatchState.DEFEAT:
				_stats().record_campaign_loss(_campaign_tier_id, _campaign_opponent_faction(),
					_campaign_season)
		# Quickplay and Campaign matches alike feed the lifetime detail stats (damage by element,
		# creatures slain) and the win streak. Sandbox never reaches here — its battle has no
		# reward_provider wired.
		_stats().record_match_stats(match_manager.get_match_stats())
		_stats().record_match_result(won)

	var base: int = _compute_base_reward(match_manager)
	if base <= 0:
		# Not a win. A Campaign defeat is charged a loss penalty (40% of the win range); every
		# other non-win (Quickplay loss or sandbox) costs nothing. The penalty is clamped to
		# the player's current balance so it can never push doubloons negative, and the signed,
		# negative amount actually deducted is returned so the defeat screen can display it.
		if _campaign_mode and match_manager != null \
				and match_manager.match_state == TCGMatchManager.MatchState.DEFEAT:
			var penalty: int = mini(_compute_loss_penalty(), CurrencyMgr.get_currency(str(preload("res://shared/util/game_currency.gd").for_context(0).currency_id)))
			if penalty > 0:
				CurrencyMgr.spend_doubloons(penalty, "Match loss penalty", "icons_and_minions")
				return -penalty
		return 0
	var reward: int = maxi(int(round(base * _reward_multiplier)), 0)
	CurrencyMgr.add_doubloons(reward, "Match reward", "icons_and_minions")
	return reward

## Settles one double-elimination match, enforcing the all-or-nothing reward rule, and folds the
## result into the bracket. Every match feeds the lifetime detail stats and the win streak (the
## matches really happened), but doubloons are paid out ONLY when the player wins the whole
## tournament (the grand final) — never on an intermediate win or a loss. A loss isn't always the
## end: a Winners-bracket loss drops the player to the Losers side. A loss in the Losers bracket
## OR the single grand final eliminates them, even for a previously undefeated finalist. There
## is no final reset. Elimination records a Tournament loss with no doubloon penalty. Winning it all records the Tournament-tier Campaign win, advances the
## tournaments-won tally, and pays the full HP-scaled reward at the Tournament multiplier.
##
## Runs BEFORE the post-game screen reads tournament_info_provider, so the bracket is up to date
## by the time champion / elimination is reported.
func _award_tournament_match(match_manager: TCGMatchManager) -> int:
	if match_manager == null or _tournament_run == null or _tournament_reported:
		return 0
	var match_entry: Dictionary = _tournament_run.matches.get(_tournament_current_match_id, {})
	if match_entry.is_empty() or bool(match_entry.get("played", false)):
		return 0
	var won: bool = match_manager.match_state == TCGMatchManager.MatchState.VICTORY
	_stats().record_match_stats(match_manager.get_match_stats())
	_stats().record_match_result(won)

	# Fold this match's result into the bracket (once) so champion / elimination is known below.
	if _tournament_run != null and not _tournament_reported and _tournament_current_match_id != &"":
		_tournament_run.report_player_result(_tournament_current_match_id, won)
		_tournament_reported = true

	if _tournament_run != null and _tournament_run.player_eliminated():
		# Out of the tournament — record the loss (no penalty) and walk away with nothing.
		_stats().record_campaign_loss(_campaign_tier_id if _campaign_tier_id != "" else "tournament",
			_campaign_opponent_faction(), _campaign_season)
		return 0

	if _tournament_run == null or not _tournament_run.player_won_tournament():
		# Still in it (a win that advances, or a Winners-bracket loss that drops to Losers) — no
		# reward banked yet. The player must win the whole bracket.
		return 0

	# Champion — the bracket is cleared. Credit the Tournament-tier Campaign win, tally the
	# tournament, and pay the full reward.
	_stats().record_campaign_win(_campaign_tier_id if _campaign_tier_id != "" else "tournament",
		_campaign_opponent_faction(), _campaign_season)
	_stats().record_tournament_won()
	var base: int = _compute_base_reward(match_manager)
	var reward: int = maxi(int(round(base * _reward_multiplier)), 0)
	if reward > 0:
		CurrencyMgr.add_doubloons(reward, "Match reward", "icons_and_minions")
	return reward

## Rolls the doubloon penalty for a lost Campaign match: a random value across 40% of the
## win-reward range, scaled by the active tier multiplier (the same multiplier a win would
## have used) and then by that tier's LOSS_PENALTY_TIER_SCALE softener (Common / Rare are
## halved). Returns a positive amount to deduct. Penalizing losses discourages players
## from quitting or throwing matches to dodge the cost of a defeat.
func _compute_loss_penalty() -> int:
	var penalty_min: int = int(round(WIN_REWARD_MIN * LOSS_PENALTY_FRACTION))
	var penalty_max: int = int(round(WIN_REWARD_MAX * LOSS_PENALTY_FRACTION))
	var base: int = randi_range(penalty_min, penalty_max)
	var tier_scale: float = float(LOSS_PENALTY_TIER_SCALE.get(_campaign_tier_id, 1.0))
	return maxi(int(round(base * _reward_multiplier * tier_scale)), 0)

func _offer_ruleset_onboarding(intentional_entry: bool = false) -> void:
	var provider := TCGRulesetHost.active_provider()
	if bool(provider.capabilities().get("onboarding", false)) and _profile().has_profile():
		provider.offer_onboarding(self, intentional_entry)


func _refresh_resume_entry() -> void:
	if not is_instance_valid(_resume_match_button):
		return
	var pending := PostMatchBatch.read_current()
	if pending.error != OK or pending.get("found", false):
		_resume_match_button.visible = true
		_resume_match_button.text = "FINISH REWARDS" if pending.error == OK else "REWARD RECOVERY"
		return
	var record: Dictionary = SessionRecovery.read_current()
	if record.get("error",OK)==OK and not record.get("found",false):
		var bracket:=TournamentRecovery.read_current()
		if bracket.error!=OK or bracket.get("found",false):
			_resume_match_button.visible=true
			_resume_match_button.text="RESUME TOURNAMENT" if bracket.error==OK else "TOURNAMENT RECOVERY"
			return
	_resume_match_button.visible = bool(record.get("found", false)) or int(record.get("error", OK)) != OK
	_resume_match_button.text = ("FINISH MATCH" if record.get("session", {}).get("context", {}).has("terminal") else "RESUME MATCH") if int(record.get("error", OK)) == OK else "MATCH RECOVERY"

func _session_notice(message: String) -> void:
	var dialog := StyledConfirmDialog.new()
	dialog.setup("Match recovery", message, "OK", "Close")
	add_child(dialog)
	dialog.popup()

func _allow_new_recovery_match(config: Dictionary, require_empty: bool = true) -> bool:
	var rewards := PostMatchBatch.read_current()
	if rewards.error != OK or rewards.get("found", false):
		_session_notice("Finish the pending match rewards before starting another match." if rewards.error == OK else "Pending rewards could not be read; the saved file is preserved.")
		_restore_after_submenu()
		return false
	var bracket:=TournamentRecovery.read_current()
	if bracket.error!=OK:
		_session_notice(str(bracket.message));return false
	if bracket.get("found",false) and config.get("tournament_run_id")!=bracket.record.run_id:
		var notice:=StyledConfirmDialog.new()
		notice.setup("Saved tournament","Resume the saved tournament before starting another match.","Resume","Cancel")
		notice.confirmed.connect(_resume_saved_match)
		if bracket.record.phase=="bracket":
			notice.setup_alt("Abandon & Start")
			var profile:=str(ProfileMgr.get_profile_id())
			notice.alt_chosen.connect(func():
				if str(ProfileMgr.get_profile_id())!=profile:return
				var abandoned:=TournamentRecovery.abandon(str(bracket.record.run_id),int(bracket.record.revision))
				if abandoned.error==OK:_start_battle(config)
				else:_session_notice(str(abandoned.message)))
		add_child(notice);notice.popup();return false
	var record: Dictionary = SessionRecovery.read_current()
	if int(record.get("error", OK)) != OK:
		_session_notice("The existing recovery save could not be read and has been preserved. " + str(record.get("message", "")))
		_restore_after_submenu()
		return false
	if not bool(record.get("found", false)):
		return true
	if record.session.context.has("terminal"):
		var pending := StyledConfirmDialog.new()
		pending.name = "PendingMatchSettlement"
		pending.setup("Finish match", "This match has a pending result. Finish its saved settlement before starting another match.", "Finish Match", "Cancel")
		pending.confirmed.connect(_resume_saved_match)
		add_child(pending)
		pending.popup()
		_restore_after_submenu()
		return false
	if not require_empty:
		return true
	var dialog := StyledConfirmDialog.new()
	dialog.setup("Saved match", "A local Quickplay match is saved. Resume it, or discard its checkpoint before starting another match.", "Resume", "Cancel")
	dialog.setup_alt("Discard & Start")
	dialog.confirmed.connect(_resume_saved_match)
	var saved_profile := str(ProfileMgr.get_profile_id())
	dialog.alt_chosen.connect(func():
		if str(ProfileMgr.get_profile_id()) != saved_profile:
			_session_notice("The profile changed. Reopen recovery for the active profile.")
			return
		var store = SessionRecovery.Store.new(str(ProfileMgr.get_profile_id()), ProfileMgr.get_profile_dir(), "icons_tcg")
		var result: Dictionary = store.retire(str(record.session.session_id), int(record.revision))
		if int(result.error) == OK:
			_start_battle(config)
		else:
			_session_notice(str(result.get("message", "Could not discard saved match."))))
	add_child(dialog)
	dialog.popup()
	_restore_after_submenu()
	return false

func _resume_saved_match() -> void:
	var rewards := PostMatchBatch.read_current()
	if rewards.error != OK:
		_session_notice("Pending reward recovery is unavailable; saved files are preserved.")
		return
	if rewards.get("found", false):
		_resume_postmatch_rewards(rewards.data)
		return
	if is_instance_valid(_battle_instance):
		return
	var record: Dictionary = SessionRecovery.read_current()
	if int(record.get("error", OK)) != OK or not bool(record.get("found", false)):
		if record.get("error",OK)==OK:
			var bracket:=TournamentRecovery.read_current()
			if bracket.error!=OK:_session_notice(str(bracket.message));return
			if bracket.get("found",false):_resume_tournament_record(bracket.record);return
		_session_notice(str(record.get("message", "No saved match is available.")))
		_refresh_resume_entry()
		return
	if not SessionRecovery.valid_launch_context(record.session.context):
		_session_notice("The saved match launch settings are unsupported or missing content. The save has been preserved.")
		return
	var recovered: Dictionary = SessionRecovery.restore_payload(record.session.payload)
	if not bool(recovered.get("ok", false)):
		_session_notice("The saved match is preserved but cannot be resumed. " + str(recovered.get("error", "")))
		return
	var launch: Dictionary = record.session.context
	if str(recovered.get("tutorial_id", "")) != str(launch.get("tutorial_id", "")) or (launch.has("terminal") and str(launch.terminal.get("tutorial_id", "")) != str(launch.get("tutorial_id", ""))):
		recovered.manager.free()
		_session_notice("The saved tutorial identity and result disagree; recovery is preserved.")
		return
	if launch.mode!="tournament" and launch.has("terminal") and launch.get("campaign", {}) != launch.terminal.get("campaign", {}):
		recovered.manager.free()
		_session_notice("The saved Campaign context and result disagree; recovery is preserved.")
		return
	if bool(recovered.get("terminal", false)) != launch.has("terminal"):
		recovered.manager.free()
		_session_notice("The saved terminal state and result metadata disagree; recovery is preserved.")
		return
	if str(launch.get("mode", "")) not in ["quickplay", "campaign", "tutorial", "tournament"]:
		recovered.manager.free()
		_session_notice("This saved match mode is unsupported and has been preserved.")
		return
	if launch.mode=="tournament":
		var valid: Dictionary
		if launch.has("terminal"):
			var status:=CurrencyMgr.profile_transaction_status("tcg-match:v1:"+str(record.session.session_id),str(ProfileMgr.get_profile_id()),str(launch.terminal.currency_id))
			valid=TournamentRecovery.prepare_transaction(launch.terminal,str(record.session.session_id),{},bool(status.get("applied",false))) if status.error==OK else status
		else:valid=TournamentRecovery.check_match(launch,str(record.session.session_id))
		if valid.error!=OK:
			recovered.manager.free();_session_notice(str(valid.get("message","Tournament recovery identity differs.")));return
		var durable:=TournamentRecovery.read_current()
		var state: Dictionary=launch.terminal.tournament_transition.after if launch.has("terminal") else durable.record
		if not _load_tournament_record(state):recovered.manager.free();return
		_tournament_current_match_id=StringName(launch.tournament.match_id)
		_tournament_reported=launch.has("terminal")
	_campaign_mode = launch.mode in ["campaign","tournament"]
	_campaign_tier_id = str(launch.get("campaign", {}).get("tier", ""))
	_campaign_season = int(launch.get("campaign", {}).get("season", Constants.Season.S25))
	_tournament_active = launch.mode=="tournament"
	_tutorial_level_id = str(launch.get("tutorial_id", ""))
	_reward_multiplier = float(launch.get("campaign", {}).get("multiplier", 1.0))
	var config := {
		"player_deck": SessionRecovery.deck_from(launch.get("player_deck", {})),
		"opponent_deck": SessionRecovery.deck_from(launch.get("opponent_deck", {})),
		"player_guild": int(launch.get("player_guild", 0)),
		"opponent_guild": int(launch.get("opponent_guild", 0)),
		"ai_personality": recovered.manager.ai_controller.personality,
		"season_filter": launch.get("season_filter", []),
		"opponent_profile_card_id": StringName(str(launch.get("opponent_profile_card_id", ""))),
		"tutorial_level": TutorialLevels.get_level(_tutorial_level_id),
		"restored_tutorial_state": recovered.get("tutorial_state", {}),
		"restored_manager": recovered.manager,
		"recovery_record": record,
	}
	if launch.mode=="tournament":config["tournament_run_id"]=launch.tournament.run_id
	_start_battle(config)


var _staged_reward_manager := 0
var _staged_reward_batch: RefCounted
var _resumed_reward_batch: RefCounted
var _resumed_rewards: PostGameController

## Advance the live bracket in memory for presentation; profile participants wait for the final reels.
func _prepare_postmatch_rewards(result: String, manager: TCGMatchManager, cards: Array) -> Dictionary:
	if _staged_reward_manager != manager.get_instance_id():
		var pending := PostMatchBatch.read_current()
		if pending.error != OK or pending.get("found", false): return {"error": ERR_BUSY, "message": "Finish the previous reward plan first."}
		var won := result == "victory"
		if _tournament_active and _tournament_run != null and not _tournament_reported:
			_tournament_run.report_player_result(_tournament_current_match_id, won)
			_tournament_reported = true
		var champion := _tournament_active and _tournament_run != null and _tournament_run.player_won_tournament()
		var eliminated := _tournament_active and _tournament_run != null and _tournament_run.player_eliminated()
		var reward := 0
		if not _tutorial_level_id.is_empty(): reward = TutorialLevels.COMPLETION_DOUBLOONS if won else 0
		elif won and (not _tournament_active or champion): reward = maxi(roundi(_compute_base_reward(manager)*_reward_multiplier),0)
		elif not won and _campaign_mode and not _tournament_active: reward = -mini(_compute_loss_penalty(),CurrencyMgr.get_currency(str(preload("res://shared/util/game_currency.gd").for_context(0).currency_id)))
		var terminal := {"version": 1, "result": result, "reward": reward, "eligible": true,
			"currency_id": str(preload("res://shared/util/game_currency.gd").for_context(0).currency_id),
			"stats": JSON.parse_string(JSON.stringify(manager.get_match_stats())), "postgame": {"tournament": _tournament_active, "champion": champion}, "spins": []}
		if not _tutorial_level_id.is_empty(): terminal.tutorial_id = _tutorial_level_id
		elif _campaign_mode and (not _tournament_active or champion or eliminated):
			terminal.campaign = {"tier": _campaign_tier_id, "season": _campaign_season, "faction": int(_campaign_opponent_faction()), "multiplier": _reward_multiplier}
		_staged_reward_batch = PostMatchBatch.new()
		_staged_reward_manager = manager.get_instance_id()
		var tier := _tier_id_to_rarity(_campaign_tier_id)
		if won and _campaign_mode and _tutorial_level_id.is_empty() and (not _tournament_active or champion):
			terminal.spins = preload("res://icons_tcg/scripts/persistence/tcg_campaign_rewards.gd").freeze(_staged_reward_batch.session_id, {"tier": _campaign_tier_id, "season": _campaign_season}, cards, tier, _tournament_bounty_card_id, _tournament_run.player_came_through_losers() if _tournament_active else false)
		_staged_reward_batch.terminal = terminal
		_staged_reward_batch.presentation = {"player_guild": int(_battle_instance._player_guild) if is_instance_valid(_battle_instance) else 0,
			"opponent_guild": int(_campaign_opponent_faction()), "turns": manager.current_turn,
			"tier": tier, "season": _campaign_season, "campaign": _campaign_mode}
	if not _staged_reward_batch.stage(): return {"error": ERR_CANT_CREATE, "message": _staged_reward_batch.error}
	return {"error": OK, "flow": _staged_reward_batch}

func _resume_postmatch_rewards(data: Dictionary) -> void:
	if is_instance_valid(_resumed_rewards) or is_instance_valid(_battle_instance): return
	var batch := PostMatchBatch.new()
	if not batch.restore(data): _session_notice(batch.error); return
	_resumed_reward_batch = batch
	_resumed_rewards = PostGameController.new()
	_resumed_rewards.configure_reward_source(batch.source())
	_hide_current_menu()
	if _profile_bar != null: _profile_bar.hide()
	add_child(_resumed_rewards)
	var cards: Array = []
	for spin: Dictionary in batch.terminal.spins:
		for id: String in spin.faces:
			var card := CardDatabase.get_card(StringName(id))
			if card != null: cards.append(card)
	var info: Dictionary = batch.presentation
	_resumed_rewards.show_results(str(batch.terminal.result),int(info.get("player_guild",0)),int(info.get("opponent_guild",0)),int(info.get("turns",0)),null,batch.terminal.stats,int(batch.terminal.reward),bool(info.get("campaign",false)),int(info.get("tier",0)),cards,{},int(info.get("season",-1)))
	_resumed_rewards.restore_committed_rewards(batch.terminal.spins.slice(0,batch.index))
	_resumed_rewards.back_requested.connect(_close_resumed_rewards)

func _close_resumed_rewards() -> void:
	if _resumed_reward_batch == null or _resumed_reward_batch.remaining() > 0: return
	if not _resumed_reward_batch.flush(): _resumed_rewards.set_rewards_note(_resumed_reward_batch.error); return
	_resumed_rewards.queue_free(); _resumed_rewards = null; _resumed_reward_batch = null
	_restore_after_submenu()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_PAUSED,NOTIFICATION_APPLICATION_FOCUS_OUT,NOTIFICATION_WM_CLOSE_REQUEST] and _resumed_reward_batch != null:
		_resumed_reward_batch.flush()

func _exit_tree() -> void:
	if _resumed_reward_batch != null and _resumed_reward_batch.is_current(): _resumed_reward_batch.flush()
