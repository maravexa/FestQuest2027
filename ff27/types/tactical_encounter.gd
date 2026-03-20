## TacticalEncounter — defines an FF27 grid battle: map, enemies, and rewards.
class_name TacticalEncounter
extends Resource

@export_group("Identity")
@export var encounter_id: StringName = &""
@export var encounter_name: String = ""

@export_group("Map")
## Grid size as Vector2i(columns, rows). Valid: 8×8 to 12×12.
@export var grid_size: Vector2i = Vector2i(8, 8)
## Array of TerrainType resources defining tile properties.
@export var terrain_layout: Array[Resource] = []

@export_group("Enemies")
## Array of TacticalUnit resources spawned at encounter start.
@export var enemy_units: Array[Resource] = []
@export var difficulty_tier: int = 1

@export_group("Rewards")
## Immediate resource drops (Array of {resource_id: StringName, quantity: int}).
@export var resource_drops: Array = []
## Datashard rarity range for deferred drops.
@export var datashard_count: int = 1
@export var datashard_min_rarity: Constants.Rarity = Constants.Rarity.COMMON
