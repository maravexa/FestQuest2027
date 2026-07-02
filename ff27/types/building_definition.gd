## BuildingDefinition — a player-hand-built structure: an ordered list of placed pieces (each a
## catalogue asset + a transform RELATIVE to the structure's origin) plus the metadata the map
## generator needs to spawn it. Authored in the in-world Building editor (build mode → "Save Structure")
## and written to res://ff27/data/buildings/<id>.tres via BuildingLibrary, mirroring the Cutscene/Theme
## "Save to Core" editors.
##
## At spawn time BuildingMeshMerger bakes the pieces into ONE optimised mesh (one surface per material)
## + a compound box collider, cached per building_id — so a hand-built fort renders as a single object,
## not a pile of tiny props. This is what replaces the AI-primitive biome structures (and the island's
## hand-coded fort/dock).
class_name BuildingDefinition
extends Resource

@export_group("Identity")
## Stable id + save key (slug of the name). Never reuse.
@export var building_id: StringName = &""
@export var display_name: String = ""

@export_group("Pieces")
## Each piece is a catalogue asset placed RELATIVE to the structure's origin (BuildPlacement.position /
## rotation are in structure-local space, not world space). Order is authoring order.
@export var pieces: Array[BuildPlacement] = []

@export_group("Spawning")
## Which biomes the map generator may spawn this structure in, ZoneData.Territory int → weight (>0).
## Empty = not auto-spawned (e.g. a one-off landmark placed explicitly, like the island fort).
@export var biome_weights: Dictionary = {}
## How far the structure's base sinks into the ground when seated (matches ChunkPopulator.STRUCTURE_SINK
## feel; a touch of sink hides small terrain gaps under the footprint).
@export var seat_sink: float = 0.3
## Distance-cull multiplier vs the base object cull range — landmarks stay visible further out.
@export var cull_mult: float = 2.2

@export_group("Baked (filled at save)")
## The structure's local-space bounds (computed from the pieces at save), for seating + culling without
## re-baking the mesh. Zero until first computed.
@export var bounds: AABB = AABB()


## True when this structure participates in by-biome auto-spawning.
func is_biome_spawnable() -> bool:
	return not biome_weights.is_empty()
