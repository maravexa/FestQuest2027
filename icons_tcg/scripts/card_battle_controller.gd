## CardBattleController — interaction orchestrator for Quickplay matches.
## Composes shared UI components (GameBoardController, HandAreaController,
## CombatLogController, BottomBarController) and connects them to TCGMatchManager.
## Manages player interaction via a state machine.
class_name CardBattleController
extends Control

signal match_finished(result: String, action: String)

# ---------------------------------------------------------------------------
# Interaction state machine
# ---------------------------------------------------------------------------

enum InteractionState {
	WAITING,
	PLAY_IDLE,
	PLAY_CARD_SELECTED,
	PLAY_CHOOSING_SLOT,
	PLAY_CHOOSING_TARGET,
	COMBAT_IDLE,               # Attackers highlighted yellow, waiting for selection
	COMBAT_ATTACKER_SELECTED,  # One attacker selected, targets highlighted red
	COMBAT_ARROW_PREVIEW,      # Showing attack arrows, waiting for commit or skip
	COMBAT_LAUNCHER_SACRIFICE, # LAUNCHER selected, player picking a friendly creature to launch
}

var interaction_state: InteractionState = InteractionState.WAITING
var selected_hand_index: int = -1
var _selected_card: TCGCardInstance = null
var selected_attacker: TCGCardInstance = null
var _combat_creature: TCGCardInstance = null
var _arrow_preview_attackers: Array[TCGCardInstance] = []
var _attack_toggles: Dictionary = {}  ## TCGCardInstance → bool (true = attacking) during attack selection
var _launch_attacker: TCGCardInstance = null  ## LAUNCHER: the creature that is launching
var _launch_sacrifice: TCGCardInstance = null  ## LAUNCHER: selected sacrifice/launchable
var _is_processing_input: bool = false
var _special_target_type: Constants.SpecialTarget = Constants.SpecialTarget.ALL_ENEMIES  ## Target type of the special being aimed while in PLAY_CHOOSING_TARGET

# ---------------------------------------------------------------------------
# Viewer mode (LAN multiplayer guest / spectator)
# ---------------------------------------------------------------------------
# The SAME scene drives single-player, the host, the joining guest, and spectators, so the view is
# identical everywhere. In viewer mode no local TCGMatchManager runs: the board is rebuilt from the
# host's authoritative snapshots (apply_snapshot), the guest's inputs are relayed up through
# viewer_action_submitter, and a spectator's board hides both hands while still flashing both
# sides' plays. The interactive handlers below branch to lightweight viewer paths when is_viewer.

## True for a guest/spectator instance (no local engine; snapshot-driven, read-mostly board).
var is_viewer: bool = false
## True for a spectator (a viewer with no hand and no input).
var is_spectator: bool = false
## Guest input sink: called with an action Dictionary (see net_match_bridge ACTION SCHEMA). Set by
## the multiplayer battle-view controller to NetMatchBridge.submit_action.
var viewer_action_submitter: Callable = Callable()

## HOST-only: emitted whenever a combat flash arrow is drawn, with board-relative (0..1) endpoints
## so viewers can replay the same damage tracer on their own board. Wired only when the LAN host
## sets emit_net_tracers; the single-player path leaves it dormant.
signal net_tracer_fired(event: Dictionary)
## Set true by the multiplayer host controller so flash arrows are relayed to viewers.
var emit_net_tracers: bool = false

## HOST-only: emitted when a display-affecting board change happens that fires NO engine signal —
## currently the host player toggling a creature's combat stance during planning (switch_stance is a
## silent property assignment). The LAN host controller connects this to schedule a fresh snapshot
## so guests/spectators see the orientation flip immediately. Dormant in single-player (nothing
## connected), so the local path is unaffected.
signal board_display_changed

## Lightweight viewer selection (mirrors the relayed-action shape, not the full state machine).
enum ViewerSel { NONE, HAND_CREATURE, HAND_GEAR, HAND_SPECIAL, ATTACKER }
var _v_sel: ViewerSel = ViewerSel.NONE
var _v_hand_index: int = -1
var _v_attacker_inst: int = 0
var _v_stance: Constants.Stance = Constants.Stance.ATTACK
var _v_your_turn: bool = false
## Whether the LOCAL board's player (bottom) side is the one currently acting. Distinct from
## `_v_your_turn`: a spectator is never "you", but still needs to know which side's clock to show.
var _v_active_is_player: bool = false
var _v_phase: Constants.TurnPhase = Constants.TurnPhase.DRAW
var _v_turn: int = 0
## Guards the viewer's combat auto-end so a single `skip_combat` is relayed per combat turn rather
## than re-fired on every snapshot while the host's response is in flight. Reset on turn/phase change.
var _v_combat_autoend_sent: bool = false
## Display-only hand instances rebuilt from the latest snapshot (index == host hand index).
var _viewer_hand_cards: Array[TCGCardInstance] = []
## Seconds left on the multiplayer turn clock (-1 = no clock). Viewers tick it down locally
## between snapshots; the host reads it straight from the match manager.
var _mp_turn_seconds_left: float = -1.0

# ---------------------------------------------------------------------------
# Match config (stored for Play Again)
# ---------------------------------------------------------------------------

var _player_guild: Constants.GuildFaction = Constants.GuildFaction.IMPERIAL_LEGION
var _opponent_guild: Constants.GuildFaction = Constants.GuildFaction.SHADOW_LEGION
var _season_filter: Array = []

# ---------------------------------------------------------------------------
# Child components
# ---------------------------------------------------------------------------

var match_manager: TCGMatchManager = null
## Optional payout hook set by the launcher (e.g. Quickplay vs AI). Invoked the
## moment the match concludes as reward_provider.call(result, match_manager) and
## expected to return the number of doubloons awarded, which the post-game screen
## displays. Left unset (and thus skipped) for Sandbox and other modes.
var reward_provider: Callable = Callable()
## Set by the launcher (TCGMainController) for Campaign matches. When true, a
## victory opens the post-game slot machine seeded from the defeated AI's deck,
## scaled by campaign_tier (a Constants.Rarity value).
var is_campaign_mode: bool = false
var campaign_tier: int = Constants.Rarity.COMMON
## Tournament gauntlet context, set per-match by the launcher (TCGMainController). When
## tournament_active is true this match is one leg of a five-match gauntlet: rewards (doubloons
## + the post-game slot machine) are withheld until the final match is won, and a non-final win
## offers "Proceed to Next Match" instead of closing back to the bounty board.
var tournament_active: bool = false
var tournament_match_number: int = 0  # 1-based index of this match within the gauntlet
var tournament_total: int = 0          # total matches in the gauntlet (e.g. 5)

## Optional override for the post-game tournament context. A linear gauntlet derives is_final
## from match_number/total, but a double-elimination run only knows whether the player is
## finished (champion or eliminated) AFTER the reward provider has folded this match's result
## into the bracket. When set, this is called as provider.call(result) -> Dictionary AFTER the
## reward provider and supplies the full tournament_info dict (active/won/is_final/champion/…).
var tournament_info_provider: Callable = Callable()
var _game_board: GameBoardController = null
var _hand_area: HandAreaController = null
var _combat_log: CombatLogController = null
var _bottom_bar: BottomBarController = null
var _post_game: PostGameController = null
var _card_preview: CardPreviewController = null
var _board_bg: BoardBackground = null
var _attack_arrows_overlay: AttackArrowsOverlay = null
var _floating_combat_text: FloatingCombatText = null

## Creatures whose slot highlight the hover-damage preview overrode (red for damage, green for
## healing) on top of the resting attack-selection highlights. Restored to their base highlight
## when the hover clears so moving between targets doesn't leave stale paint behind.
var _hover_highlight_overrides: Array[TCGCardInstance] = []

# Hand panel (overlay)
var _hand_panel: PanelContainer = null
var _hand_expanded: bool = false

# Quit confirmation dialog — built lazily when the player presses X during an active match.
var _quit_confirm: StyledConfirmDialog = null

# Conjure Minion / Recycle select menu (overlay) — lets the player pick which graveyard card to
# raise (GRAVE_ROB → board) or recycle (RECYCLE / REUSE → hand). The same modal is reused for both.
var _conjure_menu: Control = null
var _conjure_bg_catcher: ColorRect = null
var _conjure_source_is_player: bool = true  # which graveyard the pending conjure/recycle draws from
var _graveyard_action_is_recycle: bool = false  # true while the open menu is a RECYCLE / REUSE pick
var _recycle_include_special: bool = false  # REUSE pulls SPECIAL too; plain RECYCLE is GEAR-only

# ---------------------------------------------------------------------------
# Sandbox dev mode (toggled at runtime via the combat-log dev console)
# ---------------------------------------------------------------------------
# Sandbox layers manual board tools on top of an ordinary match. It is off by default and can only
# be turned on with Dev Tools enabled, and never on a multiplayer client (a guest / spectator
# viewer). The "sandbox" dev command flips `sandbox_mode`; while it is on, Ctrl+Click on the board
# opens the debug menus: a creature slot spawns (empty → Icon/Minion picker) or edits the occupant;
# your deck adds any card to hand; either graveyard opens the enriched viewer (resurrect a card as
# Undead/Necromancy or Living/Regrowth onto that side); your identity square edits the play square
# (name, profile picture, current & max HP); the enemy identity toggles the AI. The debug menus are
# built lazily the first time sandbox is enabled so an ordinary match never pays their cost.
# Engaging sandbox neutralizes the match's rewards (see _suppress_rewards_for_sandbox) so the dev
# tool can't farm doubloons / stats.
var sandbox_mode: bool = false
var ai_enabled: bool = true
var debug_menu_open: bool = false
## Set once sandbox is engaged in this match; rewards/stats stay suppressed even if it's toggled off.
var _sandbox_used: bool = false
var _debug_bg_catcher: ColorRect = null
var _debug_spawn_menu: Control = null
var _debug_creature_editor: Control = null
var _debug_hand_add_menu: Control = null
var _debug_player_editor: Control = null

const AI_ACTION_DELAY: float = 0.4
const HAND_PANEL_HEIGHT_RATIO: float = 0.30  # 30% of viewport height
const TOP_BAR_HEIGHT: float = 38.0   # margin_top(4) + combat log top bar(34)
const BOTTOM_BAR_HEIGHT: float = 36.0

# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

func _ready() -> void:
	# Force the absolute root rendering background black before any UI draws on top.
	RenderingServer.set_default_clear_color(Color.BLACK)
	_build_layout()
	_setup_conjure_menu()

## Builds the Conjure Minion select overlay (a modal card-pick menu) plus its click-catcher.
## Both start hidden; the card grid inside the menu is built lazily on first open.
func _setup_conjure_menu() -> void:
	_conjure_bg_catcher = ColorRect.new()
	_conjure_bg_catcher.color = Color(0, 0, 0, 0.4)
	_conjure_bg_catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	_conjure_bg_catcher.visible = false
	_conjure_bg_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	# Clicking outside the menu is treated as "Back" — the attack is preserved.
	_conjure_bg_catcher.gui_input.connect(_on_conjure_bg_catcher_input)
	add_child(_conjure_bg_catcher)

	_conjure_menu = _ConjureSelectMenu.new()
	_conjure_menu.visible = false
	_conjure_menu.creature_chosen.connect(_on_conjure_card_chosen)
	_conjure_menu.back_pressed.connect(_close_conjure_menu)
	_conjure_menu.resurrect_requested.connect(_on_sandbox_resurrect)
	# Route the menu's card hovers through the battle's full-viewport _card_preview (the same
	# proven overlay the board uses) instead of a preview nested inside the centered menu, so the
	# floating detail panel is positioned in viewport space and never clipped off-screen.
	_conjure_menu.card_hovered.connect(_on_conjure_card_hovered)
	_conjure_menu.card_hover_exited.connect(_on_conjure_card_hover_exited)
	add_child(_conjure_menu)

func _on_conjure_card_hovered(card_instance: TCGCardInstance, hand_card: HandCard) -> void:
	if _card_preview != null:
		_card_preview.queue_preview(card_instance, hand_card.global_position, true)

func _on_conjure_card_hover_exited() -> void:
	if _card_preview != null:
		_card_preview.hide_preview()

func _build_layout() -> void:
	anchor_right = 1.0
	anchor_bottom = 1.0

	# Background — themed surface (parchment or cyber) set via setup_match
	_board_bg = BoardBackground.new()
	add_child(_board_bg)

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 6)
	margin.add_theme_constant_override("margin_top", 4)
	margin.add_theme_constant_override("margin_right", 6)
	margin.add_theme_constant_override("margin_bottom", 4)
	add_child(margin)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 0)
	margin.add_child(vbox)

	# Combat log — top bar always visible; log panel is an overlay (not in vbox)
	_combat_log = CombatLogController.new()
	_combat_log.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_combat_log.exit_requested.connect(_on_exit_requested)
	_combat_log.command_submitted.connect(_on_dev_command)
	vbox.add_child(_combat_log)

	# Game board — always fills the full remaining height between bars
	_game_board = GameBoardController.new()
	_game_board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_game_board.board_slot_clicked.connect(_on_board_slot_clicked)
	_game_board.board_slot_right_clicked.connect(_on_board_slot_right_clicked)
	_game_board.identity_clicked.connect(_on_identity_clicked)
	_game_board.identity_hovered.connect(_on_identity_hovered_preview)
	_game_board.identity_hover_exited.connect(_on_identity_hover_exited_preview)
	_game_board.board_background_clicked.connect(_cancel_current_selection)
	_game_board.deck_clicked.connect(_on_deck_or_graveyard_clicked)
	_game_board.graveyard_clicked.connect(_on_graveyard_clicked)
	vbox.add_child(_game_board)

	# Bottom bar — always visible, fixed min 36px
	_bottom_bar = BottomBarController.new()
	_bottom_bar.size_flags_vertical = Control.SIZE_SHRINK_END
	_bottom_bar.end_phase_pressed.connect(_on_end_phase_pressed)
	_bottom_bar.hand_toggle_pressed.connect(_toggle_hand)
	vbox.add_child(_bottom_bar)

	# Attach the combat log expandable panel as an overlay on top of the board.
	# Must be called after margin is added so we have the correct parent reference.
	_combat_log.attach_overlay(self, TOP_BAR_HEIGHT)

	# Hand overlay — anchored to bottom of viewport, above bottom bar.
	# Fully opaque gray panel that floats over the board (does not resize it).
	var hand_panel_style: StyleBoxFlat = StyleBoxFlat.new()
	hand_panel_style.bg_color = Color(0.133, 0.133, 0.133, 0.5)  # #222222 at 50%
	hand_panel_style.border_color = Color(0.3, 0.3, 0.3, 0.6)
	hand_panel_style.border_width_top = 2
	hand_panel_style.corner_radius_top_left = 6
	hand_panel_style.corner_radius_top_right = 6
	hand_panel_style.content_margin_top = 2
	hand_panel_style.content_margin_bottom = 2
	hand_panel_style.content_margin_left = 4
	hand_panel_style.content_margin_right = 4
	_hand_panel = PanelContainer.new()
	_hand_panel.anchor_left = 0.0
	_hand_panel.anchor_right = 1.0
	_hand_panel.anchor_top = 1.0
	_hand_panel.anchor_bottom = 1.0
	_hand_panel.offset_left = 0.0
	_hand_panel.offset_right = 0.0
	var hand_height: float = get_viewport_rect().size.y * HAND_PANEL_HEIGHT_RATIO
	_hand_panel.offset_top = -(BOTTOM_BAR_HEIGHT + hand_height)
	_hand_panel.offset_bottom = -BOTTOM_BAR_HEIGHT
	# Hand sits above the board (element pips draw at z 1), attack arrows (5) and
	# floating combat text (6) so nothing paints over the player's cards.
	# Stays below the hover card preview (z 100), which must float over the hand.
	_hand_panel.z_index = 10
	_hand_panel.visible = false
	_hand_panel.add_theme_stylebox_override("panel", hand_panel_style)
	add_child(_hand_panel)

	_hand_area = HandAreaController.new()
	_hand_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hand_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hand_area.hand_card_clicked.connect(_on_hand_card_clicked)
	_hand_panel.add_child(_hand_area)

	# Post-game overlay (hidden by default). Sits above everything else — the
	# board's element pips draw at z 1, the hand at 10, arrows (5), combat text
	# (6) and the hover preview (100). The results screen is modal and must have
	# nothing painted over it, so it takes the top z_index of all battle overlays.
	_post_game = PostGameController.new()
	_post_game.z_index = 200
	_post_game.visible = false
	_post_game.play_again_requested.connect(_on_play_again)
	_post_game.change_guild_requested.connect(_on_change_guild)
	_post_game.back_requested.connect(_on_back_to_menu)
	_post_game.proceed_requested.connect(_on_proceed_to_next_match)
	add_child(_post_game)

	# Attack arrows overlay — full-rect, passes mouse events through, draws above the board
	_attack_arrows_overlay = AttackArrowsOverlay.new()
	_attack_arrows_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_attack_arrows_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_attack_arrows_overlay.z_index = 5
	_attack_arrows_overlay.flash_arrow_added.connect(_on_flash_arrow_added)
	add_child(_attack_arrows_overlay)

	# Floating combat text — renders above arrows, below UI panels
	_floating_combat_text = FloatingCombatText.new()
	_floating_combat_text.set_anchors_preset(Control.PRESET_FULL_RECT)
	_floating_combat_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_floating_combat_text.z_index = 6
	add_child(_floating_combat_text)

	# Card preview overlay — floats over everything, ignores all mouse input
	_card_preview = CardPreviewController.new()
	add_child(_card_preview)

	# Wire board and hand hover signals to the preview
	_game_board.board_slot_hovered.connect(_on_slot_hovered)
	_game_board.board_slot_hover_exited.connect(_on_slot_hover_exited)
	_hand_area.hand_card_hovered.connect(_on_hand_hovered)
	_hand_area.hand_card_hover_exited.connect(_on_hand_hover_exited)

# ---------------------------------------------------------------------------
# Match lifecycle
# ---------------------------------------------------------------------------

func setup_match(
	player_deck: DeckDefinition,
	opponent_deck: DeckDefinition,
	ai_personality: AIPersonality,
	p_season_filter: Array,
	player_guild: Constants.GuildFaction = Constants.GuildFaction.IMPERIAL_LEGION,
	opponent_guild: Constants.GuildFaction = Constants.GuildFaction.SHADOW_LEGION,
	board_theme: String = "cyber",
	opponent_profile_card_id: StringName = &"",
	p_remote_opponent: bool = false,
	p_seed: int = 0,
	p_remote_player_one: bool = false
) -> void:
	_player_guild = player_guild
	_opponent_guild = opponent_guild
	_season_filter = p_season_filter
	_apply_board_theme(board_theme)

	match_manager = TCGMatchManager.new()
	add_child(match_manager)
	# A remote (human) opponent gets no AI pacing delay — its actions arrive over the network
	# and are applied as they come, so the host stays responsive between relayed inputs. A both-seats
	# remote (tournament refereed) match is likewise driven entirely by relayed input.
	match_manager.ai_action_delay = 0.0 if (p_remote_opponent or p_remote_player_one) else AI_ACTION_DELAY

	_connect_signals()
	match_manager.setup_match(player_deck, opponent_deck, ai_personality, p_season_filter, p_remote_opponent, p_seed, p_remote_player_one)
	# opponent_profile_card_id (when set, e.g. a Campaign bounty) pins the AI identity square to
	# the exact card art the player saw on the poster; otherwise the board derives its own.
	_game_board.setup(match_manager.board_state, player_guild, opponent_guild, player_deck, opponent_deck, opponent_profile_card_id)
	_force_all_containers_transparent()

	call_deferred("_start_match")

func _start_match() -> void:
	match_manager.start_match()

## Paints both identity squares with explicit usernames + avatars (multiplayer host side), so the
## opponent square shows the joined player's account rather than the deck's faction face. Safe to
## call any time after setup_match (the board + squares already exist).
func set_identity_profiles(player_name: String, player_pic_id: StringName, opponent_name: String, opponent_pic_id: StringName) -> void:
	if _game_board == null:
		return
	_game_board.set_side_identity(true, player_name, player_pic_id)
	_game_board.set_side_identity(false, opponent_name, opponent_pic_id)

# ---------------------------------------------------------------------------
# Viewer mode setup + snapshot rendering (LAN guest / spectator)
# ---------------------------------------------------------------------------

## Stands up this controller as a read-only viewer of a remote match: the full battle chrome
## (board, identity squares, hand panel, combat log, bottom bar, card preview, flash) is built
## exactly as for single-player, but no engine runs. Both identity squares are painted with the
## two accounts' usernames + profile pictures. A spectator gets no hand and no input.
func setup_viewer(
	player_guild: Constants.GuildFaction,
	opponent_guild: Constants.GuildFaction,
	board_theme: String,
	p_is_spectator: bool,
	player_name: String,
	player_pic_id: StringName,
	opponent_name: String,
	opponent_pic_id: StringName
) -> void:
	is_viewer = true
	is_spectator = p_is_spectator
	_player_guild = player_guild
	_opponent_guild = opponent_guild
	_apply_board_theme(board_theme)

	# A fresh, display-only board state; snapshots replace it wholesale on every update.
	_game_board.setup(TCGBoardState.new(), player_guild, opponent_guild)
	_force_all_containers_transparent()

	# Both player squares show real usernames + avatars (overriding the faction-name default).
	_game_board.set_side_identity(true, player_name, player_pic_id)
	_game_board.set_side_identity(false, opponent_name, opponent_pic_id)

	interaction_state = InteractionState.WAITING
	_bottom_bar.set_end_phase_visible(false)
	if is_spectator:
		# Spectators have no hand, so suppress the hand toggle entirely.
		_bottom_bar.set_hand_toggle_visible(false)
	_combat_log.add_event("Spectating LAN match" if is_spectator else "Joined LAN match", "normal", "match")

## Applies one authoritative board snapshot (see net_match_bridge SNAPSHOT SCHEMA). Rebuilds the
## board, refreshes the guest's hand, flashes any just-played card, and resyncs the turn clock.
func apply_snapshot(snapshot: Dictionary) -> void:
	if not is_viewer or _game_board == null:
		return
	var you: Dictionary = snapshot.get("you", {})
	var them: Dictionary = snapshot.get("them", {})
	var bs: TCGBoardState = TCGBoardState.new()
	bs.apply_display_side(true, you)
	bs.apply_display_side(false, them)
	_game_board.board_state = bs
	_game_board.refresh_full_board()

	var prev_turn: int = _v_turn
	var prev_phase: Constants.TurnPhase = _v_phase
	_v_turn = int(snapshot.get("turn", _v_turn))
	_v_phase = snapshot.get("phase", Constants.TurnPhase.DRAW)
	# Keep the combat-log syslog prefix in sync for spectators/guests (no local match-manager
	# signals fire on this path), so their UI-hint lines read `[<turn>:<phase>]` like the host's.
	_combat_log.set_turn_context(_v_turn, _phase_letter(_v_phase))
	_v_your_turn = bool(snapshot.get("your_turn", false))
	# A new turn or phase clears the once-per-combat auto-end guard (Issue 3).
	if _v_turn != prev_turn or _v_phase != prev_phase:
		_v_combat_autoend_sent = false
	_v_active_is_player = bool(snapshot.get("active_is_player", false))
	_mp_turn_seconds_left = float(snapshot.get("turn_seconds_left", -1.0))
	_update_timer_label()

	# A fresh authoritative state normally invalidates any in-progress selection. Preserve an
	# in-progress attacker selection across the update, though, so a stance toggle (which round-trips
	# through the host and returns as a new snapshot) doesn't drop the guest's selected attacker
	# mid-planning. Only restore it while it is still the guest's combat turn and the attacker is
	# still on the board and able to act.
	var prev_sel: ViewerSel = _v_sel
	var prev_attacker_inst: int = _v_attacker_inst
	_viewer_clear_selection()
	if (not is_spectator and prev_sel == ViewerSel.ATTACKER and prev_attacker_inst != 0
			and _v_your_turn and _v_phase == Constants.TurnPhase.COMBAT):
		var atk: TCGCardInstance = _viewer_find_creature_by_net_id(true, prev_attacker_inst)
		if atk != null and atk.can_attack():
			_v_sel = ViewerSel.ATTACKER
			_v_attacker_inst = prev_attacker_inst
			_v_stance = atk.stance
			_game_board.highlight_valid_targets([atk], "selected")
			_game_board.highlight_valid_targets(_viewer_all_creatures(false), "valid_target")

	# Combat-turn assistance for the interactive guest (never the spectator) when no attacker is
	# mid-selection: auto-end the phase if nothing is left to do (mirrors single-player's auto-skip
	# in _check_arrow_preview_transition), otherwise paint the attackable creatures yellow (mirrors
	# the host's _on_combat_action_needed).
	if not is_spectator and _v_your_turn and _v_phase == Constants.TurnPhase.COMBAT and _v_sel != ViewerSel.ATTACKER:
		if not _viewer_maybe_autoend_combat():
			_game_board.highlight_valid_targets(_viewer_get_attackers(), "attackable")

	if not is_spectator:
		_rebuild_viewer_hand(you.get("hand", []), int(snapshot.get("spawn_points", 0)))
		# Auto-open the hand on the guest's play phase, close it otherwise (mirrors single-player).
		if _v_your_turn and _v_phase == Constants.TurnPhase.PLAY and not _hand_expanded:
			_toggle_hand()
		elif (not _v_your_turn or _v_phase == Constants.TurnPhase.COMBAT) and _hand_expanded:
			_toggle_hand()

	var flash: Dictionary = snapshot.get("flash", {})
	if not flash.is_empty():
		_viewer_flash(flash)

	# Replay any combat damage tracers the host recorded since the last snapshot.
	var tracer_log: Array = snapshot.get("log", [])
	if not tracer_log.is_empty():
		_viewer_replay_tracers(tracer_log)

	_update_viewer_bottom_bar()

## HOST: a flash arrow was just drawn on the live board. Normalize its endpoints to board-relative
## (0..1) fractions and re-emit so the multiplayer host controller can relay them to viewers, who
## map the fractions back onto their own (possibly vertically mirrored) board. No-op unless the LAN
## host enabled relaying.
func _on_flash_arrow_added(from_global: Vector2, to_global: Vector2, damage: int, element: Constants.ElementType) -> void:
	if not emit_net_tracers or _game_board == null:
		return
	var rect: Rect2 = _game_board.get_global_rect()
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	net_tracer_fired.emit({
		"fx": (from_global.x - rect.position.x) / rect.size.x,
		"fy": (from_global.y - rect.position.y) / rect.size.y,
		"tx": (to_global.x - rect.position.x) / rect.size.x,
		"ty": (to_global.y - rect.position.y) / rect.size.y,
		"dmg": damage,
		"el": int(element),
	})

## VIEWER: replays the host's recorded tracers as flash arrows on this board. Endpoints arrive as
## board-relative fractions (already vertically flipped per-recipient by the host when the viewer's
## perspective is mirrored), so we map them straight back onto our own board's global rect.
func _viewer_replay_tracers(events: Array) -> void:
	if _attack_arrows_overlay == null or _game_board == null:
		return
	var rect: Rect2 = _game_board.get_global_rect()
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	for ev_v: Variant in events:
		var ev: Dictionary = ev_v as Dictionary
		var from_global := Vector2(
			rect.position.x + float(ev.get("fx", 0.0)) * rect.size.x,
			rect.position.y + float(ev.get("fy", 0.0)) * rect.size.y
		)
		var to_global := Vector2(
			rect.position.x + float(ev.get("tx", 0.0)) * rect.size.x,
			rect.position.y + float(ev.get("ty", 0.0)) * rect.size.y
		)
		var element: Constants.ElementType = int(ev.get("el", 0)) as Constants.ElementType
		_attack_arrows_overlay.add_flash_arrow(from_global, to_global, int(ev.get("dmg", 0)), element)

## Rebuilds the guest's hand strip from the snapshot's revealed hand views.
func _rebuild_viewer_hand(hand_views: Array, spawn_points: int) -> void:
	_viewer_hand_cards.clear()
	for hv: Variant in hand_views:
		var inst: TCGCardInstance = TCGCardInstance.from_net_view(hv as Dictionary, true)
		if inst != null:
			_viewer_hand_cards.append(inst)
	_hand_area.update_hand(_viewer_hand_cards, _v_phase, spawn_points)
	_bottom_bar.update_hand_count(_viewer_hand_cards.size())

## Flashes a just-played card on the correct side. The host computes which side ("is_player") the
## play lands on from this recipient's seat, so we just forward it to the board.
func _viewer_flash(flash: Dictionary) -> void:
	var card_id: StringName = StringName(String(flash.get("card_id", "")))
	var def: CardDefinition = CardDatabase.get_card(card_id)
	if def == null:
		return
	var inst: TCGCardInstance = TCGCardInstance.new()
	inst.definition = def
	inst.net_display = true
	_game_board.flash_card(bool(flash.get("is_player", false)), inst)

func _update_viewer_bottom_bar() -> void:
	_bottom_bar.update_phase(_v_turn, _v_phase)
	# update_phase exposes the End button for PLAY/COMBAT; a spectator never gets one, and a guest
	# only on their own turn.
	if is_spectator:
		_bottom_bar.set_end_phase_visible(false)
	else:
		var can_act: bool = _v_your_turn and (_v_phase == Constants.TurnPhase.PLAY or _v_phase == Constants.TurnPhase.COMBAT)
		_bottom_bar.set_end_phase_visible(can_act)

# --- Viewer interaction (mirrors the relayed-action shape) -------------------

func _viewer_clear_selection() -> void:
	_v_sel = ViewerSel.NONE
	_v_hand_index = -1
	_v_attacker_inst = 0
	if _hand_area != null:
		_hand_area.deselect_all()
	if _game_board != null:
		_game_board.clear_all_highlights()
	_clear_hover_damage_preview()

func _viewer_submit(action: Dictionary) -> void:
	if viewer_action_submitter.is_valid():
		viewer_action_submitter.call(action)
	# The board only changes when the host's next snapshot arrives — never simulate locally.
	_viewer_clear_selection()
	_update_viewer_bottom_bar()

## The display-only creature at a board position, read from the snapshot-built board state.
func _viewer_creature_at(is_player_side: bool, is_front_row: bool, slot: int) -> TCGCardInstance:
	if _game_board == null or _game_board.board_state == null:
		return null
	var row: Array = _game_board.board_state.get_front_row(is_player_side) if is_front_row else _game_board.board_state.get_back_row(is_player_side)
	if slot >= 0 and slot < row.size():
		return row[slot] as TCGCardInstance
	return null

func _viewer_on_hand_card_clicked(hand_index: int) -> void:
	if is_spectator or not _v_your_turn or _v_phase != Constants.TurnPhase.PLAY:
		return
	if hand_index < 0 or hand_index >= _viewer_hand_cards.size():
		return
	# Clicking the selected card again cancels.
	if hand_index == _v_hand_index:
		_viewer_clear_selection()
		_update_viewer_bottom_bar()
		return
	_v_hand_index = hand_index
	_hand_area.select_card(hand_index)
	_game_board.clear_all_highlights()
	match _viewer_hand_cards[hand_index].definition.card_class:
		Constants.CardClass.ICON, Constants.CardClass.MINION:
			_v_sel = ViewerSel.HAND_CREATURE
			_viewer_highlight_empty_player_slots()
		Constants.CardClass.GEAR:
			_v_sel = ViewerSel.HAND_GEAR
			_game_board.highlight_valid_targets(_viewer_all_creatures(true), "valid_target")
		Constants.CardClass.SPECIAL:
			_v_sel = ViewerSel.HAND_SPECIAL
			# Same per-type highlighting as the host: foes red, friendlies green, faces lit for
			# SELF_PLAYER / ENEMY_PLAYER. The local player (bottom side) is always the caster.
			var stt: Constants.SpecialTarget = _viewer_hand_cards[hand_index].definition.special_target_type
			if SpecialResolver.highlights_enemy_creatures(stt):
				_game_board.highlight_valid_targets(_viewer_all_creatures(false), "valid_target")
			if SpecialResolver.highlights_ally_creatures(stt):
				_game_board.highlight_valid_targets(_viewer_all_creatures(true), "heal_living")
			if SpecialResolver.targets_self_face(stt):
				_game_board.highlight_identity(true, "valid_target")
			if SpecialResolver.targets_enemy_face(stt):
				_game_board.highlight_identity(false, "valid_target")
		_:
			_v_sel = ViewerSel.NONE

func _viewer_on_board_slot_clicked(slot_index: int, is_front_row: bool, is_player_side: bool) -> void:
	if is_spectator or not _v_your_turn:
		return
	if _v_phase == Constants.TurnPhase.PLAY:
		match _v_sel:
			ViewerSel.HAND_CREATURE:
				if is_player_side and _viewer_creature_at(true, is_front_row, slot_index) == null:
					_viewer_submit({"type": "spawn", "hand_index": _v_hand_index, "slot": slot_index})
			ViewerSel.HAND_GEAR:
				var gtarget: TCGCardInstance = _viewer_creature_at(is_player_side, is_front_row, slot_index)
				if gtarget != null:
					_viewer_submit({"type": "equip", "hand_index": _v_hand_index, "target_inst": gtarget.net_id})
			ViewerSel.HAND_SPECIAL:
				var starget: TCGCardInstance = _viewer_creature_at(is_player_side, is_front_row, slot_index)
				if starget != null and _v_hand_index >= 0 and _v_hand_index < _viewer_hand_cards.size():
					var stt: Constants.SpecialTarget = _viewer_hand_cards[_v_hand_index].definition.special_target_type
					var v_side_ok: bool = (is_player_side and SpecialResolver.highlights_ally_creatures(stt)) \
						or (not is_player_side and SpecialResolver.highlights_enemy_creatures(stt))
					if v_side_ok:
						# AoE specials hit the whole side — send no target (-1); the host resolver
						# iterates the side. Single / splash send the clicked creature's inst id.
						var inst_id: int = -1 if SpecialResolver.is_aoe(stt) else starget.net_id
						_viewer_submit({"type": "special", "hand_index": _v_hand_index, "target_inst": inst_id})
			_:
				pass
	elif _v_phase == Constants.TurnPhase.COMBAT:
		if _v_sel == ViewerSel.ATTACKER:
			if not is_player_side:
				var tgt: TCGCardInstance = _viewer_creature_at(false, is_front_row, slot_index)
				if tgt != null:
					_viewer_submit({"type": "attack", "attacker_inst": _v_attacker_inst, "stance": int(_v_stance), "target_inst": tgt.net_id})
			return
		if is_player_side:
			var atk: TCGCardInstance = _viewer_creature_at(true, is_front_row, slot_index)
			if atk != null and atk.can_attack():
				_v_attacker_inst = atk.net_id
				_v_sel = ViewerSel.ATTACKER
				_v_stance = Constants.Stance.ATTACK
				_game_board.clear_all_highlights()
				_game_board.highlight_valid_targets([atk], "selected")
				_game_board.highlight_valid_targets(_viewer_all_creatures(false), "valid_target")
				_combat_log.add_event("Selected attacker — click an enemy (or the enemy face) to attack; right-click to toggle stance", "combat", "select")

func _viewer_on_board_slot_right_clicked(slot_index: int, is_front_row: bool, is_player_side: bool) -> void:
	# Right-click an own creature while an attacker is selected to flip the stance the attack is
	# sent with (matching single-player's right-click-to-toggle-stance).
	if is_spectator or _v_sel != ViewerSel.ATTACKER or not is_player_side:
		return
	var creature: TCGCardInstance = _viewer_creature_at(true, is_front_row, slot_index)
	if creature == null or creature.net_id != _v_attacker_inst:
		return
	_v_stance = Constants.Stance.DEFENSE if _v_stance == Constants.Stance.ATTACK else Constants.Stance.ATTACK
	_combat_log.add_event("Attack stance: %s" % Constants.Stance.keys()[_v_stance], "combat", "stance")
	# Relay the toggle so the host flips the authoritative creature's stance now (matching the host's
	# own planning behaviour) and broadcasts a snapshot — that makes the orientation flip visible to
	# the host, the spectator, and (via the returning snapshot) this guest. Unlike the other viewer
	# actions we do NOT clear the selection: the guest is still picking an attack target. The chosen
	# stance also rides along with the eventual "attack" action, so the host stays in sync either way.
	if viewer_action_submitter.is_valid():
		viewer_action_submitter.call({"type": "stance", "attacker_inst": _v_attacker_inst, "stance": int(_v_stance)})

func _viewer_on_identity_clicked(p_is_player: bool) -> void:
	if is_spectator:
		return
	# Face-targeting specials (SELF_PLAYER / ENEMY_PLAYER) confirm on the matching identity square.
	if _v_sel == ViewerSel.HAND_SPECIAL and _v_your_turn and _v_phase == Constants.TurnPhase.PLAY \
			and _v_hand_index >= 0 and _v_hand_index < _viewer_hand_cards.size():
		var stt: Constants.SpecialTarget = _viewer_hand_cards[_v_hand_index].definition.special_target_type
		var face_ok: bool = (p_is_player and SpecialResolver.targets_self_face(stt)) \
			or (not p_is_player and SpecialResolver.targets_enemy_face(stt))
		if face_ok:
			_viewer_submit({"type": "special", "hand_index": _v_hand_index, "target_inst": -1})
		return
	# Clicking the enemy face with an attacker selected is a direct attack.
	if _v_sel != ViewerSel.ATTACKER or p_is_player:
		return
	_viewer_submit({"type": "direct", "attacker_inst": _v_attacker_inst})

func _viewer_on_end_phase_pressed() -> void:
	if is_spectator or not _v_your_turn:
		return
	if _v_phase == Constants.TurnPhase.PLAY:
		_viewer_submit({"type": "end_play"})
	elif _v_phase == Constants.TurnPhase.COMBAT:
		_viewer_submit({"type": "skip_combat"})

func _viewer_highlight_empty_player_slots() -> void:
	var sel_card: TCGCardInstance = _viewer_hand_cards[_v_hand_index] if (_v_hand_index >= 0 and _v_hand_index < _viewer_hand_cards.size()) else null
	if sel_card == null:
		return
	var want_front: bool = sel_card.definition.card_class == Constants.CardClass.MINION
	var data_row: Array = _game_board.board_state.get_front_row(true) if want_front else _game_board.board_state.get_back_row(true)
	var visual_slots: Array[CardSlot] = _game_board._player_front_slots if want_front else _game_board._player_back_slots
	for i: int in range(data_row.size()):
		if i < visual_slots.size() and data_row[i] == null:
			visual_slots[i].set_highlight("spawn_valid")

func _viewer_all_creatures(is_player_side: bool) -> Array[TCGCardInstance]:
	var empty: Array[TCGCardInstance] = []
	if _game_board == null or _game_board.board_state == null:
		return empty
	return _game_board.board_state.get_all_creatures(is_player_side)

## The guest's own creatures that can still attack this combat phase (display-board equivalent of
## the host's _get_player_attackers). Display instances answer can_attack() from the host snapshot.
func _viewer_get_attackers() -> Array[TCGCardInstance]:
	var result: Array[TCGCardInstance] = []
	for c: TCGCardInstance in _viewer_all_creatures(true):
		if c != null and c.can_attack():
			result.append(c)
	return result

## Relays a single `skip_combat` when the guest has nothing left to do this combat turn — no
## attackers remain, or no remaining attacker has an enemy creature target or a non-combat action.
## With apply_remote_skip_combat's undefended-face auto-attack, an empty enemy board is handled by
## the host. Returns true if it relayed (the caller then skips re-highlighting). Guarded to fire
## once per combat turn. Mirrors single-player's _check_arrow_preview_transition auto-skip.
func _viewer_maybe_autoend_combat() -> bool:
	if _v_combat_autoend_sent or _game_board == null or _game_board.board_state == null:
		return false
	var remaining: Array[TCGCardInstance] = _viewer_get_attackers()
	var should_end: bool = true
	if not remaining.is_empty():
		for atk: TCGCardInstance in remaining:
			if not _game_board.board_state.get_valid_targets(atk, true).is_empty():
				should_end = false
				break
			if _viewer_attacker_has_noncombat_action(atk):
				should_end = false
				break
	if not should_end:
		return false
	_v_combat_autoend_sent = true
	_viewer_submit({"type": "skip_combat"})
	return true

## True if the attacker has a useful combat action that needs no enemy creature — a HEAL-ability
## creature with an injured non-MECH ally. Mirrors the heal branch of the host's
## _attacker_has_ally_or_graveyard_action; GRAVE_ROB/RECYCLE conjure verbs are intentionally not
## covered for the remote client (already unwired per docs/MULTIPLAYER_LAN.md).
func _viewer_attacker_has_noncombat_action(attacker: TCGCardInstance) -> bool:
	if attacker == null or not _creature_has_heal_ability(attacker):
		return false
	for ally: TCGCardInstance in _viewer_all_creatures(true):
		if ally == attacker or ally == null or not ally.is_alive():
			continue
		if ally.definition.living_type == Constants.LivingType.MECH:
			continue
		if ally.current_hp < ally.max_hp:
			return true
	return false

## Finds the display-only board creature carrying the given stable net id (or null), used to
## re-anchor the guest's attacker selection after a snapshot rebuilds the board.
func _viewer_find_creature_by_net_id(is_player_side: bool, net_id: int) -> TCGCardInstance:
	if net_id == 0:
		return null
	for c: TCGCardInstance in _viewer_all_creatures(is_player_side):
		if c != null and c.net_id == net_id:
			return c
	return null

# --- Turn-clock readout (host + viewers) -------------------------------------

## Routes the turn clock to the board's per-side timer squares (beside each graveyard) rather than
## the bottom bar, so all three views see the countdown sitting on the active player's side and
## switching sides as turns alternate. The active side is the local player (bottom) when it's the
## player's turn (host/single-player) or `active_is_player` from the snapshot (guest/spectator).
func _update_timer_label() -> void:
	if _game_board == null:
		return
	var active_is_player: bool
	if is_viewer:
		active_is_player = _v_active_is_player
	elif match_manager != null:
		active_is_player = match_manager.is_player_turn
	else:
		active_is_player = true
	_game_board.set_turn_timer(_mp_turn_seconds_left, active_is_player)

func _process(delta: float) -> void:
	if is_viewer:
		# Tick the clock down locally between snapshots for a smooth countdown; each snapshot
		# resyncs it to the host's authoritative value.
		if _mp_turn_seconds_left > 0.0:
			_mp_turn_seconds_left = maxf(0.0, _mp_turn_seconds_left - delta)
			_update_timer_label()
	elif match_manager != null and match_manager.turn_time_limit > 0.0:
		_mp_turn_seconds_left = match_manager.get_turn_time_left()
		_update_timer_label()

func _apply_board_theme(board_theme: String) -> void:
	if _board_bg == null:
		return
	match board_theme:
		"parchment":
			_board_bg.apply_parchment_theme()
		_:
			_board_bg.apply_cyber_theme()

func _force_all_containers_transparent() -> void:
	# Force game_board root panel to transparent so the board_background shows through
	var board_transparent := StyleBoxEmpty.new()
	_game_board.add_theme_stylebox_override("panel", board_transparent)
	# Recursively clear all container/row backgrounds in the board tree
	_make_transparent_recursive(_game_board)

func _make_transparent_recursive(node: Node) -> void:
	for child: Node in node.get_children():
		# Skip card slot instances — they manage their own styling
		if child is DeckSquare or child is IdentitySquare or child.has_method("update_display"):
			continue
		if child is PanelContainer:
			(child as PanelContainer).add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		_make_transparent_recursive(child)

func _connect_signals() -> void:
	# Phase flow
	match_manager.phase_changed.connect(_on_phase_changed)
	match_manager.turn_started.connect(_on_turn_started)
	match_manager.match_started.connect(_on_match_started)
	match_manager.coin_flip_resolved.connect(_on_coin_flip_resolved)
	match_manager.match_ended.connect(_on_match_ended)

	# Play phase
	match_manager.player_play_phase_started.connect(_on_play_phase_started)
	match_manager.creature_spawned.connect(_on_creature_spawned)
	match_manager.gear_equipped.connect(_on_gear_equipped)
	match_manager.special_played.connect(_on_special_played)
	match_manager.conjure_resolved.connect(_on_conjure_resolved)
	match_manager.recycle_resolved.connect(_on_recycle_resolved)

	# Combat phase
	match_manager.player_combat_action_needed.connect(_on_combat_action_needed)
	match_manager.player_direct_attacks_pending.connect(_on_direct_attacks_pending)
	match_manager.player_all_attacks_resolved.connect(_on_all_attacks_resolved)
	match_manager.attack_resolved.connect(_on_attack_resolved)
	match_manager.parry_resolved.connect(_on_parry_resolved)
	match_manager.momentum_chain.connect(_on_momentum_chain)
	match_manager.splash_resolved.connect(_on_splash_resolved)
	match_manager.splash_heal_resolved.connect(_on_splash_heal_resolved)
	match_manager.creature_killed.connect(_on_creature_killed)
	match_manager.creature_stunned.connect(_on_creature_stunned)
	match_manager.creature_frozen.connect(_on_creature_frozen)

	# Elements
	match_manager.element_stack_applied.connect(_on_element_applied)
	match_manager.burn_tick.connect(_on_burn_tick)
	match_manager.poison_tick.connect(_on_poison_tick)
	match_manager.sanguine_drain.connect(_on_sanguine_drain)

	# Direct player damage
	match_manager.direct_damage_dealt.connect(_on_direct_damage_dealt)

	# Other
	match_manager.shield_reset.connect(_on_shield_reset)
	match_manager.deckout_damage.connect(_on_deckout)
	match_manager.creature_state_changed.connect(_on_creature_state_changed)

# ---------------------------------------------------------------------------
# Refresh helpers
# ---------------------------------------------------------------------------

func _refresh_all() -> void:
	if match_manager == null or match_manager.board_state == null:
		return
	_game_board.refresh_full_board()
	_bottom_bar.update_hand_count(match_manager.board_state.get_hand(true).size())

## Public board-orientation repaint for the LAN host. After the host applies a guest's relayed stance
## toggle (TCGMatchManager.apply_remote_stance), the authoritative creature's stance is mutated
## silently — switch_stance fires no engine signal, so none of the host's engine-signal handlers run
## and its own live board never repaints. The multiplayer view controller calls this to flip the host's
## local card orientation immediately. No-op until the board exists; single-player never calls this.
func refresh_board_display() -> void:
	if _game_board == null:
		return
	_game_board.refresh_full_board()

func _refresh_hand() -> void:
	if match_manager == null or match_manager.board_state == null:
		return
	var phase: Constants.TurnPhase = match_manager.current_phase
	var sp: int = match_manager.active_spawn_points
	_hand_area.update_hand(match_manager.board_state.get_hand(true), phase, sp)
	_bottom_bar.update_hand_count(match_manager.board_state.get_hand(true).size())

func _refresh_after_action() -> void:
	if match_manager == null or match_manager.board_state == null:
		return
	_game_board.refresh_full_board()
	var hand: Array[TCGCardInstance] = match_manager.board_state.get_hand(true)
	_hand_area.update_hand(hand, match_manager.current_phase, match_manager.active_spawn_points)
	_bottom_bar.update_hand_count(hand.size())

func _cancel_current_selection() -> void:
	_clear_hover_damage_preview()
	match interaction_state:
		InteractionState.PLAY_IDLE, \
		InteractionState.PLAY_CARD_SELECTED, \
		InteractionState.PLAY_CHOOSING_SLOT, \
		InteractionState.PLAY_CHOOSING_TARGET:
			selected_hand_index = -1
			_selected_card = null
			_hand_area.deselect_all()
			_game_board.clear_all_highlights()
			interaction_state = InteractionState.PLAY_IDLE
		InteractionState.COMBAT_ATTACKER_SELECTED:
			_launch_sacrifice = null
			_launch_attacker = null
			_deselect_attacker()
		InteractionState.COMBAT_LAUNCHER_SACRIFICE:
			# Cancel launch sacrifice selection — return to COMBAT_IDLE
			_launch_attacker = null
			_launch_sacrifice = null
			interaction_state = InteractionState.COMBAT_IDLE
			_game_board.clear_all_highlights()
			_paint_attacker_highlights(_get_player_attackers())
		InteractionState.COMBAT_ARROW_PREVIEW:
			# Cancelling from attack selection returns to COMBAT_IDLE
			_clear_attack_arrows()
			_arrow_preview_attackers.clear()
			_attack_toggles.clear()
			_bottom_bar.update_phase(match_manager.current_turn, Constants.TurnPhase.COMBAT)
			interaction_state = InteractionState.COMBAT_IDLE
			_game_board.clear_all_highlights()
			_paint_attacker_highlights(_get_player_attackers())
		_:
			pass  # WAITING or COMBAT_IDLE — nothing to cancel

# ---------------------------------------------------------------------------
# Input handling (hotkeys + Escape to deselect)
# ---------------------------------------------------------------------------

## Returns true if any debug/editor popup is currently open, so hotkeys don't fire behind it.
func _is_popup_open() -> bool:
	if sandbox_mode and debug_menu_open:
		return true
	# The graveyard / conjure viewer (every game mode) is modal too — don't let SPACE/TAB/ENTER
	# leak through to the board behind it. (Escape is handled ahead of this check so it can close it.)
	if _conjure_bg_catcher != null and _conjure_bg_catcher.visible:
		return true
	# The quit/leave confirmation is an in-scene overlay (not a modal Window), so the hotkeys would
	# otherwise still fire behind it — block them while it's up. (Escape is handled ahead of this.)
	if _quit_confirm != null and _quit_confirm.visible:
		return true
	return false

## Handles SPACE / TAB / ENTER / ESC hotkeys.
## Using _input() (not _unhandled_input()) so TAB is consumed before Godot's focus
## system cycles focus between UI elements.
func _input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return

	# Don't fire hotkeys when a text input or spinbox has keyboard focus
	var focused: Control = get_viewport().gui_get_focus_owner()
	if focused is LineEdit or focused is TextEdit or focused is SpinBox:
		return

	# ESCAPE is handled first, even while an overlay menu is open, so it can close
	# that menu (the other hotkeys stay blocked behind an open popup).
	if event.keycode == KEY_ESCAPE:
		if _handle_escape():
			get_viewport().set_input_as_handled()
		return

	# Don't fire the remaining hotkeys when a debug/editor popup is open
	if _is_popup_open():
		return

	match event.keycode:
		KEY_SPACE:
			if not is_spectator:  # spectators have no hand to toggle
				_toggle_hand()
			get_viewport().set_input_as_handled()
		KEY_TAB:
			_combat_log.toggle_expanded()
			get_viewport().set_input_as_handled()
		KEY_ENTER, KEY_KP_ENTER:
			_on_end_phase_pressed()
			get_viewport().set_input_as_handled()

## ESCAPE behaviour, in priority order. Returns true when it consumed the key.
##   1. A native confirmation dialog (quit) is up → let it handle its own Escape.
##   2. A sandbox debug menu is open → close it (card picker, creature/player editor, …).
##   3. The graveyard / conjure viewer is open → close it (every game mode, not just sandbox).
##   4. There is an in-progress selection (a card, attacker, …) → cancel it.
##   5. Nothing else to dismiss in the normal game → same as the X button (quit confirmation).
func _handle_escape() -> bool:
	# Let an open confirmation dialog manage its own Escape (cancel button).
	if _quit_confirm != null and _quit_confirm.visible:
		return false
	if debug_menu_open:
		_close_debug_menus()
		return true
	if _conjure_bg_catcher != null and _conjure_bg_catcher.visible:
		_close_conjure_menu()
		return true
	if is_viewer:
		_viewer_clear_selection()
		return true
	if _has_active_selection():
		_cancel_current_selection()
		return true
	# No overlay menu and no pending selection: mirror the X / exit button.
	_on_exit_requested()
	return true

## True while the player has an in-progress selection that Escape should cancel rather than
## treating the key as a request to leave the match.
func _has_active_selection() -> bool:
	match interaction_state:
		InteractionState.PLAY_CARD_SELECTED, \
		InteractionState.PLAY_CHOOSING_SLOT, \
		InteractionState.PLAY_CHOOSING_TARGET, \
		InteractionState.COMBAT_ATTACKER_SELECTED, \
		InteractionState.COMBAT_LAUNCHER_SACRIFICE, \
		InteractionState.COMBAT_ARROW_PREVIEW:
			return true
		_:
			return false

# ---------------------------------------------------------------------------
# Combat-log formatting helpers
# ---------------------------------------------------------------------------

## Single-letter phase code (D/P/C/E) for the syslog `[<turn>:<phase>]` prefix.
func _phase_letter(phase: Constants.TurnPhase) -> String:
	match phase:
		Constants.TurnPhase.DRAW:
			return "D"
		Constants.TurnPhase.PLAY:
			return "P"
		Constants.TurnPhase.COMBAT:
			return "C"
		Constants.TurnPhase.END:
			return "E"
	return "?"

## Faction-coloured creature/card name for a live instance (BBCode for the log).
func _cname(card: TCGCardInstance) -> String:
	if card == null or card.definition == null:
		return "unknown"
	return CombatLogController.fmt_creature(card.definition.card_name, card.definition.faction)

## Faction-coloured creature/card name for a bare definition.
func _cdef(def: CardDefinition) -> String:
	if def == null:
		return "unknown"
	return CombatLogController.fmt_creature(def.card_name, def.faction)

## Element chip (element-coloured background + contrasting label) for the log.
func _celem(element: Constants.ElementType) -> String:
	return CombatLogController.fmt_element(element)

# ---------------------------------------------------------------------------
# Match manager signal handlers
# ---------------------------------------------------------------------------

func _on_match_started() -> void:
	_combat_log.add_event("Match started!", "normal", "match")
	_refresh_all()

func _on_coin_flip_resolved(player_goes_first: bool) -> void:
	if player_goes_first:
		_combat_log.add_event("Coin flip: you win the toss and go first!", "normal", "match")
	else:
		_combat_log.add_event("Coin flip: opponent wins the toss and goes first!", "normal", "match")

func _on_match_ended(result: String) -> void:
	interaction_state = InteractionState.WAITING
	selected_attacker = null
	_clear_attack_arrows()
	_arrow_preview_attackers.clear()
	_attack_toggles.clear()
	_combat_log.add_event("Match ended: %s" % result.to_upper(), "normal", "match")
	_bottom_bar.set_end_phase_visible(false)
	_refresh_all()

	# Pay out any match-end reward (Quickplay doubloons) now, while the match
	# manager still holds final HP, so the post-game screen can display it. The
	# reward provider itself withholds doubloons for an unfinished Tournament gauntlet
	# (returning 0 until the final match is won), so this honours the all-or-nothing rule.
	var doubloons_won: int = 0
	if reward_provider.is_valid():
		doubloons_won = reward_provider.call(result, match_manager)

	# Tournament context for the post-game screen: the progress line and the "Next Match" button
	# key off this. is_final marks the point where the player can no longer continue (the last
	# leg of a linear gauntlet, or — for a double-elimination run — the match that crowned or
	# eliminated them). A double-elim host supplies tournament_info_provider, which is consulted
	# AFTER the reward provider so the bracket already reflects this match's result.
	var is_final: bool = tournament_active and tournament_match_number >= tournament_total
	var tournament_info: Dictionary = {}
	if tournament_active:
		if tournament_info_provider.is_valid():
			tournament_info = tournament_info_provider.call(result)
			is_final = tournament_info.get("is_final", is_final)
		else:
			tournament_info = {
				"active": true,
				"match_number": tournament_match_number,
				"total": tournament_total,
				"won": result == "victory",
				"is_final": is_final,
			}

	# Card rewards (the slot machine) follow the same all-or-nothing rule as doubloons: only the
	# final Tournament win opens the reels. A mid-gauntlet win (or any loss) shows no rewards, so
	# the opponent's cards are withheld and the slot machine stays closed.
	var show_rewards: bool = (not tournament_active) or (result == "victory" and is_final)
	var reward_cards: Array = _collect_opponent_cards() if show_rewards else []

	# Show post-game results. On a Campaign win the slot machine draws its reward
	# pool from the deck we just defeated.
	_post_game.show_results(
		result,
		_player_guild,
		_opponent_guild,
		match_manager.current_turn,
		match_manager.board_state,
		match_manager.match_stats,
		doubloons_won,
		is_campaign_mode,
		campaign_tier,
		reward_cards,
		tournament_info
	)

## Reconstructs the defeated AI's full deck (every card it held in any zone) as a
## flat list of CardDefinitions for the slot machine to draw rewards from.
func _collect_opponent_cards() -> Array:
	var cards: Array = []
	if match_manager == null or match_manager.board_state == null:
		return cards
	var bs: TCGBoardState = match_manager.board_state
	var zones: Array = [
		bs.opponent_deck,
		bs.opponent_hand,
		bs.opponent_front_row,
		bs.opponent_back_row,
		bs.opponent_graveyard,
	]
	for zone: Variant in zones:
		if zone == null:
			continue
		for inst: Variant in zone:
			var card: TCGCardInstance = inst as TCGCardInstance
			if card != null and card.definition != null:
				cards.append(card.definition)
	return cards

func _on_turn_started(turn_num: int, is_player: bool) -> void:
	# Syslog format: no "new turn" banner — every subsequent line instead carries the
	# `[<turn>:<phase>]` prefix. A turn opens in the DRAW phase; _on_phase_changed refines it.
	_combat_log.set_turn_context(turn_num, "D")
	# Clear any combat leftovers at the turn boundary so the yellow "attackable" highlights and
	# persistent direct-attack arrows fade regardless of how the prior combat ended (notably the
	# timeout / undefended auto-attack path, which never routed through a selection-clearing handler).
	_game_board.clear_all_highlights()
	_clear_attack_arrows()
	if not is_player:
		interaction_state = InteractionState.WAITING
		_bottom_bar.set_end_phase_visible(false)
	_refresh_all()

func _on_phase_changed(phase: Constants.TurnPhase) -> void:
	_combat_log.set_turn_context(match_manager.current_turn, _phase_letter(phase))
	_bottom_bar.update_phase(match_manager.current_turn, phase)
	if not match_manager.is_player_turn:
		_bottom_bar.set_end_phase_visible(false)
	if phase == Constants.TurnPhase.COMBAT and _hand_expanded:
		_toggle_hand()  # Auto-close hand when combat starts

func _on_play_phase_started(spawn_points: int) -> void:
	interaction_state = InteractionState.PLAY_IDLE
	_combat_log.add_event("Spawn points: %d" % spawn_points, "normal", "phase")
	_refresh_hand()
	_bottom_bar.update_phase(match_manager.current_turn, Constants.TurnPhase.PLAY)
	_refresh_all()
	if not _hand_expanded:
		_toggle_hand()  # Auto-open hand so player can see their cards

func _on_creature_spawned(card: TCGCardInstance, row: Constants.BoardRow, slot: int) -> void:
	var side: String = "You" if card.owner_is_player else "Opponent"
	var row_name: String = "front" if row == Constants.BoardRow.FRONT else "back"
	_combat_log.add_event("%s spawned %s in %s row slot %d" % [
		side, _cname(card), row_name, slot + 1], "combat", "spawn")
	if not card.owner_is_player:
		_game_board.flash_opponent_card(card)
	_refresh_all()

func _on_gear_equipped(creature: TCGCardInstance, gear: TCGCardInstance) -> void:
	_combat_log.add_event("%s equipped %s" % [_cname(creature), _cname(gear)], "combat", "equip")
	if not gear.owner_is_player:
		_game_board.flash_opponent_card(gear)
	_refresh_all()

func _on_special_played(card: TCGCardInstance, result: Dictionary) -> void:
	_combat_log.add_event("Special played: %s" % _cname(card), "specials", "special")
	if not card.owner_is_player:
		_game_board.flash_opponent_card(card)
	if result.get("special_effect", "") == "steal":
		_log_steal_result(card, result)
	_refresh_all()

## Logs the outcome of a Steal special — which gear was taken from which creature — and
## floats a "STEAL" indicator over the victim for each piece taken. Mirrors the DODGE/RESIST
## floating text. When the target carried no gear, a single "nothing to steal" line is logged.
func _log_steal_result(card: TCGCardInstance, result: Dictionary) -> void:
	var target: TCGCardInstance = result.get("steal_target")
	var stolen: Array = result.get("stolen_gear_names", [])
	var thief: String = "You" if card.owner_is_player else "Opponent"
	var target_name: String = _cname(target) if target != null else "the target"
	if stolen.is_empty():
		_combat_log.add_event("STEAL: %s had no gear for %s to take" % [
			target_name, thief], "specials", "steal")
		return
	for gear_name: String in stolen:
		_combat_log.add_event("STEAL: %s stole %s from %s" % [
			thief, gear_name, target_name], "specials", "steal")
	if target != null:
		_spawn_steal_text(_game_board.get_card_global_center(target))

func _on_conjure_resolved(attacker: TCGCardInstance, result: Dictionary) -> void:
	var hits: Array = result.get("targets_hit", [])
	if hits.is_empty():
		_combat_log.add_event("%s finds no creature to conjure from the graveyard" % _cname(attacker), "combat", "conjure")
	else:
		var raised: TCGCardInstance = hits[0].get("creature")
		var raised_name: String = _cname(raised) if raised != null else "a creature"
		_combat_log.add_event("CONJURE: %s raises %s from the graveyard (undead)!" % [_cname(attacker), raised_name], "keywords", "conjure")
	_refresh_all()

func _on_recycle_resolved(attacker: TCGCardInstance, result: Dictionary) -> void:
	var hits: Array = result.get("targets_hit", [])
	if hits.is_empty():
		_combat_log.add_event("%s finds no card to recycle from the graveyard" % _cname(attacker), "combat", "recycle")
	else:
		var card: TCGCardInstance = hits[0].get("creature")
		var card_name: String = _cname(card) if card != null else "a card"
		_combat_log.add_event("RECYCLE: %s returns %s to hand!" % [_cname(attacker), card_name], "keywords", "recycle")
	_refresh_all()

func _on_combat_action_needed(creature: TCGCardInstance, _valid_targets: Array[TCGCardInstance]) -> void:
	_combat_creature = creature
	interaction_state = InteractionState.COMBAT_IDLE

	# Auto-close hand so the board is fully visible
	if _hand_expanded:
		_toggle_hand()

	# Highlight all selectable player creatures — yellow for plain attackers, light-blue for those
	# with a non-damage combat action (heal / conjure / recycle).
	_game_board.clear_all_highlights()
	var attackers: Array[TCGCardInstance] = _get_player_attackers()
	_paint_attacker_highlights(attackers)

	_bottom_bar.update_phase(match_manager.current_turn, Constants.TurnPhase.COMBAT)
	_combat_log.add_event("Combat — select %s to attack (SPD:%d)" % [
		_cname(creature), creature.combat_turns_remaining], "combat", "select")

func _on_direct_attacks_pending(_attackers: Array[TCGCardInstance]) -> void:
	# Match manager says the current attacker has no creature targets.
	# Check all remaining attackers — only enter arrow preview if none have creature targets.
	if _hand_expanded:
		_toggle_hand()
	_check_arrow_preview_transition()

func _on_all_attacks_resolved() -> void:
	# All player attacks are done. The battle controller decides to advance to end phase.
	match_manager.request_advance_to_end_phase()

func _on_attack_resolved(attacker: TCGCardInstance, target: TCGCardInstance, result: Dictionary) -> void:
	# Handle dodge
	if result.get("dodged", false):
		_combat_log.add_event("DODGE: %s evaded %s's attack!" % [_cname(target), _cname(attacker)], "keywords", "dodge")
		_log_keyword_events(result)
		if target != null:
			_spawn_dodge_text(_game_board.get_card_global_center(target))
		_refresh_all()
		return
	# Handle immunity (UNDEAD/FIRE_IMMUNE) and ROTBORN poison transmutation (heals instead).
	if result.get("immune", false):
		_log_keyword_events(result)
		var immune_heal: int = result.get("healed", 0)
		if immune_heal > 0 and target != null and _floating_combat_text != null:
			_floating_combat_text.spawn_text(
				_game_board.get_card_global_center(target),
				"+%d" % immune_heal,
				Color("#44FF44"),
				1.0
			)
		_refresh_all()
		return

	# CLEANSE result: attacker stripped negative tokens from a target (no damage/heal)
	var cleansed: int = result.get("cleansed", -1)
	if cleansed >= 0:
		var cleanse_name: String = _cname(target) if target != null else "unknown"
		_combat_log.add_event("CLEANSE: %s removes %d negative token(s) from %s" % [_cname(attacker), cleansed, cleanse_name], "keywords", "cleanse")
		_log_keyword_events(result)
		if _attack_arrows_overlay != null and target != null:
			var c_attacker_pos: Vector2 = _game_board.get_card_global_center(attacker)
			var c_target_pos: Vector2 = _game_board.get_card_global_center(target)
			_attack_arrows_overlay.add_flash_arrow(c_attacker_pos, c_target_pos, maxi(cleansed, 1), Constants.ElementType.HEAL)
		_refresh_all()
		return

	# HEAL result: attacker healed a target — show heal message, green tracer, and green text
	var healed: int = result.get("healed", 0)
	if healed > 0:
		var heal_name: String = _cname(target) if target != null else "unknown"
		_combat_log.add_event("HEAL: %s heals %s for %d HP" % [_cname(attacker), heal_name, healed], "keywords", "heal")
		_log_keyword_events(result)
		if _attack_arrows_overlay != null and target != null:
			var attacker_pos: Vector2 = _game_board.get_card_global_center(attacker)
			var target_pos: Vector2 = _game_board.get_card_global_center(target)
			_attack_arrows_overlay.add_flash_arrow(attacker_pos, target_pos, healed, Constants.ElementType.HEAL)
		if _floating_combat_text != null and target != null:
			_floating_combat_text.spawn_text(
				_game_board.get_card_global_center(target),
				"+%d" % healed,
				Color("#44FF44"),
				1.0
			)
		_refresh_all()
		return

	var hp_lost: int = result.get("hp_lost", 0)
	var shield_abs: int = result.get("shield_absorbed", 0)
	var total_dmg: int = hp_lost + shield_abs
	var target_name: String = _cname(target) if target != null else "opponent"
	var atk_element: Constants.ElementType = result.get("element", attacker.get_active_element())
	var msg: String = "%s attacks %s for %d %s damage" % [_cname(attacker), target_name, total_dmg, _celem(atk_element)]
	if shield_abs > 0:
		if hp_lost > 0:
			msg += " (%d blocked by shield, %d to HP)" % [shield_abs, hp_lost]
		else:
			msg += " (fully blocked by shield)"
	if result.get("killed", false):
		msg += " — KILLED!"
	_combat_log.add_event(msg, "combat", "attack")

	# Log keyword events from the pipeline
	_log_keyword_events(result)

	# Flash arrow from attacker to target
	if _attack_arrows_overlay != null:
		var attacker_pos: Vector2 = _game_board.get_card_global_center(attacker)
		if attacker_pos == Vector2.ZERO:
			attacker_pos = _game_board.get_identity_global_center(attacker.owner_is_player)
		var target_pos: Vector2
		if target != null:
			# If the target was killed by this hit its slot position was captured before death.
			# Use it directly (same pattern as momentum chains) so the arrow points at the
			# square the creature occupied rather than defaulting to Vector2.ZERO.
			var pdp: Dictionary = result.get("pre_death_pos", {})
			if not pdp.is_empty():
				var is_front: bool = pdp["row"] == Constants.BoardRow.FRONT
				target_pos = _game_board.get_slot_global_position(pdp["slot"], is_front, pdp["is_player"])
			else:
				target_pos = _game_board.get_card_global_center(target)
		else:
			target_pos = _game_board.get_identity_global_center(false)
		# The tracer number/width reflects the attack's full post-resist punch including
		# wasted overkill (matching the hover preview and the SPLASH tracer), so a small
		# number reads as resistance rather than the target merely being low on HP. MOMENTUM
		# is the exception: its overkill isn't wasted — it chains onward as its own hop
		# arrows (see _on_momentum_chain) — so the primary stays capped to what landed here.
		var flash_damage: int = total_dmg
		if not (attacker.has_keyword(&"MOMENTUM") and result.get("overkill", 0) > 0):
			flash_damage = result.get("total_damage", total_dmg)
		# Specials stamp their element into the result (their card instance reports PHYSICAL from
		# get_active_element()); creature attacks carry no "element" key and fall back correctly.
		var element: Constants.ElementType = result.get("element", attacker.get_active_element())
		_attack_arrows_overlay.add_flash_arrow(attacker_pos, target_pos, flash_damage, element)

	# Floating damage numbers
	if _floating_combat_text != null:
		var ft_target_pos: Vector2
		if target != null:
			var pdp: Dictionary = result.get("pre_death_pos", {})
			if not pdp.is_empty():
				var is_front: bool = pdp["row"] == Constants.BoardRow.FRONT
				ft_target_pos = _game_board.get_slot_global_position(pdp["slot"], is_front, pdp["is_player"])
			else:
				ft_target_pos = _game_board.get_card_global_center(target)
		else:
			ft_target_pos = _game_board.get_identity_global_center(false)

		var ft_element: Constants.ElementType = result.get("element", attacker.get_active_element())

		if target == null:
			# Direct player damage — large white number
			if total_dmg > 0:
				_floating_combat_text.spawn_text(
					ft_target_pos,
					str(total_dmg),
					Color.WHITE,
					1.5
				)
		else:
			# Creature damage — element colored, with optional shield absorbed
			if shield_abs > 0:
				_floating_combat_text.spawn_text(
					ft_target_pos + Vector2(0, -10),
					"(%d)" % shield_abs,
					Color("#4488FF"),
					0.75
				)
			if hp_lost > 0:
				_floating_combat_text.spawn_text(
					ft_target_pos,
					str(hp_lost),
					_get_floating_text_color(ft_element),
					1.0
				)

			# Resist text — whenever defensive resistances reduced the incoming damage,
			# float a separate "RESIST N" line in the attack's element color, above the
			# damage number so the two don't overlap.
			var resisted: int = result.get("resisted", 0)
			if resisted > 0:
				_floating_combat_text.spawn_text(
					ft_target_pos + Vector2(0, -34),
					"RESIST %d" % resisted,
					_get_floating_text_color(ft_element),
					0.7
				)

	_refresh_all()

## Logs keyword events from the attack result dictionary.
func _log_keyword_events(result: Dictionary) -> void:
	var events: Array = result.get("keyword_events", [])
	for event: Dictionary in events:
		_combat_log.add_event(event.get("text", ""), "keywords", "keyword")

func _on_momentum_chain(attacker: TCGCardInstance, _killed_target: TCGCardInstance, killed_pos: Dictionary, chain_results: Array[Dictionary]) -> void:
	await get_tree().create_timer(0.3).timeout
	# Resolve origin from the killed slot position — the card is already gone from the board
	# by the time this handler runs, so get_card_global_center would return zero.
	var chain_from: Vector2 = Vector2.ZERO
	if not killed_pos.is_empty():
		var is_front: bool = killed_pos["row"] == Constants.BoardRow.FRONT
		chain_from = _game_board.get_slot_global_position(killed_pos["slot"], is_front, killed_pos["is_player"])
	if chain_from == Vector2.ZERO:
		chain_from = _game_board.get_card_global_center(attacker)
	# Momentum inherits the element of the attack that triggered it.
	var attacker_element: Constants.ElementType = attacker.get_active_element()
	for cr: Dictionary in chain_results:
		var t: TCGCardInstance = cr.get("target")
		if t != null:
			_combat_log.add_event("Momentum: %s chains to %s!" % [
				_cname(attacker), _cname(t)], "combat", "momentum")
		# Light-gray DODGE text when a chain hop is evaded instead of taking damage.
		if cr.get("type", "") == "dodged" and t != null:
			_spawn_dodge_text(_game_board.get_card_global_center(t))
		# Flash arrow for each chain hop using the attacker's element
		if _attack_arrows_overlay != null:
			var hop_target_pos: Vector2
			if t != null:
				hop_target_pos = _game_board.get_card_global_center(t)
			else:
				hop_target_pos = _game_board.get_identity_global_center(false)
			var hop_damage: int = cr.get("damage", 0)
			_attack_arrows_overlay.add_flash_arrow(chain_from, hop_target_pos, hop_damage, attacker_element)
			# Each hop originates from the previous target
			if t != null:
				chain_from = hop_target_pos

			# Floating momentum numbers colored by the attacker's element
			if _floating_combat_text != null and hop_damage > 0:
				_floating_combat_text.spawn_text(
					hop_target_pos,
					str(hop_damage),
					_get_floating_text_color(attacker_element),
					1.0
				)
	_refresh_all()

func _on_splash_resolved(attacker: TCGCardInstance, primary_target: TCGCardInstance, splash_target: TCGCardInstance, result: Dictionary) -> void:
	# Capture positions NOW before await — primary_target and splash_target may be removed
	# from the board while we wait, causing get_card_global_center to return Vector2.ZERO.
	var from_pos: Vector2 = _game_board.get_card_global_center(primary_target)
	var to_pos: Vector2 = _game_board.get_card_global_center(splash_target)
	await get_tree().create_timer(0.3).timeout
	if result.get("dodged", false):
		_combat_log.add_event("SPLASH DODGE: %s evaded splash from %s!" % [_cname(splash_target), _cname(attacker)], "keywords", "dodge")
		_log_keyword_events(result)
		_spawn_dodge_text(to_pos)
		_refresh_all()
		return

	var shield_abs: int = result.get("shield_absorbed", 0)
	# Use the TRUE splash damage — the full intended value including any overkill
	# remainder — not just what the target had room to absorb. Otherwise a splash
	# onto a nearly-dead creature logged/drew a smaller number (e.g. 1 instead of
	# the real 5), and the tracer width shrank with the leftover damage.
	var total_dmg: int = result.get("total_damage", result.get("hp_lost", 0) + shield_abs)
	# HP-directed portion of the true damage (includes overkill beyond the shield).
	var hp_number: int = maxi(0, total_dmg - shield_abs)
	# Specials stamp their element into the splash result; creature splashes fall back to the
	# attacker's element. Computed here so both the log chip and the flash arrow share it.
	var splash_element: Constants.ElementType = result.get("element", attacker.get_active_element())
	_combat_log.add_event("SPLASH: %s takes %d %s splash damage from %s!" % [
		_cname(splash_target), total_dmg, _celem(splash_element), _cname(attacker)], "combat", "splash")

	# Flash arrow from primary target to splash target (width = true damage value).
	if _attack_arrows_overlay != null and primary_target != null and splash_target != null:
		_attack_arrows_overlay.add_flash_arrow(from_pos, to_pos, total_dmg, splash_element)

	# Floating damage numbers on splash target
	if _floating_combat_text != null and splash_target != null:
		if shield_abs > 0:
			_floating_combat_text.spawn_text(
				to_pos + Vector2(0, -10),
				"(%d)" % shield_abs,
				Color("#4488FF"),
				0.75
			)
		if hp_number > 0:
			_floating_combat_text.spawn_text(
				to_pos,
				str(hp_number),
				_get_floating_text_color(splash_element),
				1.0
			)
	_refresh_all()

func _on_splash_heal_resolved(attacker: TCGCardInstance, primary_target: TCGCardInstance, splash_target: TCGCardInstance, healed: int) -> void:
	# Capture positions NOW before await — targets may be removed from the board while we wait.
	var from_pos: Vector2 = _game_board.get_card_global_center(primary_target)
	var to_pos: Vector2 = _game_board.get_card_global_center(splash_target)
	await get_tree().create_timer(0.3).timeout
	if healed <= 0:
		_refresh_all()
		return

	_combat_log.add_event("SPLASH HEAL: %s heals %s for %d HP (splash)" % [_cname(attacker), _cname(splash_target), healed], "keywords", "heal")

	# Flash arrow from primary target to splash target (width = heal value)
	if _attack_arrows_overlay != null and primary_target != null and splash_target != null:
		_attack_arrows_overlay.add_flash_arrow(from_pos, to_pos, healed, Constants.ElementType.HEAL)

	# Floating heal number on splash target
	if _floating_combat_text != null and splash_target != null:
		_floating_combat_text.spawn_text(
			to_pos,
			"+%d" % healed,
			Color("#44FF44"),
			1.0
		)
	_refresh_all()

func _on_creature_killed(card: TCGCardInstance) -> void:
	_combat_log.add_event("%s destroyed!" % _cname(card), "combat", "death")
	_refresh_all()

func _on_creature_stunned(card: TCGCardInstance) -> void:
	_combat_log.add_event("%s stunned!" % _cname(card), "combat", "stun")
	_refresh_all()

func _on_creature_frozen(card: TCGCardInstance) -> void:
	_combat_log.add_event("%s frozen by %s!" % [_cname(card), _celem(Constants.ElementType.FROST)], "elements", "freeze")
	_refresh_all()

func _on_element_applied(target: TCGCardInstance, element: Constants.ElementType, new_count: int) -> void:
	_combat_log.add_event("%s: %s stacks now %d" % [_cname(target), _celem(element), new_count], "elements", "element")
	_refresh_all()

func _on_burn_tick(creature: TCGCardInstance, _stacks: int, result: Dictionary) -> void:
	var damage_dealt: int = result.get("hp_lost", 0)
	_combat_log.add_event("%s burns for %d %s damage" % [_cname(creature), damage_dealt, _celem(Constants.ElementType.FIRE)], "elements", "burn")
	if _floating_combat_text != null and damage_dealt > 0:
		var pos: Vector2 = _game_board.get_card_global_center(creature)
		_floating_combat_text.spawn_text(pos, str(damage_dealt), Color("#FF4400"), 0.9)
	_refresh_all()

func _on_poison_tick(creature: TCGCardInstance, _stacks: int, result: Dictionary) -> void:
	# ROTBORN transmutes the poison tick into healing — show a green heal number instead.
	var healed: int = result.get("healed", 0)
	if healed > 0:
		_combat_log.add_event("%s absorbs %s and heals %d HP" % [_cname(creature), _celem(Constants.ElementType.POISON), healed], "elements", "poison")
		if _floating_combat_text != null:
			var heal_pos: Vector2 = _game_board.get_card_global_center(creature)
			_floating_combat_text.spawn_text(heal_pos, "+%d" % healed, Color("#44FF44"), 0.9)
		_refresh_all()
		return
	var damage_dealt: int = result.get("hp_lost", 0)
	_combat_log.add_event("%s takes %d %s true damage" % [_cname(creature), damage_dealt, _celem(Constants.ElementType.POISON)], "elements", "poison")
	if _floating_combat_text != null and damage_dealt > 0:
		var pos: Vector2 = _game_board.get_card_global_center(creature)
		_floating_combat_text.spawn_text(pos, str(damage_dealt), Color("#000000"), 0.9)
	_refresh_all()

func _on_sanguine_drain(creature: TCGCardInstance, drained: int) -> void:
	_combat_log.add_event("%s %s-drained %d max HP" % [_cname(creature), _celem(Constants.ElementType.SANGUINE), drained], "elements", "drain")
	if _floating_combat_text != null and drained > 0:
		var pos: Vector2 = _game_board.get_card_global_center(creature)
		_floating_combat_text.spawn_text(pos, str(drained), Color("#CC0022"), 0.9)

func _on_shield_reset(_card: TCGCardInstance, _shield_value: int) -> void:
	pass  # Bulk refresh handles this

func _on_deckout(is_player: bool, damage: int) -> void:
	var who: String = "You" if is_player else "Opponent"
	_combat_log.add_event("%s take %d deckout damage!" % [who, damage], "error", "deckout")
	if _floating_combat_text != null:
		var pos: Vector2 = _game_board.get_identity_global_center(is_player)
		_floating_combat_text.spawn_text(pos, str(damage), Color.WHITE, 1.5)
	_refresh_all()

func _on_direct_damage_dealt(attacker: TCGCardInstance, target_is_player: bool, damage: int, element: Constants.ElementType) -> void:
	# Flash arrow from attacker to target player
	if _attack_arrows_overlay != null:
		var attacker_pos: Vector2 = _game_board.get_card_global_center(attacker)
		var target_pos: Vector2 = _game_board.get_identity_global_center(target_is_player)
		if attacker_pos != Vector2.ZERO:
			_attack_arrows_overlay.add_flash_arrow(attacker_pos, target_pos, damage, element)

	# Floating damage number at target player
	if _floating_combat_text != null and damage > 0:
		var pos: Vector2 = _game_board.get_identity_global_center(target_is_player)
		_floating_combat_text.spawn_text(pos, str(damage), Color.WHITE, 1.5)

	var who: String = "Opponent" if target_is_player else "You"
	_combat_log.add_event("%s hit %s for %d %s direct damage" % [
		_cname(attacker), who, damage, _celem(element)], "combat", "attack")
	_refresh_all()

func _on_creature_state_changed(card: TCGCardInstance, new_state: Constants.CreatureState) -> void:
	var state_names: Array[String] = ["Sleeping", "Awakening", "Active"]
	var state_label: String = state_names[new_state] if new_state < state_names.size() else "?"
	_combat_log.add_event("%s is now %s" % [_cname(card), state_label], "normal", "state")

# ---------------------------------------------------------------------------
# Floating text helpers
# ---------------------------------------------------------------------------

## Light-gray color used for the "DODGE" floating text. The FloatingCombatText
## overlay automatically gives light colors a black outline.
const DODGE_TEXT_COLOR: Color = Color("#CCCCCC")

## Floats a light-gray "DODGE" indicator at a creature's position whenever it
## evades an attack instead of taking damage.
func _spawn_dodge_text(global_pos: Vector2) -> void:
	if _floating_combat_text != null and global_pos != Vector2.ZERO:
		_floating_combat_text.spawn_text(global_pos, "DODGE", DODGE_TEXT_COLOR, 1.0)

## Pure-black color for the "STEAL" floating text. The FloatingCombatText overlay gives
## dark colors a white outline automatically, yielding black text with a white border.
const STEAL_TEXT_COLOR: Color = Color("#000000")

## Floats a black "STEAL" indicator (white outline) over a creature whenever the Steal
## special strips gear from it. Mirrors the DODGE/RESIST floating text.
func _spawn_steal_text(global_pos: Vector2) -> void:
	if _floating_combat_text != null and global_pos != Vector2.ZERO:
		_floating_combat_text.spawn_text(global_pos, "STEAL", STEAL_TEXT_COLOR, 1.0)

func _get_floating_text_color(element: Constants.ElementType) -> Color:
	match element:
		Constants.ElementType.PHYSICAL:
			return Color("#947A66")
		Constants.ElementType.FIRE:
			return Color("#FF4400")
		Constants.ElementType.STORM:
			return Color("#FFDD00")
		Constants.ElementType.FROST:
			return Color("#44DDFF")
		Constants.ElementType.POISON:
			return Color("#000000")
		Constants.ElementType.MAGIC:
			return Color("#8822CC")
		Constants.ElementType.SANGUINE:
			return Color("#CC0022")
		Constants.ElementType.HEAL:
			return Color("#44FF44")
		Constants.ElementType.HEX:
			return Color("#AA44FF")
		Constants.ElementType.SHRED:
			return Color("#BB6600")
		_:
			return Color.WHITE

## Colour for a buff-preview "+N" token, by the stat being buffed (matching the board stat bar:
## HP green, DMG red, SHD blue, SPD purple). Anything else — dodge chance, resistances, etc. — is
## white. Mirrors the stat names passed to TCGCardInstance.apply_buff().
func _buff_stat_color(stat: String) -> Color:
	match stat:
		"attack":
			return Constants.STAT_COLORS.dmg
		"defense", "shield":
			return Constants.STAT_COLORS.shd
		"hp":
			return Constants.STAT_COLORS.hp
		"speed":
			return Constants.STAT_COLORS.spd
		_:
			return Color.WHITE

## Builds the stat-coloured "+N" tokens for a buff hover preview. `buffs` is the SPECIAL_PREVIEW /
## gear stat list (each { stat, amount, is_percent? }); a special/gear that buffs several stats at
## once yields several tokens, drawn side by side by FloatingCombatText. Non-positive amounts are
## skipped. Returns [] when nothing previewable remains (caller then shows no number).
func _buff_preview_segments(buffs: Array) -> Array[Dictionary]:
	var segments: Array[Dictionary] = []
	for b: Dictionary in buffs:
		var amount: int = int(b["amount"])
		if amount <= 0:
			continue
		var token: String = ("+%d%%" % amount) if b.get("is_percent", false) else ("+%d" % amount)
		segments.append({"text": token, "color": _buff_stat_color(String(b["stat"]))})
	return segments

# ---------------------------------------------------------------------------
# PLAY phase player interactions
# ---------------------------------------------------------------------------

func _on_hand_card_clicked(hand_index: int) -> void:
	if is_viewer:
		_viewer_on_hand_card_clicked(hand_index)
		return
	if interaction_state == InteractionState.WAITING:
		return  # Not player's turn

	# During COMBAT, hand card clicks cancel any current selection
	if interaction_state in [InteractionState.COMBAT_IDLE, InteractionState.COMBAT_ATTACKER_SELECTED,
			InteractionState.COMBAT_ARROW_PREVIEW]:
		_cancel_current_selection()
		return

	if match_manager == null or not match_manager.is_player_turn:
		return
	if match_manager.current_phase != Constants.TurnPhase.PLAY:
		return

	var hand: Array[TCGCardInstance] = match_manager.board_state.get_hand(true)
	if hand_index < 0 or hand_index >= hand.size():
		return

	# Clicking the same card again → cancel (deselect)
	if hand_index == selected_hand_index:
		_cancel_current_selection()
		return

	# Clicking a different card → cancel current selection, select new card
	_cancel_current_selection()
	_select_hand_card(hand_index)

func _select_hand_card(hand_index: int) -> void:
	var hand: Array[TCGCardInstance] = match_manager.board_state.get_hand(true)
	if hand_index < 0 or hand_index >= hand.size():
		return

	var card: TCGCardInstance = hand[hand_index]
	selected_hand_index = hand_index
	_selected_card = card
	_hand_area.select_card(hand_index)

	match card.definition.card_class:
		Constants.CardClass.ICON:
			var cost: int = card.get_spawn_cost()
			if cost > match_manager.active_spawn_points:
				_combat_log.add_event("Not enough spawn points (need %d, have %d)" % [
					cost, match_manager.active_spawn_points], "warning", "warn")
				_cancel_current_selection()
				return
			_highlight_empty_slots(Constants.BoardRow.BACK, true)
			interaction_state = InteractionState.PLAY_CHOOSING_SLOT

		Constants.CardClass.MINION:
			var cost: int = card.get_spawn_cost()
			if cost > match_manager.active_spawn_points:
				_combat_log.add_event("Not enough spawn points (need %d, have %d)" % [
					cost, match_manager.active_spawn_points], "warning", "warn")
				_cancel_current_selection()
				return
			_highlight_empty_slots(Constants.BoardRow.FRONT, true)
			interaction_state = InteractionState.PLAY_CHOOSING_SLOT

		Constants.CardClass.GEAR:
			_highlight_equip_targets(card)
			interaction_state = InteractionState.PLAY_CHOOSING_TARGET

		Constants.CardClass.SPECIAL:
			if match_manager.active_specials_played >= 1:
				_combat_log.add_event("Already played a Special this turn", "warning", "warn")
				_cancel_current_selection()
				return
			# Unified flow: EVERY special goes through a targeting phase (matching the multiplayer
			# client) so the player picks a target and sees the translucent damage tracers before
			# committing — single-player and host included.
			_special_target_type = SpecialResolver.get_target_type(card.definition)
			_highlight_special_targets_by_type(card, _special_target_type)
			interaction_state = InteractionState.PLAY_CHOOSING_TARGET

		_:
			interaction_state = InteractionState.PLAY_CARD_SELECTED

func _on_board_slot_clicked(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	# Sandbox: Ctrl+Click a slot to spawn into an empty one or edit the creature occupying it.
	if sandbox_mode and Input.is_key_pressed(KEY_CTRL):
		_open_debug_menu_for_slot(slot_index, is_front_row, is_player)
		return
	if is_viewer:
		_viewer_on_board_slot_clicked(slot_index, is_front_row, is_player)
		return
	match interaction_state:
		InteractionState.PLAY_IDLE:
			pass  # Nothing selected, clicking board does nothing in play phase
		InteractionState.PLAY_CHOOSING_SLOT:
			_handle_spawn_slot_click(slot_index, is_front_row, is_player)
		InteractionState.PLAY_CHOOSING_TARGET:
			_handle_play_target_click(slot_index, is_front_row, is_player)
		InteractionState.COMBAT_IDLE:
			_handle_combat_idle_click(slot_index, is_front_row, is_player)
		InteractionState.COMBAT_ATTACKER_SELECTED:
			_handle_combat_attacker_click(slot_index, is_front_row, is_player)
		InteractionState.COMBAT_LAUNCHER_SACRIFICE:
			_handle_launcher_sacrifice_click(slot_index, is_front_row, is_player)
		InteractionState.COMBAT_ARROW_PREVIEW:
			_handle_attack_selection_click(slot_index, is_front_row, is_player)

func _handle_spawn_slot_click(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	if not is_player:
		_cancel_current_selection()
		return
	if _selected_card == null:
		_cancel_current_selection()
		return

	var expected_front: bool = (_selected_card.definition.card_class == Constants.CardClass.MINION)
	if is_front_row != expected_front:
		_cancel_current_selection()
		return

	var row: Constants.BoardRow = Constants.BoardRow.FRONT if is_front_row else Constants.BoardRow.BACK
	var success: bool = match_manager.request_spawn(selected_hand_index, row, slot_index)
	if success:
		_cancel_current_selection()
		_refresh_after_action()
	else:
		_combat_log.add_event("Cannot spawn there", "warning", "warn")
		_cancel_current_selection()

func _handle_play_target_click(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	if _selected_card == null:
		_cancel_current_selection()
		return

	if _selected_card.definition.card_class == Constants.CardClass.SPECIAL:
		var tt: Constants.SpecialTarget = _special_target_type
		var special_row: Array = match_manager.board_state.get_front_row(is_player) if is_front_row else match_manager.board_state.get_back_row(is_player)
		if slot_index < 0 or slot_index >= special_row.size():
			return
		var clicked: TCGCardInstance = special_row[slot_index] as TCGCardInstance
		if clicked == null:
			return  # Empty slot — don't cancel, let the player try another target
		# The clicked creature must sit on a side this special accepts.
		var side_ok: bool = (is_player and SpecialResolver.highlights_ally_creatures(tt)) \
			or (not is_player and SpecialResolver.highlights_enemy_creatures(tt))
		if not side_ok:
			return  # Wrong side clicked — let the player try again
		# UNTARGETABLE (e.g. Burrow): a single-target special can't be aimed here — let the
		# player pick another square. AoE specials ignore the specific creature, so allow them.
		if not SpecialResolver.is_aoe(tt) and clicked.is_untargetable():
			return
		# AoE specials hit a whole side — the specific creature is irrelevant, so resolve with no
		# explicit target (the resolver iterates the side). Single / splash pass the clicked creature.
		var special_target: TCGCardInstance = null if SpecialResolver.is_aoe(tt) else clicked
		var success: bool = match_manager.request_play_special(selected_hand_index, special_target)
		if success:
			_cancel_current_selection()
			_refresh_after_action()
		else:
			_combat_log.add_event("Cannot play that special", "warning", "warn")
			_cancel_current_selection()
		return

	# Health Poison (POISON-element potion) is the only gear that may be equipped onto an
	# ENEMY creature. All other gear can only target the player's own creatures.
	if _selected_card.definition.card_class == Constants.CardClass.GEAR and not is_player:
		var enemy_gear_ability: CardAbility = _selected_card.definition.get_gear_ability()
		var is_poison_potion: bool = (_selected_card.definition.subclass.to_lower() == "potion"
			and enemy_gear_ability != null
			and enemy_gear_ability.element == Constants.ElementType.POISON)
		if is_poison_potion:
			var enemy_row: Array = match_manager.board_state.get_front_row(false) if is_front_row else match_manager.board_state.get_back_row(false)
			if slot_index >= 0 and slot_index < enemy_row.size():
				var enemy_target: TCGCardInstance = enemy_row[slot_index] as TCGCardInstance
				if enemy_target != null and enemy_target.is_untargetable():
					return  # UNTARGETABLE (e.g. Burrow) — let the player pick another square
				if enemy_target != null:
					var ok: bool = match_manager.request_equip_gear(selected_hand_index, enemy_target)
					if ok:
						_cancel_current_selection()
						_refresh_after_action()
					else:
						_combat_log.add_event("Cannot equip there", "warning", "warn")
						_cancel_current_selection()
					return

	if not is_player:
		_cancel_current_selection()
		return

	var row: Array = match_manager.board_state.get_front_row(true) if is_front_row else match_manager.board_state.get_back_row(true)
	if slot_index < 0 or slot_index >= row.size():
		_cancel_current_selection()
		return
	var creature: TCGCardInstance = row[slot_index] as TCGCardInstance
	if creature == null:
		_cancel_current_selection()
		return
	# UNTARGETABLE (e.g. Burrow): can't equip gear onto it — let the player pick another square.
	if creature.is_untargetable():
		return

	if _selected_card.definition.card_class == Constants.CardClass.GEAR:
		var success: bool = match_manager.request_equip_gear(selected_hand_index, creature)
		if success:
			_cancel_current_selection()
			_refresh_after_action()
		else:
			_combat_log.add_event("Cannot equip there", "warning", "warn")
			_cancel_current_selection()

func _highlight_empty_slots(row: Constants.BoardRow, p_is_player: bool) -> void:
	var slots: Array
	if row == Constants.BoardRow.FRONT:
		slots = match_manager.board_state.get_front_row(p_is_player)
	else:
		slots = match_manager.board_state.get_back_row(p_is_player)

	var visual_slots: Array[CardSlot]
	if row == Constants.BoardRow.FRONT:
		visual_slots = _game_board._player_front_slots if p_is_player else _game_board._opp_front_slots
	else:
		visual_slots = _game_board._player_back_slots if p_is_player else _game_board._opp_back_slots

	for i: int in range(slots.size()):
		if i < visual_slots.size() and slots[i] == null:
			visual_slots[i].set_highlight("spawn_valid")

func _highlight_equip_targets(gear_card: TCGCardInstance) -> void:
	# Offensive POISON-element potions can target any creature (friendly or enemy)
	var poison_gear_ability: CardAbility = gear_card.definition.get_gear_ability()
	var is_poison_potion: bool = (gear_card.definition.subclass.to_lower() == "potion"
		and poison_gear_ability != null
		and poison_gear_ability.element == Constants.ElementType.POISON)

	var creatures: Array[TCGCardInstance] = match_manager.board_state.get_all_creatures(true)
	if is_poison_potion:
		creatures.append_array(match_manager.board_state.get_all_creatures(false))

	var valid: Array[TCGCardInstance] = []
	for c: TCGCardInstance in creatures:
		if c.gear_equipped_this_turn:
			continue
		if c.is_untargetable():
			continue  # UNTARGETABLE (e.g. Burrow) — can't equip gear onto it
		valid.append(c)
	_game_board.highlight_valid_targets(valid, "gear_valid")

func _highlight_special_targets_by_type(_card: TCGCardInstance, target_type: Constants.SpecialTarget) -> void:
	# Enemy-targeting specials paint the foes red; ally / heal / buff specials paint friendlies
	# green; SINGLE_ANY lights both. Face specials (SELF_PLAYER / ENEMY_PLAYER) light the matching
	# identity square instead, since they have no board creature to pick.
	# UNTARGETABLE creatures (e.g. Burrow) can't be picked by single-target / splash specials, so
	# drop them from the highlight set for those. Whole-side AoE specials hit every creature on the
	# side (they aren't aimed at a specific card), so they keep highlighting everyone — matching how
	# the resolver iterates the side.
	var aoe: bool = SpecialResolver.is_aoe(target_type)
	if SpecialResolver.highlights_enemy_creatures(target_type):
		var foes: Array[TCGCardInstance] = match_manager.board_state.get_all_creatures(false)
		_game_board.highlight_valid_targets(foes if aoe else _targetable(foes), "valid_target")
	if SpecialResolver.highlights_ally_creatures(target_type):
		var allies: Array[TCGCardInstance] = match_manager.board_state.get_all_creatures(true)
		_game_board.highlight_valid_targets(allies if aoe else _targetable(allies), "heal_living")
	if SpecialResolver.targets_self_face(target_type):
		_game_board.highlight_identity(true, "valid_target")
	if SpecialResolver.targets_enemy_face(target_type):
		_game_board.highlight_identity(false, "valid_target")

## Filters a creature list down to those that may currently be targeted by single-target
## specials, dropping UNTARGETABLE creatures (e.g. Burrow).
func _targetable(creatures: Array[TCGCardInstance]) -> Array[TCGCardInstance]:
	var out: Array[TCGCardInstance] = []
	for c: TCGCardInstance in creatures:
		if not c.is_untargetable():
			out.append(c)
	return out

# ---------------------------------------------------------------------------
# COMBAT phase player interactions
# ---------------------------------------------------------------------------

func _handle_combat_idle_click(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	if not is_player:
		return
	var creature: TCGCardInstance = _get_creature_at(slot_index, is_front_row, is_player)
	if creature == null or not creature.can_attack():
		return

	# LAUNCHER: if this creature has LAUNCHER and there are valid launch candidates,
	# enter simultaneous-highlight mode: enemies (normal attack), red friendlies
	# (sacrifice), green friendlies (LAUNCHABLE). No pop-up dialog.
	if creature.has_keyword(&"LAUNCHER"):
		var friendly: Array[TCGCardInstance] = match_manager.board_state.get_all_creatures(true)
		var can_launch: bool = false
		for ally: TCGCardInstance in friendly:
			if ally == creature or not ally.is_alive():
				continue
			if ally.has_keyword(&"LAUNCHABLE") or ally.can_be_targeted():
				can_launch = true
				break
		if can_launch:
			_launch_attacker = creature
			_on_launcher_choice_launch()
			return

	_select_attacker(creature)

func _handle_combat_attacker_click(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	var creature: TCGCardInstance = _get_creature_at(slot_index, is_front_row, is_player)

	# Clicking the selected attacker → deselect it (no attack consumed)
	if creature == selected_attacker:
		_cancel_current_selection()
		return

	# HEAL element: friendly creature is a valid target — check BEFORE the "switch attacker"
	# branch so that clicking an ally who can_attack() heals them rather than selecting them.
	if is_player and creature != null and creature.is_alive():
		if selected_attacker.get_active_element() == Constants.ElementType.HEAL:
			_execute_player_attack(creature)
			return

	# Clicking a different friendly attackable creature → switch to it
	if is_player and creature != null and creature.can_attack():
		_cancel_current_selection()
		_select_attacker(creature)
		return

	# Clicking a valid enemy target → execute the attack
	if not is_player and creature != null:
		var valid_targets: Array[TCGCardInstance] = match_manager.board_state.get_valid_targets(selected_attacker, true)
		if creature in valid_targets:
			_execute_player_attack(creature)
			return

	# Clicking empty space or invalid target → cancel
	_cancel_current_selection()

func _select_attacker(attacker: TCGCardInstance) -> void:
	selected_attacker = attacker
	interaction_state = InteractionState.COMBAT_ATTACKER_SELECTED
	# Drop any stale hover tracer left over from a previously selected attacker.
	_clear_hover_damage_preview()

	# Selecting an attacker changes no board data — only UI selection state.
	# Just reset and reapply highlights (no full 18-slot rebuild on the click→target path).
	_game_board.clear_all_highlights()

	_highlight_attacker_and_targets(attacker)

	var valid_targets: Array[TCGCardInstance] = match_manager.board_state.get_valid_targets(attacker, true)
	if valid_targets.is_empty():
		_combat_log.add_event("No enemy creatures — attack will hit opponent directly", "combat", "target")
	_combat_log.add_event("Selected %s — right-click to toggle stance, left-click target to attack" % _cname(attacker), "combat", "select")

func _deselect_attacker() -> void:
	selected_attacker = null
	interaction_state = InteractionState.COMBAT_IDLE
	_clear_hover_damage_preview()
	# Restore selectable-attacker highlights (yellow plain / light-blue ability) on all remaining attackers
	_game_board.clear_all_highlights()
	_paint_attacker_highlights(_get_player_attackers())

func _get_player_attackers() -> Array[TCGCardInstance]:
	var result: Array[TCGCardInstance] = []
	if match_manager == null or match_manager.board_state == null:
		return result
	for creature: TCGCardInstance in match_manager.board_state.get_all_creatures(true):
		# can_act_in_combat() so a burrowed creature (can_attack() == false in DEFENSE stance) is still
		# painted yellow as selectable — the player right-clicks it to surface and re-engage.
		if creature.can_act_in_combat():
			result.append(creature)
	return result

## True if the creature can do something in combat beyond a plain damage attack — heal an ally,
## conjure/resurrect from a graveyard (GRAVE_ROB), or recycle a card (RECYCLE / REUSE). These are the
## actions that hold up the auto-attack-the-face transition when no enemy creatures remain, so the
## UI flags them light-blue ("has_ability") rather than the yellow "attackable" of a plain attacker.
## Capability-based (reads the creature's abilities/keywords), so the colour is stable regardless of
## whether a valid heal/conjure target currently exists.
func _creature_has_nondamage_ability(creature: TCGCardInstance) -> bool:
	if creature == null:
		return false
	return _creature_has_heal_ability(creature) \
		or creature.has_keyword(&"GRAVE_ROB") \
		or _attacker_has_recycle(creature)

## Highlight type for a selectable player attacker: light-blue "has_ability" when it has a non-damage
## combat action, otherwise yellow "attackable".
func _attacker_highlight_type(creature: TCGCardInstance) -> String:
	return "has_ability" if _creature_has_nondamage_ability(creature) else "attackable"

## Paints each selectable player attacker with the right colour (light-blue for ability creatures,
## yellow for plain attackers). Replaces the old single-colour highlight_valid_targets(..., "attackable").
func _paint_attacker_highlights(creatures: Array[TCGCardInstance]) -> void:
	for creature: TCGCardInstance in creatures:
		if creature == null:
			continue
		_game_board.highlight_valid_targets([creature], _attacker_highlight_type(creature))

func _get_creature_at(slot_index: int, is_front_row: bool, is_player: bool) -> TCGCardInstance:
	var row: Array
	if is_front_row:
		row = match_manager.board_state.get_front_row(is_player)
	else:
		row = match_manager.board_state.get_back_row(is_player)
	if slot_index < 0 or slot_index >= row.size():
		return null
	return row[slot_index] as TCGCardInstance

func _execute_player_attack(target: TCGCardInstance) -> void:
	# Clear the hover preview tracer — real flash arrows take over now.
	_clear_hover_damage_preview()
	var attacker := selected_attacker
	var attack_stance := attacker.stance

	if _launch_sacrifice != null:
		# Launch attack — sacrifice stored from COMBAT_LAUNCHER_SACRIFICE state
		var sacrifice := _launch_sacrifice
		var bonus: int = sacrifice.current_hp
		_launch_sacrifice = null
		_launch_attacker = null
		_combat_log.add_event("LAUNCHER: %s launches %s for +%d bonus damage!" % [
			_cname(attacker), _cname(sacrifice), bonus], "combat", "launcher")
		match_manager.request_launch_attack(attacker, attack_stance, sacrifice, target)
	else:
		match_manager.request_attack(attacker, attack_stance, target)

	_game_board.refresh_full_board()

	# Check if attacker can continue
	if attacker.is_alive() and attacker.can_attack():
		# Same attacker, more attacks available — re-select
		_game_board.clear_all_highlights()
		_select_attacker(attacker)
	else:
		# Attacker is done — re-evaluate. _check_arrow_preview_transition keeps COMBAT_IDLE while
		# enemy/heal/conjure actions remain, switches to arrow preview for face-only damage, or
		# skips when nothing is left. (Needed so a healer/conjurer acting with no enemies on the
		# field still hands off correctly to direct-attack mode afterward.)
		_deselect_attacker()
		_check_arrow_preview_transition()

func _on_board_slot_right_clicked(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	if is_viewer:
		_viewer_on_board_slot_right_clicked(slot_index, is_front_row, is_player)
		return
	if _is_processing_input:
		return
	_is_processing_input = true

	# Only handle right-clicks during combat states
	if interaction_state not in [InteractionState.COMBAT_IDLE,
			InteractionState.COMBAT_ATTACKER_SELECTED,
			InteractionState.COMBAT_ARROW_PREVIEW]:
		_is_processing_input = false
		return

	# During attack selection: toggle stance on this creature, refresh board and tracers
	if interaction_state == InteractionState.COMBAT_ARROW_PREVIEW:
		if not is_player:
			_is_processing_input = false
			return
		var preview_creature: TCGCardInstance = _get_creature_at(slot_index, is_front_row, is_player)
		if preview_creature == null or preview_creature not in _attack_toggles:
			_is_processing_input = false
			return
		_toggle_stance(preview_creature)
		_game_board.refresh_full_board()
		_game_board.clear_all_highlights()
		_refresh_attack_selection_highlights()
		_redraw_attack_arrows()
		_is_processing_input = false
		return

	# During normal combat: only player creatures
	if not is_player:
		_is_processing_input = false
		return
	var creature: TCGCardInstance = _get_creature_at(slot_index, is_front_row, is_player)
	# A burrowed creature returns false from can_attack() while it stays in DEFENSE stance
	# (BURROW blocks attacking). Right-clicking is how the player toggles stance, so if we
	# gated purely on can_attack() the burrowed creature could never be selected to switch
	# back to ATTACK — locking it underground forever. Allow selection when the only thing
	# stopping the attack is the stance-gated BURROW keyword; toggling to ATTACK releases it.
	if creature == null or (not creature.can_attack() and not creature.has_active_stance_keyword(&"BURROW")):
		_is_processing_input = false
		return

	# Hide preview to avoid hover conflicts during stance toggle
	if _card_preview != null:
		_card_preview.hide_preview()

	if creature == selected_attacker:
		# Same creature already selected — just toggle its stance
		_toggle_stance(creature)
		call_deferred("_deferred_stance_refresh", creature)
	else:
		# Different creature — deselect old, select new, toggle new.
		# Do NOT call _select_attacker here: it would force ATTACK stance before the
		# toggle (producing 0→0 in the trace) and trigger an extra refresh_full_board.
		# The deferred refresh below handles the single board update.
		if selected_attacker != null:
			_cancel_current_selection()
		selected_attacker = creature
		interaction_state = InteractionState.COMBAT_ATTACKER_SELECTED
		var valid_targets_rclick: Array[TCGCardInstance] = match_manager.board_state.get_valid_targets(creature, true)
		if valid_targets_rclick.is_empty():
			_combat_log.add_event("No enemy creatures — attack will hit opponent directly", "combat", "target")
		_combat_log.add_event("Selected %s — right-click to toggle stance, left-click target to attack" % _cname(creature), "combat", "select")
		_toggle_stance(creature)
		call_deferred("_deferred_stance_refresh", creature)

func _deferred_stance_refresh(creature: TCGCardInstance) -> void:
	_game_board.refresh_full_board()
	_game_board.clear_all_highlights()
	_highlight_attacker_and_targets(creature)
	_is_processing_input = false

func _toggle_stance(creature: TCGCardInstance) -> void:
	if creature.stance == Constants.Stance.ATTACK:
		creature.switch_stance(Constants.Stance.DEFENSE)
	else:
		creature.switch_stance(Constants.Stance.ATTACK)
	var stance_name: String = "ATTACK" if creature.stance == Constants.Stance.ATTACK else "DEFENSE"
	_combat_log.add_event("%s switched to %s stance" % [_cname(creature), stance_name], "combat", "stance")
	# switch_stance fires no engine signal, so on the LAN host this is the only hook that tells the
	# battle-view controller to push a fresh snapshot — otherwise the orientation flip stays invisible
	# to guests/spectators until the next state-changing engine event. No-op in single-player.
	board_display_changed.emit()

func _highlight_attacker_and_targets(attacker: TCGCardInstance) -> void:
	var slot_info: Dictionary = _game_board.get_slot_for_card(attacker)
	if not slot_info.is_empty():
		var slots: Array[CardSlot] = slot_info["slots"]
		var idx: int = slot_info["index"]
		if idx >= 0 and idx < slots.size():
			slots[idx].set_highlight("selected")

	var valid_targets: Array[TCGCardInstance] = match_manager.board_state.get_valid_targets(attacker, true)
	var atk_element: Constants.ElementType = attacker.get_active_element()
	# No enemy creatures to defend — light the opponent's identity square red so the player can click
	# it to strike the face directly (the manual route for a healer/conjurer held in COMBAT_IDLE).
	if valid_targets.is_empty():
		_game_board.highlight_identity(false, "valid_target")
	if not valid_targets.is_empty():
		if atk_element == Constants.ElementType.HEAL:
			for target: TCGCardInstance in valid_targets:
				if target.definition.living_type == Constants.LivingType.UNDEAD:
					_game_board.highlight_valid_targets([target], "valid_target")
				else:
					_game_board.highlight_valid_targets([target], "heal_living")
		else:
			_game_board.highlight_valid_targets(valid_targets, "valid_target")

	# HEAL element: also highlight friendly creatures as valid targets
	if atk_element == Constants.ElementType.HEAL:
		for ally: TCGCardInstance in match_manager.board_state.get_all_creatures(true):
			if ally == attacker or not ally.is_alive():
				continue
			if ally.is_undead():
				_game_board.highlight_valid_targets([ally], "valid_target")  # Red — heal damages undead
			else:
				_game_board.highlight_valid_targets([ally], "heal_living")  # Green — heal restores HP

	# Conjure Minion: a GRAVE_ROB attacker may "attack" EITHER graveyard to raise a minion.
	# Highlight each graveyard (undead-purple) that holds a conjurable minion — but only while
	# there's an open minion slot to receive it, so a full board doesn't invite a wasted attack.
	if attacker.has_keyword(&"GRAVE_ROB") and match_manager.board_state != null:
		var bs: TCGBoardState = match_manager.board_state
		if SpecialResolver.can_place_conjured_minion(bs, true):
			var can_own: bool = SpecialResolver.graveyard_has_conjurable_minion(bs, true)
			var can_opp: bool = SpecialResolver.graveyard_has_conjurable_minion(bs, false)
			if can_own:
				_game_board.highlight_graveyard(true, "conjure")
			if can_opp:
				_game_board.highlight_graveyard(false, "conjure")
			if can_own or can_opp:
				_combat_log.add_event("%s can attack a graveyard to Conjure a minion" % _cname(attacker), "combat", "hint")

	# Recycle / Re-use: a RECYCLE (gear) or REUSE (gear + special) attacker may "attack" EITHER
	# graveyard to return a card to hand. Highlight each graveyard holding a recyclable card — but
	# only while there's hand space to receive it, so a full hand doesn't invite a wasted attack.
	if _attacker_has_recycle(attacker) and match_manager.board_state != null:
		var rbs: TCGBoardState = match_manager.board_state
		var inc_special: bool = attacker.has_keyword(&"REUSE")
		if SpecialResolver.can_receive_recycled_card(rbs, true):
			var r_own: bool = SpecialResolver.graveyard_has_recyclable_card(rbs, true, inc_special)
			var r_opp: bool = SpecialResolver.graveyard_has_recyclable_card(rbs, false, inc_special)
			if r_own:
				_game_board.highlight_graveyard(true, "conjure")
			if r_opp:
				_game_board.highlight_graveyard(false, "conjure")
			if r_own or r_opp:
				var verb: String = "Re-use" if inc_special else "Recycle"
				_combat_log.add_event("%s can attack a graveyard to %s a card" % [_cname(attacker), verb], "combat", "hint")

	for other: TCGCardInstance in _get_player_attackers():
		if other != attacker:
			_game_board.highlight_valid_targets([other], _attacker_highlight_type(other))

## Enters LAUNCHER selection: highlights enemies (normal attack), red friendlies
## (sacrifice), and green friendlies (LAUNCHABLE) all at once. No dialog required.
func _on_launcher_choice_launch() -> void:
	var launcher: TCGCardInstance = _launch_attacker
	if launcher == null:
		return
	_game_board.clear_all_highlights()
	_highlight_launch_candidates(launcher)
	# Also highlight valid enemy targets in standard color for the normal-attack path
	var enemies: Array[TCGCardInstance] = match_manager.board_state.get_valid_targets(launcher, true)
	_game_board.highlight_valid_targets(enemies, "valid_target")
	interaction_state = InteractionState.COMBAT_LAUNCHER_SACRIFICE
	_combat_log.add_event("LAUNCHER: %s — click enemy (normal attack), red creature (sacrifice), or green creature (LAUNCHABLE)" % _cname(launcher), "combat", "launcher")

## Highlights sacrifice candidates (red) and LAUNCHABLE creatures (green) on the player's board.
func _highlight_launch_candidates(launcher: TCGCardInstance) -> void:
	var friendly: Array[TCGCardInstance] = match_manager.board_state.get_all_creatures(true)
	var sacrifice_list: Array[TCGCardInstance] = []
	var launchable_list: Array[TCGCardInstance] = []
	for ally: TCGCardInstance in friendly:
		if ally == launcher or not ally.is_alive():
			continue
		if ally.has_keyword(&"LAUNCHABLE"):
			launchable_list.append(ally)
		elif ally.can_be_targeted():
			sacrifice_list.append(ally)
	# Red border for sacrifices (destroyed on launch), green for LAUNCHABLE (survives)
	_game_board.highlight_valid_targets(sacrifice_list, "valid_target")
	_game_board.highlight_valid_targets(launchable_list, "heal_living")
	# Yellow on the launcher itself so it's clearly identified
	_game_board.highlight_valid_targets([launcher], "attackable")

## Handles a board slot click while in COMBAT_LAUNCHER_SACRIFICE state.
## Enemy click → normal attack (no sacrifice). Friendly click → sacrifice/LAUNCHABLE path.
func _handle_launcher_sacrifice_click(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	var creature: TCGCardInstance = _get_creature_at(slot_index, is_front_row, is_player)
	if creature == null or not creature.is_alive():
		return

	if not is_player:
		# Enemy clicked → execute a normal attack with no sacrifice
		var valid_targets: Array[TCGCardInstance] = match_manager.board_state.get_valid_targets(_launch_attacker, true)
		if creature not in valid_targets:
			return
		var launcher: TCGCardInstance = _launch_attacker
		_launch_attacker = null
		_launch_sacrifice = null
		selected_attacker = launcher
		interaction_state = InteractionState.COMBAT_ATTACKER_SELECTED
		_game_board.clear_all_highlights()
		_execute_player_attack(creature)
		return

	# Friendly creature clicked — must be a valid launch candidate (not the launcher itself)
	if creature == _launch_attacker:
		return
	if not creature.has_keyword(&"LAUNCHABLE") and not creature.can_be_targeted():
		return
	_launch_sacrifice = creature
	# Transition to enemy-target selection: show enemy highlights using the launcher
	selected_attacker = _launch_attacker
	interaction_state = InteractionState.COMBAT_ATTACKER_SELECTED
	_game_board.clear_all_highlights()
	_highlight_attacker_and_targets(_launch_attacker)
	var sac_type: String = "LAUNCHABLE (survives)" if creature.has_keyword(&"LAUNCHABLE") else "sacrifice"
	_combat_log.add_event("LAUNCHER: %s selected as %s — click an enemy to attack" % [
		_cname(creature), sac_type], "combat", "launcher")

## Handles left-click during attack selection phase — toggles a creature's attack ON/OFF.
func _handle_attack_selection_click(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	if not is_player:
		return  # Enemy creatures cannot be toggled
	var creature: TCGCardInstance = _get_creature_at(slot_index, is_front_row, is_player)
	if creature == null or creature not in _attack_toggles:
		return  # Not a valid attacker

	# Toggle
	_attack_toggles[creature] = not _attack_toggles[creature]
	var is_on: bool = _attack_toggles[creature]

	var stance_name: String = "ON" if is_on else "OFF"
	_combat_log.add_event("%s attack toggled %s" % [_cname(creature), stance_name], "combat", "stance")

	# Update visuals
	_game_board.clear_all_highlights()
	_refresh_attack_selection_highlights()
	_draw_attack_arrows()

## Applies highlights for all creatures during attack selection based on toggle state.
func _refresh_attack_selection_highlights() -> void:
	for creature: TCGCardInstance in _attack_toggles.keys():
		if not creature.is_alive():
			continue
		if _attack_toggles[creature]:
			_game_board.highlight_valid_targets([creature], "attackable")
		# OFF creatures get no highlight (default/neutral appearance)

func _get_remaining_attackers() -> Array[TCGCardInstance]:
	var result: Array[TCGCardInstance] = []
	if match_manager == null or match_manager.board_state == null:
		return result
	for creature: TCGCardInstance in match_manager.board_state.get_all_creatures(true):
		# can_act_in_combat() keeps surfaceable burrowed creatures in the running so combat doesn't
		# auto-skip and they stay highlighted; the player can still End Combat to forfeit them.
		if creature.can_act_in_combat():
			result.append(creature)
	return result

func _enter_arrow_preview(attackers: Array[TCGCardInstance]) -> void:
	interaction_state = InteractionState.COMBAT_ARROW_PREVIEW
	_arrow_preview_attackers = attackers
	selected_attacker = null
	_attack_toggles.clear()

	# Default all surviving creatures to attack ON
	for creature: TCGCardInstance in attackers:
		if creature.is_alive():
			_attack_toggles[creature] = true

	_game_board.clear_all_highlights()
	_refresh_attack_selection_highlights()
	_draw_attack_arrows()

	# Show End Turn button
	_bottom_bar.set_end_phase_label("End Turn")
	_bottom_bar.set_end_phase_visible(true)

	var total_damage: int = 0
	for attacker: TCGCardInstance in attackers:
		total_damage += attacker.get_effective_attack() * attacker.combat_turns_remaining
	_combat_log.add_event(
		"%d creature(s) ready — click to toggle attacks, right-click for stance, End Turn to confirm (%d damage)" % [
		attackers.size(), total_damage], "combat", "combat")

func _draw_attack_arrows() -> void:
	if _attack_arrows_overlay == null:
		return
	var arrow_data: Array[Dictionary] = []
	var target_pos: Vector2 = _game_board.get_identity_global_center(false)
	var total_face_damage: int = 0

	for attacker: TCGCardInstance in _arrow_preview_attackers:
		if not attacker.can_attack():
			continue
		# Only draw arrows for creatures toggled ON
		if not _attack_toggles.get(attacker, false):
			continue
		var attacker_pos: Vector2 = _game_board.get_card_global_center(attacker)
		if attacker_pos == Vector2.ZERO:
			continue
		var damage: int = attacker.get_effective_attack()
		var element: Constants.ElementType = attacker.get_active_element()

		# One arrow per remaining combat turn (multi-speed creatures show multiple arrows)
		for _i: int in range(attacker.combat_turns_remaining):
			arrow_data.append({
				"from_global": attacker_pos,
				"to_global": target_pos,
				"damage": damage,
				"element": element,
				"source": attacker,  # live reference — overlay re-queries on every draw
			})
			total_face_damage += damage

	_attack_arrows_overlay.set_persistent_arrows(arrow_data)
	_update_face_damage_preview(target_pos, total_face_damage)

## Paints the summed direct-attack damage on the opponent's identity square during the end-of-combat
## arrow preview, so the player sees exactly how much they're about to commit to the face. Recomputed
## on every toggle / stance change (both routes funnel through _draw_attack_arrows). Cleared when the
## preview ends (see _clear_attack_arrows). The tracers themselves no longer carry inline numbers.
func _update_face_damage_preview(face_pos: Vector2, total_damage: int) -> void:
	if _floating_combat_text == null:
		return
	if total_damage <= 0:
		_floating_combat_text.clear_preview_text()
		return
	var entries: Array[Dictionary] = [{
		"global_pos": face_pos,
		"text": "-%d" % total_damage,
		"color": Color.WHITE,
		"size_multiplier": 1.5,
	}]
	_floating_combat_text.set_preview_text(entries)

func _redraw_attack_arrows() -> void:
	_draw_attack_arrows()

func _clear_attack_arrows() -> void:
	if _attack_arrows_overlay != null:
		_attack_arrows_overlay.clear_persistent_arrows()
	# Drop the summed direct-attack number painted on the opponent's identity square. Safe here:
	# every _clear_attack_arrows site (cancel, resolve, match end) is an arrow-preview teardown,
	# and no per-creature hover preview is active in that state.
	if _floating_combat_text != null:
		_floating_combat_text.clear_preview_text()

func _check_arrow_preview_transition() -> void:
	var remaining_attackers: Array[TCGCardInstance] = _get_remaining_attackers()

	if remaining_attackers.is_empty():
		interaction_state = InteractionState.WAITING
		match_manager.request_skip_combat()
		return

	# Check if ANY remaining attacker still has creature targets
	var has_creature_targets: bool = false
	for attacker: TCGCardInstance in remaining_attackers:
		var targets: Array[TCGCardInstance] = match_manager.board_state.get_valid_targets(attacker, true)
		if not targets.is_empty():
			has_creature_targets = true
			break

	if has_creature_targets:
		# Some attackers still have creature targets — stay in COMBAT_IDLE
		interaction_state = InteractionState.COMBAT_IDLE
		_game_board.clear_all_highlights()
		_paint_attacker_highlights(remaining_attackers)
		return

	# No enemy creature targets remain. Some creatures still have meaningful combat actions
	# that don't need an enemy: a HEAL caster can mend an injured ally, a GRAVE_ROB creature can
	# "attack the graveyard" to conjure, and a burrowed creature can surface (toggle to ATTACK
	# stance) and then strike the opponent directly. If any remaining attacker has such an action,
	# keep everyone in COMBAT_IDLE so the player can select and direct them rather than auto-resolving
	# direct face damage (which would never fire for a still-burrowed creature).
	for attacker: TCGCardInstance in remaining_attackers:
		if _attacker_has_ally_or_graveyard_action(attacker) or attacker.can_surface_to_attack():
			interaction_state = InteractionState.COMBAT_IDLE
			_game_board.clear_all_highlights()
			_paint_attacker_highlights(remaining_attackers)
			# The opponent's identity square becomes a valid face target once the player selects one of
			# these held-up attackers (lit red in _highlight_attacker_and_targets) — they direct it at
			# the face manually, which then hands the rest off to the auto direct-attack preview.
			return

	# No targets of any kind remain — show arrow preview for direct HP damage
	_enter_arrow_preview(remaining_attackers)

## True if the attacker has a useful combat action that does NOT require an enemy creature:
## raising a creature via Conjure Minion (GRAVE_ROB), or healing an injured ally (any slot with a
## HEAL-element ability — checked stance-independently, since the player can toggle stance to use
## the heal ability after selecting the creature).
func _attacker_has_ally_or_graveyard_action(attacker: TCGCardInstance) -> bool:
	if match_manager == null or match_manager.board_state == null:
		return false
	# Conjure Minion — raise from the opponent's graveyard.
	if attacker.has_keyword(&"GRAVE_ROB") and SpecialResolver.can_conjure_from_graveyard(match_manager.board_state, true):
		return true
	# Recycle / Re-use — return a card from either graveyard to hand (needs hand space to land).
	if _attacker_has_recycle(attacker) \
			and SpecialResolver.can_recycle_from_graveyard(match_manager.board_state, attacker.has_keyword(&"REUSE")) \
			and SpecialResolver.can_receive_recycled_card(match_manager.board_state, true):
		return true
	# Heal — only relevant if this creature actually has a HEAL ability and an injured ally exists.
	if _creature_has_heal_ability(attacker):
		for ally: TCGCardInstance in match_manager.board_state.get_all_creatures(true):
			if ally == attacker or not ally.is_alive():
				continue
			if ally.definition.living_type == Constants.LivingType.MECH:
				continue
			if ally.current_hp < ally.max_hp:
				return true
	return false

## True if the attacker carries a graveyard-recycle keyword: RECYCLE (gear only) or the stronger
## REUSE (gear + special). Both let the creature "attack" a graveyard to return a card to hand.
func _attacker_has_recycle(attacker: TCGCardInstance) -> bool:
	return attacker.has_keyword(&"RECYCLE") or attacker.has_keyword(&"REUSE")

## True if any of the creature's ability slots uses the HEAL element (stance-independent).
func _creature_has_heal_ability(creature: TCGCardInstance) -> bool:
	var def: CardDefinition = creature.definition
	for ability: Variant in [def.attack_ability, def.defense_ability, def.class_ability]:
		var ab: CardAbility = ability as CardAbility
		if ab != null and ab.element == Constants.ElementType.HEAL:
			return true
	return false

## Resolves selected attacks sequentially with 0.3s delay between each hit.
func _resolve_sequential_attacks() -> void:
	_clear_attack_arrows()
	_game_board.clear_all_highlights()

	# Collect selected attackers in board order (front L→R, back L→R)
	var attackers: Array[TCGCardInstance] = []
	var front: Array = match_manager.board_state.get_front_row(true)
	for card in front:
		if card != null and _attack_toggles.get(card, false) and card.is_alive():
			attackers.append(card)
	var back: Array = match_manager.board_state.get_back_row(true)
	for card in back:
		if card != null and _attack_toggles.get(card, false) and card.is_alive():
			attackers.append(card)

	_attack_toggles.clear()
	_arrow_preview_attackers.clear()
	interaction_state = InteractionState.WAITING

	if attackers.is_empty():
		# No attackers selected — skip to end phase with no damage
		match_manager.request_skip_combat()
		return

	# Sequential resolution — each hit is a separate damage event
	for i: int in range(attackers.size()):
		var creature: TCGCardInstance = attackers[i]
		while creature.is_alive() and creature.can_attack():
			# Highlight the attacking creature briefly
			_game_board.highlight_valid_targets([creature], "selected")

			var result: Dictionary = match_manager.request_resolve_single_direct_attack(creature)
			if result.get("dead", false):
				return  # Match ended — opponent HP reached 0

			_game_board.clear_all_highlights()

			# 0.3s delay before next hit (skip after last hit)
			if creature.can_attack() or i < attackers.size() - 1:
				await get_tree().create_timer(0.3).timeout

	match_manager.request_advance_to_end_phase()

func _on_identity_clicked(p_is_player: bool) -> void:
	# Sandbox: Ctrl+Click an identity square. The opponent's toggles the AI on/off; the player's
	# opens an editor for the play square's name, profile picture, and current/max HP.
	if sandbox_mode and Input.is_key_pressed(KEY_CTRL):
		if p_is_player:
			_show_debug_player_editor()
		else:
			ai_enabled = not ai_enabled
			_combat_log.add_event("DEBUG: AI toggled %s" % ("ON" if ai_enabled else "OFF"), "warning", "debug")
		return
	if is_viewer:
		_viewer_on_identity_clicked(p_is_player)
		return
	# Face-targeting specials (SELF_PLAYER / ENEMY_PLAYER) are confirmed by clicking the matching
	# identity square during the targeting phase — they have no board creature to pick.
	if interaction_state == InteractionState.PLAY_CHOOSING_TARGET \
			and _selected_card != null \
			and _selected_card.definition.card_class == Constants.CardClass.SPECIAL:
		var face_ok: bool = (p_is_player and SpecialResolver.targets_self_face(_special_target_type)) \
			or (not p_is_player and SpecialResolver.targets_enemy_face(_special_target_type))
		if face_ok:
			if match_manager.request_play_special(selected_hand_index, null):
				_cancel_current_selection()
				_refresh_after_action()
			else:
				_combat_log.add_event("Cannot play that special", "warning", "warn")
				_cancel_current_selection()
		return
	if interaction_state == InteractionState.COMBAT_ATTACKER_SELECTED and not p_is_player:
		if selected_attacker == null:
			return
		var valid_targets: Array[TCGCardInstance] = match_manager.board_state.get_valid_targets(selected_attacker, true)
		if valid_targets.is_empty():
			_execute_player_attack(null)  # null target = direct damage
		else:
			# Board has creatures — can't bypass them; keep selection so player can pick a target
			_combat_log.add_event("Can't attack player directly while creatures are in play", "warning", "warn")
	elif interaction_state == InteractionState.COMBAT_ARROW_PREVIEW:
		pass  # Arrow preview already validated that board is empty
	else:
		_cancel_current_selection()

func _on_deck_or_graveyard_clicked(is_player: bool) -> void:
	# Sandbox: Ctrl+Click your own deck opens the add-card-to-hand browser.
	if sandbox_mode and Input.is_key_pressed(KEY_CTRL) and is_player:
		_show_debug_hand_add_menu()
		return
	if is_viewer:
		return
	_cancel_current_selection()

## Graveyard click. If a GRAVE_ROB attacker is selected in combat, "attacking" either graveyard
## (the player's own or the opponent's) opens the Conjure Minion select menu for whichever
## graveyard was clicked. Otherwise it opens the same popup in read-only VIEW mode so the player
## can inspect that graveyard's contents at any time.
func _on_graveyard_clicked(is_player: bool) -> void:
	# Sandbox: Ctrl+Click either graveyard opens the enriched viewer — pick a card, then resurrect it
	# as Undead (Necromancy) or Living (Regrowth) back onto that graveyard's side of the board.
	if sandbox_mode and Input.is_key_pressed(KEY_CTRL):
		_show_sandbox_graveyard_menu(is_player)
		return
	if is_viewer:
		return
	if (interaction_state == InteractionState.COMBAT_ATTACKER_SELECTED
			and selected_attacker != null
			and selected_attacker.has_keyword(&"GRAVE_ROB")
			and selected_attacker.can_attack()
			and match_manager != null and match_manager.board_state != null
			and SpecialResolver.graveyard_has_conjurable_minion(match_manager.board_state, is_player)):
		# Board full — there's nowhere to place a raised minion. Gracefully abort so the click
		# doesn't waste the attack; the player can still switch and attack normally.
		if not SpecialResolver.can_place_conjured_minion(match_manager.board_state, true):
			_combat_log.add_event("Minion row is full — %s can't Conjure right now" % _cname(selected_attacker), "warning", "warn")
			return
		_open_conjure_select_menu(is_player)
		return
	# Recycle / Re-use: a RECYCLE / REUSE attacker "attacks" the clicked graveyard to return one of
	# its recyclable cards to hand. Opens the recycle pick menu for whichever graveyard was clicked.
	if (interaction_state == InteractionState.COMBAT_ATTACKER_SELECTED
			and selected_attacker != null
			and _attacker_has_recycle(selected_attacker)
			and selected_attacker.can_attack()
			and match_manager != null and match_manager.board_state != null
			and SpecialResolver.graveyard_has_recyclable_card(match_manager.board_state, is_player, selected_attacker.has_keyword(&"REUSE"))):
		# Hand full — there's nowhere to put a returned card. Gracefully abort so the click doesn't
		# waste the attack; the player can still switch and attack normally.
		if not SpecialResolver.can_receive_recycled_card(match_manager.board_state, true):
			_combat_log.add_event("Hand is full — %s can't Recycle right now" % _cname(selected_attacker), "warning", "warn")
			return
		_open_recycle_select_menu(is_player)
		return
	# Not a conjure attack — open the clicked graveyard in read-only VIEW mode so the player can
	# inspect what's been destroyed (clicking cards there does nothing). Cancel any pending
	# selection first, matching the old deck/graveyard click behaviour.
	_cancel_current_selection()
	_open_graveyard_view_menu(is_player)

## Opens the modal Conjure Minion menu, populated with only the minions in the clicked graveyard.
func _open_conjure_select_menu(source_is_player: bool) -> void:
	_conjure_source_is_player = source_is_player
	_graveyard_action_is_recycle = false
	var minion_defs: Array[CardDefinition] = []
	for card: TCGCardInstance in match_manager.board_state.get_graveyard(source_is_player):
		if card.definition.card_class == Constants.CardClass.MINION:
			minion_defs.append(card.definition)
	_conjure_bg_catcher.visible = true
	_conjure_menu.open_for_graveyard(minion_defs, source_is_player)

## Opens the modal graveyard menu in RECYCLE mode, populated with only the recyclable cards in the
## clicked graveyard (GEAR for RECYCLE; GEAR + SPECIAL for the stronger REUSE).
func _open_recycle_select_menu(source_is_player: bool) -> void:
	_conjure_source_is_player = source_is_player
	_graveyard_action_is_recycle = true
	_recycle_include_special = selected_attacker.has_keyword(&"REUSE")
	var card_defs: Array[CardDefinition] = []
	for card: TCGCardInstance in match_manager.board_state.get_graveyard(source_is_player):
		var cc: Constants.CardClass = card.definition.card_class
		if cc == Constants.CardClass.GEAR or (_recycle_include_special and cc == Constants.CardClass.SPECIAL):
			card_defs.append(card.definition)
	_conjure_bg_catcher.visible = true
	_conjure_menu.open_for_recycle(card_defs, source_is_player, _recycle_include_special)

## Opens the graveyard popup in read-only VIEW mode, showing every card in the clicked graveyard.
## Clicking a card does nothing here — it's purely an inspection view. Does nothing if the
## graveyard is empty.
func _open_graveyard_view_menu(is_player: bool) -> void:
	if match_manager == null or match_manager.board_state == null:
		return
	var card_defs: Array[CardDefinition] = []
	for card: TCGCardInstance in match_manager.board_state.get_graveyard(is_player):
		card_defs.append(card.definition)
	if card_defs.is_empty():
		return
	_conjure_source_is_player = is_player
	_graveyard_action_is_recycle = false
	_conjure_bg_catcher.visible = true
	_conjure_menu.open_for_view(card_defs, is_player)

func _close_conjure_menu() -> void:
	_conjure_bg_catcher.visible = false
	if _card_preview != null:
		_card_preview.hide_preview()
	if _conjure_menu != null:
		_conjure_menu.visible = false

## Clicking outside the menu panel is "Back" — close without spending Michael's attack.
func _on_conjure_bg_catcher_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _conjure_menu == null or not _conjure_menu.get_global_rect().has_point(event.global_position):
			_close_conjure_menu()
			accept_event()

## The player picked a graveyard card. Resolve a conjure (raise a minion) or a recycle (return a
## card to hand) with that exact instance, depending on which mode the menu was opened in.
func _on_conjure_card_chosen(card_def: CardDefinition) -> void:
	_close_conjure_menu()
	if _graveyard_action_is_recycle:
		var to_recycle: TCGCardInstance = _find_graveyard_card_instance(_conjure_source_is_player, card_def, _recycle_include_special)
		if to_recycle == null:
			return  # graveyard changed out from under us — keep selection, no turn spent
		_execute_player_recycle(_conjure_source_is_player, to_recycle)
		return
	var chosen: TCGCardInstance = _find_graveyard_minion_instance(_conjure_source_is_player, card_def)
	if chosen == null:
		return  # graveyard changed out from under us — keep selection, no turn spent
	_execute_player_conjure(_conjure_source_is_player, chosen)

## Maps a chosen CardDefinition back to a concrete minion instance still in the graveyard.
func _find_graveyard_minion_instance(source_is_player: bool, card_def: CardDefinition) -> TCGCardInstance:
	for card: TCGCardInstance in match_manager.board_state.get_graveyard(source_is_player):
		if card.definition.id == card_def.id and card.definition.card_class == Constants.CardClass.MINION:
			return card
	return null

## Maps a chosen CardDefinition back to a concrete recyclable card instance still in the graveyard.
## include_special widens eligibility from GEAR-only (RECYCLE) to GEAR + SPECIAL (REUSE).
func _find_graveyard_card_instance(source_is_player: bool, card_def: CardDefinition, include_special: bool) -> TCGCardInstance:
	for card: TCGCardInstance in match_manager.board_state.get_graveyard(source_is_player):
		if card.definition.id != card_def.id:
			continue
		var cc: Constants.CardClass = card.definition.card_class
		if cc == Constants.CardClass.GEAR or (include_special and cc == Constants.CardClass.SPECIAL):
			return card
	return null

## Executes a Conjure Minion "graveyard attack" with the selected attacker, raising the chosen
## minion from the clicked graveyard (source_is_player), then resumes combat exactly like a
## normal attack (re-select if it can still act, otherwise advance).
func _execute_player_conjure(source_is_player: bool, chosen: TCGCardInstance) -> void:
	var attacker := selected_attacker
	if attacker == null:
		return
	var attack_stance := attacker.stance
	if not match_manager.request_conjure_minion(attacker, attack_stance, source_is_player, chosen):
		return  # nothing was raised — keep the current selection
	_game_board.refresh_full_board()
	if attacker.is_alive() and attacker.can_attack():
		_game_board.clear_all_highlights()
		_select_attacker(attacker)
	else:
		_deselect_attacker()
		_check_arrow_preview_transition()

## Executes a Recycle / Re-use "graveyard attack" with the selected attacker, returning the chosen
## card from the clicked graveyard (source_is_player) to the player's hand, then resumes combat
## exactly like a normal attack (re-select if it can still act, otherwise advance).
func _execute_player_recycle(source_is_player: bool, chosen: TCGCardInstance) -> void:
	var attacker := selected_attacker
	if attacker == null:
		return
	var attack_stance := attacker.stance
	if not match_manager.request_recycle_gear(attacker, attack_stance, source_is_player, chosen):
		return  # nothing was recycled — keep the current selection
	_game_board.refresh_full_board()
	if attacker.is_alive() and attacker.can_attack():
		_game_board.clear_all_highlights()
		_select_attacker(attacker)
	else:
		_deselect_attacker()
		_check_arrow_preview_transition()

# ---------------------------------------------------------------------------
# Card preview hover handlers
# ---------------------------------------------------------------------------

func _on_slot_hovered(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	if is_viewer:
		var vc: TCGCardInstance = _viewer_creature_at(is_player, is_front_row, slot_index)
		# While aiming a special, draw the same translucent affected-creature tracers as the host,
		# built from the snapshot board state (the local player is always the caster: bottom side).
		if _v_sel == ViewerSel.HAND_SPECIAL and _v_hand_index >= 0 and _v_hand_index < _viewer_hand_cards.size():
			_update_special_hover_preview(vc, _viewer_hand_cards[_v_hand_index], _game_board.board_state, true)
			return
		# Otherwise a read-only board info preview from the snapshot-built state (no damage tracer).
		if vc != null and _card_preview != null:
			_card_preview.queue_preview(vc, _game_board.get_slot_global_position(slot_index, is_front_row, is_player))
		return
	if match_manager == null or match_manager.board_state == null:
		return
	var creature: TCGCardInstance = _get_creature_at(slot_index, is_front_row, is_player)

	# With an attacker selected, hovering a target shows a translucent damage tracer
	# (splash/momentum aware) so the player can preview the hit before committing.
	if interaction_state == InteractionState.COMBAT_ATTACKER_SELECTED and selected_attacker != null:
		_update_hover_damage_preview(creature)
		return

	# While aiming a special, hovering shows translucent tracers from the player square to every
	# creature the special would affect (single, splash, or whole-side AoE) — same tracer style as
	# the attack targeting flow.
	if interaction_state == InteractionState.PLAY_CHOOSING_TARGET \
			and _selected_card != null \
			and _selected_card.definition.card_class == Constants.CardClass.SPECIAL:
		_update_special_hover_preview(creature, _selected_card, match_manager.board_state, true)
		return

	# While aiming a gear card, hovering an equip target previews the stat buffs it grants — a green
	# tracer from the player square plus stat-coloured "+N" tokens (offensive poison potions show a
	# poison "-N" instead), mirroring the special-targeting hover.
	if interaction_state == InteractionState.PLAY_CHOOSING_TARGET \
			and _selected_card != null \
			and _selected_card.definition.card_class == Constants.CardClass.GEAR:
		_update_gear_hover_preview(creature)
		return

	# Suppress the card info preview during the other active selection states — it
	# would distract from targeting.
	if interaction_state in [InteractionState.PLAY_CHOOSING_SLOT,
			InteractionState.PLAY_CHOOSING_TARGET]:
		return
	if creature != null:
		var slot_pos: Vector2 = _game_board.get_slot_global_position(slot_index, is_front_row, is_player)
		_card_preview.queue_preview(creature, slot_pos)

func _on_slot_hover_exited() -> void:
	_card_preview.hide_preview()
	_clear_hover_damage_preview()

## Hovering an identity square while an attacker is selected and the board has no defenders previews
## the direct face hit — the same translucent tracer, red square highlight, and floating damage number
## the board-slot hover gives, so a held-up healer / recycler / conjurer reads identically when aimed
## at the player square. No-op unless the opponent face is a legal direct target right now.
func _on_identity_hovered_preview(p_is_player: bool) -> void:
	if is_viewer:
		return
	if interaction_state != InteractionState.COMBAT_ATTACKER_SELECTED or selected_attacker == null:
		return
	if match_manager == null or match_manager.board_state == null:
		return
	# Only the OPPONENT face can be struck directly, and only while no enemy creature stands guard.
	if p_is_player:
		return
	if not match_manager.board_state.get_valid_targets(selected_attacker, true).is_empty():
		return
	_update_face_hover_damage_preview()

func _on_identity_hover_exited_preview() -> void:
	# The end-of-combat arrow preview owns the same channels; _clear_hover_damage_preview already
	# no-ops in that state, so this is safe to call unconditionally.
	_clear_hover_damage_preview()

## Draws the direct-face hit preview for the currently selected attacker: one translucent tracer per
## remaining combat turn from the attacker to the opponent's identity square, the summed damage as a
## white floating number on the face, and the face lit red — mirroring _draw_attack_arrows' face
## accounting so the manual (held-up) route reads like the auto direct-attack preview.
func _update_face_hover_damage_preview() -> void:
	_clear_hover_damage_preview()
	if _attack_arrows_overlay == null or selected_attacker == null:
		return
	var attacker: TCGCardInstance = selected_attacker
	var attacker_pos: Vector2 = _game_board.get_card_global_center(attacker)
	var face_pos: Vector2 = _game_board.get_identity_global_center(false)
	if attacker_pos == Vector2.ZERO or face_pos == Vector2.ZERO:
		return
	var damage: int = attacker.get_effective_attack()
	var element: Constants.ElementType = attacker.get_active_element()
	var turns: int = maxi(attacker.combat_turns_remaining, 1)
	var arrows: Array[Dictionary] = []
	# One tracer per remaining combat turn (multi-speed creatures show multiple lines), matching
	# _draw_attack_arrows.
	for _i: int in range(turns):
		arrows.append({
			"from_global": attacker_pos, "to_global": face_pos,
			"damage": damage, "element": element,
		})
	_attack_arrows_overlay.set_preview_arrows(arrows)
	_game_board.highlight_identity(false, "valid_target")
	_update_face_damage_preview(face_pos, damage * turns)

## Draws translucent preview tracer(s) from the selected attacker to the hovered
## target — including SPLASH lines onto adjacent creatures and MOMENTUM hops when
## the hit would kill the target. No-op (and clears) if the hovered creature is not
## a valid target for the current attacker.
func _update_hover_damage_preview(target: TCGCardInstance) -> void:
	_clear_hover_damage_preview()
	if _attack_arrows_overlay == null or selected_attacker == null:
		return
	var attacker: TCGCardInstance = selected_attacker
	if target == null or not target.is_alive():
		return

	# Validate the hovered creature is something this attacker can actually hit.
	var atk_element: Constants.ElementType = attacker.get_active_element()
	var valid_targets: Array[TCGCardInstance] = match_manager.board_state.get_valid_targets(attacker, true)
	var is_valid: bool = target in valid_targets
	if not is_valid and atk_element == Constants.ElementType.HEAL \
			and target != attacker and target.controller_is_player == attacker.controller_is_player:
		# HEAL attackers may also target friendly creatures (mirrors the click handler).
		is_valid = true
	if not is_valid:
		return

	var attacker_pos: Vector2 = _game_board.get_card_global_center(attacker)
	var target_pos: Vector2 = _game_board.get_card_global_center(target)
	if attacker_pos == Vector2.ZERO or target_pos == Vector2.ZERO:
		return

	var preview: Dictionary = match_manager.preview_attack(attacker, target)
	var element: Constants.ElementType = preview["element"]
	var arrows: Array[Dictionary] = []
	# Per-creature hit list, parallel to the tracers: drives the red/green square highlights and
	# the large floating preview numbers. Each: { creature, pos, amount, is_heal }.
	var hits: Array[Dictionary] = []

	# Heals use the green HEAL color and show the capped (over-heal-trimmed) amount;
	# immune hits draw a 0-damage line (the overlay omits the number) so the player
	# still sees "no effect". This also covers ROTBORN transmuting poison into healing.
	if preview.get("is_heal", false):
		arrows.append({
			"from_global": attacker_pos, "to_global": target_pos,
			"damage": preview["dealt"], "element": Constants.ElementType.HEAL,
		})
		hits.append({"creature": target, "pos": target_pos, "amount": preview["dealt"], "is_heal": true})
		_apply_hover_preview(arrows, hits)
		return

	# MOMENTUM redistributes a killing blow's overkill onto the next creature(s) instead
	# of wasting it, so resolve the chain first. When it carries the overkill onward we
	# keep the primary tracer capped to the killing amount (the hops below show where the
	# rest lands); without a chain the overkill is simply wasted.
	var momentum_chain: Array[Dictionary] = []
	if attacker.has_keyword(&"MOMENTUM") and preview.get("kills", false) and preview.get("overkill", 0) > 0:
		var killed_pos: Dictionary = match_manager.board_state.find_card_position(target)
		momentum_chain = EffectMomentum.preview_chain(
			attacker, target, preview["overkill"], match_manager.board_state, killed_pos
		)

	# Primary tracer. Show the full post-resist damage including wasted overkill so a low
	# number reads as resistance (a real reduction) rather than the target merely being low
	# on HP — an attack of 6 into a 2-HP creature shows 6, not 2. The exception is a MOMENTUM
	# chain, which consumes the overkill onward, so its primary stays capped to what lands here.
	var primary_damage: int = preview["dealt"] if not momentum_chain.is_empty() else preview["damage"]
	arrows.append({
		"from_global": attacker_pos, "to_global": target_pos,
		"damage": primary_damage, "element": element,
	})
	hits.append({"creature": target, "pos": target_pos, "amount": primary_damage, "is_heal": false, "element": element})

	# SPLASH preview — floor(full damage/2) onto each creature adjacent to the target.
	# SPLASH derives from the full post-resist damage, not the capped landed amount.
	var full_dmg: int = preview["damage"]
	if attacker.has_keyword(&"SPLASH") and full_dmg > 0:
		var splash_damage: int = int(full_dmg / 2.0)
		if splash_damage > 0:
			for adj: TCGCardInstance in match_manager.board_state.get_adjacent_creatures(target):
				var adj_pos: Vector2 = _game_board.get_card_global_center(adj)
				if adj_pos != Vector2.ZERO:
					arrows.append({
						"from_global": target_pos, "to_global": adj_pos,
						"damage": splash_damage, "element": element,
					})
					hits.append({"creature": adj, "pos": adj_pos, "amount": splash_damage, "is_heal": false, "element": element})

	# MOMENTUM preview — draw the chain hops resolved above.
	var hop_from: Vector2 = target_pos
	for hop: Dictionary in momentum_chain:
		var hop_target: TCGCardInstance = hop.get("target")
		if hop_target == null:
			continue
		var hop_to: Vector2 = _game_board.get_card_global_center(hop_target)
		if hop_to == Vector2.ZERO:
			continue
		var hop_damage: int = hop.get("damage", 0)
		arrows.append({
			"from_global": hop_from, "to_global": hop_to,
			"damage": hop_damage, "element": element,
		})
		hits.append({"creature": hop_target, "pos": hop_to, "amount": hop_damage, "is_heal": false, "element": element})
		hop_from = hop_to

	_apply_hover_preview(arrows, hits)

## Pushes the computed hover preview to the overlays: translucent tracers, plus a red (damage) or
## green (healing) square highlight and a large element-/heal-coloured floating number on every
## affected creature. The square highlights override the resting attack-selection highlights and
## are recorded so _clear_hover_damage_preview can restore them when the hover moves or ends.
func _apply_hover_preview(arrows: Array[Dictionary], hits: Array[Dictionary]) -> void:
	_attack_arrows_overlay.set_preview_arrows(arrows)
	var number_entries: Array[Dictionary] = []
	for hit: Dictionary in hits:
		var creature: TCGCardInstance = hit["creature"]
		if creature == null:
			continue
		var is_heal: bool = hit["is_heal"]
		# Square highlight: green whenever the net result is healing (HEAL element on the living,
		# ROTBORN poison transmute, or any future damage→heal interaction), red whenever damage is
		# being applied — even when resistances/shields trim it to 0.
		_game_board.highlight_valid_targets([creature], "heal_living" if is_heal else "valid_target")
		_hover_highlight_overrides.append(creature)
		# Floating number — green "+N" for healing, the element's combat-text colour for damage.
		# Mirrors the real damage/heal numbers so a hover reads exactly like the committed hit.
		var amount: int = hit["amount"]
		if amount > 0:
			if is_heal:
				number_entries.append({"global_pos": hit["pos"], "text": "+%d" % amount, "color": Color("#44FF44")})
			else:
				var hit_element: Constants.ElementType = hit["element"]
				number_entries.append({"global_pos": hit["pos"], "text": "-%d" % amount,
					"color": _get_floating_text_color(hit_element)})
	if _floating_combat_text != null:
		_floating_combat_text.set_preview_text(number_entries)

func _clear_hover_damage_preview() -> void:
	# During the end-of-combat arrow preview there is no per-creature hover preview active, but the
	# summed face-damage number lives in the same preview-text channel. Hover-exit fires constantly as
	# the mouse crosses slots, so bail out here rather than wipe that number every time the mouse moves.
	if interaction_state == InteractionState.COMBAT_ARROW_PREVIEW:
		return
	if _attack_arrows_overlay != null:
		_attack_arrows_overlay.clear_preview_arrows()
	if _floating_combat_text != null:
		_floating_combat_text.clear_preview_text()
	_restore_hover_highlight_overrides()

## Restores every slot the hover preview recolored back to its resting attack-selection
## highlight. Only meaningful while an attacker is selected (the only state that paints hover
## previews); in any other state the next transition rebuilds highlights from scratch, so we
## simply drop the bookkeeping.
func _restore_hover_highlight_overrides() -> void:
	if _hover_highlight_overrides.is_empty():
		return
	# Resting highlight to fall back to, per the state that painted the override. Attacker selection
	# and special targeting each have their own base; in any other state the next transition rebuilds
	# highlights wholesale, so an empty map (→ "none") is fine.
	var base_map: Dictionary = {}
	if match_manager != null and match_manager.board_state != null:
		if selected_attacker != null and interaction_state == InteractionState.COMBAT_ATTACKER_SELECTED:
			base_map = _base_attack_highlight_map(selected_attacker)
		elif interaction_state == InteractionState.PLAY_CHOOSING_TARGET and _selected_card != null \
				and _selected_card.definition.card_class == Constants.CardClass.SPECIAL:
			base_map = _base_special_highlight_map(_selected_card.definition)
	for creature: TCGCardInstance in _hover_highlight_overrides:
		if creature == null:
			continue
		_game_board.highlight_valid_targets([creature], String(base_map.get(creature, "none")))
	_hover_highlight_overrides.clear()

## Resting highlight type each creature carries while `card_def` (a special) is being aimed,
## mirroring _highlight_special_targets_by_type (enemy foes red, ally/heal/buff friendlies green,
## AoE hits the whole side, single/splash drop untargetables) WITHOUT touching face squares — so the
## special hover preview can restore a creature's base colour when the hover moves or clears.
func _base_special_highlight_map(card_def: CardDefinition) -> Dictionary:
	var map: Dictionary = {}
	var tt: Constants.SpecialTarget = card_def.special_target_type
	var aoe: bool = SpecialResolver.is_aoe(tt)
	if SpecialResolver.highlights_enemy_creatures(tt):
		var foes: Array[TCGCardInstance] = match_manager.board_state.get_all_creatures(false)
		for c: TCGCardInstance in (foes if aoe else _targetable(foes)):
			map[c] = "valid_target"
	if SpecialResolver.highlights_ally_creatures(tt):
		var allies: Array[TCGCardInstance] = match_manager.board_state.get_all_creatures(true)
		for c: TCGCardInstance in (allies if aoe else _targetable(allies)):
			map[c] = "heal_living"
	return map

## Computes the resting highlight type each creature should carry while `attacker` is selected,
## mirroring _highlight_attacker_and_targets (selected attacker, valid targets, HEAL allies, other
## attackers) WITHOUT its combat-log/graveyard side effects — so the hover preview can restore a
## creature's base colour cheaply on every hover move. Creatures absent from the map are unpainted.
func _base_attack_highlight_map(attacker: TCGCardInstance) -> Dictionary:
	var map: Dictionary = {}
	map[attacker] = "selected"
	var atk_element: Constants.ElementType = attacker.get_active_element()
	for target: TCGCardInstance in match_manager.board_state.get_valid_targets(attacker, true):
		if atk_element == Constants.ElementType.HEAL and not target.is_undead():
			map[target] = "heal_living"
		else:
			map[target] = "valid_target"
	# HEAL element also paints friendly creatures (green for the living, red for undead).
	if atk_element == Constants.ElementType.HEAL:
		for ally: TCGCardInstance in match_manager.board_state.get_all_creatures(true):
			if ally == attacker or not ally.is_alive():
				continue
			map[ally] = "valid_target" if ally.is_undead() else "heal_living"
	# Other ready attackers keep their selectable paint (yellow plain / light-blue ability) — applied
	# last so it wins over any heal-ally paint, exactly as the final loop in _highlight_attacker_and_targets.
	for other: TCGCardInstance in _get_player_attackers():
		if other != attacker:
			map[other] = _attacker_highlight_type(other)
	return map

## Draws translucent preview tracer(s) from the caster's identity square to every creature (or
## face) the selected special would affect — single target, splash spread, or whole-side AoE.
## Shared by single-player / host (live match board) and the multiplayer client (snapshot board);
## the caller passes the board state and which side is casting. Tracers originate from the player
## square exactly like the committed special-damage arrows do.
func _update_special_hover_preview(hovered: TCGCardInstance, card: TCGCardInstance,
		board_state: TCGBoardState, caster_is_player: bool) -> void:
	_clear_hover_damage_preview()
	if _attack_arrows_overlay == null or card == null or board_state == null:
		return
	var entries: Array[Dictionary] = SpecialResolver.get_targeting_preview(
		card.definition, hovered, board_state, caster_is_player)
	if entries.is_empty():
		return
	var origin: Vector2 = _game_board.get_identity_global_center(caster_is_player)
	if origin == Vector2.ZERO:
		return
	var default_element: Constants.ElementType = _special_preview_element(card)

	# Per-creature damage/heal outcome (host / single-player only — a live match manager is needed to
	# resolve the square-highlight restoration). Lets each affected creature get a green (heal) or
	# element-coloured (damage) tracer, a red/green square, and a floating number — the same treatment
	# the creature-attack hover uses. Viewers keep the simpler single-colour tracers below.
	var preview_by_creature: Dictionary = {}
	if not is_viewer:
		for p: Dictionary in SpecialResolver.get_special_preview(card.definition, hovered, board_state, caster_is_player):
			if not p.get("face", false) and p.has("creature"):
				preview_by_creature[p["creature"]] = p

	var arrows: Array[Dictionary] = []
	var number_entries: Array[Dictionary] = []
	for entry: Dictionary in entries:
		var to_pos: Vector2
		var tracer_element: Constants.ElementType = default_element
		if entry.get("face", false):
			to_pos = _game_board.get_identity_global_center(bool(entry["is_player"]))
			if to_pos == Vector2.ZERO:
				continue
		else:
			var creature: TCGCardInstance = entry["creature"] as TCGCardInstance
			to_pos = _game_board.get_card_global_center(creature)
			if to_pos == Vector2.ZERO:
				continue
			if preview_by_creature.has(creature):
				var hit: Dictionary = preview_by_creature[creature]
				if hit.get("is_buff", false):
					# Buff special: green tracer (default_element is already HEAL for ally buffs) and a
					# green square, with one stat-coloured "+N" token per buffed stat (multiple tokens
					# for multi-stat buffs like Iron Chef / War Drums). Untracked stats show no token.
					_game_board.highlight_valid_targets([creature], "heal_living")
					_hover_highlight_overrides.append(creature)
					var buff_segments: Array[Dictionary] = _buff_preview_segments(hit["buffs"])
					if not buff_segments.is_empty():
						number_entries.append({"global_pos": to_pos, "segments": buff_segments})
				else:
					var is_heal: bool = hit["is_heal"]
					var hit_element: Constants.ElementType = hit.get("element", default_element)
					tracer_element = Constants.ElementType.HEAL if is_heal else hit_element
					# Square highlight: green for healing (incl. ROTBORN transmute), red for damage. Tracked
					# in _hover_highlight_overrides and restored to the selection-time paint on hover clear.
					_game_board.highlight_valid_targets([creature], "heal_living" if is_heal else "valid_target")
					_hover_highlight_overrides.append(creature)
					var amount: int = hit["amount"]
					if amount > 0:
						if is_heal:
							number_entries.append({"global_pos": to_pos, "text": "+%d" % amount, "color": Color("#44FF44")})
						else:
							number_entries.append({"global_pos": to_pos, "text": "-%d" % amount, "color": _get_floating_text_color(hit_element)})
		arrows.append({"from_global": origin, "to_global": to_pos, "damage": 0, "element": tracer_element})
	if not arrows.is_empty():
		_attack_arrows_overlay.set_preview_arrows(arrows)
	if _floating_combat_text != null and not number_entries.is_empty():
		_floating_combat_text.set_preview_text(number_entries)

## Tracer color for a special preview: beneficial (ally / self) specials read green (HEAL); all
## others use the special's own attack element so the preview matches the committed damage arrow.
func _special_preview_element(card: TCGCardInstance) -> Constants.ElementType:
	var tt: Constants.SpecialTarget = card.definition.special_target_type
	if tt in [Constants.SpecialTarget.ALL_ALLIES, Constants.SpecialTarget.SINGLE_ALLY,
			Constants.SpecialTarget.SPLASH_ALLY, Constants.SpecialTarget.SELF_PLAYER]:
		return Constants.ElementType.HEAL
	# A SPECIAL card's element lives on its special_ability — NOT attack_ability — so reading it
	# via get_active_element() (which resolves through attack/defense abilities) always fell back
	# to PHYSICAL/tan. Read the special's own ability element so the tracer matches the card data.
	var special_ability: CardAbility = card.definition.get_special_ability()
	if special_ability != null:
		return special_ability.element
	return Constants.ElementType.PHYSICAL

## Previews what equipping the selected gear onto the hovered creature would grant: a tracer from the
## player's identity square plus stat-coloured "+N" tokens (HP green, DMG red, SHD blue, SPD purple,
## anything else white) for every stat the gear boosts — several tokens at once for multi-stat gear.
## A MAX_HEAL consumable (e.g. Hearty Mead) shows a green "+N" heal; an offensive poison potion shows
## a poison "-N" on the enemy it's thrown at. No-op (and clears) when the hovered square isn't a legal
## equip target. Host / single-player only (the hover dispatch already excludes viewers).
func _update_gear_hover_preview(creature: TCGCardInstance) -> void:
	_clear_hover_damage_preview()
	if _attack_arrows_overlay == null or _selected_card == null or creature == null:
		return
	if not creature.is_alive() or creature.gear_equipped_this_turn or creature.is_untargetable():
		return
	var gear_def: CardDefinition = _selected_card.definition
	var ga: CardAbility = gear_def.get_gear_ability()
	var is_poison_potion: bool = gear_def.subclass.to_lower() == "potion" \
		and ga != null and ga.element == Constants.ElementType.POISON
	# Gear equips onto the player's own creatures; only an offensive poison potion may target an enemy
	# (mirrors _highlight_equip_targets / the equip click handler).
	if not creature.controller_is_player and not is_poison_potion:
		return

	var origin: Vector2 = _game_board.get_identity_global_center(true)
	var to_pos: Vector2 = _game_board.get_card_global_center(creature)
	if origin == Vector2.ZERO or to_pos == Vector2.ZERO:
		return

	var tracer_element: Constants.ElementType = Constants.ElementType.HEAL
	var segments: Array[Dictionary] = []
	if is_poison_potion:
		# Offensive consumable: poison-coloured "-N" for the stacks it applies to the target.
		tracer_element = Constants.ElementType.POISON
		var stacks: int = ga.damage_modifier if ga != null else 0
		if stacks > 0:
			segments.append({"text": "-%d" % stacks, "color": _get_floating_text_color(Constants.ElementType.POISON)})
	else:
		# Stat buffs come straight off the gear's Stats section (+ any gear-ability health_modifier).
		var buff_list: Array = _gear_buff_list(gear_def)
		# A spell-damage potion grants its damage_modifier only while the holder attacks with the
		# SPELL type — mirror that gate (see TCGCardInstance.get_effective_attack) so the preview
		# only promises the +N when the target is actually a spell attacker in its active stance.
		if ga != null and ga.attack_type == Constants.AttackType.SPELL and ga.damage_modifier > 0 \
				and creature.get_active_attack_type() == Constants.AttackType.SPELL:
			buff_list.append({"stat": "attack", "amount": ga.damage_modifier})
		segments = _buff_preview_segments(buff_list)
		# A MAX_HEAL consumable heals on equip (CHEF_MASTERY doubles it) — show a green "+N".
		if ga != null and ga.keyword == &"MAX_HEAL" and ga.damage_modifier > 0:
			var heal_amt: int = ga.damage_modifier
			if creature.has_keyword(&"CHEF_MASTERY"):
				heal_amt *= 2
			segments.append({"text": "+%d" % heal_amt, "color": Color("#44FF44")})

	var arrows: Array[Dictionary] = [
		{"from_global": origin, "to_global": to_pos, "damage": 0, "element": tracer_element}]
	_attack_arrows_overlay.set_preview_arrows(arrows)
	if _floating_combat_text != null and not segments.is_empty():
		var number_entries: Array[Dictionary] = [{"global_pos": to_pos, "segments": segments}]
		_floating_combat_text.set_preview_text(number_entries)

## The stat buffs a gear card grants its holder, drawn from the gear's Stats section plus any
## health_modifier on its gear ability (the same sources _apply_gear_stat_bonuses uses). Each entry
## is { stat, amount } for _buff_preview_segments; only non-zero stats are listed.
func _gear_buff_list(gear_def: CardDefinition) -> Array:
	var list: Array = []
	if gear_def.attack != 0:
		list.append({"stat": "attack", "amount": gear_def.attack})
	if gear_def.defense != 0:
		list.append({"stat": "defense", "amount": gear_def.defense})
	if gear_def.speed != 0:
		list.append({"stat": "speed", "amount": gear_def.speed})
	var hp_gain: int = gear_def.hp
	var ga: CardAbility = gear_def.get_gear_ability()
	if ga != null and ga.health_modifier != 0:
		hp_gain += ga.health_modifier
	if hp_gain != 0:
		list.append({"stat": "hp", "amount": hp_gain})
	return list

func _on_hand_hovered(hand_index: int) -> void:
	if is_viewer:
		if hand_index >= 0 and hand_index < _viewer_hand_cards.size() and _card_preview != null:
			_card_preview.queue_preview(_viewer_hand_cards[hand_index], _hand_area.get_card_global_position(hand_index), true)
		return
	if match_manager == null or match_manager.board_state == null:
		return
	var hand: Array[TCGCardInstance] = match_manager.board_state.get_hand(true)
	if hand_index >= 0 and hand_index < hand.size():
		var card_pos: Vector2 = _hand_area.get_card_global_position(hand_index)
		_card_preview.queue_preview(hand[hand_index], card_pos, true)

func _on_hand_hover_exited() -> void:
	_card_preview.hide_preview()

# ---------------------------------------------------------------------------
# Button handlers
# ---------------------------------------------------------------------------

func _on_end_phase_pressed() -> void:
	if is_viewer:
		_viewer_on_end_phase_pressed()
		return
	match interaction_state:
		InteractionState.PLAY_IDLE, InteractionState.PLAY_CARD_SELECTED, \
		InteractionState.PLAY_CHOOSING_SLOT, InteractionState.PLAY_CHOOSING_TARGET:
			_cancel_current_selection()
			interaction_state = InteractionState.WAITING
			match_manager.request_end_play_phase()
		InteractionState.COMBAT_IDLE, InteractionState.COMBAT_ATTACKER_SELECTED:
			var remaining: Array[TCGCardInstance] = _get_remaining_attackers()
			if remaining.is_empty():
				# No remaining attacks — end combat immediately
				selected_attacker = null
				_game_board.clear_all_highlights()
				interaction_state = InteractionState.WAITING
				match_manager.request_skip_combat()
			else:
				# Check if enemy creatures still exist — if so, skip combat entirely
				# (player forfeits remaining attacks rather than bypass creatures for HP damage)
				var has_creature_targets: bool = false
				for attacker: TCGCardInstance in remaining:
					if not match_manager.board_state.get_valid_targets(attacker, true).is_empty():
						has_creature_targets = true
						break
				if has_creature_targets:
					_cancel_current_selection()
					interaction_state = InteractionState.WAITING
					match_manager.request_skip_combat()
				else:
					# Enemy board is empty — resolve direct attacks immediately (single click).
					# HEAL-element attackers are excluded: they either already used their heal
					# turns or the player is forfeiting them by pressing End Phase.
					_cancel_current_selection()
					var direct_attackers: Array[TCGCardInstance] = []
					for creature: TCGCardInstance in remaining:
						if creature.get_active_element() != Constants.ElementType.HEAL:
							direct_attackers.append(creature)
					_attack_toggles.clear()
					for creature: TCGCardInstance in direct_attackers:
						if creature.is_alive():
							_attack_toggles[creature] = true
					_resolve_sequential_attacks()
		InteractionState.COMBAT_ARROW_PREVIEW:
			# Lock in attack selection and resolve sequentially
			_resolve_sequential_attacks()

func _on_exit_requested() -> void:
	# A viewer (guest / spectator) has no local match to forfeit, but still confirms before leaving
	# so an accidental click on the exit button doesn't drop them out of the live match — mirroring
	# the host's quit confirmation.
	if is_viewer:
		_show_viewer_quit_confirmation()
		return
	# If the match has already concluded (the post-game screen is up), there is no
	# active game to abandon — exit straight back to the menu.
	if _post_game != null and _post_game.visible:
		match_finished.emit("exit", "back")
		return
	# Otherwise confirm before quitting an in-progress match.
	_show_quit_confirmation()

## Builds (once) and pops up a confirmation dialog before a guest/spectator leaves the LAN match.
func _show_viewer_quit_confirmation() -> void:
	if _quit_confirm == null:
		_quit_confirm = StyledConfirmDialog.new()
		var msg: String = "Are you sure you want to stop spectating and leave the match?" if is_spectator \
			else "Are you sure you want to leave the current match?\nLeaving forfeits the game."
		_quit_confirm.setup("Leave Match", msg, "Leave", "Keep Watching" if is_spectator else "Keep Playing")
		# Stay interactive even if a parent layer pauses the scene tree.
		_quit_confirm.process_mode = Node.PROCESS_MODE_ALWAYS
		_quit_confirm.confirmed.connect(func() -> void: match_finished.emit("exit", "back"))
		add_child(_quit_confirm)
	_quit_confirm.popup()

## Builds (once) and pops up a confirmation dialog before abandoning an active match.
func _show_quit_confirmation() -> void:
	if _quit_confirm == null:
		_quit_confirm = StyledConfirmDialog.new()
		# Quitting an in-progress Campaign match counts as a defeat and charges the same doubloon
		# loss penalty a played-out loss would — warn the player so the cost isn't a surprise.
		var msg: String = "Are you sure you want to quit the current game?\nQuitting counts as a defeat — you'll lose doubloons as a loss penalty." if is_campaign_mode \
			else "Are you sure you want to quit the current game?\nYour progress in this match will be lost."
		_quit_confirm.setup("Quit Match", msg, "Quit", "Keep Playing")
		# Stay interactive even if a parent layer pauses the scene tree.
		_quit_confirm.process_mode = Node.PROCESS_MODE_ALWAYS
		# "forfeit" (not "exit") so the host can score abandoning an in-progress match as a
		# loss — distinct from exiting the post-game screen of an already-resolved match.
		_quit_confirm.confirmed.connect(func() -> void: match_finished.emit("forfeit", "back"))
		add_child(_quit_confirm)
	_quit_confirm.popup()

func _toggle_hand() -> void:
	_hand_expanded = not _hand_expanded
	if _hand_expanded:
		var hand_height: float = get_viewport_rect().size.y * HAND_PANEL_HEIGHT_RATIO
		_hand_panel.offset_top = -(BOTTOM_BAR_HEIGHT + hand_height)
		_hand_panel.offset_bottom = -BOTTOM_BAR_HEIGHT
		_hand_panel.custom_minimum_size.y = hand_height
		_hand_panel.visible = true
		_hand_panel.modulate.a = 0.0
		var tween: Tween = create_tween()
		tween.tween_property(_hand_panel, "modulate:a", 1.0, 0.15)
		_bottom_bar.update_hand_toggle_text(true)
	else:
		var tween: Tween = create_tween()
		tween.tween_property(_hand_panel, "modulate:a", 0.0, 0.15)
		tween.tween_callback(func() -> void:
			_hand_panel.visible = false
			_hand_panel.custom_minimum_size.y = 0
		)
		_bottom_bar.update_hand_toggle_text(false)

# ---------------------------------------------------------------------------
# Post-game actions
# ---------------------------------------------------------------------------

func _on_play_again() -> void:
	match_finished.emit("done", "play_again")

func _on_change_guild() -> void:
	match_finished.emit("done", "change_guild")

func _on_back_to_menu() -> void:
	match_finished.emit("done", "back")

## "Proceed to Next Match" on a mid-gauntlet Tournament win — the host launches the next leg.
func _on_proceed_to_next_match() -> void:
	match_finished.emit("done", "proceed")

# ---------------------------------------------------------------------------
# Parry / reflect visual tracers
# ---------------------------------------------------------------------------

func _on_parry_resolved(defender: TCGCardInstance, attacker: TCGCardInstance, damage: int, element: Constants.ElementType) -> void:
	_fire_delayed_tracer(defender, attacker, damage, element, 0.3)

## Fires a reverse parry arrow tracer after a delay, offset perpendicular to the attack arrow
## so it runs parallel without overlapping.
func _fire_delayed_tracer(from_creature: TCGCardInstance, to_creature: TCGCardInstance, damage: int, element: Constants.ElementType, delay: float) -> void:
	await get_tree().create_timer(delay).timeout
	if _attack_arrows_overlay == null:
		return
	var from_pos: Vector2 = _game_board.get_card_global_center(from_creature)
	var to_pos: Vector2 = _game_board.get_card_global_center(to_creature)
	if from_pos != Vector2.ZERO and to_pos != Vector2.ZERO:
		# The parry arrow travels defender→attacker (opposite of the original attack).
		# Offset perpendicular to the arrow direction so both arrows run side by side.
		var direction: Vector2 = (to_pos - from_pos).normalized()
		var perpendicular: Vector2 = Vector2(-direction.y, direction.x)
		var offset: Vector2 = perpendicular * 20.0
		_attack_arrows_overlay.add_flash_arrow(from_pos, to_pos, damage, element, offset)

# ---------------------------------------------------------------------------
# Sandbox dev mode — command dispatch + debug menus
# ---------------------------------------------------------------------------

## Dispatches a dev-console command typed into the combat log. Unknown commands are echoed back as a
## warning so a developer sees the input was received.
func _on_dev_command(command: String) -> void:
	match command.strip_edges().to_lower():
		"sandbox":
			_toggle_sandbox_mode()
		_:
			_combat_log.add_event("DEBUG: unknown command \"%s\"" % command, "warning", "debug")

## Toggles sandbox mode for this match. Gated: Dev Tools must be on, and it is never allowed on a
## multiplayer client (a guest / spectator viewer) — the host runs a real match so it's fine there.
func _toggle_sandbox_mode() -> void:
	if not DevTools.is_button_visible():
		_combat_log.add_event("DEBUG: sandbox requires Dev Tools to be enabled (Mods → Dev Tools)", "warning", "debug")
		return
	if is_viewer:
		_combat_log.add_event("DEBUG: sandbox is unavailable on a multiplayer client", "warning", "debug")
		return
	sandbox_mode = not sandbox_mode
	if sandbox_mode:
		_ensure_sandbox_menus()
		_suppress_rewards_for_sandbox()
		_combat_log.add_event(
			"DEBUG: Sandbox ON — Ctrl+Click: a creature slot to spawn/edit, your deck to add to hand, "
			+ "a graveyard to resurrect, your face to edit the player square, the enemy face to toggle AI",
			"warning", "debug")
	else:
		_close_debug_menus()
		_combat_log.add_event("DEBUG: Sandbox OFF", "warning", "debug")

## Once sandbox is engaged, this match must not pay out or record stats (mirroring the old dedicated
## Sandbox mode) so the dev tool can't farm doubloons or pollute lifetime stats. The effect sticks
## for the rest of the match even if sandbox is later toggled back off.
func _suppress_rewards_for_sandbox() -> void:
	if _sandbox_used:
		return
	_sandbox_used = true
	reward_provider = Callable()
	is_campaign_mode = false
	tournament_active = false

## Builds the debug overlays the first time sandbox is enabled (deferred so an ordinary match never
## pays the cost — the spawn / hand-add card browsers are themselves built lazily on first open).
func _ensure_sandbox_menus() -> void:
	if _debug_bg_catcher != null:
		return

	_debug_bg_catcher = ColorRect.new()
	_debug_bg_catcher.color = Color(0, 0, 0, 0.3)
	_debug_bg_catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	_debug_bg_catcher.visible = false
	_debug_bg_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	_debug_bg_catcher.gui_input.connect(_on_debug_bg_catcher_input)
	add_child(_debug_bg_catcher)

	_debug_spawn_menu = _DebugSpawnMenu.new()
	_debug_spawn_menu.visible = false
	_debug_spawn_menu.creature_spawn_requested.connect(_on_debug_spawn_requested)
	_debug_spawn_menu.closed.connect(_close_debug_menus)
	add_child(_debug_spawn_menu)

	_debug_creature_editor = _DebugCreatureEditor.new()
	_debug_creature_editor.visible = false
	_debug_creature_editor.creature_edited.connect(_on_creature_edited)
	_debug_creature_editor.creature_destroyed.connect(_on_creature_destroyed)
	_debug_creature_editor.closed.connect(_close_debug_menus)
	add_child(_debug_creature_editor)

	_debug_hand_add_menu = _DebugHandAddMenu.new()
	_debug_hand_add_menu.visible = false
	_debug_hand_add_menu.card_to_hand_requested.connect(_on_debug_hand_add_requested)
	_debug_hand_add_menu.closed.connect(_close_debug_menus)
	add_child(_debug_hand_add_menu)

	_debug_player_editor = _DebugPlayerEditor.new()
	_debug_player_editor.visible = false
	_debug_player_editor.player_edited.connect(_on_player_edited)
	_debug_player_editor.profile_picture_chosen.connect(_on_player_profile_chosen)
	_debug_player_editor.closed.connect(_close_debug_menus)
	add_child(_debug_player_editor)

func _open_debug_menu_for_slot(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	var creature: TCGCardInstance = _get_creature_at(slot_index, is_front_row, is_player)
	if creature == null:
		_show_debug_spawn_menu(slot_index, is_front_row, is_player)
	else:
		_show_debug_creature_editor(creature)

func _show_debug_spawn_menu(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	debug_menu_open = true
	_debug_bg_catcher.visible = true
	_debug_spawn_menu.open_for_slot(slot_index, is_front_row, is_player)

func _show_debug_creature_editor(creature: TCGCardInstance) -> void:
	debug_menu_open = true
	_debug_bg_catcher.visible = true
	_debug_creature_editor.open_for_creature(creature)

func _show_debug_hand_add_menu() -> void:
	_ensure_sandbox_menus()
	debug_menu_open = true
	_debug_bg_catcher.visible = true
	_debug_hand_add_menu.open()

## Sandbox: edit the player's identity square (name, profile picture, current & max HP).
func _show_debug_player_editor() -> void:
	_ensure_sandbox_menus()
	debug_menu_open = true
	_debug_bg_catcher.visible = true
	var current_name: String = _game_board.get_side_name(true)
	var current_hp: int = match_manager.board_state.get_hp(true)
	var max_hp: int = match_manager.board_state.get_max_hp(true)
	_debug_player_editor.open_for_player(current_name, current_hp, max_hp)

## Sandbox: the enriched graveyard viewer. Lists every card in the clicked graveyard and adds
## the Necromancy / Regrowth resurrect buttons on top (which side it respawns to is remembered
## in _conjure_source_is_player).
func _show_sandbox_graveyard_menu(is_player: bool) -> void:
	if match_manager == null or match_manager.board_state == null:
		return
	var card_defs: Array[CardDefinition] = []
	for card: TCGCardInstance in match_manager.board_state.get_graveyard(is_player):
		card_defs.append(card.definition)
	_conjure_source_is_player = is_player
	_graveyard_action_is_recycle = false
	_conjure_bg_catcher.visible = true
	_conjure_menu.open_for_sandbox(card_defs, is_player)

func _on_debug_bg_catcher_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var popup: Control = null
		if _debug_spawn_menu.visible:
			popup = _debug_spawn_menu
		elif _debug_creature_editor.visible:
			popup = _debug_creature_editor
		elif _debug_hand_add_menu.visible:
			popup = _debug_hand_add_menu
		elif _debug_player_editor.visible:
			popup = _debug_player_editor
		if popup == null or not popup.get_global_rect().has_point(event.global_position):
			_close_debug_menus()
			accept_event()

func _close_debug_menus() -> void:
	debug_menu_open = false
	if _debug_bg_catcher != null:
		_debug_bg_catcher.visible = false
	if _debug_spawn_menu != null:
		_debug_spawn_menu.visible = false
	if _debug_creature_editor != null:
		_debug_creature_editor.visible = false
	if _debug_hand_add_menu != null:
		_debug_hand_add_menu.visible = false
	if _debug_player_editor != null:
		_debug_player_editor.visible = false

func _on_debug_spawn_requested(card_def: CardDefinition, slot: int, is_front: bool, is_player: bool) -> void:
	var instance: TCGCardInstance = TCGCardInstance.create_from_definition(card_def, is_player)
	instance.creature_state = Constants.CreatureState.AWAKE
	instance.turns_until_active = 0

	var row: Constants.BoardRow = Constants.BoardRow.FRONT if is_front else Constants.BoardRow.BACK
	var placed: bool = match_manager.board_state.place_creature(instance, row, slot, is_player)
	if not placed:
		_combat_log.add_event("DEBUG: Cannot spawn there — slot occupied or invalid", "warning", "debug")
		return

	_game_board.refresh_full_board()
	_combat_log.add_event("DEBUG: Spawned %s at %s row slot %d" % [
		_cdef(card_def), "front" if is_front else "back", slot], "warning", "debug")
	_close_debug_menus()

func _on_debug_hand_add_requested(card_def: CardDefinition) -> void:
	var instance: TCGCardInstance = TCGCardInstance.create_from_definition(card_def, true)
	match_manager.board_state.get_hand(true).append(instance)
	# refresh_full_board() repaints slots/identity/deck counts but NOT the hand — the hand is a
	# separate area. Without _refresh_hand() the card lands in the data but never shows on screen,
	# so the sandbox add appears to do nothing.
	_refresh_hand()
	_game_board.refresh_full_board()
	_combat_log.add_event("DEBUG: Added %s to hand" % _cdef(card_def), "warning", "debug")
	_close_debug_menus()

## Sandbox player editor: apply the edited name and HP to the player's identity square.
## The profile picture is applied live as it's picked (see _on_player_profile_chosen), so the
## menu stays open while the player tweaks the rest. The Apply button closes the menu.
func _on_player_edited(new_name: String, current_hp: int, max_hp: int) -> void:
	max_hp = maxi(max_hp, 1)
	current_hp = clampi(current_hp, 0, max_hp)
	match_manager.board_state.set_max_hp(true, max_hp)
	match_manager.board_state.set_hp(true, current_hp)
	if new_name.strip_edges() != "":
		_game_board.set_side_identity(true, new_name, &"")
	_game_board.refresh_full_board()
	_combat_log.add_event("DEBUG: Player square updated (%d/%d HP)" % [current_hp, max_hp], "warning", "debug")
	_close_debug_menus()

## Sandbox player editor: a profile-picture card was picked — apply its art to the player square
## immediately, leaving the editor open for further tweaks.
func _on_player_profile_chosen(card_def: CardDefinition) -> void:
	_game_board.set_side_identity(true, "", card_def.id)

## Sandbox: resurrect the chosen graveyard card back onto its graveyard's side of the board, as
## Undead (Necromancy) or Living (Regrowth). Removes the matching instance from that graveyard and
## spawns a fresh, awake copy in the first empty slot of the correct row (Icons → back, Minions →
## front). Gear / Specials can't be resurrected as creatures.
func _on_sandbox_resurrect(card_def: CardDefinition, as_undead: bool) -> void:
	if match_manager == null or match_manager.board_state == null:
		return
	var board: TCGBoardState = match_manager.board_state
	var side_is_player: bool = _conjure_source_is_player
	var cc: Constants.CardClass = card_def.card_class
	if cc != Constants.CardClass.ICON and cc != Constants.CardClass.MINION:
		_combat_log.add_event("DEBUG: Only Icons and Minions can be resurrected", "warning", "debug")
		return
	var row: Constants.BoardRow = Constants.BoardRow.FRONT if cc == Constants.CardClass.MINION else Constants.BoardRow.BACK
	var slot: int = board.get_first_empty_slot(side_is_player, row)
	if slot < 0:
		_combat_log.add_event("DEBUG: No empty %s slot to resurrect into" % ("front" if row == Constants.BoardRow.FRONT else "back"), "warning", "debug")
		return

	# Pull the matching instance out of that graveyard (defensive: skip if it's already gone).
	var graveyard: Array[TCGCardInstance] = board.get_graveyard(side_is_player)
	var found: int = -1
	for i: int in range(graveyard.size()):
		if graveyard[i].definition.id == card_def.id:
			found = i
			break
	if found >= 0:
		graveyard.remove_at(found)

	var inst: TCGCardInstance = TCGCardInstance.create_from_definition(card_def, side_is_player)
	# Flag the override so is_undead() / get_effective_living_type() honor the raised state — without
	# this, both fall back to the definition's living type and a Living creature raised via Necromancy
	# stays Living.
	inst._living_type_overridden = true
	inst.current_living_type = Constants.LivingType.UNDEAD if as_undead else Constants.LivingType.LIVING
	inst.creature_state = Constants.CreatureState.AWAKE
	inst.turns_until_active = 0
	if not board.place_creature(inst, row, slot, side_is_player):
		_combat_log.add_event("DEBUG: Couldn't place the resurrected creature", "warning", "debug")
		return

	var who: String = "your" if side_is_player else "the opponent's"
	var verb: String = "Necromancy (Undead)" if as_undead else "Regrowth (Living)"
	_combat_log.add_event("DEBUG: %s — raised %s on %s side" % [verb, _cdef(card_def), who], "warning", "debug")
	_close_conjure_menu()
	_game_board.refresh_full_board()

func _on_creature_edited() -> void:
	_game_board.refresh_full_board()
	_close_debug_menus()

func _on_creature_destroyed(creature: TCGCardInstance) -> void:
	match_manager.board_state.move_to_graveyard(creature)
	_game_board.refresh_full_board()
	_combat_log.add_event("DEBUG: Destroyed %s" % _cname(creature), "warning", "debug")
	_close_debug_menus()

## Lays a sandbox card-browser popup out as a left filter column (20%) + the card grid (80%),
## mirroring the deck builder's side-filter layout: the wide top filter bar wasted vertical space,
## so it is lifted into a narrow, scrollable left column as a vertical stack while the card grid
## fills the rest. Inserts a content HBox just above `trailing` in `root`, then reparents the
## browser's own filter bar into the left column. `browser` must already be seeded (set_card_source)
## — adding it to the tree here triggers its _ready, which builds the filter bar this lifts out.
static func _install_side_filter_layout(root: VBoxContainer, browser: CardBrowserController, trailing: Control) -> void:
	var content := HBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 10)
	root.add_child(content)
	root.move_child(content, trailing.get_index())  # slot the content row in just above `trailing`

	# Left 20% filter column — a scroll so the vertical filter stack never overflows the popup.
	var filter_scroll := ScrollContainer.new()
	filter_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	filter_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	filter_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filter_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	filter_scroll.size_flags_stretch_ratio = 0.2
	content.add_child(filter_scroll)

	# The browser (card grid) fills the remaining 80%. Adding it to the tree builds its filter bar.
	browser.size_flags_stretch_ratio = 0.8
	content.add_child(browser)

	# Lift the browser's own filter bar into the left column, switched to a vertical stack.
	browser.set_filter_bar_vertical(true)
	var bar: Control = browser.get_filter_bar_container()
	if bar != null:
		var bar_parent: Node = bar.get_parent()
		if bar_parent != null:
			bar_parent.remove_child(bar)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		filter_scroll.add_child(bar)

# ---------------------------------------------------------------------------
# Inner class: Conjure Minion select menu
# ---------------------------------------------------------------------------

## Modal popup that lists the cards in a chosen graveyard. It has two modes:
##   • RESURRECT — opened when a GRAVE_ROB attacker (e.g. Conjurer Michael) "attacks" a graveyard;
##     lists only the conjurable minions and picking one resurrects it.
##   • VIEW — opened by simply clicking a graveyard at any other time; lists every card in it as a
##     read-only inspection view where clicking a card does nothing.
## Reuses CardBrowserController for the card grid, seeded via set_card_source — so it never
## instantiates the full 400+ card catalogue. A Back button closes the menu (in RESURRECT mode
## without spending the attack, letting Michael switch and attack normally instead).
class _ConjureSelectMenu extends PanelContainer:
	signal creature_chosen(card_def: CardDefinition)
	signal back_pressed
	## Re-emitted from the embedded browser so the parent controller can drive a full-viewport
	## preview overlay (positioned in viewport space, never clipped) instead of one nested here.
	signal card_hovered(card_instance: TCGCardInstance, hand_card: HandCard)
	signal card_hover_exited
	## Sandbox enriched-viewer resurrection of the selected card: as_undead=true → Necromancy,
	## false → Regrowth (Living).
	signal resurrect_requested(card_def: CardDefinition, as_undead: bool)

	var _card_browser: CardBrowserController = null
	var _vbox: VBoxContainer = null
	var _back_btn: Button = null
	var _empty_label: Label = null
	var _title_label: Label = null
	var _pending_defs: Array[CardDefinition] = []
	## When true the popup is a read-only graveyard view: clicking a card does nothing.
	var _view_only: bool = false
	## Sandbox enriched viewer: clicking a card selects it (rather than resolving) and the
	## Necromancy / Regrowth buttons resurrect that selection.
	var _sandbox_mode_view: bool = false
	var _selected_def: CardDefinition = null
	var _button_row: HBoxContainer = null
	var _necro_btn: Button = null
	var _regrow_btn: Button = null
	var _selected_label: Label = null

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		_apply_style()
		_build_layout()

	func _apply_style() -> void:
		# Shared framed-popup look, but with the undead-purple border that matches the conjure
		# highlight (the sandbox spawn/hand/player popups use the gold default).
		MenuStyle.apply_popup_panel(self, Color(0.6, 0.2, 0.9, 0.85))

	func _build_layout() -> void:
		set_anchors_preset(Control.PRESET_CENTER)

		_vbox = VBoxContainer.new()
		_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_vbox.add_theme_constant_override("separation", 6)
		add_child(_vbox)

		_title_label = Label.new()
		_title_label.text = "Conjure Minion — choose a creature to raise"
		_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_title_label.add_theme_font_size_override("font_size", 15)
		_title_label.add_theme_color_override("font_color", Color(0.78, 0.55, 0.95))
		_vbox.add_child(_title_label)

		# Sandbox enriched-viewer action row: resurrect the selected card as Undead or Living.
		# Hidden in every non-sandbox mode (RESURRECT / RECYCLE / VIEW).
		_button_row = HBoxContainer.new()
		_button_row.alignment = BoxContainer.ALIGNMENT_CENTER
		_button_row.add_theme_constant_override("separation", 10)
		_button_row.visible = false
		_vbox.add_child(_button_row)

		# The buttons are enabled only while a creature is selected (see _update_sandbox_buttons),
		# so _selected_def is guaranteed non-null when either fires.
		_necro_btn = Button.new()
		_necro_btn.text = "↑ Necromancy (raise Undead)"
		_necro_btn.disabled = true
		_necro_btn.pressed.connect(func() -> void: resurrect_requested.emit(_selected_def, true))
		_button_row.add_child(_necro_btn)

		_regrow_btn = Button.new()
		_regrow_btn.text = "↑ Regrowth (raise Living)"
		_regrow_btn.disabled = true
		_regrow_btn.pressed.connect(func() -> void: resurrect_requested.emit(_selected_def, false))
		_button_row.add_child(_regrow_btn)

		_selected_label = Label.new()
		_selected_label.text = "Select a card to resurrect"
		_selected_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_selected_label.add_theme_font_size_override("font_size", 12)
		_selected_label.add_theme_color_override("font_color", Color(0.75, 0.75, 0.8))
		_selected_label.visible = false
		_vbox.add_child(_selected_label)

		# Shown when the graveyard somehow has no cards (defensive — the menu is normally only
		# opened when at least one exists).
		_empty_label = Label.new()
		_empty_label.text = "No minions to raise."
		_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_empty_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
		_empty_label.visible = false
		_vbox.add_child(_empty_label)

		# Back button stays last in the VBox; the browser is inserted above it on first open.
		_back_btn = Button.new()
		_back_btn.text = "← Back (keep attack)"
		_back_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_back_btn.pressed.connect(func() -> void: back_pressed.emit())
		_vbox.add_child(_back_btn)

	## RESURRECT mode: (re)builds the browser seeded with the graveyard's conjurable minions, then
	## shows the menu centered. defs holds the CardDefinitions of every minion in the graveyard.
	func open_for_graveyard(defs: Array[CardDefinition], _source_is_player: bool) -> void:
		_view_only = false
		_sandbox_mode_view = false
		_title_label.text = "Conjure Minion — choose a creature to raise"
		_empty_label.text = "No minions to raise."
		_back_btn.text = "← Back (keep attack)"
		_show_with_defs(defs)

	## RECYCLE mode: (re)builds the browser seeded with the graveyard's recyclable cards, then shows
	## the menu centered. include_special distinguishes the stronger Re-use (gear + special) from the
	## plain Recycle (gear only) in the title text. defs holds every recyclable CardDefinition.
	func open_for_recycle(defs: Array[CardDefinition], _source_is_player: bool, include_special: bool = false) -> void:
		_view_only = false
		_sandbox_mode_view = false
		var verb: String = "Re-use" if include_special else "Recycle"
		_title_label.text = "%s — choose a card to return to hand" % verb
		_empty_label.text = "No cards to %s." % verb.to_lower()
		_back_btn.text = "← Back (keep attack)"
		_show_with_defs(defs)

	## VIEW mode: (re)builds the browser with every card in the graveyard for read-only inspection,
	## then shows the menu centered. Clicking a card does nothing in this mode.
	func open_for_view(defs: Array[CardDefinition], _source_is_player: bool) -> void:
		_view_only = true
		_sandbox_mode_view = false
		_title_label.text = "Graveyard — %d card%s" % [defs.size(), "" if defs.size() == 1 else "s"]
		_empty_label.text = "Graveyard is empty."
		_back_btn.text = "← Close"
		_show_with_defs(defs)

	## SANDBOX mode: every card in the graveyard, with the Necromancy / Regrowth resurrect buttons
	## active. Clicking a card selects it; the buttons resurrect that selection.
	func open_for_sandbox(defs: Array[CardDefinition], _source_is_player: bool) -> void:
		_view_only = false
		_sandbox_mode_view = true
		_selected_def = null
		_title_label.text = "Graveyard (Sandbox) — pick a card, then resurrect it"
		_empty_label.text = "Graveyard is empty."
		_back_btn.text = "← Close"
		_update_sandbox_buttons()
		_show_with_defs(defs)

	## Shared open path: seeds the browser with defs and centers the menu over the viewport.
	func _show_with_defs(defs: Array[CardDefinition]) -> void:
		_pending_defs = defs
		_empty_label.visible = defs.is_empty()
		# The resurrect action row + its hint label belong to the sandbox viewer only.
		_button_row.visible = _sandbox_mode_view and not defs.is_empty()
		_selected_label.visible = _sandbox_mode_view and not defs.is_empty()
		if _card_browser == null:
			_ensure_browser()  # builds from _pending_defs (set before the browser enters the tree)
		else:
			_card_browser.set_card_source(defs)
		if _card_browser != null:
			_card_browser.visible = not defs.is_empty()

		var vp_size: Vector2 = get_viewport_rect().size
		custom_minimum_size = Vector2(vp_size.x * 0.55, vp_size.y * 0.65)
		size = custom_minimum_size
		position = (vp_size - size) * 0.5
		visible = true

	func _ensure_browser() -> void:
		if _card_browser != null:
			return
		var browser_scene: PackedScene = preload("res://icons_tcg/ui/card_browser.tscn")
		_card_browser = browser_scene.instantiate()
		# Seed the source BEFORE the browser enters the tree so its pool builds from just these
		# cards instead of the full catalogue.
		_card_browser.set_card_source(_pending_defs)
		# Suppress the browser's own nested floating preview (it would be positioned relative to
		# this centered menu and clip off-screen). The hover is re-emitted instead so the parent
		# controller drives a full-viewport preview. Must be set before the browser enters the tree.
		_card_browser.set_owns_hover_preview(false)
		_card_browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_card_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_card_browser.card_selected.connect(_on_browser_card_selected)
		_card_browser.card_hovered.connect(func(ci: TCGCardInstance, hc: HandCard) -> void: card_hovered.emit(ci, hc))
		_card_browser.card_hover_exited.connect(func() -> void: card_hover_exited.emit())
		_vbox.add_child(_card_browser)
		_vbox.move_child(_card_browser, _back_btn.get_index())  # keep Back button last
		_card_browser.set_compact_mode(true)
		_card_browser.set_filter_bar_visible(false)  # filtering a handful of cards is pointless

	func _on_browser_card_selected(card_def: CardDefinition) -> void:
		if _sandbox_mode_view:
			# Sandbox viewer: clicking selects the card for the resurrect buttons (it doesn't
			# resolve anything by itself).
			_selected_def = card_def
			_update_sandbox_buttons()
			return
		if _view_only:
			return  # read-only inspection view — clicking a card does nothing
		creature_chosen.emit(card_def)

	## Sandbox viewer: enable / disable the resurrect buttons and refresh the selection hint to match
	## the currently picked card. Gear / Specials can't be raised as creatures, so the buttons stay
	## disabled for them.
	func _update_sandbox_buttons() -> void:
		if _necro_btn == null or _regrow_btn == null:
			return
		var is_creature: bool = _selected_def != null and (
			_selected_def.card_class == Constants.CardClass.ICON
			or _selected_def.card_class == Constants.CardClass.MINION)
		_necro_btn.disabled = not is_creature
		_regrow_btn.disabled = not is_creature
		if _selected_def == null:
			_selected_label.text = "Select a card to resurrect"
		elif is_creature:
			_selected_label.text = "Selected: %s" % _selected_def.card_name
		else:
			_selected_label.text = "%s can't be resurrected (not a creature)" % _selected_def.card_name

# ---------------------------------------------------------------------------
# Sandbox inner class: Debug Spawn Menu
# ---------------------------------------------------------------------------

class _DebugSpawnMenu extends PanelContainer:
	signal creature_spawn_requested(card_def: CardDefinition, slot: int, is_front: bool, is_player: bool)
	signal closed

	var _target_slot: int = -1
	var _target_is_front: bool = true
	var _target_is_player: bool = true
	var _card_browser: CardBrowserController = null
	var _vbox: VBoxContainer = null
	var _close_btn: Button = null

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		_apply_debug_style()
		_build_layout()

	func _apply_debug_style() -> void:
		MenuStyle.apply_popup_panel(self)

	func _build_layout() -> void:
		set_anchors_preset(Control.PRESET_CENTER)

		_vbox = VBoxContainer.new()
		_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_vbox.add_theme_constant_override("separation", 6)
		add_child(_vbox)

		# Title
		var title := Label.new()
		title.text = "Debug Spawn Menu"
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.add_theme_font_size_override("font_size", 14)
		title.add_theme_color_override("font_color", Color(0.8, 0.6, 0.0))
		_vbox.add_child(title)

		# Close button. The card browser (~395 card nodes) is built lazily on first
		# open so a sandbox match doesn't pay that cost up front — see _ensure_browser.
		_close_btn = Button.new()
		_close_btn.text = "Close"
		_close_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
		_close_btn.pressed.connect(func() -> void: closed.emit())
		_vbox.add_child(_close_btn)

	## Builds the card browser the first time the menu is opened. Instantiating the
	## full card grid is expensive, so it is deferred until actually needed. The source is
	## restricted to creatures (Icons + Minions) — board slots can't hold Gear or Specials.
	## The browser's filter bar is lifted into a narrow left column (see _install_side_filter_layout).
	func _ensure_browser() -> void:
		if _card_browser != null:
			return
		var browser_scene: PackedScene = preload("res://icons_tcg/ui/card_browser.tscn")
		_card_browser = browser_scene.instantiate()
		# Seed BEFORE entering the tree so the pool builds from just the creatures.
		_card_browser.set_card_source(_creature_card_defs())
		_card_browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_card_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_card_browser.card_selected.connect(_on_browser_card_selected)
		CardBattleController._install_side_filter_layout(_vbox, _card_browser, _close_btn)
		_card_browser.set_compact_mode(true)

	## Every Icon / Minion in the catalogue — the only card classes a board slot can hold.
	func _creature_card_defs() -> Array:
		var out: Array[CardDefinition] = []
		for c: CardDefinition in CardDatabase.get_all_cards():
			if c.card_class == Constants.CardClass.ICON or c.card_class == Constants.CardClass.MINION:
				out.append(c)
		return out

	func open_for_slot(slot_index: int, is_front_row: bool, is_player: bool) -> void:
		_ensure_browser()
		_target_slot = slot_index
		_target_is_front = is_front_row
		_target_is_player = is_player

		# Large centered popup (most of the screen, but not all) — room for the left filter column
		# plus a wide card grid.
		var vp_size: Vector2 = get_viewport_rect().size
		custom_minimum_size = Vector2(vp_size.x * 0.82, vp_size.y * 0.86)
		size = custom_minimum_size
		position = (vp_size - size) * 0.5

		visible = true

	func _on_browser_card_selected(card_def: CardDefinition) -> void:
		creature_spawn_requested.emit(card_def, _target_slot, _target_is_front, _target_is_player)
		visible = false

# ---------------------------------------------------------------------------
# Sandbox inner class: Debug Creature Editor
# ---------------------------------------------------------------------------

class _DebugCreatureEditor extends PanelContainer:
	signal creature_edited
	signal creature_destroyed(creature: TCGCardInstance)
	signal closed

	var _target_creature: TCGCardInstance = null

	# Base stats
	var _title_label: Label = null
	var _hp_input: SpinBox = null
	var _max_hp_input: SpinBox = null
	var _attack_input: SpinBox = null
	var _defense_input: SpinBox = null
	var _speed_input: SpinBox = null
	var _shield_input: SpinBox = null
	var _stance_dropdown: OptionButton = null
	var _state_dropdown: OptionButton = null
	var _living_type_dropdown: OptionButton = null
	var _stunned_check: CheckBox = null
	var _frozen_check: CheckBox = null
	var _element_inputs: Dictionary = {}  # ElementType -> SpinBox

	# Keywords display (read-only)
	var _keywords_display: Label = null

	# Stance ability modifiers
	var _atk_hp_spin: SpinBox = null
	var _atk_d_spin: SpinBox = null
	var _atk_s_spin: SpinBox = null
	var _atk_t_spin: SpinBox = null
	var _def_hp_spin: SpinBox = null
	var _def_d_spin: SpinBox = null
	var _def_s_spin: SpinBox = null
	var _def_t_spin: SpinBox = null

	# Attack type dropdowns per stance
	var _atk_type_dropdown: OptionButton = null
	var _def_type_dropdown: OptionButton = null

	# Keyword dropdowns and lists for stance abilities
	var _atk_keyword_dropdown: OptionButton = null
	var _def_keyword_dropdown: OptionButton = null
	var _atk_keyword_list: Label = null
	var _def_keyword_list: Label = null

	# Class ability
	var _class_keyword_dropdown: OptionButton = null

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		_apply_debug_style()
		_build_layout()

	func _apply_debug_style() -> void:
		MenuStyle.apply_popup_panel(self)

	func _build_layout() -> void:
		set_anchors_preset(Control.PRESET_CENTER)
		custom_minimum_size = Vector2(420, 0)

		var scroll := ScrollContainer.new()
		scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		add_child(scroll)

		var vbox := VBoxContainer.new()
		vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vbox.add_theme_constant_override("separation", 6)
		scroll.add_child(vbox)

		# Title
		_title_label = Label.new()
		_title_label.text = "Debug Creature Editor"
		_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_title_label.add_theme_font_size_override("font_size", 14)
		_title_label.add_theme_color_override("font_color", Color(0.8, 0.6, 0.0))
		vbox.add_child(_title_label)

		_build_base_stats_section(vbox)
		_build_element_stacks_section(vbox)
		_build_keywords_display_section(vbox)
		_build_stance_abilities_section(vbox)
		_build_class_ability_section(vbox)
		_build_button_row(vbox)

		_setup_keyword_dropdowns()

	func _build_base_stats_section(vbox: VBoxContainer) -> void:
		var stats_label := Label.new()
		stats_label.text = "BASE STATS"
		stats_label.add_theme_font_size_override("font_size", 12)
		stats_label.add_theme_color_override("font_color", Color(0.8, 0.6, 0.0, 0.8))
		vbox.add_child(stats_label)

		var stats_grid := GridContainer.new()
		stats_grid.columns = 4
		stats_grid.add_theme_constant_override("h_separation", 8)
		stats_grid.add_theme_constant_override("v_separation", 4)
		vbox.add_child(stats_grid)

		_hp_input = _add_stat_row(stats_grid, "HP:")
		_max_hp_input = _add_stat_row(stats_grid, "Max HP:")
		_attack_input = _add_stat_row(stats_grid, "Attack:")
		_defense_input = _add_stat_row(stats_grid, "Defense:")
		_speed_input = _add_stat_row(stats_grid, "Speed:")
		_shield_input = _add_stat_row(stats_grid, "Shield:")

		var drop_grid := GridContainer.new()
		drop_grid.columns = 2
		drop_grid.add_theme_constant_override("h_separation", 8)
		drop_grid.add_theme_constant_override("v_separation", 4)
		vbox.add_child(drop_grid)

		var stance_lbl := Label.new()
		stance_lbl.text = "Stance:"
		stance_lbl.add_theme_font_size_override("font_size", 11)
		stance_lbl.add_theme_color_override("font_color", Color.WHITE)
		drop_grid.add_child(stance_lbl)
		_stance_dropdown = OptionButton.new()
		_stance_dropdown.add_item("ATTACK", 0)
		_stance_dropdown.add_item("DEFENSE", 1)
		_stance_dropdown.add_theme_font_size_override("font_size", 11)
		drop_grid.add_child(_stance_dropdown)

		var st_lbl := Label.new()
		st_lbl.text = "State:"
		st_lbl.add_theme_font_size_override("font_size", 11)
		st_lbl.add_theme_color_override("font_color", Color.WHITE)
		drop_grid.add_child(st_lbl)
		_state_dropdown = OptionButton.new()
		_state_dropdown.add_item("SLEEPING", 0)
		_state_dropdown.add_item("AWAKENING", 1)
		_state_dropdown.add_item("ACTIVE", 2)
		_state_dropdown.add_theme_font_size_override("font_size", 11)
		drop_grid.add_child(_state_dropdown)

		var lt_lbl := Label.new()
		lt_lbl.text = "Living Type:"
		lt_lbl.add_theme_font_size_override("font_size", 11)
		lt_lbl.add_theme_color_override("font_color", Color.WHITE)
		drop_grid.add_child(lt_lbl)
		_living_type_dropdown = OptionButton.new()
		_living_type_dropdown.add_item("LIVING", 0)
		_living_type_dropdown.add_item("UNDEAD", 1)
		_living_type_dropdown.add_item("MECH", 2)
		_living_type_dropdown.add_theme_font_size_override("font_size", 11)
		drop_grid.add_child(_living_type_dropdown)

		var status_hbox := HBoxContainer.new()
		status_hbox.add_theme_constant_override("separation", 12)
		vbox.add_child(status_hbox)

		_stunned_check = CheckBox.new()
		_stunned_check.text = "Stunned"
		_stunned_check.add_theme_font_size_override("font_size", 11)
		_stunned_check.add_theme_color_override("font_color", Color.WHITE)
		status_hbox.add_child(_stunned_check)

		_frozen_check = CheckBox.new()
		_frozen_check.text = "Frozen"
		_frozen_check.add_theme_font_size_override("font_size", 11)
		_frozen_check.add_theme_color_override("font_color", Color.WHITE)
		status_hbox.add_child(_frozen_check)

	func _build_element_stacks_section(vbox: VBoxContainer) -> void:
		var elem_label := Label.new()
		elem_label.text = "ELEMENT STACKS"
		elem_label.add_theme_font_size_override("font_size", 12)
		elem_label.add_theme_color_override("font_color", Color(0.8, 0.6, 0.0, 0.8))
		vbox.add_child(elem_label)

		var elem_grid := GridContainer.new()
		elem_grid.columns = 6  # 3 pairs of label+spinbox
		elem_grid.add_theme_constant_override("h_separation", 6)
		elem_grid.add_theme_constant_override("v_separation", 4)
		vbox.add_child(elem_grid)

		var elem_names: Array[String] = ["Fire", "Storm", "Frost", "Poison", "Hex", "Shred"]
		for i: int in range(Constants.STACKING_ELEMENTS.size()):
			var element: Constants.ElementType = Constants.STACKING_ELEMENTS[i]
			var e_lbl := Label.new()
			e_lbl.text = elem_names[i] + ":"
			e_lbl.add_theme_font_size_override("font_size", 10)
			var e_color: Color = Constants.ELEMENT_COLORS.get(element, Color.WHITE)
			e_lbl.add_theme_color_override("font_color", e_color)
			elem_grid.add_child(e_lbl)

			var spin := SpinBox.new()
			spin.min_value = 0
			spin.max_value = 99
			spin.step = 1
			spin.custom_minimum_size = Vector2(60, 0)
			spin.add_theme_font_size_override("font_size", 10)
			elem_grid.add_child(spin)
			_element_inputs[element] = spin

	func _build_keywords_display_section(vbox: VBoxContainer) -> void:
		var hdr := Label.new()
		hdr.text = "KEYWORDS"
		hdr.add_theme_font_size_override("font_size", 12)
		hdr.add_theme_color_override("font_color", Color(0.8, 0.6, 0.0, 0.8))
		vbox.add_child(hdr)

		_keywords_display = Label.new()
		_keywords_display.text = "(none)"
		_keywords_display.add_theme_font_size_override("font_size", 11)
		_keywords_display.add_theme_color_override("font_color", Color.WHITE)
		_keywords_display.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		vbox.add_child(_keywords_display)

	func _build_stance_abilities_section(vbox: VBoxContainer) -> void:
		var hdr := Label.new()
		hdr.text = "STANCE ABILITIES"
		hdr.add_theme_font_size_override("font_size", 12)
		hdr.add_theme_color_override("font_color", Color(0.8, 0.6, 0.0, 0.8))
		vbox.add_child(hdr)

		# Column headers row
		var col_headers := HBoxContainer.new()
		col_headers.add_theme_constant_override("separation", 4)
		vbox.add_child(col_headers)

		var spacer := Control.new()
		spacer.custom_minimum_size = Vector2(80, 0)
		col_headers.add_child(spacer)

		var hp_hdr := Label.new()
		hp_hdr.text = "HP"
		hp_hdr.custom_minimum_size = Vector2(60, 0)
		hp_hdr.add_theme_font_size_override("font_size", 11)
		hp_hdr.add_theme_color_override("font_color", Color("#22CC22"))
		col_headers.add_child(hp_hdr)

		var d_hdr := Label.new()
		d_hdr.text = "D"
		d_hdr.custom_minimum_size = Vector2(60, 0)
		d_hdr.add_theme_font_size_override("font_size", 11)
		d_hdr.add_theme_color_override("font_color", Color("#CC2222"))
		col_headers.add_child(d_hdr)

		var s_hdr := Label.new()
		s_hdr.text = "S"
		s_hdr.custom_minimum_size = Vector2(60, 0)
		s_hdr.add_theme_font_size_override("font_size", 11)
		s_hdr.add_theme_color_override("font_color", Color("#4488FF"))
		col_headers.add_child(s_hdr)

		var t_hdr := Label.new()
		t_hdr.text = "T"
		t_hdr.custom_minimum_size = Vector2(60, 0)
		t_hdr.add_theme_font_size_override("font_size", 11)
		t_hdr.add_theme_color_override("font_color", Color("#AA44FF"))
		col_headers.add_child(t_hdr)

		var type_hdr := Label.new()
		type_hdr.text = "Type"
		type_hdr.custom_minimum_size = Vector2(80, 0)
		type_hdr.add_theme_font_size_override("font_size", 11)
		type_hdr.add_theme_color_override("font_color", Color("#AAAAAA"))
		col_headers.add_child(type_hdr)

		# Attack row
		var atk_row := HBoxContainer.new()
		atk_row.add_theme_constant_override("separation", 4)
		vbox.add_child(atk_row)

		var atk_lbl := Label.new()
		atk_lbl.text = "Attack:"
		atk_lbl.custom_minimum_size = Vector2(80, 0)
		atk_lbl.add_theme_font_size_override("font_size", 11)
		atk_lbl.add_theme_color_override("font_color", Color.WHITE)
		atk_row.add_child(atk_lbl)

		_atk_hp_spin = _create_modifier_spin()
		_atk_d_spin = _create_modifier_spin()
		_atk_s_spin = _create_modifier_spin()
		_atk_t_spin = _create_modifier_spin()
		atk_row.add_child(_atk_hp_spin)
		atk_row.add_child(_atk_d_spin)
		atk_row.add_child(_atk_s_spin)
		atk_row.add_child(_atk_t_spin)

		_atk_type_dropdown = OptionButton.new()
		_atk_type_dropdown.custom_minimum_size = Vector2(80, 0)
		_atk_type_dropdown.add_theme_font_size_override("font_size", 11)
		atk_row.add_child(_atk_type_dropdown)

		# Defense row
		var def_row := HBoxContainer.new()
		def_row.add_theme_constant_override("separation", 4)
		vbox.add_child(def_row)

		var def_lbl := Label.new()
		def_lbl.text = "Defense:"
		def_lbl.custom_minimum_size = Vector2(80, 0)
		def_lbl.add_theme_font_size_override("font_size", 11)
		def_lbl.add_theme_color_override("font_color", Color.WHITE)
		def_row.add_child(def_lbl)

		_def_hp_spin = _create_modifier_spin()
		_def_d_spin = _create_modifier_spin()
		_def_s_spin = _create_modifier_spin()
		_def_t_spin = _create_modifier_spin()
		def_row.add_child(_def_hp_spin)
		def_row.add_child(_def_d_spin)
		def_row.add_child(_def_s_spin)
		def_row.add_child(_def_t_spin)

		_def_type_dropdown = OptionButton.new()
		_def_type_dropdown.custom_minimum_size = Vector2(80, 0)
		_def_type_dropdown.add_theme_font_size_override("font_size", 11)
		def_row.add_child(_def_type_dropdown)

		# ATK keyword row
		var atk_kw_section := VBoxContainer.new()
		atk_kw_section.add_theme_constant_override("separation", 2)
		vbox.add_child(atk_kw_section)

		var atk_kw_row := HBoxContainer.new()
		atk_kw_row.add_theme_constant_override("separation", 4)
		atk_kw_section.add_child(atk_kw_row)

		var atk_kw_lbl := Label.new()
		atk_kw_lbl.text = "ATK Keywords:"
		atk_kw_lbl.add_theme_font_size_override("font_size", 11)
		atk_kw_lbl.add_theme_color_override("font_color", Color.WHITE)
		atk_kw_row.add_child(atk_kw_lbl)

		_atk_keyword_dropdown = OptionButton.new()
		_atk_keyword_dropdown.add_theme_font_size_override("font_size", 11)
		_atk_keyword_dropdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		atk_kw_row.add_child(_atk_keyword_dropdown)

		var atk_add_btn := Button.new()
		atk_add_btn.text = "+"
		atk_add_btn.custom_minimum_size = Vector2(28, 0)
		atk_add_btn.add_theme_font_size_override("font_size", 11)
		atk_add_btn.pressed.connect(_on_atk_keyword_add_pressed)
		atk_kw_row.add_child(atk_add_btn)

		var atk_rem_btn := Button.new()
		atk_rem_btn.text = "-"
		atk_rem_btn.custom_minimum_size = Vector2(28, 0)
		atk_rem_btn.add_theme_font_size_override("font_size", 11)
		atk_rem_btn.pressed.connect(_on_atk_keyword_remove_pressed)
		atk_kw_row.add_child(atk_rem_btn)

		_atk_keyword_list = Label.new()
		_atk_keyword_list.text = "(none)"
		_atk_keyword_list.add_theme_font_size_override("font_size", 11)
		_atk_keyword_list.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
		atk_kw_section.add_child(_atk_keyword_list)

		# DEF keyword row
		var def_kw_section := VBoxContainer.new()
		def_kw_section.add_theme_constant_override("separation", 2)
		vbox.add_child(def_kw_section)

		var def_kw_row := HBoxContainer.new()
		def_kw_row.add_theme_constant_override("separation", 4)
		def_kw_section.add_child(def_kw_row)

		var def_kw_lbl := Label.new()
		def_kw_lbl.text = "DEF Keywords:"
		def_kw_lbl.add_theme_font_size_override("font_size", 11)
		def_kw_lbl.add_theme_color_override("font_color", Color.WHITE)
		def_kw_row.add_child(def_kw_lbl)

		_def_keyword_dropdown = OptionButton.new()
		_def_keyword_dropdown.add_theme_font_size_override("font_size", 11)
		_def_keyword_dropdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		def_kw_row.add_child(_def_keyword_dropdown)

		var def_add_btn := Button.new()
		def_add_btn.text = "+"
		def_add_btn.custom_minimum_size = Vector2(28, 0)
		def_add_btn.add_theme_font_size_override("font_size", 11)
		def_add_btn.pressed.connect(_on_def_keyword_add_pressed)
		def_kw_row.add_child(def_add_btn)

		var def_rem_btn := Button.new()
		def_rem_btn.text = "-"
		def_rem_btn.custom_minimum_size = Vector2(28, 0)
		def_rem_btn.add_theme_font_size_override("font_size", 11)
		def_rem_btn.pressed.connect(_on_def_keyword_remove_pressed)
		def_kw_row.add_child(def_rem_btn)

		_def_keyword_list = Label.new()
		_def_keyword_list.text = "(none)"
		_def_keyword_list.add_theme_font_size_override("font_size", 11)
		_def_keyword_list.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
		def_kw_section.add_child(_def_keyword_list)

	func _build_class_ability_section(vbox: VBoxContainer) -> void:
		var hdr := Label.new()
		hdr.text = "CLASS ABILITY"
		hdr.add_theme_font_size_override("font_size", 12)
		hdr.add_theme_color_override("font_color", Color(0.8, 0.6, 0.0, 0.8))
		vbox.add_child(hdr)

		var class_row := HBoxContainer.new()
		class_row.add_theme_constant_override("separation", 8)
		vbox.add_child(class_row)

		var kw_lbl := Label.new()
		kw_lbl.text = "Keyword:"
		kw_lbl.add_theme_font_size_override("font_size", 11)
		kw_lbl.add_theme_color_override("font_color", Color.WHITE)
		class_row.add_child(kw_lbl)

		_class_keyword_dropdown = OptionButton.new()
		_class_keyword_dropdown.add_theme_font_size_override("font_size", 11)
		_class_keyword_dropdown.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		class_row.add_child(_class_keyword_dropdown)

	func _build_button_row(vbox: VBoxContainer) -> void:
		var btn_hbox := HBoxContainer.new()
		btn_hbox.add_theme_constant_override("separation", 8)
		btn_hbox.alignment = BoxContainer.ALIGNMENT_CENTER
		vbox.add_child(btn_hbox)

		var apply_btn := Button.new()
		apply_btn.text = "Apply"
		apply_btn.custom_minimum_size = Vector2(80, 32)
		apply_btn.pressed.connect(_on_apply_pressed)
		btn_hbox.add_child(apply_btn)

		var cancel_btn := Button.new()
		cancel_btn.text = "Cancel"
		cancel_btn.custom_minimum_size = Vector2(80, 32)
		cancel_btn.pressed.connect(func() -> void: closed.emit())
		btn_hbox.add_child(cancel_btn)

		var destroy_btn := Button.new()
		destroy_btn.text = "Destroy"
		destroy_btn.custom_minimum_size = Vector2(80, 32)
		destroy_btn.add_theme_color_override("font_color", Color(0.8, 0.2, 0.2))
		destroy_btn.pressed.connect(_on_destroy_pressed)
		btn_hbox.add_child(destroy_btn)

	func _create_modifier_spin() -> SpinBox:
		var spin := SpinBox.new()
		spin.min_value = -10
		spin.max_value = 20
		spin.step = 1
		spin.custom_minimum_size = Vector2(60, 0)
		spin.add_theme_font_size_override("font_size", 11)
		return spin

	func _setup_keyword_dropdowns() -> void:
		for dropdown: OptionButton in [_atk_keyword_dropdown, _def_keyword_dropdown, _class_keyword_dropdown]:
			dropdown.clear()
			dropdown.add_item("(none)", 0)
			for i: int in range(Constants.KEYWORDS.size()):
				dropdown.add_item(str(Constants.KEYWORDS[i]), i + 1)

		for dropdown: OptionButton in [_atk_type_dropdown, _def_type_dropdown]:
			dropdown.clear()
			dropdown.add_item("MELEE", Constants.AttackType.MELEE)
			dropdown.add_item("RANGED", Constants.AttackType.RANGED)
			dropdown.add_item("SPELL", Constants.AttackType.SPELL)

	func _add_stat_row(grid: GridContainer, label_text: String) -> SpinBox:
		var lbl := Label.new()
		lbl.text = label_text
		lbl.add_theme_font_size_override("font_size", 11)
		lbl.add_theme_color_override("font_color", Color.WHITE)
		grid.add_child(lbl)

		var spin := SpinBox.new()
		spin.min_value = -99
		spin.max_value = 999
		spin.step = 1
		spin.custom_minimum_size = Vector2(70, 0)
		spin.add_theme_font_size_override("font_size", 11)
		grid.add_child(spin)
		return spin

	func open_for_creature(creature: TCGCardInstance) -> void:
		_target_creature = creature
		_populate_fields()

		var vp_size: Vector2 = get_viewport_rect().size
		var max_height: float = vp_size.y * 0.7
		size = Vector2(420, max_height)
		position = (vp_size - size) * 0.5

		visible = true

	func _populate_fields() -> void:
		var side: String = "Player" if _target_creature.controller_is_player else "Opponent"
		var row_str: String = "Front Row" if _target_creature.board_row == Constants.BoardRow.FRONT else "Back Row"
		_title_label.text = "%s (%s, %s)" % [_target_creature.definition.card_name, side, row_str]

		_hp_input.value = _target_creature.current_hp
		_max_hp_input.value = _target_creature.max_hp
		_attack_input.value = _target_creature.current_attack
		_defense_input.value = _target_creature.current_defense
		_speed_input.value = _target_creature.current_speed
		_shield_input.value = _target_creature.current_shield

		_stance_dropdown.selected = _target_creature.stance
		_state_dropdown.selected = _target_creature.creature_state
		_living_type_dropdown.selected = _target_creature.definition.living_type

		_stunned_check.button_pressed = _target_creature.is_stunned
		_frozen_check.button_pressed = _target_creature.is_frozen

		for element: Constants.ElementType in Constants.STACKING_ELEMENTS:
			var spin: SpinBox = _element_inputs.get(element)
			if spin != null:
				spin.value = _target_creature.element_stacks.get(element, 0)

		_populate_keywords_display(_target_creature)
		_populate_stance_abilities(_target_creature)
		_populate_class_ability(_target_creature)

	func _populate_keywords_display(creature: TCGCardInstance) -> void:
		if creature.definition.keywords.size() > 0:
			var kw_strings: Array[String] = []
			for kw: StringName in creature.definition.keywords:
				kw_strings.append(str(kw))
			_keywords_display.text = ", ".join(kw_strings)
		else:
			_keywords_display.text = "(none)"

	func _populate_stance_abilities(creature: TCGCardInstance) -> void:
		if creature.definition.attack_ability:
			_atk_hp_spin.value = 0
			_atk_d_spin.value = creature.definition.attack_ability.damage_modifier
			_atk_s_spin.value = creature.definition.attack_ability.shield_modifier
			_atk_t_spin.value = creature.definition.attack_ability.speed_modifier
			_atk_type_dropdown.selected = creature.definition.attack_ability.attack_type
			_update_keyword_list(_atk_keyword_list, creature.definition.attack_ability)
		else:
			for spin: SpinBox in [_atk_hp_spin, _atk_d_spin, _atk_s_spin, _atk_t_spin]:
				spin.value = 0
			_atk_type_dropdown.selected = Constants.AttackType.MELEE
			_atk_keyword_list.text = "(no attack ability)"

		if creature.definition.defense_ability:
			_def_hp_spin.value = 0
			_def_d_spin.value = creature.definition.defense_ability.damage_modifier
			_def_s_spin.value = creature.definition.defense_ability.shield_modifier
			_def_t_spin.value = creature.definition.defense_ability.speed_modifier
			_def_type_dropdown.selected = creature.definition.defense_ability.attack_type
			_update_keyword_list(_def_keyword_list, creature.definition.defense_ability)
		else:
			for spin: SpinBox in [_def_hp_spin, _def_d_spin, _def_s_spin, _def_t_spin]:
				spin.value = 0
			_def_type_dropdown.selected = Constants.AttackType.MELEE
			_def_keyword_list.text = "(no defense ability)"

	func _populate_class_ability(creature: TCGCardInstance) -> void:
		if creature.definition.class_ability and creature.definition.class_ability.keyword != &"":
			var kw: StringName = creature.definition.class_ability.keyword
			for i: int in range(Constants.KEYWORDS.size()):
				if Constants.KEYWORDS[i] == kw:
					_class_keyword_dropdown.selected = i + 1
					return
		_class_keyword_dropdown.selected = 0

	func _update_keyword_list(label: Label, ability: CardAbility) -> void:
		if ability.keyword == &"":
			label.text = "(none)"
		else:
			label.text = "• %s" % str(ability.keyword)

	func _on_atk_keyword_add_pressed() -> void:
		var selected_idx: int = _atk_keyword_dropdown.selected
		if selected_idx <= 0:
			return
		var keyword: StringName = Constants.KEYWORDS[selected_idx - 1]
		if _target_creature.definition.attack_ability == null:
			_target_creature.definition.attack_ability = CardAbility.new()
		_target_creature.definition.attack_ability.keyword = keyword
		_update_keyword_list(_atk_keyword_list, _target_creature.definition.attack_ability)

	func _on_atk_keyword_remove_pressed() -> void:
		if _target_creature.definition.attack_ability:
			_target_creature.definition.attack_ability.keyword = &""
			_update_keyword_list(_atk_keyword_list, _target_creature.definition.attack_ability)

	func _on_def_keyword_add_pressed() -> void:
		var selected_idx: int = _def_keyword_dropdown.selected
		if selected_idx <= 0:
			return
		var keyword: StringName = Constants.KEYWORDS[selected_idx - 1]
		if _target_creature.definition.defense_ability == null:
			_target_creature.definition.defense_ability = CardAbility.new()
		_target_creature.definition.defense_ability.keyword = keyword
		_update_keyword_list(_def_keyword_list, _target_creature.definition.defense_ability)

	func _on_def_keyword_remove_pressed() -> void:
		if _target_creature.definition.defense_ability:
			_target_creature.definition.defense_ability.keyword = &""
			_update_keyword_list(_def_keyword_list, _target_creature.definition.defense_ability)

	func _on_apply_pressed() -> void:
		if _target_creature == null:
			return

		# Base stats
		_target_creature.current_hp = int(_hp_input.value)
		_target_creature.max_hp = int(_max_hp_input.value)
		_target_creature.current_attack = int(_attack_input.value)
		_target_creature.current_defense = int(_defense_input.value)
		_target_creature.current_speed = int(_speed_input.value)
		_target_creature.current_shield = int(_shield_input.value)

		_target_creature.stance = _stance_dropdown.selected as Constants.Stance
		_target_creature.creature_state = _state_dropdown.selected as Constants.CreatureState
		if _state_dropdown.selected == Constants.CreatureState.AWAKE:
			_target_creature.turns_until_active = 0
		elif _state_dropdown.selected == Constants.CreatureState.SLEEPING:
			_target_creature.turns_until_active = 1
		elif _state_dropdown.selected == Constants.CreatureState.PORTAL:
			_target_creature.turns_until_active = 2

		_target_creature.is_stunned = _stunned_check.button_pressed
		_target_creature.is_frozen = _frozen_check.button_pressed

		# Element stacks
		for element: Constants.ElementType in Constants.STACKING_ELEMENTS:
			var spin: SpinBox = _element_inputs.get(element)
			if spin != null:
				var val: int = int(spin.value)
				if val > 0:
					_target_creature.element_stacks[element] = val
				else:
					_target_creature.element_stacks.erase(element)

		# Attack ability modifiers
		if _target_creature.definition.attack_ability == null and (_atk_d_spin.value != 0 or _atk_s_spin.value != 0 or _atk_t_spin.value != 0):
			_target_creature.definition.attack_ability = CardAbility.new()
		if _target_creature.definition.attack_ability:
			_target_creature.definition.attack_ability.damage_modifier = int(_atk_d_spin.value)
			_target_creature.definition.attack_ability.shield_modifier = int(_atk_s_spin.value)
			_target_creature.definition.attack_ability.speed_modifier = int(_atk_t_spin.value)
			_target_creature.definition.attack_ability.attack_type = _atk_type_dropdown.selected as Constants.AttackType

		# Defense ability modifiers
		if _target_creature.definition.defense_ability == null and (_def_d_spin.value != 0 or _def_s_spin.value != 0 or _def_t_spin.value != 0):
			_target_creature.definition.defense_ability = CardAbility.new()
		if _target_creature.definition.defense_ability:
			_target_creature.definition.defense_ability.damage_modifier = int(_def_d_spin.value)
			_target_creature.definition.defense_ability.shield_modifier = int(_def_s_spin.value)
			_target_creature.definition.defense_ability.speed_modifier = int(_def_t_spin.value)
			_target_creature.definition.defense_ability.attack_type = _def_type_dropdown.selected as Constants.AttackType

		# Class ability keyword
		var class_idx: int = _class_keyword_dropdown.selected
		if class_idx > 0:
			if _target_creature.definition.class_ability == null:
				_target_creature.definition.class_ability = CardAbility.new()
			var new_kw: StringName = Constants.KEYWORDS[class_idx - 1]
			_target_creature.definition.class_ability.keyword = new_kw
			if not _target_creature.definition.keywords.has(new_kw):
				_target_creature.definition.keywords.append(new_kw)
		else:
			if _target_creature.definition.class_ability:
				var old_kw: StringName = _target_creature.definition.class_ability.keyword
				_target_creature.definition.class_ability.keyword = &""
				_target_creature.definition.keywords.erase(old_kw)

		creature_edited.emit()

	func _on_destroy_pressed() -> void:
		if _target_creature == null:
			return
		creature_destroyed.emit(_target_creature)

# ---------------------------------------------------------------------------
# Sandbox inner class: Debug Hand Add Menu
# ---------------------------------------------------------------------------

class _DebugHandAddMenu extends PanelContainer:
	signal card_to_hand_requested(card_def: CardDefinition)
	signal closed

	var _card_browser: CardBrowserController = null
	var _vbox: VBoxContainer = null
	var _close_btn: Button = null

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		_apply_debug_style()
		_build_layout()

	func _apply_debug_style() -> void:
		MenuStyle.apply_popup_panel(self)

	func _build_layout() -> void:
		set_anchors_preset(Control.PRESET_CENTER)

		_vbox = VBoxContainer.new()
		_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_vbox.add_theme_constant_override("separation", 6)
		add_child(_vbox)

		var title := Label.new()
		title.text = "Add Card to Hand"
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.add_theme_font_size_override("font_size", 14)
		title.add_theme_color_override("font_color", Color(0.8, 0.6, 0.0))
		_vbox.add_child(title)

		# Close button. The card browser (~395 card nodes) is built lazily on first
		# open so a sandbox match doesn't pay that cost up front — see _ensure_browser.
		_close_btn = Button.new()
		_close_btn.text = "Close"
		_close_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
		_close_btn.pressed.connect(func() -> void: closed.emit())
		_vbox.add_child(_close_btn)

	## Builds the card browser the first time the menu is opened. Instantiating the
	## full card grid is expensive, so it is deferred until actually needed. The browser's filter
	## bar is lifted into a narrow left column (see _install_side_filter_layout).
	func _ensure_browser() -> void:
		if _card_browser != null:
			return
		var browser_scene: PackedScene = preload("res://icons_tcg/ui/card_browser.tscn")
		_card_browser = browser_scene.instantiate()
		_card_browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_card_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_card_browser.card_selected.connect(_on_browser_card_selected)
		CardBattleController._install_side_filter_layout(_vbox, _card_browser, _close_btn)
		_card_browser.set_compact_mode(true)

	func open() -> void:
		_ensure_browser()
		var vp_size: Vector2 = get_viewport_rect().size
		custom_minimum_size = Vector2(vp_size.x * 0.82, vp_size.y * 0.86)
		size = custom_minimum_size
		position = (vp_size - size) * 0.5
		visible = true

	func _on_browser_card_selected(card_def: CardDefinition) -> void:
		card_to_hand_requested.emit(card_def)
		visible = false

# ---------------------------------------------------------------------------
# Sandbox inner class: Debug Player Editor
# ---------------------------------------------------------------------------

## Edits the player's identity square: display name, profile-picture card art, and current / max HP.
## The picture is applied live the moment a card is clicked (profile_picture_chosen); name + HP are
## applied together on Apply (player_edited). A card browser supplies the profile-picture art, the
## same card-id-as-avatar model the rest of the game uses.
class _DebugPlayerEditor extends PanelContainer:
	signal player_edited(new_name: String, current_hp: int, max_hp: int)
	signal profile_picture_chosen(card_def: CardDefinition)
	signal closed

	var _card_browser: CardBrowserController = null
	var _vbox: VBoxContainer = null
	var _name_input: LineEdit = null
	var _hp_input: SpinBox = null
	var _max_hp_input: SpinBox = null
	var _apply_btn: Button = null
	var _close_btn: Button = null

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		_apply_debug_style()
		_build_layout()

	func _apply_debug_style() -> void:
		MenuStyle.apply_popup_panel(self)

	func _build_layout() -> void:
		set_anchors_preset(Control.PRESET_CENTER)

		_vbox = VBoxContainer.new()
		_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_vbox.add_theme_constant_override("separation", 6)
		add_child(_vbox)

		var title := Label.new()
		title.text = "Edit Player Square"
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.add_theme_font_size_override("font_size", 14)
		title.add_theme_color_override("font_color", Color(0.8, 0.6, 0.0))
		_vbox.add_child(title)

		# Name + HP fields in a 2-column grid.
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 8)
		grid.add_theme_constant_override("v_separation", 4)
		_vbox.add_child(grid)

		var name_lbl := Label.new()
		name_lbl.text = "Name:"
		name_lbl.add_theme_font_size_override("font_size", 11)
		name_lbl.add_theme_color_override("font_color", Color.WHITE)
		grid.add_child(name_lbl)

		_name_input = LineEdit.new()
		_name_input.custom_minimum_size = Vector2(180, 0)
		grid.add_child(_name_input)

		_hp_input = _add_stat_row(grid, "Current HP:")
		_max_hp_input = _add_stat_row(grid, "Max HP:")

		var hint := Label.new()
		hint.text = "Click a card below to use its art as the profile picture:"
		hint.add_theme_font_size_override("font_size", 11)
		hint.add_theme_color_override("font_color", Color(0.75, 0.75, 0.8))
		_vbox.add_child(hint)

		# Apply / Close button row (kept last; the browser is inserted above it on first open).
		var btn_row := HBoxContainer.new()
		btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
		btn_row.add_theme_constant_override("separation", 10)
		_vbox.add_child(btn_row)

		_apply_btn = Button.new()
		_apply_btn.text = "Apply"
		_apply_btn.pressed.connect(_on_apply_pressed)
		btn_row.add_child(_apply_btn)

		_close_btn = Button.new()
		_close_btn.text = "Close"
		_close_btn.pressed.connect(func() -> void: closed.emit())
		btn_row.add_child(_close_btn)

	func _add_stat_row(grid: GridContainer, label_text: String) -> SpinBox:
		var lbl := Label.new()
		lbl.text = label_text
		lbl.add_theme_font_size_override("font_size", 11)
		lbl.add_theme_color_override("font_color", Color.WHITE)
		grid.add_child(lbl)

		var spin := SpinBox.new()
		spin.min_value = 0
		spin.max_value = 9999
		spin.step = 1
		spin.custom_minimum_size = Vector2(70, 0)
		spin.add_theme_font_size_override("font_size", 11)
		grid.add_child(spin)
		return spin

	## Builds the card browser (full catalogue) the first time the editor is opened — its art is
	## the source for the profile picture. Deferred so an ordinary match never pays the cost. The
	## browser's filter bar is lifted into a narrow left column (see _install_side_filter_layout).
	func _ensure_browser() -> void:
		if _card_browser != null:
			return
		var browser_scene: PackedScene = preload("res://icons_tcg/ui/card_browser.tscn")
		_card_browser = browser_scene.instantiate()
		_card_browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_card_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_card_browser.card_selected.connect(_on_browser_card_selected)
		# Keep the button row last; the content row (filters + grid) slots in just above it.
		CardBattleController._install_side_filter_layout(_vbox, _card_browser, _close_btn.get_parent())
		_card_browser.set_compact_mode(true)

	func open_for_player(current_name: String, current_hp: int, max_hp: int) -> void:
		_ensure_browser()
		_name_input.text = current_name
		_max_hp_input.value = max_hp
		_hp_input.value = current_hp

		var vp_size: Vector2 = get_viewport_rect().size
		custom_minimum_size = Vector2(vp_size.x * 0.82, vp_size.y * 0.86)
		size = custom_minimum_size
		position = (vp_size - size) * 0.5
		visible = true

	func _on_apply_pressed() -> void:
		player_edited.emit(_name_input.text, int(_hp_input.value), int(_max_hp_input.value))

	func _on_browser_card_selected(card_def: CardDefinition) -> void:
		profile_picture_chosen.emit(card_def)
