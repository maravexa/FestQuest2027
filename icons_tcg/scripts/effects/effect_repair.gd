## EffectRepair — repair effect handler for the Icons TCG engine.
## Uses HealResolver with is_repair = true. Only affects Mech units.
class_name EffectRepair
extends RefCounted

## Resolves a repair effect on a single target.
## Returns {success: bool, actual_amount: int, description: String}.
static func resolve(
	base_power: int,
	source: TCGCardInstance,
	target: TCGCardInstance,
	_board_state: TCGBoardState
) -> Dictionary:
	var amount: int = HealResolver.resolve_heal(base_power, target.definition.living_type, true)
	if amount == 0:
		return {
			"success": false,
			"actual_amount": 0,
			"description": "Repair has no effect on %s (%s)" % [
				target.definition.card_name,
				Constants.LivingType.keys()[target.definition.living_type],
			],
		}
	# Repair is always positive (only affects Mech).
	var repaired: int = mini(amount, target.max_hp - target.current_hp)
	target.current_hp += repaired
	return {
		"success": true,
		"actual_amount": repaired,
		"description": "%s repairs %s for %d" % [source.definition.card_name, target.definition.card_name, repaired],
	}

## Resolves AoE repair on all creatures on a board side.
static func resolve_aoe(
	base_power: int,
	source: TCGCardInstance,
	board_state: TCGBoardState,
	target_is_player: bool
) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	var targets: Array[TCGCardInstance] = board_state.get_all_creatures(target_is_player)
	for target: TCGCardInstance in targets:
		results.append(resolve(base_power, source, target, board_state))
	return results
