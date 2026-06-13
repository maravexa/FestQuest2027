## HackDefinition — DEPRECATED. Pre-made hacks were replaced by player-compiled Scripts
## (CompiledScript), built at the Script Forge (ScriptForge) from code snippets (CodeSnippet)
## that drop from datashards. The Script Slot now equips a CompiledScript. This class is kept
## only so any old saves / authored content still load; do not author new HackDefinitions.
##
## (Originally: a cyber-spell equippable in the Hack Slot, found in datashards / shop / chests.)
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
