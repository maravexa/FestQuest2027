## EffectElements — element stack application, tick resolution, and decay.
## Consolidates all element-related logic for the combat and end phases.
class_name EffectElements
extends RefCounted

## Applies an element stack on hit. Only for STACKING_ELEMENTS.
## Returns {applied: bool, element: Constants.ElementType, new_count: int}
static func apply_element_on_hit(
	_attacker: TCGCardInstance,
	target: TCGCardInstance,
	element: Constants.ElementType,
	proc_chance: int
) -> Dictionary:
	if element not in Constants.STACKING_ELEMENTS:
		return {"applied": false, "element": element, "new_count": 0}

	if proc_chance <= 0:
		return {"applied": false, "element": element, "new_count": 0}

	if randi() % 100 >= proc_chance:
		return {"applied": false, "element": element, "new_count": 0}

	target.apply_element_stack(element, 1)
	var new_count: int = target.element_stacks.get(element, 0)
	return {"applied": true, "element": element, "new_count": new_count}

## Resolves all element tick effects on a creature during END phase.
## Returns {fire: Dictionary, sanguine: Dictionary, frost: Dictionary, storm: Dictionary}
## Each sub-dict contains the result of that element's tick.
static func resolve_element_ticks(creature: TCGCardInstance) -> Dictionary:
	var results: Dictionary = {}

	# FIRE: burn damage = stack count (normal damage, shields absorb)
	var fire_stacks: int = creature.element_stacks.get(Constants.ElementType.FIRE, 0)
	if fire_stacks > 0:
		var result: Dictionary = creature.take_damage(fire_stacks)
		results["fire"] = {
			"stacks": fire_stacks,
			"hp_lost": result["hp_lost"],
			"shield_absorbed": result["shield_absorbed"],
			"killed": result["killed"],
		}

	# SANGUINE: drain max_hp by stack count, clamp current_hp
	var sang_stacks: int = creature.element_stacks.get(Constants.ElementType.SANGUINE, 0)
	if sang_stacks > 0:
		var old_max: int = creature.max_hp
		creature.max_hp = maxi(1, creature.max_hp - sang_stacks)
		creature.current_hp = mini(creature.current_hp, creature.max_hp)
		results["sanguine"] = {
			"stacks": sang_stacks,
			"max_hp_drained": old_max - creature.max_hp,
		}

	# FROST: if stacks >= 3 → freeze creature (skip combat next turn)
	var frost_stacks: int = creature.element_stacks.get(Constants.ElementType.FROST, 0)
	if frost_stacks >= 3:
		creature.is_frozen = true
		results["frost"] = {
			"stacks": frost_stacks,
			"frozen": true,
		}

	# STORM: shock chance = stacks * 15% → stun if procs
	var storm_stacks: int = creature.element_stacks.get(Constants.ElementType.STORM, 0)
	if storm_stacks > 0:
		var shock_chance: int = storm_stacks * 15
		var stunned: bool = randi() % 100 < shock_chance
		if stunned:
			creature.is_stunned = true
		results["storm"] = {
			"stacks": storm_stacks,
			"shock_chance": shock_chance,
			"stunned": stunned,
		}

	# HEX and SKEWER are passive — handled in get_effective_attack/get_effective_shield
	return results

## Resolves poison tick separately because poison is true damage (bypasses shields).
## Returns {stacks: int, hp_lost: int, killed: bool}
static func resolve_poison_tick(creature: TCGCardInstance) -> Dictionary:
	var poison_stacks: int = creature.element_stacks.get(Constants.ElementType.POISON, 0)
	if poison_stacks <= 0:
		return {"stacks": 0, "hp_lost": 0, "killed": false}

	var result: Dictionary = creature.take_true_damage(poison_stacks)
	return {
		"stacks": poison_stacks,
		"hp_lost": result["hp_lost"],
		"killed": result["killed"],
	}

## Decays all element stacks on a creature by 1, removing at 0.
static func decay_all_stacks(creature: TCGCardInstance) -> void:
	creature.decay_element_stacks()
