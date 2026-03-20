## CardDefinition — data schema for a single collectible card.
## All card data is authored as .tres instances of this resource.
class_name CardDefinition
extends Resource

@export_group("Identity")
## Unique card identifier. Use StringName for fast comparisons.
@export var id: StringName = &""
@export var card_name: String = ""
@export var season: Constants.Season = Constants.Season.S25
@export var rarity: Constants.Rarity = Constants.Rarity.COMMON
@export var living_type: Constants.LivingType = Constants.LivingType.LIVING
@export var element: Constants.ElementType = Constants.ElementType.VOID
@export var faction: Constants.GuildFaction = Constants.GuildFaction.NEUTRAL

@export_group("Tags")
## Tag identifying the creature archetype (used for loot pool matching).
@export var creature_tag: StringName = &""
## Source that unlocks this card (bracket id, shop id, etc.).
@export var unlock_source: StringName = &""

@export_group("Stats")
@export var attack: int = 0
@export var defense: int = 0
@export var hp: int = 0

@export_group("Gameplay")
## Gear slot definitions — typed as Array of Resource for editor compatibility.
@export var gear_slots: Array = []
## Ability resources attached to this card.
@export var abilities: Array = []

@export_group("Art")
@export var art_battle: Texture2D = null
@export var art_thumbnail: Texture2D = null

# ---------------------------------------------------------------------------
# Helper methods
# ---------------------------------------------------------------------------

## Returns true if this card's rarity is EXOTIC.
func is_exotic() -> bool:
	return rarity == Constants.Rarity.EXOTIC

## Returns true if this card's season is contained in the given filter array.
func matches_season_filter(seasons: Array) -> bool:
	return season in seasons
