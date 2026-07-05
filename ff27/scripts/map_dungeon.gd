## DungeonMap — the generic map scene every procedural dungeon mini-map loads into.
##
## MapRouter stamps the requested map_id (dungeon_<seed>_<index>) onto this node before it
## enters the tree. The flat single-territory MapDefinition resolves here (PlazaMap pattern);
## the actual geometry — a MULTI-LEVEL dungeon of rooms, corridors, rise-1/run-2 ramps, stacked
## walls, a floor-tile ceiling, cube obstacles and torch lights — is built from the modular GLB
## kit by ModularDungeonBuilder and map-parented in _ready (no BuildLayout / canyon walls).
##
## A dungeon is a self-contained dark INTERIOR: DayNightCycle detects dungeon map ids and swaps
## the overworld sun/sky/fog/clouds for a dark static environment, so the torches light the space.
##
## The spawn room is always level 0, so the spawn marker + return portal seat on the floor with a
## fixed GROUND_CLEARANCE. One return portal stands in the spawn room, sending the player back to
## the parent overworld's FromDungeon<index> marker (created beside the entry portal).
class_name DungeonMap
extends OverworldMap

const PORTAL_SCENE: PackedScene = preload("res://ff27/scenes/portal.tscn")
const GROUND_CLEARANCE: float = 2.0

var _seed_value: int = 0
var _index: int = 0
## The deterministic tile layout (rooms / floor cells / spawn / exit) — computed once in _enter_tree so
## both the spawn marker and the geometry build (in _ready) agree. See ModularDungeonBuilder.
var _plan: Dictionary = {}


func _enter_tree() -> void:
	if map_id == &"" or not ProceduralMapRegistry.is_dungeon_id(map_id):
		push_warning("DungeonMap: no dungeon map_id set — falling back to dungeon_0_0.")
		map_id = ProceduralMapRegistry.make_dungeon_id(0, 0)
	_seed_value = ProceduralMapRegistry.parse_seed(map_id)
	_index = ProceduralMapRegistry.parse_dungeon_index(map_id)
	if definition == null:
		definition = ProceduralMapRegistry.definition_for(map_id)
	if definition:
		display_name = definition.display_name
	_plan = ModularDungeonBuilder.plan(_seed_value, _index)
	_build_spawn_points()
	super._enter_tree()


func _build_spawn_points() -> void:
	var points: Node3D = Node3D.new()
	points.name = "SpawnPoints"
	add_child(points)
	var spawn: Marker3D = Marker3D.new()
	spawn.name = "DefaultSpawn"
	spawn.position = (_plan["spawn"] as Vector3) + Vector3(0.0, GROUND_CLEARANCE, 0.0)
	points.add_child(spawn)
	default_spawn_path = NodePath("SpawnPoints/DefaultSpawn")


func _ready() -> void:
	# Entering a NEVER-seen dungeon grants one-time "explore" XP (deduped by map_id in CharacterProgression).
	if CharacterProgression.mark_dungeon_visited(map_id):
		CharacterProgression.add_xp(CharacterProgression.XP_DUNGEON)

	# The modular tile geometry (merged floors + walls + dressing) — built here, parented to the map.
	add_child(ModularDungeonBuilder.build_node(_seed_value, _index, _plan))

	var portal: Portal = PORTAL_SCENE.instantiate() as Portal
	# Region dungeons entered from the infinite overworld route home to it; the
	# infinite map has no FromDungeon markers, so the named-spawn lookup falls back to
	# its DefaultSpawn at the world centre (a documented v1 limitation).
	if ProceduralMapRegistry.is_infinite_dungeon_id(map_id):
		portal.target_map_id = ProceduralMapRegistry.make_infinite_id(_seed_value)
	elif ProceduralMapRegistry.is_island_dungeon_id(map_id):
		# Route home to the SAME island variant the trapdoor/portal came from (e.g. the tutorial island),
		# carried as the template token on the dungeon id.
		portal.target_map_id = ProceduralMapRegistry.make_island_id(_seed_value,
			ProceduralMapRegistry.parse_island_dungeon_template(map_id))
	else:
		portal.target_map_id = ProceduralMapRegistry.make_overworld_id(_seed_value)
	portal.target_spawn = StringName("FromDungeon%d" % _index)
	add_child(portal)
	# Return portal stands in the spawn room, a tile to the side so the player never lands on its trigger.
	portal.position = (_plan["spawn"] as Vector3) + Vector3(ModularDungeonBuilder.TILE, GROUND_CLEARANCE, 0.0)
