## JRPGAbility — an active or passive ability available to a FestQuest party member.
class_name JRPGAbility
extends Resource

enum AbilityType { ATTACK, HEAL, BUFF, DEBUFF, SPECIAL }

@export_group("Identity")
@export var ability_id: StringName = &""
@export var ability_name: String = ""
@export var ability_type: AbilityType = AbilityType.ATTACK

@export_group("Effect")
@export var base_power: int = 10
@export var element: Constants.ElementType = Constants.ElementType.VOID
## If true, this is a heal effect and HealResolver should be used.
@export var is_heal: bool = false
## If true, this is a repair effect (Mech-targeted).
@export var is_repair: bool = false

@export_group("Cost")
@export var mp_cost: int = 0
@export var cooldown_turns: int = 0

@export var description: String = ""
