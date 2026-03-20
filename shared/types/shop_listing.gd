## ShopListing — a single item entry in a Slithering Crescent shop rotation.
class_name ShopListing
extends Resource

enum ItemType { CARD, DATASHARD, CRAFTING_RESOURCE, CRAFTING_SPEC, GEAR, HACK, CONSUMABLE, DECRYPTION_UPGRADE }

@export_group("Item")
@export var item_type: ItemType = ItemType.CARD
## Resource id for cards, datashards, specs, gear, hacks, crafting resources.
@export var item_id: StringName = &""
@export var quantity: int = 1

@export_group("Price")
## True = priced in Doubloons (copper); false = priced in Credits.
@export var uses_doubloons: bool = true
@export var price: int = 0

@export_group("Availability")
## Rarity of the item for display purposes.
@export var rarity: Constants.Rarity = Constants.Rarity.COMMON
@export var stock: int = 1  # -1 = unlimited
