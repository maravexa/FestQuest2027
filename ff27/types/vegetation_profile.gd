## VegetationProfile — Quality / Performance tuning bundle for the vegetation system (Phase 1, inert).
##
## Bundles the knobs the Phase-2 dormant-buffer / promotion / LOD pipeline will read. Authored to
## .tres (see vegetation_profile_quality.tres / vegetation_profile_performance.tres). NOTHING
## references it yet. Starting values are tunable — re-tune against Pause → Performance → Measure
## Scene Costs once the dormant MultiMesh buffer exists.
##
## Content/asset data only — never save data (FF27SaveManager must never touch it).
class_name VegetationProfile
extends Resource

@export_group("Identity")
@export var profile_name: String

@export_group("Generation")
@export var tree_gen_mode: int = VegetationEnums.TreeGenMode.BAKED_POOL

@export_group("Lifecycle radii")
## Dormant → active-intact promotion radius (world units).
@export var promotion_radius: float = 30.0
## Harvest reach (world units).
@export var interaction_range: float = 2.5

@export_group("LOD / density")
## Spatial render-cell size (world units) for the dormant-pool MultiMesh sub-bucketing: each cell is its
## own MultiMeshInstance3D so visibility_range culls distant cells. 96 = half the 192-unit chunk grid.
@export var spatial_cell_size: float = 96.0
## Distance bands (near→far) for LOD transitions.
@export var lod_distances: PackedFloat32Array = PackedFloat32Array([60.0, 140.0])
## Seed-pool size per LOD band (far, mid, near).
@export var seed_pool_size_by_lod: PackedInt32Array = PackedInt32Array([1, 3, 8])
@export var background_density_mult: float = 1.0
@export var foliage_quad_budget: int = 0
@export var vegetation_casts_shadows: bool = true

@export_group("Caps (mirror current)")
## Mirrors VegetationSuccession.GLOBAL_CAP.
@export var global_instance_cap: int = 5400
## Mirrors VegetationSuccession.LAYER_BUCKET_CAPS.
@export var layer_bucket_caps: PackedInt32Array = PackedInt32Array([3, 3, 9, 9, 9, 0, 12, 6, 3, 5])
