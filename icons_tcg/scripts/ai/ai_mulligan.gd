## AIMulligan — opening hand evaluation per personality mode.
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
	# Score each card, then keep the best ones.
	var scored: Array[Dictionary] = []
	for i: int in range(hand.size()):
		var score: float = _score_card_for_mulligan(hand[i], mode)
		scored.append({"index": i, "score": score})

	# Sort by score descending.
	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["score"] > b["score"])

	# Keep top cards. At lower tiers, keep fewer (more random).
	var keep_count: int = mini(hand.size(), 3 + tier)  # tier 1 = keep 4, tier 4 = keep 7
	keep_count = mini(keep_count, hand.size())

	var kept: Array[int] = []
	for i: int in range(keep_count):
		kept.append(scored[i]["index"])
	return kept

## Scores a single card for mulligan evaluation based on personality mode.
static func _score_card_for_mulligan(card: TCGCardInstance, mode: Constants.AIPersonalityMode) -> float:
	match mode:
		Constants.AIPersonalityMode.ALL_IN:
			# Keep lowest-cost attackers (high attack, low hp = aggressive).
			return float(card.current_attack) * 2.0 - float(card.current_hp) * 0.3
		Constants.AIPersonalityMode.DEFENSIVE:
			# Keep high-health defenders.
			return float(card.current_defense + card.current_hp) * 1.5
		Constants.AIPersonalityMode.CONTROL:
			# Keep balanced stats (prefer defense slightly).
			return float(card.current_attack + card.current_defense * 2 + card.current_hp) / 3.0
		Constants.AIPersonalityMode.ATTRITION:
			# Keep balanced curve — favor mid-range stats.
			var total: float = float(card.current_attack + card.current_defense + card.current_hp)
			return total / 3.0
		Constants.AIPersonalityMode.COUNTERSTEAL:
			# Keep steal/copy/redirect cards — approximate by favoring low-attack utility.
			return float(card.current_defense + card.current_hp) * 1.0 - float(card.current_attack) * 0.5
		_:
			return float(card.current_attack + card.current_defense + card.current_hp) / 3.0
