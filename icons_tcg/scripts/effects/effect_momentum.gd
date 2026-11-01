## Resolves momentum follow-through using each recipient's defensive chain.
## One behind-rank recipient receives the primary kill's remaining damage.
## Secondary hits do not apply element stacks or Lifesteal.

class_name EffectMomentum
extends RefCounted

## Resolves the full momentum chain from overkill damage.
## Returns Array[Dictionary] of chain results.
## Each result: {target: TCGCardInstance or null, damage: int, hp_lost: int,
##               shield_absorbed: int, killed: bool, type: String}
## type is "creature"; player HP is never a recipient.
## pre_death_pos must be captured from board_state BEFORE _handle_creature_death removes the card.
static func resolve_chain(
	attacker: TCGCardInstance,
	killed_target: TCGCardInstance,
	overkill: int,
	board_state: TCGBoardState,
	pre_death_pos: Dictionary = {}
) -> Array[Dictionary]:
	var chain_results: Array[Dictionary] = []
	var remaining_damage: int = overkill
	var target_is_player: bool = not attacker.controller_is_player
	# The chain carries the attacker's swing onward, so each hop is resolved as that same
	# element and melee-ness against the hop target's resistances.
	var chain_element: Constants.ElementType = attacker.get_active_element()
	var chain_is_melee: bool = attacker.get_active_attack_type() == Constants.AttackType.MELEE
	var chain_attack_type: int = attacker.get_active_attack_type()

	# Use the pre-captured position if provided; fall back to a live lookup otherwise.
	# A removed primary needs its captured position; unknown positions stop follow-through.
	var killed_pos: Dictionary = pre_death_pos if not pre_death_pos.is_empty() else board_state.find_card_position(killed_target)
	if killed_pos.is_empty():
		# Position truly unknown — momentum is lost
		return chain_results

	var candidates: Array[TCGCardInstance] = preload("res://icons_tcg/scripts/effects/area_geometry.gd").momentum_candidates(board_state, killed_pos)
	if candidates.is_empty() or remaining_damage <= 0: return chain_results
	var recipient := candidates[board_state.match_rng.randi_range(0, candidates.size() - 1)] if candidates.size() > 1 else candidates[0]
	board_state.bind_card(recipient)
	if _check_dodge(recipient): return [_dodge_result(recipient)]
	remaining_damage = maxi(0, remaining_damage - _check_parry(recipient, remaining_damage))
	chain_results.append(_apply_hop(recipient, remaining_damage, chain_element, chain_is_melee, chain_attack_type).result)

	return chain_results

## Non-destructive possible-recipient preview. Both center candidates are labelled possible;
## exactly one is selected at commit. No peek at or consumption of the match RNG.
static func preview_chain(
	attacker: TCGCardInstance,
	killed_target: TCGCardInstance,
	overkill: int,
	board_state: TCGBoardState,
	pre_death_pos: Dictionary = {}
) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	var remaining: int = overkill
	var target_is_player: bool = not attacker.controller_is_player
	var chain_element: Constants.ElementType = attacker.get_active_element()
	var chain_is_melee: bool = attacker.get_active_attack_type() == Constants.AttackType.MELEE
	var chain_attack_type: int = attacker.get_active_attack_type()

	var killed_pos: Dictionary = pre_death_pos if not pre_death_pos.is_empty() else board_state.find_card_position(killed_target)
	if killed_pos.is_empty():
		return results

	var candidates: Array[TCGCardInstance] = preload("res://icons_tcg/scripts/effects/area_geometry.gd").momentum_candidates(board_state, killed_pos)
	for recipient in candidates:
		var carried := maxi(0, remaining - (2 if recipient.has_keyword(&"PARRY") else 0))
		var landed := _preview_hop_damage(recipient, carried, chain_element, chain_is_melee, chain_attack_type)
		results.append({"target": recipient, "damage": mini(landed, recipient.current_shield + recipient.current_hp), "possible": candidates.size() > 1})

	return results

## Side-effect-free "what would this hop land for" used by preview_chain — the read-only twin of
## _apply_hop's resistance step. Returns 0 for a fully immune / fully resisted hop.
static func _preview_hop_damage(
	chain_target: TCGCardInstance,
	carried_damage: int,
	element: Constants.ElementType,
	is_melee: bool,
	attack_type: int = -1
) -> int:
	var resolved: Dictionary = chain_target.resolve_incoming_damage(element, carried_damage, is_melee, attack_type)
	if bool(resolved.get("immune", false)) or int(resolved.get("heal", 0)) > 0:
		return 0
	return int(resolved.get("damage", 0))

## Lands one chain hop on `chain_target`: the carried damage goes through that creature's own
## resistance chain first, then through shields/HP. Returns
## {"result": Dictionary (the chain_results entry), "overkill": int (what travels onward)}.
##
## The overkill that continues down the chain is the post-resist leftover — a hop into a heavily
## resistant body both takes less and passes less along, which is the whole point of routing
## momentum through the pipeline rather than calling take_damage() raw.
##
## Immunity cases mirror the primary attack path: a fully immune hop (undead vs poison, FIRE_IMMUNE
## vs fire) eats the entire carried damage and ENDS the chain (overkill 0) — the blow was stopped,
## not deflected. ROTBORN converts a poison hop into healing and likewise stops it.
static func _apply_hop(
	chain_target: TCGCardInstance,
	carried_damage: int,
	element: Constants.ElementType,
	is_melee: bool,
	attack_type: int = -1
) -> Dictionary:
	var resolved: Dictionary = chain_target.resolve_incoming_damage(element, carried_damage, is_melee, attack_type)

	# ROTBORN transmutes the chained poison into HP instead of taking it.
	var transmuted: int = int(resolved.get("heal", 0))
	if transmuted > 0:
		var restored: int = chain_target.heal_up_to_max(transmuted)
		return {"result": {
			"target": chain_target, "damage": 0, "hp_lost": 0, "shield_absorbed": 0,
			"killed": false, "type": "immune", "healed": restored,
		}, "overkill": 0}

	if bool(resolved.get("immune", false)):
		return {"result": {
			"target": chain_target, "damage": 0, "hp_lost": 0, "shield_absorbed": 0,
			"killed": false, "type": "immune",
		}, "overkill": 0}

	var final_damage: int = int(resolved.get("damage", 0))
	if final_damage <= 0:
		return {"result": {
			"target": chain_target, "damage": 0, "hp_lost": 0, "shield_absorbed": 0,
			"killed": false, "type": "creature",
		}, "overkill": 0}

	# RESIST_LAST_ELEMENT records the element that struck, exactly as the primary attack path does.
	if chain_target.has_keyword(&"RESIST_LAST_ELEMENT"):
		chain_target.colorshift_last_hit_element = int(element)

	var result: Dictionary = chain_target.take_damage(final_damage)
	return {"result": {
		"target": chain_target,
		"damage": result["hp_lost"] + result["shield_absorbed"],
		"hp_lost": result["hp_lost"],
		"shield_absorbed": result["shield_absorbed"],
		"killed": result["killed"],
		"resisted": maxi(0, carried_damage - final_damage),
		"type": "creature",
	}, "overkill": int(result["overkill"])}

## Returns true if any slot in the given row holds a living creature.
static func _row_has_alive(row: Array) -> bool:
	for slot: Variant in row:
		var creature: TCGCardInstance = slot as TCGCardInstance
		if creature != null and creature.is_alive():
			return true
	return false

## Checks the target's combined dodge chance (DODGE ability + buff). Returns true if dodged.
static func _check_dodge(target: TCGCardInstance) -> bool:
	var chance: float = target.get_dodge_chance()
	return chance > 0.0 and target.random_float() < chance

## Checks PARRY keyword. Returns amount parried (0 if no parry).
static func _check_parry(target: TCGCardInstance, _damage: int) -> int:
	if target.has_keyword(&"PARRY"):
		return 2  # PARRY reduces incoming damage by 2
	return 0

## Returns a dodge result dictionary.
static func _dodge_result(target: TCGCardInstance) -> Dictionary:
	return {
		"target": target,
		"damage": 0,
		"hp_lost": 0,
		"shield_absorbed": 0,
		"killed": false,
		"type": "dodged",
	}
