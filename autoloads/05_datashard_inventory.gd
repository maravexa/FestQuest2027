## DatashardInventory — stores unopened Datashard instances earned from FF27 battles.
## Datashards are collected immediately but opened later from the CyberGIRL menu.
extends Node

## Array of Datashard resource instances awaiting opening.
var _shards: Array = []

## Adds a datashard to the inventory.
func add_shard(shard: Resource) -> void:
	_shards.append(shard)

## Returns all held shards.
func get_all_shards() -> Array:
	return _shards.duplicate()

## Returns shards the player can currently open given their decryption level.
func get_openable_shards(decryption_level: int) -> Array:
	var result: Array = []
	for shard in _shards:
		if shard.rarity <= decryption_level - 1:
			result.append(shard)
	return result

## Removes a specific shard from inventory (call after opening).
func remove_shard(shard: Resource) -> void:
	_shards.erase(shard)

func serialize() -> Dictionary:
	# Shards are Resource instances; store minimal data for now
	return {"count": _shards.size()}

func deserialize(_data: Dictionary) -> void:
	_shards.clear()
