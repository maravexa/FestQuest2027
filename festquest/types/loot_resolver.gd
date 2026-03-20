## LootResolver (FestQuest) — resolves the two-roll loot from common battles.
## Roll 1: 50% gate (LootRoller.roll_loot_gate). Roll 2: creature-matched card pool.
class_name FQLootResolver
extends Resource

@export_group("Configuration")
## The creature_tag to use for pool matching.
@export var creature_tag: StringName = &""
## Seasons available for the loot pool.
@export var seasons: Array = [Constants.Season.S25]
## Weight overrides per card_id. Missing cards default to weight 1.0.
@export var weight_overrides: Dictionary = {}

## Resolves loot for a battle. Returns a CardDefinition or null (gate fail / no pool).
func resolve(card_db: Node) -> CardDefinition:
	if not LootRoller.roll_loot_gate():
		return null
	var pool: Array[CardDefinition] = card_db.get_cards_by_creature(creature_tag)
	if pool.is_empty():
		return null
	return LootRoller.roll_card_from_pool(pool, weight_overrides)
