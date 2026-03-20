## EffectSteal — CounterSteal mechanic for the Icons TCG engine.
## Takes control of an enemy card, flipping controller but not owner.
## Moves creature from opponent's row to our row (finds empty slot).
## On destruction: goes to ORIGINAL owner's graveyard (check owner_is_player).
class_name EffectSteal
extends RefCounted

## Resolves a steal effect. Takes control of the target card.
## Returns {success: bool, actual_amount: int, description: String}.
static func resolve(
	_base_power: int,
	source: TCGCardInstance,
	target: TCGCardInstance,
	board_state: TCGBoardState
) -> Dictionary:
	# Cannot steal a card already controlled by the same side.
	if target.controller_is_player == source.controller_is_player:
		return {
			"success": false,
			"actual_amount": 0,
			"description": "Cannot steal %s — already controlled" % target.definition.card_name,
		}

	# Mark as stolen
	target.is_stolen = true

	# Transfer control — removes from opponent's row, places on our row
	board_state.transfer_control(target)

	return {
		"success": true,
		"actual_amount": 1,
		"description": "%s steals control of %s!" % [source.definition.card_name, target.definition.card_name],
	}
