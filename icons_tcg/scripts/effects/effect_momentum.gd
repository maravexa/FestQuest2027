## EffectMomentum — chain overkill resolution for MOMENTUM keyword.
## Separated from combat resolver to keep it clean.
##
## Chain order:
## 1. Front row — slots to the RIGHT of killed target's slot (left→right, skip empty)
## 2. Back row — nearest Icon by slot proximity (ties go leftmost)
## 3. Player HP — remaining overkill hits defending player directly
##
## Chain rules:
## - Each hop: normal damage pipeline (shields absorb first)
## - Respects: resistance, immunity, dodge, REFLECT, PARRY
## - Does NOT apply: element stacks, LIFESTEAL, TRANSMUTATION_WARD, physical stun
## - If target dodges: chain ends entirely
## - No hop limit — strong hit can sweep entire board into player HP
class_name EffectMomentum
extends RefCounted

## Resolves the full momentum chain from overkill damage.
## Returns Array[Dictionary] of chain results.
## Each result: {target: TCGCardInstance or null, damage: int, hp_lost: int,
##               shield_absorbed: int, killed: bool, type: String}
## type is "creature" or "player_hp"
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

	# Use the pre-captured position if provided; fall back to a live lookup otherwise.
	# The live lookup fails once the card has been moved to the graveyard, which causes
	# an empty dict and bypasses all creatures straight to player HP — the core bug.
	var killed_pos: Dictionary = pre_death_pos if not pre_death_pos.is_empty() else board_state.find_card_position(killed_target)
	if killed_pos.is_empty():
		# Position truly unknown — chain straight to player HP
		return _chain_to_player(board_state, target_is_player, remaining_damage)

	var front: Array = board_state.get_front_row(target_is_player)
	var back: Array = board_state.get_back_row(target_is_player)

	# 1. Front row — slots to the RIGHT of killed slot
	if killed_pos["row"] == Constants.BoardRow.FRONT:
		for i: int in range(killed_pos["slot"] + 1, front.size()):
			if remaining_damage <= 0:
				break
			var chain_target: TCGCardInstance = front[i]
			if chain_target == null or not chain_target.is_alive():
				continue

			# Check dodge
			if _check_dodge(chain_target):
				chain_results.append(_dodge_result(chain_target))
				return chain_results  # Chain ends on dodge

			# Check REFLECT
			var reflect_result: Dictionary = _check_reflect(attacker, chain_target, remaining_damage)
			if not reflect_result.is_empty():
				chain_results.append(reflect_result)
				return chain_results  # Chain ends on reflect

			# Check PARRY
			var parried: int = _check_parry(chain_target, remaining_damage)
			remaining_damage -= parried

			var result: Dictionary = chain_target.take_damage(remaining_damage)
			chain_results.append({
				"target": chain_target,
				"damage": result["hp_lost"] + result["shield_absorbed"],
				"hp_lost": result["hp_lost"],
				"shield_absorbed": result["shield_absorbed"],
				"killed": result["killed"],
				"type": "creature",
			})
			remaining_damage = result["overkill"]

	# 2. Back row — nearest Icon by slot proximity (ties go leftmost)
	if remaining_damage > 0:
		for i: int in range(back.size()):
			if remaining_damage <= 0:
				break
			var chain_target: TCGCardInstance = back[i]
			if chain_target == null or not chain_target.is_alive():
				continue

			if _check_dodge(chain_target):
				chain_results.append(_dodge_result(chain_target))
				return chain_results

			var reflect_result: Dictionary = _check_reflect(attacker, chain_target, remaining_damage)
			if not reflect_result.is_empty():
				chain_results.append(reflect_result)
				return chain_results

			var parried: int = _check_parry(chain_target, remaining_damage)
			remaining_damage -= parried

			var result: Dictionary = chain_target.take_damage(remaining_damage)
			chain_results.append({
				"target": chain_target,
				"damage": result["hp_lost"] + result["shield_absorbed"],
				"hp_lost": result["hp_lost"],
				"shield_absorbed": result["shield_absorbed"],
				"killed": result["killed"],
				"type": "creature",
			})
			remaining_damage = result["overkill"]

	# 3. Player HP — remaining overkill
	if remaining_damage > 0:
		chain_results.append_array(_chain_to_player(board_state, target_is_player, remaining_damage))

	return chain_results

## Chains remaining damage directly to player HP.
static func _chain_to_player(
	board_state: TCGBoardState,
	target_is_player: bool,
	damage: int
) -> Array[Dictionary]:
	var dealt: int = board_state.damage_player(target_is_player, damage)
	return [{
		"target": null,
		"damage": dealt,
		"hp_lost": dealt,
		"shield_absorbed": 0,
		"killed": false,
		"type": "player_hp",
	}]

## Checks DODGE_50 keyword (50% dodge chance). Returns true if dodged.
static func _check_dodge(target: TCGCardInstance) -> bool:
	if target.has_keyword(&"DODGE_50"):
		return randi() % 100 < 50
	return false

## Checks REFLECT_MELEE_2 keyword. Returns result dict or empty if no reflect.
static func _check_reflect(attacker: TCGCardInstance, target: TCGCardInstance, damage: int) -> Dictionary:
	if target.has_keyword(&"REFLECT_MELEE_2"):
		var reflected: int = mini(2, damage)
		var reflect_result: Dictionary = attacker.take_damage(reflected)
		return {
			"target": target,
			"damage": 0,
			"hp_lost": 0,
			"shield_absorbed": 0,
			"killed": false,
			"type": "reflected",
			"reflected_damage": reflect_result["hp_lost"],
		}
	return {}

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
