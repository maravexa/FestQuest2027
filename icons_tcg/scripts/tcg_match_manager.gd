## TCGMatchManager — the turn loop orchestrator for Icons TCG matches.
## One-phase turn: DRAW → PLAY → END. Combat resolves INSIDE the PLAY phase; there is no separate
## COMBAT phase (Constants.TurnPhase.COMBAT is never entered — it is kept only for save/replay value
## stability). See "Turn structure" below.
## Does NOT handle loot/unlocks — that's the caller's job.
class_name TCGMatchManager
extends Node

const WorkMetrics = preload("res://shared/util/runtime_work_metrics.gd")
## Rendered Instant may yield between commits; headless callers keep synchronous scheduling.
var ai_frame_budget_us: int = 2000 if DisplayServer.get_name() != "headless" else 0
var _ai_budget_frame := -1
var _ai_budget_started := 0

## Set true to emit per-match diagnostic warnings (deck sizes at start_match, …) to the Output
## panel. Same convention as CardDatabase._DEBUG — these are not error conditions, so they stay
## off in committed code rather than spamming a push_warning on every single match start.
const _DEBUG: bool = false
const AuthoredActions = preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd")
const PlayValidation = preload("res://icons_tcg/scripts/match/tcg_play_validation.gd")



# ---------------------------------------------------------------------------
# Signals
# ---------------------------------------------------------------------------

signal phase_changed(phase: Constants.TurnPhase)
signal match_started
signal match_ended(result: String)
## Additive telemetry seam carrying the terminal mechanism without changing the legacy result API.
signal match_ended_detailed(result: String, cause: String)
signal turn_started(turn_num: int, is_player: bool)
## Emitted once at match start after the opening coin flip decides who takes turn 1.
signal coin_flip_resolved(player_goes_first: bool)

signal creature_spawned(card: TCGCardInstance, row: Constants.BoardRow, slot: int)
signal creature_state_changed(card: TCGCardInstance, new_state: Constants.CreatureState)
## An engine-driven stance flip (as opposed to the player's own right-click toggle, which mutates
## stance silently). Currently fired when the AI surfaces a UNTARGETABLE creature to attack and when it
## dives back under, so the board repaints the BURROWED overlay and viewers get a fresh snapshot.
signal creature_stance_changed(card: TCGCardInstance, new_stance: Constants.Stance)
signal creature_killed(card: TCGCardInstance)
signal creature_stunned(card: TCGCardInstance)
signal creature_frozen(card: TCGCardInstance)

signal player_play_phase_started(spawn_points: int)
signal player_combat_action_needed(creature: TCGCardInstance, valid_targets: Array[TCGCardInstance])
signal player_direct_attacks_pending(attackers: Array[TCGCardInstance])
signal player_all_attacks_resolved

signal attack_resolved(attacker: TCGCardInstance, target: TCGCardInstance, result: Dictionary)
signal splash_resolved(attacker: TCGCardInstance, primary_target: TCGCardInstance, splash_target: TCGCardInstance, result: Dictionary)
signal splash_heal_resolved(attacker: TCGCardInstance, primary_target: TCGCardInstance, splash_target: TCGCardInstance, healed: int)
signal parry_resolved(defender: TCGCardInstance, attacker: TCGCardInstance, damage: int, element: Constants.ElementType)
signal momentum_chain(attacker: TCGCardInstance, killed_target: TCGCardInstance, killed_pos: Dictionary, chain_results: Array[Dictionary])
signal element_stack_applied(target: TCGCardInstance, element: Constants.ElementType, new_count: int)

signal shield_reset(card: TCGCardInstance, shield_value: int)
signal gear_equipped(creature: TCGCardInstance, gear: TCGCardInstance)
## An equipped potion ran out its Constants.POTION_DURATION_TURNS and was discarded.
signal consumable_expired(creature: TCGCardInstance, consumable: TCGCardInstance)
## A potion's per-turn heal landed. `damaged` is non-zero instead of `healed` when the Living-type
## matrix turned the heal into damage (an undead holder); both are 0 for a Mech, which is not emitted.
signal consumable_healed(creature: TCGCardInstance, healed: int, damaged: int)
signal special_played(card: TCGCardInstance, result: Dictionary)
signal conjure_resolved(attacker: TCGCardInstance, result: Dictionary)
signal recycle_resolved(attacker: TCGCardInstance, result: Dictionary)
signal restless_bones_resolved(creature: TCGCardInstance, cost: int)

signal direct_damage_dealt(attacker: TCGCardInstance, target_is_player: bool, damage: int, element: Constants.ElementType)

signal burn_tick(creature: TCGCardInstance, stacks: int, result: Dictionary)
signal poison_tick(creature: TCGCardInstance, stacks: int, result: Dictionary)
signal storm_tick(creature: TCGCardInstance, stacks: int, result: Dictionary)
signal forward_order_started(source: TCGCardInstance, kind: StringName, participants: int)
signal environment_pulse(side: bool, effect: Dictionary, results: Dictionary)
signal sanguine_drain(creature: TCGCardInstance, stacks: int)
signal deckout_damage(is_player: bool, damage: int)
## SP_DRAIN — `is_player`'s spawn-point refresh was taxed by `amount` by the enemy's live carriers,
## leaving `remaining` points for the turn. Emitted from the DRAW phase, once, only when it bites.
signal despawn_applied(is_player: bool, amount: int, remaining: int)

## Previously-silent permanent stat mutations and gear theft, surfaced so the structured combat
## event recorder (and any mod debugger) can observe WHY a creature's numbers changed.
signal bloodlust_triggered(creature: TCGCardInstance)
## SOUL_TRAP paid the defeated creature's spawn cost into the killer's immediately spendable SP pool.
signal soul_trap_triggered(creature: TCGCardInstance, spawn_points: int)
signal overshield_on_kill_triggered(creature: TCGCardInstance, amount: int)
signal bonehunter_triggered(creature: TCGCardInstance)
## HEAL_ON_KILL restored `healed` HP to `creature` after it killed something.
signal soul_reaper_triggered(creature: TCGCardInstance, healed: int)
signal gear_looted(attacker: TCGCardInstance, victim: TCGCardInstance, gear: TCGCardInstance)
## DISABLE_GEAR destroyed a piece of gear instead of taking it — the wreck half of gear_looted. `attacker`
## is null when the destruction came from a SPECIAL rather than a kill.
signal gear_disabled(attacker: TCGCardInstance, victim: TCGCardInstance, gear: TCGCardInstance)
## PICKPOCKET lifted a piece of gear off `victim` into `thief`'s hand. The third member of the
## gear-transfer family beside gear_looted and gear_disabled, and emitted for the same reason: the
## TCGMatchStats steal counters pool PICKPOCKET together with the Steal SPECIALS, so without this
## signal no telemetry can tell the keyword's contribution from a scroll's.
signal gear_pickpocketed(thief: TCGCardInstance, victim: TCGCardInstance, gear: TCGCardInstance)
## OVERSHIELD_ON_GEAR_BREAK banked +1 overshield on `creature` because a piece of gear was destroyed.
signal scraphunter_triggered(creature: TCGCardInstance)
signal feral_vengeance_triggered(creature: TCGCardInstance)
signal stun_keyword_triggered(attacker: TCGCardInstance, target: TCGCardInstance)

## The second batch of previously-silent happenings, surfaced for the combat log's coverage audit
## (0.5.6): the DRAW-phase hand refill, every upkeep-keyword payout, OVERHEAL_PER_UNSPENT_TURN's banking, status
## wear-off, and the LAN turn-clock timeout. All additive — nothing that was emitted before moved.
##
## DRAW-phase hand refill: `count` cards came off `is_player`'s deck (emitted only when count > 0),
## leaving `deck_remaining`. Opening hands and mulligan redraws are deliberately not surfaced.
signal cards_drawn(is_player: bool, count: int, deck_remaining: int)
## A per-turn upkeep keyword paid out during the DRAW phase (MAX_HEAL / REGENERATE / REGENERATE /
## REGENERATE_ADJACENT / OVERHEAL_PER_TURN / MENDING): `healed` HP restored, `damaged` true damage (an undead under a
## heal aura), `overheal` banked above the cap. At most one of healed/damaged is non-zero per event.
signal upkeep_resolved(creature: TCGCardInstance, keyword: StringName, healed: int, damaged: int, overheal: int)
## OVERHEAL_PER_UNSPENT_TURN banked `amount` overheal from the creature's unspent combat sub-turns (END phase).
signal take_root_banked(creature: TCGCardInstance, amount: int)
## END-phase recovery: the creature's stun and/or freeze wore off. Each flag is true only when that
## status was actually present and cleared this pass, so listeners never see a no-op emission.
signal creature_status_cleared(creature: TCGCardInstance, stun_cleared: bool, freeze_cleared: bool)
## LAN turn clock: `is_player`'s turn ran out of time and is being force-ended.
signal turn_time_expired(is_player: bool)

# ---------------------------------------------------------------------------
# Match state
# ---------------------------------------------------------------------------

enum MatchState {
	SETUP,
	MULLIGAN,
	IN_PROGRESS,
	VICTORY,
	DEFEAT,
}

var match_state: MatchState = MatchState.SETUP
var current_turn: int = 0
var is_player_turn: bool = true
## Result of the opening coin flip. Decides which turn parity belongs to the player,
## so either side can take the very first turn. Set in setup_match().
var player_goes_first: bool = true
## Terminal mechanism from the latest match. Set before either match-ended signal fires.
var last_end_cause: String = ""
var current_phase: Constants.TurnPhase = Constants.TurnPhase.DRAW

## Invalidates deferred/planned work across rematches and authoritative mutations. Planning is
## currently atomic on the main thread; the tokens are still checked at the commit boundary so a
## future yielding implementation cannot accidentally accept a plan for an older match state.
signal direct_volley_hit_started(card: TCGCardInstance)
signal direct_volley_hit_completed(card: TCGCardInstance)
signal recovery_command_started(command: Dictionary)
signal recovery_command_completed(command: Dictionary)
signal recovery_command_rejected(command: Dictionary)
var _recovery_pending_command: Dictionary = {}
var _recovery_command_depth := 0
var _direct_volley_active := false
var _match_generation: int = 0
var _state_revision: int = 0

## Board state tracking all card positions, decks, HP.
var board_state: TCGBoardState = null

## Immutable-for-the-match rules snapshot. Effects should modify a turn through the additive APIs
## (for example grant_additional_draws), never mutate this base resource during play.
var rules: TCGMatchRules = null

## Extra draws queued by Specials/card abilities for the named side's next DRAW phase. This is the
## landing place for a future draw keyword and stays separate from the base draw rule.
var additional_draws_pending: Dictionary = {true: 0, false: 0}

## AI controller for the opponent.
var ai_controller: AIController = AIController.new()

## Optional second AI that plays the PLAYER seat, turning the match into AI vs AI. Null in every
## shipped path — the player seat is driven by the UI through the request_* API — and set only by
## the headless balance simulator (tools/tcg_sim/). While it is null the play/combat phases take
## exactly the branches they always have.
var player_ai: AIController = null

## Season filter for this match — informational only. Season filtering happens
## at the READ boundary (the caller composes both decks from
## CardCollectionMgr.get_available_cards(seasons) before setup_match); the
## match engine itself is season-agnostic and never filters by this value.
var season_filter: Array = []

## Spendable pool for the active side. Each side's remainder is persisted in spawn_point_banks at
## END and restored with new income at its next DRAW.
var active_spawn_points: int = 0
## Unspent spawn points persist indefinitely, separately for each side (`true` = player).
var spawn_point_banks: Dictionary = {true: 0, false: 0}
## Actual SP received over the match, excluding points merely carried from an earlier turn. Used by
## balance telemetry to keep banked SP from being counted again at every refresh.
var spawn_points_received_total: Dictionary = {true: 0, false: 0}
## Specials cast by the active side this turn. A TALLY, not a limit — spawn points are the only
## brake on Specials now. Kept because the AI scorer and the stats screen both read it.
var active_specials_played: int = 0
## Paid draws bought by the active side this turn. The configured paid_draw_sp_cost is the first
## price; each successful purchase raises the next price by one. Reset at every DRAW phase.
var paid_draws_this_turn: int = 0
## One-shot spawn-point debts owed by each side at its NEXT draw, keyed by side (`true` = player).
##
## The ONE-SHOT twin of the SP_DRAIN keyword. SP_DRAIN is a standing aura — it taxes the refresh for
## as long as a live carrier holds the keyword in its active stance (_despawn_penalty_against). A
## SPECIAL cannot work that way: it resolves and is gone, so it has to leave the debt behind. Blight
## Spores books one here against the side it was cast at; the next draw phase for that side spends
## it and clears it, so the tax lands exactly once on the turn after the cast.
var pending_sp_penalty: Dictionary = {true: 0, false: 0}:
	set(value):
		pending_sp_penalty = value
		if board_state != null:
			board_state.pending_sp_penalty = value

## Spawn-point bonuses still active after their immediate cast-time payout. Each entry is
## {source, amount, turns_remaining}; keeping attribution here lets the player popup explain the
## modifier and naturally supports overlapping/stacked casts.
var sp_bonus_effects: Dictionary = {true: [], false: []}

## Delay in seconds between AI actions for visual feedback. Set to 0 for instant.
##
## Driven by the Settings popup's Animation Speed row (CardBattleController.animation_delay), and
## left at 0 by the headless simulator and by network-paced matches. It is the ONLY pacing knob in
## the engine: every await that exists purely so a move can be watched reads this, so a 0 here really
## does resolve a whole AI turn within one frame.
var ai_action_delay: float = 0.0

## TUTORIAL: play the OPPONENT's deck in its authored order instead of shuffling it, and keep its
## opening hand as dealt (no AI mulligan — a mulligan re-shuffles returns into the deck). The deck
## list is loaded REVERSED because draw_cards() pops from the back of the array, so the first card
## in the DeckDefinition is the first card drawn — a tutorial deck reads top-to-bottom as its waves.
## The player's own deck still shuffles normally. Default false: every shipped non-tutorial path is
## byte-for-byte unchanged.
var scripted_opponent_deck: bool = false

## TUTORIAL: cap on how many creatures the opponent AI may SPAWN per turn (-1 = uncapped, the
## default). Applied to the `false` (opponent) seat only, in _run_ai_play_phase — plan entries past
## the cap are skipped, leaving the spawn points unspent. Basic Gameplay sets 2 so a first match
## stays readable.
var ai_max_spawns_per_turn: int = -1

## TUTORIAL: optional external hold awaited between visible AI actions. While the Callable is valid
## and returns true, the AI's play and combat loops park at _await_action_gate() until
## action_gate_released fires — which is how a full-screen tutorial popup freezes the AI mid-turn
## without pausing the scene tree (SceneTreeTimers ignore pause). The current action always resolves
## fully first; the gate only holds the NEXT one. Invalid Callable (the default) = no gate, so every
## existing path — single-player, LAN, and the headless simulator — is unchanged.
var action_gate: Callable = Callable()
signal action_gate_released

## Independent local pause owners compose with tutorial gates; LAN authority never pauses.
var _local_pause_owners: Dictionary = {}

func set_local_pause(owner: Node, held: bool) -> void:
	if owner == null:
		return
	var key := owner.get_instance_id()
	if held and not remote_opponent and not remote_player_one:
		_local_pause_owners[key] = weakref(owner)
		var release := _release_local_pause.bind(key)
		if not owner.tree_exiting.is_connected(release):
			owner.tree_exiting.connect(release, CONNECT_ONE_SHOT)
	else:
		_release_local_pause(key)

func _release_local_pause(key: int) -> void:
	_local_pause_owners.erase(key)
	action_gate_released.emit()

func is_local_paused() -> bool:
	if remote_opponent or remote_player_one:
		return false
	for key: int in _local_pause_owners.keys():
		var owner: Node = _local_pause_owners[key].get_ref()
		if owner == null or owner.is_queued_for_deletion():
			_local_pause_owners.erase(key)
	return not _local_pause_owners.is_empty()


## LAN multiplayer: when true, the opponent (the `false` side) is a remote human, not the AI.
## Its PLAY and COMBAT phases pause for relayed, validated actions (apply_remote_*) instead of
## running the synchronous AIController. Default false, so single-player / AI matches are
## completely unaffected. Set via setup_match(..., p_remote_opponent).
var remote_opponent: bool = false
## LAN TOURNAMENT: when true, player 1 (the `true` side) is ALSO a remote human, not the local
## host. Used only by the tournament leader's refereed match, where the host plays NEITHER seat —
## both sides pause for relayed input. Combined with remote_opponent (also true in that mode) it
## makes the engine drive both seats from apply_remote_* instead of one local + one remote. Default
## false, so 1v1 (one local + one remote) and single-player (one local + AI) are unaffected.
var remote_player_one: bool = false
## True while the engine is paused at the start of a remote side's PLAY phase, awaiting relayed
## actions. Gates apply_remote_spawn/equip/special/end_play for whichever side is active.
var awaiting_remote_play: bool = false
## True while the engine is paused during a remote side's COMBAT phase, awaiting relayed attacks.
## Gates apply_remote_attack/direct_attack/skip_combat for whichever side is active.
var awaiting_remote_combat: bool = false

## LAN multiplayer turn clock: the maximum seconds a single turn's decision phases (PLAY + COMBAT)
## may take before the engine force-ends the turn. 0 disables it entirely, so single-player /
## campaign / sandbox turns are untimed. Set by the host's battle view for MP matches only.
var turn_time_limit: float = 0.0
## Seconds left on the current turn's clock (only meaningful while turn_time_limit > 0).
var _turn_time_left: float = 0.0
## True while the clock is actively counting down (reset each turn, cleared once it forces an end).
var _turn_timing_active: bool = false
## Headless AI-vs-AI tools can bound the synchronous call stack by returning to their driver after
## this many turns. Zero keeps production's ordinary uninterrupted transition behavior.
var ai_turn_chunk_size: int = 0

## Match statistics for post-game display (typed; see TCGMatchStats).
var stats: TCGMatchStats = TCGMatchStats.new()

## Structured, UI-free combat-event stream (see CombatEventRecorder). Built in setup_match and
## fed off this manager's own signals; consumed by mod debugging / headless replay. The UI combat
## log is unaffected. Read via get_combat_events() or event_recorder.combat_event.
var event_recorder: CombatEventRecorder = null

## Whether setup_match builds the event recorder at all. Recording is never free — every event
## stamps two TCGNotation squares, each a linear board scan — and a balance sweep discards the
## stream for all but the handful of games --events-sample selects. Headless callers that will
## not read get_combat_events() clear this; every shipped path leaves it on.
var record_combat_events: bool = true

## Dictionary snapshot of the match statistics, with the legacy key spelling.
## External consumers (post-game screen, StatsMgr fold, tournament flow, LAN
## conclude payload) read through here — never reach into `stats` directly.
func get_match_stats() -> Dictionary:
	return stats.to_dict()

# ---------------------------------------------------------------------------
# Waiting for player input
# ---------------------------------------------------------------------------

var _waiting_for_player_combat: bool = false
var _current_combat_creature: TCGCardInstance = null

# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

## Initializes a match with the given configuration.
func setup_match(
	player_deck: DeckDefinition,
	opponent_deck: DeckDefinition,
	opponent_ai: AIPersonality,
	p_season_filter: Array,
	p_remote_opponent: bool = false,
	p_seed: int = 0,
	p_remote_player_one: bool = false,
	p_rules: TCGMatchRules = null
) -> void:
	_match_generation += 1
	_recovery_pending_command.clear()
	_recovery_command_depth = 0
	_direct_volley_active = false
	_local_pause_owners.clear()
	action_gate_released.emit.call_deferred()
	_state_revision = 0
	match_state = MatchState.SETUP
	season_filter = p_season_filter
	remote_opponent = p_remote_opponent
	remote_player_one = p_remote_player_one
	awaiting_remote_play = false
	awaiting_remote_combat = false
	# Host simulation owns a stream independent of UI, rewards, and other matches.
	# A nonzero seed reproduces this engine version; pre-isolation seed baselines differ.
	board_state = TCGBoardState.new()
	if p_seed != 0:
		board_state.match_rng.seed = p_seed
	current_turn = 0
	last_end_cause = ""
	# Coin flip: randomly decide whether the player or the opponent takes the first turn.
	player_goes_first = (board_state.match_rng.randi() % 2 == 0)
	is_player_turn = player_goes_first
	active_spawn_points = 0
	paid_draws_this_turn = 0
	spawn_point_banks = {true: 0, false: 0}
	spawn_points_received_total = {true: 0, false: 0}
	active_specials_played = 0
	# Manager-scoped, so it must be cleared per match or a debt outlives the game that booked it
	# (the simulator reuses nothing, but a rematch through the same manager would inherit it).
	pending_sp_penalty = {true: 0, false: 0}
	sp_bonus_effects = {true: [], false: []}
	_last_death_positions = {}
	stats = TCGMatchStats.new()
	rules = (p_rules.validated_copy() if p_rules != null else TCGMatchRules.standard())
	additional_draws_pending = {true: 0, false: 0}

	board_state.max_hand_size = rules.max_hand_size
	board_state.deckout_damage = rules.deckout_damage
	board_state.spawn_points_per_turn = rules.spawn_points_per_turn
	board_state.icons_targetable_while_spawning = rules.icons_targetable_while_spawning
	board_state.minions_targetable_while_spawning = rules.minions_targetable_while_spawning
	board_state.attack_shield_regen_rate = rules.attack_shield_regen_rate
	board_state.defense_shield_regen_rate = rules.defense_shield_regen_rate
	board_state.player_max_hp = rules.starting_player_hp
	board_state.player_hp = rules.starting_player_hp
	board_state.opponent_max_hp = rules.starting_player_hp
	board_state.opponent_hp = rules.starting_player_hp
	board_state.player_shield = rules.starting_player_shield
	board_state.opponent_shield = rules.starting_player_shield

	# Create card instances and place into decks.
	var player_cards: Array[TCGCardInstance] = _create_card_instances(player_deck, true)
	var opponent_cards: Array[TCGCardInstance] = _create_card_instances(opponent_deck, false)

	board_state.shuffle_cards(player_cards)
	if scripted_opponent_deck:
		# Tutorial waves: keep the authored order. Reversed because draw_cards() pops from the
		# BACK of the deck array — after this, DeckDefinition.card_ids[0] is the first card drawn.
		opponent_cards.reverse()
	else:
		board_state.shuffle_cards(opponent_cards)

	for card: TCGCardInstance in player_cards:
		board_state.player_deck.append(card)
	for card: TCGCardInstance in opponent_cards:
		board_state.opponent_deck.append(card)

	# The seat gets the match seed so its own RNG is a derived, reproducible stream rather than a
	# draw from the engine global, preserving engine ordering when heuristics change.
	ai_controller.setup(opponent_ai, board_state, false, board_state.match_rng.seed)

	# Structured combat-event stream (UI-free; for mod debugging / headless replay). Additive —
	# it only observes the signals already emitted below, never altering the match.
	event_recorder = null
	if record_combat_events:
		event_recorder = CombatEventRecorder.new()
		event_recorder.setup(self)

## Returns the structured combat-event stream as Variant-safe dicts (empty before setup_match).
## See CombatEvent / CombatEventRecorder.
func get_combat_events() -> Array:
	return event_recorder.to_dicts() if event_recorder != null else []


## Queues effect-granted draws for a side's next DRAW phase. This intentionally does not identify a
## keyword: Specials and card abilities can share the mechanic while their resolvers own attribution.
func grant_additional_draws(is_player: bool, amount: int) -> void:
	if amount <= 0:
		return
	additional_draws_pending[is_player] = int(additional_draws_pending.get(is_player, 0)) + amount

## Creates TCGCardInstance arrays from a DeckDefinition.
func _create_card_instances(deck: DeckDefinition, is_player: bool) -> Array[TCGCardInstance]:
	var instances: Array[TCGCardInstance] = []
	for card_id: StringName in deck.card_ids:
		var card_def: CardDefinition = CardDatabase.get_card(card_id)
		if card_def == null:
			push_warning("TCGMatchManager: card id '%s' not found in CardDatabase" % card_id)
			continue
		var card: TCGCardInstance = TCGCardInstance.create_from_definition(card_def, is_player)
		board_state.bind_card(card)
		instances.append(card)
	return instances

# ---------------------------------------------------------------------------
# Match flow
# ---------------------------------------------------------------------------

## Starts the match: deals opening hands, runs mulligan, then begins turns.
func start_match() -> void:
	if match_state != MatchState.SETUP:
		push_warning("TCGMatchManager: start_match called in state %d" % match_state)
		return

	# Deal opening hands — no deckout penalty if deck is smaller than hand size.
	if _DEBUG:
		push_warning("TCGMatchManager: player deck size = %d, opponent deck size = %d" % [
			board_state.player_deck.size(), board_state.opponent_deck.size()])
	board_state.draw_cards(true, rules.opening_hand_size, false)
	board_state.draw_cards(false, rules.opening_hand_size, false)

	# Mulligan phase.
	match_state = MatchState.MULLIGAN
	_run_mulligan()

	# Begin the match.
	match_state = MatchState.IN_PROGRESS
	match_started.emit()
	coin_flip_resolved.emit(player_goes_first)
	_begin_turn()

## Runs the mulligan phase. AI auto-mulligans; player auto-keeps for now.
func _run_mulligan() -> void:
	# Remote opponent (LAN): the `false` side is a human, not the AI — keep their opening hand as
	# dealt rather than running the AI mulligan heuristic on someone else's cards. (Player 1 also
	# auto-keeps, so both sides keep their opening hands in multiplayer.)
	if remote_opponent:
		return
	# A scripted (tutorial) opponent keeps its opening hand as dealt: a mulligan would shuffle the
	# returned cards back into the deck, destroying the authored wave order.
	if not scripted_opponent_deck:
		var ai_hand: Array[TCGCardInstance] = board_state.opponent_hand.duplicate()
		var ai_kept: Array[int] = ai_controller.decide_mulligan(ai_hand)
		_apply_mulligan(false, ai_hand, ai_kept)
	# AI-vs-AI (tools/tcg_sim): the player seat has its own controller and must mulligan too. The
	# mulligan is a real hand filter now, so running it on one seat only would bake a seat bias into
	# every sweep — the exact asymmetry the simulator's mirror-balance check exists to catch.
	if player_ai != null:
		var p_hand: Array[TCGCardInstance] = board_state.player_hand.duplicate()
		var p_kept: Array[int] = player_ai.decide_mulligan(p_hand)
		_apply_mulligan(true, p_hand, p_kept)

## Applies mulligan: returns non-kept cards to deck and redraws.
func _apply_mulligan(is_player: bool, hand: Array[TCGCardInstance], kept_indices: Array[int]) -> void:
	var to_return: Array[TCGCardInstance] = []
	for i: int in range(hand.size()):
		if i not in kept_indices:
			to_return.append(hand[i])

	var target_hand: Array[TCGCardInstance] = board_state.get_hand(is_player)
	var deck: Array[TCGCardInstance] = board_state.get_deck(is_player)

	for card: TCGCardInstance in to_return:
		var idx: int = target_hand.find(card)
		if idx >= 0:
			target_hand.remove_at(idx)
		deck.append(card)

	board_state.shuffle_cards(deck)
	board_state.draw_cards(is_player, to_return.size())

# ---------------------------------------------------------------------------
# Turn structure: DRAW → PLAY → END
# Combat resolves INSIDE the play phase — there is no separate COMBAT phase (see
# _execute_play_phase). Constants.TurnPhase.COMBAT survives for save/replay compat only.
# ---------------------------------------------------------------------------

func _begin_turn() -> void:
	if match_state != MatchState.IN_PROGRESS:
		return

	_state_revision += 1
	current_turn += 1
	stats.total_turns = current_turn
	# Per-turn safety net. BROADCAST and BROADCAST scale with turns_on_board, so their aura output
	# changes at a turn boundary with no board mutation to hang a refresh off.
	if board_state != null:
		board_state.mark_auras_dirty()

	# The coin flip (player_goes_first) decides which parity is the player's turn so that
	# whoever won the toss takes turn 1. Odd turns go to the toss winner.
	if player_goes_first:
		is_player_turn = (current_turn % 2 == 1)
	else:
		is_player_turn = (current_turn % 2 == 0)
	active_spawn_points = int(spawn_point_banks.get(is_player_turn, 0))
	active_specials_played = 0
	# (Re)arm the multiplayer turn clock for the side about to play.
	_turn_time_left = turn_time_limit
	_turn_timing_active = turn_time_limit > 0.0
	# Board timeline sample for the post-game review's time-series charts. Taken here — before the
	# draw phase resolves — so the entry reads as "what stood at the start of turn N"; _end_match
	# takes the closing sample.
	stats.record_board_sample(current_turn, board_state)
	turn_started.emit(current_turn, is_player_turn)

	_execute_draw_phase()

# ---------------------------------------------------------------------------
# Turn clock (LAN multiplayer only — turn_time_limit > 0)
# ---------------------------------------------------------------------------

## Seconds left on the current turn (always 0 when the clock is disabled). Read by the battle view
## to render the countdown, and streamed to viewers in each board snapshot.
func get_turn_time_left() -> float:
	return _turn_time_left if turn_time_limit > 0.0 else -1.0

func _process(delta: float) -> void:
	if is_local_paused() or _direct_volley_active:
		return
	if turn_time_limit <= 0.0 or not _turn_timing_active:
		return
	if match_state != MatchState.IN_PROGRESS:
		return
	# Only the interactive phase burns the clock — DRAW and END are automatic and resolve in the
	# same frame, so they shouldn't eat a player's thinking time. (PLAY is the whole interactive
	# turn now — combat runs inside it.)
	if current_phase != Constants.TurnPhase.PLAY:
		return
	_turn_time_left -= delta
	if _turn_time_left <= 0.0:
		_turn_time_left = 0.0
		_turn_timing_active = false
		force_end_turn()

## Force-ends the current turn when its clock runs out, reusing the already-guarded phase
## transitions so the same path runs whether it's the local player's turn or the remote opponent's.
## A timeout mid-PLAY skips straight through combat to the end phase.
func _recovery_impl_force_end_turn() -> void:
	if match_state != MatchState.IN_PROGRESS:
		return
	# A locally-driven player-1 turn (single-player / 1v1 host) ends through the UI request_* path;
	# every remote-driven side (the `false` opponent, or either seat in a tournament refereed match)
	# ends through the apply_remote_* path. _remote_turn_active() distinguishes them.
	# One phase, so one timeout branch: take the free swing at an undefended opponent first (that
	# used to be the COMBAT-timeout behaviour and is still what a timing-out side is owed), then
	# end the turn outright — which now forfeits the remaining plays AND attacks together.
	if current_phase != Constants.TurnPhase.PLAY:
		return
	# Surfaced BEFORE the free swings below, so the log explains the burst of automatic face
	# attacks that a timeout can produce rather than printing them unprovoked.
	turn_time_expired.emit(is_player_turn)
	if is_player_turn and not remote_player_one:
		if _auto_attack_undefended_player(true):
			return
		request_end_play_phase()
	else:
		if _auto_attack_undefended_player(is_player_turn):
			return
		apply_remote_end_play()

## On a combat-phase timeout, creatures that still have attacks left auto-attack the OPPOSING
## player's face — but ONLY when the opposing side has no targetable face blocker. Protected bodies
## do not screen their player. HEAL-element creatures never auto-attack the face (mirrors the
## End-Phase forfeit rule). Returns true if the match concluded during resolution (so the caller
## skips the trailing skip / end-phase transition).
func _auto_attack_undefended_player(attacking_is_player: bool) -> bool:
	if board_state.has_face_blocker(not attacking_is_player):
		return false  # Defenders present — skip the attacks, don't auto-target anything.
	var target_is_player: bool = not attacking_is_player
	for creature: TCGCardInstance in board_state.get_all_creatures(attacking_is_player):
		if creature == null or not creature.is_alive():
			continue
		if creature.get_active_element() == Constants.ElementType.HEAL:
			continue
		creature.commit_combat_turns()
		while creature.is_alive() and creature.can_attack():
			_resolve_direct_player_damage(creature, target_is_player)
			creature.combat_turns_remaining -= 1
	# Every swing was committed together when the turn ended. Decide the match only
	# after the volley so all attacks land and the final HP can show overkill.
	return _check_hp_death()

# ---------------------------------------------------------------------------
# DRAW phase — automatic, no player decisions
# ---------------------------------------------------------------------------

func _execute_draw_phase() -> void:
	# Focused probes historically construct a manager + board directly instead of calling
	# setup_match(). Keep that supported while production paths always receive a validated snapshot.
	if rules == null:
		rules = TCGMatchRules.standard()
		board_state.max_hand_size = rules.max_hand_size
		board_state.deckout_damage = rules.deckout_damage
		board_state.spawn_points_per_turn = rules.spawn_points_per_turn
		board_state.icons_targetable_while_spawning = rules.icons_targetable_while_spawning
		board_state.minions_targetable_while_spawning = rules.minions_targetable_while_spawning
		board_state.attack_shield_regen_rate = rules.attack_shield_regen_rate
		board_state.defense_shield_regen_rate = rules.defense_shield_regen_rate
	current_phase = Constants.TurnPhase.DRAW
	paid_draws_this_turn = 0
	phase_changed.emit(current_phase)
	# Price auras are earned from the stance held at the exact turn boundary and remain fixed until
	# this side's next turn. Julia entering DEFENSE later in PLAY therefore cannot discount that turn.
	board_state.recruit_savings_remaining[is_player_turn] = 2
	board_state.turn_spawn_cost_reductions[is_player_turn] = \
		_turn_start_cost_reductions(is_player_turn)

	# 1. Advance creature states and track turns on board
	for card: TCGCardInstance in board_state.get_all_creatures(is_player_turn):
		card.turns_on_board += 1
		var prev_state: Constants.CreatureState = card.creature_state
		var new_state: Constants.CreatureState = card.advance_state()
		if new_state != prev_state:
			creature_state_changed.emit(card, new_state)

	# 1b. DOUBLE_ABILITY — roll this round's doubling. MUST run before shield regeneration: a
	# successful weave doubles the defense ability's shield_modifier before the recharge cap is read.
	for card: TCGCardInstance in board_state.get_all_creatures(is_player_turn):
		card.roll_spellweave()

	# 2. Regenerate HP/SHD at the stance-aware match rates, and arm this turn's FIRE
	# heal-suppression budget. Standard SHD regeneration restores the effective SHD stat in ATTACK and twice
	# the effective SHD stat in DEFENSE. Storm taxes that amount; Shred still limits the maximum.
	# Armed BEFORE step 4's healing keywords, which is what they are mostly there to tax.
	for card: TCGCardInstance in board_state.get_all_creatures(is_player_turn):
		card.regenerate_shields(
			rules.shield_regen_amount(card.get_effective_shield(), card.stance))
		card.project_shield_upkeep(
			rules.shield_regen_amount(card.get_effective_shield(), card.stance))
		var hp_gained: int = card.heal_up_to_max(
			rules.hp_regen_amount(card.max_hp, card.stance))
		if hp_gained > 0:
			stats.record_healing(card, hp_gained)
			upkeep_resolved.emit(card, &"MATCH_HP_REGEN", hp_gained, 0, 0)
		card.reset_heal_suppression()
		# Keep the legacy signal cadence: observers use one event per creature/turn as the repaint
		# boundary even when a full pool gains zero.
		shield_reset.emit(card, card.current_shield)

	# 3. Reset per-turn flags
	for card: TCGCardInstance in board_state.get_all_creatures(is_player_turn):
		card.reset_turn_flags()

	# 4. Process per-turn healing keywords, and surface each payout — upkeep used to be the one
	# per-turn HP source the combat log could not explain.
	var upkeep_events: Array = []
	var upkeep_killed: bool = TCGUpkeepResolver.run_healing_keywords(
		board_state, is_player_turn, stats, upkeep_events)
	for ev: Dictionary in upkeep_events:
		upkeep_resolved.emit(ev["creature"], ev["keyword"], int(ev["healed"]), int(ev["damaged"]), int(ev["overheal"]))

	# 4a. Feast of Champions pulses once at cast time and once at each affected creature's next two
	# owner upkeeps. Routing the delayed pulses through the existing upkeep signal gives them the
	# same log/floating feedback as REGENERATE and preserves the HEAL-vs-Undead interaction.
	for feast_target: TCGCardInstance in board_state.get_all_creatures(is_player_turn):
		if feast_target.feast_heal_turns <= 0 or not feast_target.is_alive():
			continue
		var feast_pulse: Dictionary = feast_target.tick_feast_heal()
		var feast_healed: int = int(feast_pulse["healed"])
		var feast_damaged: int = int(feast_pulse["damaged"])
		if feast_healed > 0:
			_record_healing(feast_target, feast_healed)
		if feast_damaged > 0 and not feast_target.is_alive():
			upkeep_killed = true
		upkeep_resolved.emit(feast_target, &"FEAST_OF_CHAMPIONS", feast_healed,
			feast_damaged, 0)

	# 4b. Recurring Special damage (Noxmist) pulses at the affected creature's owner upkeep. The
	# application made its dodge roll when cast; stored pulses retain element/type resistance and
	# poison's shield-bypassing damage identity without rolling dodge again.
	for dot_target: TCGCardInstance in board_state.get_all_creatures(is_player_turn):
		if dot_target.damage_over_time_effects.is_empty() or not dot_target.is_alive():
			continue
		for pulse: Dictionary in dot_target.tick_damage_over_time(board_state.side_is_protected(not is_player_turn)):
			var dot_healed: int = int(pulse.get("healed", 0))
			var dot_damaged: int = int(pulse.get("damaged", 0))
			if dot_healed > 0:
				_record_healing(dot_target, dot_healed)
			if dot_damaged > 0:
				stats.record_damage_dealt(not dot_target.controller_is_player,
					int(pulse.get("element", Constants.ElementType.POISON)), dot_damaged)
			if not dot_target.is_alive():
				upkeep_killed = true
			upkeep_resolved.emit(dot_target, &"NOXMIST", dot_healed, dot_damaged, 0)

	# 4c. Sweep anything the upkeep just killed. Healing DAMAGES undead through the shared
	# Living-type matrix, so a friendly MENDING or REGENERATE_ADJACENT aura can drop an undead ally to 0 right
	# here — and DRAW is the one phase with no death sweep of its own. Without this the corpse sits
	# in its slot until the first swing of PLAY: it holds a spawn slot, answers can_be_targeted_by()
	# so the AI's lowest-HP rule wastes a swing on it, gets prepared for combat and can itself
	# attack, and its OVERSHIELD_ON_DEATH / FERAL_VENGEANCE payouts land a phase late. Runs after the events
	# above so the log reads payout-then-death. Gated on the resolver's report rather than sweeping
	# unconditionally: it is the common case that nothing died.
	if upkeep_killed:
		_cleanup_dead_creatures()

	# 5. Apply the base draw rule plus any effect-granted draws queued for this side. The standard
	# rules draw one; REFILL_TO_HAND_LIMIT remains available as a custom/legacy sandbox rule.
	if current_turn > 1:  # Skip refill on very first turn (opening hand is already full)
		var hand_size: int = board_state.get_hand(is_player_turn).size()
		var bonus_draws: int = int(additional_draws_pending.get(is_player_turn, 0))
		additional_draws_pending[is_player_turn] = 0
		var cards_to_draw: int = rules.draw_count(hand_size) + bonus_draws
		# Exhaustion remains an owner-turn clock even with a full hand or a custom zero/refill draw.
		if board_state.get_deck(is_player_turn).is_empty():
			cards_to_draw = maxi(cards_to_draw, 1)

		if cards_to_draw > 0:
			var draw_result: Dictionary = board_state.draw_cards(is_player_turn, cards_to_draw)
			var drawn_count: int = (draw_result["cards_drawn"] as Array).size()
			if drawn_count > 0:
				cards_drawn.emit(is_player_turn, drawn_count, board_state.get_deck(is_player_turn).size())
			if draw_result["deckout_damage_taken"] > 0:
				stats.record_deckout_damage(is_player_turn, int(draw_result["deckout_damage_taken"]))
				deckout_damage.emit(is_player_turn, draw_result["deckout_damage_taken"])
				if _check_hp_death("deckout"):
					return

	# 6. Add this turn's income to the persistent bank, less any SP_DRAIN tax the OTHER side is
	# holding over this one, and
	# less any one-shot debt a special (Blight Spores) booked against this side. The one-shot is
	# consumed here whether or not it changed the total, so it can never be charged twice.
	var despawn: int = _despawn_penalty_against(is_player_turn)
	var one_shot: int = 0 if board_state.side_is_protected(is_player_turn) else int(pending_sp_penalty.get(is_player_turn, 0))
	pending_sp_penalty[is_player_turn] = 0
	despawn += one_shot
	# S25 tax carriers and one-shots share one base-income interruption.
	var s25_tax: bool = one_shot > 0
	for carrier: TCGCardInstance in board_state.get_all_creatures(not is_player_turn):
		if carrier.is_alive() and carrier.has_keyword(&"SP_DRAIN") and carrier.definition.season == Constants.Season.S25:
			s25_tax = true
	if s25_tax:
		despawn = mini(despawn, mini(1, maxi(0, rules.spawn_points_per_turn - 1)))
	var received_this_turn: int = maxi(0, rules.spawn_points_per_turn - despawn)
	active_spawn_points = int(spawn_point_banks.get(is_player_turn, 0)) + received_this_turn
	if despawn > 0:
		despawn_applied.emit(is_player_turn, despawn, active_spawn_points)
	# 6b. Spawn-point BONUS from War Drums / Conscription. Every live cast pays once per owner
	# refresh, then counts down; separate entries make stacking additive and preserve source labels.
	var bonus_effects: Array = sp_bonus_effects.get(is_player_turn, [])
	var queued_bonus: int = 0
	for i: int in range(bonus_effects.size() - 1, -1, -1):
		var effect: Dictionary = bonus_effects[i]
		queued_bonus += int(effect.get("amount", 0))
		effect["turns_remaining"] = int(effect.get("turns_remaining", 0)) - 1
		if int(effect["turns_remaining"]) <= 0:
			bonus_effects.remove_at(i)
		else:
			bonus_effects[i] = effect
	if queued_bonus > 0:
		active_spawn_points += queued_bonus
		received_this_turn += queued_bonus
	# 6c. SP_GAIN — retained for legacy/mod cards. Shipped Recruit abilities are scoped turn-start
	# discounts captured earlier in DRAW rather than generic income.
	var recruit_bonus: int = AuraCalculator.count_recruit_carriers(board_state, is_player_turn)
	if recruit_bonus > 0:
		active_spawn_points += recruit_bonus
		received_this_turn += recruit_bonus
	spawn_points_received_total[is_player_turn] = \
		int(spawn_points_received_total.get(is_player_turn, 0)) + received_this_turn

	# Protection remains through all upkeep damage, regeneration and income.
	board_state.finish_environment_upkeep(is_player_turn)
	# Auto-transition to PLAY phase
	_execute_play_phase()

## Spawn points the enemy's live SP_DRAIN carriers tax off `side`'s refresh this turn.
##
## Stance-aware by design (has_keyword, not has_intrinsic_keyword): a carrier printing SP_DRAIN on its
## attack ability only taxes while it is actually holding ATTACK stance, so the drain is something
## the opponent chose to leave switched on rather than a fact of the card being on the board.
## Counted per carrier, so two of them cost two points; floored at zero by the caller.
func _despawn_penalty_against(side: bool) -> int:
	if board_state == null:
		return 0
	var penalty: int = 0
	for enemy: TCGCardInstance in board_state.get_all_creatures(not side):
		if enemy.is_alive() and enemy.has_keyword(&"SP_DRAIN"):
			penalty += enemy.get_keyword_count(&"SP_DRAIN")
	return penalty

# ---------------------------------------------------------------------------
# PLAY phase — player/AI freely takes actions
# ---------------------------------------------------------------------------

func _execute_play_phase() -> void:
	current_phase = Constants.TurnPhase.PLAY
	phase_changed.emit(current_phase)

	# PLAY and COMBAT are one phase now: a turn is a free-form sequence of spawning, attacking,
	# equipping and casting in any order, gated only by spawn points and each creature's own
	# combat allowance. So the bodies are made combat-ready HERE, at the top of the turn, rather
	# than at a phase boundary that no longer exists. Creatures spawned later in the same phase are
	# prepared individually in _do_spawn, which is what lets a HASTE body attack the turn it lands.
	for card: TCGCardInstance in board_state.get_all_creatures(is_player_turn):
		card.prepare_for_combat()

	if is_player_turn and player_ai != null:
		# AI-vs-AI (headless simulator): the player seat has a controller, so run the same AI play
		# phase the opponent seat runs, told to act for side `true`.
		_run_ai_play_phase(true)
	elif is_player_turn and not remote_player_one:
		# Local player 1 (single-player or 1v1 host) drives this side via the UI request_* calls.
		# _waiting_for_player_combat stays true for the WHOLE phase rather than being armed and
		# disarmed around a separate combat step: it is the gate request_attack checks, and in a
		# free-form turn the player may attack at any point — including with a creature spawned
		# several actions later. Nothing else re-arms it, so the turn ends only when the player
		# says so via request_end_play_phase().
		_waiting_for_player_combat = true
		_current_combat_creature = null
		_recovery_complete_if_safe()
		player_play_phase_started.emit(active_spawn_points)
	elif is_player_turn or remote_opponent:
		# A remote human side (the `false` opponent in 1v1, or EITHER side in a tournament refereed
		# match where remote_player_one is set): pause and wait for relayed PLAY-phase actions
		# (apply_remote_*) instead of running the AI or a local UI. The phase_changed(PLAY) signal
		# already fired above, so the host streams a snapshot and the active client sees it is now
		# their turn to act.
		awaiting_remote_play = true
	else:
		_run_ai_play_phase()

## Spawn-point cost to play `card` for `side` RIGHT NOW.
##
## This is the ONLY price any caller should quote: every affordability gate, the deduction in
## _do_spawn, the hand's dimming and the "not enough spawn points" warning all read it, so a card
## can never be refused at one price and charged at another.
##
func spawn_cost_for(card: TCGCardInstance, side: bool) -> int:
	return board_state.spawn_cost_for(card, side) if board_state != null else card.get_spawn_cost()

func hand_spawn_costs(side: bool) -> PackedInt32Array:
	var costs := PackedInt32Array()
	if board_state == null:
		return costs
	for card: TCGCardInstance in board_state.get_hand(side):
		costs.append(spawn_cost_for(card, side))
	return costs

## Capture side-wide card-cost reductions from abilities live at the START of a turn. Keeping the
## snapshot on the match manager makes the timing explicit: bracing later is too late, while leaving
## DEFENSE later does not claw back a discount that was already earned. Values stack by card class.
func _turn_start_cost_reductions(side: bool) -> Dictionary:
	var reductions: Dictionary = {}
	var scoped_reductions: Array[Dictionary] = []
	var effects_by_source: Dictionary = {}
	if board_state == null:
		return reductions
	for ally: TCGCardInstance in board_state.get_all_creatures(side):
		if ally == null or not ally.is_alive() or ally.definition == null:
			continue
		var stance_ability: CardAbility = ally.definition.defense_ability \
			if ally.stance == Constants.Stance.DEFENSE else ally.definition.attack_ability
		for ability: CardAbility in [stance_ability, ally.definition.passive_ability]:
			if ability == null:
				continue
			var scope: Dictionary = Constants.keyword_cost_reduction_scope(ability.keyword)
			if scope.is_empty():
				continue
			var amount: int = maxi(ability.get_keyword_count(1), 0)
			var card_class: int = int(scope["card_class"])
			var is_narrow: bool = scope.has("faction") or scope.has("subclass")
			if is_narrow:
				var priced_scope: Dictionary = scope.duplicate()
				priced_scope.erase("scope_label")
				priced_scope["amount"] = amount
				scoped_reductions.append(priced_scope)
			else:
				reductions[card_class] = int(reductions.get(card_class, 0)) + amount
			var source: String = ally.definition.card_name
			var key: String = "%s\u001f%s" % [source, ability.keyword]
			if not effects_by_source.has(key):
				effects_by_source[key] = {
					"source": source,
					"amount": 0,
					"scope": "%s cost" % str(scope.get(
						"scope_label", String(Constants.CardClass.find_key(card_class)))),
					"turns_remaining": -1,
				}
			effects_by_source[key]["amount"] = int(effects_by_source[key]["amount"]) - amount
	board_state.turn_spawn_cost_reduction_scopes[side] = scoped_reductions
	board_state.turn_spawn_cost_reduction_effects[side] = effects_by_source.values()
	return reductions

## Whether `side` may buy the match rule's optional draw action right now. This is authoritative:
## local UI, LAN snapshots, and automatic turn-ending all ask the same predicate.
func can_purchase_draw(side: bool) -> bool:
	if match_state != MatchState.IN_PROGRESS or current_phase != Constants.TurnPhase.PLAY:
		return false
	if side != is_player_turn or board_state == null or rules == null:
		return false
	if rules.cards_per_paid_draw <= 0 or active_spawn_points < current_paid_draw_cost():
		return false
	return board_state.get_hand(side).size() < rules.max_hand_size \
		and not board_state.get_deck(side).is_empty()

## Shared mutation behind local and relayed purchases. SP is charged once, then the ordinary draw
## primitive enforces the hand cap and applies five HP exhaustion damage if a multi-card
## purchase exhausts the deck part-way through.
func _purchase_draw(side: bool) -> bool:
	if not can_purchase_draw(side):
		return false
	var paid_draw_cost: int = current_paid_draw_cost()
	active_spawn_points -= paid_draw_cost
	stats.record_sp_spent(side, paid_draw_cost)
	stats.record_paid_draw(side)
	paid_draws_this_turn += 1
	var draw_result: Dictionary = board_state.draw_cards(side, rules.cards_per_paid_draw)
	var drawn_count: int = (draw_result["cards_drawn"] as Array).size()
	if drawn_count > 0:
		cards_drawn.emit(side, drawn_count, board_state.get_deck(side).size())
	if int(draw_result["deckout_damage_taken"]) > 0:
		stats.record_deckout_damage(side, int(draw_result["deckout_damage_taken"]))
		deckout_damage.emit(side, int(draw_result["deckout_damage_taken"]))
		_check_hp_death("deckout")
	_state_revision += 1
	return drawn_count > 0

## Price of the next optional draw this turn. Standard starts at 1 SP, then 2, 3, and so on.
func current_paid_draw_cost() -> int:
	if rules == null:
		return 0
	return maxi(rules.paid_draw_sp_cost, 0) + paid_draws_this_turn

## Match-level economy effects shown by the player identity popup. Entries are intentionally
## presentation-neutral dictionaries so local and LAN snapshot views consume the same shape.
func get_player_economy_effects(side: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var standing_drain: int = _despawn_penalty_against(side)
	var penalty: int = 0 if board_state != null and board_state.side_is_protected(side) else int(pending_sp_penalty.get(side, 0))
	var capped: bool = penalty > 0
	if board_state != null:
		for carrier: TCGCardInstance in board_state.get_all_creatures(not side):
			if carrier.is_alive() and carrier.has_keyword(&"SP_DRAIN") and carrier.definition.season == Constants.Season.S25: capped = true
	if capped:
		var applied: int = mini(standing_drain + penalty, mini(1, maxi(0, rules.spawn_points_per_turn - 1)))
		if applied > 0:
			out.append({"source": "Next refresh SP tax (maximum 1)", "amount": -applied, "turns_remaining": -1 if standing_drain > 0 else 1})
	elif standing_drain > 0:
		out.append({"source": "Spore Blight", "amount": -standing_drain, "turns_remaining": -1})
	var grouped: Dictionary = {}
	for raw: Variant in sp_bonus_effects.get(side, []):
		var effect: Dictionary = raw as Dictionary
		var source: String = String(effect.get("source", "SP Bonus"))
		var turns: int = int(effect.get("turns_remaining", 0))
		var key: String = "%s\u001f%d" % [source, turns]
		if not grouped.has(key):
			grouped[key] = {"source": source, "amount": 0, "turns_remaining": turns}
		grouped[key]["amount"] = int(grouped[key]["amount"]) + int(effect.get("amount", 0))
	for key: String in grouped:
		out.append(grouped[key])
	var recruit_bonus: int = AuraCalculator.count_recruit_carriers(board_state, side) \
		if board_state != null else 0
	if recruit_bonus > 0:
		out.append({"source": "Recruit", "amount": recruit_bonus, "turns_remaining": -1})
	if board_state != null:
		for raw: Variant in board_state.turn_spawn_cost_reduction_effects.get(side, []):
			var effect: Dictionary = (raw as Dictionary).duplicate()
			if str(effect.get("scope", "")).contains("Minion"):
				effect["scope"] = str(effect["scope"]) + " (min 1 SP; %d savings left)" % int(board_state.recruit_savings_remaining.get(side, 2))
			out.append(effect)
	return out

## Side-owned timed Specials shown at the bottom of the identity popup. The board record is the
## source of truth, so local play and every LAN perspective quote the same remaining duration.
func get_player_board_aura_effects(side: bool) -> Array[Dictionary]:
	if board_state == null:
		return []
	var out: Array[Dictionary] = []
	for aura: Dictionary in board_state.get_board_auras(side):
		var parts: PackedStringArray = []
		for raw: Variant in aura.get("effects", []):
			var effect: Dictionary = raw as Dictionary
			var stat: String = str(effect.get("stat", ""))
			var amount: int = int(effect.get("amount", 0))
			match stat:
				"attack": parts.append("%+d DMG" % amount)
				"defense", "shield": parts.append("%+d SHD" % amount)
				"hp": parts.append("%+d HP" % amount)
				"speed": parts.append("%+d SPD" % amount)
				"dodge": parts.append("+%d%% DODGE" % amount)
				"resist": parts.append("%d%% damage resist" % amount)
				"lifesteal_multiplier": parts.append("LIFESTEAL ×%d" % amount)
				"damage_over_time":
					var element: int = int(effect.get("element", Constants.ElementType.POISON))
					parts.append("%d %s damage / turn" % [amount, Constants.ElementType.keys()[element]])
		if parts.is_empty():
			continue
		out.append({
			"source": str(aura.get("source", "Board Aura")),
			"detail": ", ".join(parts),
			"turns_remaining": ceili(float(aura.get("ticks_remaining", 0)) / 2.0),
		})
	return out

## Local player request from the Deck popup.
func _recovery_impl_request_purchase_draw() -> bool:
	if not is_player_turn or remote_player_one:
		return false
	return _purchase_draw(true)

## Player request: spawn a creature from hand.
func _recovery_impl_request_spawn(hand_index: int, row: Constants.BoardRow, slot: int) -> bool:
	if not is_player_turn or current_phase != Constants.TurnPhase.PLAY or match_state != MatchState.IN_PROGRESS:
		return false
	var candidate: Dictionary = PlayValidation.spawn(board_state, true, hand_index, active_spawn_points)
	if candidate.is_empty():
		return false
	var card: TCGCardInstance = candidate["card"]
	row = candidate["row"]
	if not _do_spawn(card, board_state.get_hand(true), hand_index, row, slot, true):
		return false
	ai_controller.record_opponent_play(card)
	return true

## Player request: equip gear from hand onto a creature.
func _recovery_impl_request_equip_gear(hand_index: int, target_creature: TCGCardInstance) -> bool:
	if not is_player_turn or current_phase != Constants.TurnPhase.PLAY or match_state != MatchState.IN_PROGRESS:
		return false
	var card: TCGCardInstance = PlayValidation.equip(board_state, true, hand_index, active_spawn_points, target_creature)
	return card != null and _do_equip(card, board_state.get_hand(true), hand_index, target_creature)

## Fires an equipped potion's per-turn effect on `creature` and surfaces it to the UI.
## TCGCardInstance.apply_consumable_upkeep() does the mutation and emits nothing, so this is the
## only place potion upkeep becomes a signal. Called from two places, which together produce
## exactly Constants.POTION_DURATION_TURNS procs per potion: once from _do_equip (the equip turn)
## and once per non-expiring tick in the END phase.
## No-op for potions whose whole effect is their static Stats section.
func _proc_consumable_upkeep(creature: TCGCardInstance) -> void:
	var result: Dictionary = creature.apply_consumable_upkeep()
	if result.is_empty():
		return
	if result["kind"] == PotionEffect.KIND_POISON:
		# apply_element_stack is silent, so without this the pip UI and combat log never update.
		_emit_element_stack(creature, Constants.ElementType.POISON, int(result["stacks"]))
		return
	var healed: int = int(result.get("healed", 0))
	var damaged: int = int(result.get("damaged", 0))
	# A max-heal on an already-full creature grows its cap instead of restoring HP, and a plain heal
	# potion's surplus lands as overheal (0.5.10). Neither is "healing" for stats purposes, but both
	# put visible points on the body — fold them into the floated number.
	var cap_growth: int = int(result.get("max_hp_gained", 0)) + int(result.get("overheal", 0))
	if healed > 0:
		_record_healing(creature, healed)
	if healed + cap_growth > 0 or damaged > 0:
		consumable_healed.emit(creature, healed + cap_growth, damaged)

## Shared spawn tail for the player request, AI play arm, and remote-apply
## paths: place the creature, remove it from `hand`, deduct spawn points,
## tally side-keyed stats, and emit creature_spawned. Returns false when
## placement failed (nothing mutated). Callers keep their own guards.
func _do_spawn(
	card: TCGCardInstance,
	hand: Array[TCGCardInstance],
	hand_index: int,
	target_row: Constants.BoardRow,
	slot: int,
	side: bool
) -> bool:
	if not board_state.place_creature(card, target_row, slot, side):
		return false
	hand.remove_at(hand_index)
	# Priced and charged through the one helper, in the shared tail every spawn path funnels through,
	# so a card can never be quoted one price and charged another.
	var cost: int = spawn_cost_for(card, side)
	board_state.consume_recruit_savings(card, side, cost)
	active_spawn_points -= cost
	stats.record_sp_spent(side, cost)
	# The turn's combat window is already open (see _execute_play_phase), so a body arriving mid
	# phase has to be made combat-ready on arrival or it could never act. Summoning sickness still
	# applies — prepare_for_combat only grants turns to a creature that is actually AWAKE — so this
	# hands an immediate attack to HASTE creatures and to nobody else.
	card.prepare_for_combat()
	stats.record_spawn(side)
	if card.definition.id == &"cb_executive_rachel":
		board_state.reveal_enemy_deck_top(side)
	# A new body changes every adjacency-, count- and companion-driven aura on its side, and the
	# newcomer itself arrives with no aura bonuses cached.
	board_state.mark_auras_dirty()
	creature_spawned.emit(card, target_row, slot)
	_state_revision += 1
	return true

## Shared equip tail for the player request, AI play arm, and remote-apply paths. An occupied slot
## is an explicit replacement: strip the old piece, reverse its static bonuses, and discard it to
## its owner's graveyard before equipping the new one. This applies to all five gear slots, not only
## potions, so local, AI, and relayed multiplayer actions share one authoritative transaction.
## Then remove from `hand`, emit gear_equipped, record its side-keyed subclass, and consume
## offensive potions.
func _do_equip(
	gear_card: TCGCardInstance,
	hand: Array[TCGCardInstance],
	hand_index: int,
	target_creature: TCGCardInstance
) -> bool:
	# Gear costs spawn points (Common 0, everything else 1), so it competes with landing a
	# body. Checked here rather than in each of the three callers (player request, AI arm,
	# apply_remote_equip) so no path can equip on credit — and before the displaced-potion expiry
	# below, so a refused equip leaves an already-worn potion untouched.
	var cost: int = spawn_cost_for(gear_card, gear_card.controller_is_player)
	if cost > active_spawn_points:
		return false

	if target_creature == null or not target_creature.can_equip_gear(gear_card):
		return false
	var displaced: TCGCardInstance = target_creature.get_gear_in_slot_for(gear_card)
	# can_equip_gear has already proved the subclass maps to a real slot, so once that occupant is
	# removed equip_gear cannot refuse. Keeping the removal here (rather than inside equip_gear)
	# leaves the instance method usable by setup/tests without silently losing ownership of a card.
	if displaced != null:
		if TCGCardInstance.is_consumable_gear(displaced.definition):
			target_creature.expire_consumable()
		else:
			target_creature.strip_gear(displaced)
	if not target_creature.equip_gear(gear_card):
		return false
	if displaced != null:
		board_state.move_to_graveyard(displaced)
	hand.remove_at(hand_index)
	active_spawn_points -= cost
	stats.record_sp_spent(gear_card.controller_is_player, cost)
	# Gear changes the wearer's stats, and a stat change can cross an aura's threshold (and gear
	# can carry a keyword an aura keys off).
	board_state.mark_auras_dirty()
	# Speed gear equipped MID-COMBAT grants its swings immediately: a wearer that already committed
	# (and even fully spent) its sub-turns re-derives the remainder against its NEW effective speed,
	# exactly as a post-commit stance flip does — so a Stamina Potion on a spent attacker hands it
	# the extra swing it just paid for instead of a buff that arrives a turn late. Spent turns are
	# preserved by the re-derivation (never handed back), so non-speed gear is a no-op here. Scoped
	# to the acting side's own creature: an offensive potion on an ENEMY body must not touch the
	# committed count it will re-derive at its own turn's start anyway.
	if target_creature.controller_is_player == is_player_turn \
			and target_creature.has_acted_this_combat():
		target_creature.recommit_combat_turns_for_stance()
	gear_equipped.emit(target_creature, gear_card)
	stats.record_gear_equipped(gear_card.definition.subclass.to_lower(), gear_card.controller_is_player)
	# The equip-turn proc of a potion's per-turn effect. Fired here rather than inside equip_gear
	# because only the manager can emit the resulting signals.
	_proc_consumable_upkeep(target_creature)
	_state_revision += 1
	return true

# NOTE: the former request_use_consumable() / TCGCardInstance.use_consumable() pair — a
# use-and-graveyard-immediately path — was never wired to any caller and has been removed.
# Potions route through request_equip_gear -> _do_equip -> equip_gear like all other gear;
# equip_gear is now what spends consumable_used_this_turn, so a second writer of that flag
# would double-book the per-turn allowance.

## Player request: play a special card.
## Pass target=null for untargeted (AoE/buff) specials; pass a TCGCardInstance for targeted ones.
## `aux` carries optional graveyard choices: one instance for Regrowth or an instance Array for
## Necromancy / Grave Robbing. Null keeps the resolver's automatic pick.
func _recovery_impl_request_play_special(hand_index: int, target: Variant = null, aux: Variant = null) -> bool:
	if not is_player_turn or current_phase != Constants.TurnPhase.PLAY or match_state != MatchState.IN_PROGRESS:
		return false
	if target != null and not target is TCGCardInstance:
		return false
	var creature: TCGCardInstance = target as TCGCardInstance
	var card: TCGCardInstance = PlayValidation.special(board_state, true, hand_index, active_spawn_points, creature, aux)
	if card == null:
		return false
	_resolve_special_play(card, creature, true, true, board_state.get_hand(true), hand_index, aux)
	return true

## Shared resolution tail for playing a special card — used by the player
## request path (request_play_special), the AI play arm, and
## apply_remote_special. Resolves the special, tallies side-keyed stats,
## emits splash visuals BEFORE deaths so the UI captures arrow positions,
## processes hits and deaths, removes the card from `hand`, and finishes with
## graveyard + special_played. Callers perform their own guards (phase, card
## class, affordability, and targetability).
## emit_element_stacks: every production path passes true so element-stack mutations remain
## observable to UI, replay, and simulator telemetry regardless of who played the Special.
## `aux` carries the optional graveyard choice payload described by SpecialResolver.resolve_special.
func _resolve_special_play(
	special_card: TCGCardInstance,
	target: TCGCardInstance,
	side: bool,
	emit_element_stacks: bool,
	hand: Array[TCGCardInstance],
	hand_index: int,
	aux: Variant = null
) -> Dictionary:
	# Stun snapshot BEFORE resolution. Specials stun through ten resolver sites that predate the
	# creature_stunned signal, so instead of instrumenting each one the resolve is bracketed: any
	# board creature whose lost_turn_count rose across it was stunned by this special. Catches all
	# of them, and cannot double-fire attack-path stuns (a different code path entirely).
	var pre_stun_turns: Dictionary = {}
	for scan_side: bool in [true, false]:
		for scanned: TCGCardInstance in board_state.get_all_creatures(scan_side):
			pre_stun_turns[scanned] = scanned.lost_turn_count
	var results: Dictionary = SpecialResolver.resolve_special(special_card, target, board_state, side, aux)
	for scan_side: bool in [true, false]:
		for scanned: TCGCardInstance in board_state.get_all_creatures(scan_side):
			var stun_gain: int = scanned.lost_turn_count - int(pre_stun_turns.get(scanned, 0))
			if stun_gain > 0 and scanned.is_stunned:
				_record_stun(scanned, stun_gain)
				creature_stunned.emit(scanned)
	# A special is the single most disruptive action in the game — one card can resurrect, kill,
	# buff, strip gear and dispel across both boards.
	board_state.mark_auras_dirty()
	board_state.refresh_all_auras()
	# Blight books a single nonstacking next-refresh tax; the caster's gain is independent.
	var sp_tax: int = int(results.get("enemy_sp_penalty", 0))
	board_state.pending_sp_penalty = pending_sp_penalty
	if sp_tax > 0:
		pending_sp_penalty[not side] = maxi(int(pending_sp_penalty.get(not side, 0)), 1) if special_card.definition.id == &"sl_special_blight_spores" else int(pending_sp_penalty.get(not side, 0)) + sp_tax
	# Spawn-point BONUS for the caster: the first turn lands in
	# the CURRENT pool — spendable this very phase — and the remaining turns queue against the
	# caster's upcoming refreshes. This runs BEFORE the card's own cost is deducted below, so
	# Conscription's first +1 offsets part of its price; later ticks repay the investment.
	var sp_bonus: int = int(results.get("ally_sp_bonus", 0))
	if sp_bonus > 0:
		active_spawn_points += sp_bonus
		spawn_points_received_total[side] = int(spawn_points_received_total.get(side, 0)) + sp_bonus
		var future_turns: int = maxi(int(results.get("ally_sp_bonus_turns", 1)) - 1, 0)
		if future_turns > 0:
			var effects: Array = sp_bonus_effects.get(side, [])
			effects.append({
				"source": special_card.definition.card_name,
				"amount": sp_bonus,
				"turns_remaining": future_turns,
			})
			sp_bonus_effects[side] = effects
	_count_resurrections(results)
	# A Steal special is a steal performed by the casting side.
	stats.record_steals_for_side(side, int(results.get("stolen_gear_names", []).size()))
	# A DISABLE_GEAR special ("Scrap the Rig") already stripped and graveyarded its pieces inside the
	# resolver, which is static and cannot reach the signals. Pay OVERSHIELD_ON_GEAR_BREAK once per destroyed
	# piece here, and surface each wreck for the combat log — the same split every other
	# board-mutating special uses. `attacker` is null: a special has no attacking creature.
	var disabled_names: Array = results.get("disabled_gear_names", [])
	if not disabled_names.is_empty():
		var disable_victim: TCGCardInstance = results.get("disable_target")
		var disabled_owners: Array = results.get("disabled_gear_owners", [])
		# Mass Dispel wrecks across MANY victims, so it reports one victim per piece; the
		# single-target "Scrap the Rig" reports one `disable_target` for all of its pieces. Reading
		# the per-piece array first and falling back covers both without either card special-casing.
		var disabled_victims: Array = results.get("disabled_gear_victims", [])
		for piece_idx: int in disabled_names.size():
			var piece_victim: TCGCardInstance = disabled_victims[piece_idx] \
				if piece_idx < disabled_victims.size() else disable_victim
			gear_disabled.emit(null, piece_victim, null)
			# Owner-accurate where the resolver reported it; a mod-authored special that fills in
			# only the names falls back to the victim's side, which is right for every piece the
			# victim actually owned.
			var wrecked_owner: bool = bool(disabled_owners[piece_idx]) if piece_idx < disabled_owners.size() \
				else (piece_victim != null and piece_victim.owner_is_player)
			stats.record_gear_destroyed(wrecked_owner)
			_resolve_scraphunter()

	# Splash/chain visuals (e.g. Chain Lightning) — emit BEFORE any death so the primary
	# target is still on the board when the UI captures arrow positions (mirrors Mara).
	for splash: Dictionary in results.get("splash_pattern", []):
		var splash_target: TCGCardInstance = splash.get("splash_target")
		if splash_target == null:
			continue
		if splash.get("result", {}).get("dodged", false):
			_record_dodge(splash_target)
		splash_resolved.emit(special_card, splash.get("primary_target"), splash_target, splash.get("result", {}))

	# Handle deaths from special damage
	for hit: Dictionary in results.get("targets_hit", []):
		var creature: TCGCardInstance = hit.get("creature")
		if creature == null:
			continue
		var hit_result: Dictionary = hit.get("result", {})
		if hit_result.get("dodged", false):
			_record_dodge(creature)
		if hit_result.get("killed", false):
			# Capture board position BEFORE death removes the creature — same pattern as momentum.
			hit_result["pre_death_pos"] = board_state.find_card_position(creature)
			_handle_creature_death(creature)
		# Emit attack_resolved for damage hits so UI/logging picks them up
		if hit.has("damage"):
			attack_resolved.emit(special_card, creature, hit_result)
		# Emit element stacks if applied.
		if emit_element_stacks and hit.has("damage"):
			var element: Constants.ElementType = Constants.ElementType.MAGIC
			var special_ability: CardAbility = special_card.definition.get_special_ability()
			if special_ability:
				element = special_ability.element
			if element in Constants.STACKING_ELEMENTS:
				_emit_element_stack(creature, element, creature.element_stacks.get(element, 0))

	# Handle splash-target deaths after their arrows have captured positions.
	for splash: Dictionary in results.get("splash_pattern", []):
		var splash_target: TCGCardInstance = splash.get("splash_target")
		if splash_target != null and splash.get("result", {}).get("killed", false):
			_handle_creature_death(splash_target)

	# The flat wave and ordinary death triggers settle before fixed-column Beast strikes.
	if bool(results.get("forward_beasts", false)):
		_resolve_forward_order(special_card, true)

	hand.remove_at(hand_index)
	var cost: int = spawn_cost_for(special_card, side)
	active_spawn_points -= cost
	stats.record_sp_spent(side, cost)
	active_specials_played += 1
	stats.record_special_used(side)
	board_state.move_to_graveyard(special_card)
	special_played.emit(special_card, results)
	_state_revision += 1
	return results


## Player request: end the one free-form PLAY phase and run END-phase actions.
func _recovery_impl_request_end_play_phase() -> void:
	if not is_player_turn or current_phase != Constants.TurnPhase.PLAY:
		return
	_waiting_for_player_combat = false
	_execute_end_phase()

## AI executes its play phase using decide_play_phase for personality-driven decisions. The decision
## itself reads the mutable model atomically on the authoritative thread. Only inter-action
## scheduling yields; board mutations stay single-owner.
##
## `side` names the seat being played. It defaults to `false` — the opponent seat, the only seat a
## shipped match ever runs the AI on — so every existing call is unchanged. `true` is used by the
## headless AI-vs-AI simulator when player_ai is set.
func _run_ai_play_phase(side: bool = false) -> void:
	var generation: int = _match_generation
	var turn: int = current_turn
	await _await_action_gate(generation)
	if not _ai_turn_is_current(generation, turn, side):
		return
	# A Restless body is another live SP purchase, so resolve it before planning the hand. The hand
	# scorer then sees the reduced pool and the occupied front slot instead of producing a stale plan.
	# Freshly returned Skeletons stay Sleeping, making them the preferred Cannabilize fuel below;
	# with Bonehunter present that one loop pays both overhealth and bone armour.
	_run_ai_restless_bones(side)
	var hand: Array[TCGCardInstance] = board_state.get_hand(side)
	var plan: Dictionary = _decide_ai_play(hand, side)
	if int(plan.generation) != _match_generation or int(plan.revision) != _state_revision \
			or match_state != MatchState.IN_PROGRESS or current_phase != Constants.TurnPhase.PLAY \
			or is_player_turn != side:
		return
	var actions: Array = plan.actions

	# TUTORIAL: creatures actually placed this turn, checked against ai_max_spawns_per_turn.
	var spawns_done: int = 0
	for action: Dictionary in actions:
		var action_type: String = action.get("type", "")
		var card: TCGCardInstance = action.get("card")
		if card == null:
			continue

		# TUTORIAL: park here while a tutorial popup is up. No-op when no gate is installed.
		await _await_action_gate(generation)
		await _await_ai_frame_budget()
		await _await_action_gate(generation)
		if not _ai_turn_is_current(generation, turn, side):
			return
		if ai_action_delay > 0.0 and is_inside_tree():
			await get_tree().create_timer(ai_action_delay).timeout
			await _await_action_gate(generation)
			if not _ai_turn_is_current(generation, turn, side):
				return

		match action_type:
			"spawn":
				# TUTORIAL spawn cap (opponent seat only): plan entries past the cap are skipped,
				# leaving their spawn points unspent.
				if ai_max_spawns_per_turn >= 0 and not side and spawns_done >= ai_max_spawns_per_turn:
					continue
				var cost: int = spawn_cost_for(card, side)
				if cost > active_spawn_points:
					continue
				var target_row: Constants.BoardRow = action.get("row", Constants.BoardRow.FRONT)
				# Resolve against earlier plays in this turn, using only the seat's AI RNG.
				var controller: AIController = _controller_for_side(side)
				var slot: int = AIPlayScorer.choose_spawn_slot(card, board_state, side,
					target_row, controller.personality.difficulty_tier, controller.rng)
				if slot < 0:
					continue
				var ai_hand: Array[TCGCardInstance] = board_state.get_hand(side)
				var idx: int = ai_hand.find(card)
				if idx < 0:
					continue
				if _do_spawn(card, ai_hand, idx, target_row, slot, side):
					spawns_done += 1
			"equip":
				var target_creature: TCGCardInstance = action.get("target")
				if target_creature == null:
					continue
				# UNTARGETABLE: mirror request_equip_gear — no gear onto an untargetable creature.
				if not target_creature.is_targetable_by(false):
					continue
				var ai_hand: Array[TCGCardInstance] = board_state.get_hand(side)
				var idx: int = ai_hand.find(card)
				if idx < 0:
					continue
				# Replacement actions were scored against a specific occupied slot. If an earlier
				# equip already changed that slot, this is a stale alternative, not permission to
				# overwrite the newly chosen upgrade with another card from the static plan.
				if action.has("expected_slot_gear") \
						and target_creature.get_gear_in_slot_for(card) != action.get("expected_slot_gear"):
					continue
				# Shared tail mirrors request_equip_gear (displaced potion, consume-on-equip).
				_do_equip(card, ai_hand, idx, target_creature)
			"special":
				# The plan was scored against the points available at the START of the phase, and
				# earlier actions in it have since been paid for — so re-check against what is
				# actually left, exactly as the "spawn" arm above does.
				if spawn_cost_for(card, side) > active_spawn_points:
					continue
				var ai_hand: Array[TCGCardInstance] = board_state.get_hand(side)
				var idx: int = ai_hand.find(card)
				if idx < 0:
					continue
				var special_target: TCGCardInstance = action.get("target") as TCGCardInstance
				# UNTARGETABLE: mirror request_play_special — skip single-target specials aimed
				# at an untargetable creature (AoE / face specials carry a null target).
				if special_target != null and not special_target.can_be_targeted_by(side):
					continue
				# The plan's optional single-instance aux pick (currently Regrowth). Dropped if it
				# went untargetable since planning — the resolver then falls back to its auto-pick.
				var special_aux: TCGCardInstance = action.get("aux_target") as TCGCardInstance
				if special_aux != null and not board_state.find_card_position(special_aux).is_empty() \
						and not special_aux.is_targetable_by(false):
					special_aux = null
				_resolve_special_play(card, special_target, side, true, ai_hand, idx, {"direction": int(action.area_direction)} if action.has("area_direction") else special_aux)

	# Paid drawing is available to both seats. The AI buys once when no legal card play remains at
	# its current SP, improving its next decision without automatically draining its entire bank.
	var remaining_hand: Array[TCGCardInstance] = board_state.get_hand(side)
	if can_purchase_draw(side) and active_spawn_points - _ai_icon_reserve(remaining_hand, side) >= current_paid_draw_cost() and TurnActionAvailability.playable_card_count(
			board_state, remaining_hand, side, active_spawn_points) == 0:
		await _await_action_gate(generation)
		await _await_ai_frame_budget()
		await _await_action_gate(generation)
		if not _ai_turn_is_current(generation, turn, side):
			return
		if ai_action_delay > 0.0 and is_inside_tree():
			await get_tree().create_timer(ai_action_delay).timeout
			await _await_action_gate(generation)
			if not _ai_turn_is_current(generation, turn, side):
				return
		_purchase_draw(side)

	# One phase: the AI spends its points, then swings with whatever can swing, then ends the turn.
	# The bodies were prepared at the top of _execute_play_phase and any spawned above were
	# prepared on arrival, so the attacker list is correct at this point.
	#
	# _run_ai_combat ENDS THE TURN ITSELF — its last statement is _execute_end_phase(), left over
	# from when it was the terminal step of the old COMBAT phase. Do NOT call _execute_end_phase()
	# here as well: a second call advances the turn twice, which silently consumes the player's
	# turn and hands the AI back-to-back turns until it wins.
	if _ai_turn_is_current(generation, turn, side):
		_run_ai_combat(_get_ordered_attackers(side), side)

func _ai_turn_is_current(generation: int, turn: int, side: bool) -> bool:
	return not is_queued_for_deletion() and generation == _match_generation and turn == current_turn \
		and match_state == MatchState.IN_PROGRESS and current_phase == Constants.TurnPhase.PLAY \
		and is_player_turn == side

## Buys the best affordable Restless Bones bodies until the front row or SP pool is exhausted.
## Recruit Skeleton is already captured in board_state.spawn_cost_for(), so a live Bonehunter can
## make its recurring Skeleton fuel cheaper here without any AI-only discount.
func _run_ai_restless_bones(side: bool) -> void:
	while true:
		var candidates: Array[TCGCardInstance] = GraveyardResolver.restless_bones_candidates(
			board_state, side, maxi(0, active_spawn_points - _ai_icon_reserve(board_state.get_hand(side), side)))
		if candidates.is_empty():
			return
		var best: TCGCardInstance = candidates[0]
		var best_score: int = -999999
		for card: TCGCardInstance in candidates:
			var cost: int = GraveyardResolver.restless_bones_cost(board_state, card, side)
			var score: int = card.max_hp + card.get_effective_attack() * 2 - cost * 2
			# Cheap Skeleton Warriors are ideal renewable Cannabilize fuel; when stats tie, buy the
			# lower-cost body first so another Restless card can still fit in the pool.
			if card.definition.subclass.to_lower() == "skeleton":
				score += 2
			if score > best_score or (score == best_score \
					and cost < GraveyardResolver.restless_bones_cost(board_state, best, side)):
				best_score = score
				best = card
		if not _commit_restless_bones(side, best):
			return

## Holds between atomic actions for local menus and tutorials. A rematch cannot retain an old
## continuation behind a new match's hold; callers also check their generation before mutation.
func _await_action_gate(generation: int = -1) -> void:
	if generation < 0:
		generation = _match_generation
	while generation == _match_generation and not is_queued_for_deletion() \
			and (is_local_paused() or (action_gate.is_valid() and bool(action_gate.call()))):
		await action_gate_released

## Cooperative scheduling never splits scoring or a committed action and consumes no RNG.
func _await_ai_frame_budget() -> void:
	if ai_frame_budget_us <= 0 or ai_action_delay > 0 or not is_inside_tree(): return
	var frame := Engine.get_process_frames()
	if _ai_budget_frame != frame:
		_ai_budget_frame = frame
		_ai_budget_started = Time.get_ticks_usec()
	elif Time.get_ticks_usec() - _ai_budget_started >= ai_frame_budget_us:
		await get_tree().process_frame
		_ai_budget_frame = Engine.get_process_frames()
		_ai_budget_started = Time.get_ticks_usec()

## Computes a plan and tags it with the authoritative generation/revision used for scoring. The
## caller rejects mismatched tokens before committing any entry, then every entry is revalidated
## against live affordability, ownership, targets and slots as it is applied.
## Strong S25 opponents save for an Icon after establishing a board. This pure hand/board
## decision adds no persisted state or RNG draws; emergency defense releases the reserve.
func _ai_icon_goal(hand: Array[TCGCardInstance], side: bool) -> TCGCardInstance:
	var controller: AIController = _controller_for_side(side)
	if controller == null or controller.personality.difficulty_tier < 3 or (scripted_opponent_deck and not side): return null
	if board_state.get_all_creatures(side).is_empty() or board_state.get_first_empty_slot(side, Constants.BoardRow.BACK) < 0: return null
	if (board_state.player_hp if side else board_state.opponent_hp) <= 25: return null
	var goal: TCGCardInstance = null
	for card: TCGCardInstance in hand:
		if card.definition.card_class != Constants.CardClass.ICON or card.definition.season != Constants.Season.S25 or card.definition.spawn_point_cost < 4: continue
		if goal == null or spawn_cost_for(card, side) < spawn_cost_for(goal, side): goal = card
	return goal

func _ai_icon_reserve(hand: Array[TCGCardInstance], side: bool) -> int:
	var goal: TCGCardInstance = _ai_icon_goal(hand, side)
	if goal == null: return 0
	var price: int = spawn_cost_for(goal, side)
	if price <= active_spawn_points: return price
	var next_income: int = maxi(1, rules.spawn_points_per_turn - mini(1, _despawn_penalty_against(side)))
	return mini(active_spawn_points, maxi(0, price - next_income))

func _decide_ai_play(hand: Array[TCGCardInstance], side: bool = false) -> Dictionary:
	var controller: AIController = _controller_for_side(side)
	var generation: int = _match_generation
	var revision: int = _state_revision
	# Scorers traverse mutable CardInstance and BoardState graphs. Until those graphs have a complete
	# detached planning representation, run the read atomically on the authoritative thread. Awaiting
	# only a worker result does not suspend timers, developer tools, teardown, or other main-thread
	# writers and therefore is not an ownership boundary.
	var started := Time.get_ticks_usec()
	var goal: TCGCardInstance = _ai_icon_goal(hand, side)
	var reserve: int = _ai_icon_reserve(hand, side)
	var planning_hand: Array[TCGCardInstance] = hand.duplicate()
	var actions: Array[Dictionary] = []
	if goal != null and spawn_cost_for(goal, side) <= active_spawn_points:
		# Commit the affordable saving goal before optional support can spend its bank.
		actions.append({"type": "spawn", "card": goal, "row": Constants.BoardRow.BACK})
		planning_hand.erase(goal)
	actions.append_array(controller.decide_play_phase(
		planning_hand, maxi(0, active_spawn_points - reserve), active_specials_played, board_state))
	WorkMetrics.record(&"tcg.ai_plan", Time.get_ticks_usec() - started, {"hand": hand.size(), "actions": actions.size()})
	return {"actions": actions, "generation": generation, "revision": revision}

# ---------------------------------------------------------------------------
# Combat — runs INSIDE the PLAY phase. There is no separate COMBAT phase: bodies are prepared at
# the top of _execute_play_phase, the player attacks freely through request_attack for the whole
# turn, and each AI driver runs _run_ai_combat itself before ending its turn.
# ---------------------------------------------------------------------------

## The AI controller that plays `side`. The opponent seat is always `ai_controller`; the player seat
## only has one in an AI-vs-AI match, and falls back to `ai_controller` rather than returning null so
## no caller has to null-check (a shipped match never asks for side `true` in the first place).
func _controller_for_side(side: bool) -> AIController:
	if side and player_ai != null:
		return player_ai
	return ai_controller


## Returns attackers in slot order: front row left→right, then back row left→right.
func _get_ordered_attackers(is_player: bool) -> Array[TCGCardInstance]:
	var result: Array[TCGCardInstance] = []
	var front: Array = board_state.get_front_row(is_player)
	for card in front:
		if card != null:
			result.append(card)
	var back: Array = board_state.get_back_row(is_player)
	for card in back:
		if card != null:
			result.append(card)
	return result

## NOTE: _run_player_combat was removed with the PLAY/COMBAT collapse. It drove the old
## manager-led combat prompt loop and ended the turn when the player ran out of attackers — both
## behaviours the free-form phase deliberately does not have. It is gone rather than left unused
## because it was a second path to _execute_end_phase(), and a stray call to one of those is
## exactly what caused the double-turn-advance bug this refactor shipped with.

## Side-explicit, mutation-free combat admission. Transports keep authentication outside this
## rules query; UI callers can use the stable `reason` value for feedback.
func validate_attack(side: bool, attacker: TCGCardInstance, chosen_stance: Constants.Stance,
		target: TCGCardInstance, allow_direct: bool = true, direction: int = 1) -> Dictionary:
	if board_state == null:
		return {"ok": false, "reason": &"no_match"}
	if match_state != MatchState.IN_PROGRESS:
		return {"ok": false, "reason": &"match_inactive"}
	if current_phase != Constants.TurnPhase.PLAY:
		return {"ok": false, "reason": &"wrong_phase"}
	if is_player_turn != side:
		return {"ok": false, "reason": &"wrong_side"}
	if attacker == null or not board_state.get_all_creatures(side).has(attacker):
		return {"ok": false, "reason": &"attacker_not_owned"}
	if chosen_stance not in [Constants.Stance.ATTACK, Constants.Stance.DEFENSE]:
		return {"ok": false, "reason": &"invalid_stance"}
	if not attacker.can_attack():
		return {"ok": false, "reason": &"attacker_unavailable"}
	if AuthoredActions.has_forward_command(attacker, chosen_stance):
		return {"ok": target == attacker and AuthoredActions.can_command(attacker, board_state), "reason": &"" if target == attacker and AuthoredActions.can_command(attacker, board_state) else &"invalid_command"}
	# A null target means "attack the undefended opponent face" — the player manually directs an
	# attacker (e.g. a healer or RAISE_DEAD creature held in COMBAT_IDLE) at the player square instead
	# of using its non-damage action. Only legal when no creature can defend, so a stray null can't
	# bypass blockers. This is the manual analogue of the auto direct-attack / arrow-preview path.
	if target == null:
		if not allow_direct:
			return {"ok": false, "reason": &"target_required"}
		if board_state.has_face_blocker(not side):
			return {"ok": false, "reason": &"face_blocked"}
		return {"ok": true, "reason": &""}
	if _is_valid_empower_icon_target(attacker, chosen_stance, target, side):
		return {"ok": true, "reason": &""}
	var authored_heal: bool = AuthoredActions.has_adjacent_heal(attacker, chosen_stance)
	var valid_targets: Array[TCGCardInstance] = AuthoredActions.adjacent_heal_targets(attacker, board_state) \
		if authored_heal else board_state.get_ordinary_attack_targets(attacker, side, chosen_stance)
	if valid_targets.has(target):
		return {"ok": true, "reason": &""}
	if authored_heal:
		return {"ok": false, "reason": &"invalid_target"}
	var heals_ally: bool = attacker.get_element_for_stance(chosen_stance) == Constants.ElementType.HEAL \
		and target.is_alive() and board_state.get_all_creatures(side).has(target)
	var cannibalizes_ally: bool = chosen_stance == Constants.Stance.DEFENSE \
		and _is_valid_cannibalize_target(attacker, target, side)
	return {"ok": heals_ally or cannibalizes_ally,
		"reason": &"" if heals_ally or cannibalizes_ally else &"invalid_target"}

func _commit_attack(side: bool, attacker: TCGCardInstance, chosen_stance: Constants.Stance,
		target: TCGCardInstance, allow_direct: bool = true, direction: int = 1) -> Dictionary:
	var admission: Dictionary = validate_attack(side, attacker, chosen_stance, target, allow_direct)
	if not admission.ok:
		return admission

	if attacker.stance != chosen_stance:
		attacker.switch_stance(chosen_stance)
		board_state.mark_auras_dirty()
	# On the first attack, recalculate combat turns from effective speed now that
	# stance is committed. prepare_for_combat() ran before stance was finalized.
	attacker.commit_combat_turns()
	if target == null:
		_resolve_direct_player_damage(attacker, not side)
	else:
		_resolve_attack(attacker, target, 0, false, direction)
	attacker.combat_turns_remaining -= 1
	_cleanup_dead_creatures()
	_state_revision += 1
	return {"ok": true, "reason": &"", "match_ended": _check_hp_death()}

## Player request: attack with any valid player creature. No ordering is enforced.
func _recovery_impl_request_attack(attacker: TCGCardInstance, chosen_stance: Constants.Stance, target: TCGCardInstance, direction: int = 1) -> void:
	if not is_player_turn or current_phase != Constants.TurnPhase.PLAY or not _waiting_for_player_combat:
		return
	if not validate_attack(true, attacker, chosen_stance, target).ok:
		return
	# Preserve the event-observed ordering: once admission succeeds the manager is no longer waiting
	# for input while resolution signals fire.
	_waiting_for_player_combat = false
	_current_combat_creature = null
	var result: Dictionary = _commit_empower_icon(true, attacker, chosen_stance, target) \
		if _is_valid_empower_icon_target(attacker, chosen_stance, target, true) else \
		_commit_attack(true, attacker, chosen_stance, target, true, direction)
	if not result.ok:
		return
	if result.match_ended:
		return

	# Resume combat — player freely picks next attacker
	_resume_free_order_combat(attacker)

## Player request: a RAISE_DEAD creature "attacks the graveyard" instead of an enemy, spending
## one combat action to raise a creature from the chosen graveyard. Minions return to the front and
## Icons to the back. source_is_player selects which
## graveyard (true = player's, false = opponent's). chosen is the specific minion the player picked
## from the conjure menu (null falls back to a random minion). Returns true if the conjure was
## performed (and a combat turn consumed).
func _recovery_impl_request_conjure_minion(attacker: TCGCardInstance, chosen_stance: Constants.Stance, source_is_player: bool, chosen: TCGCardInstance = null) -> bool:
	if not is_player_turn or current_phase != Constants.TurnPhase.PLAY:
		return false
	if not _waiting_for_player_combat:
		return false
	if not validate_conjure_minion(true, attacker, chosen_stance, source_is_player, chosen).ok:
		return false
	_waiting_for_player_combat = false
	_current_combat_creature = null
	var result: Dictionary = _commit_conjure_minion(true, attacker, chosen_stance, source_is_player, chosen)
	if not result.ok:
		return false
	if result.match_ended:
		return true

	_resume_free_order_combat(attacker)
	return true


func validate_conjure_minion(side: bool, attacker: TCGCardInstance,
		chosen_stance: Constants.Stance, source_is_player: bool,
		chosen: TCGCardInstance = null) -> Dictionary:
	var base: Dictionary = _validate_graveyard_attacker(side, attacker, chosen_stance, &"RAISE_DEAD")
	if not base.ok:
		return base
	var has_candidate: bool = GraveyardResolver.graveyard_has_conjurable_creature(
		board_state, source_is_player, active_spawn_points) if chosen == null else \
		GraveyardResolver.is_conjurable_creature(
			board_state, source_is_player, chosen, active_spawn_points)
	if not has_candidate:
		return {"ok": false, "reason": &"invalid_choice"}
	var has_space: bool = GraveyardResolver.can_place_conjured_creature(
		board_state, side, source_is_player, active_spawn_points) if chosen == null else \
		GraveyardResolver.can_place_chosen_conjured_creature(
			board_state, side, source_is_player, chosen, active_spawn_points)
	return {"ok": has_space, "reason": &"" if has_space else &"no_space"}


func _commit_conjure_minion(side: bool, attacker: TCGCardInstance,
		chosen_stance: Constants.Stance, source_is_player: bool,
		chosen: TCGCardInstance = null) -> Dictionary:
	var admission: Dictionary = validate_conjure_minion(
		side, attacker, chosen_stance, source_is_player, chosen)
	if not admission.ok:
		return admission
	if attacker.stance != chosen_stance:
		attacker.switch_stance(chosen_stance)
		board_state.mark_auras_dirty()
	attacker.commit_combat_turns()
	_resolve_conjure_minion(attacker, side, source_is_player, chosen)
	attacker.combat_turns_remaining -= 1
	_cleanup_dead_creatures()
	_state_revision += 1
	return {"ok": true, "reason": &"", "match_ended": _check_hp_death()}

## Runs the Grave Robbing resurrection for a "graveyard attack" and surfaces any raised creature
## via creature_spawned so the board refreshes and logs it.
func _resolve_conjure_minion(attacker: TCGCardInstance, is_player: bool, source_is_player: bool, chosen: TCGCardInstance = null) -> void:
	# Raising costs spawn points. The resolver is handed the remaining budget so it only picks a
	# body this side can pay for, then reports what it actually cost — so the deduction below can
	# never take the pool negative, and a failed raise (no_target / no_space) costs nothing.
	var results: Dictionary = GraveyardResolver.resolve_graveyard_attack(
		board_state, is_player, source_is_player, chosen, active_spawn_points)
	var cost: int = int(results.get("resurrect_cost", 0))
	active_spawn_points -= cost
	stats.record_sp_spent(is_player, cost)
	_count_resurrections(results)
	conjure_resolved.emit(attacker, results)
	for hit: Dictionary in results.get("targets_hit", []):
		var creature: TCGCardInstance = hit.get("creature")
		if creature == null:
			continue
		var pos: Dictionary = board_state.find_card_position(creature)
		if not pos.is_empty():
			creature_spawned.emit(creature, pos["row"], pos["slot"])

## Player request: a RECYCLE creature "attacks the graveyard" instead of an enemy, spending one
## combat action to return GEAR from the chosen graveyard to the player's HAND. REUSE is retired;
## its broader resolver flag remains only as compatibility surface. source_is_player
## selects which graveyard (true = player's, false = opponent's). chosen is the specific card the
## player picked from the recycle menu (null falls back to a random card). Returns true if the
## recycle was performed (and a combat turn consumed).
func _recovery_impl_request_recycle_gear(attacker: TCGCardInstance, chosen_stance: Constants.Stance, source_is_player: bool, chosen: TCGCardInstance = null) -> bool:
	if not is_player_turn or current_phase != Constants.TurnPhase.PLAY:
		return false
	if not _waiting_for_player_combat:
		return false
	if not validate_recycle_gear(true, attacker, chosen_stance, source_is_player, chosen).ok:
		return false
	_waiting_for_player_combat = false
	_current_combat_creature = null
	var result: Dictionary = _commit_recycle_gear(true, attacker, chosen_stance, source_is_player, chosen)
	if not result.ok:
		return false
	if result.match_ended:
		return true

	_resume_free_order_combat(attacker)
	return true


func _validate_graveyard_attacker(side: bool, attacker: TCGCardInstance,
		chosen_stance: Constants.Stance, keyword: StringName) -> Dictionary:
	if board_state == null:
		return {"ok": false, "reason": &"no_match"}
	if match_state != MatchState.IN_PROGRESS:
		return {"ok": false, "reason": &"match_inactive"}
	if current_phase != Constants.TurnPhase.PLAY:
		return {"ok": false, "reason": &"wrong_phase"}
	if is_player_turn != side:
		return {"ok": false, "reason": &"wrong_side"}
	if attacker == null or not board_state.get_all_creatures(side).has(attacker):
		return {"ok": false, "reason": &"attacker_not_owned"}
	if chosen_stance not in [Constants.Stance.ATTACK, Constants.Stance.DEFENSE]:
		return {"ok": false, "reason": &"invalid_stance"}
	if not attacker.can_attack():
		return {"ok": false, "reason": &"attacker_unavailable"}
	if not attacker.has_intrinsic_keyword(keyword):
		return {"ok": false, "reason": &"missing_keyword"}
	return {"ok": true, "reason": &""}


func validate_recycle_gear(side: bool, attacker: TCGCardInstance,
		chosen_stance: Constants.Stance, source_is_player: bool,
		chosen: TCGCardInstance = null) -> Dictionary:
	var base: Dictionary = _validate_graveyard_attacker(side, attacker, chosen_stance, &"RECYCLE")
	if not base.ok:
		return base
	# REUSE is retired. Its resolver flag remains only as a compatibility surface.
	var include_special: bool = false
	var has_candidate: bool = GraveyardResolver.graveyard_has_recyclable_card(
		board_state, source_is_player, include_special) if chosen == null else \
		GraveyardResolver.is_recyclable_card(
			board_state, source_is_player, chosen, include_special)
	if not has_candidate:
		return {"ok": false, "reason": &"invalid_choice"}
	if not GraveyardResolver.can_receive_recycled_card(board_state, side):
		return {"ok": false, "reason": &"no_space"}
	return {"ok": true, "reason": &""}


func _commit_recycle_gear(side: bool, attacker: TCGCardInstance,
		chosen_stance: Constants.Stance, source_is_player: bool,
		chosen: TCGCardInstance = null) -> Dictionary:
	var admission: Dictionary = validate_recycle_gear(
		side, attacker, chosen_stance, source_is_player, chosen)
	if not admission.ok:
		return admission
	if attacker.stance != chosen_stance:
		attacker.switch_stance(chosen_stance)
		board_state.mark_auras_dirty()
	attacker.commit_combat_turns()
	_resolve_recycle_gear(attacker, side, source_is_player, false, chosen)
	attacker.combat_turns_remaining -= 1
	_cleanup_dead_creatures()
	_state_revision += 1
	return {"ok": true, "reason": &"", "match_ended": _check_hp_death()}

## Runs the recycle for a "graveyard attack" and surfaces the returned card via recycle_resolved so
## the board/hand UI refreshes and logs it.
func _resolve_recycle_gear(attacker: TCGCardInstance, is_player: bool, source_is_player: bool, include_special: bool, chosen: TCGCardInstance = null) -> void:
	var results: Dictionary = GraveyardResolver.resolve_graveyard_recycle(board_state, is_player, source_is_player, include_special, chosen)
	recycle_resolved.emit(attacker, results)

## Restless Bones is paid from the live turn economy, including Recruit Skeleton's captured
## turn-start discount. It is a PLAY action, not an attack: the fresh body returns Sleeping and
## consumes no existing creature's combat turn.
func _recovery_impl_request_restless_bones(creature: TCGCardInstance) -> bool:
	if not is_player_turn or current_phase != Constants.TurnPhase.PLAY or not _waiting_for_player_combat:
		return false
	return _commit_restless_bones(true, creature)

## Side-explicit, mutation-free admission for the Restless Bones graveyard activation. Driver
## gates (_waiting_for_player_combat / awaiting_remote_play) remain with their input surfaces;
## match legality is shared by local, remote, and AI callers.
func validate_restless_bones(side: bool, creature: TCGCardInstance) -> Dictionary:
	if board_state == null or match_state != MatchState.IN_PROGRESS \
			or current_phase != Constants.TurnPhase.PLAY or is_player_turn != side:
		return {"ok": false}
	if creature == null or not board_state.get_graveyard(side).has(creature):
		return {"ok": false}
	if creature.definition == null or creature.controller_is_player != side \
			or creature.definition.card_class != Constants.CardClass.MINION \
			or not creature.has_intrinsic_keyword(&"RESTLESS_BONES"):
		return {"ok": false}
	var slot: int = board_state.get_first_empty_slot(side, Constants.BoardRow.FRONT)
	var cost: int = GraveyardResolver.restless_bones_cost(board_state, creature, side)
	if slot < 0 or cost > active_spawn_points:
		return {"ok": false}
	return {"ok": true, "card": creature, "cost": cost, "slot": slot}

## Revalidates immediately before the existing resolver transaction, then preserves its authored
## placement/reset behavior and the established SP, stats, spawn, activation, and revision order.
func _commit_restless_bones(side: bool, creature: TCGCardInstance) -> bool:
	var admission: Dictionary = validate_restless_bones(side, creature)
	if not admission.ok:
		return false
	var results: Dictionary = GraveyardResolver.resolve_restless_bones(
		board_state, side, creature, active_spawn_points)
	if results.get("targets_hit", []).is_empty():
		return false
	var cost: int = int(results.get("resurrect_cost", 0))
	board_state.consume_recruit_savings(creature, side, maxi(0, cost - 1))
	active_spawn_points -= cost
	stats.record_sp_spent(side, cost)
	_count_resurrections(results)
	var pos: Dictionary = board_state.find_card_position(creature)
	if not pos.is_empty():
		creature_spawned.emit(creature, pos["row"], pos["slot"])
	restless_bones_resolved.emit(creature, cost)
	_state_revision += 1
	return true

## Resolves a single direct-damage hit from one creature to the opponent player.
## Returns {"damage": int, "dead": bool}. The caller is responsible for looping
## over selected attackers and inserting delays between hits.
func request_resolve_single_direct_attack(attacker: TCGCardInstance) -> Dictionary:
	return _recovery_impl_single_direct_attack(attacker)

func _recovery_impl_single_direct_attack(attacker: TCGCardInstance) -> Dictionary:
	if not is_player_turn or current_phase != Constants.TurnPhase.PLAY:
		return {"damage": 0, "dead": false}
	if AuthoredActions.has_adjacent_heal(attacker) or board_state.has_face_blocker(false):
		return {"damage": 0, "dead": false}
	_waiting_for_player_combat = false
	_current_combat_creature = null
	attacker.commit_combat_turns()
	var damage: int = _resolve_direct_player_damage(attacker, false)
	attacker.combat_turns_remaining -= 1
	# The battle controller submits all selected arrows as one volley and performs
	# the terminal check after its loop. Returning early here used to discard every
	# selected swing after the first lethal one.
	return {"damage": damage, "dead": false}

## Player request: skip remaining combat actions.
func _recovery_impl_request_skip_combat() -> void:
	if not is_player_turn or current_phase != Constants.TurnPhase.PLAY:
		return
	_waiting_for_player_combat = false
	_current_combat_creature = null
	_execute_end_phase()

## Battle controller request: advance to END after all attacks and card actions are exhausted.
## Called in response to the player_all_attacks_resolved signal so the battle controller
## controls when phase advancement happens, not the attack resolution path.
func _recovery_impl_request_advance_to_end_phase() -> void:
	if current_phase != Constants.TurnPhase.PLAY:
		return
	_execute_end_phase()

# ---------------------------------------------------------------------------
# Remote opponent (LAN multiplayer) — ENDS at referee_force_win(); the AI/local combat helpers
# below it are NOT part of this section (see the next banner).
#
# The `false` side is driven by relayed, validated actions instead of the AI. Every method guards on
# remote_opponent + the opponent's turn + match state + the expected phase + the matching awaiting
# flag, so they are completely inert in single-player and reject out-of-turn / out-of-phase input.
# The bodies mirror the AI paths (_run_ai_play_phase / _run_ai_combat) and the player request_*
# paths, operating on the `false` side. The host resolves inst ids to instances before calling these
# (see the battle controller).
#
# THIS IS THE ENGINE'S AUTHORITATIVE INPUT SURFACE, NOT NETWORK CODE — the transport seam is
# `icons_tcg/scripts/net/net_match_bridge.gd`, which resolves wire ids to instances and then calls
# these. These guards deliberately live in the same class as the state they validate against
# (awaiting_remote_*, current_phase, is_player_turn, board_state); extracting them into an adapter
# was evaluated during the 0.6 refactor audit and REJECTED — it would reach back into ~10 private
# manager verbs (_do_spawn, _resolve_attack, _end_match, …) and split a network peer's input
# validation away from the state it checks, for ~200 lines. See docs/games/icons-tcg/networking.md.
# ---------------------------------------------------------------------------

## True while the side whose turn it is is remote-driven and the match is live. In 1v1 this is only
## the `false` opponent's turn (remote_opponent); in a tournament refereed match either seat's turn
## qualifies (remote_player_one covers the `true` seat). The local player-1 path (request_*) is
## never gated by this.
func _remote_turn_active() -> bool:
	if match_state != MatchState.IN_PROGRESS:
		return false
	return remote_player_one if is_player_turn else remote_opponent

## Remote opponent spawns a creature from its hand into the requested slot. Returns true on
## success. Mirrors request_spawn / the AI "spawn" action for the `false` side.
func apply_remote_spawn(hand_index: int, slot: int) -> bool:
	if not _remote_turn_active() or current_phase != Constants.TurnPhase.PLAY or not awaiting_remote_play:
		return false
	var side: bool = is_player_turn
	var candidate: Dictionary = PlayValidation.spawn(board_state, side, hand_index, active_spawn_points)
	if candidate.is_empty():
		return false
	return _do_spawn(candidate["card"], board_state.get_hand(side), hand_index, candidate["row"], slot, side)

## Remote Restless Bones purchase. The stable instance id resolves to the actual graveyard card on
## the host; the shared validator/commit then performs the same ownership, keyword, space, and
## live-SP checks as the local and AI paths.
func apply_remote_restless_bones(creature: TCGCardInstance) -> bool:
	if not _remote_turn_active() or current_phase != Constants.TurnPhase.PLAY or not awaiting_remote_play:
		return false
	return _commit_restless_bones(is_player_turn, creature)

## Explicit-side wrappers let the transport bind the authenticated sender seat before the shared
## admission/commit. Network actions require an exact graveyard identity; null never invokes the
## AI-only random fallback.
func apply_remote_conjure_minion(side: bool, attacker: TCGCardInstance,
		chosen_stance: Constants.Stance, source_is_player: bool,
		chosen: TCGCardInstance) -> bool:
	if side != is_player_turn or not _remote_turn_active() or not awaiting_remote_play or chosen == null:
		return false
	return bool(_commit_conjure_minion(
		side, attacker, chosen_stance, source_is_player, chosen).ok)


func apply_remote_recycle_gear(side: bool, attacker: TCGCardInstance,
		chosen_stance: Constants.Stance, source_is_player: bool,
		chosen: TCGCardInstance) -> bool:
	if side != is_player_turn or not _remote_turn_active() or not awaiting_remote_play or chosen == null:
		return false
	return bool(_commit_recycle_gear(
		side, attacker, chosen_stance, source_is_player, chosen).ok)


func apply_remote_launcher(side: bool, attacker: TCGCardInstance,
		chosen_stance: Constants.Stance, sacrifice: TCGCardInstance,
		target: TCGCardInstance) -> bool:
	if side != is_player_turn or not _remote_turn_active() or not awaiting_remote_play:
		return false
	return bool(_commit_launcher(side, attacker, chosen_stance, sacrifice, target).ok)


func apply_remote_empower_icon(side: bool, attacker: TCGCardInstance,
		chosen_stance: Constants.Stance, target: TCGCardInstance) -> bool:
	if side != is_player_turn or not _remote_turn_active() or not awaiting_remote_play:
		return false
	return bool(_commit_empower_icon(side, attacker, chosen_stance, target).ok)

## Remote player's paid draw request. The shared mutation rechecks SP, deck, hand cap, and turn.
func apply_remote_purchase_draw() -> bool:
	if not _remote_turn_active() or not awaiting_remote_play:
		return false
	return _purchase_draw(is_player_turn)

## Remote opponent equips a gear card from its hand onto a board creature. Mirrors
## request_equip_gear / the AI "equip" action for the `false` side.
func apply_remote_equip(hand_index: int, target_creature: TCGCardInstance) -> bool:
	if not _remote_turn_active() or current_phase != Constants.TurnPhase.PLAY or not awaiting_remote_play:
		return false
	var side: bool = is_player_turn
	var card: TCGCardInstance = PlayValidation.equip(board_state, side, hand_index, active_spawn_points, target_creature)
	return card != null and _do_equip(card, board_state.get_hand(side), hand_index, target_creature)

## Remote opponent plays a special card. `target` may be null for untargeted specials. Mirrors
## the AI "special" block for the `false` side.
## `aux` is an optional graveyard-choice payload (Regrowth instance / Necromancy or Grave Robbing Array)
## and defaults to null so an older peer still resolves with the automatic pick.
func apply_remote_special(hand_index: int, target: TCGCardInstance, aux: Variant = null) -> bool:
	if not _remote_turn_active() or current_phase != Constants.TurnPhase.PLAY or not awaiting_remote_play:
		return false
	var side: bool = is_player_turn
	var card: TCGCardInstance = PlayValidation.special(board_state, side, hand_index, active_spawn_points, target, aux)
	if card == null:
		return false
	_resolve_special_play(card, target, side, true, board_state.get_hand(side), hand_index, aux)
	return true

## Remote opponent ends its one-phase turn outright — no undefended-face auto-swing (that is
## apply_remote_skip_combat, which the remote client's End Turn relays; this bare form remains for
## the referee's "End Phase" admin verb, the turn-clock timeout, and older peers).
func apply_remote_end_play() -> bool:
	if not _remote_turn_active() or current_phase != Constants.TurnPhase.PLAY or not awaiting_remote_play:
		return false
	awaiting_remote_play = false
	_execute_end_phase()
	return true

## Remote opponent attacks a creature with the chosen stance. Mirrors request_attack for the
## `false` side (without the player-UI free-order re-prompt — the remote client drives ordering
## by submitting its next action).
func apply_remote_attack(attacker: TCGCardInstance, chosen_stance: Constants.Stance, target: TCGCardInstance, direction: int = 1) -> bool:
	if direction not in [-1, 1]: return false
	if not _remote_turn_active() or current_phase != Constants.TurnPhase.PLAY or not awaiting_remote_play:
		return false
	return bool(_commit_attack(is_player_turn, attacker, chosen_stance, target, false, direction).ok)

## Remote opponent flips an attacker's combat stance during planning, before committing the attack.
## Mirrors the host player's right-click-to-toggle-stance (card_battle_controller._toggle_stance),
## which mutates the authoritative creature's stance immediately so the orientation flip shows on
## every viewer's next snapshot. The chosen stance still rides with the eventual apply_remote_attack,
## so this is purely a live-preview sync. Returns true if the stance was applied.
func validate_stance(side: bool, attacker: TCGCardInstance, chosen_stance: Constants.Stance) -> Dictionary:
	if board_state == null:
		return {"ok": false, "reason": &"no_match"}
	if match_state != MatchState.IN_PROGRESS:
		return {"ok": false, "reason": &"match_inactive"}
	if current_phase != Constants.TurnPhase.PLAY:
		return {"ok": false, "reason": &"wrong_phase"}
	if is_player_turn != side:
		return {"ok": false, "reason": &"wrong_side"}
	if attacker == null or not board_state.get_all_creatures(side).has(attacker):
		return {"ok": false, "reason": &"attacker_not_owned"}
	if chosen_stance not in [Constants.Stance.ATTACK, Constants.Stance.DEFENSE]:
		return {"ok": false, "reason": &"invalid_stance"}
	if chosen_stance == attacker.stance:
		return {"ok": false, "reason": &"stance_unchanged"}
	# Mirror the local right-click gates rather than can_attack() alone: a burrowed creature answers
	# false to can_attack() while DEFENSE-stance UNTARGETABLE holds it down, yet the stance flip is exactly
	# how it surfaces — gating on can_attack() locked a remote client's burrower underground forever
	# (and blocked the sanctioned post-attack re-burrow). See CardBattleController's right-click
	# handler + _toggle_stance for the local twins of these two checks.
	if not attacker.can_attack() and not attacker.has_active_stance_keyword(&"UNTARGETABLE"):
		return {"ok": false, "reason": &"attacker_unavailable"}
	if attacker.has_acted_this_combat() and attacker.combat_turns_remaining <= 0 \
			and not (attacker.stance == Constants.Stance.ATTACK and AIBurrowPlanner.can_release_burrow(attacker)):
		return {"ok": false, "reason": &"actions_exhausted"}
	return {"ok": true, "reason": &""}

## Authoritative stance mutation used by local UI and remote dispatch alike.
func _recovery_impl_request_stance(side: bool, attacker: TCGCardInstance, chosen_stance: Constants.Stance) -> Dictionary:
	var admission: Dictionary = validate_stance(side, attacker, chosen_stance)
	if not admission.ok:
		return admission
	attacker.switch_stance(chosen_stance)
	# Mirrors the local CardBattleController._toggle_stance path: a flip made AFTER the creature has
	# swung re-derives its remaining sub-turns against the new stance, so the host's authoritative
	# count matches what the guest was shown. Turns already spent stay spent — a re-burrowing
	# creature dives with whatever its gates above let through, exactly as the local toggle does.
	attacker.recommit_combat_turns_for_stance()
	board_state.mark_auras_dirty()
	_state_revision += 1
	return {"ok": true, "reason": &""}

func apply_remote_stance(attacker: TCGCardInstance, chosen_stance: Constants.Stance) -> bool:
	if not _remote_turn_active() or current_phase != Constants.TurnPhase.PLAY or not awaiting_remote_play:
		return false
	return bool(request_stance(is_player_turn, attacker, chosen_stance).ok)

## Remote opponent makes a direct attack against player 1 (the host). Only legal when the
## attacker has no valid creature targets (front-row-first rule). Mirrors
## request_resolve_single_direct_attack for the `false` side. Returns {"damage": int, "dead": bool}.
func apply_remote_direct_attack(attacker: TCGCardInstance) -> Dictionary:
	if not _remote_turn_active() or current_phase != Constants.TurnPhase.PLAY or not awaiting_remote_play:
		return {"damage": 0, "dead": false}
	var side: bool = is_player_turn
	if attacker == null or not attacker.can_attack() or not board_state.get_all_creatures(side).has(attacker):
		return {"damage": 0, "dead": false}
	if AuthoredActions.has_adjacent_heal(attacker) or board_state.has_face_blocker(not side):
		return {"damage": 0, "dead": false}
	attacker.commit_combat_turns()
	# The attacking side strikes the OTHER side's face.
	var damage: int = _resolve_direct_player_damage(attacker, not side)
	attacker.combat_turns_remaining -= 1
	var dead: bool = _check_hp_death()
	return {"damage": damage, "dead": dead}

## Remote opponent ends its one-phase turn, spending any owed undefended-face swings first — the
## verb the remote client's End Turn relays (the wire name predates the PLAY/COMBAT collapse).
func apply_remote_skip_combat() -> bool:
	if not _remote_turn_active() or current_phase != Constants.TurnPhase.PLAY or not awaiting_remote_play:
		return false
	# Cleared exactly as apply_remote_end_play clears it — this verb ends the same one-phase turn
	# (it is what the remote client's End Turn relays), it just spends the owed face swings first.
	awaiting_remote_play = false
	awaiting_remote_combat = false
	# Mirror the host's own End-Combat behaviour: when the enemy has no face blocker, the remote side's
	# still-able creatures spend their remaining attacks on the undefended face before the phase
	# ends. Reuses the same authoritative resolver (and its direct_damage_dealt → snapshot/tracer
	# relay) as the timeout path in force_end_turn. Bail early if the match concluded mid-resolution.
	if _auto_attack_undefended_player(is_player_turn):
		return true
	_execute_end_phase()
	return true

## LAN TOURNAMENT referee: the leader's "End Phase" admin button ends the remote side's PLAY
## phase and turn without auto-attacking. apply_remote_end_play() validates that a remote turn is
## pending. The separate force_end_turn() path spends available undefended-face attacks first.
func referee_end_phase() -> void:
	if match_state != MatchState.IN_PROGRESS:
		return
	if current_phase == Constants.TurnPhase.PLAY:
		apply_remote_end_play()

## Concessions resolve through the same HP-loss rule as combat. First lethal resolution wins,
## including when a disconnect or referee request arrives after the match has already concluded.
func _recovery_impl_concede(losing_side: bool, cause: String = "forfeit") -> void:
	if match_state != MatchState.IN_PROGRESS:
		return
	# A lethal effect may have fixed the defeated side before its deferred end check runs. Settle
	# that existing lethal first so a simultaneous Leave/disconnect cannot zero the winner's HP or
	# replace the original cause with an administrative concession.
	if _check_hp_death():
		return
	board_state.set_hp(losing_side, 0)
	_check_hp_death(cause)

## The referee records a concession for the losing seat, preserving the HP-based end state.
func referee_force_win(player_one_wins: bool) -> void:
	concede(not player_one_wins, "referee")

# ---------------------------------------------------------------------------
# Local combat flow + AI combat — the LOCAL player's free-order re-prompt and the AI's whole combat
# turn (target/stance/heal/cleanse/research picks). Nothing below is remote-driven; it sat under the
# LAN banner above purely by accident of ordering, which made the remote section look ~3x its real
# size to anyone skimming section headers.
# ---------------------------------------------------------------------------

## Resumes player combat after an attack resolves. No ordering is enforced.
## If the last attacker still has turns, it is re-offered (the player may switch freely).
## Otherwise any remaining attacker can go next.
func _resume_free_order_combat(last_attacker: TCGCardInstance) -> void:
	# If last attacker still has turns, re-offer it — battle controller re-selects it and
	# keeps all other attackers highlighted yellow so the player can switch freely.
	if last_attacker.is_alive() and last_attacker.can_attack():
		var targets: Array[TCGCardInstance] = board_state.get_valid_targets(last_attacker, true)
		_waiting_for_player_combat = true
		_current_combat_creature = null
		if targets.is_empty():
			player_direct_attacks_pending.emit(_get_all_remaining_attackers())
			return
		player_combat_action_needed.emit(last_attacker, targets)
		return

	# Last attacker is done — check for any remaining attackers
	var remaining: Array[TCGCardInstance] = _get_all_remaining_attackers()
	if remaining.is_empty():
		# Out of attackers, but NOT out of turn: the phase stays open so the player can keep
		# spawning, equipping and casting, and so a body spawned from here can still swing. The
		# gate therefore stays armed and only request_end_play_phase() closes it.
		_waiting_for_player_combat = true
		_current_combat_creature = null
		player_all_attacks_resolved.emit()
		return

	# Find any remaining attacker with creature targets
	for attacker: TCGCardInstance in remaining:
		var targets: Array[TCGCardInstance] = board_state.get_valid_targets(attacker, true)
		if not targets.is_empty():
			_waiting_for_player_combat = true
			_current_combat_creature = null
			player_combat_action_needed.emit(attacker, targets)
			return

	# No creature targets for any remaining attacker — pause for arrow preview
	_waiting_for_player_combat = true
	_current_combat_creature = null
	player_direct_attacks_pending.emit(remaining)

## Returns all player creatures that can still attack this combat phase.
func _get_all_remaining_attackers() -> Array[TCGCardInstance]:
	var result: Array[TCGCardInstance] = []
	for creature: TCGCardInstance in board_state.get_all_creatures(true):
		# can_act_in_combat() (not can_attack()) so a board of only burrowed creatures still gets a
		# combat phase — the player can surface them to ATTACK stance and strike. Without this the
		# phase is skipped because a burrowed creature returns false from can_attack().
		if creature.can_act_in_combat():
			result.append(creature)
	return result

## Runs AI combat — fully automated, using ai_controller.decide_combat_action().
##
## The loop gate is can_act_in_combat(), not can_attack(), so UNTARGETABLE creatures are considered:
## a burrowed creature answers false to can_attack() and used to be skipped outright, which is
## why an AI Scraphopper (spawned in DEFENSE stance like every creature) stayed underground for
## whole matches. It now surfaces when AIBurrowPlanner says the risk is worth it, and dives back
## under with its spare combat sub-turns.
## Runs the AI's combat phase for `side`. Defaults to `false` — the opponent seat, the only seat a
## shipped match runs the AI on — so every existing call is unchanged. The headless AI-vs-AI
## simulator passes `true` to drive the player seat with the same loop.
func _run_ai_combat(attackers: Array[TCGCardInstance], side: bool = false) -> void:
	var generation: int = _match_generation
	var turn: int = current_turn
	await _await_action_gate(generation)
	if not _ai_turn_is_current(generation, turn, side):
		return
	var controller: AIController = _controller_for_side(side)
	for attacker: TCGCardInstance in attackers:
		# Per-activation burrow bookkeeping: `surfaced` stops the creature from surfacing twice in
		# one phase. Without it a creature that dives back under would answer true to
		# can_surface_to_attack() again and the loop would surface/dive forever.
		var surfaced: bool = false
		while attacker.can_act_in_combat():
			# TUTORIAL: park between swings while a tutorial popup is up (no-op without a gate).
			await _await_action_gate(generation)
			await _await_ai_frame_budget()
			await _await_action_gate(generation)
			if not _ai_turn_is_current(generation, turn, side):
				return
			# Only a stance-gated UNTARGETABLE is holding this creature back (can_surface_to_attack()).
			if not attacker.can_attack():
				if surfaced or not controller.should_surface_from_burrow(attacker):
					break  # Stays underground this phase — untargetable, but contributes nothing.
				attacker.switch_stance(Constants.Stance.ATTACK)
				board_state.mark_auras_dirty()
				creature_stance_changed.emit(attacker, attacker.stance)
				surfaced = true
				if not attacker.can_attack():
					break  # Surfacing didn't free it (non-stance UNTARGETABLE) — never spin on it.
				continue

			# Attack, then dive: a surfaced creature that has already swung spends its remaining
			# combat sub-turns going back underground rather than swinging again. This is the whole
			# point of a multi-attack burrower (Scraphopper hits at speed 2 in ATTACK stance via
			# Fury): one hit lands, then the untargetable shell is back up before the player's turn.
			# The planner keeps it up instead when it can kill something, or when it is an
			# expendable body the AI is deliberately trading away. Not gated on `surfaced` — a
			# creature left standing in ATTACK stance from an earlier turn must be able to dive too,
			# otherwise its first surfacing would strand it above ground for the rest of the match.
			if attacker.stance == Constants.Stance.ATTACK \
					and attacker.has_acted_this_combat() \
					and attacker.combat_turns_remaining > 0 \
					and AIBurrowPlanner.can_release_burrow(attacker) \
					and controller.should_reburrow(attacker):
				attacker.switch_stance(Constants.Stance.DEFENSE)
				board_state.mark_auras_dirty()
				creature_stance_changed.emit(attacker, attacker.stance)
				break

			# Giant Skeleton turns a friendly Skeleton into overhealth from DEF stance. Freshly
			# Restless-respawned bodies are Sleeping and therefore ideal fuel; _handle_creature_death
			# also pays a live Bonehunter its corpse trigger, completing the intended engine loop.
			var cannibalize_ability: CardAbility = attacker.definition.defense_ability
			if cannibalize_ability != null and cannibalize_ability.keyword == &"CANNIBALIZE":
				var cannibalize_target: TCGCardInstance = _ai_select_cannibalize_target(attacker, side)
				if cannibalize_target != null:
					attacker.switch_stance(Constants.Stance.DEFENSE)
					board_state.mark_auras_dirty()
					attacker.commit_combat_turns()
					_resolve_attack(attacker, cannibalize_target)
					attacker.combat_turns_remaining -= 1
					_cleanup_dead_creatures()
					if _check_hp_death():
						return
					continue

			# RAISE_DEAD: "attack the graveyard" — spend this combat action to raise a random minion
			# from either graveyard. Prefer the player's graveyard, fall back to its own.
			# Self-limits as the graveyards empty.
			if attacker.has_intrinsic_keyword(&"RAISE_DEAD") and GraveyardResolver.can_conjure_from_graveyard(board_state, side, active_spawn_points):
				if ai_action_delay > 0.0 and is_inside_tree():
					await get_tree().create_timer(ai_action_delay).timeout
					await _await_action_gate(generation)
					if not _ai_turn_is_current(generation, turn, side):
						return
				# Prefer the opponent's graveyard, fall back to its own. Written as an explicit
				# side pick rather than reusing the presence bool as an index — those only
				# coincide when `side` is false.
				var conjure_pref: bool = not side
				var ai_source_is_player: bool = conjure_pref \
					if GraveyardResolver.graveyard_has_conjurable_creature(board_state, conjure_pref, active_spawn_points) else side
				var conjure_result: Dictionary = _commit_conjure_minion(
					side, attacker, attacker.stance, ai_source_is_player)
				if conjure_result.ok and conjure_result.match_ended:
					return
				if conjure_result.ok:
					continue

			# EMPOWER_ICON (compatibility Tutelage): a carrier spends its action permanently empowering a friendly Icon
			# rather than attacking. It prefers research whenever a valid Icon exists (snowballing the
			# Icons toward their overpowered late game); with no Icon to empower it falls through to a
			# normal attack below. Switch to ATTACK stance so the AMPLIFY attack ability is active.
			var ai_research_ab: CardAbility = attacker.definition.attack_ability
			if ai_research_ab != null and ai_research_ab.keyword == &"EMPOWER_ICON":
				var research_target: TCGCardInstance = _best_research_target(attacker)
				if research_target != null:
					if ai_action_delay > 0.0 and is_inside_tree():
						await get_tree().create_timer(ai_action_delay).timeout
						await _await_action_gate(generation)
						if not _ai_turn_is_current(generation, turn, side):
							return
					var amplify_result: Dictionary = _commit_empower_icon(
						side, attacker, Constants.Stance.ATTACK, research_target)
					if amplify_result.ok and amplify_result.match_ended:
						return
					if amplify_result.ok:
						continue

			if AuthoredActions.has_forward_command(attacker, Constants.Stance.ATTACK):
				if AuthoredActions.can_command(attacker, board_state) and AuthoredActions.command_value(attacker, board_state) > 0.0:
					var commanded: Dictionary = _commit_attack(side, attacker, Constants.Stance.ATTACK, attacker, false)
					if commanded.ok and commanded.match_ended: return
					if commanded.ok: continue
				# A rejected order must not re-enter ordinary self-target scoring and heal enemies.
				break

			# The Medic's weapon can change a friendly area heal into an enemy attack.
			# Select its planned stance before collecting that action's legal target scope.
			if AuthoredActions.is_adjacent_healer(attacker):
				var planned_stance: Constants.Stance = controller._choose_stance(attacker)
				if attacker.stance != planned_stance:
					attacker.switch_stance(planned_stance)
					board_state.mark_auras_dirty()

			var targets: Array[TCGCardInstance] = board_state.get_valid_targets(attacker, side)
			if targets.is_empty():
				# HEAL element: with no enemies to hit, heal the most-injured Living ally
				# instead of "attacking" the player face with a heal. Checked against the CURRENT
				# stance's element, before the face-swing stance flip below can change it.
				if attacker.get_active_element() == Constants.ElementType.HEAL:
					attacker.commit_combat_turns()
					var best_heal_target: TCGCardInstance = _best_heal_ally(attacker)
					if best_heal_target != null:
						_resolve_attack(attacker, best_heal_target)
						attacker.combat_turns_remaining -= 1
						_cleanup_dead_creatures()
						if _check_hp_death():
							return
						if ai_action_delay > 0.0 and is_inside_tree():
							await get_tree().create_timer(ai_action_delay).timeout
							await _await_action_gate(generation)
							if not _ai_turn_is_current(generation, turn, side):
								return
						continue

				if AuthoredActions.has_adjacent_heal(attacker):
					break  # No adjacent beneficiary: do not turn an area heal into face damage.

				# RECYCLE / REUSE: with no enemies to hit, return a card from a graveyard to hand (a
				# recycler's utility action) instead of poking the player's face. Prefer the player's
				# graveyard, fall back to its own. Self-limits as graveyards empty / its hand fills.
				if attacker.has_intrinsic_keyword(&"RECYCLE"):
					var ai_inc_special: bool = false
					if GraveyardResolver.can_receive_recycled_card(board_state, side) \
							and GraveyardResolver.can_recycle_from_graveyard(board_state, ai_inc_special):
						# Prefer the opponent's graveyard, fall back to its own — same explicit
						# side pick as the RAISE_DEAD branch above.
						var recycle_pref: bool = not side
						var recycle_src_is_player: bool = recycle_pref \
							if GraveyardResolver.graveyard_has_recyclable_card(board_state, recycle_pref, ai_inc_special) else side
						var recycle_result: Dictionary = _commit_recycle_gear(
							side, attacker, attacker.stance, recycle_src_is_player)
						if recycle_result.ok and recycle_result.match_ended:
							return
						if not recycle_result.ok:
							break
						if ai_action_delay > 0.0 and is_inside_tree():
							await get_tree().create_timer(ai_action_delay).timeout
							await _await_action_gate(generation)
							if not _ai_turn_is_current(generation, turn, side):
								return
						continue


				# No target usually means an open face, unless another targetable body still screens it
				# under the row rule. Protected creatures never block the identity square.
				if board_state.has_face_blocker(not side):
					break

				# Face attacks use ATTACK stance when that stance is available, including its speed budget.

				if attacker.stance != Constants.Stance.ATTACK \
						and attacker.get_element_for_stance(Constants.Stance.ATTACK) != Constants.ElementType.HEAL:
					attacker.switch_stance(Constants.Stance.ATTACK)
					board_state.mark_auras_dirty()
					creature_stance_changed.emit(attacker, attacker.stance)
				attacker.commit_combat_turns()

				_resolve_direct_player_damage(attacker, not side)
				attacker.combat_turns_remaining -= 1
				if ai_action_delay > 0.0 and is_inside_tree():
					await get_tree().create_timer(ai_action_delay).timeout
					await _await_action_gate(generation)
					if not _ai_turn_is_current(generation, turn, side):
						return
				continue

			if ai_action_delay > 0.0 and is_inside_tree():
				await get_tree().create_timer(ai_action_delay).timeout
				await _await_action_gate(generation)
				if not _ai_turn_is_current(generation, turn, side):
					return

			# AI decides stance + target via personality-driven logic
			var decision: Dictionary = controller.decide_combat_action(attacker, targets)
			var chosen_stance: Constants.Stance = decision.get("stance", Constants.Stance.ATTACK)
			var target: TCGCardInstance = decision.get("target", targets[0])
			if target == null:
				target = targets[0]

			# Only a REAL stance change can alter a stance-gated aura; re-committing the stance the
			# creature already holds must not invalidate the aura caches, or every AI attack forces
			# the O(creatures²) refresh_all_auras() recompute — the exact per-attack cost the dirty
			# flag exists to avoid (see TCGBoardState.mark_auras_dirty).
			if attacker.stance != chosen_stance:
				attacker.switch_stance(chosen_stance)
				board_state.mark_auras_dirty()

			attacker.commit_combat_turns()

			# HEAL element: a heal "attack" heals Living, damages Undead through shields, and
			# no-ops on Mech (per HealEffMatrix). Redirect to a constructive target — an injured
			# Living ally or an enemy Undead — and never heal the player's creatures.
			if attacker.get_active_element() == Constants.ElementType.HEAL:
				target = _choose_heal_element_target(attacker, targets, target)
				if target == null:
					# Nothing worth healing or damaging — hold rather than heal an enemy.
					attacker.combat_turns_remaining -= 1
					continue

			# LAUNCHER: AI checks whether to fire a launch attack instead of a normal attack
			if attacker.has_intrinsic_keyword(&"LAUNCHER"):
				var friendly_board: Array[TCGCardInstance] = board_state.get_all_creatures(side)
				var candidates: Dictionary = _get_launch_candidates(attacker, friendly_board)
				var enemy_board: Array[TCGCardInstance] = board_state.get_all_creatures(not side)
				if _ai_should_launch(attacker, candidates, enemy_board):
					var sacrifice: TCGCardInstance = _ai_select_launch_target(candidates)
					if sacrifice != null:
						var launch_result: Dictionary = _commit_launcher(
							side, attacker, chosen_stance, sacrifice, target)
						if launch_result.ok and launch_result.match_ended:
							return
						if launch_result.ok:
							# Re-check can_attack(): recoil is a partial sub-turn tax, so a sufficiently
							# fast launcher may still have an authored follow-up action.
							continue

			# Counterplay is checked in the real stance, after heal/launcher alternatives. Returning
			# null is an explicit hold: do not fall back to targets[0] or turn it into a face hit.
			if controller.features.counterplay:
				board_state.refresh_all_auras()
				target = controller.counterplay_target(attacker, targets, target)
				if target == null:
					# Try fighting while braced before giving up. Use the real stance/shield-ratio
					# transition and reprice remaining speed, never conjure shields or extra swings.
					if attacker.stance != Constants.Stance.DEFENSE:
						attacker.switch_stance(Constants.Stance.DEFENSE)
						attacker.recommit_combat_turns_for_stance()
						board_state.mark_auras_dirty()
						creature_stance_changed.emit(attacker, attacker.stance)
						board_state.refresh_all_auras()
						if attacker.can_attack() and attacker.get_active_element() != Constants.ElementType.HEAL:
							targets = board_state.get_valid_targets(attacker, side)
							if not targets.is_empty():
								target = controller.counterplay_target(attacker, targets,
									controller._choose_target(attacker, targets, attacker.stance))
					if target == null:
						break
			# Ordinary AI swings use the same side-explicit admission and commit path as local and
			# remote input. Specialized activations above retain their dedicated resolvers.
			var attack_result: Dictionary = _commit_attack(side, attacker, attacker.stance, target, false, preload("res://icons_tcg/scripts/effects/area_geometry.gd").best_direction(board_state, attacker, target))
			if not attack_result.ok:
				break
			if attack_result.match_ended:
				return

	# AoE-threat awareness (feature "aoe_threat"): with the side's attacks fully spent, bodies left
	# in ATTACK stance brace back to DEFENSE when the opponent still holds a one-turn AoE volley
	# that would kill them. See _brace_against_aoe.
	if not _ai_turn_is_current(generation, turn, side):
		return
	_brace_against_aoe(side, controller)

	_execute_end_phase()


## Post-combat stance brace against the opponent's saved-up AoE volley (see AIThreatModel).
##
## The scenario this answers: some decks can legally fire three or four whole-board AoE specials in
## a single turn (1 SP each against the 4-point pool), and the board that volley erases is exactly
## the one the AI used to present — every body left in ATTACK stance after its swings, with no
## defense-ability shield up. The engine explicitly supports flipping stance after the swings are
## spent (recommit_combat_turns_for_stance re-derives the remainder, so a fully-spent body flips
## for free), and the burrowers' attack-then-dive pattern already exercises it; this extends the
## same idea to ordinary bodies when the modeled incoming burst says the shell is worth raising.
##
## Deliberately narrow: only creatures the burst would actually KILL as they stand, only when
## DEFENSE stance raises their shield, never burrow carriers (their planner owns their stance),
## never expendables (they are being traded away), never bodies that are untargetable anyway, and
## never carriers whose ATTACK ability is a standing effect (auras / the SP_DRAIN tax) that bracing
## would switch off.
func _brace_against_aoe(side: bool, controller: AIController) -> void:
	if controller == null or controller.features == null or not controller.features.aoe_threat:
		return
	var burst: Dictionary = AIThreatModel.incoming_aoe_burst(board_state, side)
	if not AIThreatModel.burst_is_live(burst):
		return
	var burst_damage: int = int(burst.get("burst_damage", 0))
	for creature: TCGCardInstance in board_state.get_all_creatures(side):
		if creature == null or not creature.is_alive():
			continue
		if creature.stance != Constants.Stance.ATTACK:
			continue
		if AIBurrowPlanner.can_release_burrow(creature):
			continue
		if AIBurrowPlanner.is_expendable(creature, board_state, controller.current_mode):
			continue
		# Already unhittable (stealth / untargetable): the sweep can't reach it, and the stealth
		# may itself be stance-gated — bracing could only EXPOSE it.
		if not creature.can_be_targeted_by(not side):
			continue
		if AIThreatModel.has_attack_stance_standing_effect(creature):
			continue
		# Brace only when it buys something: the volley kills the body as it stands, and DEFENSE
		# stance actually raises its shield.
		if burst_damage < creature.current_hp + creature.current_shield:
			continue
		if creature.get_shield_in_stance(Constants.Stance.DEFENSE) \
				<= creature.get_shield_in_stance(Constants.Stance.ATTACK):
			continue
		creature.switch_stance(Constants.Stance.DEFENSE)
		creature.recommit_combat_turns_for_stance()
		board_state.mark_auras_dirty()
		creature_stance_changed.emit(creature, creature.stance)

## Returns the most-injured friendly creature that a HEAL would actually heal, including the caster.
## HEAL helps only Living creatures (the matrix damages Undead and no-ops on Mech), so
## Undead/Mech allies are skipped. Returns null when no ally would benefit from a heal.
func _best_heal_ally(attacker: TCGCardInstance) -> TCGCardInstance:
	var best: TCGCardInstance = null
	var most_missing: int = 0
	for ally: TCGCardInstance in AuthoredActions.friendly_heal_targets(attacker, board_state):
		if not ally.is_alive():
			continue
		if ally != attacker and not ally.is_targetable_by(attacker.controller_is_player):
			continue  # spawn-protected / UNTARGETABLE allies can't receive a heal-attack
		if Constants.resolve_heal_multiplier("heal", ally.get_effective_living_type()) <= 0.0:
			continue
		var missing: int = ally.max_hp - ally.current_hp
		if missing > most_missing:
			most_missing = missing
			best = ally
	return best

## The friendly body carrying the most element stacks, or null when the side is clean. The CLEANSE
## twin of _best_heal_ally: same eligibility rules (alive, not the attacker, targetable), ranked by
## total stacks rather than by missing HP.
##
## Ties break toward the body with the most stacks of a single element, since a cleanse strips
## whole elements in dictionary order and a concentrated pile is more likely to be fully cleared.
func _best_cleanse_ally(attacker: TCGCardInstance) -> TCGCardInstance:
	var best: TCGCardInstance = null
	var most_stacks: int = 0
	for ally: TCGCardInstance in board_state.get_all_creatures(attacker.controller_is_player):
		if ally == attacker or not ally.is_alive():
			continue
		if not ally.is_targetable_by(false):
			continue
		var total: int = 0
		for amount: int in ally.element_stacks.values():
			total += amount
		if total > most_stacks:
			most_stacks = total
			best = ally
	return best

## Picks the smartest target for a HEAL-element attacker, or null if it should hold.
## A heal "attack" heals Living, deals true damage to Undead, and does nothing to Mech, so
## the AI never wastes a heal on the player's Living/Mech creatures (which would help them).
## Priority: badly hurt Living ally (>=50% missing HP) > damage an enemy Undead > top off any
## injured ally > do nothing.
func _choose_heal_element_target(
	attacker: TCGCardInstance,
	enemy_targets: Array[TCGCardInstance],
	preferred_enemy: TCGCardInstance
) -> TCGCardInstance:
	# CLEANSE borrows this chooser (its ability carries the HEAL element to reach friendly bodies),
	# but it wants the OPPOSITE of what a heal wants, on both axes:
	#
	#   • it should never aim at an ENEMY. A heal "attack" on an undead is real damage, so the arms
	#     below rightly hunt one — but _resolve_cleanse strips the TARGET's element stacks, and the
	#     stacks on an enemy are the CASTER's own burn, frost, poison and storm. Cleansing an enemy
	#     is pure self-harm and deals no damage either, since the CLEANSE branch in _resolve_attack
	#     intercepts before the damage and heal arms.
	#   • among allies it should pick the most STACKED body, not the most WOUNDED one. A healthy
	#     ally drowning in burn is exactly the target a cleanse exists for, and it is invisible to
	#     the missing-HP comparison below.
	if AuthoredActions.has_adjacent_heal(attacker):
		return _best_heal_ally(attacker)

	var cleanse_ability: CardAbility = attacker.get_active_ability()
	if cleanse_ability != null and cleanse_ability.keyword == &"CLEANSE":
		var stacked: TCGCardInstance = _best_cleanse_ally(attacker)
		if stacked != null:
			return stacked
		# Nothing stacked to clean: fall back to a friendly body so the swing is a harmless no-op
		# rather than a gift, and never to an enemy.
		return _best_heal_ally(attacker)

	var best_ally: TCGCardInstance = _best_heal_ally(attacker)
	var most_missing: int = 0
	if best_ally != null:
		most_missing = best_ally.max_hp - best_ally.current_hp

	# An enemy is only worth a HEAL hit if it would take damage (Undead). Honour the
	# personality-chosen target when it qualifies, otherwise find any undead in range.
	var damageable_enemy: TCGCardInstance = null
	if preferred_enemy != null and preferred_enemy.is_alive() \
			and Constants.resolve_heal_multiplier("heal", preferred_enemy.get_effective_living_type()) < 0.0:
		damageable_enemy = preferred_enemy
	else:
		for enemy: TCGCardInstance in enemy_targets:
			if enemy.is_alive() and Constants.resolve_heal_multiplier("heal", enemy.get_effective_living_type()) < 0.0:
				damageable_enemy = enemy
				break

	# A badly hurt ally outranks chip damage on an undead.
	if best_ally != null and most_missing * 2 >= best_ally.max_hp:
		return best_ally
	if damageable_enemy != null:
		return damageable_enemy
	# No undead to punish — top off an injured ally rather than heal the enemy.
	if best_ally != null:
		return best_ally
	return null

## Picks the best friendly Icon for a compatibility EMPOWER_ICON carrier to empower, or null if
## none. Non-Icon allies and the carrier itself are
## skipped, as are sleeping / UNTARGETABLE Icons (can't be aimed at). Among eligible Icons it favours
## the biggest current investment (effective attack + current HP) so buffs pile onto the snowballing
## threat rather than being scattered.
func _best_research_target(attacker: TCGCardInstance) -> TCGCardInstance:
	var best: TCGCardInstance = null
	var best_score: int = -1
	for ally: TCGCardInstance in board_state.get_all_creatures(attacker.controller_is_player):
		if ally == attacker or not ally.is_alive():
			continue
		if ally.definition.card_class != Constants.CardClass.ICON:
			continue
		if not ally.is_targetable_by(false):
			continue
		var score: int = ally.get_effective_attack() + ally.current_hp
		if score > best_score:
			best_score = score
			best = ally
	return best

# ---------------------------------------------------------------------------
# Attack resolution
# ---------------------------------------------------------------------------

## RNG-free direct-hit prediction; random dodge/procs are not committed here.
## The AI uses the same deterministic outcome through its combat-scoring adapter.
func preview_attack(attacker: TCGCardInstance, target: TCGCardInstance, include_returns: bool = true) -> AttackPreview:
	var outcome: Dictionary = preload("res://icons_tcg/scripts/effects/attack_outcome.gd").predict(attacker, target, board_state)
	var preview: AttackPreview = _make_preview(outcome["element"], outcome["is_heal"],
		outcome["immune"], outcome["damage"], outcome["dealt"], outcome["resisted"],
		outcome["kills"], outcome["overkill"])
	preview.heals_enemy = outcome["heals_enemy"]
	if include_returns and outcome["allows_returns"]:
		_add_return_attack_preview(preview, attacker, target)
	return preview

## Return components keep their own damage identity and probability. Chances include
## the outgoing hit landing; PARRY also requires a surviving defender and counter hit.
## On-hit stat/proc changes are outside this deterministic direct-hit preview.
func _add_return_attack_preview(preview: AttackPreview, attacker: TCGCardInstance,
		target: TCGCardInstance) -> void:
	if preview == null or attacker == null or target == null \
			or attacker.get_active_attack_type() != Constants.AttackType.MELEE:
		return
	var hit_chance: float = 1.0 - target.get_dodge_chance()
	var parry_chance: float = 0.0
	var lethal_counter: bool = false
	var counter_pools: Dictionary = preload("res://icons_tcg/scripts/effects/attack_outcome.gd").pools(attacker)
	var parry: CardAbility = target.find_active_ability_with_keyword(&"PARRY")
	if parry != null and not preview.kills:
		var counter: Dictionary = preload("res://icons_tcg/scripts/effects/attack_outcome.gd").predict(target, attacker, board_state)
		counter_pools = counter["pools"]
		parry_chance = clampf(float(parry.get_keyword_pct(100)) / 100.0, 0.0, 1.0) \
			* (1.0 - attacker.get_dodge_chance())
		lethal_counter = counter.kills
		if not counter.is_heal:
			preview.add_return_component("parry", counter.damage, roundi(100.0 * hit_chance * parry_chance),
				counter.element, int(target.get_active_attack_type()))
	var ward: CardAbility = target.find_active_ability_with_keyword(&"PIP_MELEE")
	if ward == null:
		return
	# The ward runs after PARRY and only while its attacker is still alive.
	var ward_pip_survival: float = 1.0 - parry_chance if lethal_counter else 1.0
	var ward_chance: int = roundi(100.0 * hit_chance * (1.0 - parry_chance if lethal_counter else 1.0))
	if ward.get_keyword_count(0) > 0:
		var returned: Dictionary = attacker.resolve_incoming_damage(ward.element, ward.get_keyword_count(0),
			ward.attack_type == Constants.AttackType.MELEE, ward.attack_type)
		var ward_damage: int = int(returned.get("damage", 0))
		var projection = preload("res://icons_tcg/scripts/effects/attack_outcome.gd")
		var without_counter: Dictionary = projection.project_heal(attacker, int(returned.get("heal", 0)))
		var with_counter: Dictionary = projection.project_heal(attacker, int(returned.get("heal", 0)), counter_pools)
		without_counter = projection.project_damage(attacker, ward_damage, without_counter)
		with_counter = projection.project_damage(attacker, ward_damage, with_counter)
		ward_pip_survival = (1.0 - parry_chance) * (1.0 if int(without_counter["pools"]["hp"]) > 0 else 0.0)
		if not lethal_counter:
			ward_pip_survival += parry_chance * (1.0 if int(with_counter["pools"]["hp"]) > 0 else 0.0)
		ward_damage = int(without_counter["damage"])
		preview.add_return_component("ward", ward_damage, ward_chance, ward.element, int(ward.attack_type))
	if ward.element in Constants.STACKING_ELEMENTS and not attacker.is_immune_to_element_stacks(ward.element):
		preview.return_pip_element = int(ward.element)
		preview.return_pip_count = maxi(1, ward.stack_count)
		preview.return_pip_chance = roundi(100.0 * hit_chance * ward_pip_survival)
		preview.return_pip_attack_type = int(ward.attack_type)

## Builds an AttackPreview (positional field assignment helper for preview_attack).
static func _make_preview(
	element: Constants.ElementType,
	is_heal: bool,
	immune: bool,
	damage: int,
	dealt: int,
	resisted: int,
	kills: bool,
	overkill: int
) -> AttackPreview:
	var preview: AttackPreview = AttackPreview.new()
	preview.element = element
	preview.is_heal = is_heal
	preview.immune = immune
	preview.damage = damage
	preview.dealt = dealt
	preview.resisted = resisted
	preview.kills = kills
	preview.overkill = overkill
	return preview

## Resolves a single attack from attacker to target following the keyword pipeline.
## Pipeline: committed-attack effects → DODGE → base damage → UNDEAD_BANE → BOUNTY_HUNTER →
##   ROTBORN → undead phys resist → take_damage → elements → LIFESTEAL →
##   PARRY → PIP_MELEE → kill/LOOT/momentum
## bonus_damage is added at step 3 for LAUNCHER launch attacks (sacrifice HP contribution).
func _resolve_attack(attacker: TCGCardInstance, target: TCGCardInstance, bonus_damage: int = 0, is_counter: bool = false, direction: int = 1, allow_command: bool = true) -> void:
	board_state.bind_card(attacker)
	board_state.bind_card(target)
	# Every damage number below is computed from effective stats, so the aura caches must be current
	# before the first read. This is also the single point that covers the stance flips made
	# immediately before an attack (11 switch_stance call sites feed this function), since a
	# stance change can add or remove a stance-gated aura on the whole side.
	board_state.refresh_all_auras()

	if allow_command and not is_counter and AuthoredActions.has_forward_command(attacker) and target == attacker:
		_resolve_forward_order(attacker, false)
		return

	var attack_element: Constants.ElementType = attacker.get_active_element()
	var momentum_active: bool = attacker.has_keyword(&"MOMENTUM")
	var momentum_pos: Dictionary = board_state.find_card_position(target)
	var momentum_canceled: bool = preload("res://icons_tcg/scripts/effects/area_geometry.gd").cancels_momentum(board_state, target)
	var momentum_type: int = attacker.get_active_attack_type()
	var action_ability: CardAbility = attacker.get_active_ability()
	_grant_attack_turn_buffs(attacker)
	if AuthoredActions.has_adjacent_heal(attacker):
		_resolve_adjacent_siren_heal(attacker)
		return

	# Cannabilize is Giant Skeleton's DEF action: the friendly Skeleton is deliberately sacrificed,
	# paying every ordinary death trigger (especially Bonehunter), then its CURRENT HP becomes an
	# eroding overhealth buffer on the Giant. It replaces the swing entirely.
	if action_ability != null and action_ability.keyword == &"CANNIBALIZE" \
			and _is_valid_cannibalize_target(attacker, target, attacker.controller_is_player):
		_resolve_cannibalize(attacker, target, action_ability)
		return

	# Step 1b: EMPOWER_ICON (compatibility Tutelage) — a carrier may "attack" a FRIENDLY Icon to permanently
	# empower it instead of dealing damage. Intercepts before the whole damage pipeline (no dodge,
	# no resistances, no element procs), mirroring the HEAL / CLEANSE friendly-target branches below.
	# The grant (which stats, how much) is read from the active ability's modifier fields. An enemy
	# target falls through to the normal damage path (the Scholar attacks for its base attack).
	# No internal combat_turns_remaining decrement — the caller (request_attack / _run_ai_combat)
	# decrements once, matching the normal-attack turn economy.
	var research_ability: CardAbility = action_ability
	if research_ability != null and research_ability.keyword == &"EMPOWER_ICON" \
			and target != attacker and target.controller_is_player == attacker.controller_is_player:
		_resolve_research_attack(attacker, target, research_ability)
		return

	# Step 1c: RECOIL — the attacker's own firing cost, charged for HAVING SWUNG rather than for what
	# the swing achieved. Placed here, immediately below the AMPLIFY interception (tutelage is a
	# grant to an ally, not a shot) and ABOVE every other branch, because those branches return early:
	# a dodged shot, a shot into a FIRE_IMMUNE body, a cleanse and a heal-attack would each have
	# skipped a recoil charged at the bottom of this function. A siege engine that misses still has to
	# be winched back.
	_apply_recoil(attacker)

	# Step 2: DODGE check — parameterized DODGE ability chance + buff, capped at
	# Constants.MAX_DODGE_CHANCE_PCT inside get_dodge_chance().
	var dodge_chance: float = target.get_dodge_chance()

	if dodge_chance > 0.0 and board_state.match_rng.randf() < dodge_chance:
		_record_dodge(target)
		var dodge_result: Dictionary = {
			"dodged": true, "shield_absorbed": 0, "hp_lost": 0,
			"killed": false, "overkill": 0, "total_damage": 0,
			"keyword_events": [{"keyword": "DODGE", "text": "DODGE: %s evaded the attack!" % target.definition.card_name}],
		}
		_emit_resolved_attack(attacker, target, dodge_result, is_counter)
		return

	# Step 3: Calculate base damage (bonus_damage added here for LAUNCHER launch attacks, and the
	# ELEMENTAL SURGE the sweep trio grants — see TCGBoardState.element_attack_bonus. The surge is
	# read against the RESOLVED attack element, so a frost staff carries its wielder into a Blizzard's
	# buff and out of a Firestorm's without either card naming a creature.)
	var effective_damage: int = attacker.get_effective_attack() + bonus_damage \
		+ board_state.get_element_attack_bonus(attacker.controller_is_player, int(attack_element))
	var keyword_events: Array[Dictionary] = []
	# Running total of damage prevented by the target's defensive resistances
	# (RESIST, ANTIDOTE, resist buff). Surfaced in the
	# result so the UI can float "resist" text alongside the damage number.
	var resisted_total: int = 0

	# Steps 4-5: attacker offensive modifiers (UNDEAD_BANE / BEAST_BANE /
	# BOUNTY_HUNTER) — shared with preview_attack via DamagePipeline.
	effective_damage = DamagePipeline.offense_modifiers(attacker, target, effective_damage, keyword_events)

	# Step 7: living ROTBORN transmutes Poison; ANTIDOTE grants damage immunity.
	# Undead instead takes half Poison damage through the resistance pipeline below.
	if attack_element == Constants.ElementType.POISON and (target.transmutes_poison() or target.is_immune_to_poison()):
		if target.transmutes_poison():
			var heal_amount: int = target.heal_up_to_max(effective_damage)
			if heal_amount > 0:
				_record_healing(target, heal_amount)
			var heal_text: String
			if heal_amount > 0:
				heal_text = "ROTBORN: %s transmutes poison into %d HP!" % [target.definition.card_name, heal_amount]
			else:
				heal_text = "ROTBORN: %s absorbs the poison (already at full HP)!" % target.definition.card_name
			var heal_result: Dictionary = {
				"dodged": false, "shield_absorbed": 0, "hp_lost": 0,
				"killed": false, "overkill": 0, "total_damage": 0, "immune": true, "healed": heal_amount,
				"keyword_events": [{"keyword": "ROTBORN", "text": heal_text}],
			}
			_emit_resolved_attack(attacker, target, heal_result, is_counter)
			return
		_record_resisted(target, effective_damage)
		var immune_result: Dictionary = {
			"dodged": false, "shield_absorbed": 0, "hp_lost": 0,
			"killed": false, "overkill": 0, "total_damage": 0, "immune": true,
			"keyword_events": [{"keyword": "ANTIDOTE", "text": "%s is immune to poison!" % target.definition.card_name}],
		}
		_emit_resolved_attack(attacker, target, immune_result, is_counter)
		return

	# Step 7b: FIRE_IMMUNE — target immune to fire (zero damage, no stacks)
	if target.has_keyword(&"FIRE_IMMUNE") and attack_element == Constants.ElementType.FIRE:
		_record_resisted(target, effective_damage)
		var immune_result: Dictionary = {
			"dodged": false, "shield_absorbed": 0, "hp_lost": 0,
			"killed": false, "overkill": 0, "total_damage": 0, "immune": true,
			"keyword_events": [{"keyword": "FIRE_IMMUNE", "text": "FIRE_IMMUNE: %s is immune to fire!" % target.definition.card_name}],
		}
		_emit_resolved_attack(attacker, target, immune_result, is_counter)
		return

	# Step 8a-CLEANSE: Spellweaver Jess's Cleanse uses the heal targeting mechanic (may target
	# a friendly OR enemy creature during combat) but, instead of healing, it strips negative
	# token stacks. Intercept before the HEAL branches so no heal/damage is applied.
	var active_ability: CardAbility = attacker.get_active_ability()
	if active_ability != null and active_ability.keyword == &"CLEANSE":
		# DOUBLE_ABILITY doubles the tokens stripped, the CLEANSE half of "double effects".
		var cleanse_count: int = active_ability.get_cleanse_count()
		if attacker.spellweave_active:
			cleanse_count *= 2
			keyword_events.append({"keyword": "DOUBLE_ABILITY", "text": "DOUBLE_ABILITY: %s's Cleanse strips double!" % attacker.definition.card_name})
		_resolve_cleanse(attacker, target, cleanse_count, keyword_events)
		return

	# Step 8b: HEAL vs non-undead — heals the target instead of dealing damage.
	# MECH is unaffected (HealEffMatrix[heal][MECH] = 0). Returns early.
	if attack_element == Constants.ElementType.HEAL and not target.is_undead():
		var heal_amount: int = DamagePipeline.heal_amount(attacker, effective_damage)
		if attacker.has_keyword(&"DOUBLE_HEALING"):
			keyword_events.append({"keyword": "DOUBLE_HEALING", "text": "DOUBLE_HEALING: %s doubles heal amount!" % attacker.definition.card_name})
		_resolve_heal_attack(attacker, target, heal_amount, keyword_events)
		return

	# Step 8c: HEAL vs undead — 150% damage (heal reverses against undead).
	# DOUBLE_HEALING doubles the base before the 150% multiplier.
	# HEAL_IMMUNE (Headmistress Mara's Twilight Elixir aura) makes a friendly Undead IMMUNE to that
	# healing damage — it takes nothing (it still cannot be healed either).
	if attack_element == Constants.ElementType.HEAL and target.is_undead():
		if target.has_keyword(&"HEAL_IMMUNE"):
			effective_damage = 0
			keyword_events.append({"keyword": "HEAL_IMMUNE", "text": "HEAL_IMMUNE: %s is immune to healing damage!" % target.definition.card_name})
		else:
			if attacker.has_keyword(&"DOUBLE_HEALING"):
				keyword_events.append({"keyword": "DOUBLE_HEALING", "text": "DOUBLE_HEALING: %s doubles heal/damage amount!" % attacker.definition.card_name})
			effective_damage = DamagePipeline.heal_vs_undead_damage(attacker, effective_damage)
			keyword_events.append({"keyword": "HEAL_UNDEAD", "text": "HEAL vs UNDEAD: %s takes 150%% damage!" % target.definition.card_name})

	# Steps 6 + 8 + 8d-8f: target-side resistance chain (undead
	# physical, RESIST, RESIST_ALL, RESIST_MELEE, ANTIDOTE, resist buff) —
	# shared with previews/specials via DamagePipeline. The immunity early
	# returns above pre-empt it entirely.
	var defense: Dictionary = DamagePipeline.defense_modifiers(
		target, attack_element, effective_damage, _is_melee_attack(attacker), keyword_events,
		attacker.get_active_attack_type()
	)
	resisted_total += int(defense["resisted"])
	effective_damage = int(defense["damage"])

	# RESIST_LAST_ELEMENT: record this hit's element so a REPEAT of it is resisted next time. Recorded on the
	# commit path only (defense_modifiers already read the prior value above), never in the side-
	# effect-free preview. Records regardless of final damage — an element still "struck" this creature.
	if target.has_keyword(&"RESIST_LAST_ELEMENT"):
		target.colorshift_last_hit_element = int(attack_element)

	# COPY_ELEMENT_ON_HIT: when this creature attacks in DEFENSE stance with the COPY_ELEMENT_ON_HIT defense ability, copy the
	# target's active-stance element so BOTH of this creature's stance elements become it (steal-to-
	# mix). Fires on any non-dodged hit (the DODGE early-return is above), independent of damage dealt.
	if attacker.stance == Constants.Stance.DEFENSE \
			and attacker.definition.defense_ability != null \
			and attacker.definition.defense_ability.keyword == &"COPY_ELEMENT_ON_HIT":
		var stolen_element: Constants.ElementType = target.get_active_element()
		attacker.lure_element_override = int(stolen_element)
		keyword_events.append({"keyword": "COPY_ELEMENT_ON_HIT", "text": "COPY_ELEMENT_ON_HIT: %s copies %s's %s affinity!" % [
			attacker.definition.card_name,
			target.definition.card_name,
			Constants.ElementType.keys()[stolen_element],
		]})

	# Step 9: Apply damage (shields first, then HP)
	var damage_result: Dictionary = target.take_damage(effective_damage)
	damage_result["keyword_events"] = keyword_events
	damage_result["resisted"] = resisted_total
	_record_resisted(target, resisted_total)

	var dealt: int = damage_result.get("hp_lost", 0) + damage_result.get("shield_absorbed", 0)
	stats.record_damage_dealt(attacker.controller_is_player, attack_element, dealt)

	# Step 10: Element stacks (elemental proc). The chance and the pip count come from
	# get_active_proc(), which reads BOTH the active-stance ability and whatever supplied the attack
	# element — a weapon that overrides the element supplies its own proc too, instead of the engine
	# rolling the wielder's unrelated (usually zero) chance against the weapon's element.
	var _active_ability: CardAbility = attacker.get_active_ability()
	if _active_ability != null:
		# UNDEAD block poison stack application (ROTBORN accrues & heals instead); FIRE_IMMUNE
		# blocks fire stack application. (Poison attacks on undead/ROTBORN already return at
		# Step 7, so this guards only the residual/non-attack-element cases.)
		var skip_element: bool = (target.is_immune_to_poison() and attack_element == Constants.ElementType.POISON) \
			or (target.has_keyword(&"FIRE_IMMUNE") and attack_element == Constants.ElementType.FIRE)
		if not skip_element:
			var proc: Dictionary = attacker.get_active_proc(board_state)
			var proc_chance: int = int(proc["chance"])
			# DOUBLE_ABILITY doubles the pips a landed proc applies (the damage half already doubled
			# via get_effective_attack()). The proc CHANCE is untouched — the keyword doubles what
			# lands, it does not make it land more often.
			var stacks_applied: int = maxi(1, int(proc["stacks"]))
			if attacker.spellweave_active:
				stacks_applied *= 2
			var elem_result: Dictionary = EffectElements.apply_element_on_hit(
				attacker, target, attack_element, proc_chance, stacks_applied
			)
			if elem_result["applied"]:
				_emit_element_stack(target, elem_result["element"], elem_result["new_count"])

	# BURN_ON_HIT: apply 1 fire stack to target on hit. The chance is the ability's keyword_value,
	# defaulting to 100 — every shipped carrier is unparameterised and stays guaranteed — and the
	# roll only touches the RNG when a card actually authors a chance below 100 (POISON_BLADES'
	# shape, so the two on-hit pips read alike).
	var burn_on_hit: CardAbility = attacker.find_active_ability_with_keyword(&"BURN_ON_HIT")
	var burn_pct: int = burn_on_hit.get_keyword_pct(100) if burn_on_hit != null else 100
	if attacker.has_keyword(&"BURN_ON_HIT") and (burn_pct >= 100 or board_state.match_rng.randi() % 100 < burn_pct):
		target.apply_element_stack(Constants.ElementType.FIRE, 1)
		var fire_count: int = target.element_stacks.get(Constants.ElementType.FIRE, 0)
		_emit_element_stack(target, Constants.ElementType.FIRE, fire_count)
		keyword_events.append({"keyword": "BURN_ON_HIT", "text": "BURN_ON_HIT: %s burns %s!" % [
			attacker.definition.card_name, target.definition.card_name]})

	# SHIELD_BREAK: a successful roll strips shield — one SHRED pip on the target, exactly
	# BURN_ON_HIT's shape with the shield-eating element. The Grill Fork prints 100%,
	# and this is the first time the engine has done that: the keyword used to be read on the
	# DEFENDING side, doubling the SHRED penalty on whichever creature carried it, so the fork's
	# own wearer lost double shield and its victims lost nothing.
	var shield_break: CardAbility = attacker.find_active_ability_with_keyword(&"SHIELD_BREAK")
	if shield_break != null and (shield_break.get_keyword_pct(100) >= 100 \
			or board_state.match_rng.randi() % 100 < shield_break.get_keyword_pct(100)):
		target.apply_element_stack(Constants.ElementType.SHRED, 1)
		var shred_count: int = target.element_stacks.get(Constants.ElementType.SHRED, 0)
		_emit_element_stack(target, Constants.ElementType.SHRED, shred_count)
		keyword_events.append({"keyword": "SHIELD_BREAK", "text": "SHIELD_BREAK: %s strips %s's shield!" % [
			attacker.definition.card_name, target.definition.card_name]})

	# POISON_BLADES: apply 1 poison stack to target on hit. apply_element_stack() self-guards
	# undead immunity (no stack accrues); ROTBORN still stacks and heals from it on tick. Only
	# surface the pip to the UI when a stack was actually applied.
	#
	# The chance is the ability's standardized keyword_value, defaulting to 100 when unset — which
	# is every older Shadow Legion / Redfang carrier. The current knife and melee weapon families
	# author 100 explicitly so their card text and data expose the guarantee alike.
	# Rolled here rather than through `elemental_chance`, because these weapons deal PHYSICAL damage
	# and only the pip is poison — an elemental proc would have to make the whole hit poison, which
	# would leave the weapon dealing literally nothing to an undead target.
	var poison_blades: CardAbility = attacker.find_active_ability_with_keyword(&"POISON_BLADES")
	if poison_blades != null and board_state.match_rng.randi() % 100 < poison_blades.get_keyword_pct(100):
		var poison_before: int = target.element_stacks.get(Constants.ElementType.POISON, 0)
		target.apply_element_stack(Constants.ElementType.POISON, 1)
		var poison_count: int = target.element_stacks.get(Constants.ElementType.POISON, 0)
		if poison_count > poison_before:
			_emit_element_stack(target, Constants.ElementType.POISON, poison_count)
			keyword_events.append({"keyword": "POISON_BLADES", "text": "POISON_BLADES: %s poisons %s!" % [
				attacker.definition.card_name, target.definition.card_name]})

	# SANGUINE_BLADES is the bleed mirror of POISON_BLADES: the hit remains PHYSICAL and only its
	# on-hit rider is elemental.
	var sanguine_blades: CardAbility = attacker.find_active_ability_with_keyword(&"SANGUINE_BLADES")
	if sanguine_blades != null and board_state.match_rng.randi() % 100 < sanguine_blades.get_keyword_pct(100):
		var sanguine_before: int = target.element_stacks.get(Constants.ElementType.SANGUINE, 0)
		target.apply_element_stack(Constants.ElementType.SANGUINE, 1)
		var sanguine_count: int = target.element_stacks.get(Constants.ElementType.SANGUINE, 0)
		if sanguine_count > sanguine_before:
			_emit_element_stack(target, Constants.ElementType.SANGUINE, sanguine_count)
			keyword_events.append({"keyword": "SANGUINE_BLADES", "text": "SANGUINE_BLADES: %s bleeds %s!" % [
				attacker.definition.card_name, target.definition.card_name]})

	# DISPEL (Enchanter Luke's "Dispel" attack ability) — resets the target to its SPAWN CONDITIONS.
	# Everything the board did to it comes off: all four gear slots plus the potion are stripped and
	# sent to the GRAVEYARD, every transient effect is cleared, the kill-trigger accruals are wiped,
	# DMG and SPD are reset to printed, and HP/SHIELD are clamped DOWN to their maximum if they sit
	# above it (overheal and bone armour). It never HEALS: a target below its maximum stays there.
	# The reset itself lives in TCGCardInstance.dispel_to_spawn_state(), which documents what is
	# deliberately left alone (stance, summoning sickness, auras).
	#
	# Read off the ACTIVE-stance ability (_active_ability, resolved at Step 10), not has_keyword():
	# DISPEL rides an ATTACK ability, so it must fire only when the creature is actually attacking with
	# it, never from DEFENSE stance. That mirrors the CLEANSE check earlier in this function. Sits here,
	# past the dodge early-return and alongside the other on-hit riders, so a dodged swing dispels
	# nothing while a fully shielded hit still does — landing the attack is what counts, not getting
	# damage through.
	if _active_ability != null and _active_ability.keyword == &"DISPEL":

		# A dispel consumes one combat action and clears only the chosen target.

		if TCGBoardState.has_dispellable_state(target):
			# The four permanent slots go through destroy_gear() — the ONE gear-destruction path, so a
			# DISPEL pays OVERSHIELD_ON_GEAR_BREAK, emits gear_disabled and records the stat exactly as the
			# DISABLE_GEAR keyword does. dispel_creature() then takes the potion and resets the body.
			var dispelled_names: PackedStringArray = PackedStringArray()
			for worn: TCGCardInstance in _equipped_gear_of(target):
				if destroy_gear(worn, target, attacker):
					dispelled_names.append(worn.definition.card_name)
			for wrecked: TCGCardInstance in board_state.dispel_creature(target):
				dispelled_names.append(wrecked.definition.card_name)
				stats.record_gear_destroyed(wrecked.owner_is_player)
			var gear_note: String = ""
			if not dispelled_names.is_empty():
				gear_note = " (%s destroyed)" % ", ".join(dispelled_names)
			keyword_events.append({"keyword": "DISPEL", "text": "DISPEL: %s resets %s to its spawn state!%s" % [
				attacker.definition.card_name, target.definition.card_name, gear_note]})

	# LIFESTEAL triggers once on actual shield or HP damage; only the surplus over missing HP
	# becomes overheal. Healing blocked by FIRE must not be converted into surplus.
	if attacker.has_keyword(&"LIFESTEAL") and not target.is_undead() and int(damage_result["hp_lost"]) + int(damage_result["shield_absorbed"]) > 0:
		var drained: int = attacker.get_lifesteal_amount()
		var overflow: int = maxi(0, drained - maxi(0, attacker.max_hp - attacker.current_hp))
		var restored: int = attacker.heal_up_to_max(drained)
		if overflow > 0:
			var drain_src: Dictionary = EffectSource.describe_keyword_source(attacker, &"LIFESTEAL")
			overflow = attacker.add_overheal(overflow, str(drain_src["name"]), str(drain_src["kind"]))
		_record_healing(attacker, restored + overflow)
		keyword_events.append({"keyword": "LIFESTEAL", "text": "LIFESTEAL: %s gains %d HP (including %d overheal)!" % [attacker.definition.card_name, restored + overflow, overflow]})

	# Step 12b: resolve the shared Splash/Sweep/Fan footprint around the primary.
	# DODGE applies normally. SPLASH's authored percentage is also the pip chance for each neighbour.
	if preload("res://icons_tcg/scripts/effects/area_geometry.gd").pattern(attacker) > 0 and effective_damage > 0:
		_resolve_splash_damage(attacker, target, effective_damage, attack_element, direction)

	# A surviving defender takes one free normal attack in return. Counterattacks do not
	# trigger another PARRY, but otherwise use the same damage, dodge, proc and kill paths.
	if not is_counter and _is_melee_attack(attacker) and attacker.is_alive() and target.is_alive():
		if _roll_parry(target):
			keyword_events.append({"keyword": "PARRY", "text": "PARRY: %s counterattacks %s!" % [target.definition.card_name, attacker.definition.card_name]})
			_resolve_attack(target, attacker, 0, true)

	# Step 14: the elemental ward retaliates with editable damage (legacy default 0) and
	# guaranteed stacks, even on a lethal hit. PARRY resolves first if both are present.
	if _is_melee_attack(attacker) and attacker.is_alive() and target.has_keyword(&"PIP_MELEE"):
		var ward_ability: CardAbility = target.find_active_ability_with_keyword(&"PIP_MELEE")
		if ward_ability:
			var ward_element: Constants.ElementType = ward_ability.element
			var ward_raw: int = ward_ability.get_keyword_count(0)
			var ward_damage: int = 0
			var ward_killed: bool = false
			if ward_raw > 0:
				var resolved: Dictionary = attacker.resolve_incoming_damage(ward_element, ward_raw,
					ward_ability.attack_type == Constants.AttackType.MELEE, ward_ability.attack_type)
				ward_damage = int(resolved.get("damage", 0))
				_record_resisted(attacker, maxi(0, ward_raw - ward_damage))
				var restored: int = attacker.heal_up_to_max(int(resolved.get("heal", 0)))
				if restored > 0:
					_record_healing(attacker, restored)
				var retaliation: Dictionary = attacker.take_damage(ward_damage)
				ward_damage = int(retaliation["shield_absorbed"]) + int(retaliation["hp_lost"])
				ward_killed = bool(retaliation["killed"])
			var ward_pips: int = maxi(1, ward_ability.stack_count)
			var elem_name: String = Constants.ElementType.keys()[ward_element]
			var applied_pips: int = 0
			if attacker.is_alive() and ward_element in Constants.STACKING_ELEMENTS:
				var before_pips: int = attacker.element_stacks.get(ward_element, 0)
				attacker.apply_element_stack(ward_element, ward_pips)
				var ward_count: int = attacker.element_stacks.get(ward_element, 0)
				_emit_element_stack(attacker, ward_element, ward_count)
				applied_pips = ward_count - before_pips
			parry_resolved.emit(target, attacker, ward_damage, ward_element)
			keyword_events.append({"keyword": "PIP_MELEE", "text": "%s retaliates against %s: %d %s damage, %d stacks." % [target.definition.card_name, attacker.definition.card_name, ward_damage, elem_name, applied_pips]})
			if ward_killed:
				_handle_creature_death(attacker)

	# Step 14a-bis: STUN_MELEE (Ranger Matt's "Beacon") — the STUN twin of the ward above. A melee
	# attacker that connects is stunned outright, no roll: the payload is turns, not damage. Placed
	# after the ward and gated on attacker.is_alive() for the same reason it is — an earlier PARRY
	# may already have killed it, and there is nothing left to stun.
	#
	# Worth exactly as much as the attacker is slow. Stun is a sub-turn tax now
	# (TCGCardInstance.get_effective_speed), so a beacon takes a 1-speed attacker's whole combat and
	# one swing of three from a 3-speed one. That is the point: it punishes the control decks that
	# rely on a single heavy body and barely inconveniences another speed deck.
	if _is_melee_attack(attacker) and attacker.is_alive() and target.has_keyword(&"STUN_MELEE"):
		var beacon: CardAbility = target.find_active_ability_with_keyword(&"STUN_MELEE")
		var beacon_turns: int = maxi(1, beacon.get_keyword_count(1)) if beacon != null else 1
		attacker.apply_stun(EffectSource.card_name(target), EffectSource.relation(target, attacker),
			beacon_turns)
		_record_stun(attacker)
		creature_stunned.emit(attacker)
		keyword_events.append({"keyword": "STUN_MELEE", "text": "BEACON: %s stuns %s for %d turn%s!" % [
			target.definition.card_name, attacker.definition.card_name, beacon_turns,
			"" if beacon_turns == 1 else "s"]})

	# Both gear-transfer keywords below are ENEMY-ONLY, for the same reason TAUNT_ON_HIT at 14c is.
	# Most friendly-target attacks return long before here (AMPLIFY at step 1b, CLEANSE at 8a, HEAL
	# vs a living ally at 8b), but "HEAL vs UNDEAD" at 8c deliberately does NOT — it deals 150%
	# damage and falls through — so a carrier holding a heal weapon CAN reach this point aimed at its
	# own undead. Without the guard a scrapper would wreck its own gear on that swing.
	var hostile: bool = target.controller_is_player != attacker.controller_is_player

	# Step 14b: PICKPOCKET — an ATTACK made from DEFENSE stance. A bandit that swings while braced
	# does not trade blows, it lifts a piece of gear off the creature it just hit. The carrier is the
	# ATTACKER here, not the target: see _resolve_pickpocket for why the trigger moved off the
	# defensive reaction it used to be.
	if hostile and attacker.stance == Constants.Stance.DEFENSE and attacker.has_keyword(&"PICKPOCKET"):
		_resolve_pickpocket(attacker, target, keyword_events)

	# Step 14b-bis: DISABLE_GEAR — the wreck twin of the lift above, and the ScrapHauler/Trashfighter
	# scrapper identity. Every successful hit by a DISABLE_GEAR carrier destroys its authored count of
	# target's gear, no roll. Runs here rather than on the kill check so it fires on every connecting
	# swing, and so the piece is still equipped when a lethal hit reaches step 15 — which is also
	# what keeps "DISABLE_GEAR before LOOT" true: the scrapper wrecks its authored pieces, then a looter on the
	# same body pockets whatever survived.
	if hostile and attacker.has_keyword(&"DISABLE_GEAR"):
		_resolve_disable(attacker, target, keyword_events)

	# Step 14c: TURN_UNDEAD — a landed ATTACK-stance bite converts a surviving living enemy.
	# Runtime type belongs to the instance: the immutable card definition must remain Living so a
	# fresh copy still spawns in its authored state. DODGE returned above, so reaching this point is
	# the shared combat definition of a successful attack even when shields absorbed all damage.
	if hostile and attacker.has_keyword(&"TURN_UNDEAD") \
			and target.get_effective_living_type() == Constants.LivingType.LIVING:
		target._living_type_overridden = true
		target.current_living_type = Constants.LivingType.UNDEAD
		target.clear_undead_immune_pips()
		keyword_events.append({"keyword": "TURN_UNDEAD", "text": "TURN_UNDEAD: %s turns %s Undead!" % [
			attacker.definition.card_name, target.definition.card_name]})

	# Step 14d: TAUNT_ON_HIT — the ATTACKER's reaction, not the target's. A Flowdancer or a Siren does
	# not screen the board the way a TAUNT wall does; it transfixes the one creature it just landed a
	# hit on, and that creature must swing back at it (TCGBoardState.get_valid_targets). Fires here,
	# past the dodge return and the damage resolution, so "on successful attacks" means exactly that.
	if attacker.is_alive() and attacker.has_keyword(&"TAUNT_ON_HIT") and target.is_alive() \
			and target.controller_is_player != attacker.controller_is_player:
		_apply_mesmerize(attacker, target, keyword_events)

	_emit_resolved_attack(attacker, target, damage_result, is_counter)

	# Step 15: Kill check
	if damage_result["killed"]:
		# DISABLE_GEAR already fired at step 14b-bis, on the hit rather than on the kill — a looter on the
		# same body pockets whatever the scrapper left standing.

		# LOOT check before graveyard
		if attacker.has_keyword(&"LOOT"):
			_resolve_loot(attacker, target)

		# Soul Trap is priced from the defeated body, before its death removes it from the board.
		# This is the same visible card cost a player paid (common minion 1, odd 2, Icon 3), not
		# an arbitrary reward scale and not a delayed next-turn bonus.
		var defeated_spawn_cost: int = target.get_spawn_cost()
		_handle_creature_death(target)
		_grant_kill_overshield(attacker)

		# BLOODLUST: authored permanent attack on kill (survives aura recalculation)
		if attacker.is_alive() and attacker.has_keyword(&"BLOODLUST"):
			var bloodlust_src: Dictionary = EffectSource.describe_keyword_source(attacker, &"BLOODLUST")
			attacker.add_kill_bonus("attack", attacker.get_keyword_count(&"BLOODLUST"), str(bloodlust_src["name"]), str(bloodlust_src["kind"]))
			bloodlust_triggered.emit(attacker)

		# SOUL_TRAP: credit the current pool, rather than queuing next turn's income, so a kill can
		# immediately fund another spawn, draw, or Special.  END persists any remainder normally.
		if attacker.is_alive() and attacker.has_keyword(&"SOUL_TRAP") and defeated_spawn_cost > 0:
			active_spawn_points += defeated_spawn_cost
			spawn_points_received_total[attacker.controller_is_player] = int(spawn_points_received_total.get(attacker.controller_is_player, 0)) + defeated_spawn_cost
			soul_trap_triggered.emit(attacker, defeated_spawn_cost)

		# OVERSHIELD_ON_DEATH is NOT here — it is no longer an attack-kill trigger. It fires on EVERY
		# creature death on the board, friendly or foe, and so lives in _handle_creature_death().

		# HEAL_ON_KILL: reaping a soul restores the carrying ability's keyword_value HP, defaulting
		# to 3 for legacy or dynamically granted carriers. The fixed amount keeps Soul Reaper uniform
		# across bodies and makes the tuning directly authorable in the card editor.
		# Like LIFESTEAL this bypasses the undead heal restriction — it is the reaper taking the
		# soul, not a heal being cast on it.
		#
		# It OVERHEALS: whatever the printed maximum refuses is granted as overheal rather than
		# thrown away, so a reaper that is already full still banks the soul instead of reaping
		# into a ceiling. That is the same eroding, un-healable body OVERHEAL_PER_TURN's growth and an
		# `overheals` forager's overflow are paid in (TCGCardInstance.add_overheal) — damage takes
		# it back and healing cannot restore it, so the reaper is rewarded for chaining kills
		# without gaining a permanently larger HP bar.
		if attacker.is_alive() and attacker.has_keyword(&"HEAL_ON_KILL"):
			var reap_ability: CardAbility = attacker.find_active_ability_with_keyword(&"HEAL_ON_KILL")
			var reap_amount: int = reap_ability.get_keyword_count(3) if reap_ability != null else 3
			var reaped: int = attacker.heal_up_to_max(reap_amount)
			if reaped < reap_amount:
				var reap_src: Dictionary = EffectSource.describe_keyword_source(attacker, &"HEAL_ON_KILL")
				attacker.add_overheal(reap_amount - reaped, str(reap_src["name"]), str(reap_src["kind"]))
				reaped = reap_amount
			if reaped > 0:
				_record_healing(attacker, reaped)
			soul_reaper_triggered.emit(attacker, reaped)

	# A formed surviving carrier stops this hit; other landed hits continue one rank.
	# Capture and use the original attack element/type, even if defensive reactions changed gear.
	if attacker.is_alive() and momentum_active and effective_damage > 0 and (not momentum_canceled or bool(damage_result["killed"])):
		var chain_results: Array[Dictionary] = EffectMomentum.resolve_chain(attacker, target, effective_damage, board_state, momentum_pos, int(attack_element), momentum_type)
		for cr: Dictionary in chain_results:
			var recipient: TCGCardInstance = cr.get("target")
			if recipient == null: continue
			stats.record_damage_dealt(attacker.controller_is_player, attack_element, int(cr.get("damage", 0)))
			_record_resisted(recipient, int(cr.get("resisted", 0)))
			if bool(cr.get("killed", false)):
				_handle_creature_death(recipient)
				_grant_kill_overshield(attacker)
		if not chain_results.is_empty(): momentum_chain.emit(attacker, target, momentum_pos, chain_results)

	# Step 16: STUN — on-hit stun proc (only if target survived the attack)
	if target.is_alive():
		# Summed across the attacker's own STUN and every stun-granting gear it wears — see
		# TCGCardInstance.get_stun_chance. Reading the first matching ability instead meant a
		# stunning weapon was inert on a creature that already stunned.
		var stun_chance: float = attacker.get_stun_chance()
		if stun_chance > 0.0 and board_state.match_rng.randf() < stun_chance:
			# Attributed to the creature that landed it — the attacker's
			# card name is what lets the player find the thing that stunned them on the board.
			target.apply_stun(EffectSource.card_name(attacker), EffectSource.relation(attacker, target))
			_record_stun(target)
			creature_stunned.emit(target)
			stun_keyword_triggered.emit(attacker, target)

## Counter results retain the ordinary attack event for logs, telemetry and replay, with
## the existing Parry signal supplying the reverse tracer and tutorial notification.
func _emit_resolved_attack(attacker: TCGCardInstance, target: TCGCardInstance,
		result: Dictionary, is_counter: bool) -> void:
	if is_counter:
		result["counterattack"] = true
	attack_resolved.emit(attacker, target, result)
	if is_counter:
		var damage: int = int(result.get("total_damage", 0))
		parry_resolved.emit(attacker, target, damage, attacker.get_active_element())

## Pays only the living attacker credited with this kill.
func _grant_kill_overshield(attacker: TCGCardInstance) -> void:
	if not attacker.is_alive() or not attacker.has_keyword(&"OVERSHIELD_ON_KILL"):
		return
	var amount: int = attacker.get_keyword_count(&"OVERSHIELD_ON_KILL")
	var src: Dictionary = EffectSource.describe_keyword_source(attacker, &"OVERSHIELD_ON_KILL")
	attacker.add_overshield(amount, str(src["name"]), str(src["kind"]))
	overshield_on_kill_triggered.emit(attacker, amount)

## SPLASH starts with half the primary effective damage, floored. Each adjacent target then
## resolves its own resistance, immunity and dodge. The attack retains its original melee type.

func _resolve_splash_damage(attacker: TCGCardInstance, primary_target: TCGCardInstance, effective_damage: int, attack_element: Constants.ElementType, direction: int = 1) -> void:
	# int(x * 0.5) == int(x / 2.0) for the non-negative damage values used here.
	var geometry = preload("res://icons_tcg/scripts/effects/area_geometry.gd")
	var shape: int = geometry.pattern(attacker)
	var ability := attacker.get_active_ability()
	var splash_pct: int = attacker.get_keyword_pct(&"SPLASH") if shape == geometry.SPLASH else 100
	for entry: Dictionary in geometry.attack_entries(board_state, attacker, primary_target, direction):
		var adj: TCGCardInstance = entry.creature
		if adj == primary_target: continue
		var splash_damage := int(effective_damage * float(splash_pct) / 100.0)
		if shape == geometry.SWEEP and ability != null: splash_damage = maxi(0, effective_damage - int(entry.distance) * ability.sweep_decay)
		if splash_damage <= 0: continue
		# DODGE check for each adjacent target
		var dodge_chance: float = adj.get_dodge_chance()
		if dodge_chance > 0.0 and board_state.match_rng.randf() < dodge_chance:
			_record_dodge(adj)
			var dodge_result: Dictionary = {
				"dodged": true, "shield_absorbed": 0, "hp_lost": 0,
				"killed": false, "overkill": 0, "total_damage": 0,
				"keyword_events": [{"keyword": "DODGE", "text": "DODGE: %s evaded the splash!" % adj.definition.card_name}],
			}
			_emit_area_hit(attacker, primary_target, adj, shape, dodge_result)
			continue

		# Resistance chain — the same helper the primary hit and every special go through.
		var splash_melee: bool = _is_melee_attack(attacker)
		var splash_resolved_dmg: Dictionary = adj.resolve_incoming_damage(attack_element, splash_damage, splash_melee, attacker.get_active_attack_type())

		# ROTBORN transmutes splashed poison into healing instead of taking it.
		var splash_heal_back: int = int(splash_resolved_dmg.get("heal", 0))
		if splash_heal_back > 0:
			var restored: int = adj.heal_up_to_max(splash_heal_back)
			if restored > 0:
				_record_healing(adj, restored)
			_emit_area_hit(attacker, primary_target, adj, shape, {
				"dodged": false, "shield_absorbed": 0, "hp_lost": 0, "killed": false,
				"overkill": 0, "total_damage": 0, "immune": true, "healed": restored,
				"keyword_events": [{"keyword": "ROTBORN", "text": "ROTBORN: %s transmutes the splashed poison!" % adj.definition.card_name}],
			})
			continue

		# Fully immune (undead vs poison, FIRE_IMMUNE vs fire): no damage, no stack, no proc.
		if bool(splash_resolved_dmg.get("immune", false)):
			_record_resisted(adj, splash_damage)
			_emit_area_hit(attacker, primary_target, adj, shape, {
				"dodged": false, "shield_absorbed": 0, "hp_lost": 0, "killed": false,
				"overkill": 0, "total_damage": 0, "immune": true, "keyword_events": [],
			})
			continue

		var splash_final: int = int(splash_resolved_dmg.get("damage", 0))
		var splash_prevented: int = maxi(0, splash_damage - splash_final)
		if splash_prevented > 0:
			_record_resisted(adj, splash_prevented)

		# RESIST_LAST_ELEMENT records the element that struck, exactly as the primary path does, so a
		# repeat of it is resisted next time.
		if adj.has_keyword(&"RESIST_LAST_ELEMENT"):
			adj.colorshift_last_hit_element = int(attack_element)

		var splash_result: Dictionary = adj.take_damage(splash_final)
		splash_result["keyword_events"] = []
		splash_result["area_pattern"] = shape
		splash_result["element"] = attack_element
		splash_result["resisted"] = splash_prevented

		var dealt: int = splash_result.get("hp_lost", 0) + splash_result.get("shield_absorbed", 0)
		stats.record_damage_dealt(attacker.controller_is_player, attack_element, dealt)

		# The authored SPLASH percentage is the chance to apply 1 element stack to this neighbour.
		if attack_element in Constants.STACKING_ELEMENTS and board_state.match_rng.randf() < float(splash_pct) / 100.0:
			adj.apply_element_stack(attack_element, 1)
			var stack_count: int = adj.element_stacks.get(attack_element, 0)
			_emit_element_stack(adj, attack_element, stack_count)

		_emit_area_hit(attacker, primary_target, adj, shape, splash_result)

		# Kill check for adjacent target
		if splash_result["killed"]:
			_handle_creature_death(adj)
			_grant_kill_overshield(attacker)

## Resolves SPLASH healing to creatures adjacent to the primary heal target.
## Deals floor(heal_amount/2) healing to each alive adjacent ally (Living only, Mech immune).
func _resolve_splash_heal(attacker: TCGCardInstance, primary_target: TCGCardInstance, heal_amount: int) -> void:
	var splash_heal: int = int(heal_amount * float(attacker.get_keyword_pct(&"SPLASH")) / 100.0)
	if splash_heal <= 0:
		return
	var adjacents: Array[TCGCardInstance] = board_state.get_adjacent_creatures(primary_target)
	for adj: TCGCardInstance in adjacents:
		# UNTARGETABLE (and STEALTH, UNTARGETABLE_UNTIL_LAST, spawn protection): a protected adjacent
		# creature isn't caught by splash, healing or otherwise.
		if not adj.can_be_targeted():
			continue
		# Mech is immune to healing
		if adj.definition.living_type == Constants.LivingType.MECH:
			continue
		# Undead takes damage from healing — splash heal damages them
		if adj.is_undead():
			var dmg_result: Dictionary = adj.take_damage(splash_heal)
			var splash_result: Dictionary = {
				"hp_lost": dmg_result.get("hp_lost", 0),
				"shield_absorbed": dmg_result.get("shield_absorbed", 0),
				"killed": dmg_result.get("killed", false),
				"keyword_events": [],
			}
			splash_resolved.emit(attacker, primary_target, adj, splash_result)
			if dmg_result["killed"]:
				_handle_creature_death(adj)
			_grant_kill_overshield(attacker)
			continue
		# Living — heal (capped at max HP)
		var actual_splash_heal: int = adj.heal_up_to_max(splash_heal)
		if actual_splash_heal > 0:
			_record_healing(adj, actual_splash_heal)
		splash_heal_resolved.emit(attacker, primary_target, adj, actual_splash_heal)

## Resolves direct damage to player HP when no creatures to target.
func _resolve_direct_player_damage(attacker: TCGCardInstance, target_is_player: bool) -> int:
	if AuthoredActions.has_forward_command(attacker): return 0
	_grant_attack_turn_buffs(attacker)
	var effective_attack: int = attacker.get_effective_attack()
	var element: Constants.ElementType = attacker.get_active_element()
	var face_damage: int = board_state.damage_player(target_is_player, effective_attack)
	stats.record_face_damage(attacker.controller_is_player, face_damage)
	direct_damage_dealt.emit(attacker, target_is_player, effective_attack, element)
	# A swing at an undefended face is still a swing, so it costs the same recoil as one at a
	# creature. Hooked here as well as in _resolve_attack because the face path never goes through
	# the damage pipeline — a Trebuchet that only ever shot at the player would otherwise have fired
	# for free, which is exactly the board state its 9 damage is most dangerous on.
	_apply_recoil(attacker)
	return effective_attack

# ---------------------------------------------------------------------------
# Keyword helpers
# ---------------------------------------------------------------------------

## RECOIL — the attacker stuns ITSELF for one turn as the cost of having swung. Called at the end of
## both attack resolvers (creature target and undefended face), so a carrier pays it once per swing
## however the swing was aimed.
##
## Stance-gated by has_keyword(), which is the point of printing it on the ATTACK slot: a Trebuchet
## holding DEFENSE is repairing, not firing, and owes nothing.
##
## Deliberately NOT run through _record_stun: the stats table's "Stuns" rows count stuns an OPPOSING
## effect inflicted, and this is a self-paid firing cost — the same distinction _apply_launch_recoil
## already makes. The signal still fires so the stun overlay and the combat log explain why a
## creature that just attacked cannot act.
func _apply_recoil(attacker: TCGCardInstance) -> void:
	if attacker == null or not attacker.is_alive():
		return
	if not attacker.has_keyword(&"RECOIL"):
		return
	var source: Dictionary = EffectSource.describe_keyword_source(attacker, &"RECOIL")
	attacker.apply_stun(str(source["name"]), str(source["kind"]), attacker.get_keyword_count(&"RECOIL"))
	creature_stunned.emit(attacker)

## Returns true if the attacker's attack is melee (not RANGED or SPELL).
func _is_melee_attack(attacker: TCGCardInstance) -> bool:
	return attacker.get_active_attack_type() == Constants.AttackType.MELEE

# ---------------------------------------------------------------------------
# LAUNCHER helpers — launch targeting, execution, and AI decision
# ---------------------------------------------------------------------------

## Shared per-card LAUNCHER payload predicate for authoritative admission and input presentation.
## Board membership is intentionally checked by the caller against its authoritative/view board.
static func is_valid_launch_sacrifice(launcher: TCGCardInstance, ally: TCGCardInstance) -> bool:
	return launcher != null and ally != null and ally != launcher and ally.is_alive() \
		and (ally.has_intrinsic_keyword(&"LAUNCHABLE") or ally.can_be_targeted())

## Returns true if the launcher has at least one valid launch candidate on the friendly board.
## LAUNCHABLE creatures are always valid. Non-LAUNCHABLE creatures must pass can_be_targeted()
## (so UNTARGETABLE_UNTIL_LAST + allies present excludes Empress Rachel as expected).
static func _has_valid_launch_targets(launcher: TCGCardInstance, friendly_board: Array) -> bool:
	for ally: TCGCardInstance in friendly_board:
		if is_valid_launch_sacrifice(launcher, ally):
			return true
	return false

## Returns categorised launch candidates: LAUNCHABLE (survive) and sacrifice (destroyed).
## Result: {"launchable": Array[TCGCardInstance], "sacrifice": Array[TCGCardInstance]}
static func _get_launch_candidates(launcher: TCGCardInstance, friendly_board: Array) -> Dictionary:
	var launchable: Array[TCGCardInstance] = []
	var sacrifice: Array[TCGCardInstance] = []
	for ally: TCGCardInstance in friendly_board:
		if not is_valid_launch_sacrifice(launcher, ally):
			continue
		if ally.has_intrinsic_keyword(&"LAUNCHABLE"):
			launchable.append(ally)
		else:
			sacrifice.append(ally)
	return {"launchable": launchable, "sacrifice": sacrifice}

## Executes the launch: optionally destroys the sacrifice, then resolves an attack with
## bonus_damage = sacrifice.current_hp added to the launcher's effective attack.
## Sets up turn-tracking (combat_turns_set), decrements combat_turns_remaining, and
## runs cleanup. Does NOT set lost_turn_count — callers are responsible for that.
func _execute_launch_attack(launcher: TCGCardInstance, sacrifice: TCGCardInstance, target: TCGCardInstance) -> void:
	var bonus_damage: int = sacrifice.current_hp
	# LAUNCHABLE creatures survive the launch unharmed
	if not sacrifice.has_intrinsic_keyword(&"LAUNCHABLE"):
		_handle_creature_death(sacrifice)
	# Commit stance / speed on first attack
	launcher.commit_combat_turns()
	_resolve_attack(launcher, target, bonus_damage)
	launcher.combat_turns_remaining -= 1
	_cleanup_dead_creatures()

## The LAUNCHER's own authored recoil after firing, attributed to its own ability so the
## preview's Active Effects column shows "(Launcher : Self)" rather than an unexplained stun.
## Shared by the player and AI launch paths so the two can never disagree on the cost.
func _apply_launch_recoil(launcher: TCGCardInstance) -> void:
	var source: Dictionary = EffectSource.describe_keyword_source(launcher, &"LAUNCHER")
	# LAUNCHER's firing cost is TWO turns, total. A launcher that also carries RECOIL (the Imperial
	# Trebuchet carries both) has already paid one of them inside the attack it just resolved, so
	# only the difference is charged here — otherwise the two costs stacked to three turns on the one
	# card in the game that has both, which is neither keyword's printed rule.
	var recoil_paid: int = launcher.get_keyword_count(&"RECOIL") if launcher.has_keyword(&"RECOIL") else 0
	var owed: int = launcher.get_keyword_count(&"LAUNCHER") - recoil_paid
	if owed <= 0:
		return
	# Routed through apply_stun rather than poking lost_turn_count directly, so the recoil spends the
	# rest of THIS turn's sub-turns too. Under the sub-turn model the raw counter only taxes future
	# turns (prepare_for_combat re-derives from it), which would have let a multi-speed launcher fire
	# and then keep swinging on the very turn it recoiled.
	launcher.apply_stun(str(source["name"]), str(source["kind"]), owed)
	# Surfaced so the recoil shows in the log / on the stun overlay like any other stun. NOT tallied
	# via _record_stun: the stats table's "Stuns" rows count stuns inflicted by an opposing effect,
	# and this is a self-paid firing cost.
	creature_stunned.emit(launcher)

## Player request: execute a launch attack. Validates that it is the player's combat turn,
## kills or preserves the sacrifice, resolves the boosted attack, then stuns the launcher
## for 2 turns (lost_turn_count) before resuming free-order combat.
func _recovery_impl_request_launch_attack(launcher: TCGCardInstance, stance: Constants.Stance,
		sacrifice: TCGCardInstance, target: TCGCardInstance) -> void:
	if not _waiting_for_player_combat \
			or not validate_launcher(true, launcher, stance, sacrifice, target).ok:
		return
	_waiting_for_player_combat = false
	_current_combat_creature = null
	var result: Dictionary = _commit_launcher(true, launcher, stance, sacrifice, target)
	if not result.ok or result.match_ended:
		return
	_resume_free_order_combat(launcher)


func validate_launcher(side: bool, launcher: TCGCardInstance, stance: Constants.Stance,
		sacrifice: TCGCardInstance, target: TCGCardInstance) -> Dictionary:
	var attack_admission: Dictionary = validate_attack(side, launcher, stance, target, false)
	if not attack_admission.ok:
		return attack_admission
	if not launcher.has_intrinsic_keyword(&"LAUNCHER"):
		return {"ok": false, "reason": &"missing_keyword"}
	if target == null or not board_state.get_all_creatures(not side).has(target):
		return {"ok": false, "reason": &"invalid_target"}
	var candidates: Dictionary = _get_launch_candidates(
		launcher, board_state.get_all_creatures(side))
	if sacrifice == null or (not candidates["launchable"].has(sacrifice) \
			and not candidates["sacrifice"].has(sacrifice)):
		return {"ok": false, "reason": &"invalid_sacrifice"}
	return {"ok": true, "reason": &""}


func _commit_launcher(side: bool, launcher: TCGCardInstance, stance: Constants.Stance,
		sacrifice: TCGCardInstance, target: TCGCardInstance) -> Dictionary:
	var admission: Dictionary = validate_launcher(side, launcher, stance, sacrifice, target)
	if not admission.ok:
		return admission
	if launcher.stance != stance:
		launcher.switch_stance(stance)
		board_state.mark_auras_dirty()
	_execute_launch_attack(launcher, sacrifice, target)
	_apply_launch_recoil(launcher)
	_state_revision += 1
	return {"ok": true, "reason": &"", "match_ended": _check_hp_death()}

## AI: returns true if launching is worth it given the current board state.
## Always launches if a LAUNCHABLE (free bonus damage) is available.
## For real sacrifices, only launches if the kill value of a killable enemy exceeds the
## sacrifice value of the best candidate.
static func _ai_should_launch(launcher: TCGCardInstance, candidates: Dictionary, enemy_board: Array) -> bool:
	if candidates["launchable"].is_empty() and candidates["sacrifice"].is_empty():
		return false
	# Free damage — always take it
	if not candidates["launchable"].is_empty():
		return true
	# Find highest-HP sacrifice and check if its bonus kills a valuable enemy
	var best_sacrifice: TCGCardInstance = null
	var best_hp: int = 0
	for c: TCGCardInstance in candidates["sacrifice"]:
		if c.current_hp > best_hp:
			best_hp = c.current_hp
			best_sacrifice = c
	if best_sacrifice == null:
		return false
	var launch_damage: int = launcher.get_effective_attack() + best_hp
	for enemy: TCGCardInstance in enemy_board:
		if enemy.is_alive() and enemy.current_hp <= launch_damage:
			var sac_value: int = best_sacrifice.get_effective_attack() * 2 + best_sacrifice.current_hp
			var kill_value: int = enemy.get_effective_attack() * 2 + enemy.current_hp
			if kill_value > sac_value:
				return true
	return false

## AI: picks the best sacrifice from the candidate list.
## Prefers LAUNCHABLE (no cost). Otherwise picks the lowest-value friendly creature.
static func _ai_select_launch_target(candidates: Dictionary) -> TCGCardInstance:
	if not candidates["launchable"].is_empty():
		return candidates["launchable"][0]
	var worst: TCGCardInstance = null
	var worst_value: int = 999999
	for c: TCGCardInstance in candidates["sacrifice"]:
		var v: int = c.get_effective_attack() * 2 + c.current_hp
		if v < worst_value:
			worst_value = v
			worst = c
	return worst

## Rolls the authored PARRY chance; the counter's damage is resolved as a normal attack.
func _roll_parry(creature: TCGCardInstance) -> bool:
	if not creature.has_keyword(&"PARRY"):
		return false
	var parry: CardAbility = creature.find_active_ability_with_keyword(&"PARRY")
	var pct: int = parry.get_keyword_pct(100) if parry != null else 100
	return pct >= 100 or (pct > 0 and board_state.match_rng.randi() % 100 < pct)


## Resolves PICKPOCKET — a DEFENSE-stance ATTACK trigger. A thief that swings while braced has a
## its authored chance to lift one random equipped gear off the creature it hit, into its controller's hand.
## strip_gear() reverses the gear's stat bonuses on the victim before the card moves to hand.
##
## `thief` is the ATTACKER and `victim` the creature being attacked. This inverts what the keyword
## used to be — a reaction that punished whoever struck a braced thief — and the inversion is the
## point: a defensive reaction is only ever worth what the OPPONENT chooses to walk into, so a
## pickpocket board that the enemy simply declined to attack did nothing at all, and the keyword
## paid out best exactly when its carrier was already losing the exchange. As an attack trigger the
## thief spends its own turn and picks its own mark, which is what a thief is; the DEFENSE-stance
## gate keeps the cost real, since the swing lands at the (lower) defensive ability's numbers.
func _resolve_pickpocket(thief: TCGCardInstance, victim: TCGCardInstance, keyword_events: Array[Dictionary]) -> void:
	if board_state.match_rng.randf() >= float(thief.get_keyword_pct(&"PICKPOCKET")) / 100.0:
		return
	var gear_slots: Array[TCGCardInstance] = _equipped_gear_of(victim)
	if gear_slots.is_empty():
		return
	var stolen: TCGCardInstance = gear_slots[board_state.match_rng.randi() % gear_slots.size()]
	if victim.strip_gear(stolen):
		# Through the hand cap: a thief with a full hand still takes the gear off its victim, but
		# the piece is discarded rather than making an eighth card (TCGBoardState.add_to_hand).
		var kept: bool = board_state.add_to_hand(stolen, thief.controller_is_player)
		_record_steal(thief)
		gear_pickpocketed.emit(thief, victim, stolen)
		var fate: String = "" if kept else " — no room in hand, it is discarded"
		keyword_events.append({"keyword": "PICKPOCKET", "text": "PICKPOCKET: %s steals %s from %s!%s" % [thief.definition.card_name, stolen.definition.card_name, victim.definition.card_name, fate]})

## Resolves LOOT keyword on kill — its authored chance applies independently to each equipped piece.
func _resolve_loot(attacker: TCGCardInstance, target: TCGCardInstance) -> void:
	for gear_card: TCGCardInstance in _equipped_gear_of(target):
		if board_state.match_rng.randf() < float(attacker.get_keyword_pct(&"LOOT")) / 100.0:
			# The biggest overflow source there was: a kill on a fully-kitted creature rolls FOUR
			# separate steals, each of which used to append to the hand unconditionally.
			board_state.add_to_hand(gear_card, attacker.controller_is_player)
			_record_steal(attacker)
			gear_looted.emit(attacker, target, gear_card)
	# Clear gear from the dead creature
	target.equipped_weapon = null
	target.equipped_shield_gear = null
	target.equipped_armor = null
	target.equipped_amulet = null
	target.invalidate_printed_keywords()

## Resolves DISABLE_GEAR on a HIT — the target loses up to the authored number of equipped pieces, destroyed into
## its owner's graveyard. No roll: a scrapper that connects always takes something apart. The
## demolition twin of _resolve_pickpocket above, and the opposite destination to _resolve_loot's:
## nothing reaches the attacker's hand.
##
## WHICH piece is the ATTACKER's choice. A human attacker sets `attacker.disable_gear_choice` before
## committing the swing; anything that does not choose (the AI, the simulator, a relayed multiplayer
## attack, a mod) falls through to _pick_disable_gear's best-piece policy, so the rule is identical
## on every path and the choice never silently becomes "random". The pick is consumed here whether or
## not it was used, so a stale choice can never leak into the carrier's next attack.
##
## Unlike _resolve_loot this does NOT null the remaining slots. Everything the scrapper did not wreck
## is still equipped, so a LOOT carrier on the same body can still take it.
func _resolve_disable(attacker: TCGCardInstance, target: TCGCardInstance, keyword_events: Array[Dictionary]) -> void:
	var gear_slots: Array[TCGCardInstance] = _equipped_gear_of(target)
	var chosen: TCGCardInstance = attacker.disable_gear_choice
	attacker.disable_gear_choice = null
	if gear_slots.is_empty():
		return
	var pieces: int = mini(attacker.get_keyword_count(&"DISABLE_GEAR"), gear_slots.size())
	for index: int in range(pieces):
		if index > 0 or chosen == null or chosen not in gear_slots:
			chosen = _pick_disable_gear(gear_slots)
		gear_slots.erase(chosen)
		if destroy_gear(chosen, target, attacker):
			keyword_events.append({"keyword": "DISABLE_GEAR", "text": "DISABLE_GEAR: %s wrecks %s's %s!" % [
				attacker.definition.card_name, target.definition.card_name, chosen.definition.card_name]})


## The four permanent gear slots of `creature`, in slot order, skipping the empty ones. The single
## walk behind PICKPOCKET, DISABLE_GEAR and LOOT — they differ in what they do with a piece, never in
## which pieces are eligible.
func _equipped_gear_of(creature: TCGCardInstance) -> Array[TCGCardInstance]:
	var out: Array[TCGCardInstance] = []
	for gear: Variant in [
		creature.equipped_weapon,
		creature.equipped_shield_gear,
		creature.equipped_armor,
		creature.equipped_amulet,
	]:
		if gear != null:
			out.append(gear as TCGCardInstance)
	return out


## DISABLE_GEAR's default pick: the piece a competent attacker would break — the one contributing the most
## to the wearer. Scores the gear ability's stat grants plus a flat premium for carrying a keyword at
## all (a Ring of Shadows grants no stat and is still the best thing on the body), and breaks ties on
## spawn cost so the more expensive rig goes first.
##
## Deliberately a fixed policy rather than an AI call: it is the ENGINE's answer to "the attacker
## chooses", so the simulator, a relayed multiplayer attack and a mod all wreck the same piece the
## card text promises, with no personality or difficulty tier in the loop.
func _pick_disable_gear(gear_slots: Array[TCGCardInstance]) -> TCGCardInstance:
	var best: TCGCardInstance = gear_slots[0]
	var best_score: int = -1
	for gear: TCGCardInstance in gear_slots:
		var ability: CardAbility = gear.definition.get_gear_ability()
		var score: int = gear.get_spawn_cost()
		if ability != null:
			score += 2 * (absi(ability.damage_modifier) + absi(ability.shield_modifier)
				+ absi(ability.health_modifier) + absi(ability.speed_modifier))
			if ability.keyword != &"":
				score += 4
		if score > best_score:
			best_score = score
			best = gear
	return best

## Destroys one equipped gear card: off its holder, into the holder's graveyard, then OVERSHIELD_ON_GEAR_BREAK
## pays out. THE single chokepoint for gear destruction — the DISABLE_GEAR keyword and the "Scrap the
## Rig" special both route here, so no destruction can miss the scraphunter payout or the log line.
##
## Returns false when the card was not actually equipped on `holder` (nothing destroyed, nothing
## paid), so a caller can tell a real wreck from a no-op.
func destroy_gear(gear_card: TCGCardInstance, holder: TCGCardInstance, attacker: TCGCardInstance = null) -> bool:
	if gear_card == null or holder == null:
		return false
	if not holder.strip_gear(gear_card):
		return false
	board_state.move_to_graveyard(gear_card)
	stats.record_gear_destroyed(gear_card.owner_is_player)
	gear_disabled.emit(attacker, holder, gear_card)
	_resolve_scraphunter()
	return true

## OVERSHIELD_ON_GEAR_BREAK — +1 overshield to every living carrier on the board each time a piece of gear is
## destroyed, whoever owned it and whoever broke it. OVERSHIELD_ON_DEATH's twin (see _resolve_bonehunter for
## why the grant is an overshield rather than a raised maximum), counting wrecks instead of corpses.
##
## Board-wide and side-blind for the same reason OVERSHIELD_ON_DEATH is: the salvager works the debris field,
## not its own kills. Granting shield cannot kill anything, so calling this from inside the
## destruction path carries no re-entrancy risk.
func _resolve_scraphunter() -> void:
	for is_player: bool in [true, false]:
		for creature: TCGCardInstance in board_state.get_all_creatures(is_player):
			if not creature.is_alive() or not creature.has_keyword(&"OVERSHIELD_ON_GEAR_BREAK"):
				continue
			var src: Dictionary = EffectSource.describe_keyword_source(creature, &"OVERSHIELD_ON_GEAR_BREAK")
			creature.add_overshield(creature.get_keyword_count(&"OVERSHIELD_ON_GEAR_BREAK"), str(src["name"]), str(src["kind"]))
			scraphunter_triggered.emit(creature)

## Executive Rachel grants current allies a creature-local defense buff on each
## committed ATTACK action, including a miss. INSPIRE excludes its own carrier.
func _grant_attack_turn_buffs(attacker: TCGCardInstance) -> void:
	if not AuthoredActions.grants_attack_turn_defense(attacker):
		return
	for ally: TCGCardInstance in board_state.get_all_creatures(attacker.controller_is_player):
		if ally != attacker and ally.is_alive():
			board_state.bind_card(ally)
			ally.apply_buff_until_end_of_turn("defense", 1, "Imperial Decree", EffectSource.ALLY)


## Luminous Medic heals all adjacent Sirens once per action. Each recipient keeps
## the ordinary HEAL Living-type and suppression contracts, without an enemy hit.
func _resolve_adjacent_siren_heal(attacker: TCGCardInstance) -> void:
	var amount: int = AuthoredActions.adjacent_heal_amount(attacker)
	for recipient: TCGCardInstance in AuthoredActions.adjacent_heal_targets(attacker, board_state):
		var result: Dictionary = {"healed": 0, "hp_lost": 0, "shield_absorbed": 0,
			"killed": false, "overkill": 0, "total_damage": 0}
		var effective: int = HealResolver.resolve_heal(amount, recipient.get_effective_living_type())
		if effective > 0:
			result["healed"] = recipient.heal_up_to_max(effective)
			_record_healing(recipient, result["healed"])
		elif effective < 0 and not recipient.has_keyword(&"HEAL_IMMUNE"):
			var defense: Dictionary = recipient.resolve_incoming_damage(Constants.ElementType.HEAL,
				-effective, attacker.get_active_attack_type() == Constants.AttackType.MELEE,
				attacker.get_active_attack_type())
			result = recipient.take_damage(int(defense["damage"]))
			stats.record_damage_dealt(attacker.controller_is_player, Constants.ElementType.HEAL,
				int(result["hp_lost"]) + int(result["shield_absorbed"]))
		attack_resolved.emit(attacker, recipient, result)


## Resolves ordinary capped healing against Living targets; Mech is unaffected.
func _resolve_heal_attack(attacker: TCGCardInstance, target: TCGCardInstance, heal_amount: int, keyword_events: Array[Dictionary]) -> void:
	if target.definition.living_type == Constants.LivingType.MECH:
		# HEAL has no effect on Mech — emit a no-effect result
		var no_effect_result: Dictionary = {
			"shield_absorbed": 0, "hp_lost": 0, "killed": false,
			"overkill": 0, "total_damage": 0, "keyword_events": keyword_events,
		}
		attack_resolved.emit(attacker, target, no_effect_result)
		return

	# Living — heal the target (capped at max HP)
	var actual_heal: int = target.heal_up_to_max(heal_amount)
	if actual_heal > 0:
		_record_healing(target, actual_heal)
	var heal_result: Dictionary = {
		"shield_absorbed": 0, "hp_lost": 0, "killed": false,
		"overkill": 0, "total_damage": 0, "healed": actual_heal,
		"keyword_events": keyword_events,
	}
	attack_resolved.emit(attacker, target, heal_result)

	# SPLASH heal — heal adjacent allies for floor(heal_amount/2). One area keyword serves both
	# heals and damage: the ability's element decides which. (AOE_HEAL, which this branch used to
	# read as a synonym, is retired and aliases to SPLASH.)
	if attacker.has_keyword(&"SPLASH") and heal_amount > 0:
		_resolve_splash_heal(attacker, target, heal_amount)

## Resolves a Cleanse "attack": removes up to `count` negative element-token stacks from the
## target (Fire, Poison, Frost, Storm, Hex, Shred — every entry in element_stacks is a debuff),
## working across elements until `count` tokens have been stripped. Deals no damage or healing.
func _resolve_cleanse(attacker: TCGCardInstance, target: TCGCardInstance, count: int, keyword_events: Array[Dictionary]) -> void:
	var removed: int = 0
	var remaining: int = count
	# Iterate a stable copy of the keys — we mutate element_stacks as we go.
	for element: Constants.ElementType in target.element_stacks.keys():
		if remaining <= 0:
			break
		var have: int = target.element_stacks.get(element, 0)
		if have <= 0:
			continue
		var dec: int = mini(have, remaining)
		var new_val: int = have - dec
		if new_val <= 0:
			target.element_stacks.erase(element)
		else:
			target.element_stacks[element] = new_val
		removed += dec
		remaining -= dec

	# NOTE: the battle controller logs the CLEANSE line explicitly from the "cleansed" field,
	# so we don't push a duplicate into keyword_events here.
	var cleanse_result: Dictionary = {
		"shield_absorbed": 0, "hp_lost": 0, "killed": false,
		"overkill": 0, "total_damage": 0, "cleansed": removed,
		"keyword_events": keyword_events,
	}
	attack_resolved.emit(attacker, target, cleanse_result)

## Resolves an EMPOWER_ICON compatibility action: its carrier permanently empowers a friendly Icon, reading the
## grant from the active ability's modifier fields (any combination of damage/shield/speed/health).
## Each non-zero field becomes a PERMANENT stat buff on the target (accumulates all match). Deals no
## damage or healing. The "research_buff" result field drives the floating "+N" stat tokens / log.
func _resolve_research_attack(attacker: TCGCardInstance, target: TCGCardInstance, ability: CardAbility) -> void:
	var grants: Array[Dictionary] = []
	if ability.damage_modifier > 0:
		target.apply_permanent_buff("attack", ability.damage_modifier)
		grants.append({"stat": "attack", "amount": ability.damage_modifier})
	if ability.shield_modifier > 0:
		target.apply_permanent_buff("defense", ability.shield_modifier)
		grants.append({"stat": "defense", "amount": ability.shield_modifier})
	if ability.speed_modifier > 0:
		target.apply_permanent_buff("speed", ability.speed_modifier)
		grants.append({"stat": "speed", "amount": ability.speed_modifier})
	if ability.health_modifier > 0:
		target.apply_permanent_buff("hp", ability.health_modifier)
		grants.append({"stat": "hp", "amount": ability.health_modifier})

	var events: Array[Dictionary] = [{
		"keyword": "EMPOWER_ICON",
		"text": "EMPOWER_ICON: %s empowers %s" % [attacker.definition.card_name, target.definition.card_name],
	}]
	var research_result: Dictionary = {
		"shield_absorbed": 0, "hp_lost": 0, "killed": false,
		"overkill": 0, "total_damage": 0, "research_buff": grants,
		"keyword_events": events,
	}
	attack_resolved.emit(attacker, target, research_result)


## EMPOWER_ICON is the spend-action Tutelage contract. The separately authored AMPLIFY passive
## scales BROADCAST auras and is deliberately not admitted here.
func _is_valid_empower_icon_target(attacker: TCGCardInstance, chosen_stance: Constants.Stance,
		target: TCGCardInstance, side: bool) -> bool:
	if board_state == null or attacker == null or attacker.definition == null \
			or target == null or target == attacker:
		return false
	if chosen_stance != Constants.Stance.ATTACK:
		return false
	var ability: CardAbility = attacker.definition.attack_ability
	return ability != null and ability.keyword == &"EMPOWER_ICON" \
		and board_state.get_all_creatures(side).has(attacker) \
		and board_state.get_all_creatures(side).has(target) and target.is_alive() \
		and target.definition != null and target.definition.card_class == Constants.CardClass.ICON \
		and target.can_be_targeted_by(side)


func validate_empower_icon(side: bool, attacker: TCGCardInstance,
		chosen_stance: Constants.Stance, target: TCGCardInstance) -> Dictionary:
	# Common admission owns no-match/phase/side/ownership/stance/action-budget checks and recognizes
	# only a valid EMPOWER_ICON ally as an alternate attack target.
	var common: Dictionary = validate_attack(side, attacker, chosen_stance, target, false)
	if not common.ok:
		if common.reason != &"invalid_target":
			return common
		return {"ok": false, "reason": &"invalid_empower_target"}
	if not _is_valid_empower_icon_target(attacker, chosen_stance, target, side):
		return {"ok": false, "reason": &"invalid_empower_target"}
	return common


func _commit_empower_icon(side: bool, attacker: TCGCardInstance,
		chosen_stance: Constants.Stance, target: TCGCardInstance) -> Dictionary:
	var admission: Dictionary = validate_empower_icon(side, attacker, chosen_stance, target)
	if not admission.ok:
		return admission
	return _commit_attack(side, attacker, chosen_stance, target, false)

## Core legality for Cannabilize, shared by local resolution, remote validation, and the AI pick.
## Subclass is the authored Skeleton family contract; the Giant cannot eat itself.
func _is_valid_cannibalize_target(
	attacker: TCGCardInstance, target: TCGCardInstance, side: bool
) -> bool:
	return attacker != null and target != null and target != attacker and target.is_alive() \
		and target.definition != null and target.definition.subclass.to_lower() == "skeleton" \
		and board_state.get_all_creatures(side).has(attacker) \
		and board_state.get_all_creatures(side).has(target)


## Picks renewable / already-unavailable Skeletons before live attackers. A Bonehunter makes the
## sacrifice still more valuable, but Restless Bones alone is enough to enable the loop next turn.
func _ai_select_cannibalize_target(
	attacker: TCGCardInstance, side: bool
) -> TCGCardInstance:
	var has_bonehunter: bool = false
	for ally: TCGCardInstance in board_state.get_all_creatures(side):
		if ally != attacker and ally.is_alive() and ally.has_keyword(&"OVERSHIELD_ON_DEATH"):
			has_bonehunter = true
			break
	var best: TCGCardInstance = null
	var best_score: int = -999999
	for candidate: TCGCardInstance in board_state.get_all_creatures(side):
		if not _is_valid_cannibalize_target(attacker, candidate, side):
			continue
		var renewable: bool = candidate.has_intrinsic_keyword(&"RESTLESS_BONES")
		if not renewable and not has_bonehunter:
			continue
		var score: int = candidate.current_hp - candidate.get_effective_attack() * 3
		if not candidate.can_act_in_combat():
			score += 100
		if renewable:
			score += 30
		if has_bonehunter:
			score += 20
		if score > best_score:
			best_score = score
			best = candidate
	return best


func _resolve_cannibalize(
	attacker: TCGCardInstance, sacrifice: TCGCardInstance, ability: CardAbility
) -> void:
	var hp_taken: int = sacrifice.current_hp
	_handle_creature_death(sacrifice)
	attacker.add_overheal(hp_taken, ability.ability_name, EffectSource.SELF)
	var cannibalize_result: Dictionary = {
		"shield_absorbed": 0,
		"hp_lost": 0,
		"killed": true,
		"overkill": 0,
		"total_damage": 0,
		"sacrificed": true,
		"overheal": hp_taken,
		"keyword_events": [{
			"keyword": "CANNIBALIZE",
			"text": "CANNIBALIZE: %s sacrifices %s for +%d overhealth" % [
				attacker.definition.card_name, sacrifice.definition.card_name, hp_taken],
		}],
	}
	attack_resolved.emit(attacker, sacrifice, cannibalize_result)

## Auto-switches AUTO_BRACE creatures to DEFENSE stance after combat. (ACROBAT was an
## alias of it; retired, it maps to AUTO_BRACE at load.)
## Called at the start of _execute_end_phase() so the stance is set before the opponent's turn.
func _post_combat_graceful_transitions(is_current: bool) -> void:
	for creature: TCGCardInstance in board_state.get_all_creatures(is_current):
		# AUTO_BRACE may come from the creature's own ability (Skydancer Rachel) or from
		# equipped gear (Shadow Cloak). has_keyword() covers BOTH — its per-stance printed set scans
		# the gear slots too — so the third, stance-blind arm that used to sit here was redundant for
		# gear and wrong for everything else. Removed in 0.6.2 with the rest of the bypasses.
		#
		# CONSEQUENCE, deliberately not special-cased: this hook exists to brace a creature that is
		# ATTACKING, so a carrier printing the keyword on its DEFENSE slot can never trigger it — the
		# keyword is not live in the stance the check runs in. Every shipped carrier prints it on the
		# passive slot (always live) except s26_mf_big_daddy_ghot, whose passive is occupied by VALOR.
		# Ghot therefore no longer auto-braces. That is an authoring mismatch, not an engine one: the
		# fix is to move the keyword to a slot that is live when it needs to read, which is a
		# designer's call about what Ghot gives up.
		if creature.has_keyword(&"AUTO_BRACE"):
			if creature.stance != Constants.Stance.DEFENSE:
				creature.switch_stance(Constants.Stance.DEFENSE)
				board_state.mark_auras_dirty()
				creature_state_changed.emit(creature, creature.creature_state)

# ---------------------------------------------------------------------------
# END phase — automatic
# ---------------------------------------------------------------------------

func _execute_end_phase() -> void:
	_state_revision += 1
	# Bank exactly what the active side did not spend. There is deliberately no ceiling or expiry;
	# its next DRAW adds new base/bonus income to this remainder.
	spawn_point_banks[is_player_turn] = active_spawn_points
	stats.record_turn_end_economy(is_player_turn, active_spawn_points)
	# AUTO_BRACE: auto-switch to DEFENSE after the current player's
	# combat phase ends. Happens before END phase effects so the creature is in DEFENSE
	# stance when the opponent's combat phase begins next turn.
	_post_combat_graceful_transitions(is_player_turn)

	current_phase = Constants.TurnPhase.END
	phase_changed.emit(current_phase)

	# The ELEMENTAL SURGE lasts exactly the turn it was cast on, so it expires with that turn — not
	# on the caster's NEXT turn start, which would leave it live through the opponent's whole turn
	# and quietly make it a two-turn buff.
	board_state.clear_element_attack_bonus(is_player_turn)
	# Turn-start price auras have the same lifetime: after the active side banks its points, it can no
	# longer play cards at the captured price. Clearing also keeps the player popup honest while the
	# opponent acts; the next owner DRAW will take a fresh stance snapshot.
	board_state.turn_spawn_cost_reductions[is_player_turn] = {}
	board_state.turn_spawn_cost_reduction_scopes[is_player_turn] = []
	board_state.turn_spawn_cost_reduction_effects[is_player_turn] = []

	# Process ALL creatures on both sides
	var all_creatures: Array[TCGCardInstance] = []
	all_creatures.append_array(board_state.get_all_creatures(true))
	all_creatures.append_array(board_state.get_all_creatures(false))

	# Element pips proc once per FULL ROUND (every other turn), at the start of the owner's
	# turn — not once per game-turn. A round is two game-turns (one per player), so ticking
	# every END phase would proc each creature's pips twice before its controller acts again.
	# We resolve ticks only for the side whose turn is about to BEGIN (not is_player_turn,
	# since the flip happens below). Resolving "right before your turn" reads as "at the start
	# of your turn", and keeps frost/storm freezes landing on the creature that's about to act
	# (cleared again at the END of that same turn in step 5).
	_resolve_environment_upkeep(not is_player_turn)
	var upkeep_creatures: Array[TCGCardInstance] = board_state.get_all_creatures(not is_player_turn)

	# 1. Element stack effects tick (via EffectElements)
	for card: TCGCardInstance in upkeep_creatures:
		if not card.is_alive():
			continue
		var tick_results: Dictionary = EffectElements.resolve_element_ticks(card, true)
		_resolve_storm_arc(card)
		if tick_results.has("fire"):
			burn_tick.emit(card, tick_results["fire"]["stacks"], tick_results["fire"])
		if tick_results.has("sanguine"):
			sanguine_drain.emit(card, tick_results["sanguine"]["hp_lost"])
		if tick_results.has("frost") and tick_results["frost"].get("frozen", false):
			creature_frozen.emit(card)
		if tick_results.has("storm"):
			storm_tick.emit(card, tick_results["storm"]["stacks"], tick_results["storm"])

	# 2. Poison ticks (true damage, via EffectElements) — same once-per-round upkeep side
	for card: TCGCardInstance in upkeep_creatures:
		if not card.is_alive():
			continue
		var poison_result: Dictionary = EffectElements.resolve_poison_tick(card)
		# ROTBORN transmutes the tick into healing — fold it into lifetime healing stats.
		if poison_result.get("healed", 0) > 0:
			_record_healing(card, poison_result["healed"])
		if poison_result["stacks"] > 0:
			poison_tick.emit(card, poison_result["stacks"], poison_result)

	# 3. Decay element stacks — only on the side that just procced, so stacks decay in lockstep
	# with their procs (once per round) rather than draining twice as fast.
	for card: TCGCardInstance in upkeep_creatures:
		EffectElements.decay_all_stacks(card)

	# 3b. Expire potions — once per round on the same upkeep side as element decay (NOT
	# all_creatures, which would drain them twice as fast). A potion equipped on the holder's
	# turn N is still active on turn N+1 and is discarded just before turn N+2, so it lasts
	# Constants.POTION_DURATION_TURNS of the holder's own turns.
	# Runs AFTER stack decay (step 3) on purpose: a poison pip applied here survives to be ticked
	# next round rather than being decayed away in the same pass.
	for card: TCGCardInstance in upkeep_creatures:
		# Check the slot BEFORE ticking — tick_consumable() returns null both for "no potion" and
		# "survived", so this is what makes the two cases distinguishable below.
		if card.equipped_consumable == null:
			continue
		var expired_potion: TCGCardInstance = card.tick_consumable()
		if expired_potion != null:
			board_state.move_to_graveyard(expired_potion)
			consumable_expired.emit(card, expired_potion)
		else:
			# Survived the tick, so it procs again. The expiring tick deliberately does NOT proc,
			# which is what keeps the total at exactly POTION_DURATION_TURNS (equip + N-1 ticks).
			_proc_consumable_upkeep(card)

	# 4. Tick buffs
	for card: TCGCardInstance in all_creatures:
		card.tick_buffs()
	# Board-owned Special auras share the same doubled game-turn clock. They tick after creature
	# buffs so cast-time recipients and later arrivals expire on the same END boundary.
	board_state.tick_board_auras()

	# 4b. OVERHEAL_PER_UNSPENT_TURN — the Trashfighter Witches bank whatever combat sub-turns they did not spend as
	# overheal. Runs HERE, at the end of the turn, because "unspent" is only knowable once combat is
	# over, and BEFORE step 5 decrements lost_turn_count so a stun that cost the witch turns has
	# already shrunk the payout it is about to collect.
	var root_events: Array = []
	TCGUpkeepResolver.run_take_root(board_state, is_player_turn, root_events)
	for root_ev: Dictionary in root_events:
		take_root_banked.emit(root_ev["creature"], int(root_ev["overheal"]))

	# 4c. Multiply (the Deer Herd's MAX_HEAL growth) banks its authored amount only when its carrier made no
	# combat action this turn, to be collected at the next upkeep. Remaining speed is irrelevant: one
	# attack forfeits the whole bonus, and "unspent" is only knowable once combat is over.
	TCGUpkeepResolver.bank_multiply_turns(board_state, is_player_turn)

	# 5. Clear stun/frost on current player's creatures; decrement LAUNCHER lost_turn_count.
	# Each real recovery is surfaced via creature_status_cleared — a stun's arrival has always been
	# logged, but its wear-off never was, so "why can it attack again?" had no answer in the log.
	for card: TCGCardInstance in board_state.get_all_creatures(is_player_turn):
		var was_stunned: bool = card.is_stunned
		var was_frozen: bool = card.is_frozen
		if card.lost_turn_count > 0:
			card.lost_turn_count -= 1
			# Keep is_stunned true if turns remain, clear it when counter hits 0. The stun's source
			# attribution is preserved while it lasts and cleared with it by clear_stun().
			if card.lost_turn_count > 0:
				card.is_stunned = true
			else:
				card.clear_stun()
		else:
			card.clear_stun()
		card.clear_freeze()
		var stun_cleared: bool = was_stunned and not card.is_stunned
		if stun_cleared or was_frozen:
			creature_status_cleared.emit(card, stun_cleared, was_frozen)

	# Cleanup dead
	_cleanup_dead_creatures()

	# 6. Check win condition
	if _check_hp_death():
		return

	# 7. Pass turn
	is_player_turn = not is_player_turn
	# AI-vs-AI matches normally recurse through complete turns synchronously. Very long matches can
	# outgrow GDScript's call stack before fatigue decides them, so the simulator opts into bounded
	# chunks and resumes through _begin_turn() after the stack has unwound. Production leaves this 0.
	if ai_turn_chunk_size > 0 and current_turn % ai_turn_chunk_size == 0:
		return
	_begin_turn()

# ---------------------------------------------------------------------------
# Death and cleanup
# ---------------------------------------------------------------------------

## The single chokepoint for a creature dying. Statuses are wiped ON THE WAY IN to the graveyard, so
## a corpse never carries the stun, freeze, element stacks, buffs or broken shields it died holding —
## which is what a resurrection would otherwise hand straight back to the raised creature. See
## TCGCardInstance.clear_combat_status.
## TAUNT_ON_HIT — transfixes `target` onto `attacker`, releasing whoever that attacker held before.
##
## ONE victim at a time is the whole shape of the keyword: it is a redirect, not a board screen, so
## a carrier that hits a second creature lets the first one go. Without the release pass a Flowdancer
## that swung twice would hold two enemies at once and creep back toward the board-wide TAUNT this
## was split out of.
func _apply_mesmerize(attacker: TCGCardInstance, target: TCGCardInstance, events: Array[Dictionary]) -> void:
	if target.mesmerized_by == attacker:
		return
	for enemy: TCGCardInstance in board_state.get_all_creatures(target.controller_is_player):
		if enemy.mesmerized_by == attacker:
			enemy.mesmerized_by = null
	target.mesmerized_by = attacker
	events.append({"keyword": "TAUNT_ON_HIT", "text": "TAUNT_ON_HIT: %s is transfixed — it can only attack %s" % [
		target.definition.card_name, attacker.definition.card_name]})

func _handle_creature_death(card: TCGCardInstance) -> void:
	# Capture the square the death happened on BEFORE the corpse leaves the board — creature_killed
	# fires once the card is already in the graveyard, so this is the only record of where it stood.
	# Read back via get_death_position() (log lines, event recorder). Keyed by instance; a
	# resurrected creature that dies again simply overwrites its entry.
	var death_pos: Dictionary = board_state.find_card_position(card)
	if not death_pos.is_empty():
		_last_death_positions[card] = death_pos
	_record_creature_slain(card)
	# FERAL_VENGEANCE — each living carrier on the dead creature's own side gains speed for one turn.
	# Enemy deaths do not trigger it. The corpse itself is excluded.
	for ally: TCGCardInstance in board_state.get_all_creatures(card.owner_is_player):
		if ally == card or not ally.is_alive() or not ally.has_keyword(&"FERAL_VENGEANCE"):
			continue
		var vsrc: Dictionary = EffectSource.describe_keyword_source(ally, &"FERAL_VENGEANCE")
		ally.record_ally_slain(str(vsrc["name"]), str(vsrc["kind"]), ally.get_keyword_count(&"FERAL_VENGEANCE"))
		feral_vengeance_triggered.emit(ally)
	# Gear still worn by the corpse is destroyed with it — the third source of the destroyed-gear
	# stat, and by far the largest. Counted HERE rather than at the graveyard, because a piece can
	# reach a graveyard several other ways that are not destruction (a RECYCLE pull puts it back in a
	# hand, a LOOT steal moves it to the killer's). Both DISABLE_GEAR and LOOT have already run by the
	# time a death reaches this function, so anything wrecked or pocketed is out of these slots and
	# cannot be double-counted. The potion is included: it is gear, and it burns with the body.
	for worn: Variant in [card.equipped_weapon, card.equipped_shield_gear, card.equipped_armor,
			card.equipped_amulet, card.equipped_consumable]:
		var worn_gear: TCGCardInstance = worn as TCGCardInstance
		if worn_gear != null:
			stats.record_gear_destroyed(worn_gear.owner_is_player)
	card.clear_combat_status()
	# A dead mesmerizer releases its victim, and a dead victim stops pointing at anyone.
	# get_valid_targets re-validates the reference anyway, but clearing it here is what keeps the
	# preview's Active Effects column from listing a spell whose caster is already in the graveyard.
	card.mesmerized_by = null
	for side: bool in [true, false]:
		for other: TCGCardInstance in board_state.get_all_creatures(side):
			if other.mesmerized_by == card:
				other.mesmerized_by = null
	board_state.move_to_graveyard(card)
	_resolve_bonehunter(card)
	# Losing a body removes whatever aura it broadcast and breaks the adjacency of its neighbours,
	# so survivors on BOTH sides may gain or lose bonuses. Marked after OVERSHIELD_ON_DEATH so its permanent
	# shield grant is not clamped by a stale effective-shield reading.
	board_state.mark_auras_dirty()
	creature_killed.emit(card)

## OVERSHIELD_ON_DEATH — +1 shield to every living carrier on the board each time ANY creature dies, friendly
## or foe. The bonehunter picks over every corpse on the field, not just the ones it made: it does
## not need to land the kill, and its own allies dying feed it too.
##
## The grant is an OVERSHIELD, not a permanent maximum: it raises the buffer and its cap without
## raising the printed shield stat, and it is eroded by damage and never regenerated (see
## TCGCardInstance.overshield). It used to raise the MAX via add_kill_bonus("shield"), which meant
## reset_shields() refilled the entire accumulated stack every upkeep — an unanswered Bonehunter grew
## without bound and chipping at it achieved nothing. Now the corpses still pile the armour on, but
## every point of damage that lands is a point it has to earn back.
##
## Sits in _handle_creature_death because that is the single chokepoint every death routes through —
## attack kills, splash, momentum hops, specials, element ticks and the end-of-phase cleanup sweep
## all arrive here, so no death can miss the trigger. (It used to be an attack-kill trigger beside
## BLOODLUST, which only saw the attacker's own swing.)
##
## `dead_card` is excluded: a bonehunter does not harvest itself. Granting shield cannot kill
## anything, so there is no re-entrancy risk from calling this inside the death handler.
func _resolve_bonehunter(dead_card: TCGCardInstance) -> void:
	for is_player: bool in [true, false]:
		for creature: TCGCardInstance in board_state.get_all_creatures(is_player):
			if creature == dead_card or not creature.is_alive():
				continue
			if not creature.has_keyword(&"OVERSHIELD_ON_DEATH"):
				continue
			if creature.definition.id == &"sl_bonehunter_squatch":
				if dead_card.controller_is_player != creature.controller_is_player or dead_card.definition.subclass.to_lower() != "skeleton" or creature.overshield >= 4:
					continue
			var src: Dictionary = EffectSource.describe_keyword_source(creature, &"OVERSHIELD_ON_DEATH")
			# add_overshield raises the buffer AND its cap together, so the point is live for the
			# rest of the current combat without a separate current_shield bump.
			var grant: int = creature.get_keyword_count(&"OVERSHIELD_ON_DEATH")
			if creature.definition.id == &"sl_bonehunter_squatch": grant = mini(grant, 4 - creature.overshield)
			creature.add_overshield(grant, str(src["name"]), str(src["kind"]))
			bonehunter_triggered.emit(creature)

## Board positions of dead creatures, captured in _handle_creature_death just before the corpse
## moved to the graveyard. {instance: {row, slot, is_player}}; reset per match in setup_match.
var _last_death_positions: Dictionary = {}

## The square a dead creature stood on when it died ({row, slot, is_player}), or {} if unknown.
## Lets the combat log / event recorder name the square after creature_killed, which fires once
## the card is already off the board.
func get_death_position(card: TCGCardInstance) -> Dictionary:
	return _last_death_positions.get(card, {})

# Thin delegates into TCGMatchStats — kept so the ~40 internal call sites
# stay short; the tallying semantics live on the stats object.

func _record_creature_slain(card: TCGCardInstance) -> void:
	stats.record_creature_slain(card)

## Single chokepoint for "an elemental effect landed on a creature": tallies it for the Stats
## screen and then emits element_stack_applied for the UI. Every stack application routes
## through here.
func _emit_element_stack(target: TCGCardInstance, element: Constants.ElementType, new_count: int) -> void:
	stats.record_element_effect(target, element)
	element_stack_applied.emit(target, element, new_count)

func _record_healing(card: TCGCardInstance, amount: int) -> void:
	stats.record_healing(card, amount)

func _record_resisted(card: TCGCardInstance, amount: int) -> void:
	stats.record_resisted(card, amount)

func _count_resurrections(results: Dictionary) -> void:
	stats.count_resurrections(results, board_state)

func _record_dodge(dodger: TCGCardInstance) -> void:
	stats.record_dodge(dodger)

func _record_stun(victim: TCGCardInstance, turns: int = 1) -> void:
	stats.record_stun(victim, turns)

func _record_steal(thief: TCGCardInstance, count: int = 1) -> void:
	stats.record_steal(thief, count)

func _cleanup_dead_creatures() -> void:
	for is_player: bool in [true, false]:
		for card: TCGCardInstance in board_state.get_all_creatures(is_player):
			if not card.is_alive():
				_handle_creature_death(card)

# ---------------------------------------------------------------------------
# Win/loss checks
# ---------------------------------------------------------------------------

## The first player to reach zero loses. HP setters preserve that result through a compound
## effect, so no seat-priority tie rule is needed and repeated checks cannot emit another result.
func _check_hp_death(cause: String = "face_lethal") -> bool:
	if match_state != MatchState.IN_PROGRESS:
		return match_state in [MatchState.VICTORY, MatchState.DEFEAT]
	var defeated: int = board_state.get_defeated_side()
	if defeated == -1:
		return false
	_end_match("defeat" if defeated == 1 else "victory", cause)
	return true

func _end_match(result: String, cause: String = "face_lethal") -> void:
	if match_state != MatchState.IN_PROGRESS or board_state.get_defeated_side() == -1:
		return
	# Close all input/clock waits before notifying listeners; the result is final.
	_turn_timing_active = false
	awaiting_remote_play = false
	awaiting_remote_combat = false
	match result:
		"victory":
			match_state = MatchState.VICTORY
		_:
			match_state = MatchState.DEFEAT
	# Closing board sample, so the review's timeline ends on the state that decided the match rather
	# than on the last turn boundary before it. Emitted BEFORE match_ended: the post-game screen is
	# built from that signal and reads the finished timeline.
	last_end_cause = cause
	stats.record_match_outcome(cause, result == "victory", player_goes_first)
	stats.record_board_sample(current_turn, board_state)
	_recovery_complete_if_safe()
	match_ended.emit(result)
	match_ended_detailed.emit(result, cause)

func _emit_area_hit(attacker: TCGCardInstance, primary: TCGCardInstance, target: TCGCardInstance, shape: int, result: Dictionary) -> void:
	result["area_pattern"] = shape
	splash_resolved.emit(attacker, primary, target, result)

# Completed-action recovery observation; observers never drive gameplay.
func request_purchase_draw() -> bool:
	var tracked := _recovery_begin({"type": "paid_draw"}, true)
	var result: bool = _recovery_impl_request_purchase_draw()
	_recovery_finish(tracked, result)
	return result

func request_spawn(hand_index: int, row: Constants.BoardRow, slot: int) -> bool:
	var tracked := _recovery_begin({"type": "spawn", "card": _recovery_hand_reference(hand_index), "slot": slot}, true)
	var result: bool = _recovery_impl_request_spawn(hand_index, row, slot)
	_recovery_finish(tracked, result)
	return result

func request_equip_gear(hand_index: int, target_creature: TCGCardInstance) -> bool:
	var tracked := _recovery_begin({"type": "equip", "card": _recovery_hand_reference(hand_index), "target": _recovery_card_reference(target_creature)}, true)
	var result: bool = _recovery_impl_request_equip_gear(hand_index, target_creature)
	_recovery_finish(tracked, result)
	return result

func request_play_special(hand_index: int, target: Variant = null, aux: Variant = null) -> bool:
	var tracked := _recovery_begin({"type": "special", "card": _recovery_hand_reference(hand_index), "target": _recovery_card_reference(target) if target is TCGCardInstance else null, "aux": _recovery_auxiliary(aux)}, true)
	var result: bool = _recovery_impl_request_play_special(hand_index, target, aux)
	_recovery_finish(tracked, result)
	return result

func request_attack(attacker: TCGCardInstance, chosen_stance: Constants.Stance, target: TCGCardInstance, direction: int = 1) -> void:
	var tracked := _recovery_begin({"type": "attack", "actor": _recovery_card_reference(attacker), "stance": chosen_stance, "target": _recovery_card_reference(target) if target != null else null, "direction": direction}, true)
	var revision := _state_revision
	var previous_state := match_state
	_recovery_impl_request_attack(attacker, chosen_stance, target, direction)
	_recovery_finish(tracked, _state_revision != revision or match_state != previous_state)

func request_conjure_minion(attacker: TCGCardInstance, chosen_stance: Constants.Stance, source_is_player: bool, chosen: TCGCardInstance = null) -> bool:
	var tracked := _recovery_begin({"type": "conjure", "actor": _recovery_card_reference(attacker), "stance": chosen_stance, "source_side": source_is_player, "chosen": _recovery_card_reference(chosen) if chosen != null else null}, true)
	var result: bool = _recovery_impl_request_conjure_minion(attacker, chosen_stance, source_is_player, chosen)
	_recovery_finish(tracked, result)
	return result

func request_recycle_gear(attacker: TCGCardInstance, chosen_stance: Constants.Stance, source_is_player: bool, chosen: TCGCardInstance = null) -> bool:
	var tracked := _recovery_begin({"type": "recycle", "actor": _recovery_card_reference(attacker), "stance": chosen_stance, "source_side": source_is_player, "chosen": _recovery_card_reference(chosen) if chosen != null else null}, true)
	var result: bool = _recovery_impl_request_recycle_gear(attacker, chosen_stance, source_is_player, chosen)
	_recovery_finish(tracked, result)
	return result

func request_restless_bones(creature: TCGCardInstance) -> bool:
	var tracked := _recovery_begin({"type": "restless", "actor": _recovery_card_reference(creature)}, true)
	var result: bool = _recovery_impl_request_restless_bones(creature)
	_recovery_finish(tracked, result)
	return result

func request_launch_attack(launcher: TCGCardInstance, stance: Constants.Stance, sacrifice: TCGCardInstance, target: TCGCardInstance) -> void:
	var tracked := _recovery_begin({"type": "launch", "actor": _recovery_card_reference(launcher), "stance": stance, "sacrifice": _recovery_card_reference(sacrifice), "target": _recovery_card_reference(target)}, true)
	var revision := _state_revision
	var previous_state := match_state
	_recovery_impl_request_launch_attack(launcher, stance, sacrifice, target)
	_recovery_finish(tracked, _state_revision != revision or match_state != previous_state)

func request_stance(side: bool, attacker: TCGCardInstance, chosen_stance: Constants.Stance) -> Dictionary:
	var tracked := _recovery_begin({"type": "stance", "actor": _recovery_card_reference(attacker), "stance": chosen_stance}, side)
	var result: Dictionary = _recovery_impl_request_stance(side, attacker, chosen_stance)
	_recovery_finish(tracked, result.get("ok", false))
	return result

func request_end_play_phase() -> void:
	var tracked := _recovery_begin({"type": "end_turn"}, true)
	_recovery_impl_request_end_play_phase()
	_recovery_finish(tracked, true)

func request_skip_combat() -> void:
	var tracked := _recovery_begin({"type": "end_turn"}, true)
	_recovery_impl_request_skip_combat()
	_recovery_finish(tracked, true)

func request_advance_to_end_phase() -> void:
	var tracked := _recovery_begin({"type": "end_turn"}, true)
	_recovery_impl_request_advance_to_end_phase()
	_recovery_finish(tracked, true)

func concede(losing_side: bool, cause: String = "forfeit") -> void:
	var tracked := _recovery_begin({"type": "concede", "cause": cause}, losing_side)
	var previous_state := match_state
	_recovery_impl_concede(losing_side, cause)
	_recovery_finish(tracked, match_state != previous_state)

func force_end_turn() -> void:
	var tracked := _recovery_begin({"type": "timeout"}, true)
	_recovery_impl_force_end_turn()
	_recovery_finish(tracked, true)

func _recovery_card_reference(card: TCGCardInstance) -> Dictionary:
	if card == null or board_state == null: return {}
	for side: bool in [true, false]:
		for zone: String in ["front_row", "back_row", "hand", "deck", "graveyard"]:
			var cards: Array = board_state.get(("player_" if side else "opponent_") + zone)
			var index := cards.find(card)
			if index >= 0: return {"side": side, "zone": zone, "index": index, "definition": str(card.definition.id)}
	return {}

func _recovery_hand_reference(index: int) -> Dictionary:
	return _recovery_card_reference(board_state.player_hand[index]) if board_state != null and index >= 0 and index < board_state.player_hand.size() else {}

func _recovery_auxiliary(value: Variant) -> Variant:
	if value == null: return null
	if value is TCGCardInstance: return {"kind": "card", "value": _recovery_card_reference(value)}
	if value is Array:
		var references := []
		for card: Variant in value:
			if not card is TCGCardInstance: return {"kind": "unsupported", "value": null}
			references.append(_recovery_card_reference(card))
		return {"kind": "cards", "value": references}
	if value is Dictionary and value.size() == 1 and value.has("direction"):
		return {"kind": "direction", "value": value.direction}
	return {"kind": "unsupported", "value": null}

func _recovery_begin(command: Dictionary, player_side: bool = true) -> bool:
	if not player_side or not _recovery_pending_command.is_empty() or remote_opponent or remote_player_one or player_ai != null or action_gate.is_valid(): return false
	if match_state != MatchState.IN_PROGRESS or not is_player_turn or current_phase != Constants.TurnPhase.PLAY or not _waiting_for_player_combat: return false
	# Observers opt in; detached verifier managers carry no observer and incur no tape allocation.
	if recovery_command_started.get_connections().is_empty() and recovery_command_completed.get_connections().is_empty(): return false
	_recovery_pending_command = command.duplicate(true)
	_recovery_pending_command.clock_before = {"remaining": _turn_time_left, "active": _turn_timing_active}
	_recovery_command_depth = 1
	recovery_command_started.emit(_recovery_pending_command.duplicate(true))
	return true

func _recovery_finish(tracked: bool, accepted: bool) -> void:
	if accepted: _settle_human_action_boundary()
	if not tracked: return
	_recovery_command_depth = 0
	if not accepted:
		var rejected := _recovery_pending_command
		_recovery_pending_command = {}
		recovery_command_rejected.emit(rejected)
		return
	_recovery_complete_if_safe()

func _recovery_complete_if_safe() -> void:
	if _recovery_command_depth > 0 or _direct_volley_active: return
	_settle_human_action_boundary()
	if _recovery_pending_command.is_empty(): return
	if match_state == MatchState.IN_PROGRESS and (not is_player_turn or current_phase != Constants.TurnPhase.PLAY or not _waiting_for_player_combat): return
	if match_state not in [MatchState.IN_PROGRESS, MatchState.VICTORY, MatchState.DEFEAT]: return
	var command := _recovery_pending_command
	_recovery_pending_command = {}
	command.clock_after = {"remaining": _turn_time_left, "active": _turn_timing_active}
	recovery_command_completed.emit(command)

## One authoritative selected volley. Presentation may request pacing, but no save/input boundary
## exists between hits. All selected swings land before the terminal check, including overkill.
func _begin_direct_volley(selected: Array[TCGCardInstance]) -> Dictionary:
	if match_state != MatchState.IN_PROGRESS or not is_player_turn or current_phase != Constants.TurnPhase.PLAY or not _waiting_for_player_combat or _direct_volley_active or remote_player_one or is_local_paused():
		return {"ok": false, "reason": "not_waiting"}
	if board_state.has_face_blocker(false) or (action_gate.is_valid() and bool(action_gate.call())): return {"ok": false, "reason": "blocked"}
	var ordered: Array[TCGCardInstance] = []
	for card: TCGCardInstance in selected:
		if card == null or ordered.has(card) or not board_state.get_all_creatures(true).has(card) or not card.can_attack() or not AttackerCapabilities.can_attack_face(card) or AuthoredActions.has_adjacent_heal(card):
			return {"ok": false, "reason": "invalid_attacker"}
		ordered.append(card)
	ordered.clear()
	for card: TCGCardInstance in board_state.get_all_creatures(true):
		if selected.has(card): ordered.append(card)
	if ordered.is_empty(): return {"ok": false, "reason": "empty"}
	var references := []
	for card: TCGCardInstance in ordered: references.append(_recovery_card_reference(card))
	var tracked := _recovery_begin({"type": "direct_volley", "actors": references})
	_direct_volley_active = true
	_waiting_for_player_combat = false
	_current_combat_creature = null
	return {"ok": true, "ordered": ordered, "tracked": tracked, "generation": _match_generation}

func _finish_direct_volley(plan: Dictionary, hits: int) -> Dictionary:
	if int(plan.generation) != _match_generation or is_queued_for_deletion(): return {"ok": false, "reason": "cancelled"}
	_direct_volley_active = false
	_state_revision += 1
	var ended := _check_hp_death()
	if not ended: _waiting_for_player_combat = true
	_recovery_finish(plan.tracked, true)
	return {"ok": true, "hits": hits, "ended": ended}

## Synchronous authoritative transaction used by Instant mode and detached replay.
func request_direct_volley(selected: Array[TCGCardInstance]) -> Dictionary:
	var plan := _begin_direct_volley(selected)
	if not plan.ok: return plan
	var hits := 0
	for card: TCGCardInstance in plan.ordered:
		while card.is_alive() and card.can_attack():
			direct_volley_hit_started.emit(card)
			_recovery_impl_single_direct_attack(card)
			direct_volley_hit_completed.emit(card)
			hits += 1
	return _finish_direct_volley(plan, hits)

## Same transaction with presentation delays; clock/input/checkpoints stay held until completion.
func request_direct_volley_paced(selected: Array[TCGCardInstance], hit_delay: float) -> Dictionary:
	if not is_finite(hit_delay) or hit_delay < 0.0: return {"ok": false, "reason": "invalid_delay"}
	if hit_delay == 0.0 or not is_inside_tree(): return request_direct_volley(selected)
	var plan := _begin_direct_volley(selected)
	if not plan.ok: return plan
	var hits := 0
	var ordered: Array = plan.ordered
	for index in ordered.size():
		var card: TCGCardInstance = ordered[index]
		while card.is_alive() and card.can_attack():
			await _await_action_gate(int(plan.generation))
			if int(plan.generation) != _match_generation or is_queued_for_deletion(): return {"ok": false, "reason": "cancelled"}
			direct_volley_hit_started.emit(card)
			_recovery_impl_single_direct_attack(card)
			direct_volley_hit_completed.emit(card)
			hits += 1
			if card.can_attack() or index < ordered.size() - 1:
				await get_tree().create_timer(hit_delay).timeout
				if int(plan.generation) != _match_generation or is_queued_for_deletion(): return {"ok": false, "reason": "cancelled"}
	return _finish_direct_volley(plan, hits)

## Dirty aura reconciliation can change shields as well as display projections. Complete it at the
## authoritative human boundary so observing UI refreshes cannot alter a recorded action afterward.
func _settle_human_action_boundary() -> void:
	if board_state != null and match_state == MatchState.IN_PROGRESS and is_player_turn and current_phase == Constants.TurnPhase.PLAY and _waiting_for_player_combat and not _direct_volley_active:
		board_state.refresh_all_auras()

## Two owner-upkeep pulses, with no immediate payload and no repayment of blocked damage.
func _resolve_environment_upkeep(side: bool) -> void:
	var effect: Dictionary = board_state.environments.get(side, {})
	if effect.is_empty() or str(effect.id) == "mg_special_arcane_barrier":
		return
	var results := {"targets_hit": [] as Array[Dictionary], "total_damage": 0, "total_healed": 0, "special_effect": "environment_pulse", "splash_pattern": [] as Array[Dictionary]}
	if not board_state.side_is_protected(bool(effect.caster_side)) and not board_state.side_is_protected(side):
		var pulse: int = 2 - int(effect.turns_remaining)
		var damage: int = SpecialResolver.split_environment_total(int(effect.damage), pulse)
		var stacks: int = SpecialResolver.split_environment_total(int(effect.stacks), pulse)
		if damage == 0 and stacks == 0:
			return
		SpecialResolver._aoe_damage(board_state.get_all_creatures(side), int(effect.element), damage, stacks, results, int(effect.attack_type))
		environment_pulse.emit(side, effect.duplicate(true), results)

## Consuming one pip makes one nonrecursive, shield-first shock. Physical gaps are not jumped.
func _resolve_storm_arc(source: TCGCardInstance) -> void:
	var stacks: int = int(source.element_stacks.get(Constants.ElementType.STORM, 0))
	source.storm_regen_tax = maxi(source.storm_regen_tax, stacks)
	if stacks <= 0 or not source.is_alive() or source.environment_protected:
		return
	var neighbours: Array[TCGCardInstance] = board_state.get_adjacent_creatures(source).filter(func(card: TCGCardInstance) -> bool: return card.is_alive())
	var target: TCGCardInstance = source
	if neighbours.size() == 1:
		target = neighbours[0]
	elif neighbours.size() > 1:
		target = neighbours[source.random_int() % neighbours.size()]
	var events: Array[Dictionary] = []
	var reduced: Dictionary = DamagePipeline.defense_modifiers(target, Constants.ElementType.STORM, 1, false, events, Constants.AttackType.SPELL)
	var result: Dictionary = target.take_damage(int(reduced.damage))
	result["arc_source"] = source
	result["arc_target"] = target
	result["consumed"] = 1
	storm_tick.emit(target, stacks, result)

## Orders are atomic, nonrecursive bonus strikes. Snapshot actors once, then recheck live
## readiness/ownership and choose each nearest same-column target after earlier deaths.
func _resolve_forward_order(source: TCGCardInstance, beasts_only: bool) -> void:
	var side: bool = source.controller_is_player
	var geometry = preload("res://icons_tcg/scripts/effects/area_geometry.gd")
	var actors: Array[TCGCardInstance] = geometry.ordered_actors(board_state, side, beasts_only)
	forward_order_started.emit(source, &"STAMPEDE" if beasts_only else &"COMMAND", actors.size())
	for actor: TCGCardInstance in actors:
		if match_state != MatchState.IN_PROGRESS or not board_state.get_all_creatures(side).has(actor) or not geometry.can_take_order(actor): continue
		var target: TCGCardInstance = geometry.forward_target(board_state, actor)
		if target == null: continue
		_resolve_attack(actor, target, 0, false, 1, false)
		_cleanup_dead_creatures()
		if _check_hp_death(): return
