## EncounterTable — defines the pool of common enemies in a zone for random battles.
class_name EncounterTable
extends Resource

@export_group("Identity")
@export var table_id: StringName = &""
@export var zone_id: StringName = &""

@export_group("Entries")
## Array of Dictionaries: {creature_tag: StringName, weight: float, level: int}
@export var entries: Array = []

@export_group("Rewards")
## Doubloon range awarded per battle [min, max].
@export var doubloon_range: Vector2i = Vector2i(5, 15)
