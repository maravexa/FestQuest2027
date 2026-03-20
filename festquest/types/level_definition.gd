## LevelDefinition — the stat boosts and new abilities awarded when a level is reached.
## Levels are gained only on boss defeat.
class_name LevelDefinition
extends Resource

@export_group("Identity")
@export var level_number: int = 1

@export_group("Stat Boosts")
@export var hp_boost: int = 15
@export var attack_boost: int = 3
@export var defense_boost: int = 2
@export var speed_boost: int = 1

@export_group("Abilities")
## One new ability per party member, keyed by faction id.
## Dictionary: GuildFaction int → JRPGAbility
@export var new_abilities: Dictionary = {}
