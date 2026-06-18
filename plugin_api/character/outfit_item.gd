## OutfitItem — a versioned, wearable garment/equipment definition.
##
## Phase 0 freezes the SCHEMA only — no auto-fit, no cloth sim, no mesh building. An OutfitItem declares
## which body version it was authored for, which SlotRegistry slots it occupies, which base-body regions
## it hides (BodyRegion mask), how it adapts to a morphed body (`fit_mode`), which profile bones it rigidly
## mounts to (for non-skinned hard-surface pieces), and its material maps.
##
## `fit_mode` is the seam for Phase 2 (clothing auto-fit), which is a STUB this phase:
##   • SHIPS_MORPHS — the garment carries its OWN copies of the body.* blendshapes, so it deforms in
##     lockstep with the body for free (the robust path; preferred for hero outfits).
##   • AUTOFIT     — the garment ships neutral and is shrink-wrapped to the morphed body at equip time by
##     the Phase-2 auto-fit solver (not implemented; see i_clothing_autofit.gd).
##
## Versioned like the card-data resources: bump `schema_version` + extend migrate() on a shape change.
class_name OutfitItem
extends Resource

const SCHEMA_VERSION: int = 1

## How a garment adapts to a morphed body. Stored as the int value (additive-only; never renumber).
enum FitMode {
	SHIPS_MORPHS = 0,  ## carries its own body.* blendshapes; deforms with the body automatically.
	AUTOFIT = 1,       ## neutral mesh shrink-wrapped to the morphed body by the Phase-2 solver (stub).
}

@export var schema_version: int = SCHEMA_VERSION

@export_group("Identity")
@export var id: StringName = &""
@export var display_name: String = ""

@export_group("Compatibility")
## The body version this garment was authored against. CharacterAssembler / the future equip path gate on
## CharacterStandard.is_current_body_version() so a mismatched garment fails loud, not silent.
@export var target_body_version: StringName = CharacterStandard.BODY_VERSION

@export_group("Slots & Hiding")
## SlotRegistry ids this item occupies. Two items conflict when their packed occupancy masks intersect
## (SlotRegistry.pack_occupancy).
@export var occupied_slots: Array[StringName] = []
## BodyRegion bitmask of base-body regions this item replaces (so the body is suppressed underneath). May
## differ from the slots' default_hide (e.g. a crop top hides less than the BODY slot default).
@export var hide_mask: int = BodyRegion.NONE

@export_group("Fit")
@export var fit_mode: FitMode = FitMode.SHIPS_MORPHS
## Profile (skeleton_v1) bone names this item rigidly mounts to, for HARD-SURFACE pieces that don't skin
## (a helmet → ["Head"], a pauldron → ["LeftShoulder"]). Skinned garments leave this empty and bind by
## bone name across the whole skeleton instead.
@export var rigid_attach_bones: Array[StringName] = []

@export_group("Assets")
## The garment part mesh resource paths (res:// PackedScene/GLB, or user:// GLB for a mod).
@export var mesh_paths: Array[String] = []
## Slot/surface-name (String) → material or texture resource path. Free-form map consumed by the future
## equip path; Phase 0 only stores it.
@export var material_maps: Dictionary = {}


## True when this item targets the build's current body version (a precondition for a correct fit).
func fits_current_body() -> bool:
	return CharacterStandard.is_current_body_version(target_body_version)


## The packed slot-occupancy mask for conflict tests (see SlotRegistry.pack_occupancy).
func occupancy_mask() -> int:
	return SlotRegistry.pack_occupancy(occupied_slots)


## True when this item and `other` contend for any slot.
func conflicts_with(other: OutfitItem) -> bool:
	return other != null and (occupancy_mask() & other.occupancy_mask()) != 0


## Migration stub — returns the upgraded data Dictionary. Phase 0 is identity; later phases branch per
## version. Kept signature-compatible with the other character schemas.
static func migrate(data: Dictionary, from_version: int) -> Dictionary:
	match from_version:
		SCHEMA_VERSION:
			return data.duplicate(true)
		_:
			push_warning("OutfitItem.migrate: unknown from_version %d; passing data through." % from_version)
			return data.duplicate(true)
