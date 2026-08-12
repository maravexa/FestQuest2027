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

## Returned when a non-targeted special would affect nothing at all — an AoE with no enemies on the
## board, a buff with no allies, a heal on an undamaged side. It doubles as the "unplayable"
## sentinel: _score_special drops such a special from the plan entirely rather than merely ranking
## it last, because a penalty is only a preference and the personalities with a large enough
## special bonus (CONTROL +3, COUNTERSTEAL +4) simply outbid it and burned the card on an empty board.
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
## Per body a whole-side special touches when its outcome carries NO previewable number — the
## stun / dispel / recall / resurrect family, which is deliberately absent from
## SpecialResolver.SPECIAL_PREVIEW because there is no damage or heal figure to show the player.
## Without this they scored NO_TARGET_PENALTY against a full board and the AI refused to cast them.
const UNPREVIEWABLE_PER_BODY: float = 1.5

# ---------------------------------------------------------------------------
# Single-target special valuation (see _pick_single_target)
# ---------------------------------------------------------------------------

## Added when the previewed damage would finish the chosen target outright (through its shield).
const SINGLE_TARGET_KILL_BONUS: float = 4.0
## Weight on the candidate's threat score when comparing otherwise-equal targets. Deliberately small
## against DAMAGE_PER_POINT so a lethal or high-damage hit still outranks "the scariest body".
const THREAT_TIEBREAK_WEIGHT: float = 0.15

# ---------------------------------------------------------------------------
# Execution quality by difficulty tier
# ---------------------------------------------------------------------------

## An action scored below this is dropped from the plan rather than played. The apply loop in
## TCGMatchManager executes every action it is handed and specials cost no spawn points, so without
## this cut every "don't play this" penalty the scorers compute — NO_TARGET_PENALTY, the -10 for an
## empty source graveyard, the -10 for a single-target special with nothing to aim at — only ever
## reordered the plan and the card was played anyway. 0.0 is the natural line: every action that
## does something lands positive, and only the penalised ones fall through it.
const MIN_ACTION_SCORE: float = 0.0

## Chance, per play phase and by difficulty tier (index = tier - 1), that the AI swaps its
## best-scoring action for one of the next three. This is the ladder's primary lever: it degrades
## EXECUTION, not strategy, which is what the tier is documented to control. Tier 4 never degrades.
const DEGRADE_CHANCE: PackedFloat32Array = [0.35, 0.20, 0.08, 0.0]

## From this tier upward the AI evaluates single-target specials properly (see _pick_single_target).
## Below it the pick stays naive — the leftmost valid body — which is a readable, exploitable tell
## and exactly the kind of execution gap a low tier is meant to have.
const SMART_SPECIAL_TARGET_TIER: int = 3

## Scores all play-phase actions and returns them sorted by priority.
## Each entry: {type: String, card: TCGCardInstance, card_index: int,
##              target: TCGCardInstance, row: Constants.BoardRow, slot: int, score: float}
##
## `side` is the seat being scored for: `false` (the default) is the opponent seat, the only seat
## a single-player match runs the AI on. `true` scores for the player seat, which is what an
## AI-vs-AI match needs (tools/tcg_sim/). Everything downstream reads the side off the card being
## scored, so nothing here has to be told twice.
##
## `rng` is the calling seat's own generator (AIController.rng). This function runs on a JobSystem
## worker thread, so it must never touch the engine's global RNG — see AIController.rng. It is
## optional only for callers with no controller; every in-engine call passes one.
##
## Actions scoring below MIN_ACTION_SCORE are dropped, not merely deprioritised: the returned plan
## is executed verbatim by TCGMatchManager, so this is the only place a card can be held back.
static func score_play_actions(
	board_state: TCGBoardState,
	hand: Array[TCGCardInstance],
	spawn_points: int,
	specials_played: int,
	mode: Constants.AIPersonalityMode,
	tier: int,
	_side: bool = false,
	rng: RandomNumberGenerator = null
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
					var action: Dictionary = _score_special(card, i, board_state, mode, tier)
					if not action.is_empty():
						actions.append(action)

	# Drop everything the scorers judged not worth playing. Holding a card for a turn where it does
	# something is a real option, and this is where the AI exercises it.
	var playable: Array[Dictionary] = []
	for action: Dictionary in actions:
		if float(action["score"]) >= MIN_ACTION_SCORE:
			playable.append(action)
	actions = playable

	# Sort by score descending
	actions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["score"] > b["score"])

	# Execution quality by tier: sometimes lead with a worse action than the one on top. The swap
	# stays inside the playable set, so a degraded tier misplays its priorities without ever being
	# pushed into a card it scored as useless.
	var degrade_chance: float = DEGRADE_CHANCE[clampi(tier, 1, DEGRADE_CHANCE.size()) - 1]
	if degrade_chance > 0.0 and actions.size() >= 2:
		var roll: float = rng.randf() if rng != null else randf()
		if roll < degrade_chance:
			var draw: int = rng.randi() if rng != null else randi()
			var swap_idx: int = mini(draw % 3 + 1, actions.size() - 1)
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

## Scores playing a special card. `tier` gates the quality of the single-target pick only
## (see SMART_SPECIAL_TARGET_TIER); the valuation itself is the same at every tier.
static func _score_special(
	card: TCGCardInstance,
	hand_index: int,
	board_state: TCGBoardState,
	mode: Constants.AIPersonalityMode,
	tier: int = 4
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

	# Graveyard-source specials are unplayable if no valid creature exists in the source graveyard:
	# the resolver would raise nothing and the card would be burned for a guaranteed no-op. This is
	# a hard skip rather than a penalty because a penalty is only a preference — a personality with
	# a big enough special bonus (COUNTERSTEAL's flat +4 plus its +3 swarm bonus) simply outbid it.
	if not SpecialResolver.graveyard_has_valid_source(card.definition, board_state, own_side):
		return {}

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
		var board_bonus: float = _board_value_bonus(card.definition, board_state, own_side)
		if board_bonus <= NO_TARGET_PENALTY:
			return {}  # Affects nothing on this board — unplayable, not merely unattractive.
		score += board_bonus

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
			# Nothing legal to aim at — the resolver's `if target:` arms would do nothing at all,
			# so this is unplayable rather than merely unattractive (see the graveyard skip above).
			return {}
		else:
			best_target = candidates[0]  # Fallback: the leftmost valid body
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
			# Single-target specials: evaluate the board instead of firing at whoever stands in
			# slot 0. Gated by tier — a low-tier AI keeps the naive, readable pick.
			elif target_type in [Constants.SpecialTarget.SINGLE_ENEMY, Constants.SpecialTarget.SINGLE_ALLY] \
					and tier >= SMART_SPECIAL_TARGET_TIER:
				var pick: Dictionary = _pick_single_target(
					card.definition, candidates, board_state, own_side,
					target_type == Constants.SpecialTarget.SINGLE_ENEMY
				)
				best_target = pick["target"]
				score += float(pick["bonus"])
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

## Picks the body a SINGLE_ENEMY / SINGLE_ALLY special should be aimed at, and returns how much
## that pick is worth on top of the flat base score:
##   {"target": TCGCardInstance, "bonus": float}
##
## Built on the same non-destructive SpecialResolver.get_special_preview() the hover UI and the
## whole-side valuation use, so the AI aims at exactly what the player is shown a card will do.
## Damage and healing are valued per point on the shared scale; a hit that finishes the target
## through its shield takes SINGLE_TARGET_KILL_BONUS on top. Specials whose outcome carries no
## previewable number (single-target stuns, dispels, steals) fall back to threat, which is the
## right read for that family anyway — stun the scariest body.
##
## Enemy picks are additionally discounted by AIEvaluator.evaluate_element_target_priority: a
## creature already carrying lethal burn/poison stacks will die to ticks, so spending the turn's one
## special on it buys nothing.
static func _pick_single_target(
	card_def: CardDefinition,
	candidates: Array[TCGCardInstance],
	board_state: TCGBoardState,
	own_side: bool,
	hostile: bool
) -> Dictionary:
	var best: TCGCardInstance = candidates[0]
	var best_rank: float = -INF
	var best_bonus: float = 0.0

	for candidate: TCGCardInstance in candidates:
		var preview: Array[Dictionary] = SpecialResolver.get_special_preview(
			card_def, candidate, board_state, own_side
		)
		var bonus: float = 0.0
		for entry: Dictionary in preview:
			if entry.get("face", false) or entry.get("creature") != candidate:
				continue
			if entry.get("is_buff", false):
				bonus += BUFF_PER_BODY
				continue
			var amount: int = int(entry.get("amount", 0))
			if entry.get("is_heal", false):
				bonus += float(amount) * HEAL_PER_POINT
			else:
				bonus += float(amount) * DAMAGE_PER_POINT
				if amount >= candidate.current_hp + candidate.current_shield:
					bonus += SINGLE_TARGET_KILL_BONUS

		# Ranking is the payoff plus a small board-reading tie-break, so two targets a card treats
		# identically are separated by what removing (or saving) them is worth.
		var rank: float = bonus
		if hostile:
			rank += AIEvaluator.calculate_threat_score(candidate) * THREAT_TIEBREAK_WEIGHT
			rank += AIEvaluator.evaluate_element_target_priority(candidate)
		else:
			# Allies: the most damaged body gains the most from a heal or a shield.
			rank += float(candidate.max_hp - candidate.current_hp) * THREAT_TIEBREAK_WEIGHT

		if rank > best_rank:
			best_rank = rank
			best = candidate
			best_bonus = bonus

	return {"target": best, "bonus": best_bonus}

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
##
## SPECIAL_PREVIEW is a UI mirror of the resolver's numbers, and whole families are deliberately
## absent from it because they have no number to show: board-wide stuns (Showstopper, Mass Yawn),
## dispels (Mass Dispel) and the steal/resurrect specials. Valuing those off the same table read
## them as "affects nothing" and handed them NO_TARGET_PENALTY against a full enemy board, so the AI
## systematically refused to cast them. They are therefore valued structurally — by the bodies the
## resolver's own targeting set says they touch — and only cards the table actually describes take
## the numeric path below.
static func _board_value_bonus(
	card_def: CardDefinition,
	board_state: TCGBoardState,
	own_side: bool
) -> float:
	if not SpecialResolver.SPECIAL_PREVIEW.has(card_def.id):
		return _unpreviewable_board_value(card_def, board_state, own_side)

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

## Value of a whole-side special the preview table carries no numbers for: worth what it lands on.
## get_targeting_preview() is the resolver's own affected-set query — the same one the hover tracers
## are drawn from — and it already excludes dead and untargetable bodies, so counting it is a
## faithful "how many creatures does this actually touch" without inventing a damage figure.
static func _unpreviewable_board_value(
	card_def: CardDefinition,
	board_state: TCGBoardState,
	own_side: bool
) -> float:
	var affected: Array[Dictionary] = SpecialResolver.get_targeting_preview(
		card_def, null, board_state, own_side
	)
	var bodies: int = 0
	for entry: Dictionary in affected:
		if not entry.get("face", false):
			bodies += 1
	if bodies == 0:
		return NO_TARGET_PENALTY
	return float(bodies) * UNPREVIEWABLE_PER_BODY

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
