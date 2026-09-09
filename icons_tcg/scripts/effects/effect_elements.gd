## EffectElements — element stack application, tick resolution, and decay.
## Consolidates all element-related logic for the combat and end phases.
class_name EffectElements
extends RefCounted

## Applies element stacks on hit. Only for STACKING_ELEMENTS.
## stacks: how many stacks to apply when the proc lands (default 1; e.g. Arch Mage Mara
## applies 2). ANTIDOTE on the target is enforced inside TCGCardInstance.apply_element_stack.
## Returns {applied: bool, element: Constants.ElementType, new_count: int}
static func apply_element_on_hit(
	attacker: TCGCardInstance,
	target: TCGCardInstance,
	element: Constants.ElementType,
	proc_chance: int,
	stacks: int = 1
) -> Dictionary:
	if element not in Constants.STACKING_ELEMENTS:
		return {"applied": false, "element": element, "new_count": 0}

	# A multi-swing attacker rolls this proc once per swing, so its printed chance is scaled down —
	# see _multi_attack_proc_chance. Applied here, at the single funnel every on-hit proc passes
	# through, rather than at the call site: IconsTD reuses this function (passing a null attacker)
	# and must be unaffected, and a second call site could otherwise miss the rule.
	proc_chance = _multi_attack_proc_chance(attacker, proc_chance)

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

## The proc chance an attacker actually rolls, after scaling for how many times it swings per turn.
##
## Effective SPEED is the attack budget: a 3-speed creature takes three combat sub-turns and rolls
## this proc three times, accruing three times the stacks of a 1-speed creature from the identical
## printed chance. That was merely a linear edge while ticks were flat; once ticks scale with the
## stack it compounds, and it is the leading explanation for why the repeat-attack decks ran away
## with rounds 21-23 (docs/S25_EXOTIC_BALANCE_AUDIT.md §30).
##
## Speed is read through get_effective_speed() rather than the live combat_turns_remaining counter,
## which is mid-decrement during an attack — the question is "how many times does this creature swing
## in a turn", not "how many swings are left".
##
## A null attacker (IconsTD's reuse of this function) and anything at or below the threshold keep
## their full printed chance.
static func _multi_attack_proc_chance(attacker: TCGCardInstance, proc_chance: int) -> int:
	if attacker == null or proc_chance <= 0:
		return proc_chance
	if attacker.get_effective_speed() <= Constants.MULTI_ATTACK_PROC_THRESHOLD:
		return proc_chance
	# Rounded UP so a small printed chance is never scaled away to zero.
	return ceili(proc_chance * Constants.MULTI_ATTACK_PROC_MULT)

## Resolves all element tick effects on a creature during END phase.
## Returns {fire: Dictionary, sanguine: Dictionary, storm: Dictionary, frost: Dictionary}.
## Fire/Sanguine/Storm tick here; FROST is a passive speed debuff (see get_effective_speed) whose
## upkeep roll freezes for the upcoming turn at 50% with one pip and 100% with two or more.
## HEX/SHRED are likewise passive and never appear here.
static func resolve_element_ticks(creature: TCGCardInstance) -> Dictionary:
	var results: Dictionary = {}

	# FIRE: burn damage SCALES WITH THE STACK — 5 pips deal 5, then one pip decays. Plain damage:
	# the shield absorbs it like anything else. Flame is the element that eats HEALTH, but it says so
	# by SUPPRESSING healing (one HP per pip per turn — see TCGCardInstance.heal_suppression_remaining)
	# rather than by an old +50% multiplier against the HP pool. A damage affinity made a burn tick
	# hit harder; heal suppression stops the burn being undone, which is what "eats health" should
	# mean and what makes stacking fire against a healer worth doing.
	#
	# A FIRE RESIST reduces the burn tick by its fraction (floored). While burn was a flat 1 this
	# same expression deleted it — int(1 * 0.5) is 0 — and that accidental immunity was the single
	# reason Scrumptious Sizzle beat Furious Conflagration (docs/S25_EXOTIC_BALANCE_AUDIT.md §2, systemic
	# finding 3). Now that burn scales, halving is a real halving: a 5-stack burns a fire-warded
	# creature for 2 instead of 0.
	#
	# The FLOOR is kept deliberately — it is the one exception to the round-up rule the rest of the
	# damage math follows (DamagePipeline._reduce), and it is what preserves the flavour at the
	# bottom of the curve: a single pip still does nothing to a creature that lives in the fire,
	# while a real stack now gets through. The same rule covers every element a RESIST can name
	# (storm and poison below): "takes 50% less FIRE damage" includes the burn. This used to be the
	# retired HIGH_HEAT keyword's private rule; HIGH_HEAT is a RESIST @ FIRE now.
	var fire_stacks: int = creature.element_stacks.get(Constants.ElementType.FIRE, 0)
	if fire_stacks > 0:
		var burn_damage: int = ceili(fire_stacks * Constants.BURN_TICK_DAMAGE)
		var fire_resist: float = creature.element_resist_fraction(Constants.ElementType.FIRE)
		if fire_resist > 0.0:
			burn_damage = int(burn_damage * (1.0 - fire_resist))
		if burn_damage > 0:
			var result: Dictionary = creature.take_damage(burn_damage)
			results["fire"] = {
				"stacks": fire_stacks,
				"hp_lost": result["hp_lost"],
				"shield_absorbed": result["shield_absorbed"],
				"killed": result["killed"],
				"resist_reduced": fire_resist > 0.0,
			}
		else:
			results["fire"] = {
				"stacks": fire_stacks,
				"hp_lost": 0,
				"shield_absorbed": 0,
				"killed": false,
				"resist_reduced": true,
			}

	# SANGUINE: drains max_hp by 1 per tick. Deliberately NOT scaled with the stack like the three
	# damage elements: this is permanent max-HP loss with no way back, so a 5-stack draining 5 max HP
	# a turn would end a creature outright rather than bleed it. The stack remains a countdown here.
	var sang_stacks: int = creature.element_stacks.get(Constants.ElementType.SANGUINE, 0)
	if sang_stacks > 0:
		var old_max: int = creature.max_hp
		creature.max_hp = maxi(1, creature.max_hp - 1)
		# Clamp to the HP CAP, not to max_hp: SANGUINE drains the printed maximum, and overheal
		# sitting above it is only damage's to remove.
		creature.current_hp = mini(creature.current_hp, creature.get_hp_cap())
		results["sanguine"] = {
			"stacks": sang_stacks,
			"max_hp_drained": old_max - creature.max_hp,
		}

	# FROST: passive SPEED debuff (-1 per stack, applied in get_effective_speed, like HEX/SHRED),
	# plus a one-turn freeze roll at upkeep. One pip freezes half the time; two or more freeze
	# unconditionally. The roll happens before normal stack decay, so a deep stack sustains the lock
	# until it falls back to one pip. is_frozen is cleared after the carrier's turn by the match
	# manager (and on each IconsTD real-time tick before the next roll).
	var frost_stacks: int = creature.element_stacks.get(Constants.ElementType.FROST, 0)
	var frost_freezes: bool = frost_stacks >= Constants.FROST_GUARANTEED_FREEZE_PIPS
	if frost_stacks == 1:
		frost_freezes = randf() < Constants.FROST_ONE_PIP_FREEZE_CHANCE
	if frost_freezes:
		# Attributed to the element itself rather than to whoever landed the last frost pip — the
		# lock comes from the accumulated stacks, which may have several different sources.
		creature.apply_freeze("Frost", EffectSource.ELEMENT)
		results["frost"] = {
			"stacks": frost_stacks,
			"frozen": true,
		}

	# STORM: THE SHIELD DEPLETER, scaling with the stack — 5 pips deal 5, then one pip decays. Plain
	# damage, absorbed by the shield like anything else. Storm's affinity for shields is the exact
	# mirror of flame's for health, and it is stated the same way: by SUPPRESSING the pool's
	# recharge (one point per pip — see TCGCardInstance.projected_shield), not by a damage
	# multiplier against it. The tick grinds the buffer down; the suppression is what stops it
	# coming straight back at the next upkeep.
	#
	# It used to flip a coin each tick between TRUE damage (bypassing shields, poison-style) and
	# normal damage, which made it a hybrid of fire and poison with no job of its own — and meant
	# half of every storm's ticks skipped the very pool the element is supposed to be good against.
	var storm_stacks: int = creature.element_stacks.get(Constants.ElementType.STORM, 0)
	if storm_stacks > 0:
		var storm_damage: int = ceili(storm_stacks * Constants.STORM_TICK_DAMAGE)
		var storm_resist: float = creature.element_resist_fraction(Constants.ElementType.STORM)
		if storm_resist > 0.0:
			storm_damage = int(storm_damage * (1.0 - storm_resist))
		var storm_result: Dictionary = creature.take_damage(storm_damage)
		results["storm"] = {
			"stacks": storm_stacks,
			"hp_lost": storm_result.get("hp_lost", 0),
			"shield_absorbed": storm_result.get("shield_absorbed", 0),
			"killed": storm_result.get("killed", false),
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

	# Poison SCALES WITH THE STACK like burn and storm — 5 pips deal 5 true damage, then one decays.
	var poison_damage: int = ceili(poison_stacks * Constants.POISON_TICK_DAMAGE)
	var poison_resist: float = creature.element_resist_fraction(Constants.ElementType.POISON)
	if poison_resist > 0.0:
		poison_damage = int(poison_damage * (1.0 - poison_resist))

	# ROTBORN: transmute poison into healing — the tick damage becomes HP instead. It scales with the
	# stack too, so the keyword stays worth exactly what the poison was worth.
	if creature.transmutes_poison():
		var healed: int = creature.heal_up_to_max(poison_damage)
		return {"stacks": poison_stacks, "hp_lost": 0, "killed": false, "healed": healed}

	# UNDEAD: immune to poison ticks — clear any lingering stacks, take no damage.
	if creature.is_immune_to_poison():
		creature.element_stacks.erase(Constants.ElementType.POISON)
		return {"stacks": 0, "hp_lost": 0, "killed": false, "healed": 0}

	var result: Dictionary = creature.take_true_damage(poison_damage)
	return {
		"stacks": poison_stacks,
		"hp_lost": result["hp_lost"],
		"killed": result["killed"],
		"healed": 0,
	}

## Decays all element stacks on a creature by 1, removing at 0.
static func decay_all_stacks(creature: TCGCardInstance) -> void:
	creature.decay_element_stacks()
