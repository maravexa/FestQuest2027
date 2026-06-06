## MapContext — runtime registry for the active overworld map's world nodes.
##
## The persistent overworld shell owns one MapContext. Shell systems that need to reach
## *into the active map* — build mode (terrain sculpt, scenery delete, object spawning),
## the zone manager, gates, the day/night cycle — query the live map through this seam
## instead of reaching across the scene tree with hardcoded relative paths. When a map is
## swapped (Phase 5) only this registry is re-pointed; the shell systems are untouched.
##
## Resolution is lazy and group-based, so it works whether the map nodes sit at the scene
## root (today) or nested under a map container (after the map split). A map loader may also
## register nodes explicitly via register_map(); explicit references win over group lookup.
##
## This is a required shell component: place one MapContext node in every overworld-style
## scene. Access it from anywhere via MapContext.instance.
class_name MapContext
extends Node

## Emitted when the active map's registered nodes change (i.e. a map swap completes).
signal map_changed()

## The single live MapContext for the current overworld shell. Null outside the overworld.
static var instance: MapContext = null

# Explicit registrations (set by a map loader). When valid these win over group lookup.
var _player: CharacterBody3D = null
var _terrain: TerrainGenerator = null
var _world_builder: WorldBuilder = null
var _active_map: OverworldMap = null
var _active_map_def: MapDefinition = null
var _map_root: Node3D = null


## The player character. Resolved from the "player" group when not explicitly registered.
var player: CharacterBody3D:
	get:
		if is_instance_valid(_player):
			return _player
		_player = get_tree().get_first_node_in_group("player") as CharacterBody3D
		return _player

## The active map's terrain. Resolved from the "terrain" group when not registered.
var terrain: TerrainGenerator:
	get:
		if is_instance_valid(_terrain):
			return _terrain
		_terrain = get_tree().get_first_node_in_group("terrain") as TerrainGenerator
		return _terrain

## The active map's procedural world builder. Resolved from the "world_builder" group.
var world_builder: WorldBuilder:
	get:
		if is_instance_valid(_world_builder):
			return _world_builder
		_world_builder = get_tree().get_first_node_in_group("world_builder") as WorldBuilder
		return _world_builder

## The active OverworldMap node, when the scene uses the map-container layout. Resolved
## from the "overworld_map" group when not explicitly registered. Null in flat layouts.
var active_map: OverworldMap:
	get:
		if is_instance_valid(_active_map):
			return _active_map
		_active_map = get_tree().get_first_node_in_group("overworld_map") as OverworldMap
		return _active_map

## The active map's layout definition. Prefers an explicit registration, else the active
## OverworldMap's exported definition. Null when no map supplies one — ZoneData then uses
## its built-in default layout.
var active_map_def: MapDefinition:
	get:
		if is_instance_valid(_active_map_def):
			return _active_map_def
		var m: OverworldMap = active_map
		return m.definition if m else null

## The Node3D the active map's content lives under. Build-mode placements are parented
## here so a map swap frees them as part of the map subtree. Prefers the active map node,
## then any explicit registration, then the terrain's parent (the flat-layout fallback).
var map_root: Node3D:
	get:
		var m: OverworldMap = active_map
		if is_instance_valid(m):
			return m
		if is_instance_valid(_map_root):
			return _map_root
		var t: TerrainGenerator = terrain
		return t.get_parent() as Node3D if t else null


func _enter_tree() -> void:
	# Claim the singleton before any sibling's _ready runs so early consumers resolve.
	instance = self


func _exit_tree() -> void:
	if instance == self:
		instance = null


## Register the active map's world nodes explicitly. Used by the map loader on every swap;
## pass null for map_root to fall back to the terrain's parent. Emits map_changed.
func register_map(p_terrain: TerrainGenerator, p_world_builder: WorldBuilder, p_map_root: Node3D = null) -> void:
	_terrain = p_terrain
	_world_builder = p_world_builder
	_map_root = p_map_root
	map_changed.emit()


## Register the persistent player. The player survives map swaps, so this is set once.
func register_player(p_player: CharacterBody3D) -> void:
	_player = p_player


## Emits map_changed so shell systems (compass, zone tracking, build mode, day/night) refresh
## against the freshly-registered map. Called by the map router once the new map is in the
## tree and the player has been reseated.
func notify_map_changed() -> void:
	map_changed.emit()


## Called by an OverworldMap as it enters the tree, so active_map / map_root resolve to it.
func register_active_map(p_map: OverworldMap) -> void:
	_active_map = p_map


## Called by an OverworldMap as it leaves the tree. Clears the cached terrain / world
## builder too, so the next access re-resolves against the incoming map.
func clear_active_map(p_map: OverworldMap) -> void:
	if _active_map == p_map:
		_active_map = null
		_active_map_def = null
		_terrain = null
		_world_builder = null
		_map_root = null
