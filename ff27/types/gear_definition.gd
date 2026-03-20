## GearDefinition — a piece of tactical equipment for FF27 units.
## Gear occupies one of 4 slots: Weapon, Armor, Accessory, Hack Slot.
class_name GearDefinition
extends Resource

enum GearSlot { WEAPON, ARMOR, ACCESSORY, HACK_SLOT }

@export_group("Identity")
@export var gear_id: StringName = &""
@export var gear_name: String = ""
@export var slot: GearSlot = GearSlot.WEAPON
@export var rarity: Constants.Rarity = Constants.Rarity.COMMON

@export_group("Stats")
@export var attack_bonus: int = 0
@export var defense_bonus: int = 0
@export var hp_bonus: int = 0
@export var speed_bonus: int = 0

@export_group("Restrictions")
## If type_restricted is true, only the specified living type can equip this.
@export var type_restricted: bool = false
@export var required_type: Constants.LivingType = Constants.LivingType.LIVING

@export_group("Crafting")
## Resource cost to craft: Dictionary {resource_id: StringName → quantity: int}
@export var crafting_cost: Dictionary = {}
@export var requires_spec_id: StringName = &""
