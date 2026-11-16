## Resolves momentum follow-through using each recipient's defensive chain.
## One behind-rank recipient receives the landed primary hit's damage.
## Secondary hits do not apply element stacks or Lifesteal.

class_name EffectMomentum
extends RefCounted

## Resolves one straight-back follow-through from post-primary-resistance damage.
## Returns Array[Dictionary] of chain results.
## Each result: {target: TCGCardInstance or null, damage: int, hp_lost: int,
##               shield_absorbed: int, killed: bool, type: String}
## type is "creature"; player HP is never a recipient.
## primary_pos is captured before reactions or removal; formation admission belongs to the manager.
static func resolve_chain(
	attacker: TCGCardInstance,
	primary_target: TCGCardInstance,
	carried_damage: int,
	board_state: TCGBoardState,
	primary_pos: Dictionary = {},
	element_override: int = -1, attack_type_override: int = -1
) -> Array[Dictionary]:
	var chain_results: Array[Dictionary] = []
	var remaining_damage: int = carried_damage
	# The chain carries the attacker's swing onward, so each hop is resolved as that same
	# element and melee-ness against the hop target's resistances.
	var chain_element: Constants.ElementType = attacker.get_active_element() if element_override < 0 else element_override
	var chain_is_melee: bool = (attacker.get_active_attack_type() if attack_type_override < 0 else attack_type_override) == Constants.AttackType.MELEE
	var chain_attack_type: int = attacker.get_active_attack_type() if attack_type_override < 0 else attack_type_override

	# Use the pre-captured position if provided; fall back to a live lookup otherwise.
	# A removed primary needs its captured position; unknown positions stop follow-through.
	var origin_pos: Dictionary = primary_pos if not primary_pos.is_empty() else board_state.find_card_position(primary_target)
	if origin_pos.is_empty():
		# Position truly unknown — momentum is lost
		return chain_results

	var candidates: Array[TCGCardInstance] = preload("res://icons_tcg/scripts/effects/area_geometry.gd").momentum_candidates(board_state, origin_pos)
	if candidates.is_empty() or remaining_damage <= 0: return chain_results
	var recipient := candidates[0]
	board_state.bind_card(recipient)
	var hop: Dictionary = _dodge_result(recipient) if _check_dodge(recipient) else _apply_hop(recipient, remaining_damage, chain_element, chain_is_melee, chain_attack_type).result
	hop["element"] = int(chain_element)
	hop["attack_type"] = chain_attack_type
	chain_results.append(hop)

	return chain_results

## Non-destructive same-column preview. No choice or future RNG is consumed.
static func preview_chain(
	attacker: TCGCardInstance,
	primary_target: TCGCardInstance,
	carried_damage: int,
	board_state: TCGBoardState,
	primary_pos: Dictionary = {}, primary_survives: bool = false
) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	if primary_survives and preload("res://icons_tcg/scripts/effects/area_geometry.gd").cancels_momentum(board_state, primary_target): return results
	var remaining: int = carried_damage
	var chain_element: Constants.ElementType = attacker.get_active_element()
	var chain_is_melee: bool = attacker.get_active_attack_type() == Constants.AttackType.MELEE
	var chain_attack_type: int = attacker.get_active_attack_type()

	var origin_pos: Dictionary = primary_pos if not primary_pos.is_empty() else board_state.find_card_position(primary_target)
	if origin_pos.is_empty():
		return results

	var candidates: Array[TCGCardInstance] = preload("res://icons_tcg/scripts/effects/area_geometry.gd").momentum_candidates(board_state, origin_pos)
	for recipient in candidates:
		var carried := maxi(0, remaining)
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

## Lands the single rear hit through the recipient's resistance and shield/HP pools.
## The legacy overkill result is retained for callers; no further rank is visited.
## Immunity stops damage; ROTBORN converts poison into healing.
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
