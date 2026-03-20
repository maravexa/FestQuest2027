## EffectDamage — damage effect handler for the Icons TCG engine.
## Applies element-based damage with shield absorption (via take_damage).
class_name EffectDamage
extends RefCounted

## Element effectiveness matrix.
## Key = attacker element, Value = Dictionary of {defender element: multiplier}.
## Only non-neutral matchups are listed; default is 1.0.
const ELEMENT_ADVANTAGES: Dictionary = {
	Constants.ElementType.FIRE:     {Constants.ElementType.FROST: 1.5, Constants.ElementType.POISON: 0.5},
	Constants.ElementType.STORM:    {Constants.ElementType.FROST: 1.5, Constants.ElementType.PHYSICAL: 0.5},
	Constants.ElementType.FROST:    {Constants.ElementType.POISON: 1.5, Constants.ElementType.FIRE: 0.5},
	Constants.ElementType.POISON:   {Constants.ElementType.HEAL: 1.5, Constants.ElementType.SANGUINE: 0.5},
	Constants.ElementType.MAGIC:    {Constants.ElementType.HEX: 1.5, Constants.ElementType.PHYSICAL: 0.5},
	Constants.ElementType.PHYSICAL: {Constants.ElementType.MAGIC: 0.5, Constants.ElementType.SKEWER: 1.5},
	Constants.ElementType.HEAL:     {Constants.ElementType.SANGUINE: 1.5, Constants.ElementType.POISON: 0.5},
	Constants.ElementType.SANGUINE: {Constants.ElementType.HEX: 1.5, Constants.ElementType.HEAL: 0.5},
	Constants.ElementType.HEX:      {Constants.ElementType.MAGIC: 1.5, Constants.ElementType.SANGUINE: 0.5},
	Constants.ElementType.SKEWER:   {Constants.ElementType.STORM: 1.5, Constants.ElementType.PHYSICAL: 0.5},
}

## Returns the element effectiveness multiplier for attacker vs defender.
static func get_element_multiplier(attacker_element: Constants.ElementType, defender_element: Constants.ElementType) -> float:
	if ELEMENT_ADVANTAGES.has(attacker_element):
		var matchups: Dictionary = ELEMENT_ADVANTAGES[attacker_element]
		if matchups.has(defender_element):
			return matchups[defender_element]
	return 1.0

## Resolves damage from source to target using the new take_damage pipeline.
## Returns {success: bool, actual_amount: int, shield_absorbed: int,
##          killed: bool, overkill: int, description: String}.
static func resolve(
	base_power: int,
	source: TCGCardInstance,
	target: TCGCardInstance,
	_board_state: TCGBoardState
) -> Dictionary:
	var multiplier: float = get_element_multiplier(source.definition.get_attack_element(), target.definition.get_defense_element())
	var raw_damage: int = int(float(base_power) * multiplier)
	var result: Dictionary = target.take_damage(raw_damage)
	var desc: String = "%s deals %d damage to %s" % [source.definition.card_name, result["hp_lost"], target.definition.card_name]
	if result["shield_absorbed"] > 0:
		desc += " (%d absorbed by shield)" % result["shield_absorbed"]
	if multiplier > 1.0:
		desc += " (super effective!)"
	elif multiplier < 1.0:
		desc += " (not very effective)"
	return {
		"success": true,
		"actual_amount": result["hp_lost"],
		"shield_absorbed": result["shield_absorbed"],
		"killed": result["killed"],
		"overkill": result["overkill"],
		"description": desc,
	}

## Resolves AoE damage to all creatures on a board side.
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
