## AIMulligan — opening hand evaluation per personality mode.
## Aware of summoning sickness, spawn costs, and card class.
class_name AIMulligan
extends RefCounted

## Evaluates the opening hand and returns indices of cards to KEEP.
## mode: active AI personality mode.
## tier: difficulty tier 1-4.
static func evaluate_hand(
	hand: Array[TCGCardInstance],
	mode: Constants.AIPersonalityMode,
	tier: int
) -> Array[int]:
	var scored: Array[Dictionary] = []
	for i: int in range(hand.size()):
		var score: float = _score_card_for_mulligan(hand[i], mode)
		scored.append({"index": i, "score": score})

	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["score"] > b["score"])

	# Keep top cards. At lower tiers, keep fewer (more random).
	var keep_count: int = mini(hand.size(), 3 + tier)  # tier 1 = keep 4, tier 4 = keep 7
	keep_count = mini(keep_count, hand.size())

	var kept: Array[int] = []
	for i: int in range(keep_count):
		kept.append(scored[i]["index"])
	return kept

## Scores a single card for mulligan evaluation based on personality mode.
## Now considers spawn cost and summoning sickness.
static func _score_card_for_mulligan(card: TCGCardInstance, mode: Constants.AIPersonalityMode) -> float:
	var base: float = 0.0

	match mode:
		Constants.AIPersonalityMode.ALL_IN:
			# Keep cheap minions for fast aggro. Penalize Icons (slow to activate).
			base = float(card.current_attack) * 2.0 - float(card.current_hp) * 0.3
		Constants.AIPersonalityMode.DEFENSIVE:
			# Keep high-health defenders.
			base = float(card.current_defense + card.current_hp) * 1.5
		Constants.AIPersonalityMode.CONTROL:
			# Prefer Icons (high value), tolerate sickness.
			base = float(card.current_attack + card.current_defense * 2 + card.current_hp) / 3.0
		Constants.AIPersonalityMode.ATTRITION:
			# Balanced curve — favor mid-range stats.
			var total: float = float(card.current_attack + card.current_defense + card.current_hp)
			base = total / 3.0
		Constants.AIPersonalityMode.COUNTERSTEAL:
			# Keep utility cards, low-attack is fine. Penalize expensive spawns.
			base = float(card.current_defense + card.current_hp) * 1.0 - float(card.current_attack) * 0.5
		_:
			base = float(card.current_attack + card.current_defense + card.current_hp) / 3.0

	# Spawn cost awareness: cheap cards are better for opening
	var spawn_cost: int = card.get_spawn_cost()
	if spawn_cost <= 1:
		base += 2.0  # Cheap minions are great openers
	elif spawn_cost >= 3:
		base -= 1.0  # Icons cost all spawn points for one turn

	# Card class awareness
	match card.definition.card_class:
		Constants.CardClass.ICON:
			# Icons have 2-turn sickness, penalize in aggressive modes
			if mode == Constants.AIPersonalityMode.ALL_IN:
				base -= 3.0
			elif mode == Constants.AIPersonalityMode.CONTROL:
				base += 2.0  # Control wants Icons
		Constants.CardClass.GEAR:
			# Gear needs creatures first — less useful in opening
			base -= 1.5
		Constants.CardClass.SPECIAL:
			# Specials are situational — slight penalty in opening
			base -= 1.0

	return base
