## LevelDefinition — stat boosts and a new ability for a specific party member at a level.
## Levels are gained only on boss defeat. Each member gets one LevelDefinition per level.
class_name LevelDefinition
extends Resource

@export_group("Identity")
@export var level: int = 2
@export var member_id: StringName = &""

@export_group("Stat Boosts")
## Keys: "hp", "mp", "attack", "defense", "speed" → int values.
@export var stat_boosts: Dictionary = {}

@export_group("Ability")
## The new ability unlocked at this level (one per level-up).
@export var new_ability: JRPGAbility = null
