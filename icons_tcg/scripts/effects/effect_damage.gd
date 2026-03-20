## EffectDamage — damage effect handler for the Icons TCG engine.
## Applies element-based damage with defense reduction.
class_name EffectDamage
extends RefCounted

## Element effectiveness matrix.
## Key = attacker element, Value = Dictionary of {defender element: multiplier}.
## Only non-neutral matchups are listed; default is 1.0.
const ELEMENT_ADVANTAGES: Dictionary = {
	Constants.ElementType.FIRE:      {Constants.ElementType.NATURE: 1.5, Constants.ElementType.ICE: 1.5, Constants.ElementType.WATER: 0.5},
	Constants.ElementType.WATER:     {Constants.ElementType.FIRE: 1.5, Constants.ElementType.EARTH: 0.5, Constants.ElementType.LIGHTNING: 0.5},
	Constants.ElementType.EARTH:     {Constants.ElementType.WATER: 1.5, Constants.ElementType.LIGHTNING: 1.5, Constants.ElementType.AIR: 0.5},
	Constants.ElementType.AIR:       {Constants.ElementType.EARTH: 1.5, Constants.ElementType.ICE: 0.5, Constants.ElementType.LIGHTNING: 0.5},
	Constants.ElementType.LIGHT:     {Constants.ElementType.DARK: 1.5, Constants.ElementType.VOID: 0.5},
	Constants.ElementType.DARK:      {Constants.ElementType.LIGHT: 1.5, Constants.ElementType.NATURE: 0.5},
	Constants.ElementType.NATURE:    {Constants.ElementType.WATER: 1.5, Constants.ElementType.EARTH: 1.5, Constants.ElementType.FIRE: 0.5},
	Constants.ElementType.LIGHTNING: {Constants.ElementType.WATER: 1.5, Constants.ElementType.AIR: 1.5, Constants.ElementType.EARTH: 0.5},
	Constants.ElementType.ICE:       {Constants.ElementType.AIR: 1.5, Constants.ElementType.NATURE: 1.5, Constants.ElementType.FIRE: 0.5},
	Constants.ElementType.VOID:      {Constants.ElementType.LIGHT: 1.5, Constants.ElementType.DARK: 1.5},
}

## Returns the element effectiveness multiplier for attacker vs defender.
static func get_element_multiplier(attacker_element: Constants.ElementType, defender_element: Constants.ElementType) -> float:
	if ELEMENT_ADVANTAGES.has(attacker_element):
		var matchups: Dictionary = ELEMENT_ADVANTAGES[attacker_element]
		if matchups.has(defender_element):
			return matchups[defender_element]
	return 1.0

## Resolves damage from source to target.
## Returns {success: bool, actual_amount: int, description: String}.
static func resolve(
	base_power: int,
	source: TCGCardInstance,
	target: TCGCardInstance,
	_board_state: TCGBoardState
) -> Dictionary:
	var multiplier: float = get_element_multiplier(source.definition.element, target.definition.element)
	var raw_damage: int = int(float(base_power) * multiplier)
	var dealt: int = target.take_damage(raw_damage)
	var desc: String = "%s deals %d damage to %s" % [source.definition.card_name, dealt, target.definition.card_name]
	if multiplier > 1.0:
		desc += " (super effective!)"
	elif multiplier < 1.0:
		desc += " (not very effective)"
	return {
		"success": true,
		"actual_amount": dealt,
		"description": desc,
	}

## Resolves AoE damage to all cards on a board side.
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
