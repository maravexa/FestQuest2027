class_name CardAbility
extends Resource

## A structured ability on a card (attack, defense, or class ability).

@export_group("Identity")
@export var ability_name: String
@export var description: String
@export var keyword: StringName  ## The primary keyword this ability uses

@export_group("Modifiers")
@export var damage_modifier: int = 0
@export var shield_modifier: int = 0
@export var speed_modifier: int = 0
@export var health_modifier: int = 0  ## Raises the creature's max HP while the active stance ability (or equipped gear) carries it

@export_group("Type")
@export var attack_type: Constants.AttackType = Constants.AttackType.MELEE
@export var element: Constants.ElementType = Constants.ElementType.PHYSICAL
@export var elemental_chance: int = 0  ## Percentage chance to proc elemental effect (0-100)
@export var stack_count: int = 1  ## Number of element stacks applied when the proc lands (default 1)
@export var elemental_resistances: Array[Constants.ElementType] = []
@export var resist_percent: float = 0.0  ## Resistance percentage for RESIST keyword (0.0 to 1.0, e.g., 0.5 = 50%)
@export var stun_chance: float = 0.0  ## Stun probability for STUN keyword (0.0 to 1.0, e.g., 0.5 = 50%)
@export var dodge_chance: float = 0.0  ## Dodge probability for DODGE keyword (0.0 to 1.0, e.g., 0.5 = 50%)
