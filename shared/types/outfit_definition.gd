## OutfitDefinition — a data-driven, mod-loadable worn outfit: a SET of skinned glTF parts that rebind
## to a character's skeleton and deform with it (the Quaternius "Modular Outfits Fantasy" sets, and any
## custom clothing authored to the shared rig). This replaces the hardcoded outfit entries that used to
## live in EquipmentData, so outfits can be authored as a core .tres or shipped in a mod's outfits.json
## (see OutfitRegistry / ModLoader), exactly like custom characters (CharacterDef).
##
## The fields that make the fit clean:
##   • parts  — the skinned glTF/glb part paths (res:// for built-in / core, user://mods/<mod>/… for mods).
##   • hides  — a BodyRegion mask: which regions of the BASE body these parts REPLACE. The avatar
##              suppresses that body skin (HumanoidBodyMask) so it can't poke through the cloth — no
##              normal-inflation hack. The shipped full-body outfits hide BodyRegion.BELOW_NECK.
##   • fit_scale / fit_offset / neck_clip_offset — optional per-outfit nudges (default = identity). A
##              skinned part already SCALE-NORMALISES to the target rig through the bone-name skin rebind
##              (HumanoidCosmetics), so a garment authored on the shared rig fits every character on it
##              with no work; these knobs only correct a garment authored at slightly off proportions, or
##              tune where the body is clipped under the outfit.
##
## Autoload-free, no ff27 dependency (the "delete ff27 and shared still builds" invariant), so the slot
## is a bare int documented to match EquipmentData.Slot rather than referencing that enum.
class_name OutfitDefinition
extends Resource

## EquipmentData.Slot.ARMOR as a literal — outfits occupy the body / armor slot.
const SLOT_ARMOR: int = 3

@export_group("Identity")
## Stable id (the equipped-loadout key and the .tres / JSON id). Keep ids stable.
@export var id: StringName = &""
@export var display_name: String = ""
@export_multiline var description: String = ""
## Inventory slot (matches EquipmentData.Slot). Outfits are body / armor pieces.
@export var slot: int = SLOT_ARMOR

@export_group("Parts")
## Skinned glTF / glb part paths. res:// for built-in / core; user://mods/<mod>/… for mod outfits.
@export var parts: Array[String] = []

@export_group("Body fit")
## BodyRegion mask: which base-body regions these parts replace, so the avatar hides that skin under them.
@export_flags("Head", "Torso", "Arms", "Hands", "Legs", "Feet") var hides: int = BodyRegion.BELOW_NECK
## Uniform fit scale on the worn cloth (1.0 = as authored — the rebind already matches the rig's scale;
## this is a deliberate looser / tighter nudge for a mismatched custom garment).
@export var fit_scale: float = 1.0
## Model-space fit offset on the worn cloth (rarely needed; default none).
@export var fit_offset: Vector3 = Vector3.ZERO
## Tunes the neck line where the base body is clipped under this outfit (+ up / − down, metres).
@export var neck_clip_offset: float = 0.0

# ── Runtime-only routing (NOT exported — never serialised into the .tres) ──────────────────────────
## Where this def came from: &"builtin" / &"core" / &"mod".
var source: StringName = &"builtin"
## For mod defs: the owning mod id (so unregister routes correctly).
var mod_id: String = ""
## For core defs: the on-disk .tres path.
var tres_path: String = ""


## Serialises to a plain JSON dict for a mod's outfits.json (reversed by OutfitRegistry.from_json).
func to_json() -> Dictionary:
	return {
		"id": String(id),
		"display_name": display_name,
		"description": description,
		"slot": slot,
		"parts": parts.duplicate(),
		"hides": BodyRegion.to_string_array(hides),
		"fit_scale": fit_scale,
		"fit_offset": [fit_offset.x, fit_offset.y, fit_offset.z],
		"neck_clip_offset": neck_clip_offset,
	}
