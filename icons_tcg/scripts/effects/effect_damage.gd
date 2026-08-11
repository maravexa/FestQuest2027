## EffectDamage — damage effect handler for the Icons TCG engine.
## Applies element-based damage with shield absorption (via take_damage).
##
## There is deliberately NO element-vs-element effectiveness matrix here. Elements in Icons TCG
## differ only by their stack/tick behaviour (Constants.STACKING_ELEMENTS) and by which resist
## keywords answer them (DamagePipeline.defense_modifiers). A 10x10 rock-paper-scissors table used
## to live in this file, wired to nothing but a test scene; it was removed in the S25 Exotic balance
## pass so nobody tunes against a lever that does not exist. If element counters are ever wanted,
## they belong in DamagePipeline alongside the rest of the damage math, not in a second pipeline.
class_name EffectDamage
extends RefCounted

## Resolves damage from source to target using the take_damage pipeline.
## Returns {success: bool, actual_amount: int, shield_absorbed: int,
##          killed: bool, overkill: int, description: String}.
static func resolve(
	base_power: int,
	source: TCGCardInstance,
	target: TCGCardInstance,
	_board_state: TCGBoardState
) -> Dictionary:
	var result: Dictionary = target.take_damage(maxi(0, base_power))
	var desc: String = "%s deals %d damage to %s" % [source.definition.card_name, result["hp_lost"], target.definition.card_name]
	if result["shield_absorbed"] > 0:
		desc += " (%d absorbed by shield)" % result["shield_absorbed"]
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
