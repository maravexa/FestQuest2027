## ChunkTerrain — the infinite biome map's stand-in for TerrainGenerator.
##
## The shell reaches the active map's terrain through MapContext.terrain (typed
## TerrainGenerator), so the infinite map registers this subclass: it builds NOTHING
## itself — ChunkManager owns the streamed chunk meshes — and overrides the sampling
## surface with the pure BiomeMap / RoadNetwork functions:
##   • sample_territory → the painted biome (fog, zone HUD, vine grapes, scatter
##     gates all read the biome map through ZoneData.territory_at),
##   • get_height_at   → the biome-blended height field,
##   • sample_path     → the road network's mask,
##   • sample_vegetation / sample_color_at → sensible biome-map answers.
## Every inherited editing function (sculpt / paint / masks) safely no-ops on the
## empty vertex arrays and reports no edits, so build mode and the save pipeline see
## an untouched terrain — infinite-map terrain edits are not supported (v1).
class_name ChunkTerrain
extends TerrainGenerator

## The infinite map's generation seed. Set by InfiniteMap before children ready.
var seed_value: int = 0


func _ready() -> void:
	# Join the group MapContext resolves terrain from, but build no plane, walls or
	# overlays — the base generator's work belongs to ChunkManager's chunks here.
	add_to_group("terrain")


## The biome owning (x, z) — always a valid territory, so territory flavour works
## everywhere in the endless world.
func sample_territory(x: float, z: float) -> int:
	return BiomeMap.biome_at(seed_value, x, z)


## The biome-blended terrain height, auto-leveled where roads run over it — what the chunk meshes
## (and their collision) are built from, so anchoring NPCs / the player against it matches the drawn,
## road-leveled ground exactly.
func get_height_at(x: float, z: float) -> float:
	return BiomeMap.surface_height_at(seed_value, x, z)


## Vegetation coverage: the biome spawn tables decide what grows; the mask is open.
func sample_vegetation(_x: float, _z: float) -> float:
	return 1.0


## Road coverage from the deterministic region network.
func sample_path(x: float, z: float) -> float:
	return RoadNetwork.path_mask_at(seed_value, x, z)


## The blended biome ground colour (what the eyedropper would sample).
func sample_color_at(x: float, z: float) -> Color:
	return BiomeMap.ground_color_at(seed_value, x, z)
