## OutfitItem — a versioned, wearable garment/equipment definition.
##
## An OutfitItem declares which body version it was authored for, which SlotRegistry slots it occupies,
## which base-body regions it hides (BodyRegion mask), how it adapts to a morphed body (`fit_mode`), which
## profile bones it rigidly mounts to (for non-skinned hard-surface pieces), and its material maps.
##
## `fit_mode` (Phase 2 auto-fit pipeline):
##   • SHIPS_MORPHS — the garment carries its OWN blendshapes named to MorphRegistry ids (hand-authored, or
##     the preferred path for hero outfits). The runtime just drives them from the body's weight set.
##   • AUTOFIT     — the garment shipped neutral and was wrapped + baked against body_v1 by the import tool
##     (tools/blender/autofit_outfit.py), producing the SAME morph-id blendshapes. At RUNTIME the two are
##     identical (skinned mesh + morph-id blendshapes driven in lockstep); the difference is purely at
##     author/import time (AUTOFIT runs the wrap; SHIPS_MORPHS does not).
##
## KEY CONTRACT: a garment's blendshapes are named to the same MorphRegistry ids as the body, so one weight
## set (the body's composed morphs) drives body AND cloth together — see HumanoidBodyShape + HumanoidOutfit.
##
## Versioned like the card-data resources: bump `schema_version` + extend migrate() on a shape change.
class_name OutfitItem
extends Resource

const SCHEMA_VERSION: int = 3

## Magnitude sentinel: skin_offset < 0 means "use HumanoidOutfit.DEFAULT_SKIN_OFFSET".
const SKIN_OFFSET_DEFAULT: float = -1.0

## How a garment adapts to a morphed body. Stored as the int value (additive-only; never renumber).
enum FitMode {
	SHIPS_MORPHS = 0,  ## carries its own morph-id blendshapes; deforms with the body automatically.
	AUTOFIT = 1,       ## wrapped + baked against body_v1 at import time, producing the same blendshapes.
}

@export var schema_version: int = SCHEMA_VERSION

@export_group("Identity")
@export var id: StringName = &""
@export var display_name: String = ""

@export_group("Compatibility")
## The body version this garment was authored against. CharacterAssembler / the equip path gate on
## CharacterStandard.is_current_body_version() so a mismatched garment fails loud, not silent.
@export var target_body_version: StringName = CharacterStandard.BODY_VERSION

@export_group("Slots & Hiding")
## SlotRegistry ids this item occupies. Two items conflict when their packed occupancy masks intersect
## (SlotRegistry.pack_occupancy).
@export var occupied_slots: Array[StringName] = []
## BodyRegion bitmask of base-body regions this item replaces (so the body is suppressed underneath). May
## differ from the slots' default_hide (e.g. a crop top hides less than the BODY slot default).
@export var hide_mask: int = BodyRegion.NONE
## Inward skin-offset magnitude (metres) applied to covered-region body skin at the cloth boundary so tight
## cloth wins the z-fight. < 0 = use HumanoidOutfit.DEFAULT_SKIN_OFFSET; 0 = none; tune up for puffy cloth.
@export var skin_offset: float = SKIN_OFFSET_DEFAULT

@export_group("Fit")
@export var fit_mode: FitMode = FitMode.SHIPS_MORPHS
## The MorphRegistry channels whose blendshapes this garment carries (the import tool records what it baked;
## a SHIPS_MORPHS author lists what they authored). INFORMATIONAL — the runtime drives by blendshape-name
## match regardless — but lets tools validate coverage and the equip path warn on a missing channel. Empty
## = "whatever blendshapes the mesh happens to carry".
@export var driven_channels: Array[StringName] = []
## Profile (skeleton_v1) bone names this item rigidly mounts to, for HARD-SURFACE pieces that don't skin
## (a helmet → ["Head"], a pauldron → ["LeftShoulder"]). Skinned garments leave this empty and bind by
## bone name across the whole skeleton instead.
@export var rigid_attach_bones: Array[StringName] = []

@export_group("Assets")
## The garment part mesh resource paths (res:// PackedScene/GLB, or user:// GLB for a mod).
@export var mesh_paths: Array[String] = []
## Per-surface dye / finish overrides, consumed by the equip path (HumanoidOutfit → ClothingDyer). This is
## how ONE base garment GLB ships a dozen recoloured variants from the Clothing Editor without re-exporting
## the mesh. Shape:
##   {
##     "surfaces": {                              # what the runtime applies (keyed by ClothingDyer.surface_key)
##       "<surface_key>": {
##         "albedo": "#rrggbbaa",                 # tint multiplied onto the imported albedo (optional)
##         "metallic": 0.0, "roughness": 1.0,     # finish (optional)
##         "emission": "#rrggbb", "emission_energy": 0.0,  # glow (optional)
##       }, …
##     },
##     "dye": { … }                               # OPTIONAL editor-reconstruction block (roles/colors/finish
##                                                #  per MAIN/ALT/ACCENT) — ignored by the runtime.
##   }
## An empty map (the default) is a no-op: the garment renders with its imported materials untouched.
@export var material_maps: Dictionary = {}

@export_group("Display")
## Uniform fit scale applied to the worn cloth at attach time (1.0 = as authored — the bone-name rebind
## already matches the rig's scale; this is a deliberate looser / tighter / chunkier nudge, the Clothing
## Editor's "scale" knob). Mirrors OutfitDefinition.fit_scale for the conformed Phase-2 path.
@export var fit_scale: float = 1.0


## True when this item targets the build's current body version (a precondition for a correct fit).
func fits_current_body() -> bool:
	return CharacterStandard.is_current_body_version(target_body_version)


## The packed slot-occupancy mask for conflict tests (see SlotRegistry.pack_occupancy).
func occupancy_mask() -> int:
	return SlotRegistry.pack_occupancy(occupied_slots)


## True when this item and `other` contend for any slot.
func conflicts_with(other: OutfitItem) -> bool:
	return other != null and (occupancy_mask() & other.occupancy_mask()) != 0


## The draw/resolve layer for this item — the MAX layer of its occupied slots (outermost wins), so a jacket
## (body+arms) sorts over a shirt. SlotRegistry layer order; 0 when it occupies no known slot.
func draw_layer() -> int:
	var best: int = 0
	for slot: StringName in occupied_slots:
		best = maxi(best, SlotRegistry.layer_of(slot))
	return best


## Builds a mod OutfitItem from an outfits.json entry flagged `"conforming": true` — a garment the modder
## pre-baked through tools/blender/autofit_outfit.py (so its glb already carries the morph-id blendshapes,
## i.e. SHIPS_MORPHS at runtime). The id is prefixed "mod_<mod_id>_" to match the parallel OutfitDefinition
## ModLoader registers for the same entry (so EquipmentData sees it as a skinned, equippable outfit and the
## Phase-2 resolver finds the conforming OutfitItem). `mod_path` resolves bare part filenames to the mod
## folder (user://) so the glb ships alongside outfits.json. Returns null when malformed.
static func from_json(data: Dictionary, mod_id: String, mod_path: String) -> OutfitItem:
	var raw_id: String = str(data.get("id", "")).strip_edges()
	if raw_id == "":
		push_warning("OutfitItem: mod '%s' has a conforming outfit with no id; skipped." % mod_id)
		return null
	var item := OutfitItem.new()
	item.schema_version = SCHEMA_VERSION
	item.id = StringName("mod_%s_%s" % [mod_id, raw_id])
	item.display_name = str(data.get("display_name", raw_id))
	item.fit_mode = FitMode.SHIPS_MORPHS  # a mod ships the already-baked glb; the runtime just drives it.
	item.skin_offset = float(data.get("skin_offset", SKIN_OFFSET_DEFAULT))
	item.occupied_slots = _to_sn_array(data.get("slots", [&"body"]))
	item.driven_channels = _to_sn_array(data.get("driven_channels", []))
	if data.has("hides"):
		item.hide_mask = BodyRegion.from_string_array(data.get("hides", []))
	else:
		item.hide_mask = BodyRegion.BELOW_NECK  # default: a full-body outfit replaces the below-neck body
	item.mesh_paths = _resolve_paths(data.get("mesh_paths", data.get("parts", [])), mod_path)
	item.fit_scale = float(data.get("fit_scale", 1.0))
	if data.get("material_maps", null) is Dictionary:
		item.material_maps = (data.get("material_maps") as Dictionary).duplicate(true)
	if item.mesh_paths.is_empty():
		push_warning("OutfitItem: mod '%s' outfit '%s' has no mesh; skipped." % [mod_id, raw_id])
		return null
	return item


## A StringName array from a JSON list (skips blanks).
static func _to_sn_array(raw: Variant) -> Array[StringName]:
	var out: Array[StringName] = []
	if raw is Array:
		for v: Variant in raw:
			var s: String = str(v).strip_edges()
			if s != "":
				out.append(StringName(s))
	return out


## Resolves a JSON path list to absolute paths: res:// / user:// kept; a bare filename joins onto the mod
## folder so a mod ships its glb alongside outfits.json (mirrors OutfitRegistry._resolve_parts).
static func _resolve_paths(raw: Variant, mod_path: String) -> Array[String]:
	var out: Array[String] = []
	if raw is Array:
		for p: Variant in raw:
			var s: String = str(p).strip_edges()
			if s == "":
				continue
			out.append(s if (s.begins_with("res://") or s.begins_with("user://")) else mod_path.path_join(s))
	return out


## Migration. v1 → v2 added `skin_offset` and `driven_channels`; v2 → v3 added `material_maps` (dye/finish)
## and `fit_scale`. Every added field defaults safely, so older data upgrades by passing through (Godot
## fills the new exports with their defaults on load).
static func migrate(data: Dictionary, from_version: int) -> Dictionary:
	var out: Dictionary = data.duplicate(true)
	if from_version < 2:
		if not out.has("skin_offset"):
			out["skin_offset"] = SKIN_OFFSET_DEFAULT
		if not out.has("driven_channels"):
			out["driven_channels"] = []
	if from_version < 3:
		if not out.has("material_maps"):
			out["material_maps"] = {}
		if not out.has("fit_scale"):
			out["fit_scale"] = 1.0
	out["schema_version"] = SCHEMA_VERSION
	return out
