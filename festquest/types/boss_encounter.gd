## BossEncounter — defines a zone boss battle in FestQuest.
## Defeating a boss grants a level-up and unlocks the next zone.
class_name BossEncounter
extends Resource

@export_group("Identity")
@export var boss_id: StringName = &""
@export var boss_name: String = ""
@export var living_type: Constants.LivingType = Constants.LivingType.LIVING

@export_group("Stats")
@export var hp: int = 500
@export var attack: int = 25
@export var defense: int = 15
@export var speed: int = 10

@export_group("Abilities")
@export var abilities: Array[JRPGAbility] = []

@export_group("Minions")
## Optional support enemies that spawn with the boss.
## Array of Dictionaries with same schema as EncounterTable minion_pool entries.
@export var minions: Array[Dictionary] = []

@export_group("Dialogue")
@export var dialogue_intro: Array[String] = []
@export var dialogue_defeat: Array[String] = []

@export_group("Art")
@export var sprite_battle: Texture2D = null

@export_group("Rewards")
@export var doubloon_reward: int = 100
## Card id always dropped from this boss (in addition to loot roll).
@export var guaranteed_card_id: StringName = &""
