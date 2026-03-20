## CraftingSpec — a blueprint unlocked from datashards, shop, or world chests.
## Knowing a spec allows the player to craft the associated gear/hack.
class_name CraftingSpec
extends Resource

@export_group("Identity")
@export var spec_id: StringName = &""
@export var spec_name: String = ""

@export_group("Output")
## The gear or hack produced by this spec.
@export var output_item_id: StringName = &""
## "gear" or "hack"
@export var output_type: String = "gear"

@export_group("Requirements")
## Resource cost: Dictionary {resource_id: StringName → quantity: int}
@export var crafting_cost: Dictionary = {}

@export var description: String = ""
