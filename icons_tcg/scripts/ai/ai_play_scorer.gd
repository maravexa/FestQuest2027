## AIPlayScorer — per-turn action scoring for AI decision-making.
## Each possible action gets a score based on card value, personality weights,
## and type effectiveness.
class_name AIPlayScorer
extends RefCounted

## Scores all available actions and returns them sorted by score descending.
## Each entry: {action: String, card: TCGCardInstance, target: TCGCardInstance, score: float}
static func score_all_actions(
	board_state: TCGBoardState,
	hand: Array[TCGCardInstance],
	mode: Constants.AIPersonalityMode,
	tier: int
) -> Array[Dictionary]:
	var actions: Array[Dictionary] = []

	var own_board_vec: Vector3 = TypeVectorMath.normalize(board_state.get_board_type_vector(false))
	var opp_board_vec: Vector3 = TypeVectorMath.normalize(board_state.get_board_type_vector(true))

	# Score playing each card from hand.
	for card: TCGCardInstance in hand:
		var base_score: float = AIEvaluator.evaluate_card_value(card, board_state, mode)
		# Type effectiveness bonus: how well does this card's type fare against opponent board?
		var type_bonus: float = _compute_type_bonus(card, opp_board_vec, mode)
		var total: float = base_score + type_bonus
		actions.append({
			"action": "play_card",
			"card": card,
			"target": null,
			"score": total,
		})

	# Score attack actions for cards on the AI's board.
	var ai_board: Array[TCGCardInstance] = board_state.get_board(false)
	var player_board: Array[TCGCardInstance] = board_state.get_board(true)
	for attacker: TCGCardInstance in ai_board:
		for defender: TCGCardInstance in player_board:
			var attack_score: float = _score_attack(attacker, defender, mode)
			actions.append({
				"action": "attack",
				"card": attacker,
				"target": defender,
				"score": attack_score,
			})

	# Always include end_turn as a fallback with low score.
	actions.append({
		"action": "end_turn",
		"card": null,
		"target": null,
		"score": -1.0,
	})

	# Sort by score descending.
	actions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["score"] > b["score"])

	# At lower tiers, introduce randomness by occasionally swapping top choices.
	if tier <= 2 and actions.size() >= 2:
		var degrade_chance: float = 0.3 if tier == 1 else 0.2
		if randf() < degrade_chance:
			# Swap first and second action.
			var temp: Dictionary = actions[0]
			var swap_idx: int = mini(randi() % 3 + 1, actions.size() - 1)
			actions[0] = actions[swap_idx]
			actions[swap_idx] = temp

	return actions

## Computes a type bonus based on how the card's living type interacts with the enemy board.
static func _compute_type_bonus(
	card: TCGCardInstance,
	opponent_board_vec: Vector3,
	mode: Constants.AIPersonalityMode
) -> float:
	# Use heal effectiveness to gauge type advantage.
	var heal_row: Vector3 = Constants.HealEffMatrix["heal"]
	var type_vec: Vector3 = Vector3.ZERO
	match card.definition.living_type:
		Constants.LivingType.LIVING:
			type_vec = Vector3(1, 0, 0)
		Constants.LivingType.UNDEAD:
			type_vec = Vector3(0, 1, 0)
		Constants.LivingType.MECH:
			type_vec = Vector3(0, 0, 1)

	# Dot product against opponent composition for type-based decisions.
	var effectiveness: float = TypeVectorMath.dot_product(type_vec, opponent_board_vec)

	# Personality mode weight modifier.
	var weight: float = 1.0
	match mode:
		Constants.AIPersonalityMode.ALL_IN:
			weight = 1.5  # Aggressive value on type advantage.
		Constants.AIPersonalityMode.DEFENSIVE:
			weight = 0.5  # Less concerned with opponent types.
		Constants.AIPersonalityMode.CONTROL:
			weight = 1.2
		Constants.AIPersonalityMode.ATTRITION:
			weight = 1.0
		Constants.AIPersonalityMode.COUNTERSTEAL:
			weight = 0.8

	return effectiveness * weight

## Scores an attack action based on personality preferences.
static func _score_attack(
	attacker: TCGCardInstance,
	defender: TCGCardInstance,
	mode: Constants.AIPersonalityMode
) -> float:
	var raw_damage: int = maxi(attacker.current_attack - defender.current_defense, 0)
	var can_kill: bool = raw_damage >= defender.current_hp
	var base: float = float(raw_damage) * 1.5

	if can_kill:
		base += 10.0  # Big bonus for lethal attacks.

	match mode:
		Constants.AIPersonalityMode.ALL_IN:
			# Always want to attack.
			base *= 2.0
		Constants.AIPersonalityMode.DEFENSIVE:
			# Only attack if advantageous — penalize attacks where attacker could die on counterattack.
			if attacker.current_hp <= defender.current_attack:
				base *= 0.3
		Constants.AIPersonalityMode.CONTROL:
			# Prefer killing threats.
			if can_kill:
				base *= 1.5
			else:
				base *= 0.7
		Constants.AIPersonalityMode.ATTRITION:
			# Prefer chip damage over risky trades.
			base *= 0.8
		Constants.AIPersonalityMode.COUNTERSTEAL:
			# Prefer not killing targets (want to steal them instead).
			if can_kill:
				base *= 0.3
			else:
				base *= 1.2

	return base
