## TCGMatchManager — the turn loop orchestrator for Icons TCG matches.
## Manages a complete card game match from setup through victory/defeat.
## Does NOT handle loot/unlocks — that's the caller's job.
class_name TCGMatchManager
extends Node

# ---------------------------------------------------------------------------
# Signals
# ---------------------------------------------------------------------------

signal match_started
signal turn_started(turn_num: int, is_player: bool)
signal turn_ended
signal match_ended(result: String)  # "victory", "defeat", or "draw"
signal card_drawn(card: TCGCardInstance, is_player: bool)
signal card_played_on_board(card: TCGCardInstance, is_player: bool)
signal combat_resolved(attacker: TCGCardInstance, defender: TCGCardInstance, damage: int)
signal card_destroyed(card: TCGCardInstance)

# ---------------------------------------------------------------------------
# Match state
# ---------------------------------------------------------------------------

enum MatchState {
	SETUP,
	MULLIGAN,
	IN_PROGRESS,
	VICTORY,
	DEFEAT,
	DRAW,
}

var match_state: MatchState = MatchState.SETUP
var current_turn: int = 0
var is_player_turn: bool = true

## Board state tracking all card positions.
var board_state: TCGBoardState = TCGBoardState.new()

## AI controller for the opponent.
var ai_controller: AIController = AIController.new()

## Player controller reference (set externally or created).
var player_controller: TCGPlayerController = null

## Draw piles (remaining cards not yet drawn).
var player_draw_pile: Array[TCGCardInstance] = []
var opponent_draw_pile: Array[TCGCardInstance] = []

## Season filter for this match.
var season_filter: Array = []

## Cards drawn per turn.
const CARDS_PER_DRAW: int = 1
## Opening hand size.
const OPENING_HAND_SIZE: int = 5
## Maximum board size per side.
const MAX_BOARD_SIZE: int = 5
## Maximum turns before draw.
const MAX_TURNS: int = 30

# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

## Initializes a match with the given configuration.
func setup_match(
	player_deck: DeckDefinition,
	opponent_deck: DeckDefinition,
	opponent_ai: AIPersonality,
	p_season_filter: Array
) -> void:
	match_state = MatchState.SETUP
	season_filter = p_season_filter
	current_turn = 0
	is_player_turn = true

	# Reset board state.
	board_state = TCGBoardState.new()

	# Create card instances from deck definitions.
	player_draw_pile = _create_card_instances(player_deck, true)
	opponent_draw_pile = _create_card_instances(opponent_deck, false)

	# Shuffle draw piles.
	player_draw_pile.shuffle()
	opponent_draw_pile.shuffle()

	# Set up AI.
	ai_controller.setup(opponent_ai, board_state)

## Creates TCGCardInstance arrays from a DeckDefinition.
func _create_card_instances(deck: DeckDefinition, is_player: bool) -> Array[TCGCardInstance]:
	var instances: Array[TCGCardInstance] = []
	for card_id: StringName in deck.card_ids:
		var card_def: CardDefinition = CardDatabase.get_card(card_id)
		if card_def == null:
			push_warning("TCGMatchManager: card id '%s' not found in CardDatabase" % card_id)
			continue
		instances.append(TCGCardInstance.from_definition(card_def, is_player))
	return instances

# ---------------------------------------------------------------------------
# Match flow
# ---------------------------------------------------------------------------

## Starts the match: deals opening hands, runs mulligan, then begins turns.
func start_match() -> void:
	if match_state != MatchState.SETUP:
		push_warning("TCGMatchManager: start_match called in state %d" % match_state)
		return

	# Deal opening hands.
	_deal_opening_hands()

	# Mulligan phase.
	match_state = MatchState.MULLIGAN
	_run_mulligan()

	# Begin the match.
	match_state = MatchState.IN_PROGRESS
	match_started.emit()
	_start_next_turn()

## Deals opening hands to both sides.
func _deal_opening_hands() -> void:
	for i: int in range(OPENING_HAND_SIZE):
		_draw_card(true)
		_draw_card(false)

## Runs the mulligan phase. AI auto-mulligans; player auto-keeps in automated mode.
func _run_mulligan() -> void:
	# AI mulligan.
	var ai_hand: Array[TCGCardInstance] = board_state.opponent_hand.duplicate()
	var ai_kept: Array[int] = ai_controller.decide_mulligan(ai_hand)
	_apply_mulligan(false, ai_hand, ai_kept)

	# Player mulligan — if controller is connected, wait for signal.
	# For automated/test mode, keep all cards.
	if player_controller != null:
		# In interactive mode, the player controller would emit mulligan_complete.
		# For now, auto-keep all.
		pass

## Applies mulligan: returns non-kept cards to draw pile and redraws.
func _apply_mulligan(is_player: bool, hand: Array[TCGCardInstance], kept_indices: Array[int]) -> void:
	var to_return: Array[TCGCardInstance] = []
	for i: int in range(hand.size()):
		if i not in kept_indices:
			to_return.append(hand[i])

	var target_hand: Array[TCGCardInstance] = board_state.get_hand(is_player)
	var draw_pile: Array[TCGCardInstance] = player_draw_pile if is_player else opponent_draw_pile

	# Return non-kept cards to draw pile.
	for card: TCGCardInstance in to_return:
		var idx: int = target_hand.find(card)
		if idx >= 0:
			target_hand.remove_at(idx)
		draw_pile.append(card)

	# Shuffle and redraw.
	draw_pile.shuffle()
	var redraw_count: int = to_return.size()
	for i: int in range(redraw_count):
		_draw_card(is_player)

# ---------------------------------------------------------------------------
# Turn structure
# ---------------------------------------------------------------------------

## Starts the next turn.
func _start_next_turn() -> void:
	if match_state != MatchState.IN_PROGRESS:
		return

	current_turn += 1
	if current_turn > MAX_TURNS:
		_end_match("draw")
		return

	# Alternate turns (player goes first).
	is_player_turn = (current_turn % 2 == 1)
	turn_started.emit(current_turn, is_player_turn)

	# Draw phase.
	if current_turn > 1:  # Skip draw on first turn (already have opening hand).
		_draw_card(is_player_turn)

	# Tick buffs for the active side's board.
	_tick_side_buffs(is_player_turn)

	if is_player_turn:
		_run_player_turn()
	else:
		_run_ai_turn()

## Runs the player's turn. In automated/test mode, plays highest-attack card then ends.
func _run_player_turn() -> void:
	if player_controller != null:
		# Interactive mode: set available actions and wait for signals.
		player_controller.set_available_actions(_get_available_player_actions())
		return

	# Automated mode for testing: play a card if possible, attack if possible, end turn.
	_auto_play_turn(true)

## Runs the AI's turn.
func _run_ai_turn() -> void:
	# AI takes multiple actions until it decides to end turn.
	var actions_taken: int = 0
	var max_actions: int = 10  # Safety limit.
	while actions_taken < max_actions:
		var decision: Dictionary = ai_controller.decide_play()
		var action: String = decision.get("action", "end_turn")

		match action:
			"play_card":
				var card: TCGCardInstance = decision.get("card")
				if card != null and board_state.get_board_count(false) < MAX_BOARD_SIZE:
					_play_card_to_board(card, false)
					actions_taken += 1
				else:
					break
			"attack":
				var attacker: TCGCardInstance = decision.get("card")
				var target: TCGCardInstance = decision.get("target")
				if attacker != null and target != null:
					_resolve_combat(attacker, target)
					actions_taken += 1
				else:
					break
			_:
				break

	_end_current_turn()

## Ends the current turn, checks for win/loss, and starts the next.
func _end_current_turn() -> void:
	# Clean up dead cards.
	_cleanup_dead_cards()

	turn_ended.emit()

	# Check win/loss conditions.
	if _check_match_end():
		return

	_start_next_turn()

# ---------------------------------------------------------------------------
# Card operations
# ---------------------------------------------------------------------------

## Draws a card from the draw pile into the hand.
func _draw_card(is_player: bool) -> void:
	var draw_pile: Array[TCGCardInstance] = player_draw_pile if is_player else opponent_draw_pile
	if draw_pile.is_empty():
		return
	var card: TCGCardInstance = draw_pile.pop_back()
	board_state.get_hand(is_player).append(card)
	card_drawn.emit(card, is_player)

## Places a card from hand onto the board.
func _play_card_to_board(card: TCGCardInstance, is_player: bool) -> void:
	board_state.play_card(card, is_player)
	card_played_on_board.emit(card, is_player)
	# Record opponent play for AI estimation.
	if is_player:
		ai_controller.record_opponent_play(card)

## Resolves combat between an attacker and defender.
func _resolve_combat(attacker: TCGCardInstance, defender: TCGCardInstance) -> void:
	# Attacker deals damage to defender.
	var damage_to_defender: int = defender.take_damage(attacker.current_attack)
	# Defender retaliates.
	var damage_to_attacker: int = attacker.take_damage(defender.current_attack)

	combat_resolved.emit(attacker, defender, damage_to_defender)

## Removes dead cards from boards and moves them to graveyards.
func _cleanup_dead_cards() -> void:
	var dead: Array[TCGCardInstance] = []
	for card: TCGCardInstance in board_state.player_board:
		if not card.is_alive():
			dead.append(card)
	for card: TCGCardInstance in board_state.opponent_board:
		if not card.is_alive():
			dead.append(card)
	for card: TCGCardInstance in dead:
		board_state.move_to_graveyard(card)
		card_destroyed.emit(card)

## Ticks down buff durations for all cards on a side.
func _tick_side_buffs(is_player: bool) -> void:
	for card: TCGCardInstance in board_state.get_board(is_player):
		card.tick_buffs()

# ---------------------------------------------------------------------------
# Win/loss checks
# ---------------------------------------------------------------------------

## Checks if the match should end. Returns true if match is over.
func _check_match_end() -> bool:
	var player_has_cards: bool = (
		board_state.player_board.size() > 0 or
		board_state.player_hand.size() > 0 or
		player_draw_pile.size() > 0
	)
	var opponent_has_cards: bool = (
		board_state.opponent_board.size() > 0 or
		board_state.opponent_hand.size() > 0 or
		opponent_draw_pile.size() > 0
	)

	if not player_has_cards and not opponent_has_cards:
		_end_match("draw")
		return true
	elif not opponent_has_cards:
		_end_match("victory")
		return true
	elif not player_has_cards:
		_end_match("defeat")
		return true

	return false

## Ends the match with the given result.
func _end_match(result: String) -> void:
	match result:
		"victory":
			match_state = MatchState.VICTORY
		"defeat":
			match_state = MatchState.DEFEAT
		_:
			match_state = MatchState.DRAW
	match_ended.emit(result)

# ---------------------------------------------------------------------------
# Automated play (for testing)
# ---------------------------------------------------------------------------

## Auto-plays a turn: plays cards, attacks, then ends.
func _auto_play_turn(is_player: bool) -> void:
	# Play cards from hand while board isn't full.
	var hand: Array[TCGCardInstance] = board_state.get_hand(is_player).duplicate()
	for card: TCGCardInstance in hand:
		if board_state.get_board_count(is_player) >= MAX_BOARD_SIZE:
			break
		_play_card_to_board(card, is_player)

	# Attack with each creature on board.
	var attackers: Array[TCGCardInstance] = board_state.get_board(is_player).duplicate()
	var defenders: Array[TCGCardInstance] = board_state.get_board(not is_player)
	for attacker: TCGCardInstance in attackers:
		if defenders.is_empty():
			break
		# Attack the first available defender.
		_resolve_combat(attacker, defenders[0])
		# Clean up dead after each attack to update targets.
		_cleanup_dead_cards()
		defenders = board_state.get_board(not is_player)

	_end_current_turn()

# ---------------------------------------------------------------------------
# Player action helpers
# ---------------------------------------------------------------------------

## Returns available actions for the player controller.
func _get_available_player_actions() -> Array[Dictionary]:
	var actions: Array[Dictionary] = []
	# Can play cards from hand.
	if board_state.get_board_count(true) < MAX_BOARD_SIZE:
		for i: int in range(board_state.player_hand.size()):
			actions.append({"action": "play_card", "card_index": i, "card": board_state.player_hand[i]})
	# Can attack with board creatures.
	for attacker: TCGCardInstance in board_state.player_board:
		for target: TCGCardInstance in board_state.opponent_board:
			actions.append({"action": "attack", "card": attacker, "target": target})
	# Can end turn.
	actions.append({"action": "end_turn"})
	return actions

## Called when the player plays a card (from player controller signal).
func on_player_play_card(card: TCGCardInstance) -> void:
	if not is_player_turn or match_state != MatchState.IN_PROGRESS:
		return
	if board_state.get_board_count(true) >= MAX_BOARD_SIZE:
		return
	_play_card_to_board(card, true)
	# Update available actions.
	if player_controller != null:
		player_controller.set_available_actions(_get_available_player_actions())

## Called when the player selects an attack target.
func on_player_attack(attacker: TCGCardInstance, target: TCGCardInstance) -> void:
	if not is_player_turn or match_state != MatchState.IN_PROGRESS:
		return
	_resolve_combat(attacker, target)
	_cleanup_dead_cards()
	if _check_match_end():
		return
	if player_controller != null:
		player_controller.set_available_actions(_get_available_player_actions())

## Called when the player ends their turn.
func on_player_end_turn() -> void:
	if not is_player_turn or match_state != MatchState.IN_PROGRESS:
		return
	if player_controller != null:
		player_controller.set_inactive()
	_end_current_turn()
