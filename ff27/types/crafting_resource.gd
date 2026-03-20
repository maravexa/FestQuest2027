## CraftingResource — a raw material used in gear fabrication.
## Drops immediately from tactical battles (invariant #10).
class_name CraftingResource
extends Resource

@export_group("Identity")
@export var resource_id: StringName = &""
@export var material_name: String = ""
@export var rarity: Constants.Rarity = Constants.Rarity.COMMON

@export_group("Source")
@export var drop_from_living_types: Array = []
@export var shop_available: bool = true

@export var description: String = ""
