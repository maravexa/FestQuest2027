## TCGMatchManager — the turn loop orchestrator for Icons TCG matches.
## 4-phase turn structure: DRAW → PLAY → COMBAT → END.
## Does NOT handle loot/unlocks — that's the caller's job.
class_name TCGMatchManager
extends Node

# ---------------------------------------------------------------------------
# Signals
# ---------------------------------------------------------------------------

signal phase_changed(phase: Constants.TurnPhase)
signal match_started
signal match_ended(result: String)
signal turn_started(turn_num: int, is_player: bool)
## Emitted once at match start after the opening coin flip decides who takes turn 1.
signal coin_flip_resolved(player_goes_first: bool)

signal creature_spawned(card: TCGCardInstance, row: Constants.BoardRow, slot: int)
signal creature_state_changed(card: TCGCardInstance, new_state: Constants.CreatureState)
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
signal special_played(card: TCGCardInstance, result: Dictionary)
signal conjure_resolved(attacker: TCGCardInstance, result: Dictionary)
signal recycle_resolved(attacker: TCGCardInstance, result: Dictionary)

signal direct_damage_dealt(attacker: TCGCardInstance, target_is_player: bool, damage: int, element: Constants.ElementType)

signal burn_tick(creature: TCGCardInstance, stacks: int, result: Dictionary)
signal poison_tick(creature: TCGCardInstance, stacks: int, result: Dictionary)
signal sanguine_drain(creature: TCGCardInstance, stacks: int)
signal deckout_damage(is_player: bool, damage: int)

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
var current_phase: Constants.TurnPhase = Constants.TurnPhase.DRAW

## Board state tracking all card positions, decks, HP.
var board_state: TCGBoardState = null

## AI controller for the opponent.
var ai_controller: AIController = AIController.new()

## Season filter for this match — informational only. Season filtering happens
## at the READ boundary (the caller composes both decks from
## CardCollectionMgr.get_available_cards(seasons) before setup_match); the
## match engine itself is season-agnostic and never filters by this value.
var season_filter: Array = []

## Per-turn resources.
var active_spawn_points: int = 0
var active_specials_played: int = 0  ## Max 1 per player per turn

## Delay in seconds between AI actions for visual feedback. Set to 0 for instant.
var ai_action_delay: float = 0.0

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

## Match statistics for post-game display.
var match_stats: Dictionary = {
	"player_damage_dealt": 0,
	"opponent_damage_dealt": 0,
	"player_creatures_spawned": 0,
	"opponent_creatures_spawned": 0,
	"player_specials_used": 0,
	"opponent_specials_used": 0,
	"total_turns": 0,
	# Lifetime-stat detail (folded into StatsMgr at match end). Damage broken out by
	# ElementType (enum int) and creatures slain broken out by Rarity / CardClass (enum int),
	# split into the player's kills (enemy) and the player's losses (ally).
	"player_damage_by_element": {},
	"opponent_damage_by_element": {},
	"enemy_slain_by_rarity": {},
	"enemy_slain_by_class": {},
	"ally_slain_by_rarity": {},
	"ally_slain_by_class": {},
	# Elemental effects applied (by ElementType int): inflicted on enemies vs taken by the player.
	"elements_inflicted": {},
	"elements_taken": {},
	# Creatures raised from a graveyard, split into the player's own raises (ally) and the
	# opponent's raises (enemy), each broken out by Rarity / CardClass int — mirrors slain.
	"enemy_resurrected_by_rarity": {},
	"enemy_resurrected_by_class": {},
	"ally_resurrected_by_rarity": {},
	"ally_resurrected_by_class": {},
	# Total HP healed onto the player's own creatures, and total HP damage the player's own
	# creatures prevented through resistances/immunities.
	"player_healing": 0,
	"player_damage_resisted": 0,
	# Gear the player equipped, keyed by gear subclass (lower-case string → count).
	"gear_equipped_by_subclass": {},
	# Dodges, stuns (in turns lost), and gear steals, each split into the player's side (self)
	# and the opponent's side (enemy). See the Special section of the Stats screen.
	"dodges_self": 0,
	"dodges_enemy": 0,
	"stuns_self": 0,
	"stuns_enemy": 0,
	"steals_self": 0,
	"steals_enemy": 0,
}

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
	p_remote_player_one: bool = false
) -> void:
	match_state = MatchState.SETUP
	season_filter = p_season_filter
	remote_opponent = p_remote_opponent
	remote_player_one = p_remote_player_one
	awaiting_remote_play = false
	awaiting_remote_combat = false
	# Determinism (LAN multiplayer): seed the global RNG before the coin flip and shuffles so the
	# host's authoritative match is reproducible from the shared config seed. Only the host runs
	# the engine, so this is the single source of truth — clients never simulate. p_seed == 0 (the
	# single-player default) leaves the RNG untouched, so existing matches are byte-for-byte equal.
	if p_seed != 0:
		seed(p_seed)
	current_turn = 0
	# Coin flip: randomly decide whether the player or the opponent takes the first turn.
	player_goes_first = (randi() % 2 == 0)
	is_player_turn = player_goes_first
	active_spawn_points = 0
	active_specials_played = 0
	match_stats = {
		"player_damage_dealt": 0,
		"opponent_damage_dealt": 0,
		"player_creatures_spawned": 0,
		"opponent_creatures_spawned": 0,
		"player_specials_used": 0,
		"opponent_specials_used": 0,
		"total_turns": 0,
		"player_damage_by_element": {},
		"opponent_damage_by_element": {},
		"enemy_slain_by_rarity": {},
		"enemy_slain_by_class": {},
		"ally_slain_by_rarity": {},
		"ally_slain_by_class": {},
		"elements_inflicted": {},
		"elements_taken": {},
		"enemy_resurrected_by_rarity": {},
		"enemy_resurrected_by_class": {},
		"ally_resurrected_by_rarity": {},
		"ally_resurrected_by_class": {},
		"player_healing": 0,
		"player_damage_resisted": 0,
		"gear_equipped_by_subclass": {},
		"dodges_self": 0,
		"dodges_enemy": 0,
		"stuns_self": 0,
		"stuns_enemy": 0,
		"steals_self": 0,
		"steals_enemy": 0,
	}

	board_state = TCGBoardState.new()

	# Create card instances and place into decks.
	var player_cards: Array[TCGCardInstance] = _create_card_instances(player_deck, true)
	var opponent_cards: Array[TCGCardInstance] = _create_card_instances(opponent_deck, false)

	player_cards.shuffle()
	opponent_cards.shuffle()

	for card: TCGCardInstance in player_cards:
		board_state.player_deck.append(card)
	for card: TCGCardInstance in opponent_cards:
		board_state.opponent_deck.append(card)

	ai_controller.setup(opponent_ai, board_state)

## Creates TCGCardInstance arrays from a DeckDefinition.
func _create_card_instances(deck: DeckDefinition, is_player: bool) -> Array[TCGCardInstance]:
	var instances: Array[TCGCardInstance] = []
	for card_id: StringName in deck.card_ids:
		var card_def: CardDefinition = CardDatabase.get_card(card_id)
		if card_def == null:
			push_warning("TCGMatchManager: card id '%s' not found in CardDatabase" % card_id)
			continue
		instances.append(TCGCardInstance.create_from_definition(card_def, is_player))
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
	push_warning("TCGMatchManager: player deck size = %d, opponent deck size = %d" % [
		board_state.player_deck.size(), board_state.opponent_deck.size()])
	board_state.draw_cards(true, Constants.TCG_OPENING_HAND_SIZE, false)
	board_state.draw_cards(false, Constants.TCG_OPENING_HAND_SIZE, false)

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
	var ai_hand: Array[TCGCardInstance] = board_state.opponent_hand.duplicate()
	var ai_kept: Array[int] = ai_controller.decide_mulligan(ai_hand)
	_apply_mulligan(false, ai_hand, ai_kept)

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

	deck.shuffle()
	board_state.draw_cards(is_player, to_return.size())

# ---------------------------------------------------------------------------
# Turn structure: DRAW → PLAY → COMBAT → END
# ---------------------------------------------------------------------------

func _begin_turn() -> void:
	if match_state != MatchState.IN_PROGRESS:
		return

	current_turn += 1
	match_stats["total_turns"] = current_turn
	if current_turn > Constants.TCG_MAX_TURNS:
		_end_match("defeat")
		return

	# The coin flip (player_goes_first) decides which parity is the player's turn so that
	# whoever won the toss takes turn 1. Odd turns go to the toss winner.
	if player_goes_first:
		is_player_turn = (current_turn % 2 == 1)
	else:
		is_player_turn = (current_turn % 2 == 0)
	active_spawn_points = 0
	active_specials_played = 0
	# (Re)arm the multiplayer turn clock for the side about to play.
	_turn_time_left = turn_time_limit
	_turn_timing_active = turn_time_limit > 0.0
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
	if turn_time_limit <= 0.0 or not _turn_timing_active:
		return
	if match_state != MatchState.IN_PROGRESS:
		return
	# Only the interactive phases (PLAY / COMBAT) burn the clock — DRAW and END are automatic and
	# resolve in the same frame, so they shouldn't eat a player's thinking time.
	if current_phase != Constants.TurnPhase.PLAY and current_phase != Constants.TurnPhase.COMBAT:
		return
	_turn_time_left -= delta
	if _turn_time_left <= 0.0:
		_turn_time_left = 0.0
		_turn_timing_active = false
		force_end_turn()

## Force-ends the current turn when its clock runs out, reusing the already-guarded phase
## transitions so the same path runs whether it's the local player's turn or the remote opponent's.
## A timeout mid-PLAY skips straight through combat to the end phase.
func force_end_turn() -> void:
	if match_state != MatchState.IN_PROGRESS:
		return
	# A locally-driven player-1 turn (single-player / 1v1 host) ends through the UI request_* path;
	# every remote-driven side (the `false` opponent, or either seat in a tournament refereed match)
	# ends through the apply_remote_* path. _remote_turn_active() distinguishes them.
	if is_player_turn and not remote_player_one:
		if current_phase == Constants.TurnPhase.PLAY:
			request_end_play_phase()
		if current_phase == Constants.TurnPhase.COMBAT:
			if _auto_attack_undefended_player(true):
				return
			request_skip_combat()
	else:
		if current_phase == Constants.TurnPhase.PLAY:
			apply_remote_end_play()
		if current_phase == Constants.TurnPhase.COMBAT:
			if _auto_attack_undefended_player(is_player_turn):
				return
			apply_remote_skip_combat()

## On a combat-phase timeout, creatures that still have attacks left auto-attack the OPPOSING
## player's face — but ONLY when there are no opposing creatures on the field. If any defenders
## remain, the unused attacks are forfeited (the timing-out side does not bypass blockers to hit
## the face). HEAL-element creatures never auto-attack the face (mirrors the End-Phase forfeit
## rule). Returns true if the match concluded during resolution (so the caller skips the trailing
## skip / end-phase transition).
func _auto_attack_undefended_player(attacking_is_player: bool) -> bool:
	if not board_state.get_all_creatures(not attacking_is_player).is_empty():
		return false  # Defenders present — skip the attacks, don't auto-target anything.
	var target_is_player: bool = not attacking_is_player
	for creature: TCGCardInstance in board_state.get_all_creatures(attacking_is_player):
		if creature == null or not creature.is_alive():
			continue
		if creature.get_active_element() == Constants.ElementType.HEAL:
			continue
		if not creature._combat_turns_set:
			creature._combat_turns_set = true
			creature.combat_turns_remaining = creature.get_effective_speed()
		while creature.is_alive() and creature.can_attack():
			_resolve_direct_player_damage(creature, target_is_player)
			creature.combat_turns_remaining -= 1
			if _check_hp_death():
				return true
	return false

# ---------------------------------------------------------------------------
# DRAW phase — automatic, no player decisions
# ---------------------------------------------------------------------------

func _execute_draw_phase() -> void:
	current_phase = Constants.TurnPhase.DRAW
	phase_changed.emit(current_phase)

	# 1. Advance creature states and track turns on board
	for card: TCGCardInstance in board_state.get_all_creatures(is_player_turn):
		card.turns_on_board += 1
		var prev_state: Constants.CreatureState = card.creature_state
		var new_state: Constants.CreatureState = card.advance_state()
		if new_state != prev_state:
			creature_state_changed.emit(card, new_state)

	# 2. Reset shields
	for card: TCGCardInstance in board_state.get_all_creatures(is_player_turn):
		card.reset_shields()
		shield_reset.emit(card, card.current_shield)

	# 3. Reset per-turn flags
	for card: TCGCardInstance in board_state.get_all_creatures(is_player_turn):
		card.reset_turn_flags()

	# 4. Process per-turn healing keywords
	_process_healing_keywords(is_player_turn)

	# 5. Draw cards
	if current_turn > 1:  # Skip draw on very first turn (opening hand suffices)
		var hand_size: int = board_state.get_hand(is_player_turn).size()
		var cards_to_draw: int = 0

		if hand_size < Constants.MAX_HAND_SIZE:
			# Draw up to 3, but don't exceed 7
			cards_to_draw = mini(Constants.CARDS_DRAWN_PER_TURN, Constants.MAX_HAND_SIZE - hand_size)

		if cards_to_draw > 0:
			var draw_result: Dictionary = board_state.draw_cards(is_player_turn, cards_to_draw)
			if draw_result["deckout_damage_taken"] > 0:
				deckout_damage.emit(is_player_turn, draw_result["deckout_damage_taken"])
				if _check_hp_death():
					return

	# 6. Refresh spawn points
	active_spawn_points = Constants.SPAWN_POINTS_PER_TURN

	# Auto-transition to PLAY phase
	_execute_play_phase()

## Processes per-turn healing keywords (TRANSMUTATION_WARD, REGENERATE, FORAGE, SCAVENGER, MAX_HEAL).
func _process_healing_keywords(is_player: bool) -> void:
	for card: TCGCardInstance in board_state.get_all_creatures(is_player):
		if card.creature_state == Constants.CreatureState.PORTAL:
			continue

		# TRANSMUTATION_WARD: +1 HP per turn. If already at full HP → raise max HP by 1 (and fill
		# the new point). A class ability (always active, not stance-gated), so it stacks with the
		# witch's own MAX_HEAL defense ability below rather than short-circuiting the loop.
		if card.has_active_stance_keyword(&"TRANSMUTATION_WARD"):
			if card.current_hp >= card.max_hp:
				card.max_hp += 1
				card.current_hp = card.max_hp
			else:
				card.current_hp += 1
				_record_healing(card, 1)

		# MAX_HEAL: if at full HP → increase max_hp. If below → heal to max.
		if card.has_active_stance_keyword(&"MAX_HEAL"):
			if card.current_hp >= card.max_hp:
				card.max_hp += 1
				card.current_hp = card.max_hp
			else:
				_record_healing(card, card.max_hp - card.current_hp)
				card.current_hp = card.max_hp
			continue

		# REGENERATE: heal N HP per turn, where N is the carrying ability's damage_modifier
		# (e.g. Misha's Amulet regenerates 3). Defaults to 1 when unspecified. Reads from the
		# creature's own abilities (stance-aware) or equipped gear. Skips undead (can_heal()).
		var regen_ability: CardAbility = _find_active_regenerate_ability(card)
		var has_regen: bool = regen_ability != null or (&"REGENERATE" in card.definition.keywords)
		if has_regen and card.can_heal():
			var regen_amount: int = 1
			if regen_ability != null:
				regen_amount = maxi(1, regen_ability.damage_modifier)
			var regen_heal: int = mini(regen_amount, card.max_hp - card.current_hp)
			if regen_heal > 0:
				card.current_hp += regen_heal
				_record_healing(card, regen_heal)

		# Healing keywords — use HealResolver for type interaction (damages undead)
		var heal_amount: int = 0
		if card.has_active_stance_keyword(&"FORAGE"):
			heal_amount = 2
		elif card.has_active_stance_keyword(&"SCAVENGER"):
			heal_amount = 1

		if heal_amount > 0:
			var effective: int = HealResolver.resolve_heal(heal_amount, card.definition.living_type)
			if effective > 0:
				_record_healing(card, mini(effective, card.max_hp - card.current_hp))
				card.current_hp = mini(card.current_hp + effective, card.max_hp)
			elif effective < 0:
				card.take_true_damage(-effective)

		# AURA_FARM: +1 max HP per turn (also heals the new HP point)
		if card.has_active_stance_keyword(&"AURA_FARM"):
			card.max_hp += 1
			card.current_hp += 1

	# MENDING — team heal aura (e.g. Minstrel Libby's Healing Melody). Each friendly
	# creature with an ACTIVE MENDING ability (stance-gated, so a defense-ability MENDING
	# only triggers while in DEFENSE stance) heals every friendly creature +1 HP at the
	# start of the turn. Healing only — it never raises max HP. Routed through HealResolver
	# so undead are damaged per the shared heal-type matrix.
	var mending_sources: int = 0
	for card: TCGCardInstance in board_state.get_all_creatures(is_player):
		if card.creature_state == Constants.CreatureState.PORTAL:
			continue
		if card.has_active_stance_keyword(&"MENDING"):
			mending_sources += 1
	if mending_sources > 0:
		for card: TCGCardInstance in board_state.get_all_creatures(is_player):
			if card.creature_state == Constants.CreatureState.PORTAL:
				continue
			var mend_effective: int = HealResolver.resolve_heal(mending_sources, card.definition.living_type)
			if mend_effective > 0:
				_record_healing(card, mini(mend_effective, card.max_hp - card.current_hp))
				card.current_hp = mini(card.current_hp + mend_effective, card.max_hp)
			elif mend_effective < 0:
				card.take_true_damage(-mend_effective)

# ---------------------------------------------------------------------------
# PLAY phase — player/AI freely takes actions
# ---------------------------------------------------------------------------

func _execute_play_phase() -> void:
	current_phase = Constants.TurnPhase.PLAY
	phase_changed.emit(current_phase)

	if is_player_turn and not remote_player_one:
		# Local player 1 (single-player or 1v1 host) drives this side via the UI request_* calls.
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

## Player request: spawn a creature from hand.
func request_spawn(hand_index: int, row: Constants.BoardRow, slot: int) -> bool:
	if not is_player_turn or current_phase != Constants.TurnPhase.PLAY:
		return false
	if match_state != MatchState.IN_PROGRESS:
		return false

	var hand: Array[TCGCardInstance] = board_state.get_hand(true)
	if hand_index < 0 or hand_index >= hand.size():
		return false

	var card: TCGCardInstance = hand[hand_index]
	var cost: int = card.get_spawn_cost()
	if cost > active_spawn_points:
		return false

	# Validate card class is spawnable
	if card.definition.card_class != Constants.CardClass.ICON and card.definition.card_class != Constants.CardClass.MINION:
		return false

	# Icons → back row, Minions → front row (enforce default placement)
	var target_row: Constants.BoardRow = row
	if card.definition.card_class == Constants.CardClass.ICON:
		target_row = Constants.BoardRow.BACK
	elif card.definition.card_class == Constants.CardClass.MINION:
		target_row = Constants.BoardRow.FRONT

	if not board_state.place_creature(card, target_row, slot, true):
		return false

	hand.remove_at(hand_index)
	active_spawn_points -= cost
	match_stats["player_creatures_spawned"] += 1
	creature_spawned.emit(card, target_row, slot)
	ai_controller.record_opponent_play(card)
	return true

## Player request: equip gear from hand onto a creature.
func request_equip_gear(hand_index: int, target_creature: TCGCardInstance) -> bool:
	if not is_player_turn or current_phase != Constants.TurnPhase.PLAY:
		return false
	if match_state != MatchState.IN_PROGRESS:
		return false

	var hand: Array[TCGCardInstance] = board_state.get_hand(true)
	if hand_index < 0 or hand_index >= hand.size():
		return false

	var gear_card: TCGCardInstance = hand[hand_index]
	if gear_card.definition.card_class != Constants.CardClass.GEAR:
		return false

	# UNTARGETABLE (e.g. Scraphopper's Burrow): no gear may be equipped onto an untargetable
	# creature, friend or foe, while the keyword is active.
	if target_creature.is_untargetable():
		return false

	# Capture any existing potion before it is overwritten — potions can be re-equipped
	# once per turn, so the displaced one must be moved to the graveyard.
	var displaced_potion: TCGCardInstance = null
	if gear_card.definition.subclass.to_lower() == "potion":
		displaced_potion = target_creature.equipped_consumable

	if not target_creature.equip_gear(gear_card):
		return false

	if displaced_potion != null:
		board_state.move_to_graveyard(displaced_potion)

	hand.remove_at(hand_index)
	gear_equipped.emit(target_creature, gear_card)

	# Offensive consumables (POISON-element potions, e.g. Health Poison) are consumed on
	# equip rather than persisting on the target — handled in one shared place so the player
	# and AI equip paths stay in lockstep.
	_consume_offensive_potion_if_needed(target_creature, gear_card)

	# Tally the equip by gear subclass for the Special section of the Stats screen (player only).
	var gear_subclass: String = gear_card.definition.subclass.to_lower()
	if gear_subclass != "":
		var by_subclass: Dictionary = match_stats["gear_equipped_by_subclass"]
		by_subclass[gear_subclass] = int(by_subclass.get(gear_subclass, 0)) + 1

	return true

## A POISON-element potion (Health Poison) is consumed the instant it's equipped: it does not
## persist on the target. The poison stack was already applied a single time by
## equip_gear() -> _apply_gear_stat_bonuses() (which honours undead immunity; ROTBORN holders
## accrue the stack and heal from it), so here we only surface the resulting count to the UI,
## clear the slot, and graveyard the spent potion.
## Applying stacks again here would double them. No-op for all non-poison gear. Shared by the
## player's request_equip_gear() and the AI's equip action in _run_ai_play_phase().
func _consume_offensive_potion_if_needed(target_creature: TCGCardInstance, gear_card: TCGCardInstance) -> void:
	var def: CardDefinition = gear_card.definition
	var gear_ability: CardAbility = def.get_gear_ability()
	if (def.subclass.to_lower() == "potion"
			and gear_ability != null
			and gear_ability.element == Constants.ElementType.POISON):
		var poison_count: int = target_creature.element_stacks.get(Constants.ElementType.POISON, 0)
		_emit_element_stack(target_creature, Constants.ElementType.POISON, poison_count)
		target_creature.equipped_consumable = null
		board_state.move_to_graveyard(gear_card)

## Player request: use a consumable from hand on a creature.
func request_use_consumable(hand_index: int, target_creature: TCGCardInstance) -> bool:
	if not is_player_turn or current_phase != Constants.TurnPhase.PLAY:
		return false
	if match_state != MatchState.IN_PROGRESS:
		return false

	var hand: Array[TCGCardInstance] = board_state.get_hand(true)
	if hand_index < 0 or hand_index >= hand.size():
		return false

	var consumable_card: TCGCardInstance = hand[hand_index]
	if consumable_card.definition.card_class != Constants.CardClass.GEAR:
		return false

	# UNTARGETABLE (e.g. Burrow): consumables are gear too — none may be used on it.
	if target_creature.is_untargetable():
		return false

	if not target_creature.use_consumable(consumable_card):
		return false

	hand.remove_at(hand_index)
	board_state.move_to_graveyard(consumable_card)
	return true

## Player request: play a special card.
## Pass target=null for untargeted (AoE/buff) specials; pass a TCGCardInstance for targeted ones.
func request_play_special(hand_index: int, target: Variant = null) -> bool:
	if not is_player_turn or current_phase != Constants.TurnPhase.PLAY:
		return false
	if match_state != MatchState.IN_PROGRESS:
		return false
	if active_specials_played >= 1:
		return false

	var hand: Array[TCGCardInstance] = board_state.get_hand(true)
	if hand_index < 0 or hand_index >= hand.size():
		return false

	var special_card: TCGCardInstance = hand[hand_index]
	if special_card.definition.card_class != Constants.CardClass.SPECIAL:
		return false

	# UNTARGETABLE (e.g. Scraphopper's Burrow): a single-target special cannot be aimed at an
	# untargetable creature. AoE / face specials pass target=null and are unaffected.
	var special_inst: TCGCardInstance = target as TCGCardInstance
	if special_inst != null and special_inst.is_untargetable():
		return false

	# Resolve through the special resolver
	var results: Dictionary = SpecialResolver.resolve_special(
		special_card, target as TCGCardInstance, board_state, true
	)
	_count_resurrections(results)
	# A Steal special cast by the player is a steal performed by the player's side.
	match_stats["steals_self"] += int(results.get("stolen_gear_names", []).size())

	# Splash/chain visuals (e.g. Chain Lightning) — emit BEFORE any death so the primary
	# target is still on the board when the UI captures arrow positions (mirrors Mara).
	for splash: Dictionary in results.get("splash_pattern", []):
		var splash_target: TCGCardInstance = splash.get("splash_target")
		if splash_target == null:
			continue
		splash_resolved.emit(special_card, splash.get("primary_target"), splash_target, splash.get("result", {}))

	# Handle deaths from special damage
	for hit: Dictionary in results.get("targets_hit", []):
		var creature: TCGCardInstance = hit.get("creature")
		if creature == null:
			continue
		var hit_result: Dictionary = hit.get("result", {})
		if hit_result.get("killed", false):
			# Capture board position BEFORE death removes the creature — same pattern as momentum.
			hit_result["pre_death_pos"] = board_state.find_card_position(creature)
			_handle_creature_death(creature)
		# Emit attack_resolved for damage hits so UI/logging picks them up
		if hit.has("damage"):
			attack_resolved.emit(special_card, creature, hit_result)
		# Emit element stacks if applied
		var element: Constants.ElementType = Constants.ElementType.MAGIC
		var special_ability: CardAbility = special_card.definition.get_special_ability()
		if special_ability:
			element = special_ability.element
		if element in Constants.STACKING_ELEMENTS and hit.has("damage"):
			_emit_element_stack(creature, element, creature.element_stacks.get(element, 0))

	# Handle splash-target deaths after their arrows have captured positions.
	for splash: Dictionary in results.get("splash_pattern", []):
		var splash_target: TCGCardInstance = splash.get("splash_target")
		if splash_target != null and splash.get("result", {}).get("killed", false):
			_handle_creature_death(splash_target)

	hand.remove_at(hand_index)
	active_specials_played += 1
	match_stats["player_specials_used"] += 1
	board_state.move_to_graveyard(special_card)
	special_played.emit(special_card, results)
	return true


## Player request: end the play phase and advance to combat.
func request_end_play_phase() -> void:
	if not is_player_turn or current_phase != Constants.TurnPhase.PLAY:
		return
	_execute_combat_phase()

## AI executes its play phase using decide_play_phase for personality-driven decisions.
func _run_ai_play_phase() -> void:
	var hand: Array[TCGCardInstance] = board_state.get_hand(false)
	var actions: Array[Dictionary] = ai_controller.decide_play_phase(
		hand, active_spawn_points, active_specials_played, board_state
	)

	for action: Dictionary in actions:
		var action_type: String = action.get("type", "")
		var card: TCGCardInstance = action.get("card")
		if card == null:
			continue

		if ai_action_delay > 0.0 and is_inside_tree():
			await get_tree().create_timer(ai_action_delay).timeout

		match action_type:
			"spawn":
				var cost: int = card.get_spawn_cost()
				if cost > active_spawn_points:
					continue
				var target_row: Constants.BoardRow = action.get("row", Constants.BoardRow.FRONT)
				# Resolve the slot live against the current board: spread minions out to
				# dodge splash damage, but cluster FORMATION-style cards beside allies.
				var prefer_adjacent: bool = AuraCalculator.wants_adjacent_placement(card)
				var slot: int = board_state.get_spawn_slot(false, target_row, prefer_adjacent)
				if slot < 0:
					continue
				var ai_hand: Array[TCGCardInstance] = board_state.get_hand(false)
				var idx: int = ai_hand.find(card)
				if idx < 0:
					continue
				if board_state.place_creature(card, target_row, slot, false):
					ai_hand.remove_at(idx)
					active_spawn_points -= cost
					match_stats["opponent_creatures_spawned"] += 1
				creature_spawned.emit(card, target_row, slot)
			"equip":
				var target_creature: TCGCardInstance = action.get("target")
				if target_creature == null:
					continue
				# UNTARGETABLE: mirror request_equip_gear — no gear onto an untargetable creature.
				if target_creature.is_untargetable():
					continue
				var ai_hand: Array[TCGCardInstance] = board_state.get_hand(false)
				var idx: int = ai_hand.find(card)
				if idx < 0:
					continue
				# Mirror request_equip_gear: a potion displaces any potion already in the slot
				# (e.g. an offensive Health Poison landing on an enemy that holds a potion).
				var displaced_potion: TCGCardInstance = null
				if card.definition.subclass.to_lower() == "potion":
					displaced_potion = target_creature.equipped_consumable
				if target_creature.equip_gear(card):
					ai_hand.remove_at(idx)
					if displaced_potion != null:
						board_state.move_to_graveyard(displaced_potion)
					gear_equipped.emit(target_creature, card)
					# Health Poison etc. are consumed on equip — same path as the player.
					_consume_offensive_potion_if_needed(target_creature, card)
			"special":
				if active_specials_played >= 1:
					continue
				var ai_hand: Array[TCGCardInstance] = board_state.get_hand(false)
				var idx: int = ai_hand.find(card)
				if idx < 0:
					continue
				var special_target: TCGCardInstance = action.get("target") as TCGCardInstance
				# UNTARGETABLE: mirror request_play_special — skip single-target specials aimed
				# at an untargetable creature (AoE / face specials carry a null target).
				if special_target != null and special_target.is_untargetable():
					continue
				var special_results: Dictionary = SpecialResolver.resolve_special(
					card, special_target, board_state, false
				)
				_count_resurrections(special_results)
				# A Steal special cast by the AI is a steal performed by the opponent's side.
				match_stats["steals_enemy"] += int(special_results.get("stolen_gear_names", []).size())
				# Splash/chain visuals — emit before deaths so positions stay valid (mirrors Mara).
				for splash: Dictionary in special_results.get("splash_pattern", []):
					var ai_splash_target: TCGCardInstance = splash.get("splash_target")
					if ai_splash_target == null:
						continue
					splash_resolved.emit(card, splash.get("primary_target"), ai_splash_target, splash.get("result", {}))
				for hit: Dictionary in special_results.get("targets_hit", []):
					var hit_creature: TCGCardInstance = hit.get("creature")
					if hit_creature == null:
						continue
					var hit_result: Dictionary = hit.get("result", {})
					if hit_result.get("killed", false):
						# Capture board position BEFORE death removes the creature — same pattern as momentum.
						hit_result["pre_death_pos"] = board_state.find_card_position(hit_creature)
						_handle_creature_death(hit_creature)
					if hit.has("damage"):
						attack_resolved.emit(card, hit_creature, hit_result)
				# Handle splash-target deaths after their arrows have captured positions.
				for splash: Dictionary in special_results.get("splash_pattern", []):
					var ai_splash_target2: TCGCardInstance = splash.get("splash_target")
					if ai_splash_target2 != null and splash.get("result", {}).get("killed", false):
						_handle_creature_death(ai_splash_target2)
				ai_hand.remove_at(idx)
				active_specials_played += 1
				match_stats["opponent_specials_used"] += 1
				board_state.move_to_graveyard(card)
				special_played.emit(card, special_results)

	_execute_combat_phase()

# ---------------------------------------------------------------------------
# COMBAT phase — creatures attack in slot order
# ---------------------------------------------------------------------------

func _execute_combat_phase() -> void:
	current_phase = Constants.TurnPhase.COMBAT
	phase_changed.emit(current_phase)

	# 1. Prepare all current player's creatures for combat
	for card: TCGCardInstance in board_state.get_all_creatures(is_player_turn):
		card.prepare_for_combat()

	# 2. Get attackers in slot order: front row L→R, then back row L→R
	var attackers: Array[TCGCardInstance] = _get_ordered_attackers(is_player_turn)

	if is_player_turn and not remote_player_one:
		# Local player 1 drives combat interactively via request_* calls.
		_run_player_combat(attackers)
	elif is_player_turn or remote_opponent:
		# A remote human side (the `false` opponent in 1v1, or either side in a tournament refereed
		# match): pause and wait for relayed COMBAT actions (apply_remote_attack / direct_attack /
		# skip_combat) instead of running the AI combat loop or the local UI.
		awaiting_remote_combat = true
	else:
		_run_ai_combat(attackers)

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

## Runs player combat — all active attackers may be used in any order.
## No ordering is enforced; the player freely picks which creature attacks next.
func _run_player_combat(_attackers: Array[TCGCardInstance]) -> void:
	var remaining: Array[TCGCardInstance] = _get_all_remaining_attackers()
	if remaining.is_empty():
		_execute_end_phase()
		return
	# Find any attacker with creature targets to signal the controller
	for attacker: TCGCardInstance in remaining:
		var targets: Array[TCGCardInstance] = board_state.get_valid_targets(attacker, true)
		if not targets.is_empty():
			_waiting_for_player_combat = true
			_current_combat_creature = null
			player_combat_action_needed.emit(attacker, targets)
			return
	# No creature targets for any attacker — pause for arrow preview
	_waiting_for_player_combat = true
	_current_combat_creature = null
	player_direct_attacks_pending.emit(remaining)

## Player request: attack with any valid player creature. No ordering is enforced.
func request_attack(attacker: TCGCardInstance, chosen_stance: Constants.Stance, target: TCGCardInstance) -> void:
	if not is_player_turn or current_phase != Constants.TurnPhase.COMBAT:
		return
	if not _waiting_for_player_combat:
		return
	# Validate the attacker is a living player creature that can still attack
	if not attacker.can_attack() or not board_state.get_all_creatures(true).has(attacker):
		return
	# A null target means "attack the undefended opponent face" — the player manually directs an
	# attacker (e.g. a healer or GRAVE_ROB creature held in COMBAT_IDLE) at the player square instead
	# of using its non-damage action. Only legal when no creature can defend, so a stray null can't
	# bypass blockers. This is the manual analogue of the auto direct-attack / arrow-preview path.
	if target == null and not board_state.get_valid_targets(attacker, true).is_empty():
		return

	_waiting_for_player_combat = false
	_current_combat_creature = null

	attacker.switch_stance(chosen_stance)
	# On the first attack, recalculate combat turns from effective speed now that
	# stance is committed. prepare_for_combat() ran before stance was finalized.
	if not attacker._combat_turns_set:
		attacker._combat_turns_set = true
		attacker.combat_turns_remaining = attacker.get_effective_speed()
	if target == null:
		_resolve_direct_player_damage(attacker, false)
	else:
		_resolve_attack(attacker, target)
	attacker.combat_turns_remaining -= 1
	_cleanup_dead_creatures()
	if _check_hp_death():
		return

	# Resume combat — player freely picks next attacker
	_resume_free_order_combat(attacker)

## Player request: a GRAVE_ROB creature "attacks the graveyard" instead of an enemy, spending
## one combat action to raise a minion from the chosen graveyard. source_is_player selects which
## graveyard (true = player's, false = opponent's). chosen is the specific minion the player picked
## from the conjure menu (null falls back to a random minion). Returns true if the conjure was
## performed (and a combat turn consumed).
func request_conjure_minion(attacker: TCGCardInstance, chosen_stance: Constants.Stance, source_is_player: bool, chosen: TCGCardInstance = null) -> bool:
	if not is_player_turn or current_phase != Constants.TurnPhase.COMBAT:
		return false
	if not _waiting_for_player_combat:
		return false
	if not attacker.can_attack() or not board_state.get_all_creatures(true).has(attacker):
		return false
	if not attacker.has_keyword(&"GRAVE_ROB"):
		return false
	# Nothing to raise from the chosen graveyard — don't consume the turn; let the player retry.
	if not SpecialResolver.graveyard_has_conjurable_minion(board_state, source_is_player):
		return false
	# No room for the raised minion — don't consume the turn so the attack isn't wasted.
	if not SpecialResolver.can_place_conjured_minion(board_state, true):
		return false

	_waiting_for_player_combat = false
	_current_combat_creature = null

	attacker.switch_stance(chosen_stance)
	if not attacker._combat_turns_set:
		attacker._combat_turns_set = true
		attacker.combat_turns_remaining = attacker.get_effective_speed()

	_resolve_conjure_minion(attacker, true, source_is_player, chosen)
	attacker.combat_turns_remaining -= 1
	_cleanup_dead_creatures()
	if _check_hp_death():
		return true

	_resume_free_order_combat(attacker)
	return true

## Runs the Grave Robbing resurrection for a "graveyard attack" and surfaces any raised creature
## via creature_spawned so the board refreshes and logs it.
func _resolve_conjure_minion(attacker: TCGCardInstance, is_player: bool, source_is_player: bool, chosen: TCGCardInstance = null) -> void:
	var results: Dictionary = SpecialResolver.resolve_graveyard_attack(board_state, is_player, source_is_player, chosen)
	_count_resurrections(results)
	conjure_resolved.emit(attacker, results)
	for hit: Dictionary in results.get("targets_hit", []):
		var creature: TCGCardInstance = hit.get("creature")
		if creature == null:
			continue
		var pos: Dictionary = board_state.find_card_position(creature)
		if not pos.is_empty():
			creature_spawned.emit(creature, pos["row"], pos["slot"])

## Player request: a RECYCLE / REUSE creature "attacks the graveyard" instead of an enemy, spending
## one combat action to return a card from the chosen graveyard to the player's HAND. RECYCLE pulls
## GEAR; REUSE (the creature also carrying that keyword) also pulls SPECIAL cards. source_is_player
## selects which graveyard (true = player's, false = opponent's). chosen is the specific card the
## player picked from the recycle menu (null falls back to a random card). Returns true if the
## recycle was performed (and a combat turn consumed).
func request_recycle_gear(attacker: TCGCardInstance, chosen_stance: Constants.Stance, source_is_player: bool, chosen: TCGCardInstance = null) -> bool:
	if not is_player_turn or current_phase != Constants.TurnPhase.COMBAT:
		return false
	if not _waiting_for_player_combat:
		return false
	if not attacker.can_attack() or not board_state.get_all_creatures(true).has(attacker):
		return false
	if not (attacker.has_keyword(&"RECYCLE") or attacker.has_keyword(&"REUSE")):
		return false
	var include_special: bool = attacker.has_keyword(&"REUSE")
	# Nothing to recycle from the chosen graveyard — don't consume the turn; let the player retry.
	if not SpecialResolver.graveyard_has_recyclable_card(board_state, source_is_player, include_special):
		return false
	# No room in hand for the returned card — don't consume the turn so the attack isn't wasted.
	if not SpecialResolver.can_receive_recycled_card(board_state, true):
		return false

	_waiting_for_player_combat = false
	_current_combat_creature = null

	attacker.switch_stance(chosen_stance)
	if not attacker._combat_turns_set:
		attacker._combat_turns_set = true
		attacker.combat_turns_remaining = attacker.get_effective_speed()

	_resolve_recycle_gear(attacker, true, source_is_player, include_special, chosen)
	attacker.combat_turns_remaining -= 1
	_cleanup_dead_creatures()
	if _check_hp_death():
		return true

	_resume_free_order_combat(attacker)
	return true

## Runs the recycle for a "graveyard attack" and surfaces the returned card via recycle_resolved so
## the board/hand UI refreshes and logs it.
func _resolve_recycle_gear(attacker: TCGCardInstance, is_player: bool, source_is_player: bool, include_special: bool, chosen: TCGCardInstance = null) -> void:
	var results: Dictionary = SpecialResolver.resolve_graveyard_recycle(board_state, is_player, source_is_player, include_special, chosen)
	recycle_resolved.emit(attacker, results)

## Resolves a single direct-damage hit from one creature to the opponent player.
## Returns {"damage": int, "dead": bool}. The caller is responsible for looping
## over selected attackers and inserting delays between hits.
func request_resolve_single_direct_attack(attacker: TCGCardInstance) -> Dictionary:
	if not is_player_turn or current_phase != Constants.TurnPhase.COMBAT:
		return {"damage": 0, "dead": false}
	_waiting_for_player_combat = false
	_current_combat_creature = null
	if not attacker._combat_turns_set:
		attacker._combat_turns_set = true
		attacker.combat_turns_remaining = attacker.get_effective_speed()
	var damage: int = _resolve_direct_player_damage(attacker, false)
	attacker.combat_turns_remaining -= 1
	var dead: bool = _check_hp_death()
	return {"damage": damage, "dead": dead}

## Player request: skip remaining combat actions.
func request_skip_combat() -> void:
	if not is_player_turn or current_phase != Constants.TurnPhase.COMBAT:
		return
	_waiting_for_player_combat = false
	_current_combat_creature = null
	_execute_end_phase()

## Battle controller request: advance to end phase after all attacks are resolved.
## Called in response to the player_all_attacks_resolved signal so the battle controller
## controls when phase advancement happens, not the attack resolution path.
func request_advance_to_end_phase() -> void:
	if current_phase != Constants.TurnPhase.COMBAT:
		return
	_execute_end_phase()

# ---------------------------------------------------------------------------
# Remote opponent (LAN multiplayer) — the `false` side is driven by relayed, validated actions
# instead of the AI. Every method guards on remote_opponent + the opponent's turn + match state +
# the expected phase + the matching awaiting flag, so they are completely inert in single-player
# and reject out-of-turn / out-of-phase input. The bodies mirror the AI paths
# (_run_ai_play_phase / _run_ai_combat) and the player request_* paths, operating on the `false`
# side. The host resolves inst ids to instances before calling these (see the battle controller).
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
	var hand: Array[TCGCardInstance] = board_state.get_hand(side)
	if hand_index < 0 or hand_index >= hand.size():
		return false
	var card: TCGCardInstance = hand[hand_index]
	var cost: int = card.get_spawn_cost()
	if cost > active_spawn_points:
		return false
	if card.definition.card_class != Constants.CardClass.ICON and card.definition.card_class != Constants.CardClass.MINION:
		return false
	# Icons → back row, Minions → front row (enforce default placement, as request_spawn does).
	var target_row: Constants.BoardRow = Constants.BoardRow.FRONT
	if card.definition.card_class == Constants.CardClass.ICON:
		target_row = Constants.BoardRow.BACK
	if not board_state.place_creature(card, target_row, slot, side):
		return false
	hand.remove_at(hand_index)
	active_spawn_points -= cost
	match_stats["player_creatures_spawned" if side else "opponent_creatures_spawned"] += 1
	creature_spawned.emit(card, target_row, slot)
	return true

## Remote opponent equips a gear card from its hand onto a board creature. Mirrors
## request_equip_gear / the AI "equip" action for the `false` side.
func apply_remote_equip(hand_index: int, target_creature: TCGCardInstance) -> bool:
	if not _remote_turn_active() or current_phase != Constants.TurnPhase.PLAY or not awaiting_remote_play:
		return false
	if target_creature == null or board_state.find_card_position(target_creature).is_empty():
		return false
	var hand: Array[TCGCardInstance] = board_state.get_hand(is_player_turn)
	if hand_index < 0 or hand_index >= hand.size():
		return false
	var gear_card: TCGCardInstance = hand[hand_index]
	if gear_card.definition.card_class != Constants.CardClass.GEAR:
		return false
	var displaced_potion: TCGCardInstance = null
	if gear_card.definition.subclass.to_lower() == "potion":
		displaced_potion = target_creature.equipped_consumable
	if not target_creature.equip_gear(gear_card):
		return false
	if displaced_potion != null:
		board_state.move_to_graveyard(displaced_potion)
	hand.remove_at(hand_index)
	gear_equipped.emit(target_creature, gear_card)
	_consume_offensive_potion_if_needed(target_creature, gear_card)
	return true

## Remote opponent plays a special card. `target` may be null for untargeted specials. Mirrors
## the AI "special" block for the `false` side.
func apply_remote_special(hand_index: int, target: TCGCardInstance) -> bool:
	if not _remote_turn_active() or current_phase != Constants.TurnPhase.PLAY or not awaiting_remote_play:
		return false
	if active_specials_played >= 1:
		return false
	var side: bool = is_player_turn
	var hand: Array[TCGCardInstance] = board_state.get_hand(side)
	if hand_index < 0 or hand_index >= hand.size():
		return false
	var special_card: TCGCardInstance = hand[hand_index]
	if special_card.definition.card_class != Constants.CardClass.SPECIAL:
		return false

	var results: Dictionary = SpecialResolver.resolve_special(special_card, target, board_state, side)
	_count_resurrections(results)
	match_stats["steals_self" if side else "steals_enemy"] += int(results.get("stolen_gear_names", []).size())

	# Splash/chain visuals — emit before deaths so positions stay valid (mirrors the AI path).
	for splash: Dictionary in results.get("splash_pattern", []):
		var splash_target: TCGCardInstance = splash.get("splash_target")
		if splash_target == null:
			continue
		splash_resolved.emit(special_card, splash.get("primary_target"), splash_target, splash.get("result", {}))
	for hit: Dictionary in results.get("targets_hit", []):
		var creature: TCGCardInstance = hit.get("creature")
		if creature == null:
			continue
		var hit_result: Dictionary = hit.get("result", {})
		if hit_result.get("killed", false):
			hit_result["pre_death_pos"] = board_state.find_card_position(creature)
			_handle_creature_death(creature)
		if hit.has("damage"):
			attack_resolved.emit(special_card, creature, hit_result)
	for splash: Dictionary in results.get("splash_pattern", []):
		var splash_target2: TCGCardInstance = splash.get("splash_target")
		if splash_target2 != null and splash.get("result", {}).get("killed", false):
			_handle_creature_death(splash_target2)

	hand.remove_at(hand_index)
	active_specials_played += 1
	match_stats["player_specials_used" if side else "opponent_specials_used"] += 1
	board_state.move_to_graveyard(special_card)
	special_played.emit(special_card, results)
	return true

## Remote opponent ends its PLAY phase, advancing to COMBAT.
func apply_remote_end_play() -> bool:
	if not _remote_turn_active() or current_phase != Constants.TurnPhase.PLAY or not awaiting_remote_play:
		return false
	awaiting_remote_play = false
	_execute_combat_phase()
	return true

## Remote opponent attacks a creature with the chosen stance. Mirrors request_attack for the
## `false` side (without the player-UI free-order re-prompt — the remote client drives ordering
## by submitting its next action).
func apply_remote_attack(attacker: TCGCardInstance, chosen_stance: Constants.Stance, target: TCGCardInstance) -> bool:
	if not _remote_turn_active() or current_phase != Constants.TurnPhase.COMBAT or not awaiting_remote_combat:
		return false
	var side: bool = is_player_turn
	if attacker == null or not attacker.can_attack() or not board_state.get_all_creatures(side).has(attacker):
		return false
	var valid_targets: Array[TCGCardInstance] = board_state.get_valid_targets(attacker, side)
	if target == null or not valid_targets.has(target):
		return false
	attacker.switch_stance(chosen_stance)
	if not attacker._combat_turns_set:
		attacker._combat_turns_set = true
		attacker.combat_turns_remaining = attacker.get_effective_speed()
	_resolve_attack(attacker, target)
	attacker.combat_turns_remaining -= 1
	_cleanup_dead_creatures()
	_check_hp_death()
	return true

## Remote opponent flips an attacker's combat stance during planning, before committing the attack.
## Mirrors the host player's right-click-to-toggle-stance (card_battle_controller._toggle_stance),
## which mutates the authoritative creature's stance immediately so the orientation flip shows on
## every viewer's next snapshot. The chosen stance still rides with the eventual apply_remote_attack,
## so this is purely a live-preview sync. Returns true if the stance was applied.
func apply_remote_stance(attacker: TCGCardInstance, chosen_stance: Constants.Stance) -> bool:
	if not _remote_turn_active() or current_phase != Constants.TurnPhase.COMBAT or not awaiting_remote_combat:
		return false
	if attacker == null or not attacker.can_attack() or not board_state.get_all_creatures(is_player_turn).has(attacker):
		return false
	attacker.switch_stance(chosen_stance)
	return true

## Remote opponent makes a direct attack against player 1 (the host). Only legal when the
## attacker has no valid creature targets (front-row-first rule). Mirrors
## request_resolve_single_direct_attack for the `false` side. Returns {"damage": int, "dead": bool}.
func apply_remote_direct_attack(attacker: TCGCardInstance) -> Dictionary:
	if not _remote_turn_active() or current_phase != Constants.TurnPhase.COMBAT or not awaiting_remote_combat:
		return {"damage": 0, "dead": false}
	var side: bool = is_player_turn
	if attacker == null or not attacker.can_attack() or not board_state.get_all_creatures(side).has(attacker):
		return {"damage": 0, "dead": false}
	if not board_state.get_valid_targets(attacker, side).is_empty():
		return {"damage": 0, "dead": false}
	if not attacker._combat_turns_set:
		attacker._combat_turns_set = true
		attacker.combat_turns_remaining = attacker.get_effective_speed()
	# The attacking side strikes the OTHER side's face.
	var damage: int = _resolve_direct_player_damage(attacker, not side)
	attacker.combat_turns_remaining -= 1
	var dead: bool = _check_hp_death()
	return {"damage": damage, "dead": dead}

## Remote opponent ends its COMBAT phase, advancing to END (and passing the turn back).
func apply_remote_skip_combat() -> bool:
	if not _remote_turn_active() or current_phase != Constants.TurnPhase.COMBAT or not awaiting_remote_combat:
		return false
	awaiting_remote_combat = false
	# Mirror the host's own End-Combat behaviour: when the enemy board is empty, the remote side's
	# still-able creatures spend their remaining attacks on the undefended face before the phase
	# ends. Reuses the same authoritative resolver (and its direct_damage_dealt → snapshot/tracer
	# relay) as the timeout path in force_end_turn. Bail early if the match concluded mid-resolution.
	if _auto_attack_undefended_player(is_player_turn):
		return true
	_execute_end_phase()
	return true

## LAN TOURNAMENT referee: the leader's "End Phase" admin button. Ends just the CURRENT phase of the
## active (remote) side — PLAY advances to COMBAT, COMBAT ends the turn — without auto-attacking, so
## the referee can step a stalled match forward. Only valid in a both-remote refereed match; in PLAY
## it forfeits the rest of the side's plays, in COMBAT it forfeits unused attacks. "End Turn" is
## force_end_turn(), which from PLAY runs all the way through to the end of the turn.
func referee_end_phase() -> void:
	if match_state != MatchState.IN_PROGRESS:
		return
	if current_phase == Constants.TurnPhase.PLAY:
		apply_remote_end_play()
	elif current_phase == Constants.TurnPhase.COMBAT:
		apply_remote_skip_combat()

## LAN TOURNAMENT referee: end the match immediately with a declared winner (the leader's "End Match"
## with a winner pick, e.g. to resolve an abandoned match). `player_one_wins` true → the `true` side
## (seat A) wins. Routes through _end_match so the normal match_ended → conclude path fires.
func referee_force_win(player_one_wins: bool) -> void:
	if match_state != MatchState.IN_PROGRESS:
		return
	_end_match("victory" if player_one_wins else "defeat")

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
		# No more attackers — notify the battle controller to decide when to advance.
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
func _run_ai_combat(attackers: Array[TCGCardInstance]) -> void:
	for attacker: TCGCardInstance in attackers:
		while attacker.can_attack():
			# GRAVE_ROB: "attack the graveyard" — spend this combat action to raise a random minion
			# from either graveyard. Prefer the player's graveyard, fall back to its own.
			# Self-limits as the graveyards empty.
			if attacker.has_keyword(&"GRAVE_ROB") and SpecialResolver.can_conjure_from_graveyard(board_state, false):
				if not attacker._combat_turns_set:
					attacker._combat_turns_set = true
					attacker.combat_turns_remaining = attacker.get_effective_speed()
				if ai_action_delay > 0.0 and is_inside_tree():
					await get_tree().create_timer(ai_action_delay).timeout
				# AI is the opponent (is_player = false); the player's graveyard is source_is_player = true.
				var ai_source_is_player: bool = SpecialResolver.graveyard_has_conjurable_minion(board_state, true)
				_resolve_conjure_minion(attacker, false, ai_source_is_player)
				attacker.combat_turns_remaining -= 1
				_cleanup_dead_creatures()
				if _check_hp_death():
					return
				continue

			var targets: Array[TCGCardInstance] = board_state.get_valid_targets(attacker, false)
			if targets.is_empty():
				if not attacker._combat_turns_set:
					attacker._combat_turns_set = true
					attacker.combat_turns_remaining = attacker.get_effective_speed()

				# HEAL element: with no enemies to hit, heal the most-injured Living ally
				# instead of "attacking" the player face with a heal.
				if attacker.get_active_element() == Constants.ElementType.HEAL:
					var best_heal_target: TCGCardInstance = _best_heal_ally(attacker)
					if best_heal_target != null:
						_resolve_attack(attacker, best_heal_target)
						attacker.combat_turns_remaining -= 1
						_cleanup_dead_creatures()
						if _check_hp_death():
							return
						if is_inside_tree():
							await get_tree().create_timer(0.3).timeout
						continue

				# RECYCLE / REUSE: with no enemies to hit, return a card from a graveyard to hand (a
				# recycler's utility action) instead of poking the player's face. Prefer the player's
				# graveyard, fall back to its own. Self-limits as graveyards empty / its hand fills.
				if attacker.has_keyword(&"RECYCLE") or attacker.has_keyword(&"REUSE"):
					var ai_inc_special: bool = attacker.has_keyword(&"REUSE")
					if SpecialResolver.can_receive_recycled_card(board_state, false) \
							and SpecialResolver.can_recycle_from_graveyard(board_state, ai_inc_special):
						# AI is the opponent (is_player = false); the player's graveyard is source_is_player = true.
						var recycle_src_is_player: bool = SpecialResolver.graveyard_has_recyclable_card(board_state, true, ai_inc_special)
						_resolve_recycle_gear(attacker, false, recycle_src_is_player, ai_inc_special)
						attacker.combat_turns_remaining -= 1
						_cleanup_dead_creatures()
						if _check_hp_death():
							return
						if is_inside_tree():
							await get_tree().create_timer(0.3).timeout
						continue

				_resolve_direct_player_damage(attacker, true)
				attacker.combat_turns_remaining -= 1
				if _check_hp_death():
					return
				if is_inside_tree():
					await get_tree().create_timer(0.3).timeout
				continue

			if ai_action_delay > 0.0 and is_inside_tree():
				await get_tree().create_timer(ai_action_delay).timeout

			# AI decides stance + target via personality-driven logic
			var decision: Dictionary = ai_controller.decide_combat_action(attacker, targets)
			var chosen_stance: Constants.Stance = decision.get("stance", Constants.Stance.ATTACK)
			var target: TCGCardInstance = decision.get("target", targets[0])
			if target == null:
				target = targets[0]

			attacker.switch_stance(chosen_stance)

			if not attacker._combat_turns_set:
				attacker._combat_turns_set = true
				attacker.combat_turns_remaining = attacker.get_effective_speed()

			# HEAL element: a heal "attack" heals Living, deals true damage to Undead, and
			# no-ops on Mech (per HealEffMatrix). Redirect to a constructive target — an injured
			# Living ally or an enemy Undead — and never heal the player's creatures.
			if attacker.get_active_element() == Constants.ElementType.HEAL:
				target = _choose_heal_element_target(attacker, targets, target)
				if target == null:
					# Nothing worth healing or damaging — hold rather than heal an enemy.
					attacker.combat_turns_remaining -= 1
					continue

			# LAUNCHER: AI checks whether to fire a launch attack instead of a normal attack
			if attacker.has_keyword(&"LAUNCHER"):
				var friendly_board: Array[TCGCardInstance] = board_state.get_all_creatures(false)
				var candidates: Dictionary = _get_launch_candidates(attacker, friendly_board)
				var enemy_board: Array[TCGCardInstance] = board_state.get_all_creatures(true)
				if _ai_should_launch(attacker, candidates, enemy_board):
					var sacrifice: TCGCardInstance = _ai_select_launch_target(candidates)
					if sacrifice != null:
						_execute_launch_attack(attacker, sacrifice, target)
						attacker.lost_turn_count += 2
						if _check_hp_death():
							return
						continue  # re-check can_attack() — will be false due to lost_turn_count

			_resolve_attack(attacker, target)
			attacker.combat_turns_remaining -= 1
			_cleanup_dead_creatures()
			if _check_hp_death():
				return

	_execute_end_phase()

## Returns the most-injured friendly creature that a HEAL would actually heal.
## HEAL helps only Living creatures (the matrix damages Undead and no-ops on Mech), so
## Undead/Mech allies are skipped. Returns null when no ally would benefit from a heal.
func _best_heal_ally(attacker: TCGCardInstance) -> TCGCardInstance:
	var best: TCGCardInstance = null
	var most_missing: int = 0
	for ally: TCGCardInstance in board_state.get_all_creatures(false):
		if ally == attacker or not ally.is_alive():
			continue
		if ally.is_untargetable():
			continue  # sleeping Icons / UNTARGETABLE allies can't receive a heal-attack
		if Constants.resolve_heal_multiplier("heal", ally.get_effective_living_type()) <= 0.0:
			continue
		var missing: int = ally.max_hp - ally.current_hp
		if missing > most_missing:
			most_missing = missing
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

# ---------------------------------------------------------------------------
# Attack resolution
# ---------------------------------------------------------------------------

## Non-destructively predicts the outcome of attacker hitting target, for the hover
## damage preview. Mirrors the DETERMINISTIC resistance steps of _resolve_attack
## (steps 3-8f) without applying anything and without RNG (DODGE and stun are not
## predicted). Returns:
##   {
##     element: Constants.ElementType,  # the attack element (for tracer color)
##     is_heal: bool,                   # true = this would heal the target
##     immune: bool,                    # true = fully negated (ROTBORN/FIRE_IMMUNE/MECH heal)
##     damage: int,                     # full post-resist damage (drives SPLASH math)
##     dealt: int,                      # damage actually landed on the target (capped at shield+HP,
##                                      #   or the capped heal amount); used for the heal tracer and
##                                      #   as the primary attack tracer only when MOMENTUM carries the
##                                      #   overkill onward. Otherwise the tracer shows `damage` (the
##                                      #   full post-resist punch, including wasted overkill).
##     resisted: int,                   # damage prevented by resistances (0 if none)
##     kills: bool,                     # true if damage would drop the target to 0 HP
##     overkill: int,                   # leftover damage past the target's shield+HP (for momentum)
##   }
func preview_attack(attacker: TCGCardInstance, target: TCGCardInstance) -> Dictionary:
	var element: Constants.ElementType = attacker.get_active_element()
	var raw: int = attacker.get_effective_attack()

	# Steps 4-5: attacker offensive modifiers
	if attacker.has_keyword(&"UNDEAD_BANE") and target.is_undead():
		raw = int(ceil(float(raw) * Constants.DMG_MULT_UNDEAD_BANE))
	if attacker.has_keyword(&"BEAST_WHISPERER") and target.definition.subclass.to_lower() == "beast":
		raw = int(ceil(float(raw) * Constants.DMG_MULT_BEAST_WHISPERER))
	if attacker.has_keyword(&"BOUNTY_HUNTER") and target.definition.card_class == Constants.CardClass.ICON:
		raw += Constants.DMG_BONUS_BOUNTY_HUNTER

	# Step 8b: HEAL vs non-undead heals the target (MECH is immune to heal). The shown
	# amount is capped at the target's missing HP to match _resolve_heal_attack.
	if element == Constants.ElementType.HEAL and not target.is_undead():
		var heal_amount: int = raw
		if attacker.has_keyword(&"CHEF_MASTERY"):
			heal_amount *= Constants.CHEF_MASTERY_HEAL_MULT
		var mech_immune: bool = target.definition.living_type == Constants.LivingType.MECH
		var capped_heal: int = 0 if mech_immune else mini(heal_amount, maxi(0, target.max_hp - target.current_hp))
		return {
			"element": element, "is_heal": true, "immune": mech_immune,
			"damage": capped_heal, "dealt": capped_heal, "resisted": 0,
			"kills": false, "overkill": 0,
		}

	# Step 8c: HEAL vs undead deals 150% true damage
	if element == Constants.ElementType.HEAL and target.is_undead():
		var base_dmg: int = raw
		if attacker.has_keyword(&"CHEF_MASTERY"):
			base_dmg *= Constants.CHEF_MASTERY_HEAL_MULT
		raw = int(ceil(float(base_dmg) * Constants.HEAL_VS_UNDEAD_MULT))

	# Steps 6-8f: target resistances/immunities (HIGH_HEAT, undead physical, RESIST,
	# ANTIDOTE, resist buff) plus full immunities (ROTBORN/FIRE_IMMUNE) — shared helper.
	# Pass the attacker's melee-ness so a melee-type RESIST (Tall Stage) previews exactly as it lands.
	var is_melee: bool = attacker.get_active_attack_type() == Constants.AttackType.MELEE
	var resolved: Dictionary = target.resolve_incoming_damage(element, raw, is_melee)

	# ROTBORN transmutes incoming poison into healing instead of taking damage. Report it as a
	# heal (capped to missing HP, matching _resolve_attack's step 7) so the hover preview paints
	# the square/tracer green and shows a "+N" number rather than a red "no effect" hit.
	if resolved.get("heal", 0) > 0:
		var transmuted_heal: int = mini(int(resolved["heal"]), maxi(0, target.max_hp - target.current_hp))
		return {
			"element": element, "is_heal": true, "immune": false,
			"damage": transmuted_heal, "dealt": transmuted_heal, "resisted": 0,
			"kills": false, "overkill": 0,
		}

	if resolved.get("immune", false):
		return {
			"element": element, "is_heal": false, "immune": true,
			"damage": 0, "dealt": 0, "resisted": raw, "kills": false, "overkill": 0,
		}

	var final_dmg: int = resolved.get("damage", 0)
	var resisted: int = maxi(0, raw - final_dmg)
	var pool: int = target.current_shield + target.current_hp
	var dealt: int = mini(final_dmg, pool)
	var kills: bool = pool > 0 and final_dmg >= pool
	var overkill: int = maxi(0, final_dmg - pool)
	return {
		"element": element, "is_heal": false, "immune": false,
		"damage": final_dmg, "dealt": dealt, "resisted": resisted,
		"kills": kills, "overkill": overkill,
	}

## Resolves a single attack from attacker to target following the keyword pipeline.
## Pipeline: DODGE → base damage → UNDEAD_BANE → BOUNTY_HUNTER → HIGH_HEAT →
##   ROTBORN → undead phys resist → take_damage → elements → LIFESTEAL →
##   REFLECT_MELEE → ELEMENTAL_PARRY → kill/LOOT/momentum
## bonus_damage is added at step 3 for LAUNCHER launch attacks (sacrifice HP contribution).
func _resolve_attack(attacker: TCGCardInstance, target: TCGCardInstance, bonus_damage: int = 0) -> void:
	var attack_element: Constants.ElementType = attacker.get_active_element()

	# Step 2: DODGE check — parameterized DODGE ability chance + buff, capped at 100%
	var dodge_chance: float = target.get_dodge_chance()

	if dodge_chance > 0.0 and randf() < dodge_chance:
		_record_dodge(target)
		var dodge_result: Dictionary = {
			"dodged": true, "shield_absorbed": 0, "hp_lost": 0,
			"killed": false, "overkill": 0, "total_damage": 0,
			"keyword_events": [{"keyword": "DODGE", "text": "DODGE: %s evaded the attack!" % target.definition.card_name}],
		}
		attack_resolved.emit(attacker, target, dodge_result)
		return

	# Step 3: Calculate base damage (bonus_damage added here for LAUNCHER launch attacks)
	var effective_damage: int = attacker.get_effective_attack() + bonus_damage
	var keyword_events: Array[Dictionary] = []
	# Running total of damage prevented by the target's defensive resistances
	# (HIGH_HEAT, undead physical, RESIST, ANTIDOTE, resist buff). Surfaced in the
	# result so the UI can float "resist" text alongside the damage number.
	var resisted_total: int = 0

	# Step 4: UNDEAD_BANE — +50% damage to undead
	if attacker.has_keyword(&"UNDEAD_BANE") and target.is_undead():
		effective_damage = int(ceil(float(effective_damage) * Constants.DMG_MULT_UNDEAD_BANE))
		keyword_events.append({"keyword": "UNDEAD_BANE", "text": "UNDEAD_BANE: %s deals 150%% damage to undead!" % attacker.definition.card_name})

	# Step 4b: BEAST_WHISPERER — +50% damage to Beasts
	if attacker.has_keyword(&"BEAST_WHISPERER") and target.definition.subclass.to_lower() == "beast":
		effective_damage = int(ceil(float(effective_damage) * Constants.DMG_MULT_BEAST_WHISPERER))
		keyword_events.append({"keyword": "BEAST_WHISPERER", "text": "BEAST_WHISPERER: %s deals 150%% damage to Beasts!" % attacker.definition.card_name})

	# Step 5: BOUNTY_HUNTER — +1 damage to Icons
	if attacker.has_keyword(&"BOUNTY_HUNTER") and target.definition.card_class == Constants.CardClass.ICON:
		effective_damage += Constants.DMG_BONUS_BOUNTY_HUNTER
		keyword_events.append({"keyword": "BOUNTY_HUNTER", "text": "BOUNTY_HUNTER: %s deals +1 to Icon!" % attacker.definition.card_name})

	# Step 6: HIGH_HEAT — target resists fire (50% damage, floored)
	if target.has_keyword(&"HIGH_HEAT") and attack_element == Constants.ElementType.FIRE:
		var before_high_heat: int = effective_damage
		effective_damage = int(effective_damage * Constants.RESIST_MULT_HIGH_HEAT)
		resisted_total += before_high_heat - effective_damage
		keyword_events.append({"keyword": "HIGH_HEAT", "text": "HIGH_HEAT: %s resists fire damage!" % target.definition.card_name})

	# Step 7: POISON — ROTBORN transmutes the hit into healing; other UNDEAD are immune (zero
	# damage, no stacks). Poison only affects the living.
	if attack_element == Constants.ElementType.POISON and (target.transmutes_poison() or target.is_immune_to_poison()):
		if target.transmutes_poison():
			var heal_amount: int = mini(effective_damage, maxi(0, target.max_hp - target.current_hp))
			if heal_amount > 0:
				target.current_hp += heal_amount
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
			attack_resolved.emit(attacker, target, heal_result)
			return
		_record_resisted(target, effective_damage)
		var immune_result: Dictionary = {
			"dodged": false, "shield_absorbed": 0, "hp_lost": 0,
			"killed": false, "overkill": 0, "total_damage": 0, "immune": true,
			"keyword_events": [{"keyword": "UNDEAD", "text": "%s is undead — immune to poison!" % target.definition.card_name}],
		}
		attack_resolved.emit(attacker, target, immune_result)
		return

	# Step 7b: FIRE_IMMUNE — target immune to fire (zero damage, no stacks)
	if target.has_keyword(&"FIRE_IMMUNE") and attack_element == Constants.ElementType.FIRE:
		_record_resisted(target, effective_damage)
		var immune_result: Dictionary = {
			"dodged": false, "shield_absorbed": 0, "hp_lost": 0,
			"killed": false, "overkill": 0, "total_damage": 0, "immune": true,
			"keyword_events": [{"keyword": "FIRE_IMMUNE", "text": "FIRE_IMMUNE: %s is immune to fire!" % target.definition.card_name}],
		}
		attack_resolved.emit(attacker, target, immune_result)
		return

	# Step 8: Undead physical resistance — 50% damage from PHYSICAL
	if target.is_undead() and attack_element == Constants.ElementType.PHYSICAL:
		var before_undead_phys: int = effective_damage
		effective_damage = int(effective_damage * Constants.RESIST_MULT_UNDEAD_PHYSICAL)
		resisted_total += before_undead_phys - effective_damage

	# Step 8a-CLEANSE: Spellweaver Jess's Cleanse uses the heal targeting mechanic (may target
	# a friendly OR enemy creature during combat) but, instead of healing, it strips negative
	# token stacks. Intercept before the HEAL branches so no heal/damage is applied.
	var active_ability: CardAbility = attacker.get_active_ability()
	if active_ability != null and active_ability.keyword == &"CLEANSE":
		_resolve_cleanse(attacker, target, maxi(1, active_ability.damage_modifier), keyword_events)
		attacker.combat_turns_remaining -= 1
		return

	# Step 8b: HEAL vs non-undead — heals the target instead of dealing damage.
	# MECH is unaffected (HealEffMatrix[heal][MECH] = 0). Returns early.
	if attack_element == Constants.ElementType.HEAL and not target.is_undead():
		var heal_amount: int = effective_damage
		if attacker.has_keyword(&"CHEF_MASTERY"):
			heal_amount *= Constants.CHEF_MASTERY_HEAL_MULT
			keyword_events.append({"keyword": "CHEF_MASTERY", "text": "CHEF_MASTERY: %s doubles heal amount!" % attacker.definition.card_name})
		_resolve_heal_attack(attacker, target, heal_amount, keyword_events)
		attacker.combat_turns_remaining -= 1
		return

	# Step 8c: HEAL vs undead — 150% damage (heal reverses against undead).
	# CHEF_MASTERY doubles the base before the 150% multiplier.
	if attack_element == Constants.ElementType.HEAL and target.is_undead():
		var base_dmg: int = effective_damage
		if attacker.has_keyword(&"CHEF_MASTERY"):
			base_dmg *= Constants.CHEF_MASTERY_HEAL_MULT
			keyword_events.append({"keyword": "CHEF_MASTERY", "text": "CHEF_MASTERY: %s doubles heal/damage amount!" % attacker.definition.card_name})
		effective_damage = int(ceil(float(base_dmg) * Constants.HEAL_VS_UNDEAD_MULT))
		keyword_events.append({"keyword": "HEAL_UNDEAD", "text": "HEAL vs UNDEAD: %s takes 150%% damage!" % target.definition.card_name})

	# Step 8d: RESIST — elemental: reduce incoming damage if the attack element matches the creature's
	# resist element (e.g. "Resist Storm", or "50% Physical Resistance" on a physical hit, melee or
	# ranged). Works for RESIST from creature abilities and from equipped gear.
	var resist_ability: CardAbility = _find_keyword_ability(target, &"RESIST")
	if resist_ability != null and resist_ability.element == attack_element and effective_damage > 0:
		var reduced: int = int(effective_damage * (1.0 - resist_ability.resist_percent))
		keyword_events.append({"keyword": "RESIST", "text": "RESIST: %s resists %s damage (%.0f%% reduction, %d → %d)!" % [
			target.definition.card_name,
			Constants.ElementType.keys()[attack_element],
			resist_ability.resist_percent * 100.0,
			effective_damage, reduced,
		]})
		resisted_total += effective_damage - reduced
		effective_damage = reduced

	# Step 8d-ter: RESIST_ALL — flat all-element damage reduction (e.g. Enchanted Earth Corset's "50%
	# damage resist"). Unlike the element-gated RESIST above, this reduces incoming damage of ANY
	# element by resist_percent. Works for RESIST_ALL from creature abilities and equipped gear.
	var resist_all_ability: CardAbility = _find_keyword_ability(target, &"RESIST_ALL")
	if resist_all_ability != null and effective_damage > 0:
		var ra_reduced: int = int(effective_damage * (1.0 - resist_all_ability.resist_percent))
		keyword_events.append({"keyword": "RESIST", "text": "RESIST: %s resists %.0f%% of all damage (%d → %d)!" % [
			target.definition.card_name,
			resist_all_ability.resist_percent * 100.0,
			effective_damage, ra_reduced,
		]})
		resisted_total += effective_damage - ra_reduced
		effective_damage = ra_reduced

	# Step 8d-bis: RESIST_MELEE (Tall Stage / DJ Booth — "Melee DMG halved") — halve melee attacks of
	# ANY element, and only melee: ranged/spell hits and specials pass through. This is the fix for the
	# old conflation where the melee-halve was modelled as a physical-ELEMENT RESIST and so wrongly
	# reduced ranged physical hits too.
	var melee_resist_ability: CardAbility = _find_keyword_ability(target, &"RESIST_MELEE")
	if melee_resist_ability != null and _is_melee_attack(attacker) and effective_damage > 0:
		var mr_reduced: int = int(effective_damage * (1.0 - melee_resist_ability.resist_percent))
		keyword_events.append({"keyword": "RESIST", "text": "RESIST: %s resists melee damage (%.0f%% reduction, %d → %d)!" % [
			target.definition.card_name,
			melee_resist_ability.resist_percent * 100.0,
			effective_damage, mr_reduced,
		]})
		resisted_total += effective_damage - mr_reduced
		effective_damage = mr_reduced

	# Step 8e: ANTIDOTE — resist Fire / Poison / Frost: 50% damage reduction (floored).
	# Stack immunity for these elements is enforced separately in apply_element_stack().
	if target.has_keyword(&"ANTIDOTE") and attack_element in Constants.ANTIDOTE_ELEMENTS and effective_damage > 0:
		var antidote_reduced: int = int(effective_damage * Constants.RESIST_MULT_ANTIDOTE)
		keyword_events.append({"keyword": "ANTIDOTE", "text": "ANTIDOTE: %s resists %s damage (50%% reduction, %d → %d)!" % [
			target.definition.card_name,
			Constants.ElementType.keys()[attack_element],
			effective_damage, antidote_reduced,
		]})
		resisted_total += effective_damage - antidote_reduced
		effective_damage = antidote_reduced

	# Step 8f: Temporary all-damage resistance buff (e.g. Arcane Barrier) — reduces any element.
	if target.damage_resist_buff_active and target.damage_resist_buff_pct > 0.0 and effective_damage > 0:
		var resist_reduced: int = int(effective_damage * (1.0 - target.damage_resist_buff_pct))
		keyword_events.append({"keyword": "RESIST", "text": "RESIST: %s resists %.0f%% of all damage (%d → %d)!" % [
			target.definition.card_name,
			target.damage_resist_buff_pct * 100.0,
			effective_damage, resist_reduced,
		]})
		resisted_total += effective_damage - resist_reduced
		effective_damage = resist_reduced

	# Step 9: Apply damage (shields first, then HP)
	var damage_result: Dictionary = target.take_damage(effective_damage)
	damage_result["keyword_events"] = keyword_events
	damage_result["resisted"] = resisted_total
	_record_resisted(target, resisted_total)

	var dealt: int = damage_result.get("hp_lost", 0) + damage_result.get("shield_absorbed", 0)
	if attacker.controller_is_player:
		match_stats["player_damage_dealt"] += dealt
		_record_damage_by_element(match_stats["player_damage_by_element"], attack_element, dealt)
	else:
		match_stats["opponent_damage_dealt"] += dealt
		_record_damage_by_element(match_stats["opponent_damage_by_element"], attack_element, dealt)

	# Step 10: Element stacks (elemental proc) — use the active-stance ability for proc chance
	var _active_ability: CardAbility = attacker.get_active_ability()
	if _active_ability != null:
		# UNDEAD block poison stack application (ROTBORN accrues & heals instead); FIRE_IMMUNE
		# blocks fire stack application. (Poison attacks on undead/ROTBORN already return at
		# Step 7, so this guards only the residual/non-attack-element cases.)
		var skip_element: bool = (target.is_immune_to_poison() and attack_element == Constants.ElementType.POISON) \
			or (target.has_keyword(&"FIRE_IMMUNE") and attack_element == Constants.ElementType.FIRE)
		if not skip_element:
			var proc_chance: int = _active_ability.elemental_chance
			var elem_result: Dictionary = EffectElements.apply_element_on_hit(
				attacker, target, attack_element, proc_chance, maxi(1, _active_ability.stack_count)
			)
			if elem_result["applied"]:
				_emit_element_stack(target, elem_result["element"], elem_result["new_count"])

	# Physical stun chance
	if attack_element == Constants.ElementType.PHYSICAL:
		if randi() % 100 < Constants.PHYSICAL_STUN_CHANCE_PCT:
			target.is_stunned = true
			_record_stun(target)
			creature_stunned.emit(target)

	# BURN_ON_HIT: apply 1 fire stack to target on hit (unconditional element stack)
	if attacker.has_keyword(&"BURN_ON_HIT"):
		target.apply_element_stack(Constants.ElementType.FIRE, 1)
		var fire_count: int = target.element_stacks.get(Constants.ElementType.FIRE, 0)
		_emit_element_stack(target, Constants.ElementType.FIRE, fire_count)

	# POISON_BLADES: apply 1 poison stack to target on hit. apply_element_stack() self-guards
	# undead immunity (no stack accrues); ROTBORN still stacks and heals from it on tick. Only
	# surface the pip to the UI when a stack was actually applied.
	if _find_keyword_ability(attacker, &"POISON_BLADES") != null:
		var poison_before: int = target.element_stacks.get(Constants.ElementType.POISON, 0)
		target.apply_element_stack(Constants.ElementType.POISON, 1)
		var poison_count: int = target.element_stacks.get(Constants.ElementType.POISON, 0)
		if poison_count > poison_before:
			_emit_element_stack(target, Constants.ElementType.POISON, poison_count)

	# Step 11: LIFESTEAL — heal 1 HP when dealing HP damage (bypasses undead heal restriction)
	if attacker.has_keyword(&"LIFESTEAL") and damage_result["hp_lost"] > 0:
		_record_healing(attacker, mini(1, attacker.max_hp - attacker.current_hp))
		attacker.current_hp = mini(attacker.current_hp + 1, attacker.max_hp)
		keyword_events.append({"keyword": "LIFESTEAL", "text": "LIFESTEAL: %s drains 1 HP!" % attacker.definition.card_name})

	# Step 12b: SPLASH — deal floor(effective_damage/2) to creatures adjacent to the target.
	# DODGE applies normally. 50% chance to apply 1 element stack to each adjacent target.
	if attacker.has_keyword(&"SPLASH") and effective_damage > 0:
		_resolve_splash_damage(attacker, target, effective_damage, attack_element)

	var reflect_value: int = _get_reflect_value(target)

	# Step 13: REFLECT_MELEE — triggers even if target died (simultaneous reaction to being hit)
	# NOTE: target.is_alive() intentionally NOT checked here — the reflect is a reaction to
	# the blow landing, not to the target surviving. attacker.is_alive() checked to handle
	# edge cases where the attacker was killed earlier in a multi-hit scenario.
	# Damage goes through shields first via take_damage().
	if _is_melee_attack(attacker) and attacker.is_alive():
		if reflect_value > 0:
			var reflect_result: Dictionary = attacker.take_damage(reflect_value)
			var shield_note: String = " (%d blocked by shield)" % reflect_result["shield_absorbed"] if reflect_result["shield_absorbed"] > 0 else ""
			keyword_events.append({"keyword": "REFLECT_MELEE", "text": "PARRY: %s reflects %d damage to %s!%s" % [target.definition.card_name, reflect_value, attacker.definition.card_name, shield_note]})
			parry_resolved.emit(target, attacker, reflect_value, Constants.ElementType.PHYSICAL)
			if reflect_result["killed"]:
				_handle_creature_death(attacker)

	# Step 14: ELEMENTAL_PARRY — reflects 1 elemental damage + applies 1 element stack.
	# Triggers even if target died (simultaneous reaction to being hit).
	# attacker.is_alive() checked here — step 13 (PARRY/REFLECT) may have killed the attacker.
	# A creature with both PARRY and ELEMENTAL_PARRY triggers step 13 first (full reflect damage),
	# then step 14 adds the elemental damage + stack on top if the attacker survived.
	if _is_melee_attack(attacker) and attacker.is_alive() and target.has_keyword(&"ELEMENTAL_PARRY"):
		var parry_ability: CardAbility = _find_keyword_ability(target, &"ELEMENTAL_PARRY")
		if parry_ability:
			var parry_element: Constants.ElementType = parry_ability.element
			var elem_name: String = Constants.ElementType.keys()[parry_element]

			# 1 elemental damage to attacker (shields first, then HP)
			var parry_dmg: Dictionary = attacker.take_damage(1)
			keyword_events.append({"keyword": "ELEMENTAL_PARRY", "text": "ELEMENTAL_PARRY: %s deals 1 %s damage to %s!" % [target.definition.card_name, elem_name, attacker.definition.card_name]})
			parry_resolved.emit(target, attacker, 1, parry_element)
			if parry_dmg["killed"]:
				_handle_creature_death(attacker)

			# Apply 1 element stack only if attacker survived the flat damage
			if attacker.is_alive() and parry_element in Constants.STACKING_ELEMENTS:
				attacker.apply_element_stack(parry_element, 1)
				var parry_count: int = attacker.element_stacks.get(parry_element, 0)
				_emit_element_stack(attacker, parry_element, parry_count)
				keyword_events.append({"keyword": "ELEMENTAL_PARRY", "text": "ELEMENTAL_PARRY: %s applies 1 %s stack to %s (now %d)" % [target.definition.card_name, elem_name, attacker.definition.card_name, parry_count]})

	# Step 14b: PICKPOCKET — defense-stance reaction. When a creature in DEFENSE stance
	# is attacked, it has a 50% chance to steal one random equipped gear from the attacker
	# into its controller's hand. Reaction to being hit, so it fires even if the defender died.
	if target.stance == Constants.Stance.DEFENSE and target.has_keyword(&"PICKPOCKET"):
		_resolve_pickpocket(target, attacker, keyword_events)

	attack_resolved.emit(attacker, target, damage_result)

	# Step 15: Kill check
	if damage_result["killed"]:
		# LOOT check before graveyard
		if attacker.has_keyword(&"LOOT") or attacker.has_keyword(&"LOOT!"):
			_resolve_loot(attacker, target)

		# Capture killed target's board position BEFORE death removes it from the board.
		# EffectMomentum.resolve_chain looks up the killed slot to find the next target in
		# the same row; if the card is already gone the lookup returns empty and the chain
		# skips every remaining creature and goes straight to player HP.
		var pre_death_pos: Dictionary = {}
		if attacker.is_alive() and attacker.has_keyword(&"MOMENTUM") and damage_result["overkill"] > 0:
			pre_death_pos = board_state.find_card_position(target)

		_handle_creature_death(target)

		# MOMENTUM chain
		if attacker.is_alive() and attacker.has_keyword(&"MOMENTUM") and damage_result["overkill"] > 0:
			var chain_results: Array[Dictionary] = EffectMomentum.resolve_chain(
				attacker, target, damage_result["overkill"], board_state, pre_death_pos
			)
			for cr: Dictionary in chain_results:
				if cr.get("killed", false) and cr["target"] != null:
					_handle_creature_death(cr["target"])
			momentum_chain.emit(attacker, target, pre_death_pos, chain_results)

		# BLOODLUST: +1 permanent attack on kill (survives aura recalculation)
		if attacker.is_alive() and attacker.has_keyword(&"BLOODLUST"):
			attacker.bonus_attack += 1

		# BONEHUNTER: +1 permanent shield on kill (survives shield resets via get_effective_shield)
		if attacker.is_alive() and attacker.has_keyword(&"BONEHUNTER"):
			attacker.bonus_shield += 1
			attacker.current_shield += 1  # Immediate effect for the rest of current combat

	# Step 16: STUN — on-hit stun proc (only if target survived the attack)
	if target.is_alive():
		var stun_ability: CardAbility = _find_keyword_ability(attacker, &"STUN")
		if stun_ability != null and randf() < stun_ability.stun_chance:
			target.is_stunned = true
			_record_stun(target)
			creature_stunned.emit(target)

## Resolves SPLASH damage to creatures adjacent to the primary target.
## Deals floor(effective_damage/2) to each alive adjacent creature in the same row.
## DODGE checks apply normally. 50% chance to apply 1 element stack to each adjacent target.
func _resolve_splash_damage(attacker: TCGCardInstance, primary_target: TCGCardInstance, effective_damage: int, attack_element: Constants.ElementType) -> void:
	# int(x * 0.5) == int(x / 2.0) for the non-negative damage values used here.
	var splash_damage: int = int(effective_damage * Constants.SPLASH_FRACTION)
	if splash_damage <= 0:
		return
	var adjacents: Array[TCGCardInstance] = board_state.get_adjacent_creatures(primary_target)
	for adj: TCGCardInstance in adjacents:
		# UNTARGETABLE / BURROW (and STEALTH, BODY_DOUBLE, sleeping Icons): a protected adjacent
		# creature isn't caught by splash even though the primary target beside it was hit.
		if not adj.can_be_targeted():
			continue
		# DODGE check for each adjacent target
		var dodge_chance: float = adj.get_dodge_chance()
		if dodge_chance > 0.0 and randf() < dodge_chance:
			_record_dodge(adj)
			var dodge_result: Dictionary = {
				"dodged": true, "shield_absorbed": 0, "hp_lost": 0,
				"killed": false, "overkill": 0, "total_damage": 0,
				"keyword_events": [{"keyword": "DODGE", "text": "DODGE: %s evaded the splash!" % adj.definition.card_name}],
			}
			splash_resolved.emit(attacker, primary_target, adj, dodge_result)
			continue

		var splash_result: Dictionary = adj.take_damage(splash_damage)
		splash_result["keyword_events"] = []

		var dealt: int = splash_result.get("hp_lost", 0) + splash_result.get("shield_absorbed", 0)
		if attacker.controller_is_player:
			match_stats["player_damage_dealt"] += dealt
			_record_damage_by_element(match_stats["player_damage_by_element"], attack_element, dealt)
		else:
			match_stats["opponent_damage_dealt"] += dealt
			_record_damage_by_element(match_stats["opponent_damage_by_element"], attack_element, dealt)

		# 50% chance to apply 1 element stack to adjacent target
		if attack_element in Constants.STACKING_ELEMENTS and randf() < Constants.SPLASH_STACK_CHANCE:
			adj.apply_element_stack(attack_element, 1)
			var stack_count: int = adj.element_stacks.get(attack_element, 0)
			_emit_element_stack(adj, attack_element, stack_count)

		splash_resolved.emit(attacker, primary_target, adj, splash_result)

		# Kill check for adjacent target
		if splash_result["killed"]:
			_handle_creature_death(adj)

## Resolves SPLASH healing to creatures adjacent to the primary heal target.
## Deals floor(heal_amount/2) healing to each alive adjacent ally (Living only, Mech immune).
func _resolve_splash_heal(attacker: TCGCardInstance, primary_target: TCGCardInstance, heal_amount: int) -> void:
	var splash_heal: int = int(heal_amount * Constants.SPLASH_FRACTION)
	if splash_heal <= 0:
		return
	var adjacents: Array[TCGCardInstance] = board_state.get_adjacent_creatures(primary_target)
	for adj: TCGCardInstance in adjacents:
		# UNTARGETABLE / BURROW (and STEALTH, BODY_DOUBLE, sleeping Icons): a protected adjacent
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
			continue
		# Living — heal (capped at max HP)
		var actual_splash_heal: int = mini(splash_heal, adj.max_hp - adj.current_hp)
		if actual_splash_heal > 0:
			adj.current_hp += actual_splash_heal
			_record_healing(adj, actual_splash_heal)
		splash_heal_resolved.emit(attacker, primary_target, adj, actual_splash_heal)

## Resolves direct damage to player HP when no creatures to target.
func _resolve_direct_player_damage(attacker: TCGCardInstance, target_is_player: bool) -> int:
	var effective_attack: int = attacker.get_effective_attack()
	var element: Constants.ElementType = attacker.get_active_element()
	board_state.damage_player(target_is_player, effective_attack)
	direct_damage_dealt.emit(attacker, target_is_player, effective_attack, element)
	return effective_attack

# ---------------------------------------------------------------------------
# Keyword helpers
# ---------------------------------------------------------------------------

## Finds the CardAbility carrying a specific keyword on a creature or its equipped gear.
## Checks attack_ability, defense_ability, class_ability on the creature first,
## then repeats for each gear slot. Returns null if the keyword is not found anywhere.
## Use this for parameterized keywords (RESIST, STUN) where resist_percent / stun_chance
## must be read from the ability. Also handles gear-equipped keywords (bc_light_whip, gg_garden_shovel).
static func _find_keyword_ability(card: TCGCardInstance, keyword: StringName) -> CardAbility:
	return card.find_ability_with_keyword(keyword)

## Finds the active REGENERATE ability for a creature, so its heal amount can be read.
## Creature abilities are stance-aware (class_ability + top-level always; attack_ability only in
## ATTACK stance; defense_ability only in DEFENSE stance), mirroring has_active_stance_keyword().
## Equipped gear (e.g. Misha's Amulet) is always active regardless of stance.
static func _find_active_regenerate_ability(card: TCGCardInstance) -> CardAbility:
	var def: CardDefinition = card.definition
	if def.class_ability != null and def.class_ability.keyword == &"REGENERATE":
		return def.class_ability
	if card.stance == Constants.Stance.ATTACK:
		if def.attack_ability != null and def.attack_ability.keyword == &"REGENERATE":
			return def.attack_ability
	else:
		if def.defense_ability != null and def.defense_ability.keyword == &"REGENERATE":
			return def.defense_ability
	for gear: Variant in [card.equipped_weapon, card.equipped_shield_gear, card.equipped_armor, card.equipped_amulet]:
		var gear_card: TCGCardInstance = gear as TCGCardInstance
		if gear_card == null:
			continue
		for ability: Variant in [gear_card.definition.get_gear_ability(), gear_card.definition.defense_ability, gear_card.definition.class_ability]:
			var ab: CardAbility = ability as CardAbility
			if ab != null and ab.keyword == &"REGENERATE":
				return ab
	return null

## Returns true if the attacker's attack is melee (not RANGED or SPELL).
func _is_melee_attack(attacker: TCGCardInstance) -> bool:
	return attacker.get_active_attack_type() == Constants.AttackType.MELEE

# ---------------------------------------------------------------------------
# LAUNCHER helpers — launch targeting, execution, and AI decision
# ---------------------------------------------------------------------------

## Returns true if the launcher has at least one valid launch candidate on the friendly board.
## LAUNCHABLE creatures are always valid. Non-LAUNCHABLE creatures must pass can_be_targeted()
## (so BODY_DOUBLE + allies present excludes Empress Rachel as expected).
static func _has_valid_launch_targets(launcher: TCGCardInstance, friendly_board: Array) -> bool:
	for ally: TCGCardInstance in friendly_board:
		if ally == launcher or not ally.is_alive():
			continue
		if ally.has_keyword(&"LAUNCHABLE") or ally.can_be_targeted():
			return true
	return false

## Returns categorised launch candidates: LAUNCHABLE (survive) and sacrifice (destroyed).
## Result: {"launchable": Array[TCGCardInstance], "sacrifice": Array[TCGCardInstance]}
static func _get_launch_candidates(launcher: TCGCardInstance, friendly_board: Array) -> Dictionary:
	var launchable: Array[TCGCardInstance] = []
	var sacrifice: Array[TCGCardInstance] = []
	for ally: TCGCardInstance in friendly_board:
		if ally == launcher or not ally.is_alive():
			continue
		if ally.has_keyword(&"LAUNCHABLE"):
			launchable.append(ally)
		elif ally.can_be_targeted():
			sacrifice.append(ally)
	return {"launchable": launchable, "sacrifice": sacrifice}

## Executes the launch: optionally destroys the sacrifice, then resolves an attack with
## bonus_damage = sacrifice.current_hp added to the launcher's effective attack.
## Sets up turn-tracking (combat_turns_set), decrements combat_turns_remaining, and
## runs cleanup. Does NOT set lost_turn_count — callers are responsible for that.
func _execute_launch_attack(launcher: TCGCardInstance, sacrifice: TCGCardInstance, target: TCGCardInstance) -> void:
	var bonus_damage: int = sacrifice.current_hp
	# LAUNCHABLE creatures survive the launch unharmed
	if not sacrifice.has_keyword(&"LAUNCHABLE"):
		_handle_creature_death(sacrifice)
	# Commit stance / speed on first attack
	if not launcher._combat_turns_set:
		launcher._combat_turns_set = true
		launcher.combat_turns_remaining = launcher.get_effective_speed()
	_resolve_attack(launcher, target, bonus_damage)
	launcher.combat_turns_remaining -= 1
	_cleanup_dead_creatures()

## Player request: execute a launch attack. Validates that it is the player's combat turn,
## kills or preserves the sacrifice, resolves the boosted attack, then stuns the launcher
## for 2 turns (lost_turn_count) before resuming free-order combat.
func request_launch_attack(launcher: TCGCardInstance, stance: Constants.Stance,
		sacrifice: TCGCardInstance, target: TCGCardInstance) -> void:
	if not is_player_turn or current_phase != Constants.TurnPhase.COMBAT:
		return
	if not _waiting_for_player_combat:
		return
	if not launcher.can_attack() or not board_state.get_all_creatures(true).has(launcher):
		return
	_waiting_for_player_combat = false
	_current_combat_creature = null
	launcher.switch_stance(stance)
	_execute_launch_attack(launcher, sacrifice, target)
	launcher.lost_turn_count += 2
	if _check_hp_death():
		return
	_resume_free_order_combat(launcher)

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

## Returns the reflect damage value for a creature with REFLECT_MELEE, PARRY, or REFLECT_MELEE_X keyword.
## PARRY and REFLECT_MELEE reflect the creature's current effective attack stat (stance + gear aware).
## REFLECT_MELEE_X hardcoded keywords override with a fixed value.
func _get_reflect_value(creature: TCGCardInstance) -> int:
	# Pattern 1: REFLECT_MELEE or PARRY — reflects the creature's current effective attack.
	# Stance and gear affect this value, creating interesting tactical choices for PARRY creatures.
	if creature.has_keyword(&"REFLECT_MELEE") or creature.has_keyword(&"PARRY"):
		return creature.get_effective_attack()

	# Pattern 2: REFLECT_MELEE_X — hardcoded value override encoded in the keyword name.
	var def: CardDefinition = creature.definition
	var all_keywords: Array[String] = []
	for kw: StringName in def.keywords:
		all_keywords.append(str(kw))
	if def.attack_ability and str(def.attack_ability.keyword) != "":
		all_keywords.append(str(def.attack_ability.keyword))
	if def.defense_ability and str(def.defense_ability.keyword) != "":
		all_keywords.append(str(def.defense_ability.keyword))
	if def.class_ability and str(def.class_ability.keyword) != "":
		all_keywords.append(str(def.class_ability.keyword))

	for kw_str: String in all_keywords:
		if kw_str.begins_with("REFLECT_MELEE_"):
			var value_str: String = kw_str.substr("REFLECT_MELEE_".length())
			if value_str.is_valid_int():
				return value_str.to_int()

	return 0

## Resolves PICKPOCKET — a DEFENSE-stance reaction triggered when this creature is attacked.
## 50% chance to steal one random equipped gear from the attacker into the defender's hand.
## strip_gear() reverses the gear's stat bonuses on the attacker before the card moves to hand.
func _resolve_pickpocket(defender: TCGCardInstance, attacker: TCGCardInstance, keyword_events: Array[Dictionary]) -> void:
	if randf() >= Constants.PICKPOCKET_STEAL_CHANCE:
		return
	var gear_slots: Array[TCGCardInstance] = []
	if attacker.equipped_weapon != null:
		gear_slots.append(attacker.equipped_weapon)
	if attacker.equipped_shield_gear != null:
		gear_slots.append(attacker.equipped_shield_gear)
	if attacker.equipped_armor != null:
		gear_slots.append(attacker.equipped_armor)
	if attacker.equipped_amulet != null:
		gear_slots.append(attacker.equipped_amulet)
	if gear_slots.is_empty():
		return
	var stolen: TCGCardInstance = gear_slots[randi() % gear_slots.size()]
	if attacker.strip_gear(stolen):
		var defender_hand: Array[TCGCardInstance] = board_state.get_hand(defender.controller_is_player)
		defender_hand.append(stolen)
		_record_steal(defender)
		keyword_events.append({"keyword": "PICKPOCKET", "text": "PICKPOCKET: %s steals %s from %s!" % [defender.definition.card_name, stolen.definition.card_name, attacker.definition.card_name]})

## Resolves LOOT keyword on kill — 50% chance to steal each equipped gear to hand.
func _resolve_loot(attacker: TCGCardInstance, target: TCGCardInstance) -> void:
	var gear_slots: Array = [
		target.equipped_weapon,
		target.equipped_shield_gear,
		target.equipped_armor,
		target.equipped_amulet,
	]
	for gear: Variant in gear_slots:
		if gear == null:
			continue
		var gear_card: TCGCardInstance = gear as TCGCardInstance
		if randf() < Constants.LOOT_STEAL_CHANCE:
			var attacker_hand: Array[TCGCardInstance] = board_state.get_hand(attacker.controller_is_player)
			attacker_hand.append(gear_card)
			_record_steal(attacker)
	# Clear gear from the dead creature
	target.equipped_weapon = null
	target.equipped_shield_gear = null
	target.equipped_armor = null
	target.equipped_amulet = null

## Resolves a HEAL element attack against a non-undead target.
## Living targets are healed; Mech targets are unaffected (HealEffMatrix[heal][MECH] = 0).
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
	var actual_heal: int = mini(heal_amount, target.max_hp - target.current_hp)
	if actual_heal > 0:
		target.current_hp += actual_heal
		_record_healing(target, actual_heal)
	var heal_result: Dictionary = {
		"shield_absorbed": 0, "hp_lost": 0, "killed": false,
		"overkill": 0, "total_damage": 0, "healed": actual_heal,
		"keyword_events": keyword_events,
	}
	attack_resolved.emit(attacker, target, heal_result)

	# SPLASH heal — heal adjacent allies for floor(heal_amount/2).
	# AOE_HEAL is the per-ability keyword used by cards like Heal Mage Misha; SPLASH is the
	# generic board keyword. Both trigger the same splash heal behaviour.
	if (attacker.has_keyword(&"SPLASH") or attacker.has_keyword(&"AOE_HEAL")) and heal_amount > 0:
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

## Auto-switches ACROBAT / GRACEFUL_TRANSITIONS creatures to DEFENSE stance after combat.
## Called at the start of _execute_end_phase() so the stance is set before the opponent's turn.
func _post_combat_graceful_transitions(is_current: bool) -> void:
	for creature: TCGCardInstance in board_state.get_all_creatures(is_current):
		# GRACEFUL_TRANSITIONS may come from the creature's own ability (Skydancer Rachel) or
		# from equipped gear (Shadow Cloak); _find_keyword_ability also scans gear slots, which
		# creature.has_keyword() does not.
		var graceful: bool = (creature.has_keyword(&"ACROBAT")
			or creature.has_keyword(&"GRACEFUL_TRANSITIONS")
			or _find_keyword_ability(creature, &"GRACEFUL_TRANSITIONS") != null)
		if graceful:
			if creature.stance != Constants.Stance.DEFENSE:
				creature.switch_stance(Constants.Stance.DEFENSE)
				creature_state_changed.emit(creature, creature.creature_state)

# ---------------------------------------------------------------------------
# END phase — automatic
# ---------------------------------------------------------------------------

func _execute_end_phase() -> void:
	# ACROBAT / GRACEFUL_TRANSITIONS: auto-switch to DEFENSE after the current player's
	# combat phase ends. Happens before END phase effects so the creature is in DEFENSE
	# stance when the opponent's combat phase begins next turn.
	_post_combat_graceful_transitions(is_player_turn)

	current_phase = Constants.TurnPhase.END
	phase_changed.emit(current_phase)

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
	var upkeep_creatures: Array[TCGCardInstance] = board_state.get_all_creatures(not is_player_turn)

	# 1. Element stack effects tick (via EffectElements)
	for card: TCGCardInstance in upkeep_creatures:
		if not card.is_alive():
			continue
		var tick_results: Dictionary = EffectElements.resolve_element_ticks(card)
		if tick_results.has("fire"):
			burn_tick.emit(card, tick_results["fire"]["stacks"], tick_results["fire"])
		if tick_results.has("sanguine"):
			sanguine_drain.emit(card, tick_results["sanguine"]["max_hp_drained"])
		if tick_results.has("frost") and tick_results["frost"].get("frozen", false):
			creature_frozen.emit(card)
		if tick_results.has("storm") and tick_results["storm"].get("stunned", false):
			_record_stun(card)
			creature_stunned.emit(card)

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

	# 4. Tick buffs
	for card: TCGCardInstance in all_creatures:
		card.tick_buffs()

	# 5. Clear stun/frost on current player's creatures; decrement LAUNCHER lost_turn_count
	for card: TCGCardInstance in board_state.get_all_creatures(is_player_turn):
		if card.lost_turn_count > 0:
			card.lost_turn_count -= 1
			# Keep is_stunned true if turns remain, clear it when counter hits 0
			if card.lost_turn_count > 0:
				card.is_stunned = true
			else:
				card.is_stunned = false
		else:
			card.is_stunned = false
		card.is_frozen = false

	# Cleanup dead
	_cleanup_dead_creatures()

	# 6. Check win condition
	if _check_hp_death():
		return

	# 7. Pass turn
	is_player_turn = not is_player_turn
	_begin_turn()

# ---------------------------------------------------------------------------
# Death and cleanup
# ---------------------------------------------------------------------------

func _handle_creature_death(card: TCGCardInstance) -> void:
	_record_creature_slain(card)
	board_state.move_to_graveyard(card)
	creature_killed.emit(card)

## Folds a creature's death into the per-match slain tallies, once per creature. Opponent-
## controlled deaths are the player's kills ("enemy"); player-controlled deaths are the player's
## losses ("ally"). Each is bucketed by Rarity and by CardClass; only ICON / MINION are counted.
func _record_creature_slain(card: TCGCardInstance) -> void:
	if card.slain_counted or card.definition == null:
		return
	var card_class: int = card.definition.card_class
	if card_class != Constants.CardClass.ICON and card_class != Constants.CardClass.MINION:
		return
	card.slain_counted = true
	var rarity: int = card.definition.rarity
	if card.controller_is_player:
		_bump_stat(match_stats["ally_slain_by_rarity"], rarity)
		_bump_stat(match_stats["ally_slain_by_class"], card_class)
	else:
		_bump_stat(match_stats["enemy_slain_by_rarity"], rarity)
		_bump_stat(match_stats["enemy_slain_by_class"], card_class)

## Adds positive damage to a {ElementType(int) → total} bucket. No-op for non-positive amounts.
func _record_damage_by_element(bucket: Dictionary, element: Constants.ElementType, amount: int) -> void:
	if amount <= 0:
		return
	bucket[int(element)] = int(bucket.get(int(element), 0)) + amount

## Increments a {key(int) → count} bucket by one.
func _bump_stat(bucket: Dictionary, key: int) -> void:
	bucket[key] = int(bucket.get(key, 0)) + 1

## Single chokepoint for "an elemental effect landed on a creature": tallies it for the Stats
## screen (by element, split into effects inflicted on enemies vs taken by the player) and then
## emits element_stack_applied for the UI. Every stack application routes through here.
func _emit_element_stack(target: TCGCardInstance, element: Constants.ElementType, new_count: int) -> void:
	if target.controller_is_player:
		_bump_stat(match_stats["elements_taken"], int(element))
	else:
		_bump_stat(match_stats["elements_inflicted"], int(element))
	element_stack_applied.emit(target, element, new_count)

## Records HP healed onto the player's own creatures (positive amounts only) toward lifetime
## healing. No-op for the opponent's creatures or non-positive amounts.
func _record_healing(card: TCGCardInstance, amount: int) -> void:
	if amount > 0 and card.controller_is_player:
		match_stats["player_healing"] += amount

## Records HP damage prevented by the player's own creatures' resistances/immunities (positive
## amounts only) toward lifetime damage resisted. No-op for the opponent's creatures.
func _record_resisted(card: TCGCardInstance, amount: int) -> void:
	if amount > 0 and card.controller_is_player:
		match_stats["player_damage_resisted"] += amount

## Tallies creatures raised from a graveyard. A resolver result reports "resurrect" and lists the
## raised creature(s) — now on the resurrector's board — in targets_hit. Each raised creature is
## bucketed by Rarity and CardClass and split by side: a player-controlled raise is the player's
## own ("ally"); an opponent-controlled raise is the opponent's ("enemy"). Mirrors slain tallies.
func _count_resurrections(results: Dictionary) -> void:
	if results.get("special_effect", "") != "resurrect":
		return
	for hit: Dictionary in results.get("targets_hit", []):
		var creature: TCGCardInstance = hit.get("creature")
		if creature == null or creature.definition == null:
			continue
		var card_class: int = creature.definition.card_class
		if card_class != Constants.CardClass.ICON and card_class != Constants.CardClass.MINION:
			continue
		if board_state.find_card_position(creature).is_empty():
			continue
		var rarity: int = creature.definition.rarity
		if creature.controller_is_player:
			_bump_stat(match_stats["ally_resurrected_by_rarity"], rarity)
			_bump_stat(match_stats["ally_resurrected_by_class"], card_class)
		else:
			_bump_stat(match_stats["enemy_resurrected_by_rarity"], rarity)
			_bump_stat(match_stats["enemy_resurrected_by_class"], card_class)

## Records a dodge for the Stats screen. A player-controlled dodger counts as "self"; an
## opponent-controlled dodger counts as "enemy".
func _record_dodge(dodger: TCGCardInstance) -> void:
	if dodger != null and dodger.controller_is_player:
		match_stats["dodges_self"] += 1
	else:
		match_stats["dodges_enemy"] += 1

## Records a stun for the Stats screen, measured in turns lost. A player-controlled victim counts
## as "self"; an opponent-controlled victim counts as "enemy".
func _record_stun(victim: TCGCardInstance, turns: int = 1) -> void:
	if turns <= 0:
		return
	if victim != null and victim.controller_is_player:
		match_stats["stuns_self"] += turns
	else:
		match_stats["stuns_enemy"] += turns

## Records a gear steal for the Stats screen. A player-controlled thief counts as "self"; an
## opponent-controlled thief counts as "enemy".
func _record_steal(thief: TCGCardInstance, count: int = 1) -> void:
	if count <= 0:
		return
	if thief != null and thief.controller_is_player:
		match_stats["steals_self"] += count
	else:
		match_stats["steals_enemy"] += count

func _cleanup_dead_creatures() -> void:
	for is_player: bool in [true, false]:
		for card: TCGCardInstance in board_state.get_all_creatures(is_player):
			if not card.is_alive():
				_handle_creature_death(card)

# ---------------------------------------------------------------------------
# Win/loss checks
# ---------------------------------------------------------------------------

## Checks if either player's HP <= 0. Returns true if match ended.
func _check_hp_death() -> bool:
	if board_state.player_hp <= 0 and board_state.opponent_hp <= 0:
		_end_match("defeat")
		return true
	elif board_state.opponent_hp <= 0:
		_end_match("victory")
		return true
	elif board_state.player_hp <= 0:
		_end_match("defeat")
		return true
	return false

func _end_match(result: String) -> void:
	match result:
		"victory":
			match_state = MatchState.VICTORY
		_:
			match_state = MatchState.DEFEAT
	match_ended.emit(result)
