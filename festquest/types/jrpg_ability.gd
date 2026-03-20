## JRPGAbility — an active ability available to a FestQuest party member.
## Each ability has a damage type, element, target type, power, and MP cost.
class_name JRPGAbility
extends Resource

@export_group("Identity")
@export var ability_id: StringName = &""
@export var ability_name: String = ""
@export var description: String = ""

@export_group("Effect")
@export var damage_type: Constants.DamageType = Constants.DamageType.PHYSICAL
@export var element: Constants.ElementType = Constants.ElementType.PHYSICAL
@export var target_type: Constants.TargetType = Constants.TargetType.SINGLE_ENEMY
@export var base_power: int = 10

@export_group("Cost")
@export var mp_cost: int = 0
@export var unlock_level: int = 1
