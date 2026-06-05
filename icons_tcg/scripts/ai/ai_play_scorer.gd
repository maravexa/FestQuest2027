## AIPlayScorer — per-turn action scoring for AI decision-making.
## Supports front/back row board structure, spawn point economy,
## summoning sickness awareness, and element stack awareness.
class_name AIPlayScorer
extends RefCounted

## Scores all play-phase actions and returns them sorted by priority.
## Each entry: {type: String, card: TCGCardInstance, card_index: int,
##              target: TCGCardInstance, row: Constants.BoardRow, slot: int, score: float}
static func score_play_actions(
	board_state: TCGBoardState,
	hand: Array[TCGCardInstance],
	spawn_points: int,
	specials_played: int,
	mode: Constants.AIPersonalityMode,
	tier: int
) -> Array[Dictionary]:
	var actions: Array[Dictionary] = []

	for i: int in range(hand.size()):
		var card: TCGCardInstance = hand[i]
		match card.definition.card_class:
			Constants.CardClass.ICON, Constants.CardClass.MINION:
				var action: Dictionary = _score_spawn(card, i, board_state, spawn_points, mode)
				if not action.is_empty():
					actions.append(action)
			Constants.CardClass.GEAR:
				var gear_actions: Array[Dictionary] = _score_gear(card, i, board_state, mode)
				actions.append_array(gear_actions)
			Constants.CardClass.SPECIAL:
				if specials_played < 1:
					var action: Dictionary = _score_special(card, i, board_state, mode)
					if not action.is_empty():
						actions.append(action)

	# Sort by score descending
	actions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["score"] > b["score"])

	# Lower tiers: introduce randomness
	if tier <= 2 and actions.size() >= 2:
		var degrade_chance: float = 0.3 if tier == 1 else 0.2
		if randf() < degrade_chance:
			var swap_idx: int = mini(randi() % 3 + 1, actions.size() - 1)
			var temp: Dictionary = actions[0]
			actions[0] = actions[swap_idx]
			actions[swap_idx] = temp

	return actions

## Scores spawning a creature.
static func _score_spawn(
	card: TCGCardInstance,
	hand_index: int,
	board_state: TCGBoardState,
	spawn_points: int,
	mode: Constants.AIPersonalityMode
) -> Dictionary:
	var cost: int = card.get_spawn_cost()
	if cost > spawn_points:
		return {}

	# Determine row: Icons → back, Minions → front
	var target_row: Constants.BoardRow = Constants.BoardRow.FRONT
	if card.definition.card_class == Constants.CardClass.ICON:
		target_row = Constants.BoardRow.BACK

	# Spaced placement to dodge splash damage; FORMATION-style cards cluster instead.
	var prefer_adjacent: bool = AuraCalculator.wants_adjacent_placement(card)
	var slot: int = board_state.get_spawn_slot(false, target_row, prefer_adjacent)
	if slot < 0:
		return {}

	var base_score: float = AIEvaluator.evaluate_card_value(card, board_state, mode)

	# Spawn cost efficiency: cheaper = better per point
	base_score += float(3 - cost) * 1.5

	# Summoning sickness penalty: freshly spawned creatures can't act immediately
	var sickness: int = Constants.SUMMON_SICKNESS.get(card.definition.card_class, 1)
	base_score -= float(sickness) * 2.0

	# Personality adjustments for spawning
	match mode:
		Constants.AIPersonalityMode.ALL_IN:
			# Max cheap minions, skip gear/expensive
			if cost <= 1:
				base_score += 5.0
		Constants.AIPersonalityMode.DEFENSIVE:
			# Spawn conservatively — prefer high-defense
			base_score += float(card.current_defense) * 0.5
			base_score -= 2.0  # General penalty for spawning (save resources)
		Constants.AIPersonalityMode.CONTROL:
			# Prefer Icons
			if card.definition.card_class == Constants.CardClass.ICON:
				base_score += 4.0
		Constants.AIPersonalityMode.ATTRITION:
			# Balanced spawn for value
			pass
		Constants.AIPersonalityMode.COUNTERSTEAL:
			# Minimal spawning — hold resources
			base_score -= 3.0

	return {
		"type": "spawn",
		"card": card,
		"card_index": hand_index,
		"target": null,
		"row": target_row,
		"slot": slot,
		"score": base_score,
	}

## Scores equipping gear on existing creatures.
static func _score_gear(
	gear_card: TCGCardInstance,
	hand_index: int,
	board_state: TCGBoardState,
	mode: Constants.AIPersonalityMode
) -> Array[Dictionary]:
	# Health Poison is a "potion"-subclass GEAR whose ability applies POISON stacks to the
	# creature it's attached to. Unlike every other potion it is a DEBUFF, so the AI must aim
	# it at ENEMY creatures — equipping it on its own would poison itself. All other gear
	# (buffs/heals) targets the AI's own creatures as before.
	if _is_offensive_poison_potion(gear_card):
		return _score_offensive_potion(gear_card, hand_index, board_state, mode)

	var results: Array[Dictionary] = []
	var creatures: Array[TCGCardInstance] = board_state.get_all_creatures(false)

	for creature: TCGCardInstance in creatures:
		if creature.gear_equipped_this_turn:
			continue
		if creature.creature_state == Constants.CreatureState.PORTAL:
			continue  # Don't gear portal creatures
		if creature.is_untargetable():
			continue  # UNTARGETABLE (e.g. Burrow) — gear can't be equipped on it

		var score: float = 3.0  # Base gear value
		# Awake creatures benefit more from gear
		if creature.creature_state == Constants.CreatureState.AWAKE:
			score += 2.0

		match mode:
			Constants.AIPersonalityMode.ALL_IN:
				score -= 2.0  # ALL_IN skips gear
			Constants.AIPersonalityMode.DEFENSIVE:
				# Prioritize shield/armor
				score += 3.0

		results.append({
			"type": "equip",
			"card": gear_card,
			"card_index": hand_index,
			"target": creature,
			"row": Constants.BoardRow.FRONT,
			"slot": 0,
			"score": score,
		})

	return results

## True if this gear is an offensive POISON-element potion (Health Poison): a debuff the AI
## should attach to enemy creatures, not its own. Mirrors the detection used by the player
## UI in card_battle_controller and the equip/consume path in tcg_match_manager.
static func _is_offensive_poison_potion(gear_card: TCGCardInstance) -> bool:
	if gear_card.definition.card_class != Constants.CardClass.GEAR:
		return false
	if gear_card.definition.subclass.to_lower() != "potion":
		return false
	var ga: CardAbility = gear_card.definition.get_gear_ability()
	return ga != null and ga.element == Constants.ElementType.POISON and ga.damage_modifier > 0

## Scores attaching an offensive poison potion to ENEMY creatures. The AI's enemies are the
## player's creatures (side `true`). ROTBORN (heals from poison), UNDEAD (poison-immune), and
## ANTIDOTE (blocks poison stacks) targets are skipped — the potion would be wasted on them.
static func _score_offensive_potion(
	gear_card: TCGCardInstance,
	hand_index: int,
	board_state: TCGBoardState,
	mode: Constants.AIPersonalityMode
) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	var ga: CardAbility = gear_card.definition.get_gear_ability()
	var stacks: int = ga.damage_modifier if ga != null else 1

	for enemy: TCGCardInstance in board_state.get_all_creatures(true):
		if enemy.gear_equipped_this_turn:
			continue
		if enemy.creature_state == Constants.CreatureState.PORTAL:
			continue
		if enemy.is_untargetable():
			continue  # UNTARGETABLE (e.g. Burrow) — the potion can't be attached to it
		if enemy.has_keyword(&"ROTBORN") or enemy.is_immune_to_poison() or enemy.has_keyword(&"ANTIDOTE"):
			continue  # ROTBORN heals from poison, undead are immune, ANTIDOTE blocks it — no value

		# Poison is true damage that bypasses shields, so value scales with the stack count and
		# with how much HP the target has to grind through. Already-poisoned targets are worth
		# a little less (the new stacks just extend an existing clock).
		var score: float = 4.0 + float(stacks)
		score += float(enemy.current_hp) * 0.25
		var existing: int = enemy.element_stacks.get(Constants.ElementType.POISON, 0)
		score -= float(existing) * 0.5

		# Damage-over-time fits patient archetypes; ALL_IN would rather burst directly.
		match mode:
			Constants.AIPersonalityMode.CONTROL, Constants.AIPersonalityMode.ATTRITION:
				score += 2.0
			Constants.AIPersonalityMode.ALL_IN:
				score -= 1.0

		results.append({
			"type": "equip",
			"card": gear_card,
			"card_index": hand_index,
			"target": enemy,
			"row": Constants.BoardRow.FRONT,
			"slot": 0,
			"score": score,
		})

	return results

## Scores playing a special card.
static func _score_special(
	card: TCGCardInstance,
	hand_index: int,
	board_state: TCGBoardState,
	mode: Constants.AIPersonalityMode
) -> Dictionary:
	var score: float = 5.0

	# Control and Countersteal value specials highly
	match mode:
		Constants.AIPersonalityMode.CONTROL:
			score += 3.0
		Constants.AIPersonalityMode.COUNTERSTEAL:
			score += 4.0  # Hold steal specials until opponent commits
			# But if opponent has many creatures, use it
			var enemy_count: int = board_state.get_creature_count(true)
			if enemy_count >= 3:
				score += 3.0
		Constants.AIPersonalityMode.ALL_IN:
			score -= 1.0
		Constants.AIPersonalityMode.DEFENSIVE:
			score += 1.0

	# Graveyard-source specials are unplayable if no valid creature exists in the source graveyard
	if not SpecialResolver.graveyard_has_valid_source(card.definition, board_state, false):
		score -= 10.0

	# Determine best target for targeted specials
	var target_type: Constants.SpecialTarget = SpecialResolver.get_target_type(card.definition)
	var best_target: TCGCardInstance = null

	if SpecialResolver.is_targeted(target_type):
		var candidates: Array[TCGCardInstance]
		if SpecialResolver.targets_both_sides(target_type):
			# Either side is valid — the AI's enemies are the player's creatures (side true)
			candidates = board_state.get_all_creatures(true)
			candidates.append_array(board_state.get_all_creatures(false))
		else:
			# AI is not player, so enemy side = player side (true)
			var is_enemy: bool = SpecialResolver.targets_enemy_side(target_type)
			candidates = board_state.get_all_creatures(is_enemy)
		# UNTARGETABLE (e.g. Burrow): a single-target special can't be aimed at it, so drop
		# untargetable creatures from the candidate pool before scoring/picking.
		var targetable: Array[TCGCardInstance] = []
		for c: TCGCardInstance in candidates:
			if not c.is_untargetable():
				targetable.append(c)
		candidates = targetable
		if candidates.is_empty():
			score -= 10.0  # No valid targets, don't play
		else:
			best_target = candidates[0]  # Default to first target
			# Both-sides specials (e.g. Recall): bounce the player's highest-threat creature
			if SpecialResolver.targets_both_sides(target_type):
				var best_threat: float = -1.0
				for candidate: TCGCardInstance in board_state.get_all_creatures(true):
					if candidate.is_untargetable():
						continue
					var threat: float = float(candidate.get_effective_attack()) * 2.0 + float(candidate.current_hp)
					if threat > best_threat:
						best_threat = threat
						best_target = candidate
			# For splash, pick the target that maximizes total splash damage
			if target_type in [Constants.SpecialTarget.SPLASH_ENEMY, Constants.SpecialTarget.SPLASH_ALLY]:
				var best_splash_value: int = 0
				for candidate: TCGCardInstance in candidates:
					var preview: Array[Dictionary] = SpecialResolver.get_splash_preview(
						candidate, card.definition, board_state, false
					)
					var splash_value: int = 0
					for entry: Dictionary in preview:
						splash_value += entry.get("damage", 0)
					if splash_value > best_splash_value:
						best_splash_value = splash_value
						best_target = candidate
				# Bonus score for splash hitting multiple targets
				if best_splash_value > 0:
					var preview: Array[Dictionary] = SpecialResolver.get_splash_preview(
						best_target, card.definition, board_state, false
					)
					score += preview.size() * 1.5  # Bonus per target hit

	return {
		"type": "special",
		"card": card,
		"card_index": hand_index,
		"target": best_target,
		"row": Constants.BoardRow.FRONT,
		"slot": 0,
		"score": score,
	}

## Legacy: scores all actions in old format for backward compatibility.
static func score_all_actions(
	board_state: TCGBoardState,
	hand: Array[TCGCardInstance],
	mode: Constants.AIPersonalityMode,
	tier: int
) -> Array[Dictionary]:
	var play_actions: Array[Dictionary] = score_play_actions(
		board_state, hand, Constants.SPAWN_POINTS_PER_TURN, 0, mode, tier
	)
	# Convert to legacy format
	var result: Array[Dictionary] = []
	for a: Dictionary in play_actions:
		result.append({
			"action": "play_card" if a["type"] == "spawn" else a["type"],
			"card": a["card"],
			"target": a.get("target"),
			"score": a["score"],
		})
	result.append({"action": "end_turn", "card": null, "target": null, "score": -1.0})
	return result
