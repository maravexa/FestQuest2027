## EffectElements — element stack application, tick resolution, and decay.
## Consolidates all element-related logic for the combat and end phases.
class_name EffectElements
extends RefCounted

## Applies element stacks on hit. Only for STACKING_ELEMENTS.
## stacks: how many stacks to apply when the proc lands (default 1; e.g. Arch Mage Mara
## applies 2). ANTIDOTE on the target is enforced inside TCGCardInstance.apply_element_stack.
## Returns {applied: bool, element: Constants.ElementType, new_count: int}
static func apply_element_on_hit(
	_attacker: TCGCardInstance,
	target: TCGCardInstance,
	element: Constants.ElementType,
	proc_chance: int,
	stacks: int = 1
) -> Dictionary:
	if element not in Constants.STACKING_ELEMENTS:
		return {"applied": false, "element": element, "new_count": 0}

	# UNDEAD are immune to poison stacks (poison only affects the living). ROTBORN is NOT
	# blocked here — it accrues the stack and heals from it on each poison tick.
	if element == Constants.ElementType.POISON and target.is_immune_to_poison():
		return {"applied": false, "element": element, "new_count": 0}

	if stacks <= 0 or proc_chance <= 0:
		return {"applied": false, "element": element, "new_count": 0}

	if randi() % 100 >= proc_chance:
		return {"applied": false, "element": element, "new_count": 0}

	var before: int = target.element_stacks.get(element, 0)
	target.apply_element_stack(element, stacks)
	var new_count: int = target.element_stacks.get(element, 0)
	# ANTIDOTE (or other guards) may have blocked the stack — report accurately.
	return {"applied": new_count > before, "element": element, "new_count": new_count}

## Resolves all element tick effects on a creature during END phase.
## Returns {fire: Dictionary, sanguine: Dictionary, frost: Dictionary, storm: Dictionary}
## Each sub-dict contains the result of that element's tick.
static func resolve_element_ticks(creature: TCGCardInstance) -> Dictionary:
	var results: Dictionary = {}

	# FIRE: burn damage = 1 per tick regardless of stack count (stacks = remaining turns)
	# HIGH_HEAT: fire tick damage is halved (floored)
	var fire_stacks: int = creature.element_stacks.get(Constants.ElementType.FIRE, 0)
	if fire_stacks > 0:
		var burn_damage: int = Constants.BURN_TICK_DAMAGE
		if creature.has_keyword(&"HIGH_HEAT"):
			burn_damage = int(burn_damage * Constants.RESIST_MULT_HIGH_HEAT)
		if burn_damage > 0:
			var result: Dictionary = creature.take_damage(burn_damage)
			results["fire"] = {
				"stacks": fire_stacks,
				"hp_lost": result["hp_lost"],
				"shield_absorbed": result["shield_absorbed"],
				"killed": result["killed"],
				"high_heat_reduced": creature.has_keyword(&"HIGH_HEAT"),
			}
		else:
			results["fire"] = {
				"stacks": fire_stacks,
				"hp_lost": 0,
				"shield_absorbed": 0,
				"killed": false,
				"high_heat_reduced": true,
			}

	# SANGUINE: drain max_hp by 1 per tick regardless of stack count (stacks = remaining turns)
	var sang_stacks: int = creature.element_stacks.get(Constants.ElementType.SANGUINE, 0)
	if sang_stacks > 0:
		var old_max: int = creature.max_hp
		creature.max_hp = maxi(1, creature.max_hp - 1)
		creature.current_hp = mini(creature.current_hp, creature.max_hp)
		results["sanguine"] = {
			"stacks": sang_stacks,
			"max_hp_drained": old_max - creature.max_hp,
		}

	# FROST: if stacks >= FROST_FREEZE_THRESHOLD → freeze creature (skip combat next turn)
	var frost_stacks: int = creature.element_stacks.get(Constants.ElementType.FROST, 0)
	if frost_stacks >= Constants.FROST_FREEZE_THRESHOLD:
		creature.is_frozen = true
		results["frost"] = {
			"stacks": frost_stacks,
			"frozen": true,
		}

	# STORM: shock chance = stacks * 15% → stun if procs
	var storm_stacks: int = creature.element_stacks.get(Constants.ElementType.STORM, 0)
	if storm_stacks > 0:
		var shock_chance: int = storm_stacks * Constants.STORM_SHOCK_PCT_PER_STACK
		var stunned: bool = randi() % 100 < shock_chance
		if stunned:
			creature.is_stunned = true
		results["storm"] = {
			"stacks": storm_stacks,
			"shock_chance": shock_chance,
			"stunned": stunned,
		}

	# HEX and SHRED are passive — handled in get_effective_attack/get_effective_shield
	return results

## Resolves poison tick separately because poison is true damage (bypasses shields).
## ROTBORN creatures transmute the tick into +1 HP healing (stacks linger and decay normally
## so the heal continues while poison remains); other UNDEAD are immune and any stray stacks
## are cleared.
## Returns {stacks: int, hp_lost: int, killed: bool, healed: int}
static func resolve_poison_tick(creature: TCGCardInstance) -> Dictionary:
	var poison_stacks: int = creature.element_stacks.get(Constants.ElementType.POISON, 0)
	if poison_stacks <= 0:
		return {"stacks": 0, "hp_lost": 0, "killed": false, "healed": 0}

	# ROTBORN: transmute poison into healing — the tick damage becomes HP instead.
	if creature.transmutes_poison():
		var healed: int = mini(Constants.POISON_TICK_DAMAGE, maxi(0, creature.max_hp - creature.current_hp))
		if healed > 0:
			creature.current_hp += healed
		return {"stacks": poison_stacks, "hp_lost": 0, "killed": false, "healed": healed}

	# UNDEAD: immune to poison ticks — clear any lingering stacks, take no damage.
	if creature.is_immune_to_poison():
		creature.element_stacks.erase(Constants.ElementType.POISON)
		return {"stacks": 0, "hp_lost": 0, "killed": false, "healed": 0}

	var result: Dictionary = creature.take_true_damage(Constants.POISON_TICK_DAMAGE)
	return {
		"stacks": poison_stacks,
		"hp_lost": result["hp_lost"],
		"killed": result["killed"],
		"healed": 0,
	}

## Decays all element stacks on a creature by 1, removing at 0.
static func decay_all_stacks(creature: TCGCardInstance) -> void:
	creature.decay_element_stacks()
