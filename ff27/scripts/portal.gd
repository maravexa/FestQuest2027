## Portal — a circular gateway that hot-swaps the active overworld map when the player walks
## through it, via MapRouter.load_map(). Drop a Portal into any map scene and set
## target_map_id (and optionally target_spawn, the name of a SpawnPoints child on the
## destination map) per placement.
##
## The RED variant (portal_red.tscn) sets intra_map: instead of routing to another map it
## teleports the player to target_spawn on the CURRENT map — no reload, no map swap.
class_name Portal
extends Area3D

## Map to travel to. Must be registered in MapRouter.map_scenes. Ignored when intra_map.
@export var target_map_id: StringName = &"festival"
## Named spawn on the destination map (a SpawnPoints child). Empty = the map's default spawn.
@export var target_spawn: StringName = &""
## Intra-map portal (the red variant): teleports the player to target_spawn on the current
## map instead of loading target_map_id. The blue inter-map portal leaves this false.
@export var intra_map: bool = false
## Grace period after spawning before the portal can fire, so arriving beside a portal after a
## swap does not immediately bounce the player back.
@export var arm_delay: float = 0.6
## Degrees/second the portal membrane spins — purely cosmetic.
@export var spin_speed: float = 40.0

@onready var _membrane: Node3D = $Membrane

var _armed: bool = false


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	# Arm after a beat so a player spawned near a portal isn't instantly swept through it.
	await get_tree().create_timer(arm_delay).timeout
	_armed = true


func _process(delta: float) -> void:
	if _membrane:
		_membrane.rotate_object_local(Vector3.UP, deg_to_rad(spin_speed) * delta)


func _on_body_entered(body: Node3D) -> void:
	if not _armed or not (body is CharacterBody3D):
		return
	if intra_map:
		# Teleport within the current map. Deferred: a body must not be moved from inside
		# its own body_entered physics callback.
		call_deferred("_teleport_within_map", body)
		return
	var routers: Array[Node] = get_tree().get_nodes_in_group("map_router")
	if routers.is_empty():
		push_warning("Portal: no MapRouter found in the scene")
		return
	# Defer the swap: the transition frees this portal's own map (this Area3D included) when it
	# runs load_map, which must not happen while we're still inside its body_entered signal.
	# transition_to fades to a LOADING veil, runs the swap behind it, and fades back in once the
	# destination's world has streamed in — so a multi-second load reads as loading, not a crash.
	routers[0].call_deferred("transition_to", target_map_id, target_spawn)


## Reseats `body` at this map's target_spawn (a SpawnPoints child or a hand-placed
## SpawnMarker; empty = the default spawn) without reloading the map.
func _teleport_within_map(body: Node3D) -> void:
	var map: OverworldMap = MapContext.instance.active_map if MapContext.instance else null
	if map == null:
		push_warning("Portal: no active map to teleport within")
		return
	if body is CharacterBody3D:
		(body as CharacterBody3D).velocity = Vector3.ZERO
	body.global_transform = map.get_spawn(target_spawn)
