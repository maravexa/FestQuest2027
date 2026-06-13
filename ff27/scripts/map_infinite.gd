## InfiniteMap — the endless procedurally generated biome overworld.
##
## MapRouter stamps the requested map_id (infinite_<seed>) onto this node before it
## enters the tree; the seed drives everything. Unlike the finite proc map there is no
## MapDefinition, no BuildLayout and no WorldBuilder: ChunkTerrain answers the shell's
## terrain queries from the pure BiomeMap functions, and ChunkManager streams terrain
## chunks (with their scatter, vines and region dungeon portals) around the player.
##
## The player ALWAYS spawns at the world centre (the origin), whatever biome or biome
## border the painter put there — that is the mode's contract.
class_name InfiniteMap
extends OverworldMap

## Spawn sits a little above the generated surface so the player never starts embedded.
const GROUND_CLEARANCE: float = 2.5

var _seed_value: int = 0


func _enter_tree() -> void:
	if map_id == &"" or not ProceduralMapRegistry.is_infinite_id(map_id):
		push_warning("InfiniteMap: no infinite map_id set — falling back to seed 0.")
		map_id = ProceduralMapRegistry.make_infinite_id(0)
	_seed_value = ProceduralMapRegistry.parse_seed(map_id)
	display_name = "Endless Biomes %d" % _seed_value
	# Install this map's generation config (biome roster + height/size presets, decoded from
	# the id) BEFORE any child reads the seed, so BiomeMap shapes the world to it. A plain
	# `infinite_<seed>` id decodes to the default config (every biome, normal shape).
	BiomeMap.set_active_config(ProceduralMapRegistry.parse_infinite_config(map_id))
	# Children read the seed in their _ready, which runs after this.
	(get_node("ChunkTerrain") as ChunkTerrain).seed_value = _seed_value
	var chunk_mgr: ChunkManager = get_node("ChunkManager") as ChunkManager
	chunk_mgr.seed_value = _seed_value
	# The map id keys per-chunk interaction persistence (ChunkStateStore) to this exact world.
	chunk_mgr.map_id = String(map_id)
	_build_spawn_points()
	super._enter_tree()


## One spawn marker at the world centre, seated on the biome-blended surface there.
func _build_spawn_points() -> void:
	var points: Node3D = Node3D.new()
	points.name = "SpawnPoints"
	add_child(points)
	var spawn: Marker3D = Marker3D.new()
	spawn.name = "DefaultSpawn"
	spawn.position = Vector3(0.0, BiomeMap.surface_height_at(_seed_value, 0.0, 0.0) + GROUND_CLEARANCE, 0.0)
	points.add_child(spawn)
	default_spawn_path = NodePath("SpawnPoints/DefaultSpawn")
