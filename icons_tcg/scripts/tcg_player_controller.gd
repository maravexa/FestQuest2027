## TCGPlayerController — translates UI input into game actions.
## Attached to the player's side of the battle scene.
## Does NOT make decisions — just relays player intent.
class_name TCGPlayerController
extends Node

## Emitted when the player selects a card from their hand.
signal card_selected(card_index: int)

## Emitted when the player plays a card from hand.
signal card_played(card_instance: TCGCardInstance)

## Emitted when the player selects an attack/ability target.
signal target_selected(target_instance: TCGCardInstance)

## Emitted when the player chooses to end their turn.
signal turn_ended_by_player

## Emitted when the player finishes mulligan selection.
signal mulligan_complete(kept_indices: Array[int])

## The actions currently available to the player.
var available_actions: Array[Dictionary] = []

## Whether the player can currently take actions.
var is_active: bool = false

# ---------------------------------------------------------------------------
# Action interface (called by match manager)
# ---------------------------------------------------------------------------

## Sets the available actions for the current phase.
func set_available_actions(actions: Array[Dictionary]) -> void:
	available_actions = actions
	is_active = true

## Disables player input (during opponent's turn, etc.).
func set_inactive() -> void:
	is_active = false
	available_actions.clear()

# ---------------------------------------------------------------------------
# Input relay (called by UI or test code)
# ---------------------------------------------------------------------------

## Player selects a card in hand by index.
func select_card(index: int) -> void:
	if not is_active:
		return
	card_selected.emit(index)

## Player plays a card from hand.
func play_card(card: TCGCardInstance) -> void:
	if not is_active:
		return
	card_played.emit(card)

## Player selects a target for attack/ability.
func select_target(target: TCGCardInstance) -> void:
	if not is_active:
		return
	target_selected.emit(target)

## Player ends their turn.
func end_turn() -> void:
	if not is_active:
		return
	turn_ended_by_player.emit()

## Player completes mulligan with indices to keep.
func complete_mulligan(kept: Array[int]) -> void:
	mulligan_complete.emit(kept)
