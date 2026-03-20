## ResourceInventory — tracks crafting material stacks for FF27 gear crafting.
## Resources drop immediately from tactical battles (invariant #10).
extends Node

## Dictionary: StringName resource_id → int quantity
var _stacks: Dictionary = {}

## Adds a quantity of the given resource.
func add_resource(resource_id: StringName, quantity: int) -> void:
	if _stacks.has(resource_id):
		_stacks[resource_id] += quantity
	else:
		_stacks[resource_id] = quantity

## Returns the quantity of a resource, 0 if not held.
func get_quantity(resource_id: StringName) -> int:
	return _stacks.get(resource_id, 0)

## Attempts to consume a quantity of the resource. Returns false if insufficient.
func consume_resource(resource_id: StringName, quantity: int) -> bool:
	if get_quantity(resource_id) < quantity:
		return false
	_stacks[resource_id] -= quantity
	if _stacks[resource_id] <= 0:
		_stacks.erase(resource_id)
	return true

## Returns all held resource ids.
func get_all_resource_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for k: StringName in _stacks.keys():
		ids.append(k)
	return ids

func serialize() -> Dictionary:
	var data: Dictionary = {}
	for k: StringName in _stacks.keys():
		data[str(k)] = _stacks[k]
	return {"stacks": data}

func deserialize(data: Dictionary) -> void:
	_stacks.clear()
	for k: String in data.get("stacks", {}).keys():
		_stacks[StringName(k)] = data["stacks"][k]
