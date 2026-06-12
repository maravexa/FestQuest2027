## SpawnMarker — a hand-placeable named spawn point (build mode's "Travel" tab). Portals
## reference it by name through their target_spawn: OverworldMap.get_spawn falls back to the
## "spawn_marker" group when a requested name isn't one of the map's authored SpawnPoints
## children. The emissive beam makes the marker easy to spot while editing; it has no
## gameplay behaviour of its own.
class_name SpawnMarker
extends Node3D

## The name portals reference via target_spawn.
@export var spawn_name: StringName = &"Custom"


func _enter_tree() -> void:
	add_to_group("spawn_marker")
