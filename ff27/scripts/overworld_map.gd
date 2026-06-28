## OverworldMap — root of a swappable overworld map scene.
##
## A map bundles the ground plane (TerrainGenerator), the procedural / placed scenery
## (WorldBuilder), and one or more spawn points. It is instanced under the shell's
## MapContainer; the persistent shell (player, camera, HUD, managers) lives above it and is
## reused across every map. Swapping maps frees this subtree and instances another one.
##
## The map registers itself with MapContext as it enters the tree, so shell systems resolve
## the active map (its terrain / world builder also self-register by group). The terrain and
## world builder stay siblings under this node, so their intra-map links keep working unchanged.
class_name OverworldMap
extends Node3D

## Stable id used to key per-map save data (build layouts, etc.) in later phases.
@export var map_id: StringName = &"festival"
## Human-readable name for HUD / debug.
@export var display_name: String = "Festival Grounds"
## Per-map zone layout (cells, connectivity, spawn cell). Read through ZoneData via
## MapContext. Leave null to use ZoneData's built-in default layout (the festival grounds).
@export var definition: MapDefinition
## Spawn used when no named spawn is requested. Falls back to the first SpawnPoints child,
## then to this node's own origin.
@export var default_spawn_path: NodePath


func _enter_tree() -> void:
	add_to_group("overworld_map")
	# Register before sibling _ready runs so MapContext.active_map / map_root resolve here.
	if MapContext.instance:
		MapContext.instance.register_active_map(self)


func _exit_tree() -> void:
	if MapContext.instance:
		MapContext.instance.clear_active_map(self)


## True once this map's own content (landmarks it builds across frames, its ocean's first depth
## bake, etc.) is in place and the veil may lift. The base map builds nothing deferred, so it is
## ready immediately; maps that spread their landmark build over frames (e.g. IslandMap) override
## this and report false until that build finishes. Polled by MapRouter._is_world_showable()
## alongside WorldBuilder.is_world_built() / ChunkManager.is_preload_ready().
func is_content_ready() -> bool:
	return true


## World transform for a named spawn point (a child of SpawnPoints), or the default spawn
## when the name is empty or not found. Used by the map router to seat the player on arrival.
## Hand-placed SpawnMarkers (build mode's Travel tab) are checked after the authored
## SpawnPoints, so portals can target spawns authored entirely in-game.
func get_spawn(spawn_name: StringName = &"") -> Transform3D:
	if spawn_name != &"":
		var points: Node = get_node_or_null("SpawnPoints")
		if points:
			var marker: Node3D = points.get_node_or_null(String(spawn_name)) as Node3D
			if marker:
				return marker.global_transform
		for node: Node in get_tree().get_nodes_in_group("spawn_marker"):
			var placed: SpawnMarker = node as SpawnMarker
			if placed and placed.spawn_name == spawn_name and is_ancestor_of(placed):
				# Markers sit on the ground; lift the arrival so the player never starts
				# embedded in the surface.
				return placed.global_transform.translated(Vector3(0.0, 2.0, 0.0))
	return get_default_spawn()


## World transform the player should spawn at when entering this map. Resolved without
## relying on @onready state so it is safe to call from another node's _ready.
func get_default_spawn() -> Transform3D:
	var marker: Node3D = null
	if not default_spawn_path.is_empty():
		marker = get_node_or_null(default_spawn_path) as Node3D
	if marker == null:
		var points: Node = get_node_or_null("SpawnPoints")
		if points and points.get_child_count() > 0:
			marker = points.get_child(0) as Node3D
	return marker.global_transform if marker else global_transform
