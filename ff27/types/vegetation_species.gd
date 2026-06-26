## VegetationSpecies — authored data template for one vegetation species (Phase 1, inert).
##
## Consolidates a SceneAssetRegistry plant entry (and its per-colour GLB variants) into one content
## resource, ready for the Phase-2 dormant-MultiMesh / promotion pipeline to migrate onto. NOTHING in
## the live pipeline references this yet.
##
## Null-safe: every field defaults to a value that reproduces today's behaviour. In particular the
## growth_* arrays default empty, which callers must read as the legacy uniform scale — see
## legacy_scale(), which matches SceneAssetRegistry.growth_mult_for() (scene_asset_registry.gd:137-149).
##
## Content/asset data only: authored to .tres, NEVER save data — FF27SaveManager must never touch it
## (same boundary as shared/art/art_focus.gd).
class_name VegetationSpecies
extends Resource

@export_group("Identity")
@export var id: StringName
@export var display_name: String
## ZoneProfiles.LAYER_* int (0 = tall trees … 9 = aquatic). Not re-enumerated here on purpose.
@export var layer: int = 0
@export var growth_archetype: int = VegetationEnums.Archetype.SHRUB
## Mirrors the existing SceneAssetRegistry "subtype" (e.g. &"vegetation").
@export var subtype: StringName

@export_group("Art / Mesh")
## res:// GLB paths. TREE: [sapling, mature]; every other archetype: [single]. Empty = none yet.
@export var stage_meshes: Array[String] = []
## Existing "scale" field.
@export var base_scale: float = 1.0
## Existing "model_height" (uniform-fit target height, world units); 0 = no fit.
@export var model_height: float = 0.0
## Existing "model_keep_overlay" container names kept visible over the GLB (e.g. &"Berries").
@export var keep_overlay: Array[StringName] = []
## The interactive Harvestable* prop scene (the registry "scene") instantiated on PROMOTION (Phase 4c);
## "" = none / decorative. Closes the scene-field gap from VEGETATION_SCHEMA_MAPPING.md §2. Backward-safe.
@export var active_scene: String = ""
## Aquatic plants (reeds / cattails) carry NO GLB — their mesh is built procedurally by
## AquaticMeshBuilder. Empty = not aquatic; &"reed" / &"cattail" select the blade fan the
## VegetationMeshBaker sources when stage_meshes is empty (Phase 4d). Mirrors the registry "aquatic_kind".
@export var aquatic_kind: StringName = &""

@export_group("Variety")
## Per-instance tint pool (biome / variant colours). Empty = no tint (legacy single-colour look).
@export var tint_palette: Array[Color] = []
## Per-instance HSV jitter ranges (h, s, v).
@export var hsv_jitter: Vector3 = Vector3.ZERO
@export var rotation_y_random: bool = true
## ± fraction of base scale.
@export var scale_jitter: float = 0.0
@export var tilt_max_deg: float = 0.0

@export_group("Growth (data only; empty = legacy)")
## Length 0 or 10. Empty ⇒ use legacy_scale(level).
@export var growth_scale_by_level: PackedFloat32Array = PackedFloat32Array()
## TREE: level(s) at which stage_meshes advances its index. Empty = single stage.
@export var growth_stage_thresholds: PackedInt32Array = PackedInt32Array()
## CLUMP: instance count per level. Empty = single instance.
@export var clump_count_by_level: PackedInt32Array = PackedInt32Array()
## SHRUB (optional): foliage density per level.
@export var foliage_density_by_level: PackedFloat32Array = PackedFloat32Array()

@export_group("Harvest")
## Mirrors existing "harvest" (e.g. &"wood", &"stone"); empty = not directly harvested.
@export var harvest_kind: StringName
## Mirrors existing "yield_item" (minerals); empty = none / resolved by harvest logic.
@export var yield_item: StringName
## > 0 enables felling when standing height >= threshold; else trim-only.
@export var fell_height_threshold: float = 0.0
@export var trimmable: bool = false

@export_group("Migration provenance")
## SceneAssetRegistry ids this species consolidates (incl. collapsed per-colour GLB variants).
@export var source_asset_ids: Array[StringName] = []


## Null-safe legacy scale: level 1 → 0.5× … 10 → 5.0×.
## Matches SceneAssetRegistry.growth_mult_for() (scene_asset_registry.gd:137-149) so a migrated
## species with empty growth arrays behaves byte-identically to today.
static func legacy_scale(level: int) -> float:
	return 0.5 * float(clampi(level, 1, 10))
