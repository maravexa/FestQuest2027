## EIBuildingDef — authored definition for a placeable Empire Icon building.
## Code-defined in EILibrary for this bootstrap; promote to .tres later (mirrors the
## td_level_library → .tres migration note).
class_name EIBuildingDef
extends Resource

@export var id: StringName
@export var display_name: String
## Resource cost keyed by EILibrary.ResourceKind enum int → amount.
@export var cost: Dictionary = {}
## Seconds to construct.
@export var build_time: float = 5.0
## Footprint radius (world units) used for placement spacing + collision.
@export var footprint: float = 2.0
## Max HP of the finished building.
@export var hp: int = 400
## UnitModelFactory.Shape for the placeholder model.
@export var model_shape: int = 2  # BOX
## Population capacity this building contributes (tents/HQ).
@export var pop_provided: int = 0
## True for the command center (research / recruit / level-up host).
@export var is_command_center: bool = false
## If this is a resource drop-off camp, which EILibrary.ResourceKind ids it accepts (else empty).
@export var accepts_resources: Array[int] = []
