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
## Returns {fire: Dictionary, sanguine: Dictionary, storm: Dictionary, frost: Dictionary}.
## Fire/Sanguine/Storm tick here; FROST is a passive speed debuff (see get_effective_speed) and
## only reports a "frost" entry on the turn it locks the creature to 0 speed (for the FROZEN
## overlay/log). HEX/SHRED are likewise passive and never appear here.
static func resolve_element_ticks(creature: TCGCardInstance) -> Dictionary:
	var results: Dictionary = {}

	# FIRE: burn damage = 1 per tick regardless of stack count (stacks = remaining turns)
	# HIGH_HEAT: fire tick damage is halved (floored).
	#
	# INTENTIONAL floor, and the one deliberate exception to the round-up rule the rest of the
	# damage math now follows (DamagePipeline._reduce). BURN_TICK_DAMAGE is 1, so int(1 * 0.5) = 0:
	# HIGH_HEAT does not halve burn, it deletes it. That is the keyword's identity — a creature that
	# lives in the fire does not catch fire — and it is why Scrumptious Sizzle is the only S25 Exotic
	# deck that beats Elemental Storm (docs/S25_EXOTIC_BALANCE_AUDIT.md §2, systemic finding 3). Do not "fix" this to
	# ceil(): it would silently delete the strongest defensive interaction in the tier.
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

	# FROST: passive SPEED debuff (-1 per stack, applied in get_effective_speed, like HEX/SHRED).
	# No damage tick. When frost has driven effective speed to 0 the creature is fully locked, so
	# flag it frozen for the board's FROZEN overlay and the combat log. The 0-speed floor already
	# prevents it acting; is_frozen is just the player-facing signal, cleared each turn in the
	# match manager's END phase (re-applied next upkeep if frost still holds speed at 0).
	var frost_stacks: int = creature.element_stacks.get(Constants.ElementType.FROST, 0)
	if frost_stacks > 0 and creature.get_effective_speed() == 0:
		# Attributed to the element itself rather than to whoever landed the last frost pip — the
		# lock comes from the accumulated stacks, which may have several different sources.
		creature.apply_freeze("Frost", EffectSource.ELEMENT)
		results["frost"] = {
			"stacks": frost_stacks,
			"frozen": true,
		}

	# STORM: damage-over-time hybrid of FIRE and POISON — 1 damage per upkeep while stacked, with a
	# 50/50 split each tick between TRUE damage (bypasses shields, like poison) and NORMAL damage
	# (absorbed by shields first, like fire). Replaces the old shock/stun mechanic.
	var storm_stacks: int = creature.element_stacks.get(Constants.ElementType.STORM, 0)
	if storm_stacks > 0:
		var is_true: bool = randi() % 100 < Constants.STORM_TRUE_DAMAGE_CHANCE_PCT
		var storm_result: Dictionary
		if is_true:
			storm_result = creature.take_true_damage(Constants.STORM_TICK_DAMAGE)
		else:
			storm_result = creature.take_damage(Constants.STORM_TICK_DAMAGE)
		results["storm"] = {
			"stacks": storm_stacks,
			"hp_lost": storm_result.get("hp_lost", 0),
			"shield_absorbed": storm_result.get("shield_absorbed", 0),
			"killed": storm_result.get("killed", false),
			"true_damage": is_true,
		}

	# HEX, SHRED, and FROST's speed reduction are passive — applied in the get_effective_* getters
	# (get_effective_attack / get_effective_shield / get_effective_speed), not ticked here.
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
