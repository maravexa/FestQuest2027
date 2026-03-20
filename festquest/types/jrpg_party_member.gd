## JRPGPartyMember — one of the 5 static party members in FestQuest.
## One per guild: Legate, Mage, Trashfighter, Bard, Gourmet.
class_name JRPGPartyMember
extends Resource

@export_group("Identity")
@export var member_id: StringName = &""
@export var member_name: String = ""
@export var faction: Constants.GuildFaction = Constants.GuildFaction.LEGATE
@export var living_type: Constants.LivingType = Constants.LivingType.LIVING

@export_group("Base Stats")
@export var base_hp: int = 100
@export var base_attack: int = 10
@export var base_defense: int = 10
@export var base_speed: int = 10

@export_group("Progression")
## Current level (increases only on boss defeat).
@export var level: int = 1
## Abilities unlocked per level: Array of Array[JRPGAbility].
@export var level_abilities: Array = []
## Current HP in battle.
@export var current_hp: int = 100

## Returns computed HP for the given level.
func get_hp_at_level(lvl: int) -> int:
	return base_hp + (lvl - 1) * 15

## Returns computed attack for the given level.
func get_attack_at_level(lvl: int) -> int:
	return base_attack + (lvl - 1) * 3
