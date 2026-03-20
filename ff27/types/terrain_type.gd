## TerrainType — defines the properties of a tile on the FF27 tactical grid.
class_name TerrainType
extends Resource

enum Terrain { OPEN, ELEVATED, BLOCKED, HAZARD }

@export_group("Identity")
@export var terrain_id: StringName = &""
@export var terrain: Terrain = Terrain.OPEN

@export_group("Combat Modifiers")
## Defense bonus granted to units standing on this tile.
@export var defense_bonus: int = 0
## Range bonus for ranged abilities used from this tile.
@export var range_bonus: int = 0
## Damage dealt to units ending their turn here. 0 = safe.
@export var hazard_damage: int = 0

@export_group("Movement")
## Whether this tile can be entered by units.
@export var passable: bool = true
## Movement cost to enter this tile (default 1).
@export var move_cost: int = 1
