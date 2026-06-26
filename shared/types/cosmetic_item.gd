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

const SCHEMA_VERSION: int = 2

## "hair" (scalp hairstyles → CosmeticsCatalog.HAIR) or "brow" (eyebrows → CosmeticsCatalog.BROWS).
const CATEGORY_HAIR: StringName = &"hair"
const CATEGORY_BROW: StringName = &"brow"

@export var schema_version: int = SCHEMA_VERSION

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

@export_group("Dye")
## Per-surface dye / finish overrides, consumed at attach time by PlayerAvatar → ClothingDyer — the same
## shape OutfitItem.material_maps uses ({ "surfaces": { <key>: {albedo, metallic, roughness, emission,
## emission_energy} }, "dye": {…} }). This is how the Clothing Editor's Hair mode ships a recoloured
## hairstyle variant that reuses the base mesh. EMPTY (the default) means "no dye" — the worn hair is
## tinted by the creator's single hair-colour picker instead. A dyed variant ignores that picker.
@export var material_maps: Dictionary = {}
## Uniform fit scale applied to the worn cosmetic at attach time (1.0 = as authored).
@export var fit_scale: float = 1.0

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


## Builds a mod CosmeticItem from a cosmetics.json entry (ModLoader._load_mod_cosmetics). The id is
## prefixed "mod_<mod_id>_" like the parallel character / outfit mod content, so a mod hairstyle can't
## collide with a core one. The `file` references a glb under CosmeticsCatalog.FITTED_COSMETIC_DIR (a mod
## that only dyes a SHIPPED base hair just names the base's glb — it ships no mesh). Returns null when
## malformed.
static func from_json(data: Dictionary, mod_id: String) -> CosmeticItem:
	var raw_id: String = str(data.get("id", "")).strip_edges()
	if raw_id == "":
		push_warning("CosmeticItem: mod '%s' has a cosmetic with no id; skipped." % mod_id)
		return null
	var item := CosmeticItem.new()
	item.schema_version = SCHEMA_VERSION
	item.id = StringName("mod_%s_%s" % [mod_id, raw_id])
	item.display_name = str(data.get("display_name", raw_id))
	item.category = StringName(str(data.get("category", CATEGORY_HAIR)))
	item.file = str(data.get("file", ""))
	item.fit_scale = float(data.get("fit_scale", 1.0))
	if data.get("material_maps", null) is Dictionary:
		item.material_maps = (data.get("material_maps") as Dictionary).duplicate(true)
	if item.file == "":
		push_warning("CosmeticItem: mod '%s' cosmetic '%s' has no file; skipped." % [mod_id, raw_id])
		return null
	return item
