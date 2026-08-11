## AIPlayScorer — per-turn action scoring for AI decision-making.
## Supports front/back row board structure, spawn point economy,
## summoning sickness awareness, and element stack awareness.
class_name AIPlayScorer
extends RefCounted

# ---------------------------------------------------------------------------
# Whole-side special valuation (see _board_value_bonus)
# ---------------------------------------------------------------------------
# Calibrated against the flat base of 5.0 that every special starts from, so a well-aimed special
# roughly doubles its score and a wasted one falls below the "spawn a creature instead" line.

## Applied when a non-targeted special would affect nothing at all — an AoE with no enemies on the
## board, a buff with no allies, a heal on an undamaged side. Large enough to push the card below
## every spawn action so the AI holds it for a turn where it does something.
const NO_TARGET_PENALTY: float = -8.0
## Per point of previewed AoE damage (post-resist, per the shared preview).
const DAMAGE_PER_POINT: float = 0.5
## Per point of previewed healing, already trimmed for over-heal.
const HEAL_PER_POINT: float = 0.4
## Per friendly body a stat buff would actually land on.
const BUFF_PER_BODY: float = 1.2
## Per point of enemy effective attack on the board, for damage-RESISTANCE buffs only — their value
## is what they prevent, which is a function of incoming damage rather than of your own board size.
const RESIST_PER_ENEMY_DAMAGE: float = 0.35

## Scores all play-phase actions and returns them sorted by priority.
## Each entry: {type: String, card: TCGCardInstance, card_index: int,
##              target: TCGCardInstance, row: Constants.BoardRow, slot: int, score: float}
##
## `side` is the seat being scored for: `false` (the default) is the opponent seat, the only seat
## a single-player match runs the AI on. `true` scores for the player seat, which is what an
## AI-vs-AI match needs (tools/tcg_sim/). Everything downstream reads the side off the card being
## scored, so nothing here has to be told twice.
static func score_play_actions(
	board_state: TCGBoardState,
	hand: Array[TCGCardInstance],
	spawn_points: int,
	specials_played: int,
	mode: Constants.AIPersonalityMode,
	tier: int,
	_side: bool = false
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
	var slot: int = board_state.get_spawn_slot(card.controller_is_player, target_row, prefer_adjacent)
	if slot < 0:
		return {}

	var base_score: float = AIEvaluator.evaluate_card_value(card, board_state, mode)

	# Spawn cost efficiency: cheaper = better per point
	base_score += float(3 - cost) * 1.5

	# Summoning sickness penalty: freshly spawned creatures can't act immediately
	var sickness: int = Constants.SUMMON_SICKNESS.get(card.definition.card_class, 1)
	base_score -= float(sickness) * 2.0

	# Personality adjustments for spawning (see AIPersonalityProfile)
	var profile: AIPersonalityProfile = AIPersonalityProfile.for_mode(mode)
	if cost <= 1:
		base_score += profile.spawn_cheap_bonus
	if card.definition.card_class == Constants.CardClass.ICON:
		base_score += profile.spawn_icon_bonus
	base_score += float(card.current_defense) * profile.spawn_defense_weight
	base_score += profile.spawn_flat_adjust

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
	var creatures: Array[TCGCardInstance] = board_state.get_all_creatures(gear_card.controller_is_player)

	for creature: TCGCardInstance in creatures:
		# Per-category allowance (permanent gear vs potion) — mirrors equip_gear's own gate, so
		# the AI never plans an equip the engine will refuse.
		if not creature.can_equip_gear(gear_card):
			continue
		if creature.creature_state == Constants.CreatureState.PORTAL:
			continue  # Don't gear portal creatures
		if creature.is_untargetable():
			continue  # UNTARGETABLE (e.g. Burrow) — gear can't be equipped on it

		var score: float = 3.0  # Base gear value
		# Awake creatures benefit more from gear
		if creature.creature_state == Constants.CreatureState.AWAKE:
			score += 2.0

		# Personality adjustment (ALL_IN skips gear, DEFENSIVE prioritizes it)
		score += AIPersonalityProfile.for_mode(mode).gear_flat_adjust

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
## should attach to enemy creatures, not its own. Delegates to PotionEffect so the AI, the player
## UI, the hover preview and the equip path can never disagree about what counts as one.
static func _is_offensive_poison_potion(gear_card: TCGCardInstance) -> bool:
	if gear_card.definition.card_class != Constants.CardClass.GEAR:
		return false
	return PotionEffect.is_offensive_poison(gear_card.definition)

## Scores attaching an offensive poison potion to ENEMY creatures — the creatures on the seat
## opposite the potion's own controller. ROTBORN (heals from poison), UNDEAD (poison-immune), and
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

	for enemy: TCGCardInstance in board_state.get_all_creatures(not gear_card.controller_is_player):
		if not enemy.can_equip_gear(gear_card):
			continue
		if enemy.creature_state == Constants.CreatureState.PORTAL:
			continue
		if enemy.is_untargetable():
			continue  # UNTARGETABLE (e.g. Burrow) — the potion can't be attached to it
		if enemy.has_keyword(&"ROTBORN") or enemy.is_immune_to_poison() \
				or enemy.resists_element_via_antidote(Constants.ElementType.POISON):
			continue  # ROTBORN heals from poison, undead are immune, ANTIDOTE blocks it — no value

		# Poison is true damage that bypasses shields, so value scales with the stack count and
		# with how much HP the target has to grind through. Already-poisoned targets are worth
		# a little less (the new stacks just extend an existing clock).
		var score: float = 4.0 + float(stacks)
		score += float(enemy.current_hp) * 0.25
		var existing: int = enemy.element_stacks.get(Constants.ElementType.POISON, 0)
		score -= float(existing) * 0.5

		# Damage-over-time fits patient archetypes; ALL_IN would rather burst directly.
		score += AIPersonalityProfile.for_mode(mode).potion_dot_adjust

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
	# The seat casting this special, and the seat it is being cast against.
	var own_side: bool = card.controller_is_player
	var enemy_side: bool = not own_side

	# Personality adjustment — Control and Countersteal value specials highly;
	# the swarm bonus lets Countersteal hold steal specials until the opponent
	# commits creatures to the board.
	var profile: AIPersonalityProfile = AIPersonalityProfile.for_mode(mode)
	score += profile.special_flat_adjust
	if profile.special_swarm_threshold > 0:
		var enemy_count: int = board_state.get_creature_count(enemy_side)
		if enemy_count >= profile.special_swarm_threshold:
			score += profile.special_swarm_bonus

	# Graveyard-source specials are unplayable if no valid creature exists in the source graveyard
	if not SpecialResolver.graveyard_has_valid_source(card.definition, board_state, own_side):
		score -= 10.0

	# Determine best target for targeted specials
	var target_type: Constants.SpecialTarget = SpecialResolver.get_target_type(card.definition)
	var best_target: TCGCardInstance = null

	# Board-awareness for NON-targeted specials (ALL_ALLIES / ALL_ENEMIES). Without this every
	# whole-side special scored a flat 5.0 + personality adjust no matter what was on the board, so
	# the AI would fire a board-wide buff into an empty field or an AoE into no enemies as readily as
	# into a full one. That capped the measured value of every buff and AoE special in the game and
	# is why three successive rewrites of Fortify produced no measurable movement — the card was
	# never the problem, the caller was. See docs/S25_EXOTIC_BALANCE_AUDIT.md §12, R6-3.
	# Gated to ALL_ALLIES / ALL_ENEMIES specifically, NOT to `not is_targeted()`: the face-target
	# types (SELF_PLAYER / ENEMY_PLAYER) are also "not targeted" but their affected set is an
	# identity square with no creatures, so they would score as "affects nothing" and be suppressed.
	# The three SELF_PLAYER cards in S25 are the graveyard specials, which already have their own
	# playability gate above (graveyard_has_valid_source).
	if target_type in [Constants.SpecialTarget.ALL_ALLIES, Constants.SpecialTarget.ALL_ENEMIES]:
		score += _board_value_bonus(card.definition, board_state, own_side)

	if SpecialResolver.is_targeted(target_type):
		var candidates: Array[TCGCardInstance]
		if SpecialResolver.targets_both_sides(target_type):
			# Either side is valid — enemies first so they win the default pick below.
			candidates = board_state.get_all_creatures(enemy_side)
			candidates.append_array(board_state.get_all_creatures(own_side))
		else:
			candidates = board_state.get_all_creatures(
				enemy_side if SpecialResolver.targets_enemy_side(target_type) else own_side)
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
			# Both-sides specials (e.g. Recall): bounce the enemy's highest-threat creature
			if SpecialResolver.targets_both_sides(target_type):
				var best_threat: float = -1.0
				for candidate: TCGCardInstance in board_state.get_all_creatures(enemy_side):
					if candidate.is_untargetable():
						continue
					var threat: float = AIEvaluator.calculate_threat_score(candidate)
					if threat > best_threat:
						best_threat = threat
						best_target = candidate
			# For splash, pick the target that maximizes total splash damage
			if target_type in [Constants.SpecialTarget.SPLASH_ENEMY, Constants.SpecialTarget.SPLASH_ALLY]:
				var best_splash_value: int = 0
				for candidate: TCGCardInstance in candidates:
					var preview: Array[Dictionary] = SpecialResolver.get_splash_preview(
						candidate, card.definition, board_state, own_side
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
						best_target, card.definition, board_state, own_side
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

## How much a whole-side (ALL_ALLIES / ALL_ENEMIES) special is worth against the CURRENT board,
## as a delta on the flat base score. Built on SpecialResolver.get_special_preview(), the same
## non-destructive resolver the hover UI uses, so the AI values a special at exactly what the player
## is shown it will do — they cannot drift apart.
##
## The shape of the answer:
##   * nothing affected            → a hard penalty; holding the card is strictly better than
##                                   burning it on an empty board
##   * damage / heal specials      → scaled by the total previewed amount, which already accounts
##                                   for per-creature resists, immunities and over-heal trimming
##   * buff specials               → scaled by how many bodies actually receive the buff
##   * defensive (resist) buffs    → additionally scaled by how much the ENEMY board can actually
##                                   hit for, so a damage-resistance special is worth something
##                                   against a loaded board and near-nothing against an empty one
static func _board_value_bonus(
	card_def: CardDefinition,
	board_state: TCGBoardState,
	own_side: bool
) -> float:
	var preview: Array[Dictionary] = SpecialResolver.get_special_preview(card_def, null, board_state, own_side)
	var affected: int = 0
	var total_amount: int = 0
	var is_buff: bool = false
	var is_heal: bool = false
	for entry: Dictionary in preview:
		if entry.get("face", false):
			continue
		affected += 1
		if entry.get("is_buff", false):
			is_buff = true
		else:
			total_amount += int(entry.get("amount", 0))
			if entry.get("is_heal", false):
				is_heal = true

	if affected == 0:
		return NO_TARGET_PENALTY

	if is_buff:
		var bonus: float = float(affected) * BUFF_PER_BODY
		# A pure damage-resistance buff (Fortify / Arcane Barrier) is only worth what it prevents,
		# so weight it by the incoming threat rather than by body count alone.
		if _is_resist_buff(card_def):
			var threat: float = 0.0
			for foe: TCGCardInstance in board_state.get_all_creatures(not own_side):
				if foe != null and foe.is_alive():
					threat += float(foe.get_effective_attack())
			bonus += threat * RESIST_PER_ENEMY_DAMAGE
		return bonus

	# Damage / heal: value the total previewed amount. Over-heal is already trimmed out by the
	# preview, so a heal cast on a full-health board correctly scores near zero.
	var per_point: float = HEAL_PER_POINT if is_heal else DAMAGE_PER_POINT
	if total_amount <= 0:
		return NO_TARGET_PENALTY
	return float(total_amount) * per_point

## True when this special's SPECIAL_PREVIEW buff list is a damage-resistance percentage rather than
## a flat stat — the family whose value depends on incoming damage, not on board size.
static func _is_resist_buff(card_def: CardDefinition) -> bool:
	var profile: Dictionary = SpecialResolver.SPECIAL_PREVIEW.get(card_def.id, {})
	for b: Dictionary in profile.get("buffs", []) as Array:
		if String(b.get("stat", "")) == "resist":
			return true
	return false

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
