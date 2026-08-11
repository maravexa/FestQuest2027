## EffectResolver — main dispatch for card effects during a match.
## Reads element from the ability being used (attack_ability.element or
## defense_ability.element), not a top-level card field.
## Effect dictionaries have keys: type, base_power, target_type, ability_slot.
## target_type: "single", "all_enemies", "all_allies", "self"
## ability_slot: "attack", "defense", "passive" (determines which ability's element to use)
class_name EffectResolver
extends RefCounted

## Resolves an effect dictionary from source onto target(s).
## For AoE effects, target can be null (resolved against the board).
## Returns {success: bool, actual_amount: int, description: String} or Array thereof.
static func resolve_effect(
	effect: Dictionary,
	source: TCGCardInstance,
	target: TCGCardInstance,
	board_state: TCGBoardState
) -> Dictionary:
	var effect_type: String = effect.get("type", "")
	var base_power: int = effect.get("base_power", 0)
	var target_type: String = effect.get("target_type", "single")

	# Resolve element from ability slot
	var ability_slot: String = effect.get("ability_slot", "attack")
	var element: Constants.ElementType = _get_element_from_ability(source, ability_slot)

	# AoE dispatch.
	if target_type == "all_enemies" or target_type == "all_allies":
		var is_player_target: bool
		if target_type == "all_allies":
			is_player_target = source.controller_is_player
		else:
			is_player_target = not source.controller_is_player
		var results: Array[Dictionary] = _resolve_aoe(effect_type, base_power, element, source, board_state, is_player_target)
		var total: int = 0
		var descs: Array[String] = []
		for r: Dictionary in results:
			total += r.get("actual_amount", 0)
			descs.append(r.get("description", ""))
		return {
			"success": results.size() > 0,
			"actual_amount": total,
			"description": "; ".join(descs),
		}

	# Self-target dispatch.
	if target_type == "self":
		target = source

	if target == null:
		return {"success": false, "actual_amount": 0, "description": "No target"}

	# Single-target dispatch by type.
	match effect_type:
		"damage":
			return EffectDamage.resolve(base_power, source, target, board_state)
		"heal":
			return EffectHeal.resolve(base_power, source, target, board_state)
		"repair":
			return EffectRepair.resolve(base_power, source, target, board_state)
		"steal":
			return EffectSteal.resolve(base_power, source, target, board_state)
		"buff":
			var stat: String = effect.get("stat", "attack")
			target.apply_buff(stat, base_power, effect.get("duration", 2), _source_name(source), EffectSource.relation(source, target))
			return {
				"success": true,
				"actual_amount": base_power,
				"description": "%s gains +%d %s for %d turns" % [target.definition.card_name, base_power, stat, effect.get("duration", 2)],
			}
		"debuff":
			var stat: String = effect.get("stat", "attack")
			target.apply_buff(stat, -base_power, effect.get("duration", 2), _source_name(source), EffectSource.relation(source, target))
			return {
				"success": true,
				"actual_amount": base_power,
				"description": "%s loses %d %s for %d turns" % [target.definition.card_name, base_power, stat, effect.get("duration", 2)],
			}
		_:
			push_warning("EffectResolver: unknown effect type '%s'" % effect_type)
			return {"success": false, "actual_amount": 0, "description": "Unknown effect: %s" % effect_type}

## Display name of the card applying an effect, for the preview's Active Effects column.
## Returns "" when the source or its definition is missing, which renders as a generic label.
static func _source_name(source: TCGCardInstance) -> String:
	return EffectSource.card_name(source)

## Reads element from the source card's ability based on slot name.
static func _get_element_from_ability(source: TCGCardInstance, ability_slot: String) -> Constants.ElementType:
	var ability: CardAbility = null
	match ability_slot:
		"attack":
			ability = source.definition.attack_ability
		"defense":
			ability = source.definition.defense_ability
		"passive", "class":  # "class" is the pre-rename slot name, still accepted
			ability = source.definition.passive_ability
	if ability != null:
		return ability.element
	return Constants.ElementType.PHYSICAL

## Internal AoE dispatcher.
static func _resolve_aoe(
	effect_type: String,
	base_power: int,
	_element: Constants.ElementType,
	source: TCGCardInstance,
	board_state: TCGBoardState,
	target_is_player: bool
) -> Array[Dictionary]:
	match effect_type:
		"damage":
			return EffectDamage.resolve_aoe(base_power, source, board_state, target_is_player)
		"heal":
			return EffectHeal.resolve_aoe(base_power, source, board_state, target_is_player)
		"repair":
			return EffectRepair.resolve_aoe(base_power, source, board_state, target_is_player)
		_:
			push_warning("EffectResolver: AoE not supported for effect type '%s'" % effect_type)
			return []
