## TacticalUnit — a runtime unit on the FF27 tactical grid.
## Wraps either a Protagonist or RecruitedAlly with battle-state fields.
class_name TacticalUnit
extends Resource

@export_group("Source")
## Reference to the Protagonist or RecruitedAlly backing this unit.
@export var source: Resource = null

@export_group("Battle State")
@export var current_hp: int = 0
@export var grid_position: Vector2i = Vector2i.ZERO
@export var has_moved: bool = false
@export var has_acted: bool = false

@export_group("Stats (resolved at battle start)")
@export var max_hp: int = 0
@export var attack: int = 0
@export var defense: int = 0
@export var speed: int = 0
@export var living_type: Constants.LivingType = Constants.LivingType.LIVING

## Returns true if this unit can still take a turn this round.
func can_act() -> bool:
	return not has_acted

## Returns true if the unit is still alive.
func is_alive() -> bool:
	return current_hp > 0
