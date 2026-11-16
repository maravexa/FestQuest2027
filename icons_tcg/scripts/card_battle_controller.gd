## CardBattleController — interaction orchestrator for Quickplay matches.
## Composes shared UI components (GameBoardController, HandAreaController,
## CombatLogController) and connects them to TCGMatchManager.
## Manages player interaction via a state machine.
class_name CardBattleController
extends Control

signal match_finished(result: String, action: String)
const SessionCoordinator = preload("res://icons_tcg/scripts/persistence/tcg_session_coordinator.gd")
var recovery_session: RefCounted = null
var _recovery_dialog: StyledConfirmDialog = null
var _terminal_result_settled := false
var _terminal_result_presenting := false

func enable_session_recovery(launch_context: Dictionary, loaded: Dictionary = {}) -> void:
	recovery_session = SessionCoordinator.new()
	recovery_session.attach(self, launch_context, loaded)
	recovery_session.checkpoint_write_failed.connect(_on_checkpoint_write_failed)
	recovery_session.request_checkpoint()

## The store can fail during an OS notification. Hold gameplay immediately, but
## mount controls only after notification propagation has released tree locks.
func _on_checkpoint_write_failed(_message: String) -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	_set_local_pause(true)
	_show_checkpoint_write_failure.call_deferred()

func _show_checkpoint_write_failure() -> void:
	if not is_inside_tree() or is_queued_for_deletion() or recovery_session == null or recovery_session.write_error.is_empty():
		return
	_show_pause_overlay()
	if is_instance_valid(_recovery_dialog):
		_recovery_dialog.queue_free()
	_recovery_dialog = StyledConfirmDialog.new()
	_recovery_dialog.process_mode = Node.PROCESS_MODE_ALWAYS
	var recovery_status := "The previous checkpoint is retained." if recovery_session.has_checkpoint else "No checkpoint has been saved yet."
	_recovery_dialog.setup("Match not saved", recovery_session.write_error + "\nRetry saving, or resume without saving. " + recovery_status, "Retry Save", "Resume without saving")
	_recovery_dialog.confirmed.connect(_retry_checkpoint_save)
	_recovery_dialog.canceled.connect(_close_pause_overlay)
	add_child(_recovery_dialog)
	_recovery_dialog.popup()

func _retry_checkpoint_save() -> void:
	if recovery_session != null and recovery_session.checkpoint():
		if is_instance_valid(_recovery_dialog):
			_recovery_dialog.queue_free()
		return
	_show_checkpoint_write_failure.call_deferred()

func _request_checkpoint() -> void:
	if recovery_session != null:
		recovery_session.request_checkpoint()

func _recovery_notice(message: String, retry: Callable = Callable()) -> void:
	if is_instance_valid(_recovery_dialog):
		_recovery_dialog.queue_free()
	_recovery_dialog = StyledConfirmDialog.new()
	_recovery_dialog.process_mode = Node.PROCESS_MODE_ALWAYS
	_recovery_dialog.setup("Match recovery", message, "Retry" if retry.is_valid() else "OK", "Close")
	if retry.is_valid():
		_recovery_dialog.confirmed.connect(retry)
	add_child(_recovery_dialog)
	_recovery_dialog.popup()

func _retire_recovery(retry: Callable) -> bool:
	if recovery_session == null or recovery_session.retire():
		return true
	_recovery_notice("Result not settled. " + recovery_session.last_error, retry)
	return false

func _save_and_return() -> void:
	if recovery_session == null or not recovery_session.checkpoint():
		_recovery_notice(recovery_session.last_error if recovery_session != null else "Recovery is unavailable for this match.")
		return
	match_finished.emit("suspended", "back")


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
## True while the arrow preview is SUSPENDED rather than torn down: the player clicked a healer /
## conjurer / recycler out of the preview to direct its ability, so the face tracers stay on screen
## and the preview is restored (toggles intact) the moment that detour ends without an attack.
var _arrow_preview_suspended: bool = false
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
## Absolute engine side occupied by this viewer. Display-space `true` always means "you", while
## graveyard packets name their source in host coordinates.
var viewer_authoritative_side_is_player: bool = false

## HOST/replay: emitted whenever a combat flash arrow is drawn, with board-relative (0..1) endpoints
## and its authored particle/audio IDs so viewers reproduce the presentation on their own board.
signal net_tracer_fired(event: Dictionary)
## Set true by the multiplayer host controller so flash arrows are relayed to viewers.
var emit_net_tracers: bool = false

## HOST-only: emitted when a display-affecting board change happens that fires NO engine signal —
## currently the host player toggling a creature's combat stance during planning (switch_stance is a
## silent property assignment). The LAN host controller connects this to schedule a fresh snapshot
## so guests/spectators see the orientation flip immediately. Dormant in single-player (nothing
## connected), so the local path is unaffected.
signal board_display_changed
## Fires exactly once when the authoritative/viewer opening presentation has completed locally.
## LAN uses it as a readiness acknowledgement; single-player starts immediately afterward.
signal opening_presentation_completed

## Lightweight viewer selection (mirrors the relayed-action shape, not the full state machine).
enum ViewerSel { NONE, HAND_CREATURE, HAND_GEAR, HAND_SPECIAL, ATTACKER, LAUNCHER_SACRIFICE, LAUNCHER_TARGET }
var _v_sel: ViewerSel = ViewerSel.NONE
var _v_hand_index: int = -1
var _v_attacker_inst: int = 0
var _v_launch_sacrifice_inst: int = 0
var _v_stance: Constants.Stance = Constants.Stance.ATTACK
var _v_your_turn: bool = false
## Whether the LOCAL board's player (bottom) side is the one currently acting. Distinct from
## `_v_your_turn`: a spectator is never "you", but still needs to know which side's clock to show.
var _v_active_is_player: bool = false
var _v_phase: Constants.TurnPhase = Constants.TurnPhase.DRAW
var _v_turn: int = 0
## The guest seat's spawn points, restamped from each snapshot (spectators' snapshots carry none).
## Read by the viewer's End Turn confirmation and the hand auto-open/auto-hide parity rules.
var _v_spawn_points: int = 0
## Match-rule snapshot and host-computed legality for the Deck popup's paid draw action.
var _v_match_rules: TCGMatchRules = TCGMatchRules.standard()
var _v_can_purchase_draw: bool = false
var _v_paid_draw_cost: int = 1
var _v_your_economy_effects: Array = []
var _v_their_economy_effects: Array = []
var _v_your_board_aura_effects: Array = []
var _v_their_board_aura_effects: Array = []
## True while the guest's most recent relayed action was an attack ("attack" / "direct"). Used to
## preserve an attacker selection while its authoritative response is in flight.
var _v_last_action_combat: bool = false
## Guards the viewer's auto-end so a single hand-off is relayed per turn rather
## than re-fired on every snapshot while the host's response is in flight. Reset on turn/phase change.
var _v_autoend_sent: bool = false
## Silences the viewer-path sounds (turn chime, card plays, tracer hits) for a viewer whose process
## ALREADY hears the match through a live engine — the tournament referee's self-fed spectator view
## runs beside the authoritative (hidden) engine board, whose BattleAudioPresenter is the one making
## noise; without this every event would sound twice. Set by MultiplayerBattleViewController.
var viewer_audio_muted: bool = false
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
var reward_batch_provider: Callable = Callable()
var postmatch_batch: RefCounted
## Set by the launcher (TCGMainController) for Campaign matches. When true, a
## victory opens the post-game slot machine seeded from the defeated AI's deck,
## scaled by campaign_tier (a Constants.Rarity value).
var is_campaign_mode: bool = false
var campaign_tier: int = Constants.Rarity.COMMON

## The bounty's SEASON, forwarded to the post-game slot machine so its payout is scoped to it
## (an S25 bounty pays S25 cards). -1 outside Campaign mode, which leaves the payout unscoped.
var campaign_season: int = -1
## Tournament context comes from the launcher and its settled bracket, not a fixed match count.
## Only a championship win enables tournament card rewards.
var tournament_active: bool = false

## Required for an active tournament. Called AFTER the reward provider folds this result into
## the bracket; returns active/won/is_final/champion/status_text and match metadata.
var tournament_info_provider: Callable = Callable()

## TUTORIAL: the TutorialLevels.LEVELS entry this match is teaching, or {} (every normal match).
## Must be assigned BEFORE setup_match() — it decides the match manager's scripted-deck flags,
## which have to be in place before the decks are built. Set by TCGMainController._start_battle.
var tutorial_level: Dictionary = {}
## The tutorial hint driver for this match (null outside tutorial matches). Owns the full-screen
## hint popups and the AI action gate; built in setup_match once the match manager exists.
var _tutorial: TutorialDirector = null
var _game_board: GameBoardController = null
var _hand_area: HandAreaController = null
var _combat_log: CombatLogController = null
var _post_game: PostGameController = null
var _card_preview: CardPreviewController = null
var _board_bg: BoardBackground = null
var _attack_arrows_overlay: AttackArrowsOverlay = null
var _floating_combat_text: FloatingCombatText = null
## The resolved opening toss is a modal presentation barrier. The manager remains in SETUP until
## this control finishes, so turns, AI and LAN clocks cannot advance underneath it.
var _opening_presentation: CoinFlipOverlay = null
var _opening_was_presented := false
## Optional presentation-only overrides for reduced motion, fixtures, or a reviewed host preset.
## Result identity and faces are always supplied by this controller after engine resolution.
var opening_presentation_overrides: Dictionary = {}
## LAN authority holds the manager in SETUP until every seated viewer acknowledges the same opening.
var defer_start_after_opening: bool = false
var _opening_local_complete: bool = false

# Hand panel (overlay)
var _hand_panel: PanelContainer = null
## What currently occupies the hand panel. Normally `_hand_area` — the player's cards — but a host
## with no hand to show can mount its own strip in the same slot (see mount_hand_panel), which is
## how the replay screen gets its playback controls to hide and show like a hand.
var _hand_occupant: Control = null
var _hand_peek_catcher: Button = null
var _hand_expanded: bool = false
## True while the hand is dropped to its half position because an Icon is selected.
var _hand_peeking: bool = false
var _hand_slide_tween: Tween = null

# Quit confirmation dialog — built lazily when the player presses X during an active match.
var _quit_confirm: StyledConfirmDialog = null
## Tap/clicking a selected HEAL caster is normally the deselect gesture, so self-targeting uses a
## shared in-scene confirmation with explicit buttons that work equally well on touch and mouse.
var _self_heal_confirm: StyledConfirmDialog = null

## True when this match is paced by the network rather than by the animation-speed setting (a remote
## human on either seat). Such a match never inserts pacing delays — see _apply_animation_speed.
var _remote_paced: bool = false

## is_player(bool) → the DeckDefinition that side brought, and the size its draw pile started at.
## Both are display-only, read by the Deck and Player info popups; the engine plays out of
## board_state's shuffled instance decks and never consults these.
var _deck_defs: Dictionary = {}
var _starting_deck_size: Dictionary = {}

## Match-history replay recorder (null in viewer mode and tutorial lessons). Built in setup_match;
## its finished record is handed to MatchHistoryMgr by _save_match_history.
var _replay_recorder: MatchReplayRecorder = null
## Guards _save_match_history so a match lands in history exactly once (match_ended followed by the
## post-game exit, or a forfeit re-confirmed, must not write twice).
var _history_saved: bool = false
## Profile that owned the match when it started. Deferred finalization may run after a live profile
## switch; stale results are rejected rather than written into whichever profile is active later.
var _history_profile_id: String = ""
## Finalization disconnects recorder sinks. Cache its first result so a failed storage attempt can
## retry the exact same record instead of mixing frozen snapshots/logs with later engine events.
var _history_record: Dictionary = {}
## Local Leave settles economy in the menu exit handler, after the engine records HP-zero defeat.
var _leaving_via_concession: bool = false
## Latched true the first time the in-match Sandbox dev tool is engaged this match. A
## sandbox-touched match is a lab bench, not a result — excluded from match history exactly as
## TCGMainController excludes it from rewards/stats.
var _sandbox_engaged: bool = false
## Display names painted onto the identity squares (LAN host), captured for the history header.
## Empty outside LAN; _history_player_name / _history_opponent_name supply the fallbacks.
var _player_display_name: String = ""
var _opponent_display_name: String = ""
var _history_opponent_card_id: StringName = &""
## The board theme setup_match applied, stored so a replay can rebuild the same felt.
var _board_theme: String = "cyber"
var _player_board_background: StringName = &"none"
var _opponent_board_background: StringName = &"none"

## REPLAY PLAYBACK: scales the lifetime of tracers replayed from recorded snapshots
## (BattleViewerController.replay_tracers), so a 4× replay isn't buried under 2-second arrows.
## 1.0 (the default) leaves live LAN spectating byte-identical.
var viewer_tracer_scale: float = 1.0

# ---------------------------------------------------------------------------
# Sub-controllers (RefCounted helpers managing nodes that live in this tree)
# ---------------------------------------------------------------------------

## Conjure / Recycle / graveyard-view modal menu layer. See GraveyardMenusController.
var _graveyard_menus: GraveyardMenusController = null

## The read-only Deck / Player info popups opened from the deck and identity squares.
## See BattleInfoPopups.
var _info_popups: BattleInfoPopups = null

## Hover / preview layer — card info previews, translucent damage tracers, special / gear
## targeting previews, and the temporary highlight overrides. See BattleHoverPreview.
var _hover: BattleHoverPreview = null

## Sandbox dev mode (toggled at runtime via the combat-log dev console) — flags, Ctrl+Click
## debug menus, reward suppression. See BattleSandboxController.
var _sandbox: BattleSandboxController = null

## Combat-result presentation layer — turns the engine's combat / effect result signals into
## combat-log lines, flash arrows and floating damage / heal numbers. See BattleResultsPresenter.
var _results: BattleResultsPresenter = null

## The audio half of the presentation layer, connected alongside _results in _connect_signals.
## Sound only — see icons_tcg/scripts/battle/battle_audio_presenter.gd.
var _audio: BattleAudioPresenter = null

## LAN guest / spectator interaction layer (snapshot-driven viewer mode). See BattleViewerController.
var _viewer: BattleViewerController = null

## Keyboard / controller cursor — owns where the gold selector is and what the arrows mean.
## Every confirm it makes is routed back through the same handlers a mouse click uses, so the two
## input methods cannot diverge. See BattleKeyboardNav.
var _nav: BattleKeyboardNav = null
## The gold selector ring itself, drawn over whichever square or hand card holds keyboard focus.
var _nav_cursor: BattleCursorOverlay = null

## Forwarding shim for external callers that flip sandbox on the battle controller directly
## (the LAN referee's "Sandbox" toggle — multiplayer_battle_view_controller.referee_set_sandbox).
## Internal code reads/writes _sandbox.sandbox_mode instead.
var sandbox_mode: bool:
	get:
		return _sandbox != null and _sandbox.sandbox_mode
	set(value):
		if _sandbox != null:
			_sandbox.sandbox_mode = value
		# Latched, never cleared: toggling the tools back off does not un-tamper the match.
		if value:
			_sandbox_engaged = true

## Seconds of pause between one visible move and the next, indexed by the Settings popup's
## "Animation Speed" option (MiniGameSettings VIDEO["tcg"]["animation_speed"]): Instant / Fast / Slow.
## Fast (the default) is the pace the battle always ran at, rounded up from the old hardcoded 0.4.
##
## Compatibility alias for MatchAnimation's shared option seconds. It feeds both halves of the pacing:
## TCGMatchManager.ai_action_delay (every AI move) and the player's own sequential-attack pauses.
const ANIM_SPEED_SECONDS: Array[float] = MatchAnimation.STEP_SECONDS
const HAND_PANEL_HEIGHT_RATIO: float = 0.30  # 30% of viewport height
## margin_top(4) + the combat log's touch-aware top bar (34 on desktop, finger-sized on touch).
static func _top_bar_height() -> float:
	return 4.0 + float(CombatLogController.control_height())
## Height of the hand panel in its COLLAPSED state — which is the match's only bottom bar now.
## The board reserves exactly this much at the foot of its column so the bar never covers a row.
static func _hand_bar_height() -> float:
	return HandAreaController.collapsed_height()

## Seconds the hand takes to slide in, out, or down to its half position. The hand used to appear
## and vanish by fading over 0.15s, which read as a pop; this is a travelled slide instead, so the
## eye can follow where the cards went.
const HAND_SLIDE_SECONDS: float = 0.5

## How many distinct card textures the match-start warm may request (see _warm_deck_art).
##
## Warm only a bounded subset of the two decks. These low-priority requests share the artwork
## queue and LRU with visible widgets; the byte limit may evict a texture before the count limit.
## Hands and board previews still resolve artwork on demand rather than depending on warming.
const ART_WARM_BUDGET: int = 72
## Fraction of its own height the hand drops to while an Icon is selected. The hand panel covers the
## back (Icon) row, so picking an Icon used to mean toggling the hand shut with spacebar just to see
## where to put it. At half height the Icon row is uncovered while the cards stay reachable.
const HAND_ICON_PEEK_RATIO: float = 0.5

## The player's chosen pause between moves, in seconds (see ANIM_SPEED_SECONDS). Read live rather
## than cached, so changing the setting from the in-match pause menu takes effect on the next move.
static func animation_delay() -> float:
	return MatchAnimation.step_delay()

# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

func _ready() -> void:
	add_to_group(&"minigame_back_owners")
	# Force the absolute root rendering background black before any UI draws on top.
	RenderingServer.set_default_clear_color(Color.BLACK)
	_sandbox = BattleSandboxController.new(self)
	_graveyard_menus = GraveyardMenusController.new(self)
	_info_popups = BattleInfoPopups.new(self)
	_hover = BattleHoverPreview.new(self)
	_audio = BattleAudioPresenter.new(self)
	_viewer = BattleViewerController.new(self)
	_nav = BattleKeyboardNav.new(self)
	_build_layout()
	_results = BattleResultsPresenter.new(_game_board, _combat_log, _attack_arrows_overlay,
		_floating_combat_text, _cref, _refresh_all, animation_delay, _refresh_presentation_only)
	_graveyard_menus.setup_conjure_menu()

## Hands music back to the menu loop when the battle screen goes away, whichever way it went —
## surrender, victory, the post-game screen, or the CyberGIRL popping the whole layer. Doing it here
## rather than on match_ended is what covers the exits that never produce a match result.
##
## BattleAudioPresenter starts the battle track (on match_started) but deliberately does not stop
## it: it is a RefCounted with no tree notifications of its own, so the one node that reliably
## learns the screen is gone is this controller.
func _exit_tree() -> void:
	_flush_post_match_rewards()
	if recovery_session != null and not recovery_session.retired:
		recovery_session.checkpoint()
	_set_local_pause(false)
	if _results != null:
		_results.cancel_presentations()
	AudioMgr.play_music(&"menu")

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

	# Combat log — top bar always visible; log panel is an overlay (not in vbox). Icons & Minions
	# stamps lines by turn/phase (the default time_mode) and adds the in-match /sandbox dev command on
	# top of the shared DevCheats cheats.
	_combat_log = CombatLogController.new()
	_combat_log.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_combat_log.game_context = DevCheats.Game.ICONS_MINIONS
	_combat_log.card_row_height = CombatLogController.CARD_ROW_HEIGHT
	_combat_log.card_reference_resolver = _resolve_log_card
	# Animation speed is the one setting players reach for mid-match, so it gets a one-press cycler on
	# the top bar instead of living only in Settings → Video.
	_combat_log.show_speed_button = true
	_combat_log.show_info_button = true
	_combat_log.extra_command_help = ["  /sandbox               toggle in-match Sandbox tools (Dev Tools)"]
	_combat_log.exit_requested.connect(_on_exit_button_pressed)
	_combat_log.command_submitted.connect(_on_dev_command)
	vbox.add_child(_combat_log)

	# Game board — always fills the full remaining height between bars
	_game_board = GameBoardController.new()
	_game_board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_game_board.board_slot_clicked.connect(_on_board_slot_clicked)
	_game_board.board_slot_right_clicked.connect(_on_board_slot_right_clicked)
	_game_board.identity_clicked.connect(_on_identity_clicked)
	_game_board.identity_hovered.connect(_hover.on_identity_hovered_preview)
	_game_board.identity_hover_exited.connect(_hover.on_identity_hover_exited_preview)
	_game_board.board_background_clicked.connect(_on_board_background_clicked)
	_game_board.deck_clicked.connect(_on_deck_or_graveyard_clicked)
	_game_board.graveyard_clicked.connect(_graveyard_menus.on_graveyard_clicked)
	vbox.add_child(_game_board)

	# No bottom bar node any more — the collapsed hand panel IS the bar. The board still reserves
	# its height at the foot of the column, so the bar overlays empty space rather than a card row.
	var bar_reserve := Control.new()
	bar_reserve.size_flags_vertical = Control.SIZE_SHRINK_END
	bar_reserve.custom_minimum_size = Vector2(0, _hand_bar_height())
	bar_reserve.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(bar_reserve)

	# Attach the combat log expandable panel as an overlay on top of the board.
	# Must be called after margin is added so we have the correct parent reference.
	_combat_log.attach_overlay(self, _top_bar_height())

	# Hand overlay — anchored to the very bottom of the viewport. With the bottom bar gone the cards
	# now border the screen edge directly, with no bar padding beneath them.
	# Fully opaque gray panel that floats over the board (does not resize it).
	var hand_panel_style: StyleBoxFlat = StyleBoxFlat.new()
	hand_panel_style.bg_color = Color(0.133, 0.133, 0.133, 0.5)  # #222222 at 50%
	hand_panel_style.border_color = Color(0.3, 0.3, 0.3, 0.6)
	hand_panel_style.border_width_top = 2
	hand_panel_style.corner_radius_top_left = 6
	hand_panel_style.corner_radius_top_right = 6
	hand_panel_style.content_margin_top = 2
	# Zero, not 2: with the bottom bar gone the cards are meant to border the very bottom of the
	# screen, so the panel keeps no padding beneath them.
	hand_panel_style.content_margin_bottom = 0
	hand_panel_style.content_margin_left = 4
	hand_panel_style.content_margin_right = 4
	_hand_panel = PanelContainer.new()
	_hand_panel.anchor_left = 0.0
	_hand_panel.anchor_right = 1.0
	_hand_panel.anchor_top = 1.0
	_hand_panel.anchor_bottom = 1.0
	_hand_panel.offset_left = 0.0
	_hand_panel.offset_right = 0.0
	# Opens COLLAPSED — i.e. as the bottom bar — because _hand_expanded starts false. Sizing the
	# panel to the full hand here instead would paint a bar's worth of content in a 30%-tall panel
	# until the first phase change slid it.
	_hand_panel.offset_top = -_hand_bar_height()
	_hand_panel.offset_bottom = 0.0
	# Hand sits above the board (element pips draw at z 1), attack arrows (5) and
	# floating combat text (6) so nothing paints over the player's cards.
	# Stays below the hover card preview (z 100), which must float over the hand.
	_hand_panel.z_index = 10
	# Always on screen: collapsed, this panel is the bottom bar.
	_hand_panel.visible = true
	_hand_panel.add_theme_stylebox_override("panel", hand_panel_style)
	add_child(_hand_panel)

	_hand_area = HandAreaController.new()
	_hand_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hand_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hand_area.hand_card_clicked.connect(_on_hand_card_clicked)
	# The cursor holds a reference to a card TILE, and every hand rebuild frees and replaces them —
	# re-point it once the new tiles exist rather than leaving it framing a freed node.
	_hand_area.hand_rebuilt.connect(_on_hand_rebuilt)
	# The hand owns END and its own show/hide controls now that there is no bottom bar.
	_hand_area.end_phase_pressed.connect(_on_end_phase_pressed)
	_hand_area.paid_draw_pressed.connect(purchase_draw_from_hand)
	_hand_area.peek_requested.connect(func() -> void: _set_hand_peek(true))
	_hand_area.collapse_requested.connect(func() -> void: set_hand_expanded(false))
	_hand_area.expand_requested.connect(func() -> void: set_hand_expanded(true))
	_hand_panel.add_child(_hand_area)
	_hand_area.set_collapsed(not _hand_expanded)
	_hand_occupant = _hand_area

	# While the hand is half-dropped, the whole visible panel is one large touch target. The first
	# tap restores it; normal card controls become interactive again once it is fully raised.
	_hand_peek_catcher = Button.new()
	_hand_peek_catcher.name = "HandPeekExpandTarget"
	_hand_peek_catcher.text = ""
	_hand_peek_catcher.flat = true
	_hand_peek_catcher.focus_mode = Control.FOCUS_NONE
	_hand_peek_catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hand_peek_catcher.visible = false
	_hand_peek_catcher.pressed.connect(func() -> void: set_hand_expanded(true))
	_hand_panel.add_child(_hand_peek_catcher)

	# Post-game overlay (hidden by default). Sits above everything else — the
	# board's element pips draw at z 1, the hand at 10, arrows (5), combat text
	# (6) and the hover preview (100). The results screen is modal and must have
	# nothing painted over it, so it takes the top z_index of all battle overlays —
	# expressed against the pause menu's own z rather than as a literal, because the
	# LAN authority keeps running while a local menu is open and can end the match beneath it.
	_post_game = PostGameController.new()
	_post_game.z_index = PauseOverlay.OVERLAY_Z_INDEX + 100
	_post_game.visible = false
	_post_game.back_requested.connect(_on_back_to_menu)
	add_child(_post_game)

	# Attack arrows overlay — full-rect, passes mouse events through, draws above the board
	_attack_arrows_overlay = AttackArrowsOverlay.new()
	_attack_arrows_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_attack_arrows_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_attack_arrows_overlay.z_index = 5
	_attack_arrows_overlay.flash_request_added.connect(_on_authored_flash_request)
	add_child(_attack_arrows_overlay)

	# Floating combat text — renders above arrows, below UI panels
	_floating_combat_text = FloatingCombatText.new()
	_floating_combat_text.set_anchors_preset(Control.PRESET_FULL_RECT)
	_floating_combat_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_floating_combat_text.z_index = 6
	add_child(_floating_combat_text)

	# Keyboard / controller selector. Added after the hand (z 10) and before the card preview (z 100)
	# so it frames a focused hand card without being painted over, and never covers the preview.
	_nav_cursor = BattleCursorOverlay.new()
	add_child(_nav_cursor)
	_nav.attach_cursor(_nav_cursor)

	# Card preview overlay — floats over everything, ignores all mouse input
	_card_preview = CardPreviewController.new()
	_card_preview.match_context = true
	_card_preview.hand_rect_provider = func() -> Rect2: return _hand_area.get_global_rect() if is_instance_valid(_hand_area) else Rect2()
	add_child(_card_preview)

	# Wire board and hand hover signals to the preview
	_game_board.board_slot_hovered.connect(_hover.on_slot_hovered)
	_game_board.board_slot_hover_exited.connect(_hover.on_slot_hover_exited)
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
	p_remote_player_one: bool = false,
	p_rules: TCGMatchRules = null,
	player_board_background: StringName = &"none",
	opponent_board_background: StringName = &"none",
	restored_manager: TCGMatchManager = null,
	restored_tutorial_state: Dictionary = {}
) -> void:
	_player_guild = player_guild
	_opponent_guild = opponent_guild
	_season_filter = p_season_filter
	_apply_board_theme(board_theme)
	_apply_half_board_backgrounds(player_board_background, opponent_board_background)

	match_manager = restored_manager if restored_manager != null else TCGMatchManager.new()
	add_child(match_manager)
	# TUTORIAL: the scripted-deck flags must be set BEFORE match_manager.setup_match() below —
	# that call is what shuffles (or, scripted, reverses) the opponent's deck and would otherwise
	# destroy the authored wave order. The AI HP override and the hint director follow after it,
	# once the board state exists.
	if not tutorial_level.is_empty():
		match_manager.scripted_opponent_deck = true
		match_manager.ai_max_spawns_per_turn = int(tutorial_level.get("ai_max_spawns_per_turn", -1))
	# A remote (human) opponent gets no AI pacing delay — its actions arrive over the network
	# and are applied as they come, so the host stays responsive between relayed inputs. A both-seats
	# remote (tournament refereed) match is likewise driven entirely by relayed input.
	_remote_paced = p_remote_opponent or p_remote_player_one
	_apply_animation_speed()
	# Live-follow the Settings popup's Animation Speed row: it can be changed from the pause overlay
	# without leaving the match, and the next move should already run at the new pace.
	if not MiniGameSettings.video_changed.is_connected(_on_minigame_video_changed):
		MiniGameSettings.video_changed.connect(_on_minigame_video_changed)

	_connect_signals()
	if restored_manager == null:
		match_manager.setup_match(player_deck, opponent_deck, ai_personality, p_season_filter,
			p_remote_opponent, p_seed, p_remote_player_one, p_rules)
	# Kept for the in-match Deck / Player info popups: the decks each side brought and the size each
	# draw pile started at (read now, before start_match deals the opening hands out of them).
	_deck_defs = {true: player_deck, false: opponent_deck}
	_warm_deck_art(player_deck, opponent_deck)
	_starting_deck_size = {
		true: match_manager.board_state.get_deck(true).size(),
		false: match_manager.board_state.get_deck(false).size(),
	}
	# TUTORIAL: pin the trainer AI's identity square to the lesson HP (20) so every lesson wraps
	# up quickly, and stand up the hint director now that the match manager and board exist. The
	# player keeps the normal 100 HP — the lessons are forgiving in exactly one direction.
	if not tutorial_level.is_empty():
		if restored_manager == null:
			match_manager.board_state.opponent_hp = TutorialLevels.AI_HP
			match_manager.board_state.opponent_max_hp = TutorialLevels.AI_HP
		_tutorial = TutorialDirector.new()
		add_child(_tutorial)
		_tutorial.setup(self, tutorial_level)
		if not restored_tutorial_state.is_empty(): _tutorial.restore_recovery(restored_tutorial_state)
		_tutorial.recovery_changed.connect(_request_checkpoint)

	# opponent_profile_card_id (when set, e.g. a Campaign bounty) pins the AI identity square to
	# the exact card art the player saw on the poster; otherwise the board derives its own.
	_history_opponent_card_id = opponent_profile_card_id if opponent_profile_card_id != &"" else opponent_deck.get_profile_card_id(CardDatabase)
	_game_board.setup(match_manager.board_state, player_guild, opponent_guild, player_deck, opponent_deck, opponent_profile_card_id)
	_force_all_containers_transparent()

	# Match-history replay recorder: rides the same engine signals the LAN snapshot seam uses,
	# capturing spectator-view snapshots plus the rendered combat log for the profile's Match
	# History (Player Profile → Stats). A tutorial lesson is a teaching script, not a match —
	# skipped here exactly as it sits outside the reward economy.
	_history_saved = false
	_history_profile_id = str(ProfileMgr.get_profile_id()) if ProfileMgr.has_profile() else ""
	_history_record.clear()
	_leaving_via_concession = false
	_sandbox_engaged = false
	if tutorial_level.is_empty():
		_replay_recorder = MatchReplayRecorder.new()
		_replay_recorder.setup(self)

	if restored_manager == null:
		call_deferred("_start_match")
	else:
		_starting_deck_size = {true: player_deck.card_ids.size(), false: opponent_deck.card_ids.size()}
		if match_manager.match_state in [TCGMatchManager.MatchState.VICTORY, TCGMatchManager.MatchState.DEFEAT]:
			_on_match_ended.call_deferred("victory" if match_manager.match_state == TCGMatchManager.MatchState.VICTORY else "defeat")
		else:
			_on_phase_changed(match_manager.current_phase)
			_on_play_phase_started(match_manager.active_spawn_points)
			_show_pause_overlay.call_deferred()
			AudioMgr.play_music(&"battle", 0.8)

func _start_match() -> void:
	if match_manager == null or match_manager.match_state != TCGMatchManager.MatchState.SETUP:
		return
	var toss := CoinFlipOverlay.new()
	var first_index := 0 if match_manager.player_goes_first else 1
	var request: Dictionary = CoinFlipOverlay.tcg_opening_request(first_index,
		&"player" if match_manager.player_goes_first else &"opponent",
		"YOU GO FIRST" if match_manager.player_goes_first else "OPPONENT GOES FIRST")
	request.merge(opening_presentation_overrides, true)
	toss.configure(request)
	_opening_presentation = toss
	add_child(toss)
	var completion: Array = await toss.completed
	_opening_presentation = null
	if completion.size() < 2 or not bool(completion[1]):
		return
	_opening_local_complete = true
	opening_presentation_completed.emit()
	if defer_start_after_opening:
		return
	if is_inside_tree() and match_manager != null \
			and match_manager.match_state == TCGMatchManager.MatchState.SETUP:
		match_manager.start_match()


## Releases a LAN-authoritative match after its presentation barrier is satisfied.
func release_opening_start() -> bool:
	if not _opening_local_complete or match_manager == null \
			or match_manager.match_state != TCGMatchManager.MatchState.SETUP:
		return false
	defer_start_after_opening = false
	match_manager.start_match()
	return true

## The DeckDefinition a side brought to this match, or null (viewer mode / before setup_match).
func deck_def_for(is_player: bool) -> DeckDefinition:
	return _deck_defs.get(is_player, null) as DeckDefinition

## How many cards that side's draw pile held before the opening hands were dealt (0 when unknown).
func starting_deck_size(is_player: bool) -> int:
	return int(_starting_deck_size.get(is_player, 0))

## Pushes the current Animation Speed setting onto the running match. A network-paced match keeps a
## zero delay regardless: its moves arrive when the wire delivers them, and adding a local pause on
## top would only make the host lag behind its own opponent.
func _apply_animation_speed() -> void:
	if match_manager == null:
		return
	match_manager.ai_action_delay = 0.0 if _remote_paced else animation_delay()

func _on_minigame_video_changed(game: StringName, key: StringName) -> void:
	# An empty key means "every row in that game changed" (a Reset-to-Defaults), which includes ours.
	if game == &"tcg" and (key == &"animation_speed" or key == &""):
		_apply_animation_speed()

## Paints both identity squares with explicit usernames + avatars (multiplayer host side), so the
## opponent square shows the joined player's account rather than the deck's faction face. Safe to
## call any time after setup_match (the board + squares already exist).
func set_identity_profiles(player_name: String, player_pic_id: StringName, opponent_name: String, opponent_pic_id: StringName) -> void:
	# Remembered for the match-history header, so a LAN match lists the real usernames.
	_player_display_name = player_name
	_opponent_display_name = opponent_name
	if _game_board == null:
		return
	_game_board.set_side_identity(true, player_name, player_pic_id)
	_game_board.set_side_identity(false, opponent_name, opponent_pic_id)

# ---------------------------------------------------------------------------
# Viewer mode setup + snapshot rendering (LAN guest / spectator)
#
# SCOPE: the viewer surface ENDS at the turn-clock readout below. _apply_board_theme,
# _force_all_containers_transparent and _connect_signals sit under this banner by accident of
# ordering, not because they are viewer code — _connect_signals in particular is the GLOBAL
# match-manager signal wiring for the whole controller (phase flow, play, combat, elements).
# Anyone sizing this section for extraction should count to the turn-clock, not to the next banner.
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
	opponent_pic_id: StringName,
	p_match_rules: TCGMatchRules = null,
	player_board_background: StringName = &"none",
	opponent_board_background: StringName = &"none"
) -> void:
	is_viewer = true
	is_spectator = p_is_spectator
	_player_guild = player_guild
	_opponent_guild = opponent_guild
	_v_match_rules = (p_match_rules if p_match_rules != null else TCGMatchRules.standard()).validated_copy()
	_apply_board_theme(board_theme)
	_apply_half_board_backgrounds(player_board_background, opponent_board_background)

	# A fresh, display-only board state; snapshots replace it wholesale on every update.
	_game_board.setup(TCGBoardState.new(), player_guild, opponent_guild)
	_force_all_containers_transparent()

	# Both player squares show real usernames + avatars (overriding the faction-name default).
	_game_board.set_side_identity(true, player_name, player_pic_id)
	_game_board.set_side_identity(false, opponent_name, opponent_pic_id)

	interaction_state = InteractionState.WAITING
	_hand_area.set_end_phase_visible(false)
	if is_spectator:
		# Spectators have no hand and no phase to end — collapse to the bar and leave it there.
		set_hand_expanded(false)
	if not replay_mode:
		_combat_log.add_event("Spectating LAN match" if is_spectator else "Joined LAN match", "normal", "match")

	# Battle music. The engine path starts it from BattleAudioPresenter.on_match_started, but no
	# engine runs here — without this a guest/spectator (and a replay) sat through the whole match
	# on the menu loop the previous screen left playing. play_music no-ops when the track is already
	# up (the referee's hidden engine starts it too), and _exit_tree hands the menu track back on
	# the way out exactly as it does for the engine path.
	AudioMgr.play_music(&"battle", 0.8)

## REPLAY PLAYBACK: true when this viewer renders a recorded match rather than a live LAN one.
## Set by ReplayPlaybackScreen BEFORE setup_viewer. Only presentation branches read it (the LAN
## join line above, the quit-prompt copy).
var replay_mode: bool = false

## REPLAY PLAYBACK: appends one recorded combat-log line, keeping the prefix captured when the
## line was first logged live (so a replayed log is byte-identical to the original).
func viewer_log_line(prefix: String, text: String, event_type: String) -> void:
	if _combat_log != null:
		_combat_log.add_event_prerendered(prefix, text, event_type)

## REPLAY PLAYBACK: wipes the viewer's combat log (a restart replays the lines from the top).
func viewer_clear_log() -> void:
	if _combat_log != null:
		_combat_log.clear()

## Applies one authoritative board snapshot (see net_match_bridge SNAPSHOT SCHEMA). Rebuilds the
## board, refreshes the guest's hand, flashes any just-played card, and resyncs the turn clock.
func apply_snapshot(snapshot: Dictionary) -> void:
	if not is_viewer or _game_board == null:
		return
	_present_viewer_opening(snapshot)
	if _graveyard_menus != null:
		_graveyard_menus.cancel_viewer_graveyard_action_on_snapshot()
	var you: Dictionary = snapshot.get("you", {})
	var them: Dictionary = snapshot.get("them", {})
	if snapshot.has("match_rules"):
		_v_match_rules = TCGMatchRules.from_dict(snapshot.get("match_rules", {}))
	var bs: TCGBoardState = TCGBoardState.new()
	bs.icons_targetable_while_spawning = _v_match_rules.icons_targetable_while_spawning
	bs.minions_targetable_while_spawning = _v_match_rules.minions_targetable_while_spawning
	bs.attack_shield_regen_rate = _v_match_rules.attack_shield_regen_rate
	bs.defense_shield_regen_rate = _v_match_rules.defense_shield_regen_rate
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
	_v_spawn_points = int(snapshot.get("spawn_points", 0))
	_v_can_purchase_draw = bool(snapshot.get("can_purchase_draw", false))
	_v_paid_draw_cost = int(snapshot.get("paid_draw_cost", _v_match_rules.paid_draw_sp_cost))
	_v_your_economy_effects = snapshot.get("you_economy_effects", [])
	_v_their_economy_effects = snapshot.get("their_economy_effects", [])
	_v_your_board_aura_effects = snapshot.get("you_board_aura_effects", [])
	_v_their_board_aura_effects = snapshot.get("their_board_aura_effects", [])
	var turn_boundary: bool = _v_turn != prev_turn or _v_phase != prev_phase
	# A new turn or phase clears the once-per-turn auto-end guard and the attack-recency latch.
	if turn_boundary:
		_v_autoend_sent = false
		_v_last_action_combat = false
	# The turn chime the host hears off turn_started — a viewer's turn boundary is the snapshot
	# that advances the turn counter.
	if _v_turn != prev_turn:
		_viewer.play_sfx(&"turn_start")
	_v_active_is_player = bool(snapshot.get("active_is_player", false))
	_mp_turn_seconds_left = float(snapshot.get("turn_seconds_left", -1.0))
	_update_timer_label()

	# A fresh authoritative state normally invalidates any in-progress selection. Preserve an
	# in-progress attacker selection across the update, though, so a stance toggle or a resolved
	# swing (both round-trip through the host and return as a new snapshot) doesn't drop the guest's
	# selected attacker mid-planning — the host likewise re-selects a multi-speed attacker between
	# its swings. Only restore it while it is still the guest's turn and the attacker is still on
	# the board and able to act. (The one-phase turn plays combat inside PLAY.)
	var prev_sel: ViewerSel = _v_sel
	var prev_attacker_inst: int = _v_attacker_inst
	_viewer.clear_selection()
	if (not is_spectator and prev_sel == ViewerSel.ATTACKER and prev_attacker_inst != 0
			and _v_your_turn and _v_phase == Constants.TurnPhase.PLAY):
		var atk: TCGCardInstance = _viewer.find_creature_by_net_id(true, prev_attacker_inst)
		if atk != null and atk.can_attack():
			_v_sel = ViewerSel.ATTACKER
			_v_attacker_inst = prev_attacker_inst
			_v_stance = atk.stance
			_viewer.highlight_attacker_selection(atk)

	if not is_spectator:
		_viewer.rebuild_hand(you.get("hand", []), _v_spawn_points)
		# Hand slide parity with single-player: auto-open once at the start of the guest's own
		# turn (skipped when a full despawn left nothing to spend — _on_play_phase_started's rule),
		# auto-close once when the turn passes back, and tuck the hand away the moment the last
		# spawn point is spent (_autohide_hand_if_spent's rule). The first two act only on a turn
		# boundary so mid-turn snapshots never fight the guest's own manual toggling.
		if turn_boundary and _v_your_turn and _v_phase == Constants.TurnPhase.PLAY \
				and not _hand_expanded and _v_spawn_points > 0:
			_toggle_hand()
		elif turn_boundary and not _v_your_turn and _hand_expanded:
			_toggle_hand()
		elif _v_your_turn and _v_phase == Constants.TurnPhase.PLAY \
				and _v_spawn_points <= 0 and _hand_expanded:
			_toggle_hand()

	# Rebuild the hand BEFORE asking whether the turn has actions. The old order tested the prior
	# snapshot's hand, which left some LAN turns open after their final play. Run on every own-turn
	# snapshot so actionless openings and final card plays auto-end too, not only final attacks.
	if not is_spectator and _v_your_turn and _v_phase == Constants.TurnPhase.PLAY \
			and _v_sel != ViewerSel.ATTACKER:
		if not _viewer.maybe_autoend_turn():
			_paint_attacker_highlights(_viewer.get_selectable_attackers())

	var flash: Dictionary = snapshot.get("flash", {})
	if not flash.is_empty():
		_viewer.flash(flash)

	# Replay any combat damage tracers the host recorded since the last snapshot.
	var tracer_log: Array = snapshot.get("log", [])
	if not tracer_log.is_empty():
		_viewer.replay_tracers(tracer_log)

	_viewer.update_bottom_bar()


## Viewer-side copy of the authoritative opening. It is deliberately nonblocking for the host:
## seated input is locally gated by the overlay, while spectators never participate in readiness.
## A late join receives `opening_pending == false` and goes straight to the live board.
func _present_viewer_opening(snapshot: Dictionary) -> void:
	if _opening_was_presented or replay_mode or not bool(snapshot.get("opening_pending", false)):
		return
	var index := clampi(int(snapshot.get("opening_result_index", 0)), 0, 1)
	var toss := CoinFlipOverlay.new()
	var request: Dictionary = CoinFlipOverlay.tcg_opening_request(index,
		StringName("side_%d" % int(snapshot.get("opening_side", 1))),
		str(snapshot.get("opening_result_text", "OPENING SIDE RESOLVED")))
	request.merge(opening_presentation_overrides, true)
	toss.configure(request)
	_opening_was_presented = true
	_opening_presentation = toss
	toss.completed.connect(func(_result_id: StringName, shown: bool) -> void:
		if _opening_presentation == toss:
			_opening_presentation = null
		if shown:
			opening_presentation_completed.emit())
	add_child(toss)

## HOST: a flash arrow was just drawn on the live board. Normalize its endpoints to board-relative
## (0..1) fractions and re-emit so the multiplayer host controller can relay them to viewers, who
## map the fractions back onto their own (possibly vertically mirrored) board. No-op unless the LAN
## host enabled relaying.
func _on_authored_flash_request(request: AttackArrowsOverlay.FlashRequest) -> void:
	_on_flash_arrow_added(request.from_global,request.to_global,request.damage,request.element,
		request.attack_type,request.tracer_particle_id,request.impact_particle_id,request.sound_effect_id,request.offset,
		{"shape":request.shape,"scale":request.vfx_scale,"beam":request.tracer_options,
		"cast":str(request.cast_sound_id),"impact_audio":request.authored_audio_at_impact})

func _on_flash_arrow_added(from_global: Vector2, to_global: Vector2, damage: int,
		element: Constants.ElementType, attack_type: int, tracer_particle_id: StringName,
		impact_particle_id: StringName, sound_effect_id: StringName, offset: Vector2, visual: Dictionary = {}) -> void:
	# Fires for the LAN host (emit_net_tracers) AND whenever a replay recorder is listening — the
	# recorder consumes the same board-relative tracer events the LAN viewers do.
	if (not emit_net_tracers and _replay_recorder == null) or _game_board == null:
		return
	var rect: Rect2 = _game_board.get_global_rect()
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	net_tracer_fired.emit({
		"fx": (from_global.x - rect.position.x) / rect.size.x,
		"fy": (from_global.y - rect.position.y) / rect.size.y,
		"tx": (to_global.x - rect.position.x) / rect.size.x,
		"ty": (to_global.y - rect.position.y) / rect.size.y,
		# Additive normalized vector fields preserve parallel lanes in LAN/replay. Older events omit
		# them and new viewers safely use the center lane.
		"ox": offset.x / rect.size.x,
		"oy": offset.y / rect.size.y,
		"dmg": damage,
		"el": int(element),
		# Damage type, so the spectator's tracer keeps the same melee-bar / dart-run / spell-wave
		# silhouette. Older peers omit it and the viewer falls back to the classic arrow.
		"at": attack_type,
		"tp": str(tracer_particle_id),
		"ip": str(impact_particle_id),
		"sfx": str(sound_effect_id),
		"visual": visual.duplicate(true),
	})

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
	if _hover != null: _hover.update_area_direction()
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
	_board_theme = board_theme
	if _board_bg == null:
		return
	match board_theme:
		"parchment":
			_board_bg.apply_parchment_theme()
		_:
			_board_bg.apply_cyber_theme()

func _apply_half_board_backgrounds(player_id: StringName, opponent_id: StringName) -> void:
	_player_board_background = player_id
	_opponent_board_background = opponent_id
	if _board_bg == null:
		return
	var profile: Node = get_node_or_null("/root/ProfileMgr")
	if profile == null or not profile.has_method("get_board_background_texture"):
		_board_bg.set_half_backgrounds(null, null)
		return
	_board_bg.set_half_backgrounds(
		profile.get_board_background_texture(player_id),
		profile.get_board_background_texture(opponent_id))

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

## Wires EVERY match-manager signal for the whole controller — phase flow, play phase, combat,
## elements, direct damage. Despite sitting under the viewer banner above, none of this is
## viewer-specific.
func _connect_signals() -> void:
	match_manager.direct_volley_hit_started.connect(func(card: TCGCardInstance) -> void: _game_board.highlight_valid_targets([card], "selected"))
	match_manager.direct_volley_hit_completed.connect(func(_card: TCGCardInstance) -> void: _game_board.clear_all_highlights())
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
	match_manager.consumable_expired.connect(_on_consumable_expired)
	match_manager.consumable_healed.connect(_on_consumable_healed)
	match_manager.special_played.connect(_on_special_played)
	match_manager.conjure_resolved.connect(_on_conjure_resolved)
	match_manager.recycle_resolved.connect(_on_recycle_resolved)
	match_manager.restless_bones_resolved.connect(_on_restless_bones_resolved)

	# Combat phase
	match_manager.player_combat_action_needed.connect(_on_combat_action_needed)
	match_manager.player_direct_attacks_pending.connect(_on_direct_attacks_pending)
	match_manager.player_all_attacks_resolved.connect(_on_all_attacks_resolved)
	match_manager.attack_resolved.connect(_results.on_attack_resolved)
	match_manager.parry_resolved.connect(_results.on_parry_resolved)
	match_manager.momentum_chain.connect(_results.on_momentum_chain)
	match_manager.splash_resolved.connect(_results.on_splash_resolved)
	match_manager.splash_heal_resolved.connect(_results.on_splash_heal_resolved)
	match_manager.creature_killed.connect(_results.on_creature_killed)
	match_manager.creature_stunned.connect(_results.on_creature_stunned)
	match_manager.creature_frozen.connect(_results.on_creature_frozen)

	# Elements
	match_manager.element_stack_applied.connect(_results.on_element_applied)
	match_manager.burn_tick.connect(_results.on_burn_tick)
	match_manager.poison_tick.connect(_results.on_poison_tick)
	match_manager.storm_tick.connect(_results.on_storm_tick)
	match_manager.environment_pulse.connect(_results.on_environment_pulse)
	match_manager.forward_order_started.connect(_results.on_forward_order_started)
	match_manager.sanguine_drain.connect(_results.on_sanguine_drain)

	# Direct player damage
	match_manager.direct_damage_dealt.connect(_results.on_direct_damage_dealt)

	# Other
	match_manager.shield_reset.connect(_results.on_shield_reset)
	match_manager.deckout_damage.connect(_results.on_deckout)
	match_manager.despawn_applied.connect(_results.on_despawn_applied)
	match_manager.creature_state_changed.connect(_results.on_creature_state_changed)
	match_manager.creature_stance_changed.connect(_results.on_creature_stance_changed)

	# Coverage additions (0.5.6): draws, upkeep payouts, OVERHEAL_PER_UNSPENT_TURN, status wear-off, the turn-clock
	# timeout, and the four kill/death-trigger signals that used to render silently.
	match_manager.cards_drawn.connect(_results.on_cards_drawn)
	match_manager.upkeep_resolved.connect(_results.on_upkeep_resolved)
	match_manager.take_root_banked.connect(_results.on_take_root_banked)
	match_manager.creature_status_cleared.connect(_results.on_creature_status_cleared)
	match_manager.turn_time_expired.connect(_results.on_turn_time_expired)
	match_manager.bloodlust_triggered.connect(_results.on_bloodlust_triggered)
	match_manager.soul_trap_triggered.connect(_results.on_soul_trap_triggered)
	match_manager.overshield_on_kill_triggered.connect(_results.on_overshield_on_kill_triggered)
	match_manager.bonehunter_triggered.connect(_results.on_bonehunter_triggered)
	match_manager.soul_reaper_triggered.connect(_results.on_soul_reaper_triggered)
	match_manager.gear_looted.connect(_results.on_gear_looted)
	match_manager.gear_disabled.connect(_results.on_gear_disabled)
	match_manager.scraphunter_triggered.connect(_results.on_scraphunter_triggered)

	# Audio. A separate presenter over the same signals — see BattleAudioPresenter for why the
	# sound rules live in one file rather than being scattered through the handlers above.
	match_manager.match_started.connect(_audio.on_match_started)
	match_manager.match_ended.connect(_audio.on_match_ended)
	match_manager.turn_started.connect(_audio.on_turn_started)
	match_manager.creature_spawned.connect(_audio.on_creature_spawned)
	match_manager.gear_equipped.connect(_audio.on_gear_equipped)
	match_manager.special_played.connect(_audio.on_special_played)
	match_manager.attack_resolved.connect(_audio.on_attack_resolved)
	match_manager.parry_resolved.connect(_audio.on_parry_resolved)
	match_manager.splash_resolved.connect(_audio.on_splash_resolved)
	match_manager.direct_damage_dealt.connect(_audio.on_direct_damage_dealt)
	match_manager.creature_killed.connect(_audio.on_creature_killed)
	match_manager.upkeep_resolved.connect(_audio.on_upkeep_audio)
	match_manager.bloodlust_triggered.connect(func(card):_audio.on_keyword_resolved(card,&"BLOODLUST"))
	match_manager.soul_trap_triggered.connect(func(card,amount):
		if amount>0:_audio.on_keyword_resolved(card,&"SOUL_TRAP"))
	match_manager.bonehunter_triggered.connect(func(card):_audio.on_keyword_resolved(card,&"OVERSHIELD_ON_DEATH"))
	match_manager.take_root_banked.connect(func(card,amount):
		if amount>0:_audio.on_keyword_resolved(card,&"OVERHEAL_PER_UNSPENT_TURN"))
	match_manager.conjure_resolved.connect(func(card,result):_audio.on_recovery_audio(card,result,&"RAISE_DEAD"))
	match_manager.recycle_resolved.connect(func(card,result):_audio.on_recovery_audio(card,result,&"RECYCLE"))


# ---------------------------------------------------------------------------
# Refresh helpers
# ---------------------------------------------------------------------------

## True between a _refresh_all() request and the coalesced repaint that serves it. See _refresh_all.
var _refresh_all_queued: bool = false
var _refresh_requires_checkpoint := false

## Requests a full board + hand-count repaint, COALESCED to one per frame.
##
## Resolving a single attack emits up to 22 engine signals (attack_resolved, element_stack_applied,
## creature_stunned, creature_killed, shield_reset, …) and every BattleResultsPresenter handler ends
## here. Godot signals are synchronous, so this used to run 22 full 18-slot repaints in one frame —
## and refresh_full_board() is not a pure repaint: it re-derives every creature's aura bonuses and
## rewrites current_shield first, so the work was ~22x redundant rather than cheap.
##
## Coalescing is safe against the one ordering hazard worth checking: callers that repaint and then
## re-apply highlights. Highlights are written to the SLOT's own stylebox and only ever land on
## occupied slots (highlight_valid_targets resolves each one from a live creature), while the only
## thing that resets that stylebox is clear_display(), which runs on EMPTY slots. So a repaint landing
## after a highlight pass cannot wipe it.
##
## Callers needing a guaranteed-synchronous repaint (the click handlers, which repaint mid-sequence)
## still call _game_board.refresh_full_board() directly, exactly as before.
func _refresh_all() -> void:
	_queue_board_refresh(true)

func _refresh_presentation_only() -> void:
	_queue_board_refresh(false)

func _queue_board_refresh(requires_checkpoint: bool) -> void:
	if match_manager == null or match_manager.board_state == null or _game_board == null:
		return
	# A genuine state refresh upgrades queued cosmetic work in either arrival order.
	_refresh_requires_checkpoint = _refresh_requires_checkpoint or requires_checkpoint
	if _refresh_all_queued:
		return
	_refresh_all_queued = true
	# Deferred, not skipped: Godot flushes the deferred queue before drawing, so the repaint still
	# lands in THIS frame. Nothing stale is ever presented — it just happens once, after the whole
	# signal cascade has settled, instead of once per signal.
	_run_queued_refresh_all.call_deferred()

## Kicks both decklists through the threaded texture loader at match setup, so the art is resident
## before a card ever reaches a board slot.
##
## Board art resolves through the SYNCHRONOUS getter — card_slot's repaint and the AI-play flash —
## and a cache miss there falls through to a main-thread load() of a 756x512 lossy image, a few
## milliseconds each on the integrated-GPU target. The player's own cards are warmed for free by the
## hand tiles, which already load async, so the misses that actually land in play are the OPPONENT's:
## every first-time AI spawn pays one, several times a match. Warming here spends those loads on the
## ResourceLoader's background thread during the mulligan and coin flip instead.
##
## Fire-and-forget by design: the callback drops the texture, because the point is the shared cache
## it fills on the way, not the result. Cards with no art cost one probe and are then negative-cached.
func _warm_deck_art(player_deck: DeckDefinition, opponent_deck: DeckDefinition) -> void:
	# No tree means no threaded loader to defer to (and the headless sim never builds this screen).
	if not is_inside_tree():
		return
	var warmed: Dictionary = {}
	# One shared sink for every request: the cache the loader fills on the way is the whole point,
	# so the delivered texture is deliberately dropped.
	var discard: Callable = func(_tex: Texture2D) -> void: pass
	# Opponent first: its art is the art that is actually missing when a spawn lands.
	for deck: DeckDefinition in [opponent_deck, player_deck]:
		if deck == null:
			continue
		for card_id: StringName in deck.card_ids:
			if card_id == &"" or warmed.has(card_id):
				continue
			if warmed.size() >= ART_WARM_BUDGET:
				return
			warmed[card_id] = true
			CardDatabase.get_active_card_texture_async(card_id, discard)

## The coalesced body of _refresh_all(). Re-checks the same guards: a match can be torn down between
## the request and the flush.
func _run_queued_refresh_all() -> void:
	var requires_checkpoint := _refresh_requires_checkpoint
	_refresh_requires_checkpoint = false
	_refresh_all_queued = false
	if requires_checkpoint: _request_checkpoint()
	if match_manager == null or match_manager.board_state == null or _game_board == null:
		return
	_game_board.refresh_full_board()
	# Catches the spends that repaint through the engine signals rather than through
	# _refresh_after_action — a Conjure Minion paying its resurrect cost out of combat, most
	# notably. Idempotent: a no-op whenever the hand is already tucked away.
	_autohide_hand_if_spent()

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
	var draw_visible: bool = match_manager.rules != null \
		and match_manager.rules.cards_per_paid_draw > 0
	_hand_area.update_hand(match_manager.board_state.get_hand(true), phase, sp,
		draw_visible, match_manager.can_purchase_draw(true), match_manager.current_paid_draw_cost(),
		match_manager.hand_spawn_costs(true))

func _refresh_after_action() -> void:
	_request_checkpoint()
	if match_manager == null or match_manager.board_state == null:
		return
	_game_board.refresh_full_board()
	var hand: Array[TCGCardInstance] = match_manager.board_state.get_hand(true)
	var draw_visible: bool = match_manager.rules != null \
		and match_manager.rules.cards_per_paid_draw > 0
	_hand_area.update_hand(hand, match_manager.current_phase, match_manager.active_spawn_points,
		draw_visible, match_manager.can_purchase_draw(true), match_manager.current_paid_draw_cost(),
		match_manager.hand_spawn_costs(true))
	_refresh_attacker_highlights()
	_autohide_hand_if_spent()
	_maybe_auto_end_turn()

## Tucks the hand fully away once the player's last spawn point is gone.
##
## Spawn points are handed out once at the top of the PLAY phase and only ever spend down from
## there — nothing inside a turn gives one back — so reaching zero means every remaining card in
## hand is unplayable for the rest of the turn. Leaving the panel out just covers the board the
## player now has to spend the turn attacking with, and every card in it is greyed out anyway.
##
## Deliberately does NOT re-open the hand when points are available: opening is the player's call
## (and the phase-start auto-open's), so this can't fight a hand the player has just tucked away
## by hand. Because points never come back mid-turn, there is nothing for a re-open to react to.
func _autohide_hand_if_spent() -> void:
	if is_spectator or is_viewer or not _hand_expanded:
		return
	if match_manager == null or not match_manager.is_player_turn:
		return
	if match_manager.current_phase != Constants.TurnPhase.PLAY:
		return
	if match_manager.active_spawn_points > 0:
		return
	_toggle_hand()

## Repaints the selectable-attacker highlights, but only while the player is idle in their own PLAY
## phase — mid-selection the board is showing targets and must not be overpainted.
func _refresh_attacker_highlights() -> void:
	if match_manager == null or match_manager.board_state == null or _game_board == null:
		return
	if interaction_state != InteractionState.PLAY_IDLE:
		return
	if not match_manager.is_player_turn or match_manager.current_phase != Constants.TurnPhase.PLAY:
		return
	_game_board.clear_all_highlights()
	_paint_attacker_highlights(_get_player_attackers())

func _cancel_current_selection() -> void:
	_set_hand_peek(false)  # the half-drop ends with the selection it was making room for
	# Backing out of a selection puts the hand all the way back up, so "Escape, look again, pick
	# something else" needs one key rather than Escape plus a hand toggle. Scoped to the player's own
	# PLAY phase: a cancel that fires while the AI is moving (or in a viewer seat) has no hand to
	# raise and should not shove one on screen. Also scoped to having a spawn point left to spend —
	# otherwise the first cancel after the last point went would undo _autohide_hand_if_spent and
	# put a hand of unplayable cards back over the board.
	if not is_spectator and not is_viewer and not _hand_expanded \
			and match_manager != null and match_manager.is_player_turn \
			and match_manager.current_phase == Constants.TurnPhase.PLAY \
			and match_manager.active_spawn_points > 0:
		_toggle_hand()
	_hover.clear_hover_damage_preview()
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
			# Backing out of an ability the player was directing OUT OF the arrow preview returns to
			# that preview (tracers untouched, toggles intact) rather than dropping to COMBAT_IDLE.
			if _arrow_preview_suspended:
				_restore_arrow_preview()
		InteractionState.COMBAT_LAUNCHER_SACRIFICE:
			# Cancel launch sacrifice selection — return to COMBAT_IDLE
			_launch_attacker = null
			_launch_sacrifice = null
			interaction_state = InteractionState.COMBAT_IDLE
			_game_board.clear_all_highlights()
			_paint_attacker_highlights(_get_player_attackers())
		InteractionState.COMBAT_ARROW_PREVIEW:
			# Cancelling from attack selection returns to COMBAT_IDLE
			_arrow_preview_suspended = false
			_clear_attack_arrows()
			_arrow_preview_attackers.clear()
			_attack_toggles.clear()
			_set_end_button_visible(true)
			interaction_state = InteractionState.COMBAT_IDLE
			_game_board.clear_all_highlights()
			_paint_attacker_highlights(_get_player_attackers())
		_:
			pass  # WAITING or COMBAT_IDLE — nothing to cancel
	# The board the cursor was pinned to has just been unpainted; hand it back to the hand.
	if _nav != null:
		_nav.on_selection_ended()

# ---------------------------------------------------------------------------
# Input handling (hotkeys + Escape to deselect)
# ---------------------------------------------------------------------------

## Returns true if any debug/editor popup is currently open, so hotkeys don't fire behind it.
func _is_popup_open() -> bool:
	if not get_tree().get_nodes_in_group("audio_radio_dropdown").is_empty(): return true
	if _opening_presentation != null and is_instance_valid(_opening_presentation) \
			and _opening_presentation.is_presenting():
		return true
	if _sandbox.sandbox_mode and _sandbox.debug_menu_open:
		return true
	# The graveyard / conjure viewer (every game mode) is modal too — don't let SPACE/TAB/ENTER
	# leak through to the board behind it. (Escape is handled ahead of this check so it can close it.)
	if _graveyard_menus.is_menu_open():
		return true
	# Same for the Deck / Player info popups — modal, read-only, and dismissed with Escape.
	if _info_popups.is_open():
		return true
	# A tutorial hint popup is modal too — the board behind it is frozen, so its hotkeys are as well.
	if _tutorial != null and _tutorial.is_popup_open():
		return true
	# The quit/leave confirmation is an in-scene overlay (not a modal Window), so the hotkeys would
	# otherwise still fire behind it — block them while it's up. (Escape is handled ahead of this.)
	if _quit_confirm != null and _quit_confirm.visible:
		return true
	if _self_heal_confirm != null and is_instance_valid(_self_heal_confirm) \
			and _self_heal_confirm.visible:
		return true
	return false

## Handles the battle hotkeys (the rebindable tcg_* actions seeded by MiniGameSettings — default
## SPACE / TAB / ENTER plus their fixed gamepad buttons) and ESC.
## Using _input() (not _unhandled_input()) so TAB is consumed before Godot's focus
## system cycles focus between UI elements.
## The shared pause overlay (Resume / Theme / Quit), shown on Escape during an active match.
var _pause_overlay: PauseOverlay = null
var _lifecycle_pause_pending := false

func _set_local_pause(held: bool) -> void:
	if is_instance_valid(match_manager) and not is_viewer:
		match_manager.set_local_pause(self, held)

## Notification propagation locks children: hold now, mount the menu after dispatch.
func request_system_pause() -> void:
	if not is_inside_tree() or is_queued_for_deletion() or not is_visible_in_tree() or replay_mode:
		return
	_set_local_pause(true)
	if recovery_session != null:
		if not _flush_post_match_rewards(): _on_checkpoint_write_failed(recovery_session.last_error)
		recovery_session.checkpoint()
	if not _lifecycle_pause_pending:
		_lifecycle_pause_pending = true
		_apply_system_pause.call_deferred()

func _apply_system_pause() -> void:
	_lifecycle_pause_pending = false
	if is_inside_tree() and not is_queued_for_deletion():
		_show_pause_overlay()

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		request_system_pause()


func _input(event: InputEvent) -> void:
	# Keys and gamepad buttons only — pressed, no key echo (joypad events have no echo flag).
	if not ((event is InputEventKey or event is InputEventJoypadButton) and event.is_pressed()):
		return
	if event is InputEventKey and event.is_echo():
		return

	# Don't fire hotkeys when a text input or spinbox has keyboard focus
	var focused: Control = get_viewport().gui_get_focus_owner()
	if focused is LineEdit or focused is TextEdit or focused is SpinBox or focused is SpeedButton:
		return

	# ESCAPE (or the pad's cancel button) is handled first, even while an overlay menu is open,
	# so it can close that menu (the other hotkeys stay blocked behind an open popup).
	if (event is InputEventKey and event.keycode == KEY_ESCAPE) \
			or (event is InputEventJoypadButton and event.is_action_pressed(&"ui_cancel")):
		if _handle_escape():
			get_viewport().set_input_as_handled()
		return

	# Don't fire the remaining hotkeys when the pause overlay or a debug/editor popup is open
	if (_pause_overlay != null and is_instance_valid(_pause_overlay)) or _is_popup_open():
		return

	# Matching the rebindable actions (not raw keycodes) is what makes the Settings popup's
	# Controls tab live: rebinding tcg_* there rewrites the InputMap events these checks read.
	#
	# The keyboard cursor gets first refusal on the direction and confirm keys. It only claims them
	# when it actually acts, so a press it has no use for still falls through to the hotkeys below.
	if event.is_action_pressed(&"tcg_freeform"):
		if _nav.handle_freeform_toggle():
			get_viewport().set_input_as_handled()
		return
	var dir: Vector2i = _direction_of(event)
	if dir != Vector2i.ZERO:
		if _nav.handle_direction(dir):
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"tcg_select"):
		if _nav.handle_select():
			get_viewport().set_input_as_handled()
		return
	# The keyboard / pad equivalent of a right-click on a square: the cursor's focused creature flips
	# stance through the very handler the mouse uses.
	if event.is_action_pressed(&"tcg_stance"):
		if _nav.handle_stance():
			get_viewport().set_input_as_handled()
		return

	if event.is_action_pressed(&"tcg_toggle_combat_log"):
		_combat_log.toggle_expanded()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(&"tcg_end_phase") \
			or (event is InputEventKey and event.keycode == KEY_KP_ENTER):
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
	if _self_heal_confirm != null and is_instance_valid(_self_heal_confirm) \
			and _self_heal_confirm.visible:
		return false
	# The pause overlay closes first when it's open.
	if _pause_overlay != null and is_instance_valid(_pause_overlay):
		_close_pause_overlay()
		return true
	# A tutorial hint popup: Escape means the same as its CONTINUE button.
	if _tutorial != null and _tutorial.is_popup_open():
		_tutorial.dismiss_current_popup()
		return true
	if _sandbox.debug_menu_open:
		_sandbox.close_debug_menus()
		return true
	if _graveyard_menus.is_menu_open():
		_graveyard_menus.close_conjure_menu()
		return true
	if _info_popups.is_open():
		_info_popups.close()
		return true
	if is_viewer:
		# Mirrors the host's ladder: cancel an in-progress selection first (which also ends the peek
		# that selection asked for and repaints the idle attacker highlights a local-only cancel
		# would otherwise leave dark).
		if _v_sel != ViewerSel.NONE:
			_viewer.cancel_selection()
			return true
		# A REPLAY has no match to pause and no settings worth reaching mid-playback, so Escape means
		# the one thing it can mean: stop watching. It goes straight to the leave confirmation rather
		# than a PAUSED menu offering Resume / Settings / Help / Quit for a match that already ended.
		if replay_mode:
			_show_viewer_quit_confirmation()
			return true
		# A LIVE LAN guest/spectator does get the pause overlay — settings and help are worth
		# reaching from a match that is still going.
		_show_pause_overlay()
		return true
	if _has_active_selection():
		_cancel_current_selection()
		return true
	# No overlay menu and no pending selection: open the pause menu.
	_show_pause_overlay()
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
# Keyboard / controller cursor — the surface BattleKeyboardNav drives
#
# The nav helper owns cursor POSITION and what a direction means; everything it needs to touch in the
# match lives behind these methods. Keeping the seam this narrow is what lets the cursor confirm
# through the same click handlers the mouse uses instead of reimplementing any rule.
# ---------------------------------------------------------------------------

## The screen-space direction a press asks for, or ZERO when it is not a direction at all. Reads the
## built-in ui_* actions, so a controller's D-PAD comes along for free with the arrow keys and stays
## consistent with the rest of the game's menus.
##
## The left stick deliberately does NOT: _input above admits only key and joypad-BUTTON presses, so
## InputEventJoypadMotion never reaches these checks. A stick held off-centre streams motion events
## every frame, which on a square-to-square cursor reads as a jammed key — the deck builder's grid
## hit the same wall and drew the same line (see its _input). Giving the stick a real step cadence
## means a repeat clock this edge-driven path doesn't have; until then the d-pad is the pad's cursor,
## and the engage hint says so.
func _direction_of(event: InputEvent) -> Vector2i:
	if event.is_action_pressed(&"ui_up"):
		return Vector2i(0, -1)
	if event.is_action_pressed(&"ui_down"):
		return Vector2i(0, 1)
	if event.is_action_pressed(&"ui_left"):
		return Vector2i(-1, 0)
	if event.is_action_pressed(&"ui_right"):
		return Vector2i(1, 0)
	return Vector2i.ZERO

func hand_card_count() -> int:
	return _hand_area.card_count() if _hand_area != null else 0

func hand_card_control(index: int) -> Control:
	return _hand_area.get_card_control(index) if _hand_area != null else null

func is_hand_expanded() -> bool:
	return _hand_expanded

## Puts a host's own control strip in the hand panel, in place of the player's cards.
##
## The panel's slide, its collapsed bar height, and the board's reservation of that height are all
## machinery a watcher wants and a hand of cards is only one possible tenant of. Mounting here — as
## the replay screen does with its playback controls — inherits the lot: the same press that tucks a
## hand away tucks the controls away, and the board underneath becomes watchable. The alternative,
## and what the replay screen did before, is a fixed bar floating over the match it is controlling.
##
## `content` should expose `set_collapsed(bool)` (called on every slide, so it can swap to a slim-bar
## layout) and may emit `expand_requested` / `collapse_requested` / `peek_requested`, which are wired
## to the same handlers HandAreaController's own controls use.
func mount_hand_panel(content: Control) -> void:
	if _hand_panel == null or content == null:
		return
	if _hand_area != null:
		_hand_area.visible = false
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hand_panel.add_child(content)
	_hand_occupant = content
	if _hand_peek_catcher != null:
		_hand_peek_catcher.visible = false
	for sig: StringName in [&"expand_requested", &"collapse_requested", &"peek_requested"]:
		if not content.has_signal(sig):
			continue
		match sig:
			&"expand_requested":
				content.connect(sig, func() -> void: set_hand_expanded(true))
			&"collapse_requested":
				content.connect(sig, func() -> void: set_hand_expanded(false))
			&"peek_requested":
				content.connect(sig, func() -> void: _set_hand_peek(true))
	if content.has_method("set_collapsed"):
		content.set_collapsed(not _hand_expanded)


## Expand or collapse the hand without the caller having to know which way the toggle currently
## points — the arrow keys mean "up" and "down", not "the other one".
func set_hand_expanded(expanded: bool) -> void:
	# A spectator has no hand to show — unless a host has mounted something else in the slot, which
	# is exactly the thing it wants to be able to hide and show.
	if is_spectator and _hand_occupant == _hand_area:
		return
	if _hand_expanded == expanded:
		# Already in the right mode — but a peek is still a half-drop, and "expand" has to mean
		# "put it all the way back up" or the control does nothing while peeking.
		if expanded and _hand_peeking:
			_set_hand_peek(false)
		return
	_toggle_hand()

## True while a card is picked up and waiting for a slot or a target — the state in which the cursor
## should be pinned to the board rather than walking the hand, and the hand must stay peeked so the
## squares being aimed at are visible.
##
## Viewer mode answers from its OWN selection state. `interaction_state` is parked at WAITING for the
## whole of a viewer's match (the guest runs the `_v_sel` machine instead), so reading it there
## reported "nothing is being aimed" no matter what the guest had picked up — which is what made the
## peek misbehave in multiplayer: a board click peeked, then the first hover back toward the cards
## sprang the hand to full height mid-aim, over the very row being aimed at. An ATTACKER selection is
## deliberately excluded, exactly as the host's COMBAT_ATTACKER_SELECTED is: this is the
## card-in-hand-waiting-for-a-square state, not "something is selected".
func has_pending_target_selection() -> bool:
	if is_viewer:
		return _v_sel in [ViewerSel.HAND_CREATURE, ViewerSel.HAND_GEAR, ViewerSel.HAND_SPECIAL]
	return interaction_state in [InteractionState.PLAY_CHOOSING_SLOT,
		InteractionState.PLAY_CHOOSING_TARGET]

## Shows the hand card the cursor just moved onto, matching what hovering it with a mouse does.
func preview_hand_card(index: int) -> void:
	if _hand_area == null or index < 0 or index >= hand_card_count():
		return
	_on_hand_hovered(index)

## Opens a board creature's detail panel immediately — the freeform cursor's "read this square".
func preview_board_creature(slot_index: int, is_front_row: bool, p_is_player: bool) -> void:
	if _card_preview == null:
		return
	var creature: TCGCardInstance = _get_creature_at(slot_index, is_front_row, p_is_player)
	if creature == null:
		return
	var board: TCGBoardState = match_manager.board_state if match_manager != null else _game_board.board_state
	_card_preview.queue_preview(
		creature, _game_board.get_slot_global_position(slot_index, is_front_row, p_is_player),
		false, board, p_is_player, true)

## The keyboard's equivalent of moving the mouse onto a square: drives the same hover previews and
## damage tracers, so a controller player sees everything a mouse player sees.
func hover_for_nav(cell: Dictionary) -> void:
	match str(cell.get("kind", "")):
		"slot":
			_hover.on_slot_hovered(cell["slot_index"], cell["is_front_row"], cell["is_player"])
		"identity":
			_hover.on_identity_hovered_preview(cell["is_player"])
		_:
			clear_hover_for_nav()

func _on_hand_rebuilt() -> void:
	if _nav != null:
		_nav.refresh()

func clear_hover_for_nav() -> void:
	if _hover != null:
		_hover.on_slot_hover_exited()

## A one-line control hint in the combat log. Routed through the log rather than a bespoke toast so
## the hints scroll away with everything else and never cover the board.
func log_hint(text: String) -> void:
	if _combat_log != null:
		_combat_log.add_event(text, "normal", "hint")

# ---------------------------------------------------------------------------
# Combat-log formatting helpers
# ---------------------------------------------------------------------------

## Single-letter phase code (D/P/C/E) for the syslog `[<turn>:<phase>]` prefix.
## Delegates to TCGNotation so the letters cannot drift from the documented standard.
func _phase_letter(phase: Constants.TurnPhase) -> String:
	return TCGNotation.phase_letter(int(phase))

## Faction-coloured creature/card name for a live instance (BBCode for the log).
func _cname(card: TCGCardInstance) -> String:
	if card == null or card.definition == null:
		return "unknown"
	return _cdef(card.definition)

## Faction-coloured creature/card name for a bare definition.
func _cdef(def: CardDefinition) -> String:
	if def == null:
		return "unknown"
	return CombatLogController.fmt_card_reference(str(def.id), CombatLogController.fmt_creature(def.card_name, def.faction))

func _resolve_log_card(key: String) -> Dictionary:
	var definition: CardDefinition = CardDatabase.get_card(StringName(key))
	if definition == null:
		return {}
	return {"name": str(definition.card_name), "texture": CardDatabase.get_card_texture(definition.id), "focus": definition.art_focus}

## Element chip (element-coloured background + contrasting label) for the log.
func _celem(element: Constants.ElementType) -> String:
	return CombatLogController.fmt_element(element)

## The TCGNotation square a creature stands on ("e2"), or "" when it is off-board. A creature that
## just died resolves through the manager's death-position capture, so the log can still name the
## square a corpse fell on. Empty in viewer mode (no local engine).
func _square_of(card: TCGCardInstance) -> String:
	if card == null or match_manager == null or match_manager.board_state == null:
		return ""
	var sq: String = TCGNotation.square_of(match_manager.board_state, card)
	if not sq.is_empty():
		return sq
	var death_pos: Dictionary = match_manager.get_death_position(card)
	if death_pos.is_empty():
		return ""
	return TCGNotation.square_for(bool(death_pos.get("is_player", false)),
		death_pos.get("row", Constants.BoardRow.FRONT), int(death_pos.get("slot", -1)))

## Faction-coloured name PLUS its square ("Trash Cat e2") — the canonical way a log line names a
## card on the board (the square is what tells two copies apart; see TCGNotation). Falls back to
## the bare coloured name for a card with no square (hand, gear, specials).
func _cref(card: TCGCardInstance) -> String:
	var base: String = _cname(card)
	var sq: String = _square_of(card)
	return base if sq.is_empty() else "%s %s" % [base, sq]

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
	if _terminal_result_settled or _terminal_result_presenting:
		return
	if _leaving_via_concession:
		return  # The confirmed-leave path saves history and settles its existing forfeit policy once.
	_terminal_result_presenting = true
	if recovery_session != null or (reward_provider.is_valid() and reward_batch_provider.is_valid()):
		# End signals are synchronous; capture only after the engine's final cascade.
		await get_tree().process_frame
		if not is_inside_tree() or is_queued_for_deletion():
			_terminal_result_presenting = false
			return
		if recovery_session != null and not recovery_session.prepare_terminal(match_manager, reward_provider.is_valid() and not _sandbox_engaged):
			_terminal_result_presenting = false
			_recovery_notice("Result not settled. " + recovery_session.last_error, _on_match_ended.bind(result))
			return
	if recovery_session == null and reward_provider.is_valid() and reward_batch_provider.is_valid():
		var staged: Dictionary = reward_batch_provider.call(result, match_manager, _collect_opponent_cards())
		if int(staged.get("error", FAILED)) != OK:
			_terminal_result_presenting = false
			_recovery_notice(str(staged.get("message", "Rewards could not be preserved.")), _on_match_ended.bind(result))
			return
		postmatch_batch = staged.flow
	interaction_state = InteractionState.WAITING
	selected_attacker = null
	# The post-game screen owns the input from here; a selector left pulsing over a dead board would
	# both mislead and outlive the squares it points at.
	if _nav != null:
		_nav.disengage()
	_arrow_preview_attackers.clear()
	_attack_toggles.clear()
	_combat_log.add_event("Match ended: %s" % result.to_upper(), "normal", "match")
	_hand_area.set_end_phase_visible(false)
	_refresh_all()
	# Direct attacks resolve synchronously, but their player-square tracers and HP ticks are
	# intentionally staggered. Keep the board visible until the committed volley finishes.
	if _results != null:
		if not await _results.wait_for_face_hits():
			_terminal_result_presenting = false
			return
	if not is_inside_tree() or is_queued_for_deletion():
		_terminal_result_presenting = false
		return
	_clear_attack_arrows()
	var doubloons_won: int = 0
	if recovery_session != null:
		var settlement: Dictionary = recovery_session.stage_terminal()
		if settlement.error != OK:
			_terminal_result_presenting = false
			_recovery_notice(str(settlement.get("message", "Result settlement is pending.")), _on_match_ended.bind(result))
			return
		doubloons_won = int(settlement.reward)
		_terminal_result_settled = true
	elif postmatch_batch != null:
		doubloons_won = int(postmatch_batch.terminal.reward)
	elif reward_provider.is_valid():
		_terminal_result_settled = true
		# The provider records three or four stats back to back (match detail stats, win/loss, then
		# the campaign tier or tournament outcome), and each one used to be its own full
		# JSON.stringify-and-write of the whole profile — several synchronous disk writes in the one
		# frame that also tears down the board and raises the results screen. Batching collapses them
		# into a single write.
		#
		# Wrapped HERE rather than inside the provider deliberately: the provider has seven return
		# points across two nested functions, so a begin/end pair inside it would leak a suspended
		# batch on most of them. This call is straight-line — nothing between begin and end can
		# return — so the batch always closes.
		var stats: Node = get_node_or_null("/root/StatsMgr")
		if stats != null:
			stats.begin_batch()
		doubloons_won = reward_provider.call(result, match_manager)
		if stats != null:
			stats.end_batch()

	_terminal_result_settled = true
	_terminal_result_presenting = false

	# Only the settled bracket knows whether this result crowned or eliminated the player.
	# Missing context must not accidentally authorize championship rewards.
	var tournament_info: Dictionary = {}
	if tournament_active:
		tournament_info = {"active": true, "is_final": false, "champion": false}
		if tournament_info_provider.is_valid():
			tournament_info = tournament_info_provider.call(result)

	# Card rewards (the slot machine) follow the same all-or-nothing rule as doubloons: only the
	# championship win opens the reels. An intermediate win (or any loss) shows no rewards, so
	# the opponent's cards are withheld and the slot machine stays closed.
	# A tutorial lesson never spins the reels or grants cards from its trainer deck. Its reward
	# is the flat doubloon purse on a win in TCGMainController._award_match_doubloons.
	var show_rewards: bool = tutorial_level.is_empty() \
		and ((not tournament_active) or (result == "victory" \
			and bool(tournament_info.get("champion", false))))
	var reward_cards: Array = _collect_opponent_cards() if show_rewards else []

	if recovery_session != null and recovery_session.context.get("terminal", {}).has("campaign"):
		_post_game.configure_reward_source({"spin": recovery_session.claim_spin, "finish": _flush_post_match_rewards,
			"spins": recovery_session.remaining_spins(), "award_card": func(_card: CardDefinition) -> bool: return true,
			"guard": func() -> bool: return str(ProfileMgr.get_profile_id()) == recovery_session.profile_id})

	if postmatch_batch != null:
		_post_game.configure_reward_source(postmatch_batch.source(_flush_post_match_rewards))

	# Show post-game results. On a Campaign win the slot machine draws its reward
	# pool from the deck we just defeated.
	_post_game.show_results(
		result,
		_player_guild,
		_opponent_guild,
		match_manager.current_turn,
		match_manager.board_state,
		match_manager.get_match_stats(),
		doubloons_won,
		is_campaign_mode,
		campaign_tier,
		reward_cards,
		tournament_info,
		campaign_season
	)

	if recovery_session != null and recovery_session.context.get("terminal", {}).has("campaign"):
		_post_game.restore_committed_rewards(recovery_session.context.terminal.spins.slice(0, recovery_session.spin_index))

	# Write the finished match into the profile's Match History. Deferred so the trailing signal
	# cascade (the final log lines, the recorder's last snapshot flush) is captured first.
	_pending_history_result = result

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
		_hand_area.set_end_phase_visible(false)
		# Tuck the hand away for the opponent's turn. The hand panel covers the bottom 30% of the
		# screen — including the player's own back (Icon) row — so leaving it up hides the half of
		# the board the AI is about to act on. _on_play_phase_started slides it back out when the
		# player's turn opens, and the toggle hotkey still overrides this either way.
		if _hand_expanded:
			_toggle_hand()
	_refresh_all()

func _on_phase_changed(phase: Constants.TurnPhase) -> void:
	_combat_log.set_turn_context(match_manager.current_turn, _phase_letter(phase))
	_set_end_button_visible(phase == Constants.TurnPhase.PLAY)
	if not match_manager.is_player_turn:
		_hand_area.set_end_phase_visible(false)

func _on_play_phase_started(spawn_points: int) -> void:
	interaction_state = InteractionState.PLAY_IDLE
	_combat_log.add_event("Spawn points: %d" % spawn_points, "normal", "phase")
	_refresh_hand()
	_set_end_button_visible(true)
	_refresh_all()
	# Combat is open for the whole phase now, so the selectable-attacker highlights are painted
	# here rather than by the manager's old combat prompt. Nothing else paints them.
	_refresh_attacker_highlights()
	# Auto-open the hand so the player can see their cards — but not on a turn that opens with no
	# spawn points at all (a full despawn), where nothing in hand is playable and
	# _autohide_hand_if_spent would shut it again on the first action anyway.
	if not _hand_expanded and spawn_points > 0:
		_toggle_hand()
	# The opponent's board can already be empty when the turn opens — the player wiped it last turn,
	# or it never held a body. _check_arrow_preview_transition only ever runs off the back of a
	# RESOLVED attack, so nothing used to arm the face preview at a turn boundary: the tracers stayed
	# dark and End Turn had no committed swing to spend until the player attacked once by hand.
	_arm_undefended_face_preview()
	# A turn with no legal combat action and no affordable card destination is not a decision.
	# Resolve END immediately in every local mode (Quickplay, Campaign, and the LAN host seat).
	_maybe_auto_end_turn()

func _on_creature_spawned(card: TCGCardInstance, row: Constants.BoardRow, slot: int) -> void:
	# Chess-style play line: `You play Trash Cat → e2` (see TCGNotation for the square standard).
	var side: String = "You play" if card.owner_is_player else "Opponent plays"
	_combat_log.add_event("%s %s %s %s" % [
		side, _cname(card), TCGNotation.ARROW,
		TCGNotation.square_for(card.owner_is_player, row, slot)], "combat", "spawn")
	if not card.owner_is_player:
		_game_board.flash_opponent_card(card)
	_refresh_all()

func _on_gear_equipped(creature: TCGCardInstance, gear: TCGCardInstance) -> void:
	_combat_log.add_event("%s %s %s equipped" % [_cname(gear), TCGNotation.ARROW, _cref(creature)], "combat", "equip")
	if not gear.owner_is_player:
		_game_board.flash_opponent_card(gear)
	var gear_ability: CardAbility = gear.definition.get_gear_ability() \
		if gear != null and gear.definition != null else null
	var gear_element: Constants.ElementType = gear_ability.element \
		if gear_ability != null else Constants.ElementType.PHYSICAL
	_play_status_particles(creature,
		&"common_debuff_fall" if gear != null and gear.definition != null \
			and PotionEffect.is_offensive_poison(gear.definition) else &"common_buff_rise",
		gear_element)
	_refresh_all()

func _on_consumable_expired(creature: TCGCardInstance, consumable: TCGCardInstance) -> void:
	_combat_log.add_event("%s's %s wears off" % [_cname(creature), _cname(consumable)], "keywords", "equip")
	_refresh_all()

## A potion's per-turn heal. `damaged` is set instead of `healed` when the Living-type matrix turned
## the heal into damage on an undead holder. Uses the same green "+N" / black damage convention as
## the poison tick in BattleResultsPresenter.
func _on_consumable_healed(creature: TCGCardInstance, healed: int, damaged: int) -> void:
	var pos: Vector2 = _game_board.get_card_global_center(creature)
	if healed > 0:
		_combat_log.add_event("%s heals %d HP from its potion" % [_cname(creature), healed], "elements", "heal")
		if _floating_combat_text != null:
			_floating_combat_text.spawn_text(pos, "+%d" % healed, Color("#44FF44"), 0.9)
	elif damaged > 0:
		_combat_log.add_event("%s is burned by healing and takes %d damage" % [_cname(creature), damaged], "elements", "heal")
		if _floating_combat_text != null:
			_floating_combat_text.spawn_text(pos, str(damaged), Color("#000000"), 0.9)
	_refresh_all()

func _on_special_played(card: TCGCardInstance, result: Dictionary) -> void:
	# One line, with a compact outcome tail so a special's effect is visible in the log rather than
	# just its name (the audit's gap 6): `Special: Chain Lightning · 3 targets · 7 dmg`. Damage hits
	# still get their own per-target lines via the manager's attack_resolved re-emissions.
	var bits: PackedStringArray = []
	var hit_count: int = (result.get("targets_hit", []) as Array).size()
	if hit_count > 0:
		bits.append("%d target%s" % [hit_count, "" if hit_count == 1 else "s"])
	var total_dmg: int = int(result.get("total_damage", 0))
	if total_dmg > 0:
		bits.append("%d dmg" % total_dmg)
	var total_healed: int = int(result.get("total_healed", 0))
	if total_healed > 0:
		bits.append("+%d HP" % total_healed)
	var effect: String = String(result.get("special_effect", ""))
	if effect != "" and effect not in ["steal", "recall", "grave_rob_gear"]:
		bits.append(effect.replace("_", " "))
	var tail: String = ""
	if not bits.is_empty():
		tail = " %s %s" % [TCGNotation.SEP, (" %s " % TCGNotation.SEP).join(bits)]
	_combat_log.add_event("Special: %s%s" % [_cname(card), tail], "specials", "special")
	if not card.owner_is_player:
		_game_board.flash_opponent_card(card)
	var special_ability: CardAbility = card.definition.get_special_ability() \
		if card != null and card.definition != null else null
	var effect_element: Constants.ElementType = special_ability.element \
		if special_ability != null else Constants.ElementType.MAGIC
	var status_particle: StringName = &""
	if effect == "buff":
		status_particle = &"common_buff_rise"
	elif effect in ["stun", "lullaby", "disable", "steal"]:
		status_particle = &"common_debuff_fall"
	if status_particle != &"":
		var animated_targets: Dictionary = {}
		for hit: Dictionary in result.get("targets_hit", []):
			var status_target: TCGCardInstance = hit.get("creature")
			if status_target == null or animated_targets.has(status_target):
				continue
			animated_targets[status_target] = true
			_play_status_particles(status_target, status_particle, effect_element)
	if effect == "steal":
		_log_steal_result(card, result)
	elif effect == "recall":
		_log_recall_result(result)
	elif effect == "grave_rob_gear":
		var robbed: Array = result.get("stolen_gear_names", [])
		if not robbed.is_empty():
			_combat_log.add_event("GRAVE ROBBING: %s takes %s" % [
				"You" if card.owner_is_player else "Opponent", ", ".join(robbed)],
				"specials", "steal")
	_refresh_all()

func _play_status_particles(target: TCGCardInstance, preset_id: StringName,
		element: Constants.ElementType) -> void:
	if _attack_arrows_overlay == null or target == null:
		return
	var target_pos := _game_board.get_card_global_center(target)
	if target_pos != Vector2.ZERO:
		_attack_arrows_overlay.play_particle_at(target_pos, preset_id, element)

## Logs the outcome of a Recall special — which creature went back to hand and which gear was
## unequipped and sent back with it. Recall strips all four permanent gear slots (see
## SpecialResolver._recall_creature), so without this line the gear would silently vanish off the
## board with no explanation of where it went.
func _log_recall_result(result: Dictionary) -> void:
	var target: TCGCardInstance = result.get("recall_target")
	if target == null:
		return
	_combat_log.add_event("RECALL: %s returns to its owner's hand" % _cname(target),
		"specials", "recall")
	var returned: Array = result.get("recalled_gear_names", [])
	if not returned.is_empty():
		_combat_log.add_event("RECALL: %s is unequipped — %s returns to hand" % [
			_cname(target), ", ".join(returned)], "specials", "recall")
	# Gear that had nowhere to land (hand already at Constants.MAX_HAND_SIZE) is graveyarded
	# rather than lost, so say so instead of letting it disappear off the board unexplained.
	var discarded: Array = result.get("discarded_gear_names", [])
	if not discarded.is_empty():
		_combat_log.add_event("RECALL: no room in hand — %s is discarded" % ", ".join(discarded),
			"specials", "recall")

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
	# Gear the thief had no room for is discarded rather than overflowing the hand past
	# MAX_HAND_SIZE — say so, exactly as the Recall log does.
	var discarded: Array = result.get("discarded_gear_names", [])
	if not discarded.is_empty():
		_combat_log.add_event("STEAL: no room in hand — %s is discarded" % ", ".join(discarded),
			"specials", "steal")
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

func _on_restless_bones_resolved(creature: TCGCardInstance, cost: int) -> void:
	_combat_log.add_event("RESTLESS BONES: %s respawns for %d SP" % [_cname(creature), cost],
		"keywords", "conjure")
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

	_set_end_button_visible(true)
	_combat_log.add_event("Combat — select %s to attack (SPD:%d)" % [
		_cname(creature), creature.combat_turns_remaining], "combat", "select")

func _on_direct_attacks_pending(_attackers: Array[TCGCardInstance]) -> void:
	# Match manager says the current attacker has no creature targets.
	# Check all remaining attackers — only enter arrow preview if none have creature targets.
	if _hand_expanded:
		_toggle_hand()
	_check_arrow_preview_transition()

func _on_all_attacks_resolved() -> void:
	# Running out of attacks ends the turn only when no legal card play remains. This is the same
	# availability query used after a hand action and by the LAN viewer.
	_end_turn_or_return_to_idle()

# ---------------------------------------------------------------------------
# Floating text helpers
# ---------------------------------------------------------------------------

## Pure-black color for the "STEAL" floating text. The FloatingCombatText overlay gives
## dark colors a white outline automatically, yielding black text with a white border.
const STEAL_TEXT_COLOR: Color = Color("#000000")

## Floats a black "STEAL" indicator (white outline) over a creature whenever the Steal
## special strips gear from it. Mirrors the DODGE/RESIST floating text.
func _spawn_steal_text(global_pos: Vector2) -> void:
	if _floating_combat_text != null and global_pos != Vector2.ZERO:
		_floating_combat_text.spawn_text(global_pos, "STEAL", STEAL_TEXT_COLOR, 1.0)

# ---------------------------------------------------------------------------
# PLAY phase player interactions
#
# EXTRACTION EVALUATED AND DECLINED (audit item BP-1). This block and the COMBAT block below were
# proposed as sub-controllers. They are not separable: measured across the file, every member var
# either block touches is ALSO touched by the rest of the controller — neither has a single field
# of its own. The InteractionState machine, _selected_card, selected_hand_index, _special_target_type
# and _arrow_preview_suspended are shared three ways with the refresh helpers, the input handler and
# the keyboard-nav surface, so an extracted class would reach back through the controller for every
# operation: a facade, not a seam. BattleViewerController already shows that end state with 114
# `_bc._` reach-throughs. What DID come out was the stateless rule cluster — see AttackerCapabilities.
# ---------------------------------------------------------------------------

func _on_hand_card_clicked(hand_index: int) -> void:
	if is_viewer:
		_viewer.on_hand_card_clicked(hand_index)
		return
	if interaction_state == InteractionState.WAITING:
		return  # Not player's turn

	# One free-form phase: reaching for the hand while a combat selection or the face preview is up
	# should still PICK the card. Cancel what is showing, then fall through and select it — the old
	# early return swallowed the first click, so every card needed clicking twice, and with the face
	# preview now armed at turn start that would be every undefended turn.
	if interaction_state in [InteractionState.COMBAT_IDLE, InteractionState.COMBAT_ATTACKER_SELECTED,
			InteractionState.COMBAT_ARROW_PREVIEW]:
		# Going to the hand ends the preview outright rather than restoring a suspended one behind
		# the card that is about to be selected.
		_arrow_preview_suspended = false
		_cancel_current_selection()
		# Back to a clean idle so the selection below starts from exactly the state a PLAY_IDLE click
		# would — no leftover attacker highlights sitting under the spawn-slot ones.
		interaction_state = InteractionState.PLAY_IDLE
		_game_board.clear_all_highlights()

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
			var cost: int = match_manager.spawn_cost_for(card, true)
			if cost > match_manager.active_spawn_points:
				_combat_log.add_event("Not enough spawn points (need %d, have %d)" % [
					cost, match_manager.active_spawn_points], "warning", "warn")
				_cancel_current_selection()
				return
			_highlight_empty_slots(Constants.BoardRow.BACK, true)
			interaction_state = InteractionState.PLAY_CHOOSING_SLOT

		Constants.CardClass.MINION:
			var cost: int = match_manager.spawn_cost_for(card, true)
			if cost > match_manager.active_spawn_points:
				_combat_log.add_event("Not enough spawn points (need %d, have %d)" % [
					cost, match_manager.active_spawn_points], "warning", "warn")
				_cancel_current_selection()
				return
			_highlight_empty_slots(Constants.BoardRow.FRONT, true)
			interaction_state = InteractionState.PLAY_CHOOSING_SLOT

		Constants.CardClass.GEAR:
			# Gear costs spawn points too, so refuse here rather than letting the player pick a
			# target and have _do_equip silently reject the click.
			var gear_cost: int = match_manager.spawn_cost_for(card, true)
			if gear_cost > match_manager.active_spawn_points:
				_combat_log.add_event("Not enough spawn points (need %d, have %d)" % [
					gear_cost, match_manager.active_spawn_points], "warning", "warn")
				_cancel_current_selection()
				return
			_highlight_equip_targets(card)
			interaction_state = InteractionState.PLAY_CHOOSING_TARGET

		Constants.CardClass.SPECIAL:
			# No per-turn Special cap any more — spawn points are the only limit.
			var special_cost: int = match_manager.spawn_cost_for(card, true)
			if special_cost > match_manager.active_spawn_points:
				_combat_log.add_event("Not enough spawn points (need %d, have %d)" % [
					special_cost, match_manager.active_spawn_points], "warning", "warn")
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

	# Any card now waiting for a square drops the hand to half height. The hand panel covers the back
	# (Icon) row outright and the bottom of the player's front row, so the board being aimed at has to
	# be uncovered — for an Icon this is the difference between seeing the row and not, and for
	# everything else it is what makes the highlighted targets readable without shutting the hand.
	if has_pending_target_selection():
		_set_hand_peek(true)
		if _nav != null:
			_nav.on_targeting_started()

func _on_board_slot_clicked(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	# Touching the field drops the hand to a peek. The panel covers the bottom 30% of the board, so
	# the moment attention moves to the squares the cards should get out of the way — without going
	# away entirely, which would cost a re-open to play the next one. Hovering a card puts it back
	# (see _on_hand_hovered).
	_set_hand_peek(true)
	# Sandbox: Ctrl+Click a slot to spawn into an empty one or edit the creature occupying it.
	if _sandbox.sandbox_mode and Input.is_key_pressed(KEY_CTRL):
		_sandbox.open_debug_menu_for_slot(slot_index, is_front_row, is_player)
		return
	if is_viewer:
		_viewer.on_board_slot_clicked(slot_index, is_front_row, is_player)
		return
	match interaction_state:
		InteractionState.PLAY_IDLE:
			# One free-form phase: with nothing selected, a board click picks an ATTACKER. This used
			# to be a no-op because attacking lived in its own COMBAT phase with its own idle state.
			_handle_combat_idle_click(slot_index, is_front_row, is_player)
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

## True when a click ANYWHERE on `side_is_player`'s half of the board should fire a special of
## `target_type`, rather than being judged as a hit or a miss on the particular square clicked.
##
## Deliberately WIDER than SpecialResolver.accepts_side_click. That predicate answers "does this
## effect cover a whole side"; this one answers "is the whole side the button". A SELF_PLAYER buff
## (Conscription, Shield Wall) has no board target at all — it pays into the caster's own side — so
## demanding a precise hit on the identity square was the same friction the whole-side specials
## already shed, with no rule behind it.
##
## ENEMY_PLAYER is deliberately NOT widened. It is face damage rather than a buff, and a click on an
## enemy creature reading as "hit their face instead" is a surprise; the identity square stays its
## one confirm target.
##
## Static so BattleViewerController relays a guest seat through the SAME predicate instead of
## carrying its own copy — that mirror is exactly where this screen's rules have rotted before.
static func side_click_fires_special(target_type: Constants.SpecialTarget, side_is_player: bool) -> bool:
	if SpecialResolver.accepts_side_click(target_type, side_is_player):
		return true
	return side_is_player and SpecialResolver.targets_self_face(target_type)

## True while a special is aimed and `side_is_player`'s half is a side whose every square fires it.
##
## Viewer seats are excluded: a LAN guest has no live match manager to resolve against and runs its
## own relay path (BattleViewerController), which mirrors this behaviour on its own side.
func _is_aiming_side_click_at(side_is_player: bool) -> bool:
	return not is_viewer \
		and interaction_state == InteractionState.PLAY_CHOOSING_TARGET \
		and _selected_card != null \
		and _selected_card.definition.card_class == Constants.CardClass.SPECIAL \
		and side_click_fires_special(_special_target_type, side_is_player)

## Resolves a face-targeting special (SELF_PLAYER / ENEMY_PLAYER) with no board target.
##
## Extracted from _on_identity_clicked so the identity square and a click anywhere on the friendly
## side run the SAME path — including the graveyard pickers, which would otherwise resolve blind
## from one entry point and open the chooser from the other.
func _confirm_face_special() -> void:
	# Regrowth, Necromancy and Grave Robbing let the caster choose their graveyard cards. Confirming opens the
	# picker instead of resolving blind; the completed pick resolves the cast (see
	# GraveyardMenusController.open_special_pick_menu), clicking away just closes it — the card is
	# still selected, nothing spent.
	if _selected_card.definition.id in [
		&"tf_special_regrowth", &"sl_special_necromancy", &"sl_special_grave_robbing"]:
		if not _graveyard_menus.open_special_pick_menu(selected_hand_index):
			var reason: String
			match _selected_card.definition.id:
				&"sl_special_grave_robbing":
					reason = "No GEAR in either graveyard to rob"
				&"sl_special_necromancy":
					reason = "No open front-rank slots or Common Minions to raise"
				_:
					reason = "No creature in your graveyard to regrow"
			_combat_log.add_event(reason, "warning", "warn")
		return
	if match_manager.request_play_special(selected_hand_index, null):
		_cancel_current_selection()
		_refresh_after_action()
	else:
		_combat_log.add_event("Cannot play that special", "warning", "warn")
		_cancel_current_selection()

## Fires the special being aimed from a click anywhere on `side_is_player`'s half of the board.
##
## A SELF_PLAYER buff resolves through the face path: it takes no board target, so unlike a
## whole-side effect it fires on an EMPTY friendly board too — there is nothing for it to no-op
## against. Everything else keeps the whole-side behaviour.
func _fire_side_click_special(side_is_player: bool) -> bool:
	if side_is_player and SpecialResolver.targets_self_face(_special_target_type):
		_confirm_face_special()
		return true
	return _fire_whole_side_special(side_is_player)

## Casts the whole-side special currently being aimed at `side_is_player`'s half of the board.
##
## Returns false — leaving the aim up rather than cancelling — when that half holds no creatures at
## all. A whole-side effect on an empty side does nothing, so firing there would spend the card and
## its spawn point for no result; the player keeps the aim and can click somewhere useful or press
## Escape, which is exactly what an empty-square click has always done.
func _fire_whole_side_special(side_is_player: bool) -> bool:
	var first: TCGCardInstance = _first_creature_on_side(side_is_player)
	if first == null:
		return false
	# AoE resolves with NO target (the resolver iterates the side); ALL_EITHER_SIDE reads the side
	# off the creature it is handed, so it gets whichever one is standing there.
	var special_target: TCGCardInstance = \
		null if SpecialResolver.is_aoe(_special_target_type) else first
	if match_manager.request_play_special(selected_hand_index, special_target, _special_direction_aux(special_target)):
		_cancel_current_selection()
		_refresh_after_action()
	else:
		_combat_log.add_event("Cannot play that special", "warning", "warn")
		_cancel_current_selection()
	return true

## The first living creature on a side, front row before back, or null on an empty side.
func _first_creature_on_side(side_is_player: bool) -> TCGCardInstance:
	for row: Array in [match_manager.board_state.get_front_row(side_is_player),
			match_manager.board_state.get_back_row(side_is_player)]:
		for entry: Variant in row:
			var creature: TCGCardInstance = entry as TCGCardInstance
			if creature != null and creature.is_alive():
				return creature
	return null

## A click on the bare board, away from every square. Normally that is the "click away to cancel"
## gesture — but while a whole-side special is aimed at the clicked side it fires the card, because
## the effect covers the side rather than a square, and the gaps between squares are precisely where
## players kept losing an Arrow Volley cast.
func _on_board_background_clicked(side_is_player: bool) -> void:
	if is_viewer:
		_viewer.on_board_background_clicked(side_is_player)
		return
	if _is_aiming_side_click_at(side_is_player):
		# A no-op on an empty side: the aim stays up rather than being cancelled by the miss.
		_fire_side_click_special(side_is_player)
		return
	_cancel_current_selection()

func _handle_play_target_click(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	if _selected_card == null:
		_cancel_current_selection()
		return

	if _selected_card.definition.card_class == Constants.CardClass.SPECIAL:
		var tt: Constants.SpecialTarget = _special_target_type
		# Side-click specials fire from a click on ANY square of an accepted side — occupied, empty
		# or holding an untargetable body — because the effect covers the side (or the player behind
		# it), not the square. See side_click_fires_special.
		if side_click_fires_special(tt, is_player):
			_fire_side_click_special(is_player)
			return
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
		if not SpecialResolver.is_aoe(tt) and not clicked.is_targetable_by(true):
			return
		# AoE specials hit a whole side — the specific creature is irrelevant, so resolve with no
		# explicit target (the resolver iterates the side). Single / splash pass the clicked creature.
		var special_target: TCGCardInstance = null if SpecialResolver.is_aoe(tt) else clicked
		var success: bool = match_manager.request_play_special(selected_hand_index, special_target, _special_direction_aux(special_target))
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
		if PotionEffect.is_offensive_poison(_selected_card.definition):
			var enemy_row: Array = match_manager.board_state.get_front_row(false) if is_front_row else match_manager.board_state.get_back_row(false)
			if slot_index >= 0 and slot_index < enemy_row.size():
				var enemy_target: TCGCardInstance = enemy_row[slot_index] as TCGCardInstance
				if enemy_target != null and not enemy_target.is_targetable_by(true):
					return  # UNTARGETABLE (e.g. Burrow) — let the player pick another square
				if enemy_target != null:
					_request_selected_gear_equip(enemy_target)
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
	if not creature.is_targetable_by(true):
		return

	if _selected_card.definition.card_class == Constants.CardClass.GEAR:
		_request_selected_gear_equip(creature)

## Equips the selected gear immediately into an empty slot, or asks before replacing an occupied
## one. The prompt is UI-only; _do_equip remains the authoritative replacement transaction used by
## local, AI, and multiplayer requests alike.
func _request_selected_gear_equip(target: TCGCardInstance) -> void:
	if target == null or _selected_card == null or selected_hand_index < 0:
		return
	var hand_index: int = selected_hand_index
	var gear: TCGCardInstance = _selected_card
	var displaced: TCGCardInstance = target.get_gear_in_slot_for(gear)
	if displaced != null:
		_confirm_gear_replacement(displaced, gear,
			_commit_selected_gear_equip.bind(hand_index, target))
		return
	_commit_selected_gear_equip(hand_index, target)

func _commit_selected_gear_equip(hand_index: int, target: TCGCardInstance) -> void:
	var success: bool = match_manager.request_equip_gear(hand_index, target)
	if success:
		_cancel_current_selection()
		_refresh_after_action()
	else:
		_combat_log.add_event("Cannot equip there", "warning", "warn")
		_cancel_current_selection()

## Paints every EMPTY square of one row. `highlight` defaults to the yellow spawn marker the
## spawn flow wants; the whole-side special flow passes its own tone so the empty squares read as
## part of the same target set as the creatures beside them.
func _highlight_empty_slots(row: Constants.BoardRow, p_is_player: bool,
		highlight: String = "spawn_valid") -> void:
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
			visual_slots[i].set_highlight(highlight)

func _highlight_equip_targets(gear_card: TCGCardInstance) -> void:
	# Offensive POISON-element potions can target any creature (friendly or enemy)
	var creatures: Array[TCGCardInstance] = match_manager.board_state.get_all_creatures(true)
	if PotionEffect.is_offensive_poison(gear_card.definition):
		creatures.append_array(match_manager.board_state.get_all_creatures(false))

	var empty_slot: Array[TCGCardInstance] = []
	var occupied_slot: Array[TCGCardInstance] = []
	for c: TCGCardInstance in creatures:
		# Validate the authored slot before classifying it as empty or replaceable. Must mirror
		# equip_gear's own gate or the highlight lies.
		if not c.can_equip_gear(gear_card):
			continue
		if not c.is_targetable_by(true):
			continue  # UNTARGETABLE (e.g. Burrow) — can't equip gear onto it
		if c.get_gear_in_slot_for(gear_card) == null:
			empty_slot.append(c)
		else:
			occupied_slot.append(c)
	_game_board.highlight_valid_targets(empty_slot, "gear_empty")
	_game_board.highlight_valid_targets(occupied_slot, "gear_replace")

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
	# A SELF_PLAYER buff now fires from anywhere on the friendly side, so its allies light up too —
	# every one of them is a live confirm target, and highlighting only the identity square would
	# say otherwise. They are never PICKED, so the untargetable filter does not apply.
	var self_buff: bool = SpecialResolver.targets_self_face(target_type)
	if SpecialResolver.highlights_ally_creatures(target_type) or self_buff:
		var allies: Array[TCGCardInstance] = match_manager.board_state.get_all_creatures(true)
		_game_board.highlight_valid_targets(
			allies if (aoe or self_buff) else _targetable(allies), "heal_living")
	# A side-click special accepts a click anywhere on the side, so the EMPTY squares light up in the
	# same colour as the creatures — otherwise the board says "aim at a body" while the rules say
	# "aim at the side", and the player has to discover the difference by getting it wrong.
	for side_is_player: bool in [false, true]:
		if not side_click_fires_special(target_type, side_is_player):
			continue
		var tone: String = "heal_living" if side_is_player else "valid_target"
		_highlight_empty_slots(Constants.BoardRow.FRONT, side_is_player, tone)
		_highlight_empty_slots(Constants.BoardRow.BACK, side_is_player, tone)
	if SpecialResolver.targets_self_face(target_type):
		_game_board.highlight_identity(true, "valid_target")
	if SpecialResolver.targets_enemy_face(target_type):
		_game_board.highlight_identity(false, "valid_target")

## Filters a creature list down to those that may currently be targeted by single-target
## specials, dropping UNTARGETABLE creatures (e.g. Burrow).
func _targetable(creatures: Array[TCGCardInstance]) -> Array[TCGCardInstance]:
	var out: Array[TCGCardInstance] = []
	for c: TCGCardInstance in creatures:
		if c.is_targetable_by(true):
			out.append(c)
	return out

# ---------------------------------------------------------------------------
# COMBAT phase player interactions
#
# Shares the InteractionState machine with the PLAY block above and with the rest of the controller;
# see the extraction note there before proposing this as a sub-controller. The pure "what can this
# attacker do?" predicates that used to live here now sit in AttackerCapabilities.
# ---------------------------------------------------------------------------

func _handle_combat_idle_click(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	if not is_player:
		return
	var creature: TCGCardInstance = _get_creature_at(slot_index, is_front_row, is_player)
	# can_act_in_combat() rather than can_attack(): a creature burrowed in DEFENSE stance answers
	# false to can_attack() (UNTARGETABLE blocks attacking) but true to can_surface_to_attack(), and
	# _get_player_attackers() already paints it as selectable so the player can surface it. Gating
	# the click on can_attack() made that highlight a lie — the burrowed body could not be selected
	# at all, so it could never be flipped back to ATTACK and stayed underground for the match.
	if creature == null or not creature.can_act_in_combat():
		return

	# LAUNCHER: if this creature has LAUNCHER and there are valid launch candidates,
	# enter simultaneous-highlight mode: enemies (normal attack), red friendlies
	# (sacrifice), green friendlies (LAUNCHABLE). No pop-up dialog.
	# Gated on can_attack() so a burrowed launcher surfaces first (right-click) instead of firing
	# a launch the engine would reject.
	if creature.can_attack() and creature.has_intrinsic_keyword(&"LAUNCHER"):
		var friendly: Array[TCGCardInstance] = match_manager.board_state.get_all_creatures(true)
		var can_launch: bool = false
		for ally: TCGCardInstance in friendly:
			if ally == creature or not ally.is_alive():
				continue
			if ally.has_intrinsic_keyword(&"LAUNCHABLE") or ally.can_be_targeted():
				can_launch = true
				break
		if can_launch:
			_launch_attacker = creature
			_on_launcher_choice_launch()
			return

	_select_attacker(creature)

func _handle_combat_attacker_click(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	var creature: TCGCardInstance = _get_creature_at(slot_index, is_front_row, is_player)

	# Clicking the selected HEAL caster is ambiguous: historically this deselected it, but it is also
	# the only natural self-target gesture. Ask explicitly so mouse, controller, and touchscreen users
	# can heal the caster without losing the safe deselect path.
	if creature == selected_attacker:
		if preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").has_forward_command(creature) and match_manager.validate_attack(true, creature, creature.stance, creature).ok:
			_execute_player_attack(creature)
			return
		if creature != null and creature.can_attack() \
				and creature.get_active_element() == Constants.ElementType.HEAL \
				and creature in preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").friendly_heal_targets(creature, match_manager.board_state):
			_confirm_self_heal(creature)
			return
		_cancel_current_selection()
		return

	# A burrowed attacker was selected only so it can be surfaced with a right-click — it cannot
	# heal, research or strike from underground (the engine rejects the request and the selection
	# silently evaporates). Swallow target clicks here; the one thing still allowed is handing the
	# selection to another creature.
	if not selected_attacker.can_attack():
		if is_player and creature != null and creature.can_act_in_combat():
			var carry_burrow: bool = _arrow_preview_suspended
			_cancel_current_selection()
			_select_attacker(creature)
			_arrow_preview_suspended = carry_burrow
		return

	# Giant Skeleton's DEF action consumes a friendly Skeleton instead of attacking. Like Tutelage,
	# route this before the ordinary "switch attacker" branch and commit the authored stance.
	if is_player and AttackerCapabilities.is_cannibalize_target(selected_attacker, creature):
		selected_attacker.switch_stance(Constants.Stance.DEFENSE)
		match_manager.board_state.mark_auras_dirty()
		_execute_player_attack(creature)
		return

	# HEAL element: friendly creature is a valid target — check BEFORE the "switch attacker"
	# branch so that clicking an ally who can_attack() heals them rather than selecting them.
	if is_player and creature != null and creature.is_alive():
		if selected_attacker.get_active_element() == Constants.ElementType.HEAL and creature in preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").friendly_heal_targets(selected_attacker, match_manager.board_state):
			_execute_player_attack(creature)
			return

	# AMPLIFY (Tutelage): clicking a friendly Icon with a Scholar selected empowers that Icon
	# (force ATTACK stance so the AMPLIFY attack ability resolves). Checked BEFORE the "switch
	# attacker" branch so the click directs research rather than selecting the Icon — mirroring HEAL.
	if is_player and creature != null and creature.is_alive() \
			and creature.definition.card_class == Constants.CardClass.ICON and not creature.is_untargetable() \
			and AttackerCapabilities.creature_has_research_ability(selected_attacker):
		selected_attacker.switch_stance(Constants.Stance.ATTACK)
		_execute_player_attack(creature)
		return

	# Clicking a different friendly attackable creature → switch to it. can_act_in_combat() so the
	# switch can also land on a burrowed creature, matching the idle-click gate.
	if is_player and creature != null and creature.can_act_in_combat():
		# Switching straight from one attacker to another is not "backing out" of the arrow preview,
		# so carry the suspension across the cancel: the face tracers stay up and a later cancel still
		# returns to the preview instead of stranding them.
		var carry_suspension: bool = _arrow_preview_suspended
		_cancel_current_selection()
		_select_attacker(creature)
		_arrow_preview_suspended = carry_suspension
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
	_hover.clear_hover_damage_preview()

	# Selecting an attacker changes no board data — only UI selection state.
	# Just reset and reapply highlights (no full 18-slot rebuild on the click→target path).
	_game_board.clear_all_highlights()

	# Surface-only selection: a creature burrowed in DEFENSE stance can now be SELECTED (so the
	# player can right-click it back into ATTACK) but cannot swing from down there — request_attack
	# rejects it. Painting red targets would promise attacks the engine refuses, so show the
	# selection ring alone and say what the click is actually for.
	if not attacker.can_attack():
		var burrow_slot_info: Dictionary = _game_board.get_slot_for_card(attacker)
		if not burrow_slot_info.is_empty():
			var burrow_slots: Array[CardSlot] = burrow_slot_info["slots"]
			var burrow_idx: int = burrow_slot_info["index"]
			if burrow_idx >= 0 and burrow_idx < burrow_slots.size():
				burrow_slots[burrow_idx].set_highlight("selected")
		_combat_log.add_event(
			"Selected %s — burrowed; right-click to surface into ATTACK stance" % _cname(attacker),
			"combat", "select")
		return

	_highlight_attacker_and_targets(attacker)

	if not match_manager.board_state.has_face_blocker(false):
		_combat_log.add_event("No blocking creatures — attack can hit opponent directly", "combat", "target")
	_combat_log.add_event("Selected %s — right-click to toggle stance, left-click target to attack" % _cname(attacker), "combat", "select")

func _deselect_attacker() -> void:
	selected_attacker = null
	interaction_state = InteractionState.PLAY_IDLE
	_hover.clear_hover_damage_preview()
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

## Compatibility delegates: BattleHoverPreview and GraveyardMenusController ask these through `_bc`,
## so the names stay on the controller even though the rules themselves now live in
## AttackerCapabilities. Call the helper directly from new code — these exist only so those two
## sub-controllers did not have to change alongside the extraction.
func _creature_has_research_ability(creature: TCGCardInstance) -> bool:
	return AttackerCapabilities.creature_has_research_ability(creature)

func _attacker_has_recycle(attacker: TCGCardInstance) -> bool:
	return AttackerCapabilities.attacker_has_recycle(attacker)

## Highlight type for a selectable player attacker: light-blue "has_ability" when it has a non-damage
## combat action, otherwise yellow "attackable".
func _attacker_highlight_type(creature: TCGCardInstance) -> String:
	return "has_ability" if AttackerCapabilities.creature_has_nondamage_ability(creature) else "attackable"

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

## Viewer-side counterpart to _get_creature_at, and NOT interchangeable with it: setup_viewer never
## assigns match_manager, so a spectator, a LAN guest or a replay watcher has no engine board to read.
## The authoritative board for those is the display-only state the snapshot stream rebuilds wholesale,
## which is the same source the special-aim tracer beside this reads.
## Argument order intentionally mirrors the hover caller (is_player first), unlike _get_creature_at.
func _viewer_creature_at(is_player: bool, is_front_row: bool, slot_index: int) -> TCGCardInstance:
	var board: TCGBoardState = _game_board.board_state
	if board == null:
		return null
	var row: Array
	if is_front_row:
		row = board.get_front_row(is_player)
	else:
		row = board.get_back_row(is_player)
	if slot_index < 0 or slot_index >= row.size():
		return null
	return row[slot_index] as TCGCardInstance

func _execute_player_attack(target: TCGCardInstance) -> void:
	# Clear the hover preview tracer — real flash arrows take over now.
	_hover.clear_hover_damage_preview()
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
		match_manager.request_attack(attacker, attack_stance, target, area_direction(target))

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

## Resolves the selected HEAL action against its caster only after an explicit shared-popup
## confirmation. `commit` lets the LAN viewer relay the same action; the local board uses the normal
## request_attack path. Cancel leaves the attacker selected so the player can choose another target.
func _confirm_self_heal(attacker: TCGCardInstance, commit: Callable = Callable(), chosen_stance: int = -1) -> void:
	if attacker == null or not attacker.is_alive():
		return
	var heal_stance: Constants.Stance = attacker.stance
	if chosen_stance >= 0:
		heal_stance = chosen_stance as Constants.Stance
	if attacker.get_element_for_stance(heal_stance) != Constants.ElementType.HEAL:
		return
	if _self_heal_confirm != null and is_instance_valid(_self_heal_confirm):
		if _self_heal_confirm.visible:
			return
		_self_heal_confirm.queue_free()

	var ability: CardAbility = attacker.get_ability_for_stance(heal_stance)
	var action_name: String = "heal"
	var title: String = "Heal Self?"
	var button_text: String = "Heal Self"
	if ability != null and ability.keyword == &"CLEANSE":
		action_name = "cleanse"
		title = "Cleanse Self?"
		button_text = "Cleanse Self"
	# StyledConfirmDialog uses a plain Label, so do not feed it the combat log's BBCode name.
	var card_name: String = attacker.definition.card_name if attacker.definition != null else "This creature"
	var dialog := StyledConfirmDialog.new()
	_self_heal_confirm = dialog
	dialog.setup(title, "Use %s's %s on itself?" % [card_name, action_name],
		button_text, "Keep Targeting")
	dialog.set_confirm_destructive(false)
	add_child(dialog)
	dialog.z_index = 4096
	dialog.move_to_front()
	dialog.confirmed.connect(func() -> void:
		_self_heal_confirm = null
		if commit.is_valid():
			commit.call()
		elif selected_attacker == attacker and attacker.is_alive() and attacker.can_attack():
			_execute_player_attack(attacker)
	)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(func() -> void: _self_heal_confirm = null)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup()

func _on_board_slot_right_clicked(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	if is_viewer:
		_viewer.on_board_slot_right_clicked(slot_index, is_front_row, is_player)
		return
	if _is_processing_input:
		return
	_is_processing_input = true

	# Right-click toggles stance from whichever state the board is idling in. PLAY and COMBAT are one
	# free-form phase now, so a player turn OPENS in PLAY_IDLE and only ever re-enters COMBAT_IDLE
	# after an attack resolves. Gating on the COMBAT_* states alone therefore swallowed every
	# right-click at the start of a turn, and the player had to left-click a creature first (which
	# moves the state to COMBAT_ATTACKER_SELECTED) before stance would flip. PLAY_IDLE is the same
	# "nothing selected, board is live" state this handler was written for — treat them identically.
	if interaction_state not in [InteractionState.PLAY_IDLE,
			InteractionState.COMBAT_IDLE,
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
		# The flip may have changed WHAT this creature attacks with (its stance ability's element, and
		# whether an equipped weapon's element applies at all). Re-check face eligibility so a creature
		# that just became a healer drops out of the face preview in the same frame.
		if not AttackerCapabilities.can_attack_face(preview_creature):
			_attack_toggles[preview_creature] = false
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
	# (UNTARGETABLE blocks attacking). Right-clicking is how the player toggles stance, so if we
	# gated purely on can_attack() the burrowed creature could never be selected to switch
	# back to ATTACK — locking it underground forever. Allow selection when the only thing
	# stopping the attack is the stance-gated UNTARGETABLE keyword; toggling to ATTACK releases it.
	if creature == null or (not creature.can_attack() and not creature.has_active_stance_keyword(&"UNTARGETABLE")):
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
		# Like the left-click switch, this is a hand-off between attackers rather than a cancel, so a
		# suspended arrow preview is carried across (see _handle_combat_attacker_click).
		var carry_suspension_rclick: bool = _arrow_preview_suspended
		if selected_attacker != null:
			_cancel_current_selection()
		_arrow_preview_suspended = carry_suspension_rclick
		selected_attacker = creature
		interaction_state = InteractionState.COMBAT_ATTACKER_SELECTED
		if not match_manager.board_state.has_face_blocker(false):
			_combat_log.add_event("No blocking creatures — attack can hit opponent directly", "combat", "target")
		_combat_log.add_event("Selected %s — right-click to toggle stance, left-click target to attack" % _cname(creature), "combat", "select")
		_toggle_stance(creature)
		call_deferred("_deferred_stance_refresh", creature)

func _deferred_stance_refresh(creature: TCGCardInstance) -> void:
	_game_board.refresh_full_board()
	_game_board.clear_all_highlights()
	# A creature that just dove back into its burrow cannot attack from down there, so leaving it
	# as the selected attacker would paint an attacker ring and a set of red targets the player can
	# no longer click. Hand the board back to the general attacker highlights instead — which still
	# include this one, since it can surface again while it has sub-turns left. _deselect_attacker
	# rather than _cancel_current_selection: this is the selection resolving, not the player backing
	# out of it, so the hand must not come back up.
	if not creature.can_attack():
		_deselect_attacker()
		_is_processing_input = false
		return
	_highlight_attacker_and_targets(creature)
	_is_processing_input = false

func _toggle_stance(creature: TCGCardInstance) -> void:
	# Stance is free to flip WHILE THE CREATURE STILL HAS SWINGS LEFT — including after it has
	# already attacked, so a body can trade its last sub-turn for a brace before the opponent's turn.
	#
	# What is still forbidden is the flip by a creature that has spent its whole volley: swinging at
	# full ATTACK power and then bracing at no cost would collapse the stance choice into "always
	# attack, then always flip", which is exactly what the old blanket lock existed to stop. So the
	# gate moved from "has it acted" to "has it anything left to spend", and the cost of flipping is
	# paid in sub-turns by recommit_combat_turns_for_stance() below rather than by refusing outright.
	# The re-burrow keeps its own exemption for the exhausted case — see AttackerCapabilities.can_reburrow_after_acting.
	var chosen_stance: Constants.Stance = Constants.Stance.DEFENSE \
		if creature.stance == Constants.Stance.ATTACK else Constants.Stance.ATTACK
	var result: Dictionary = match_manager.request_stance(true, creature, chosen_stance)
	if not result.ok:
		_combat_log.add_event(
			"%s cannot change stance right now" % _cname(creature),
			"warning", "stance")
		return
	var stance_name: String = "ATTACK" if creature.stance == Constants.Stance.ATTACK else "DEFENSE"
	_combat_log.add_event("%s switched to %s stance" % [_cref(creature), stance_name], "combat", "stance")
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

	if preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").has_forward_command(attacker):
		if preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").can_command(attacker, match_manager.board_state): _game_board.highlight_valid_targets([attacker], "has_ability")
		return

	var valid_targets: Array[TCGCardInstance] = match_manager.board_state.get_valid_targets(attacker, true)
	var all_enemies: Array[TCGCardInstance] = match_manager.board_state.get_all_creatures(false)
	var unavailable_targets: Array[TCGCardInstance] = []
	for enemy: TCGCardInstance in all_enemies:
		if enemy not in valid_targets:
			unavailable_targets.append(enemy)
	# Keep protected creatures visible as possible future targets: burrowed/spawn-protected bodies,
	# back-rank Icons screened by the front line, TAUNT-screened bodies, and similar exclusions get
	# a faint red square rather than disappearing from the targeting language entirely.
	_game_board.highlight_invalid_targets(unavailable_targets)
	var atk_element: Constants.ElementType = attacker.get_active_element()
	# No face blocker — light the opponent's identity square red. A spawning back-row creature stays
	# visible with its unavailable ring but does not screen the face.
	if not match_manager.board_state.has_face_blocker(false):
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
		for ally: TCGCardInstance in preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").friendly_heal_targets(attacker, match_manager.board_state):
			if ally == attacker or not ally.is_alive():
				continue
			if ally.is_undead():
				_game_board.highlight_valid_targets([ally], "valid_target")  # Red — heal damages undead
			else:
				_game_board.highlight_valid_targets([ally], "heal_living")  # Green — heal restores HP

	# AMPLIFY (Tutelage): a Scholar may "attack" a friendly Icon to permanently empower it — paint
	# every eligible (awake, targetable) friendly Icon green so the player can direct the research.
	if AttackerCapabilities.creature_has_research_ability(attacker):
		for ally: TCGCardInstance in match_manager.board_state.get_all_creatures(true):
			if ally == attacker or not ally.is_alive():
				continue
			if ally.definition.card_class != Constants.CardClass.ICON:
				continue
			if not ally.is_targetable_by(true):
				continue
			_game_board.highlight_valid_targets([ally], "heal_living")  # Green — beneficial

	# Cannabilize fuel is deliberately destructive, so friendly Skeletons paint red rather than the
	# green used for heals/research. Clicking one commits the Giant to DEF and sacrifices it.
	if AttackerCapabilities.creature_has_cannibalize_ability(attacker):
		for ally: TCGCardInstance in match_manager.board_state.get_all_creatures(true):
			if AttackerCapabilities.is_cannibalize_target(attacker, ally):
				_game_board.highlight_valid_targets([ally], "valid_target")

	# Each graveyard is independently eligible; Minions need a front slot and Icons a back slot.
	if attacker.has_intrinsic_keyword(&"RAISE_DEAD") and match_manager.board_state != null:
		var bs: TCGBoardState = match_manager.board_state
		var can_own: bool = GraveyardResolver.can_place_conjured_creature(bs, true, true, match_manager.active_spawn_points)
		var can_opp: bool = GraveyardResolver.can_place_conjured_creature(bs, true, false, match_manager.active_spawn_points)
		if can_own:
			_game_board.highlight_graveyard(true, "conjure")
		if can_opp:
			_game_board.highlight_graveyard(false, "conjure")
		if can_own or can_opp:
			_combat_log.add_event("%s can attack a graveyard to raise a creature" % _cname(attacker), "combat", "hint")

	# Recycle / Re-use: a RECYCLE (gear) or REUSE (gear + special) attacker may "attack" EITHER
	# graveyard to return a card to hand. Highlight each graveyard holding a recyclable card — but
	# only while there's hand space to receive it, so a full hand doesn't invite a wasted attack.
	if AttackerCapabilities.attacker_has_recycle(attacker) and match_manager.board_state != null:
		var rbs: TCGBoardState = match_manager.board_state
		var inc_special: bool = false  # RECYCLE is GEAR only (REUSE retired)
		if GraveyardResolver.can_receive_recycled_card(rbs, true):
			var r_own: bool = GraveyardResolver.graveyard_has_recyclable_card(rbs, true, inc_special)
			var r_opp: bool = GraveyardResolver.graveyard_has_recyclable_card(rbs, false, inc_special)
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
		if not TCGMatchManager.is_valid_launch_sacrifice(launcher, ally):
			continue
		if ally.has_intrinsic_keyword(&"LAUNCHABLE"):
			launchable_list.append(ally)
		else:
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
	if not TCGMatchManager.is_valid_launch_sacrifice(_launch_attacker, creature):
		return
	_launch_sacrifice = creature
	# Transition to enemy-target selection: show enemy highlights using the launcher
	selected_attacker = _launch_attacker
	interaction_state = InteractionState.COMBAT_ATTACKER_SELECTED
	_game_board.clear_all_highlights()
	_highlight_attacker_and_targets(_launch_attacker)
	var sac_type: String = "LAUNCHABLE (survives)" if creature.has_intrinsic_keyword(&"LAUNCHABLE") else "sacrifice"
	_combat_log.add_event("LAUNCHER: %s selected as %s — click an enemy to attack" % [
		_cname(creature), sac_type], "combat", "launcher")

## Handles left-click during attack selection phase — toggles a creature's attack ON/OFF.
func _handle_attack_selection_click(slot_index: int, is_front_row: bool, is_player: bool) -> void:
	if not is_player:
		return  # Enemy creatures cannot be toggled
	var creature: TCGCardInstance = _get_creature_at(slot_index, is_front_row, is_player)
	if creature == null or creature not in _attack_toggles:
		return  # Not a valid attacker

	# A creature with a non-damage ability that actually has somewhere to use it (an injured ally to
	# mend, a graveyard to conjure / recycle from) is SELECTED so the player can direct that action —
	# or send it at the face — rather than just toggling its attack. The face tracers stay up for the
	# whole detour (SUSPENDED, not cleared): every other creature is still committed to the face, so
	# hiding their previews here made a click on a healer look like it had cancelled the attack.
	# Cancelling the detour restores the preview verbatim (see _cancel_current_selection); directing
	# the ability hands off to _check_arrow_preview_transition as before.
	if AttackerCapabilities.creature_has_nondamage_ability(creature) \
			and AttackerCapabilities.attacker_has_ally_or_graveyard_action(creature, match_manager.board_state):
		_arrow_preview_suspended = true
		_game_board.clear_all_highlights()
		_select_attacker(creature)
		return

	# Plain attacker (or an ability creature with no action available) — toggle ON/OFF. A creature
	# whose live swing is a heal can never be aimed at the face, so it stays OFF and says why
	# instead of silently accepting a toggle the resolve step would drop anyway.
	if not AttackerCapabilities.can_attack_face(creature):
		_attack_toggles[creature] = false
		_combat_log.add_event("%s attacks with %s — a heal can't be sent at the opponent; right-click to change stance" % [
			_cname(creature), _celem(creature.get_active_element())], "combat", "stance")
		_game_board.clear_all_highlights()
		_refresh_attack_selection_highlights()
		_draw_attack_arrows()
		return

	_attack_toggles[creature] = not _attack_toggles[creature]
	var is_on: bool = _attack_toggles[creature]

	var stance_name: String = "ON" if is_on else "OFF"
	_combat_log.add_event("%s attack toggled %s" % [_cname(creature), stance_name], "combat", "stance")

	# Update visuals
	_game_board.clear_all_highlights()
	_refresh_attack_selection_highlights()
	_draw_attack_arrows()

## Applies highlights for all creatures during attack selection based on toggle state. A creature
## with a non-damage ability keeps its blue "has_ability" flag for the whole preview (regardless of
## its attack toggle) so the player can see it can still heal / conjure / recycle this turn; plain
## attackers paint yellow "attackable" while toggled ON.
func _refresh_attack_selection_highlights() -> void:
	for creature: TCGCardInstance in _attack_toggles.keys():
		if not creature.is_alive():
			continue
		if AttackerCapabilities.creature_has_nondamage_ability(creature):
			_game_board.highlight_valid_targets([creature], "has_ability")
		elif _attack_toggles[creature]:
			_game_board.highlight_valid_targets([creature], "attackable")
		# Plain OFF creatures get no highlight (default/neutral appearance)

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

## Enters (or re-enters) the end-of-combat face-tracer preview. `preserve_toggles` keeps the ON/OFF
## choices the player already made for creatures that are still in the preview — used when returning
## from an ability detour so the detour never silently rewrites the player's attack plan.
func _enter_arrow_preview(attackers: Array[TCGCardInstance], preserve_toggles: bool = false) -> void:
	interaction_state = InteractionState.COMBAT_ARROW_PREVIEW
	_arrow_preview_attackers = attackers
	selected_attacker = null
	_arrow_preview_suspended = false

	var previous: Dictionary = _attack_toggles.duplicate() if preserve_toggles else {}
	_attack_toggles.clear()
	for creature: TCGCardInstance in attackers:
		if creature.is_alive():
			_attack_toggles[creature] = bool(previous[creature]) if previous.has(creature) \
				else AttackerCapabilities.default_attack_toggle(creature)

	_game_board.clear_all_highlights()
	_refresh_attack_selection_highlights()
	_draw_attack_arrows()

	# Show the END button — its caption is fixed, so entering the preview only has to make sure it
	# is on screen.
	_hand_area.set_end_phase_visible(true)

	var total_damage: int = 0
	for attacker: TCGCardInstance in attackers:
		total_damage += attacker.get_effective_attack() * attacker.get_display_speed()
	_combat_log.add_event(
		"%d creature(s) ready — click to toggle attacks, right-click for stance, End Turn to confirm (%d damage)" % [
		attackers.size(), total_damage], "combat", "combat")

## Restores a SUSPENDED arrow preview after an ability detour ended without an attack (the player
## cancelled, or the ability had nowhere to land). The tracers were never cleared, so this only has
## to put the state machine and the highlights back — with the player's toggles intact. Falls back
## to a normal teardown if there is nothing left to preview.
func _restore_arrow_preview() -> void:
	_arrow_preview_suspended = false
	var remaining: Array[TCGCardInstance] = _get_remaining_attackers()
	if remaining.is_empty():
		_clear_attack_arrows()
		_arrow_preview_attackers.clear()
		_attack_toggles.clear()
		return
	_enter_arrow_preview(remaining, true)

func _draw_attack_arrows() -> void:
	if _attack_arrows_overlay == null:
		return
	var arrow_data: Array[Dictionary] = []
	var target_pos: Vector2 = _game_board.get_identity_global_center(false)
	var total_face_damage: int = 0

	for attacker: TCGCardInstance in _arrow_preview_attackers:
		if not attacker.can_attack():
			continue
		# A HEAL-element swing can't be sent at the face, so it never gets a tracer (or a share of
		# the summed face damage) however its toggle happens to be set.
		if not AttackerCapabilities.can_attack_face(attacker):
			continue
		# Only draw arrows for creatures toggled ON
		if not _attack_toggles.get(attacker, false):
			continue
		var attacker_pos: Vector2 = _game_board.get_card_global_center(attacker)
		if attacker_pos == Vector2.ZERO:
			continue
		var damage: int = attacker.get_effective_attack()
		var element: Constants.ElementType = attacker.get_active_element()

		# Up to three parallel arrows for the remaining combat turns: centre first, then one on either
		# side. The face total still includes every swing when an unusual speed exceeds the visual cap.
		#
		# get_display_speed(), NOT combat_turns_remaining. Before a creature's first swing the stored
		# count is only an ESTIMATE: prepare_for_combat() fills it in at the top of the turn, when
		# every body is still in the stance it ended the last turn in, and commit_combat_turns()
		# re-derives it from effective speed at the moment of the first attack. Anything that changes
		# effective speed in between — flipping to a stance whose ability carries speed_modifier
		# (Harlequin Jo's Split Kick, Scraphopper), picking up FURY, HERDSTRIKE tracking current HP,
		# a speed aura — left the estimate stale, so the face preview drew ONE tracer for a creature
		# that then swung twice on End Turn. get_display_speed() reads live effective speed until the
		# count is committed and the committed remainder afterwards, which is exactly what
		# _resolve_sequential_attacks' `while can_attack()` loop will spend.
		var attack_count: int = maxi(attacker.get_display_speed(), 0)
		for lane: int in range(AttackArrowsOverlay.parallel_count(attack_count)):
			arrow_data.append({
				"from_global": attacker_pos,
				"to_global": target_pos,
				"damage": damage,
				"element": element,
				"offset": AttackArrowsOverlay.parallel_offset(attacker_pos, target_pos, lane),
				"source": attacker,  # live reference — overlay re-queries on every draw
			})
		total_face_damage += damage * attack_count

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

## Tears the face-tracer preview down. Also ends any SUSPENDED preview: this is the one primitive
## that removes the tracers, so once it has run there is nothing left to restore.
func _clear_attack_arrows() -> void:
	_arrow_preview_suspended = false
	if _attack_arrows_overlay != null:
		_attack_arrows_overlay.clear_persistent_arrows()
	# Drop the summed direct-attack number painted on the opponent's identity square. Safe here:
	# every _clear_attack_arrows site (cancel, resolve, match end) is an arrow-preview teardown,
	# and no per-creature hover preview is active in that state.
	if _floating_combat_text != null:
		_floating_combat_text.clear_preview_text()

## Arms the face-tracer preview when the opponent's board is ALREADY undefended at the moment this
## is called — the turn-start twin of _check_arrow_preview_transition, which only fires after an
## attack resolves. Returns true when it entered the preview.
##
## Deliberately narrower than _check_arrow_preview_transition: it ONLY ever enters the preview and
## leaves interaction_state untouched in every other case, so a turn opening against a defended board
## still starts in PLAY_IDLE. It never ends the turn either — a turn must not resolve itself before
## the player has looked at it.
func _arm_undefended_face_preview() -> bool:
	if is_viewer or match_manager == null or match_manager.board_state == null:
		return false
	if match_manager.match_state != TCGMatchManager.MatchState.IN_PROGRESS:
		return false
	if not match_manager.is_player_turn or match_manager.current_phase != Constants.TurnPhase.PLAY:
		return false
	# An empty target list alone is insufficient: use the shared row-aware screen rule. Spawning
	# back-row creatures are the exception and do not defend the identity square.
	if match_manager.board_state.has_face_blocker(false):
		return false
	var remaining: Array[TCGCardInstance] = _get_remaining_attackers()
	if remaining.is_empty():
		return false
	for attacker: TCGCardInstance in remaining:
		# Any defender at all and the face is not a legal target — the front-row-first rule stands.
		if not match_manager.board_state.get_valid_targets(attacker, true).is_empty():
			return false
		# A burrowed creature must surface before it can swing; opening the preview now would
		# silently forfeit it (the same rule _check_arrow_preview_transition applies).
		if attacker.can_surface_to_attack():
			return false
	# An all-healer board has nothing to send at the face, so an empty preview would just be a
	# tracer-less state the player has to click out of. Stay idle instead.
	var any_face_attacker: bool = false
	for attacker: TCGCardInstance in remaining:
		if AttackerCapabilities.default_attack_toggle(attacker):
			any_face_attacker = true
			break
	if not any_face_attacker:
		return false
	_enter_arrow_preview(remaining)
	return true

## True when at least one creature in the current preview is both toggled ON and actually able to
## reach the face — i.e. End Turn has a swing to resolve. The same pair of tests _resolve_sequential_
## attacks collects with, so the two can never disagree about whether there is anything to commit.
func _has_toggled_face_attacker() -> bool:
	for creature: Variant in _attack_toggles:
		var card: TCGCardInstance = creature as TCGCardInstance
		if card != null and _attack_toggles[card] and AttackerCapabilities.can_attack_face(card):
			return true
	return false

func _check_arrow_preview_transition() -> void:
	var remaining_attackers: Array[TCGCardInstance] = _get_remaining_attackers()

	if remaining_attackers.is_empty():
		# Combat is over — no preview to keep alive, so drop any suspended tracers with it.
		_clear_attack_arrows()
		_arrow_preview_attackers.clear()
		_attack_toggles.clear()
		_end_turn_or_return_to_idle()
		return

	# Check if ANY remaining attacker still has creature targets
	var has_creature_targets: bool = false
	for attacker: TCGCardInstance in remaining_attackers:
		var targets: Array[TCGCardInstance] = match_manager.board_state.get_valid_targets(attacker, true)
		if not targets.is_empty():
			has_creature_targets = true
			break

	if has_creature_targets:
		# Some attackers still have creature targets — stay in COMBAT_IDLE. The face preview does not
		# apply while defenders are up, so a suspended one is torn down here rather than restored.
		_clear_attack_arrows()
		_arrow_preview_attackers.clear()
		_attack_toggles.clear()
		interaction_state = InteractionState.COMBAT_IDLE
		_game_board.clear_all_highlights()
		_paint_attacker_highlights(remaining_attackers)
		return

	# Protected blockers still occupy the screen even when no legal creature target exists. A
	# spawning back-row creature is not a blocker, so it proceeds to the face preview instead.
	if match_manager.board_state.has_face_blocker(false):
		_clear_attack_arrows()
		_arrow_preview_attackers.clear()
		_attack_toggles.clear()
		interaction_state = InteractionState.COMBAT_IDLE
		_game_board.clear_all_highlights()
		_paint_attacker_highlights(remaining_attackers)
		return

	# No enemy creature targets remain. A still-burrowed creature can't strike the face until it
	# surfaces (right-click to ATTACK stance), so hold everyone in COMBAT_IDLE while one exists —
	# otherwise the auto direct-attack preview would silently forfeit it. (Heal/conjure/recycle
	# creatures used to hold the state here too, which suppressed the whole face-attack preview until
	# they were spent; they no longer block it — see below.)
	for attacker: TCGCardInstance in remaining_attackers:
		if attacker.can_surface_to_attack():
			_clear_attack_arrows()
			_arrow_preview_attackers.clear()
			_attack_toggles.clear()
			interaction_state = InteractionState.COMBAT_IDLE
			_game_board.clear_all_highlights()
			_paint_attacker_highlights(remaining_attackers)
			return

	# Otherwise show the direct-attack arrow preview right away so the player sees the face-damage
	# tracers. Creatures with a non-damage ability (HEAL / RAISE_DEAD / RECYCLE) are carried into the
	# preview keeping their blue "has_ability" highlight and stay selectable — clicking one directs
	# its heal / conjure / recycle (or sends it at the face) — so they no longer suppress the preview
	# for the plain attackers beside them. Coming back from a suspended preview keeps the player's
	# ON/OFF toggles; a fresh entry starts from the defaults.
	_enter_arrow_preview(remaining_attackers, _arrow_preview_suspended)


## Resolves selected attacks sequentially, pausing between each hit for the player's chosen
## animation speed (Instant runs the whole volley in one frame).
func _resolve_sequential_attacks(end_turn_after: bool = false) -> void:
	_clear_attack_arrows()
	_game_board.clear_all_highlights()

	# Collect selected attackers in board order (front L→R, back L→R). AttackerCapabilities.can_attack_face is the same
	# gate the preview drew its tracers with, so what resolves here is exactly what the player saw —
	# a HEAL-element swing is never committed to the opponent's face.
	var attackers: Array[TCGCardInstance] = []
	var front: Array = match_manager.board_state.get_front_row(true)
	for card in front:
		if card != null and _attack_toggles.get(card, false) and AttackerCapabilities.can_attack_face(card):
			attackers.append(card)
	var back: Array = match_manager.board_state.get_back_row(true)
	for card in back:
		if card != null and _attack_toggles.get(card, false) and AttackerCapabilities.can_attack_face(card):
			attackers.append(card)

	_attack_toggles.clear()
	_arrow_preview_attackers.clear()
	interaction_state = InteractionState.WAITING

	if attackers.is_empty():
		# END is an explicit commitment: an empty selection means bank every unspent sub-turn (Deer
		# Herd / Take Root) and run END now. Clicking the face itself remains a preview commit and
		# returns to play when it had nothing selected.
		if end_turn_after:
			_commit_end_turn()
		else:
			_end_turn_or_return_to_idle()
		return

	# The engine owns one bounded action and its final HP check. Cosmetic pacing
	# still honors the player's animation setting; no checkpoint lands mid-volley.
	var volley: Dictionary = await match_manager.request_direct_volley_paced(attackers, animation_delay())
	_game_board.clear_all_highlights()
	if not is_inside_tree() or is_queued_for_deletion(): return
	if bool(volley.get("ended", false)): return
	if not bool(volley.get("ok", false)):
		_end_turn_or_return_to_idle()
		return

	if end_turn_after:
		# END resolves only the attacks the player left toggled ON, then always fires the END phase.
		# Leftover SP and deliberately toggled-OFF creatures must not turn this into a second click.
		_commit_end_turn()
	else:
		_end_turn_or_return_to_idle()

func _on_identity_clicked(p_is_player: bool) -> void:
	# Sandbox: Ctrl+Click an identity square. The opponent's toggles the AI on/off; the player's
	# opens an editor for the play square's name, profile picture, and current/max HP.
	if _sandbox.sandbox_mode and Input.is_key_pressed(KEY_CTRL):
		if p_is_player:
			_sandbox.show_debug_player_editor()
		else:
			_sandbox.ai_enabled = not _sandbox.ai_enabled
			_combat_log.add_event("DEBUG: AI toggled %s" % ("ON" if _sandbox.ai_enabled else "OFF"), "warning", "debug")
		return
	if is_viewer:
		_viewer.on_identity_clicked(p_is_player)
		return
	# Face-targeting specials (SELF_PLAYER / ENEMY_PLAYER) are confirmed by clicking the matching
	# identity square during the targeting phase — they have no board creature to pick.
	if interaction_state == InteractionState.PLAY_CHOOSING_TARGET \
			and _selected_card != null \
			and _selected_card.definition.card_class == Constants.CardClass.SPECIAL:
		var face_ok: bool = (p_is_player and SpecialResolver.targets_self_face(_special_target_type)) \
			or (not p_is_player and SpecialResolver.targets_enemy_face(_special_target_type))
		if face_ok:
			_confirm_face_special()
			return
		# An identity square is part of its side of the board, so a special that fires from any
		# square of that side fires from it too rather than doing nothing.
		if _is_aiming_side_click_at(p_is_player):
			_fire_side_click_special(p_is_player)
		return
	if interaction_state == InteractionState.COMBAT_ATTACKER_SELECTED and not p_is_player:
		if selected_attacker == null:
			return
		if not match_manager.board_state.has_face_blocker(false):
			_execute_player_attack(null)  # null target = direct damage
		else:
			# Board has creatures — can't bypass them; keep selection so player can pick a target
			_combat_log.add_event("Can't attack player directly while creatures are in play", "warning", "warn")
	elif interaction_state == InteractionState.COMBAT_ARROW_PREVIEW and not p_is_player:
		# The tracers are drawn to the enemy square and the board is known to have no blocker, so
		# clicking that square is the manual version of End Turn's auto-attack: commit whatever is
		# currently toggled on. Previously this was a no-op, which left the face looking clickable
		# but doing nothing.
		_resolve_sequential_attacks()
	elif interaction_state == InteractionState.COMBAT_ARROW_PREVIEW:
		pass  # clicking your OWN square during the preview does nothing
	else:
		# An idle click on either identity square opens that side's read-only stats panel — but a
		# click that CANCELS something only cancels. Popping a modal on top of the cancellation would
		# make "click away to deselect" cost an extra dismissal.
		var had_selection: bool = _has_active_selection()
		_cancel_current_selection()
		if not had_selection:
			_info_popups.open_player_panel(p_is_player)

## Deck square click. Opens that side's read-only Deck panel (cards left, hand cap, draw rate) —
## the same popup flow the graveyard square already has. Cancels any pending selection first,
## matching the graveyard viewer.
func _on_deck_or_graveyard_clicked(is_player: bool) -> void:
	# Sandbox: Ctrl+Click your own deck opens the add-card-to-hand browser.
	if _sandbox.sandbox_mode and Input.is_key_pressed(KEY_CTRL) and is_player:
		_sandbox.show_debug_hand_add_menu()
		return
	if is_viewer:
		_viewer.cancel_selection()
	else:
		_cancel_current_selection()
	_info_popups.open_deck_panel(is_player)

## Rules displayed by the Deck popup in either an engine-backed or snapshot-backed battle.
func displayed_match_rules() -> TCGMatchRules:
	if match_manager != null and match_manager.rules != null:
		return match_manager.rules
	return _v_match_rules

func displayed_paid_draw_cost() -> int:
	if match_manager != null:
		return match_manager.current_paid_draw_cost()
	return _v_paid_draw_cost

func displayed_player_economy_effects(is_player: bool) -> Array:
	if match_manager != null:
		return match_manager.get_player_economy_effects(is_player)
	return _v_your_economy_effects if is_player else _v_their_economy_effects

func displayed_player_board_aura_effects(is_player: bool) -> Array:
	if match_manager != null:
		return match_manager.get_player_board_aura_effects(is_player)
	return _v_your_board_aura_effects if is_player else _v_their_board_aura_effects

func displayed_deck_remaining(is_player: bool) -> int:
	if _game_board == null or _game_board.board_state == null:
		return 0
	return _game_board.board_state.get_deck(is_player).size()

## Only the bottom/owned Deck popup is actionable. Spectators and opponent deck panels remain
## informational; LAN guests use the host-computed flag shipped in their latest snapshot.
func can_purchase_draw_from_deck_popup() -> bool:
	if is_viewer:
		return not is_spectator and _v_can_purchase_draw
	return match_manager != null and match_manager.can_purchase_draw(true)

func purchase_draw_from_deck_popup() -> void:
	purchase_draw_from_hand()

func purchase_draw_from_hand() -> void:
	if not can_purchase_draw_from_deck_popup():
		return
	if is_viewer:
		_viewer.submit({"type": "draw"})
		_v_can_purchase_draw = false # suppress duplicate clicks until the host snapshot returns
		return
	if match_manager.request_purchase_draw():
		_refresh_after_action()

## Resumes combat after a conjure / recycle graveyard action resolved by the
## GraveyardMenusController — exactly like a normal attack: refresh the board, then
## re-select the attacker if it can still act, otherwise deselect and re-evaluate the
## combat transition (direct-attack preview / auto-skip).
func resume_after_graveyard_action(attacker: TCGCardInstance) -> void:
	_game_board.refresh_full_board()
	if attacker.is_alive() and attacker.can_attack():
		_game_board.clear_all_highlights()
		_select_attacker(attacker)
	else:
		_deselect_attacker()
		_check_arrow_preview_transition()

# ---------------------------------------------------------------------------
# Card preview hover handlers (hand only — board/identity hover lives in BattleHoverPreview)
# ---------------------------------------------------------------------------

func _on_hand_hovered(hand_index: int) -> void:
	# Reaching for the cards is the counterpart of clicking the field: a peek springs back to full
	# height so the card under the cursor is whole. Only while nothing is mid-placement — during a
	# target selection the half-drop is what makes the board readable, and undoing it would fight
	# the very selection that asked for it.
	if _hand_peeking and not has_pending_target_selection():
		_set_hand_peek(false)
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

## Human-readable list of combat actions ending the turn would throw away, or "" when none remain.
## Banked spawn points and playable cards are deliberately absent: ending the turn preserves SP, so
## choosing not to spend it is an economy decision rather than a loss the confirmation must warn of.
func _unused_turn_summary() -> String:
	if match_manager == null or match_manager.board_state == null:
		return ""
	var board: TCGBoardState = match_manager.board_state
	var attacks: int = TurnActionAvailability.combat_action_count(
		board, true, match_manager.active_spawn_points)
	if attacks > 0:
		return "%d creature%s can still attack" % [attacks, "" if attacks == 1 else "s"]
	return ""

## True while the turn still has SOMETHING to spend — an attack, an affordable hand card, or the
## configured paid draw. The same shared test drives local and LAN auto-end behavior.
func _turn_has_actions_left() -> bool:
	if match_manager == null or match_manager.board_state == null:
		return false
	return TurnActionAvailability.has_actions(
		match_manager.board_state,
		match_manager.board_state.get_hand(true),
		true,
		match_manager.active_spawn_points,
		match_manager.can_purchase_draw(true))

## Ends a local human turn as soon as it contains no legal decision. Kept separate from
## _end_turn_or_return_to_idle because phase start and card plays reach it without a combat volley.
func _maybe_auto_end_turn() -> bool:
	if is_viewer or match_manager == null or match_manager.board_state == null:
		return false
	if not match_manager.is_player_turn or match_manager.current_phase != Constants.TurnPhase.PLAY:
		return false
	if _turn_has_actions_left():
		return false
	_commit_end_turn()
	return true

## Called when the last attack of the turn resolves. Running out of ATTACKS is not running out of
## TURN: PLAY and COMBAT are one free-form phase, so spawn points still in the pool can buy gear, a
## Special, or a body that is itself able to attack. Only end the turn when nothing at all is left;
## otherwise drop back to idle and let the player spend the rest and press End Turn themselves.
func _end_turn_or_return_to_idle() -> void:
	if _turn_has_actions_left():
		# The manager keeps _waiting_for_player_combat armed for the whole PLAY phase, so returning
		# to idle needs no call into it — a body spawned from here can still swing.
		_cancel_current_selection()
		interaction_state = InteractionState.PLAY_IDLE
		_refresh_after_action()
		return
	_commit_end_turn()

## Confirms replacing an occupied gear slot and shows the exact card that will be discarded. Shared
## with BattleViewerController so a LAN guest sees the same warning and card-detail presentation as
## the local/host player; only the supplied commit callable differs.
func _confirm_gear_replacement(displaced: TCGCardInstance, replacement: TCGCardInstance,
		commit: Callable) -> void:
	if displaced == null or displaced.definition == null or replacement == null \
			or replacement.definition == null or not commit.is_valid():
		return
	var dialog := StyledConfirmDialog.new()
	dialog.setup("Replace Gear?",
		"Discard %s and equip %s?" % [
			displaced.definition.card_name, replacement.definition.card_name],
		"Discard & Equip", "Keep Gear")
	add_child(dialog)
	dialog.z_index = 4096
	dialog.move_to_front()

	# A plain holder fixes the card to a compact 5:7 rect without propagating the detail panel's
	# tall wrapped-content minimum into the dialog (the same containment used by prize previews).
	var preview_height: float = clampf(get_viewport_rect().size.y * 0.38, 210.0, 350.0)
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(floorf(preview_height * 5.0 / 7.0), floorf(preview_height))
	holder.clip_contents = true
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dialog.set_custom_content(holder)
	var detail := CardDetailCreaturePanel.new()
	detail.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(detail)
	detail.update_card(displaced)
	detail.apply_guild_style(displaced.definition.faction)

	dialog.confirmed.connect(commit)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup()

## Confirms throwing away the turn's remaining actions. Uses StyledConfirmDialog — the game's own
## gold-framed popup — rather than the native ConfirmationDialog, so it carries the same chrome as
## every other confirmation. Built on demand and freed on either answer so no dialog state outlives
## the match.
##
## `commit` is what a YES runs: the local engine hand-off by default, or the viewer's relayed
## hand-off (BattleViewerController.commit_end_turn) — so a LAN guest gets the exact same guard,
## wording and chrome the host gets.
func _confirm_end_turn(unused: String, commit: Callable = Callable()) -> void:
	var dialog := StyledConfirmDialog.new()
	dialog.setup("End Turn?",
		"You still have %s.\n\nEnd the turn anyway?" % unused,
		"End Turn", "Keep Playing")
	add_child(dialog)
	# The damage tracers and floating combat text are siblings added earlier in _build_ui, so a
	# freshly added dialog still draws UNDER them on equal z. Lift it explicitly: a modal prompt
	# has to be readable over whatever it interrupts.
	dialog.z_index = 4096
	dialog.move_to_front()
	dialog.confirmed.connect(commit if commit.is_valid() else _commit_end_turn)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup()

## The actual turn hand-off, shared by the confirmed and the nothing-left-to-do paths.
func _commit_end_turn() -> void:
	_cancel_current_selection()
	interaction_state = InteractionState.WAITING
	match_manager.request_end_play_phase()

func _on_end_phase_pressed() -> void:
	if is_viewer:
		_viewer.on_end_phase_pressed()
		return
	# Arrow-preview: the player has already picked which attackers swing at the face. End Turn is
	# the "go" button for that selection AND the turn hand-off, never a prompt. Toggled-OFF bodies
	# stay unspent so END-phase growth mechanics can consume their banked turns.
	if interaction_state == InteractionState.COMBAT_ARROW_PREVIEW:
		if _has_toggled_face_attacker():
			_resolve_sequential_attacks(true)
			return
		# An empty selection is deliberate too: end without manufacturing a face attack from the
		# remaining allowance.
		_commit_end_turn()
		return

	# Otherwise one free-form phase means one way to end a turn: confirm what is being thrown away,
	# then hand over. Every other interaction state routes through here, including the COMBAT_*
	# states the manager re-prompts into after an attack — ending a turn from mid-combat must get
	# the same guard the PLAY states get.
	var unused: String = _unused_turn_summary()
	if unused != "":
		_confirm_end_turn(unused)
		return
	_commit_end_turn()

## The red ✕ on the combat log. It opens the PAUSE MENU rather than jumping straight to the quit
## prompt: from there Resume, Settings, Help and Credits are all reachable, and Quit still routes
## through _on_exit_requested() below, so the campaign defeat warning and the spectator confirmation
## are unchanged. Previously the only thing the ✕ could do was leave, which made the one obvious
## button on the screen the most destructive one.
##
## The exception is the post-game screen: the match is already resolved, there is nothing to pause,
## and ✕ there means "done, take me back".
func _on_exit_button_pressed() -> void:
	if _post_game != null and _post_game.visible:
		_on_exit_requested()
		return
	_show_pause_overlay()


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
		var msg: String
		if replay_mode:
			msg = "Stop watching this replay?"
		elif is_spectator:
			msg = "Are you sure you want to stop spectating and leave the match?"
		else:
			msg = "Are you sure you want to leave the current match?\nLeaving forfeits the game."
		var title: String = "Leave Replay" if replay_mode else "Leave Match"
		_quit_confirm.setup(title, msg, "Leave", "Keep Watching" if is_spectator else "Keep Playing")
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
		_quit_confirm.confirmed.connect(_confirm_match_forfeit)
		add_child(_quit_confirm)
	_quit_confirm.popup()

## Finish the authoritative match before leaving. The engine signal still reaches
## replay/network observers; the menu owns the established forfeit economy and run-abandon policy.
func _confirm_match_forfeit() -> void:
	if recovery_session != null:
		if _terminal_result_presenting or _terminal_result_settled:
			return
		recovery_session.context["forfeit"] = true
		_leaving_via_concession = true
		match_manager.concede(true, "forfeit")
		_leaving_via_concession = false
		await _on_match_ended("victory" if match_manager.match_state == TCGMatchManager.MatchState.VICTORY else "defeat")
		if _terminal_result_settled:
			match_finished.emit("exit", "back")
		return
	if not _retire_recovery(_confirm_match_forfeit):
		return
	if _leaving_via_concession:
		return
	if match_manager == null or match_manager.match_state != TCGMatchManager.MatchState.IN_PROGRESS:
		match_finished.emit("exit", "back")
		return
	_leaving_via_concession = true
	match_manager.concede(true, "forfeit")
	if match_manager.match_state == TCGMatchManager.MatchState.VICTORY:
		# An earlier lethal effect keeps its winner even if Leave arrives before its end check.
		_leaving_via_concession = false
		_on_match_ended("victory")
		_save_match_history("victory")
		match_finished.emit("exit", "back")
		return
	if match_manager.match_state != TCGMatchManager.MatchState.DEFEAT:
		_leaving_via_concession = false
		return
	_save_match_history("forfeit")
	match_finished.emit("forfeit", "back")


## Shows the shared pause overlay (Resume / Theme / Quit) for the Icons TCG play context.
## Quit routes to the normal exit flow so the campaign defeat warning still appears.
func _show_pause_overlay() -> void:
	_set_local_pause(true)
	if recovery_session != null:
		if recovery_session.use_command_journal: _request_checkpoint()
		else: recovery_session.checkpoint()
	if _pause_overlay != null and is_instance_valid(_pause_overlay):
		return
	var overlay := PauseOverlay.new()
	overlay.setup(&"tcg_play", "Quit Match", true, &"core",
		func() -> Array: return CardDatabase.get_all_cards())
	overlay.process_mode = Node.PROCESS_MODE_ALWAYS
	overlay.resumed.connect(_close_pause_overlay)
	overlay.quit_requested.connect(func() -> void:
		_close_pause_overlay()
		_on_exit_requested()
	)
	add_child(overlay)
	_pause_overlay = overlay

func _close_pause_overlay() -> void:
	_set_local_pause(false)
	if _pause_overlay != null and is_instance_valid(_pause_overlay):
		_pause_overlay.queue_free()
	_pause_overlay = null

func _toggle_hand() -> void:
	_hand_expanded = not _hand_expanded
	_hand_peeking = false
	if _hand_peek_catcher != null:
		_hand_peek_catcher.visible = false
	_slide_hand_to(0.0 if _hand_expanded else 1.0)

## Moves the hand panel to one of its three resting shapes, expressed as `drop_ratio` — the share of
## its own height it has slid below the screen:
##   0.0                   fully out (EXPANDED): cards flush to the bottom edge
##   HAND_ICON_PEEK_RATIO  the half-drop peek: the SP box's top half, and its number, stay on screen
##   >= 1.0                COLLAPSED
##
## **Collapsing is no longer a slide off-screen.** With the bottom bar gone, the collapsed hand IS
## the bar: the panel shrinks in place to `_hand_bar_height()` and stays visible, showing "HAND" +
## spawn points and a small END. So this animates a resize for that case and a translation for the
## other two — offset_top and offset_bottom together either way, so the cards stay hit-testable the
## whole way.
func _slide_hand_to(drop_ratio: float) -> void:
	if _hand_panel == null:
		return
	var collapsed: bool = drop_ratio >= 1.0
	# Swap the contents up front rather than on arrival: the bar should already be painted while the
	# panel is still travelling to bar height, otherwise the shrink shows a squashed card row.
	# Addressed through the OCCUPANT, so a mounted replacement (the replay controls) switches to its
	# own slim-bar layout on the same slide the hand would have.
	if _hand_occupant != null and is_instance_valid(_hand_occupant) \
			and _hand_occupant.has_method("set_collapsed"):
		_hand_occupant.set_collapsed(collapsed)

	var top: float
	var bottom: float
	if collapsed:
		top = -_hand_bar_height()
		bottom = 0.0
	else:
		var hand_height: float = get_viewport_rect().size.y * HAND_PANEL_HEIGHT_RATIO
		var drop: float = hand_height * drop_ratio
		top = -hand_height + drop
		bottom = drop

	# Must track the offsets: a minimum taller than the rect would force the panel back open and the
	# collapsed bar could never be bar-height.
	_hand_panel.custom_minimum_size.y = bottom - top
	_hand_panel.visible = true
	_hand_panel.modulate.a = 1.0

	if _hand_slide_tween != null and _hand_slide_tween.is_valid():
		_hand_slide_tween.kill()  # a second toggle mid-slide retargets instead of fighting
	_hand_slide_tween = create_tween()
	_hand_slide_tween.set_parallel(true)
	_hand_slide_tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_hand_slide_tween.tween_property(_hand_panel, "offset_top", top, HAND_SLIDE_SECONDS)
	_hand_slide_tween.tween_property(_hand_panel, "offset_bottom", bottom, HAND_SLIDE_SECONDS)

## Drops the hand to its peek position (or restores it). No-op when the hand is already collapsed to
## the bar — there is nothing to get out of the way of.
func _set_hand_peek(peeking: bool) -> void:
	if not _hand_expanded or _hand_peeking == peeking:
		return
	_hand_peeking = peeking
	if _hand_peek_catcher != null:
		_hand_peek_catcher.visible = peeking and _hand_occupant == _hand_area
	_slide_hand_to(HAND_ICON_PEEK_RATIO if peeking else 0.0)


## The END-button rule, unchanged from the old bottom bar: offered only when the player has a phase
## they can actually end. Lives here now that the hand panel owns the button.
##
## Takes a plain bool rather than the phase it used to: with the one-phase turn there is exactly one
## endable phase (PLAY), so callers that knew the button belonged on-screen were passing a fabricated
## TurnPhase.COMBAT purely to satisfy an OR-arm the match can never enter.
func _set_end_button_visible(visible_now: bool) -> void:
	if _hand_area == null:
		return
	_hand_area.set_end_phase_visible(visible_now)

# ---------------------------------------------------------------------------
# Post-game actions
# ---------------------------------------------------------------------------

func _on_back_to_menu() -> void:
	if postmatch_batch != null and (postmatch_batch.remaining() > 0 or not _flush_post_match_rewards()):
		_recovery_notice(postmatch_batch.error if not postmatch_batch.error.is_empty() else "Finish the remaining spins before returning.", _on_back_to_menu)
		return
	if recovery_session != null and not recovery_session.retired and recovery_session.context.has("terminal"):
		if not recovery_session.finish_rewards():
			_recovery_notice(recovery_session.last_error, _on_back_to_menu)
			return
	match_finished.emit("done", "back")

# ---------------------------------------------------------------------------
# Match history (Player Profile → Stats → Match History)
# ---------------------------------------------------------------------------

## Finalizes the replay recorder and hands the finished record to MatchHistoryMgr. Exactly once
## per match (_history_saved); never for a sandbox-touched match (the same exclusion rewards use),
## and inert when no recorder ran (viewer mode, tutorial lessons).
func _save_match_history(result: String) -> void:
	if _history_saved or _replay_recorder == null:
		return
	if _sandbox_engaged:
		_history_saved = true
		return
	# A match without a captured owner must never fall through record_match's legacy empty-owner API
	# and attach itself to a profile that appeared after setup.
	if _history_profile_id.is_empty():
		push_warning("CardBattleController: match history has no captured profile owner")
		return
	if _history_record.is_empty():
		_history_record = _replay_recorder.finalize(result, _build_history_header(result)).duplicate(true)
	# /root lookup, matching how every profile-cluster manager is reached (see ProfileStatsPanel).
	var history: Node = get_node_or_null("/root/MatchHistoryMgr")
	if history != null:
		var saved: Error = history.record_match(_history_record, _history_profile_id)
		if saved == OK:
			_history_saved = true
		else:
			push_warning("CardBattleController: match history was not saved (%s)" % error_string(saved))

## The header describing this match for the history list + replay playback. The full per-match
## stats snapshot rides along so the summary pane never has to load the replay blob.
func _build_history_header(result: String) -> Dictionary:
	var header: Dictionary = {
		"result": result,
		"mode": _history_mode(),
		"player_name": _history_player_name(),
		"opponent_name": _history_opponent_name(),
		"player_guild": int(_player_guild),
		"opponent_guild": int(_opponent_guild),
		"player_deck": deck_def_for(true).deck_name if deck_def_for(true) != null else "",
		"opponent_deck": deck_def_for(false).deck_name if deck_def_for(false) != null else "",
		"player_deck_pic": str(deck_def_for(true).get_profile_card_id(CardDatabase)) if deck_def_for(true) != null else "",
		"opponent_deck_pic": str(_history_opponent_card_id),
		"board_theme": _board_theme,
		"player_board_background": str(_player_board_background),
		"opponent_board_background": str(_opponent_board_background),
		"turns": match_manager.current_turn if match_manager != null else 0,
		"campaign_tier": campaign_tier if is_campaign_mode else -1,
		"campaign_season": campaign_season,
		"stats": match_manager.get_match_stats() if match_manager != null else {},
	}
	if match_manager != null and match_manager.board_state != null:
		header["player_hp"] = match_manager.board_state.player_hp
		header["opponent_hp"] = match_manager.board_state.opponent_hp
	if tournament_active and tournament_info_provider.is_valid():
		var info: Dictionary = tournament_info_provider.call(result)
		header["tournament_match"] = int(info.get("match_number", 0))
		header["tournament_entrants"] = int(info.get("entrants", 0))
	return header

func _history_mode() -> String:
	if _remote_paced:
		return "lan"
	if tournament_active:
		return "tournament"
	if is_campaign_mode:
		return "campaign"
	return "quickplay"

func _history_player_name() -> String:
	if not _player_display_name.is_empty():
		return _player_display_name
	var prof: Node = get_node_or_null("/root/ProfileMgr")
	if prof != null and prof.has_method("get_username"):
		var username: String = str(prof.get_username())
		if not username.is_empty():
			return username
	return "You"

func _history_opponent_name() -> String:
	if not _opponent_display_name.is_empty():
		return _opponent_display_name
	var deck: DeckDefinition = deck_def_for(false)
	if deck != null:
		var portrait_id: StringName = _history_opponent_card_id if _history_opponent_card_id != &"" else deck.get_profile_card_id(CardDatabase)
		var icon: CardDefinition = CardDatabase.get_card(portrait_id)
		if icon != null:
			return icon.card_name
	return str(Constants.GUILD_DISPLAY_NAMES.get(_opponent_guild, "Opponent"))

# ---------------------------------------------------------------------------
# Sandbox dev mode — command dispatch (the tools themselves live in BattleSandboxController)
# ---------------------------------------------------------------------------

## Dispatches a host-specific dev command from the combat log. The combat log has already run any
## shared DevCheats cheat (and /clear) itself and only emits commands it/DevCheats don't own, so the
## only one Icons & Minions handles here is /sandbox (the in-match debug tools). Anything else is a
## typo — echoed back as a warning so the developer sees the input was received.
func _on_dev_command(command: String) -> void:
	var base: String = command.strip_edges().to_lower()
	var first: String = base.split(" ", false)[0] if not base.is_empty() else ""
	match first:
		"sandbox":
			_sandbox.toggle_sandbox_mode()
			# Latch for match history (this path bypasses the sandbox_mode property setter).
			if _sandbox.sandbox_mode:
				_sandbox_engaged = true
		_:
			_combat_log.add_event("unknown command \"/%s\". Type /help for the list." % command, "warning", "dev")

## Touch uses the tapped half of the square, the same convention as mouse hover/commit.
func area_direction(target: TCGCardInstance) -> int:
	return -1 if target != null and get_global_mouse_position().x < _game_board.get_card_global_center(target).x else 1

func _special_direction_aux(target: TCGCardInstance) -> Variant:
	if selected_hand_index < 0 or selected_hand_index >= match_manager.board_state.player_hand.size(): return null
	var ability := match_manager.board_state.player_hand[selected_hand_index].definition.get_special_ability()
	return {"direction": area_direction(target)} if ability != null and ability.damage_pattern == 2 else null


var _pending_history_result := ""
func _flush_post_match_rewards() -> bool:
	if postmatch_batch != null and not postmatch_batch.flush(): return false
	if recovery_session != null and not recovery_session.flush_rewards(): return false
	if not _pending_history_result.is_empty():
		_save_match_history(_pending_history_result)
	return true
