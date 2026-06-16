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

## The wearable catalogue: item_id → { slot, attach, [model, model_height/model_size, model_pos,
## model_rot] }. `attach` is the name of the attachment point Node3D PlayerAvatar builds under the
## player model; the visual is parented there. When an entry carries a `model` GLB path, PlayerAvatar
## loads + fits that model (ModelMeshBuilder) instead of building the procedural primitive mesh, and
## applies the optional model_pos / model_rot grip offsets; a missing GLB falls back to the procedural
## builder. helmet + arrow_quiver have NO matching GLB in the asset set (flagged gap) so they keep
## their procedural meshes. NOTE: the grip offsets below are conservative STARTING values — the worn
## gear needs a per-rig tune (same caveat as HumanoidAttachments' mount offsets).
const EQUIPMENT: Dictionary = {
	"sword":         {"slot": Slot.WEAPON,  "attach": &"RightHand", "model": "res://ff27/assets/gear/Sword.glb",         "model_height": 0.8, "model_pos": Vector3(0.0, 0.35, 0.0)},
	"hunting_bow":   {"slot": Slot.WEAPON,  "attach": &"RightHand", "model": "res://ff27/assets/gear/Wooden Bow.glb",    "model_height": 0.9},
	"shield":        {"slot": Slot.OFFHAND, "attach": &"LeftHand",  "model": "res://ff27/assets/gear/Shield Round.glb",  "model_height": 0.5, "model_pos": Vector3(0.0, 0.1, -0.05)},
	"helmet":        {"slot": Slot.HELMET,  "attach": &"Head"},
	"leather_armor": {"slot": Slot.ARMOR,   "attach": &"Chest",     "model": "res://ff27/assets/gear/Armor Leather.glb", "model_height": 0.9},
	"maras_amulet":  {"slot": Slot.AMULET,  "attach": &"Neck",      "model": "res://ff27/assets/gear/Necklace.glb",      "model_size": 0.25, "model_pos": Vector3(0.0, -0.05, 0.0), "model_rot": Vector3(0.0, 180.0, 0.0)},
	"arrow_quiver":  {"slot": Slot.QUIVER,  "attach": &"Back"},

	# --- Modular fantasy outfits (full-body SKINNED clothing) ------------------------------------
	# These occupy the ARMOR (body) slot — equip one OR the leather cuirass, never both. Unlike the
	# rigid bone-mounted pieces above, an outfit is a SET of skinned GLTF parts (body / arms / legs /
	# feet, plus a hood + pauldrons for the rangers) that rebind to the character's own skeleton and
	# deform with it (PlayerAvatar routes `skinned` entries through HumanoidCosmetics, exactly like
	# hair). They are authored to the Universal Base Character (UE-Mannequin) rig the playable
	# characters and hair cosmetics share, so they fit those characters; on an unrigged placeholder
	# body they simply don't show (fallback-safe). The clothing layers over the base body, which is
	# marginally larger and otherwise pokes through the torso — so PlayerAvatar inflates the cloth
	# slightly outward on attach (OUTFIT_GROW) to cover it; minor bare-hand clipping at the fingertips
	# can remain pending a per-rig tune (same caveat as the grip offsets above).
	"outfit_peasant_m": {"slot": Slot.ARMOR, "skinned": true, "parts": [
		"res://ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts/Male_Peasant_Body.gltf",
		"res://ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts/Male_Peasant_Arms.gltf",
		"res://ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts/Male_Peasant_Legs.gltf",
		"res://ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts/Male_Peasant_Feet.gltf",
	]},
	"outfit_peasant_f": {"slot": Slot.ARMOR, "skinned": true, "parts": [
		"res://ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts/Female_Peasant_Body.gltf",
		"res://ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts/Female_Peasant_Arms.gltf",
		"res://ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts/Female_Peasant_Legs.gltf",
		"res://ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts/Female_Peasant_Feet.gltf",
	]},
	"outfit_ranger_m": {"slot": Slot.ARMOR, "skinned": true, "parts": [
		"res://ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts/Male_Ranger_Body.gltf",
		"res://ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts/Male_Ranger_Arms.gltf",
		"res://ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts/Male_Ranger_Legs.gltf",
		"res://ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts/Male_Ranger_Feet_Boots.gltf",
		"res://ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts/Male_Ranger_Head_Hood.gltf",
		"res://ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts/Male_Ranger_Acc_Pauldron.gltf",
	]},
	"outfit_ranger_f": {"slot": Slot.ARMOR, "skinned": true, "parts": [
		"res://ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts/Female_Ranger_Body.gltf",
		"res://ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts/Female_Ranger_Arms.gltf",
		"res://ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts/Female_Ranger_Legs.gltf",
		"res://ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts/Female_Ranger_Feet.gltf",
		"res://ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts/Female_Ranger_Head_Hood.gltf",
		"res://ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts/Female_Ranger_Acc_Pauldrons.gltf",
	]},
}


## True when `item_id` is a wearable equipment piece.
static func is_equipment(item_id: String) -> bool:
	return EQUIPMENT.has(item_id)


## The full catalogue entry for a piece (slot / attach / optional model fields), or {} when `item_id`
## isn't wearable equipment. Used by PlayerAvatar to resolve a worn piece's GLB model + grip offsets.
static func entry_for(item_id: String) -> Dictionary:
	return EQUIPMENT.get(item_id, {})


## The Slot this piece occupies, or -1 when `item_id` isn't wearable equipment.
static func slot_for(item_id: String) -> int:
	if EQUIPMENT.has(item_id):
		return int(EQUIPMENT[item_id]["slot"])
	return -1


## The attachment-point name this piece mounts to, or &"" when not wearable equipment OR when the piece
## is a skinned outfit (which rebinds to the skeleton instead of mounting to a single bone point).
static func attach_for(item_id: String) -> StringName:
	if EQUIPMENT.has(item_id):
		return EQUIPMENT[item_id].get("attach", &"")
	return &""


## True when `item_id` is a SKINNED outfit: a set of GLTF parts that rebind to the character's skeleton
## and deform with it (PlayerAvatar routes these through HumanoidCosmetics), rather than a rigid piece
## mounted to a bone attachment point.
static func is_skinned(item_id: String) -> bool:
	return bool(EQUIPMENT.get(item_id, {}).get("skinned", false))


## The skinned-part GLTF paths that make up an outfit `item_id` (an empty Array for non-outfit pieces).
static func parts_for(item_id: String) -> Array:
	return EQUIPMENT.get(item_id, {}).get("parts", [])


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
