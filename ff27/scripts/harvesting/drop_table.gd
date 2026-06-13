## DropTable — the single, signal-only seam through which every harvested piece announces a
## resource drop. It deliberately knows NOTHING about inventory, items, or the world; it just
## emits `resource_dropped`. Listeners (HarvestInventoryAdapter, VFX, quest trackers, …)
## decide what a drop means. This keeps the harvesting framework portable: rip out the adapter
## and the framework still runs, it just drops into the void.
##
## Usage: a HarvestableStructure owns one DropTable instance and connects the adapter to it
## (or to the shared singleton). `spawn_drop` is the one call site.
class_name DropTable
extends RefCounted

## Emitted once per harvested piece. `resource_type` is a ResourceType.Type; `world_position`
## is where the piece sat, for spawning pickups / floating text.
signal resource_dropped(resource_type: ResourceType.Type, amount: int, world_position: Vector3)


## Announce that `amount` units of `resource_type` dropped at `position`. Signal-only.
func spawn_drop(resource_type: ResourceType.Type, amount: int, position: Vector3) -> void:
	if amount <= 0:
		return
	resource_dropped.emit(resource_type, amount, position)
