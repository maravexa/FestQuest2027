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

	# Keep the top cards; everything below the line is shuffled back and redrawn. The count is the
	# tier ladder's second real lever, and it runs DOWNWARD: a redraw trades a card this scorer has
	# ranked below everything else in hand for an unseen card of average deck quality, so shaping the
	# opening hand harder is the stronger play. Tier 1 therefore plays what it was dealt and tier 4
	# re-rolls three cards through its personality's mull_* weights.
	#
	# The count must be expressed against the OPENING HAND, not a literal: it is the DISCARD side of
	# the ladder (0/1/2/3 across tiers 1-4) that is tuned, so it is derived from
	# Constants.TCG_OPENING_HAND_SIZE and follows that constant when it moves. A hard-coded keep
	# count above the opening hand size makes the upper tiers keep everything and kills all 20
	# mull_* weights in AIPersonalityProfile, which is exactly what the previous 3 + tier did.
	var keep_count: int = mini(hand.size(), maxi(1, Constants.TCG_OPENING_HAND_SIZE - (tier - 1)))

	var kept: Array[int] = []
	for i: int in range(keep_count):
		kept.append(scored[i]["index"])
	return kept

## Scores a single card for mulligan evaluation. Per-mode stat weights and the
## ICON adjustment come from the AIPersonalityProfile registry; the
## spawn-cost and card-class adjustments below are mode-independent.
static func _score_card_for_mulligan(card: TCGCardInstance, mode: Constants.AIPersonalityMode) -> float:
	var profile: AIPersonalityProfile = AIPersonalityProfile.for_mode(mode)
	var base: float = float(card.current_attack) * profile.mull_attack_weight \
		+ float(card.current_defense) * profile.mull_defense_weight \
		+ float(card.current_hp) * profile.mull_hp_weight

	# Spawn cost awareness: cheap cards are better for opening. Gated to bodies — Gear and Specials
	# also cost points now, but their own class adjustments below already price them, and their
	# 0-2 range would otherwise collect the "cheap minion" opener bonus meant for a turn-one body.
	var spawn_cost: int = card.get_spawn_cost()
	var is_body: bool = card.definition.card_class in [Constants.CardClass.ICON, Constants.CardClass.MINION]
	if is_body and spawn_cost <= 1:
		base += 2.0  # Cheap minions are great openers
	elif spawn_cost >= Constants.SPAWN_COST_ICON:
		base -= 1.0  # Icons are the most expensive body in the game

	# Card class awareness
	match card.definition.card_class:
		Constants.CardClass.ICON:
			# Icons cost a full turn of spawn points — aggressive modes penalize, control rewards
			base += profile.mull_icon_adjust
		Constants.CardClass.GEAR:
			# Gear needs creatures first — less useful in opening
			base -= 1.5
		Constants.CardClass.SPECIAL:
			# Specials are situational — slight penalty in opening
			base -= 1.0

	return base
