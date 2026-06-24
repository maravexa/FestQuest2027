## CosmeticItem — a data-driven hairstyle or eyebrow option for the Character Creator's STYLE
## cyclers, scanned from a folder of `.tres` files (CosmeticsCatalog) exactly like OutfitDefinition
## / OutfitItem are scanned by OutfitRegistry. This is how sourced cosmetic meshes (e.g. the CC0
## MakeHuman hairstyles converted by tools/blender/mhclo_to_glb.py + autofit_outfit.py) are added
## WITHOUT editing CosmeticsCatalog's hardcoded built-in list: drop a `.tres` here and it shows up.
##
## The mesh itself is a body_v1-conformed glb under CosmeticsCatalog.FITTED_COSMETIC_DIR
## (res://shared/3d/bodies/hair_fitted/); `file` is just its file name. At runtime PlayerAvatar
## resolves it through CosmeticsCatalog.hair_path()/brow_path() → fitted_cosmetic_path(), the same
## path the built-in cosmetics take. Art only — never stats or economy.
##
## Autoload-free, no ff27 dependency (the "delete ff27 and shared still builds" invariant).
class_name CosmeticItem
extends Resource

## "hair" (scalp hairstyles → CosmeticsCatalog.HAIR) or "brow" (eyebrows → CosmeticsCatalog.BROWS).
const CATEGORY_HAIR: StringName = &"hair"
const CATEGORY_BROW: StringName = &"brow"

@export_group("Identity")
## Stable saved key (the cosmetics dict value). Keep ids stable. Convention: `mh_hair_*` / `mh_brow_*`.
@export var id: StringName = &""
@export var display_name: String = ""
## Which creator cycler this feeds: CATEGORY_HAIR or CATEGORY_BROW.
@export var category: StringName = CATEGORY_HAIR

@export_group("Asset")
## File name of the body_v1-conformed glb under CosmeticsCatalog.FITTED_COSMETIC_DIR
## (e.g. "mh_hair_blunt_bob.glb"). Resolved via fitted_cosmetic_path() at attach time.
@export var file: String = ""

@export_group("Provenance")
## CC0 only, in this project. Recorded for the audit trail (also kept in the committed CREDITS file).
@export var license: String = "CC0"
@export var author: String = ""
@export var source: String = ""

# Runtime-only: the on-disk .tres path (not serialised).
var tres_path: String = ""


## The {id, display_name, file} dict CosmeticsCatalog.HAIR / BROWS entries use.
func to_catalog_entry() -> Dictionary:
	return {"id": id, "display_name": display_name, "file": file}
