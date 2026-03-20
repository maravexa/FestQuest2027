## FQLootResolverPipeline — FestQuest-specific loot pipeline.
## Extends the shared LootRoller logic for JRPG battle rewards.
## All card acquisition goes through CardCollectionMgr.add_card() (invariant #4).
class_name FQLootResolverPipeline
extends Node

## Base doubloon range per enemy in common battles.
const DOUBLOONS_PER_ENEMY_MIN: int = 5
const DOUBLOONS_PER_ENEMY_MAX: int = 15

## Boss doubloon multiplier.
const BOSS_DOUBLOON_MULTIPLIER: int = 3

## Rare card drop chance from rare pool.
const RARE_CHANCE: float = 0.05


## Resolves all loot from a battle.
## encounter_data: {is_boss: bool, creature_tags: Array, enemy_count: int, zone_id: StringName}
## season_filter: e.g. [Constants.Season.S25]
## Returns {doubloons_earned: int, card_dropped: CardDefinition or null}
static func resolve_battle_loot(encounter_data: Dictionary, season_filter: Array) -> Dictionary:
	var result: Dictionary = {"doubloons_earned": 0, "card_dropped": null}
	var is_boss: bool = encounter_data.get("is_boss", false)
	var enemy_count: int = int(encounter_data.get("enemy_count", 1))
	var creature_tags: Array = encounter_data.get("creature_tags", [])

	# Step 1: Doubloons — always awarded
	var doubloon_total: int = 0
	for i: int in range(enemy_count):
		doubloon_total += randi_range(DOUBLOONS_PER_ENEMY_MIN, DOUBLOONS_PER_ENEMY_MAX)
	if is_boss:
		doubloon_total *= BOSS_DOUBLOON_MULTIPLIER
	CurrencyMgr.add_doubloons(doubloon_total)
	result["doubloons_earned"] = doubloon_total

	# Step 2: Card loot gate — 50% for common, 100% for boss
	var gate_chance: float = 1.0 if is_boss else 0.5
	if not LootRoller.roll_loot_gate(gate_chance):
		return result

	# Step 3: Determine which card drops
	var card: CardDefinition = null

	# Rare chance (~5%) from the rare pool
	if randf() < RARE_CHANCE:
		var rare_pool: Array[CardDefinition] = CardDatabase.query(season_filter, [Constants.Rarity.RARE])
		if rare_pool.size() > 0:
			card = rare_pool[randi() % rare_pool.size()]

	# Normal: pick from creature-matched common/odd pool
	if card == null:
		var candidates: Array[CardDefinition] = []
		for tag: StringName in creature_tags:
			var tag_cards: Array[CardDefinition] = CardDatabase.query(season_filter, [Constants.Rarity.COMMON, Constants.Rarity.ODD], tag)
			candidates.append_array(tag_cards)
		if candidates.size() > 0:
			card = LootRoller.roll_card_from_pool(candidates, {})

	# Step 4: Award the card
	if card != null:
		CardCollectionMgr.add_card(card.id, "jrpg_battle")
		result["card_dropped"] = card

	return result
