## HarvestInventoryAdapter — the ONLY bridge between the signal-only harvesting framework and
## this game's inventory. It listens to a DropTable's `resource_dropped` signal and routes each
## drop into InventoryManager, translating the abstract ResourceType into a concrete item id +
## stack amount via the ResourceType maps.
##
## This is plumbing, not policy: the resource→item mapping lives in ResourceType (data); the
## adapter only multiplies the stack and calls add_item. Because it is a plain RefCounted that
## connects to a signal, a HarvestableStructure can opt in (default) or skip it entirely for a
## pure-signal, inventory-free build.
class_name HarvestInventoryAdapter
extends RefCounted


## Wire this adapter to a DropTable. Safe to call once per structure.
func attach(drop_table: DropTable) -> void:
	if drop_table == null:
		return
	if not drop_table.resource_dropped.is_connected(_on_resource_dropped):
		drop_table.resource_dropped.connect(_on_resource_dropped)


func detach(drop_table: DropTable) -> void:
	if drop_table != null and drop_table.resource_dropped.is_connected(_on_resource_dropped):
		drop_table.resource_dropped.disconnect(_on_resource_dropped)


func _on_resource_dropped(resource_type: ResourceType.Type, amount: int, _world_position: Vector3) -> void:
	var item_id: String = ResourceType.item_id_for(resource_type)
	var stack: int = ResourceType.amount_for(resource_type) * amount
	# InventoryManager is the canonical sink; guard so the framework still works in tests /
	# scenes where the autoload isn't present.
	if Engine.has_singleton("InventoryManager") or _has_inventory_autoload():
		InventoryManager.add_item(item_id, stack)


func _has_inventory_autoload() -> bool:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return false
	return tree.root.has_node("InventoryManager")
