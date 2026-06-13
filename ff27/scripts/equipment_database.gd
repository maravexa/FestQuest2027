## EquipmentData — static data for the overworld player's WEARABLE equipment.
##
## These are the pieces the player can equip and wear visibly on their character in the 3D
## overworld (see PlayerAvatar for the meshes and EquipmentMgr for the owned/equipped state).
## They are distinct from the FF27 tactical GearDefinition (which equips onto tactical units in
## the grid combat): this layer is purely about what the overworld humanoid is holding/wearing.
##
## Pure data, no scene dependencies — any script can call EquipmentData.slot_for("sword").
## Every entry's `item_id` must also exist in ItemDatabase.ITEMS under Category.EQUIPMENT so the
## piece shows up in the inventory list, can be bought/sold, and carries a name + description.
class_name EquipmentData

## One worn slot per body location. WEAPON (right hand) is shared by the sword and the bow —
## you hold one or the other — and OFFHAND (left hand) is the shield. The remaining four are
## the head, chest, neck and back.
enum Slot { WEAPON, OFFHAND, HELMET, ARMOR, AMULET, QUIVER }

## Human-readable slot names (with the body location), surfaced in the inventory UI.
const SLOT_NAMES: Dictionary = {
	Slot.WEAPON: "Weapon — Right Hand",
	Slot.OFFHAND: "Off-Hand — Left Hand",
	Slot.HELMET: "Helmet — Head",
	Slot.ARMOR: "Armor — Chest",
	Slot.AMULET: "Amulet — Neck",
	Slot.QUIVER: "Quiver — Back",
}

## The wearable catalogue: item_id → { slot, attach }. `attach` is the name of the attachment
## point Node3D PlayerAvatar builds under the player model; the visual mesh is parented there.
const EQUIPMENT: Dictionary = {
	"sword":         {"slot": Slot.WEAPON,  "attach": &"RightHand"},
	"hunting_bow":   {"slot": Slot.WEAPON,  "attach": &"RightHand"},
	"shield":        {"slot": Slot.OFFHAND, "attach": &"LeftHand"},
	"helmet":        {"slot": Slot.HELMET,  "attach": &"Head"},
	"leather_armor": {"slot": Slot.ARMOR,   "attach": &"Chest"},
	"maras_amulet":  {"slot": Slot.AMULET,  "attach": &"Neck"},
	"arrow_quiver":  {"slot": Slot.QUIVER,  "attach": &"Back"},
}


## True when `item_id` is a wearable equipment piece.
static func is_equipment(item_id: String) -> bool:
	return EQUIPMENT.has(item_id)


## The Slot this piece occupies, or -1 when `item_id` isn't wearable equipment.
static func slot_for(item_id: String) -> int:
	if EQUIPMENT.has(item_id):
		return int(EQUIPMENT[item_id]["slot"])
	return -1


## The attachment-point name this piece mounts to, or &"" when not wearable equipment.
static func attach_for(item_id: String) -> StringName:
	if EQUIPMENT.has(item_id):
		return EQUIPMENT[item_id]["attach"]
	return &""


## Human-readable slot name for a piece (e.g. "Weapon — Right Hand"), or "" when not equipment.
static func slot_name_for(item_id: String) -> String:
	var slot: int = slot_for(item_id)
	if slot < 0:
		return ""
	return SLOT_NAMES.get(slot, "")


## Every wearable equipment item_id, in a stable order (the order they appear in EQUIPMENT).
static func all_ids() -> Array[String]:
	var ids: Array[String] = []
	for id: String in EQUIPMENT:
		ids.append(id)
	return ids
