## ShopRotation — a deterministically generated inventory for one Slithering Crescent rotation.
class_name ShopRotation
extends Resource

@export_group("Identity")
@export var shop_id: StringName = &""
@export var rotation_number: int = 0
@export var seed: int = 0

@export_group("Listings")
## Array of ShopListing resources for this rotation.
@export var listings: Array[Resource] = []

@export_group("Special Slots")
## Whether a rare hack is in this rotation (~10% chance).
@export var has_rare_hack: bool = false
## Whether an exotic hack is in this rotation (~2% chance).
@export var has_exotic_hack: bool = false
