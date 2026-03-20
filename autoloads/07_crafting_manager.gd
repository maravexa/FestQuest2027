## CraftingManager — manages known crafting specs and gear fabrication.
## Specs are unlocked from datashards, shop rotations, and world chests.
extends Node

## Known spec ids (unlocked but not necessarily crafted).
var _known_specs: Array[StringName] = []

## Adds a crafting spec to the known list (idempotent).
func unlock_spec(spec_id: StringName) -> void:
	if spec_id not in _known_specs:
		_known_specs.append(spec_id)

## Returns true if the player knows a spec.
func knows_spec(spec_id: StringName) -> bool:
	return spec_id in _known_specs

## Returns all known spec ids.
func get_known_specs() -> Array[StringName]:
	return _known_specs.duplicate()

## Attempts to craft gear from a spec + required resources.
## spec: GearDefinition or HackDefinition resource.
## Returns true on success, false if resources are insufficient.
func craft(spec: Resource) -> bool:
	if spec == null:
		push_warning("CraftingManager.craft: null spec")
		return false
	# Resource cost is stored on the spec as Dictionary: resource_id → quantity
	var cost: Dictionary = spec.get("crafting_cost") if spec.get("crafting_cost") != null else {}
	for resource_id: StringName in cost.keys():
		if ResourceInventory.get_quantity(resource_id) < int(cost[resource_id]):
			return false
	for resource_id: StringName in cost.keys():
		ResourceInventory.consume_resource(resource_id, int(cost[resource_id]))
	return true

func serialize() -> Dictionary:
	var ids: Array = []
	for s: StringName in _known_specs:
		ids.append(str(s))
	return {"known_specs": ids}

func deserialize(data: Dictionary) -> void:
	_known_specs.clear()
	for s: String in data.get("known_specs", []):
		_known_specs.append(StringName(s))
