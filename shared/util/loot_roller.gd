## LootRoller — stateless random loot resolution helpers.
## All randomness for loot goes through these functions for testability.
class_name LootRoller
extends Node

## Returns true with the given probability (default 50% card drop gate).
static func roll_loot_gate(chance: float = 0.5) -> bool:
	return randf() < chance

## Selects a CardDefinition from candidates using a weight dictionary.
## weights: Dictionary mapping CardDefinition → float weight value.
## Returns null if candidates is empty.
static func roll_card_from_pool(
	candidates: Array[CardDefinition],
	weights: Dictionary
) -> CardDefinition:
	if candidates.is_empty():
		push_warning("LootRoller.roll_card_from_pool: empty candidate pool")
		return null
	var total_weight: float = 0.0
	for card: CardDefinition in candidates:
		total_weight += float(weights.get(card, 1.0))
	if total_weight <= 0.0:
		push_warning("LootRoller.roll_card_from_pool: total weight is zero, returning first card")
		return candidates[0]
	var roll: float = randf() * total_weight
	var accumulated: float = 0.0
	for card: CardDefinition in candidates:
		accumulated += float(weights.get(card, 1.0))
		if roll <= accumulated:
			return card
	return candidates[candidates.size() - 1]

## Returns a Rarity based on encounter difficulty (1–4).
## Higher difficulty tiers skew toward rarer drops.
static func roll_datashard_rarity(difficulty_tier: int) -> Constants.Rarity:
	# Weight tables per difficulty tier: [COMMON, ODD, RARE, EXOTIC]
	const WEIGHTS: Array = [
		[70, 25, 5, 0],   # tier 1
		[50, 35, 14, 1],  # tier 2
		[30, 40, 25, 5],  # tier 3
		[15, 35, 35, 15], # tier 4
	]
	var tier_idx: int = clamp(difficulty_tier - 1, 0, 3)
	var w: Array = WEIGHTS[tier_idx]
	var total: int = w[0] + w[1] + w[2] + w[3]
	var roll: int = randi() % total
	if roll < w[0]:
		return Constants.Rarity.COMMON
	elif roll < w[0] + w[1]:
		return Constants.Rarity.ODD
	elif roll < w[0] + w[1] + w[2]:
		return Constants.Rarity.RARE
	else:
		return Constants.Rarity.EXOTIC
