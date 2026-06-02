## EffectMomentum — chain overkill resolution for MOMENTUM keyword.
## Separated from combat resolver to keep it clean.
##
## Chain order:
## 1. Front row — slots to the RIGHT of killed target's slot (left→right)
## 2. Back row (Icon rank) — only when NO minions remain in play
##
## Chain rules:
## - Each hop: normal damage pipeline (shields absorb first)
## - Respects: resistance, immunity, dodge, REFLECT, PARRY
## - Does NOT apply: element stacks, LIFESTEAL, TRANSMUTATION_WARD, physical stun
## - If target dodges: chain ends entirely
## - Momentum only travels to ADJACENT squares: a blank square stops the chain.
## - Momentum NEVER passes from minion rank (front) to icon rank (back) while any
##   minion is still in play.
## - If no creature remains to chain to: momentum is lost (never passes to player HP)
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
		# Position truly unknown — momentum is lost
		return chain_results

	var front: Array = board_state.get_front_row(target_is_player)
	var back: Array = board_state.get_back_row(target_is_player)

	# 1. Front row — slots to the RIGHT of killed slot.
	# Momentum only travels to the ADJACENT square: a blank slot stops the chain.
	if killed_pos["row"] == Constants.BoardRow.FRONT:
		for i: int in range(killed_pos["slot"] + 1, front.size()):
			if remaining_damage <= 0:
				break
			var chain_target: TCGCardInstance = front[i]
			if chain_target == null or not chain_target.is_alive():
				break  # adjacent square is blank — momentum stops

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

	# 2. Back row (Icon rank).
	# Momentum may only reach the icon rank when NO minions remain in play. When the
	# killed target was a minion, chaining into the icons is blocked while any minion
	# is still alive on that side of the board.
	if remaining_damage > 0:
		var from_front: bool = killed_pos["row"] == Constants.BoardRow.FRONT
		if from_front and _row_has_alive(front):
			# Minions still in play — momentum cannot pass to the icon rank.
			return chain_results

		# Entering the icon rank from the front row begins at the nearest icon (leading
		# blanks are skipped). Icon→icon chaining starts at the adjacent slot to the
		# right and stops at the first blank square.
		var start_slot: int = 0 if from_front else killed_pos["slot"] + 1
		var entered_rank: bool = false
		for i: int in range(start_slot, back.size()):
			if remaining_damage <= 0:
				break
			var chain_target: TCGCardInstance = back[i]
			if chain_target == null or not chain_target.is_alive():
				if from_front and not entered_rank:
					continue  # still searching for the nearest icon to enter the rank
				break  # adjacent square is blank — momentum stops
			entered_rank = true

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

	# Momentum is exhausted — remaining overkill is lost (never passes to player HP).

	return chain_results

## Non-destructive preview of the momentum chain, for the hover damage tracer.
## Mirrors resolve_chain's slot-walking and overkill math but mutates NOTHING and
## ignores RNG (DODGE is not predicted; the chain is shown as if every hop lands).
## REFLECT_MELEE_2 still ends the chain (the reflecting creature takes no chain damage);
## PARRY still shaves 2 off the carried-over damage.
## Returns Array of {target: TCGCardInstance, damage: int} for each predicted hop.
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

	var killed_pos: Dictionary = pre_death_pos if not pre_death_pos.is_empty() else board_state.find_card_position(killed_target)
	if killed_pos.is_empty():
		return results

	var front: Array = board_state.get_front_row(target_is_player)
	var back: Array = board_state.get_back_row(target_is_player)

	# 1. Front row — slots to the RIGHT of the killed slot (a blank slot stops the chain).
	if killed_pos["row"] == Constants.BoardRow.FRONT:
		for i: int in range(killed_pos["slot"] + 1, front.size()):
			if remaining <= 0:
				break
			var chain_target: TCGCardInstance = front[i]
			if chain_target == null or not chain_target.is_alive():
				break
			if chain_target.has_keyword(&"REFLECT_MELEE_2"):
				results.append({"target": chain_target, "damage": 0})
				return results
			if chain_target.has_keyword(&"PARRY"):
				remaining -= 2
			if remaining <= 0:
				break
			var pool: int = chain_target.current_shield + chain_target.current_hp
			results.append({"target": chain_target, "damage": mini(remaining, pool)})
			remaining = maxi(0, remaining - pool)

	# 2. Back row (Icon rank) — only when no minions remain in play.
	if remaining > 0:
		var from_front: bool = killed_pos["row"] == Constants.BoardRow.FRONT
		if from_front and _row_has_alive(front):
			return results
		var start_slot: int = 0 if from_front else killed_pos["slot"] + 1
		var entered_rank: bool = false
		for i: int in range(start_slot, back.size()):
			if remaining <= 0:
				break
			var chain_target: TCGCardInstance = back[i]
			if chain_target == null or not chain_target.is_alive():
				if from_front and not entered_rank:
					continue
				break
			entered_rank = true
			if chain_target.has_keyword(&"REFLECT_MELEE_2"):
				results.append({"target": chain_target, "damage": 0})
				return results
			if chain_target.has_keyword(&"PARRY"):
				remaining -= 2
			if remaining <= 0:
				break
			var pool: int = chain_target.current_shield + chain_target.current_hp
			results.append({"target": chain_target, "damage": mini(remaining, pool)})
			remaining = maxi(0, remaining - pool)

	return results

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
	return chance > 0.0 and randf() < chance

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
