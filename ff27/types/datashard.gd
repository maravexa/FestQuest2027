## Datashard — a sealed loot container earned from FF27 battles.
## The contains_card flag is sealed at DROP time (invariant #5).
## The specific card is resolved at OPEN time.
class_name Datashard
extends Resource

@export_group("Identity")
@export var shard_id: StringName = &""
@export var rarity: Constants.Rarity = Constants.Rarity.COMMON

@export_group("Contents (sealed at drop time)")
## Whether this shard contains a card. Set at drop, never changed.
@export var contains_card: bool = false
## If set, the specific card to deliver at open time (bracket exotic flow).
## Takes priority over card_creature_tag when non-empty.
@export var pre_assigned_card_id: StringName = &""
## The creature_tag to use when resolving the card at open time (pool-based resolution).
@export var card_creature_tag: StringName = &""
## Seasons valid for card resolution.
@export var card_seasons: Array = []
## Number of non-card items in this shard.
@export var item_count: int = 1

@export_group("Source")
## "battle" or "shop". Exotic datashards must always be "bracket".
@export var source: String = "battle"
@export var bracket_id: StringName = &""

## Returns true if the player's decryption level is high enough to open this shard.
func can_open(decryption_level: int) -> bool:
	return rarity <= decryption_level - 1
