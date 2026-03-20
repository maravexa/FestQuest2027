## EffectHeal — heal effect handler for the Icons TCG engine.
## Uses HealResolver from shared utils — never duplicates the matrix logic.
class_name EffectHeal
extends RefCounted

## Resolves a heal effect on a single target.
## Returns {success: bool, actual_amount: int, description: String}.
static func resolve(
	base_power: int,
	source: TCGCardInstance,
	target: TCGCardInstance,
	_board_state: TCGBoardState
) -> Dictionary:
	var amount: int = HealResolver.resolve_heal(base_power, target.definition.living_type, false)
	if amount == 0:
		return {
			"success": false,
			"actual_amount": 0,
			"description": "%s is immune to heal" % target.definition.card_name,
		}
	if amount > 0:
		# Healing — clamp to max_hp.
		var healed: int = mini(amount, target.max_hp - target.current_hp)
		target.current_hp += healed
		return {
			"success": true,
			"actual_amount": healed,
			"description": "%s heals %s for %d" % [source.definition.card_name, target.definition.card_name, healed],
		}
	else:
		# Negative = damage to Undead.
		var damage: int = absi(amount)
		var dealt: int = target.take_damage(damage)
		return {
			"success": true,
			"actual_amount": dealt,
			"description": "Heal damages %s (Undead) for %d" % [target.definition.card_name, dealt],
		}

## Resolves AoE heal on all cards on a board side.
## Returns an Array of result dictionaries.
static func resolve_aoe(
	base_power: int,
	source: TCGCardInstance,
	board_state: TCGBoardState,
	target_is_player: bool
) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	var targets: Array[TCGCardInstance] = board_state.get_board(target_is_player)
	for target: TCGCardInstance in targets:
		results.append(resolve(base_power, source, target, board_state))
	return results
