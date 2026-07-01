## EquipmentData — static data for the overworld player's WEARABLE equipment.
##
## These are the pieces the player can equip and wear visibly on their character in the 3D
## overworld (see PlayerAvatar for the meshes and EquipmentMgr for the owned/equipped state).
## They are distinct from the FF27 tactical GearDefinition (which equips onto tactical units in
## the grid combat): this layer is purely about what the overworld humanoid is holding/wearing.
##
## Pure data, no scene dependencies — any script can call EquipmentData.slot_for("shield").
## Every entry's `item_id` must also exist in ItemDatabase.ITEMS — weapons/spell-foci under
## Category.WEAPON, worn gear under Category.ARMOR — so the piece shows up in the inventory list,
## can be bought/sold, and carries a name + description.
class_name EquipmentData

## One worn slot per body location. WEAPON (right hand) is shared by the sword and the bow —
## you hold one or the other — and OFFHAND (left hand) is the shield. HELMET/ARMOR/HANDS/LEGS/FEET
## are the worn-clothing locations (a hat, a top, gloves, bottoms and footwear can all be worn at
## once — distinct slots so they don't evict each other), and AMULET/QUIVER are neck and back.
## NOTE: HANDS/LEGS/FEET/SUIT/TWO_HANDED then SPELL_RIGHT/SPELL_LEFT are appended at the end so existing
## saved loadouts (keyed by slot int) keep their meaning. Two slots are "occupy multiple body locations"
## garments, mutually exclusive with the locations they cover (see SLOT_CONFLICTS / EquipmentMgr.equip):
## SUIT is a FULL-BODY garment (clears ARMOR + LEGS); TWO_HANDED is a weapon held in both hands (clears
## WEAPON + OFFHAND, so no shield). SPELL_RIGHT / SPELL_LEFT hold an overworld SpellData spell in a hand
## like a weapon — the right-hand spell shares the right hand with WEAPON/TWO_HANDED, the left-hand spell
## shares the left hand with OFFHAND/TWO_HANDED (so a hand holds a weapon/shield OR a spell, never both).
## NOTE: AMMO is appended LAST (a new int) so existing saved loadouts keyed by slot int keep their
## meaning. It is the invisible ammo pouch: equipping an AMMO-category item (musket ball / arrow) into
## it SELECTS which round a ranged weapon draws — it mounts no visual (attach_for returns &""), so the
## chosen ammo rides the character unseen while its inventory stack drives the HUD ammo counter.
enum Slot { WEAPON, OFFHAND, HELMET, ARMOR, AMULET, QUIVER, HANDS, LEGS, FEET, SUIT, TWO_HANDED, SPELL_RIGHT, SPELL_LEFT, AMMO }

## Default local rotation for HAND-mounted gear (anything whose `attach` is RightHand / LeftHand). The
## normalised GLBs stand with their long axis +Y, but the hand bone's mount frame needs a -90° X tilt to
## seat the grip in the palm. The RIGHT hand additionally needs a -15° Y twist to line the grip up with
## the curl of the fingers (found on every right-hand weapon via the Creator's "Adjust Fit" tool); the
## left hand (shields) doesn't. GearFit applies the matching default whenever a held entry omits its own
## model_rot, so it's the baseline for core AND modded hand gear; an entry that sets model_rot (e.g. a
## neck amulet, or the back-to-front Claymore) opts out. Override per-item from the nudge tool as needed.
##
## NOTE on rotation order: held-gear models are built with EULER_ORDER_YZX (see PlayerAvatar), NOT Godot's
## default YXZ. With the -90° X baseline, YXZ (X in the middle) gimbal-locks Y and Z onto the same axis;
## YZX keeps X innermost so Y and Z stay independent. For any rotation with Z=0 the two orders are identical,
## so existing single-/dual-axis tunes are unchanged.
const HELD_DEFAULT_ROT_RIGHT: Vector3 = Vector3(-90.0, -15.0, 0.0)
const HELD_DEFAULT_ROT_LEFT: Vector3 = Vector3(-90.0, 0.0, 0.0)

## Mutual-exclusion map (symmetric): equipping a slot clears every slot listed here for it. A SUIT and the
## top/bottom evict each other; a TWO_HANDED weapon and the weapon/off-hand evict each other.
const SLOT_CONFLICTS: Dictionary = {
	Slot.SUIT: [Slot.ARMOR, Slot.LEGS],
	Slot.ARMOR: [Slot.SUIT],
	Slot.LEGS: [Slot.SUIT],
	Slot.TWO_HANDED: [Slot.WEAPON, Slot.OFFHAND, Slot.SPELL_RIGHT, Slot.SPELL_LEFT],
	Slot.WEAPON: [Slot.TWO_HANDED, Slot.SPELL_RIGHT],
	Slot.OFFHAND: [Slot.TWO_HANDED, Slot.SPELL_LEFT],
	# A held spell shares its hand with that hand's weapon/shield (and a two-hander clears both hands).
	Slot.SPELL_RIGHT: [Slot.WEAPON, Slot.TWO_HANDED],
	Slot.SPELL_LEFT: [Slot.OFFHAND, Slot.TWO_HANDED],
}

## The slots that equipping `slot` must clear (empty for an ordinary single-location slot).
static func conflicting_slots(slot: int) -> Array:
	return SLOT_CONFLICTS.get(slot, [])

## Human-readable slot names (with the body location), surfaced in the inventory UI.
const SLOT_NAMES: Dictionary = {
	Slot.WEAPON: "Weapon — Right Hand",
	Slot.OFFHAND: "Off-Hand — Left Hand",
	Slot.HELMET: "Hat / Helmet — Head",
	Slot.ARMOR: "Top / Armor — Chest",
	Slot.HANDS: "Gloves — Hands",
	Slot.LEGS: "Bottoms — Legs",
	Slot.FEET: "Shoes / Boots — Feet",
	Slot.AMULET: "Amulet — Neck",
	Slot.QUIVER: "Quiver — Back",
	Slot.AMMO: "Ammo Pouch",
	Slot.SUIT: "Full-Body Suit",
	Slot.TWO_HANDED: "Two-Handed — Both Hands",
	Slot.SPELL_RIGHT: "Spell — Right Hand",
	Slot.SPELL_LEFT: "Spell — Left Hand",
}


## The hand attachment point a held spell mounts to, decided by its hand SLOT (a spell can be held in
## either hand, so the hand comes from the slot — SPELL_RIGHT / SPELL_LEFT — not the spell id). PlayerAvatar
## reads this to seat the spell orb. &"" for any non-spell slot.
static func spell_attach_for_slot(slot: int) -> StringName:
	match slot:
		Slot.SPELL_RIGHT:
			return &"RightHand"
		Slot.SPELL_LEFT:
			return &"LeftHand"
	return &""

## The hand attachment point for a HELD item placed in `slot` (weapon / shield), independent of the item's
## intrinsic attach — so a 1H or single-wielded 2H weapon placed in the OFF-HAND mounts on the LEFT hand.
## &"" for any non-hand slot (falls back to the item's own attach_for). Mirrors spell_attach_for_slot.
static func hand_attach_for_slot(slot: int) -> StringName:
	match slot:
		Slot.WEAPON, Slot.TWO_HANDED:
			return &"RightHand"
		Slot.OFFHAND:
			return &"LeftHand"
	return &""


## True when `item_id` is a Blacksmith-assembled weapon (blueprint) — the pieces that can be hand-targeted
## (WEAPON / OFFHAND) with the dual-wield perks. Shields, spells, props and outfits keep intrinsic routing.
static func is_weapon(item_id: String) -> bool:
	return WeaponBlueprintRegistry.is_blueprint(item_id)


## Hands a held weapon needs (1 or 2), or 0 when `item_id` isn't a Blacksmith weapon blueprint.
static func weapon_hands_for(item_id: String) -> int:
	var bp: WeaponBlueprint = WeaponBlueprintRegistry.get_blueprint(StringName(item_id))
	if bp == null:
		return 0
	return BlacksmithDatabase.hands_for(bp.weapon_type)


## The wearable catalogue: item_id → { slot, attach, [model, model_height/model_size, model_pos,
## model_rot] }. `attach` is the name of the attachment point Node3D PlayerAvatar builds under the
## player model; the visual is parented there. When an entry carries a `model` GLB path, PlayerAvatar
## loads + fits that model (ModelMeshBuilder) instead of building the procedural primitive mesh, and
## applies the optional model_pos / model_rot grip offsets; a missing GLB falls back to the procedural
## builder. helmet + arrow_quiver have NO matching GLB in the asset set (flagged gap) so they keep
## their procedural meshes.
##
## NORMALISED GRIP CONVENTION (core gear): the held GLBs under ff27/assets/gear/ are normalised by
## tools/blender/normalize_gear.py to ONE convention — long axis = +Y (up out of the hand), business
## end up, grip at the origin (weapons) / face → -Z forward, centred (shields). Because the bone mount
## sits the model at the hand with its grip at the origin, the rotation collapses to one shared baseline
## (HELD_DEFAULT_ROT, -90° X, applied by GearFit) and the position offset is near zero — entries carry only
## model_height plus a small per-item model_pos / model_scale tweak where one was dialled in. Any nudge is
## dialled in-engine via the Character Creator's "Adjust Fit" tool, which writes a GearFit override
## (user://, per-item) layered on top of these defaults — so MODDED gear that doesn't follow the
## convention can be aligned without touching code. See GearFit.
const EQUIPMENT: Dictionary = {
	"shield":        {"slot": Slot.OFFHAND, "attach": &"LeftHand",  "model": "res://ff27/assets/gear/Shield Round.glb",  "model_height": 0.5, "model_pos": Vector3(0.0, 0.04, 0.0)},
	# The legacy one-piece melee/ranged weapons were removed; weapons now come from the Blacksmith
	# weapon-component system (WeaponBlueprint, assembled by WeaponAssembler). What remains here in a hand
	# slot is non-weapon held props (book / scroll) and the Mage Staff (which drives overworld magic).
	"book":          {"slot": Slot.WEAPON,  "attach": &"RightHand", "model": "res://ff27/assets/gear/Book.glb",               "model_height": 0.28},
	"scroll":        {"slot": Slot.WEAPON,  "attach": &"RightHand", "model": "res://ff27/assets/gear/Scroll.glb",             "model_height": 0.32, "model_pos": Vector3(0.05, -0.02, 0.1)},
	"mage_staff":    {"slot": Slot.TWO_HANDED, "attach": &"RightHand", "model": "res://ff27/assets/gear/Mage Staff.glb",         "model_height": 1.4},
	# Shields (OFFHAND slot — left hand).
	"shield_celtic": {"slot": Slot.OFFHAND, "attach": &"LeftHand",  "model": "res://ff27/assets/gear/Shield Celtic Golden.glb", "model_height": 0.55, "model_pos": Vector3(0.0, 0.04, 0.0), "model_scale": 2.0},
	"shield_heater": {"slot": Slot.OFFHAND, "attach": &"LeftHand",  "model": "res://ff27/assets/gear/Shield Heater.glb",        "model_height": 0.55, "model_pos": Vector3(0.0, 0.04, 0.0)},
	"maras_amulet":  {"slot": Slot.AMULET,  "attach": &"Neck",      "model": "res://ff27/assets/gear/Necklace.glb",      "model_size": 0.25, "model_pos": Vector3(0.0, -0.12, 0.0), "model_rot": Vector3(0.0, 180.0, 0.0)},
	"pendant":       {"slot": Slot.AMULET,  "attach": &"Neck",      "model": "res://ff27/assets/gear/Necklace Pendant.glb", "model_size": 0.25, "model_pos": Vector3(0.0, -0.12, 0.0), "model_rot": Vector3(0.0, 180.0, 0.0)},
	"arrow_quiver":  {"slot": Slot.QUIVER,  "attach": &"Back"},
}

# --- Modular fantasy outfits (full-body SKINNED clothing) now live in OutfitRegistry --------------
# An outfit is a SET of skinned glTF parts (body / arms / legs / feet, plus a hood + pauldrons for the
# rangers) that rebind to the character's own skeleton and deform with it — distinct from the rigid
# bone-mounted pieces in EQUIPMENT above. They are authored to the Universal Base (UE-Mannequin) rig the
# playable characters and hair cosmetics share, so they fit those characters; on an unrigged placeholder
# body they simply don't show (fallback-safe). They occupy the ARMOR (body) slot — equip one OR the
# leather cuirass, never both.
#
# Outfits are no longer hardcoded here: they are OutfitDefinitions served by OutfitRegistry (builtin /
# core .tres / mod outfits.json), so custom clothes can be loaded as mods. Each declares which BASE-body
# regions it replaces (OutfitDefinition.hides); PlayerAvatar suppresses that body skin (HumanoidBodyMask)
# so the body can't poke through the cloth — replacing the old normal-inflation hack. The outfit query
# helpers below (is_skinned / parts_for / hides_for / fit_for) and slot_for / all_ids / is_equipment all
# delegate to OutfitRegistry, so a registered outfit equips, lists and renders like the old built-ins.


## True when `item_id` is a wearable equipment piece — a rigid piece, a registered outfit, a
## Blacksmith-assembled weapon blueprint, OR an AMMO item (equippable into the invisible ammo pouch).
static func is_equipment(item_id: String) -> bool:
	return EQUIPMENT.has(item_id) or OutfitRegistry.is_outfit(item_id) \
		or WeaponBlueprintRegistry.is_blueprint(item_id) or ItemDatabase.is_ammo(item_id)


## The full catalogue entry for a piece (slot / attach / optional model fields), or {} when `item_id`
## isn't wearable equipment. Used by PlayerAvatar to resolve a worn piece's GLB model + grip offsets.
## A Blacksmith blueprint synthesises a held-weapon entry (RightHand mount + its model_height) so the
## shared GearFit / mount path treats an assembled weapon exactly like a one-piece weapon GLB.
static func entry_for(item_id: String) -> Dictionary:
	if EQUIPMENT.has(item_id):
		return EQUIPMENT[item_id]
	var bp: WeaponBlueprint = WeaponBlueprintRegistry.get_blueprint(StringName(item_id))
	if bp != null:
		return {
			"slot": bp.slot, "attach": bp.attach,
			"model_height": bp.model_height, "model_pos": bp.model_pos, "model_scale": bp.model_scale,
		}
	# Ammo pouch: a slot-only entry with no attach / model, so it equips (selects the round) but never
	# mounts a visual on the character.
	if ItemDatabase.is_ammo(item_id):
		return {"slot": Slot.AMMO, "attach": &""}
	return {}


## The Slot this piece occupies, or -1 when `item_id` isn't wearable equipment. Outfits report their
## OutfitDefinition.slot (the body / armor slot); blueprints report their stored slot — both so
## EquipmentMgr.equip routes them like the built-ins.
static func slot_for(item_id: String) -> int:
	if EQUIPMENT.has(item_id):
		return int(EQUIPMENT[item_id]["slot"])
	var bp: WeaponBlueprint = WeaponBlueprintRegistry.get_blueprint(StringName(item_id))
	if bp != null:
		return bp.slot
	var outfit: OutfitDefinition = OutfitRegistry.get_outfit(item_id)
	if outfit != null:
		return outfit.slot
	if ItemDatabase.is_ammo(item_id):
		return Slot.AMMO
	return -1


## The attachment-point name this piece mounts to, or &"" when not wearable equipment OR when the piece
## is a skinned outfit (which rebinds to the skeleton instead of mounting to a single bone point).
static func attach_for(item_id: String) -> StringName:
	if EQUIPMENT.has(item_id):
		return EQUIPMENT[item_id].get("attach", &"")
	var bp: WeaponBlueprint = WeaponBlueprintRegistry.get_blueprint(StringName(item_id))
	if bp != null:
		return bp.attach
	return &""


## True when `item_id` is a SKINNED outfit: a set of GLTF parts that rebind to the character's skeleton
## and deform with it (PlayerAvatar routes these through HumanoidCosmetics), rather than a rigid piece
## mounted to a bone attachment point. Now backed by OutfitRegistry (builtin / core / mod).
static func is_skinned(item_id: String) -> bool:
	return OutfitRegistry.is_outfit(item_id)


## The skinned-part GLTF paths that make up an outfit `item_id` (an empty Array for non-outfit pieces).
static func parts_for(item_id: String) -> Array:
	var outfit: OutfitDefinition = OutfitRegistry.get_outfit(item_id)
	return outfit.parts if outfit != null else []


## The BodyRegion mask an outfit replaces on the base body (0 for non-outfit pieces) — PlayerAvatar uses
## it to suppress the body skin under the cloth (HumanoidBodyMask), so the body can't poke through.
static func hides_for(item_id: String) -> int:
	var outfit: OutfitDefinition = OutfitRegistry.get_outfit(item_id)
	return outfit.hides if outfit != null else 0


## An outfit's fit nudge — { scale: float, offset: Vector3, neck_offset: float } — defaulting to identity
## (no change) for non-outfit pieces. Lets a custom garment correct its proportions / clip line.
static func fit_for(item_id: String) -> Dictionary:
	var outfit: OutfitDefinition = OutfitRegistry.get_outfit(item_id)
	if outfit == null:
		return {"scale": 1.0, "offset": Vector3.ZERO, "neck_offset": 0.0}
	return {"scale": outfit.fit_scale, "offset": outfit.fit_offset, "neck_offset": outfit.neck_clip_offset}


## Human-readable slot name for a piece (e.g. "Weapon — Right Hand"), or "" when not equipment.
static func slot_name_for(item_id: String) -> String:
	var slot: int = slot_for(item_id)
	if slot < 0:
		return ""
	return SLOT_NAMES.get(slot, "")


## Every wearable equipment item_id, in a stable order: the rigid pieces (EQUIPMENT order) followed by
## every registered outfit (OutfitRegistry order — builtin → core → mod). The Character Creator's
## Clothing tab and the starter-inventory loop both enumerate this, so registered mod outfits surface.
static func all_ids() -> Array[String]:
	var ids: Array[String] = []
	for id: String in EQUIPMENT:
		ids.append(id)
	ids.append_array(OutfitRegistry.all_ids())
	# Blacksmith weapons (core + player-forged + mod) equip and list like the built-ins.
	for bp: WeaponBlueprint in WeaponBlueprintRegistry.all_blueprints():
		ids.append(String(bp.id))
	return ids
