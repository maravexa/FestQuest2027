## Portal — a circular gateway that hot-swaps the active overworld map when the player walks
## through it, via MapRouter.load_map(). Drop a Portal into any map scene and set
## target_map_id (and optionally target_spawn, the name of a SpawnPoints child on the
## destination map) per placement.
class_name Portal
extends Area3D

## Map to travel to. Must be registered in MapRouter.map_scenes.
@export var target_map_id: StringName = &"festival"
## Named spawn on the destination map (a SpawnPoints child). Empty = the map's default spawn.
@export var target_spawn: StringName = &""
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
	var routers: Array[Node] = get_tree().get_nodes_in_group("map_router")
	if routers.is_empty():
		push_warning("Portal: no MapRouter found in the scene")
		return
	# Defer the swap: load_map frees this portal's own map (this Area3D included), which must
	# not happen while we're still inside its body_entered signal.
	routers[0].call_deferred("load_map", target_map_id, target_spawn)
