## IslandMap — the generated "Island Map" test scene (one big island in a square sea).
##
## MapRouter stamps the requested map_id (island_<seed>) onto this node before it enters the
## tree; everything else derives from that id. The MapDefinition (the sandy fallback cell grid)
## resolves here in _enter_tree — before OverworldMap registers with MapContext, mirroring
## ProceduralMap — so TerrainGenerator's _ready samples the island cells. The generated
## BuildLayout (radial island shape, biome territory mask, ground paint, palm/shrub vegetation
## mask) is applied afterwards by BuildModeController's restore path, exactly as a hand-saved
## layout would be.
##
## In _ready the scene drops a blue dungeon portal on each scattered islet (reachable across the
## water) and builds the stone fort + dock port procedurally — there are no fort/dock prop assets,
## so IslandStructures assembles them from low-poly primitives seated on the generated surface.
class_name IslandMap
extends OverworldMap

const PORTAL_SCENE: PackedScene = preload("res://ff27/scenes/portal.tscn")
## Markers and portals sit a little above the generated surface so the player and the membrane
## never start embedded in the ground (matching the procedural map).
const GROUND_CLEARANCE: float = 2.5
## How far each FromDungeon return marker stands from its islet portal, so a returning player
## lands beside the portal rather than back inside its trigger.
const RETURN_MARKER_OFFSET: float = 10.0

## One tropical, sunny-blue fog for the WHOLE island — DayNightCycle.refresh_zone_fog reads this and
## applies it to every biome (overriding the per-territory zone profiles), so the sea haze reads the
## same from the volcano to the lagoon and blends the endless ocean into the horizon. The tint is
## multiplied into the day/night phase fog colour; the density keeps the haze far enough to sail
## under yet near enough to hide the far edge of the endless sea.
const FOG_TINT: Color = Color(0.6, 1.0, 1.65)
const FOG_DENSITY_SCALE: float = 0.7

var _seed_value: int = 0
var _portal_points: Array[Vector3] = []


## The island's uniform tropical fog (see FOG_TINT). DayNightCycle calls this; returning a non-empty
## dictionary makes every biome on this map share one fog.
func fog_override() -> Dictionary:
	return {"tint": FOG_TINT, "density": FOG_DENSITY_SCALE}


func _enter_tree() -> void:
	if map_id == &"" or not ProceduralMapRegistry.is_island_id(map_id):
		push_warning("IslandMap: no island map_id set — falling back to seed 0.")
		map_id = ProceduralMapRegistry.make_island_id(0)
	_seed_value = ProceduralMapRegistry.parse_seed(map_id)
	if definition == null:
		definition = ProceduralMapRegistry.definition_for(map_id)
	if definition:
		display_name = definition.display_name
	_portal_points = IslandMapGenerator.island_portal_points(_seed_value, definition)
	_build_spawn_points()
	super._enter_tree()


## Creates the SpawnPoints container in code (the generic scene can't author per-seed marker
## positions): the default spawn on the docks, plus one return marker beside each islet portal.
func _build_spawn_points() -> void:
	var points: Node3D = Node3D.new()
	points.name = "SpawnPoints"
	add_child(points)

	var spawn: Marker3D = Marker3D.new()
	spawn.name = "DefaultSpawn"
	spawn.position = IslandMapGenerator.island_spawn_point(_seed_value, definition) + Vector3(0.0, GROUND_CLEARANCE, 0.0)
	points.add_child(spawn)
	default_spawn_path = NodePath("SpawnPoints/DefaultSpawn")

	for i in range(_portal_points.size()):
		var back: Marker3D = Marker3D.new()
		back.name = "FromDungeon%d" % i
		var beside: Vector3 = _portal_points[i] + Vector3(RETURN_MARKER_OFFSET, 0.0, 0.0)
		beside.y = IslandMapGenerator.surface_height(_seed_value, definition, beside.x, beside.z) + GROUND_CLEARANCE
		points.add_child(back)
		back.position = beside


func _ready() -> void:
	# A blue dungeon portal on each islet, routed to this seed's islet dungeons (which return
	# to FromDungeon<i> beside the portal — see IslandMapGenerator + DungeonMap).
	for i in range(_portal_points.size()):
		var portal: Portal = PORTAL_SCENE.instantiate() as Portal
		portal.target_map_id = ProceduralMapRegistry.make_island_dungeon_id(_seed_value, i)
		portal.target_spawn = &"DefaultSpawn"
		add_child(portal)
		portal.position = _portal_points[i] + Vector3(0.0, GROUND_CLEARANCE, 0.0)

	# The fort and the dock port, built from primitives (no fort/dock prop assets exist).
	IslandStructures.build(self, _seed_value, definition)
