## TCGBoardState — tracks the current state of a match in progress.
## Match-scoped: created fresh each game, never persisted.
## Does NOT resolve effects — just tracks card positions.
class_name TCGBoardState
extends RefCounted

## Cards in the player's hand.
var player_hand: Array[TCGCardInstance] = []
## Creatures the player has in play.
var player_board: Array[TCGCardInstance] = []
## Cards removed from play on the player's side.
var player_graveyard: Array[TCGCardInstance] = []

## Cards in the opponent's hand.
var opponent_hand: Array[TCGCardInstance] = []
## Creatures the opponent has in play.
var opponent_board: Array[TCGCardInstance] = []
## Cards removed from play on the opponent's side.
var opponent_graveyard: Array[TCGCardInstance] = []

# ---------------------------------------------------------------------------
# Card movement
# ---------------------------------------------------------------------------

## Plays a card from hand onto the board for the given side.
func play_card(card: TCGCardInstance, is_player: bool) -> void:
	if is_player:
		var idx: int = player_hand.find(card)
		if idx >= 0:
			player_hand.remove_at(idx)
		player_board.append(card)
	else:
		var idx: int = opponent_hand.find(card)
		if idx >= 0:
			opponent_hand.remove_at(idx)
		opponent_board.append(card)

## Removes a card from whichever board it is on.
func remove_from_board(card: TCGCardInstance) -> void:
	var idx: int = player_board.find(card)
	if idx >= 0:
		player_board.remove_at(idx)
		return
	idx = opponent_board.find(card)
	if idx >= 0:
		opponent_board.remove_at(idx)

## Moves a card to its original owner's graveyard.
func move_to_graveyard(card: TCGCardInstance) -> void:
	remove_from_board(card)
	if card.owner_is_player:
		player_graveyard.append(card)
	else:
		opponent_graveyard.append(card)

## Transfers a card between boards (used by steal effects).
func transfer_control(card: TCGCardInstance) -> void:
	if card.controller_is_player:
		var idx: int = player_board.find(card)
		if idx >= 0:
			player_board.remove_at(idx)
		opponent_board.append(card)
		card.controller_is_player = false
	else:
		var idx: int = opponent_board.find(card)
		if idx >= 0:
			opponent_board.remove_at(idx)
		player_board.append(card)
		card.controller_is_player = true

# ---------------------------------------------------------------------------
# Queries
# ---------------------------------------------------------------------------

## Returns a Vector3i counting [Living, Undead, Mech] on the given side's board.
func get_board_type_vector(is_player: bool) -> Vector3i:
	var board: Array[TCGCardInstance] = player_board if is_player else opponent_board
	var vec: Vector3i = Vector3i.ZERO
	for card: TCGCardInstance in board:
		match card.definition.living_type:
			Constants.LivingType.LIVING:
				vec.x += 1
			Constants.LivingType.UNDEAD:
				vec.y += 1
			Constants.LivingType.MECH:
				vec.z += 1
	return vec

## Returns the board for the given side.
func get_board(is_player: bool) -> Array[TCGCardInstance]:
	return player_board if is_player else opponent_board

## Returns the hand for the given side.
func get_hand(is_player: bool) -> Array[TCGCardInstance]:
	return player_hand if is_player else opponent_hand

## Returns the graveyard for the given side.
func get_graveyard(is_player: bool) -> Array[TCGCardInstance]:
	return player_graveyard if is_player else opponent_graveyard

## Returns total HP across all cards on a side's board.
func get_total_board_hp(is_player: bool) -> int:
	var total: int = 0
	for card: TCGCardInstance in get_board(is_player):
		total += card.current_hp
	return total

## Returns total attack across all cards on a side's board.
func get_total_board_attack(is_player: bool) -> int:
	var total: int = 0
	for card: TCGCardInstance in get_board(is_player):
		total += card.current_attack
	return total

## Returns the count of alive cards on a side's board.
func get_board_count(is_player: bool) -> int:
	return get_board(is_player).size()
