## Protagonist — the player's main character in FF27.
## Living type can be changed at the character creation booth (paid, escalating fee).
class_name Protagonist
extends Resource

@export_group("Identity")
@export var character_name: String = "Protagonist"
@export var living_type: Constants.LivingType = Constants.LivingType.LIVING

@export_group("Stats")
@export var hp: int = 200
@export var attack: int = 15
@export var defense: int = 15
@export var speed: int = 10

@export_group("Equipment")
## Gear slot contents: weapon, armor, accessory, hack.
@export var equipped_weapon: Resource = null
@export var equipped_armor: Resource = null
@export var equipped_accessory: Resource = null
@export var equipped_hack: Resource = null

@export_group("Type Change")
## Number of times type has been changed (drives escalating fee).
@export var type_change_count: int = 0

## Returns the credits cost of the next type change.
func get_type_change_cost() -> int:
	return 500 + type_change_count * 500
