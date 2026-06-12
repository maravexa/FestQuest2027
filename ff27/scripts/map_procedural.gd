## ProceduralMap — the generic map scene every generated overworld seed loads into.
##
## MapRouter stamps the requested map_id (procgen_<seed>) onto this node before it enters the
## tree; everything else derives from that id. The MapDefinition (zone layout the terrain
## builds from) is resolved here in _enter_tree — before OverworldMap registers with
## MapContext, mirroring PlazaMap — so TerrainGenerator's _ready samples the generated cells.
## The generated BuildLayout (deformation, paint, masks, dressing) is applied afterwards by
## BuildModeController's restore path, exactly as a hand-saved layout would be.
##
## Portals to this seed's dungeon mini-maps are scattered at generated points, each paired
## with a FromDungeon<i> return marker beside it so the round trip lands the player next to
## the portal they entered.
class_name ProceduralMap
extends OverworldMap

const PORTAL_SCENE: PackedScene = preload("res://ff27/scenes/portal.tscn")
## Markers and portals sit a little above the generated surface (matching the hand-authored
## maps' spawn markers) so the player and the membrane never start embedded in the ground.
const GROUND_CLEARANCE: float = 2.5
## How far each FromDungeon return marker stands from its portal — outside the portal's
## trigger box, so returning players don't immediately re-enter the dungeon.
const RETURN_MARKER_OFFSET: float = 12.0

var _seed_value: int = 0
var _portal_points: Array[Vector3] = []


func _enter_tree() -> void:
	if map_id == &"" or not ProceduralMapRegistry.is_procedural_id(map_id):
		push_warning("ProceduralMap: no procedural map_id set — falling back to seed 0.")
		map_id = ProceduralMapRegistry.make_overworld_id(0)
	_seed_value = ProceduralMapRegistry.parse_seed(map_id)
	if definition == null:
		definition = ProceduralMapRegistry.definition_for(map_id)
	if definition:
		display_name = definition.display_name
	_portal_points = MapGenerator.portal_points(_seed_value, definition)
	_build_spawn_points()
	super._enter_tree()


## Creates the SpawnPoints container in code (the generic scene can't author per-seed
## marker positions): the default spawn at the generated spawn point, plus one return
## marker beside each dungeon portal.
func _build_spawn_points() -> void:
	var points: Node3D = Node3D.new()
	points.name = "SpawnPoints"
	add_child(points)

	var spawn: Marker3D = Marker3D.new()
	spawn.name = "DefaultSpawn"
	spawn.position = MapGenerator.spawn_point(_seed_value, definition) + Vector3(0.0, GROUND_CLEARANCE, 0.0)
	points.add_child(spawn)
	default_spawn_path = NodePath("SpawnPoints/DefaultSpawn")

	for i in range(_portal_points.size()):
		var back: Marker3D = Marker3D.new()
		back.name = "FromDungeon%d" % i
		var beside: Vector3 = _portal_points[i] + Vector3(RETURN_MARKER_OFFSET, 0.0, 0.0)
		beside.y = MapGenerator.surface_height(_seed_value, definition, beside.x, beside.z) + GROUND_CLEARANCE
		points.add_child(back)
		back.position = beside


func _ready() -> void:
	for i in range(_portal_points.size()):
		var portal: Portal = PORTAL_SCENE.instantiate() as Portal
		portal.target_map_id = ProceduralMapRegistry.make_dungeon_id(_seed_value, i)
		portal.target_spawn = &"DefaultSpawn"
		add_child(portal)
		portal.position = _portal_points[i] + Vector3(0.0, GROUND_CLEARANCE, 0.0)
