## MapRouter — swaps the active overworld map at runtime while the shell persists.
##
## The shell (player, camera, HUD, managers, MapContext) lives above MapContainer and is
## reused across every map. load_map() tears down the current map subtree, instances the
## requested one under MapContainer, reseats the player at its spawn, and notifies MapContext
## so the seam re-resolves and shell systems (compass, zone tracking, build mode, day/night)
## refresh themselves off MapContext.map_changed. Terrain, scenery, gates, NPCs and build-mode
## placements all live inside the map, so freeing it cleans them up.
##
## Triggering: call load_map() from a portal, a zone gate, a debug action, or scripted events.
## It is API-only by design so map transitions stay an explicit gameplay decision.
class_name MapRouter
extends Node

signal map_load_started(map_id: StringName)
signal map_load_completed(map_id: StringName)

## Node3D the map instances are parented under.
@export var map_container_path: NodePath

## map_id -> scene path. Author additional maps here, or call register_map_scene() at runtime.
@export var map_scenes: Dictionary = {
	&"festival": "res://ff27/scenes/maps/map_festival.tscn",
	&"plaza": "res://ff27/scenes/maps/map_plaza.tscn",
}

## Id of the map currently loaded under the container.
var current_map_id: StringName = &""


func _ready() -> void:
	add_to_group("map_router")
	# Adopt whatever map the scene shipped with as the current one.
	var ctx: MapContext = MapContext.instance
	if ctx and ctx.active_map:
		current_map_id = ctx.active_map.map_id


## Registers (or overrides) a map_id -> scene path mapping at runtime.
func register_map_scene(map_id: StringName, scene_path: String) -> void:
	map_scenes[map_id] = scene_path


## Swaps to map_id, seating the player at spawn_name (or the map's default spawn). Safe to
## call from gameplay. No-ops with a warning on a bad id or misconfiguration.
func load_map(map_id: StringName, spawn_name: StringName = &"") -> void:
	if not map_scenes.has(map_id):
		push_warning("MapRouter: unknown map_id '%s'" % map_id)
		return
	var container: Node = get_node_or_null(map_container_path)
	if container == null:
		push_warning("MapRouter: map_container_path is unset or invalid")
		return
	var scene: PackedScene = load(map_scenes[map_id]) as PackedScene
	if scene == null:
		push_warning("MapRouter: could not load scene for '%s'" % map_id)
		return

	map_load_started.emit(map_id)

	# Tear down the current map. remove_child fires OverworldMap._exit_tree (clearing
	# MapContext), then queue_free deletes the subtree (terrain, scenery, placements, gates).
	for child: Node in container.get_children():
		container.remove_child(child)
		child.queue_free()

	# Instance the new map. add_child runs its _enter_tree (re-registering with MapContext)
	# and _ready (terrain build) synchronously, so the map is live below before we continue.
	var new_map: OverworldMap = scene.instantiate() as OverworldMap
	container.add_child(new_map)
	current_map_id = map_id

	# Reseat the persistent player at the new map's spawn before notifying, so zone tracking
	# and the compass read the correct position when they refresh.
	var ctx: MapContext = MapContext.instance
	if ctx and ctx.player and new_map:
		ctx.player.velocity = Vector3.ZERO
		ctx.player.global_transform = new_map.get_spawn(spawn_name)

	# Re-resolve the seam and fan the refresh out to the shell systems.
	if ctx:
		ctx.notify_map_changed()

	map_load_completed.emit(map_id)
