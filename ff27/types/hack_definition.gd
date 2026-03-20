## HackDefinition — a cyber-spell equippable in the Hack Slot.
## Found in datashards, shop (low rates), and world chests.
class_name HackDefinition
extends Resource

@export_group("Identity")
@export var hack_id: StringName = &""
@export var hack_name: String = ""
@export var rarity: Constants.Rarity = Constants.Rarity.COMMON

@export_group("Effect")
@export var base_power: int = 20
@export var element: Constants.ElementType = Constants.ElementType.PHYSICAL
@export var target_type: String = "single"
@export var range_tiles: int = 2

@export_group("Type Interaction")
## Mechs are immune to status effects. If this hack applies a status, it won't affect Mechs.
@export var applies_status: bool = false
@export var status_type: String = ""

@export_group("Restrictions")
## Melee-only hacks cannot target from range.
@export var requires_adjacency: bool = false

@export var description: String = ""
