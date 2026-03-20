## TacticalAbility — an ability used on the FF27 grid by tactical units.
class_name TacticalAbility
extends Resource

enum TargetType { SINGLE, AOE, SELF, LINE, CONE }

@export_group("Identity")
@export var ability_id: StringName = &""
@export var ability_name: String = ""

@export_group("Effect")
@export var base_power: int = 10
@export var is_heal: bool = false
@export var is_repair: bool = false
@export var element: Constants.ElementType = Constants.ElementType.PHYSICAL

@export_group("Range & Target")
@export var target_type: TargetType = TargetType.SINGLE
@export var range_tiles: int = 1
@export var aoe_radius: int = 0

@export_group("Cost")
@export var cooldown_turns: int = 1
## Living type restriction. LIVING = no restriction (all types can use it).
@export var type_restriction: Constants.LivingType = Constants.LivingType.LIVING
@export var type_restricted: bool = false

@export var description: String = ""
