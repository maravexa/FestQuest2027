## BossEncounter — defines a zone boss battle in FestQuest.
## Defeating a boss grants a level-up and unlocks the next zone.
class_name BossEncounter
extends Resource

@export_group("Identity")
@export var boss_id: StringName = &""
@export var boss_name: String = ""
@export var zone_id: StringName = &""

@export_group("Stats")
@export var hp: int = 500
@export var attack: int = 25
@export var defense: int = 15
@export var living_type: Constants.LivingType = Constants.LivingType.LIVING
@export var level: int = 1

@export_group("Abilities")
@export var abilities: Array[Resource] = []

@export_group("Rewards")
## Card id always dropped from this boss (in addition to loot roll).
@export var guaranteed_card_id: StringName = &""
@export var doubloon_reward: int = 100
