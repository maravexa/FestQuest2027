## Pure prediction of a direct hit, conditional on it not being dodged.
## UI and AI adapt this value without duplicating offense, healing, defense, or ward order.
## On-hit riders, splash, and retaliation remain separate from the direct-hit result.
extends RefCounted


static func predict(attacker: TCGCardInstance, target: TCGCardInstance,
		board: TCGBoardState) -> Dictionary:
	var element: Constants.ElementType = attacker.get_active_element()
	var out: Dictionary = {
		"element": element, "is_heal": false, "heals_enemy": false, "immune": false,
		"damage": 0, "dealt": 0, "resisted": 0, "kills": false, "overkill": 0,
		"dodge": target.get_dodge_chance(), "ward_heal": 0, "allows_returns": false,
		"pools": pools(target),
	}
	var adjacent_heal: bool = preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").has_adjacent_heal(attacker)
	if adjacent_heal and target not in preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd").adjacent_heal_targets(attacker, board):
		out["immune"] = true
		return out
	var raw: int = attacker.get_effective_attack() \
		+ board.get_element_attack_bonus(attacker.controller_is_player, int(element))
	var discarded_events: Array[Dictionary] = []
	raw = DamagePipeline.offense_modifiers(attacker, target, raw, discarded_events)
	if adjacent_heal:
		raw = 1 if attacker.stance == Constants.Stance.ATTACK else 2
		out["dodge"] = 0.0
	var ability: CardAbility = attacker.get_active_ability()
	if ability != null and ability.keyword == &"CLEANSE":
		return out
	if element == Constants.ElementType.HEAL and not target.is_undead():
		out["is_heal"] = true
		out["heals_enemy"] = target.controller_is_player != attacker.controller_is_player
		out["immune"] = target.definition.living_type == Constants.LivingType.MECH
		var restored: int = 0 if out["immune"] else capped_heal(target, DamagePipeline.heal_amount(attacker, raw))
		out["damage"] = restored
		out["dealt"] = restored
		out["pools"] = project_heal(target, 0 if out["immune"] else DamagePipeline.heal_amount(attacker, raw))
		return out
	# Healing burns Undead, with shields absorbing before HP on this direct-attack path.
	if element == Constants.ElementType.HEAL:
		raw = 0 if target.has_keyword(&"HEAL_IMMUNE") else DamagePipeline.heal_vs_undead_damage(attacker, raw)
	var attack_type: int = attacker.get_active_attack_type()
	var resolved: Dictionary = target.resolve_incoming_damage(
		element, raw, attack_type == Constants.AttackType.MELEE, attack_type)
	if int(resolved.get("heal", 0)) > 0:
		out["is_heal"] = true
		out["damage"] = capped_heal(target, int(resolved["heal"]))
		out["dealt"] = out["damage"]
		out["pools"] = project_heal(target, int(resolved["heal"]))
		return out
	if bool(resolved.get("immune", false)):
		out["immune"] = true
		out["resisted"] = raw
		return out
	out["allows_returns"] = not adjacent_heal
	var projected: Dictionary = project_damage(target, int(resolved.get("damage", 0)))
	out.merge(projected, true)
	out["resisted"] = maxi(0, raw - int(out["damage"]))
	return out


## heal_up_to_max's capped restoration, including the remaining Fire suppression budget.
static func capped_heal(target: TCGCardInstance, amount: int) -> int:
	return maxi(0, mini(amount, target.get_healable_missing_hp()) - target.heal_suppression_remaining)


## Virtual pools permit ordered damage packets without cloning or mutating live creatures.
static func pools(target: TCGCardInstance) -> Dictionary:
	return {"hp": target.current_hp, "shield": target.current_shield,
		"overheal": target.overheal, "suppression": target.heal_suppression_remaining}


static func _healing_ceiling(target: TCGCardInstance, state: Dictionary) -> int:
	var cap: int = target.max_hp + int(state["overheal"])
	var blocked: int = 0 if target.is_undead() else clampi(int(target.element_stacks.get(Constants.ElementType.SANGUINE, 0)), 0, cap)
	return maxi(0, cap - blocked)


static func project_heal(target: TCGCardInstance, amount: int, initial: Dictionary = {}) -> Dictionary:
	var state: Dictionary = pools(target) if initial.is_empty() else initial.duplicate()
	var missing: int = maxi(0, mini(target.max_hp, _healing_ceiling(target, state)) - int(state["hp"]))
	var capped: int = mini(maxi(0, amount), missing)
	var blocked: int = mini(capped, int(state["suppression"]))
	state["suppression"] -= blocked
	state["hp"] += capped - blocked
	return state


## take_damage's ward-heal, shield, then HP sequence. Ward growth at full HP bypasses
## Fire suppression; both normal healing and direct growth respect Sanguine caps.
static func project_damage(target: TCGCardInstance, incoming: int, initial: Dictionary = {}) -> Dictionary:
	var state: Dictionary = pools(target) if initial.is_empty() else initial.duplicate()
	var converted: int = target.transmutation_ward_conversion(incoming)
	var before_hp: int = int(state["hp"])
	if converted > 0:
		var effective: int = HealResolver.resolve_heal(converted, target.get_effective_living_type())
		if before_hp < target.max_hp:
			state = project_heal(target, effective, state)
		elif not target.is_undead() and int(target.element_stacks.get(Constants.ElementType.SANGUINE, 0)) > 0:
			state["hp"] += mini(effective, maxi(0, _healing_ceiling(target, state) - before_hp))
		else:
			state["hp"] += effective
			state["overheal"] += effective
	var restored: int = int(state["hp"]) - before_hp
	var damage: int = maxi(0, incoming - converted)
	var pool: int = int(state["hp"]) + int(state["shield"])
	var absorbed: int = mini(damage, int(state["shield"]))
	state["shield"] -= absorbed
	var remaining: int = damage - absorbed
	state["hp"] -= remaining
	state["overheal"] = maxi(0, int(state["overheal"]) - remaining)
	return {"damage": damage, "dealt": mini(damage, pool), "ward_heal": restored,
		"kills": damage > 0 and pool > 0 and damage >= pool,
		"overkill": maxi(0, damage - pool), "pools": state}
