## GameLayerMgr — the Gameboy. Manages the layer stack, season context, and decryption level.
## The Gameboy IS this manager (invariant #3). No separate layer manager exists.
## Layer stack depth: FF27 (paused) → FestQuest (paused) → Icons TCG (max 3 deep).
extends Node

signal layer_pushed(layer_name: String)
signal layer_popped(layer_name: String)
signal decryption_level_changed(new_level: int)

## Stack of active layer scene nodes. Bottom = oldest (FF27), top = current.
var _layer_stack: Array[Node] = []

## Current season filter applied to the active layer context.
var _active_seasons: Array = [Constants.Season.S25, Constants.Season.S26, Constants.Season.S27]

## Decryption level: 1=Common, 2=Odd, 3=Rare, 4=Exotic.
var _decryption_level: int = 1

# ---------------------------------------------------------------------------
# Layer stack management
# ---------------------------------------------------------------------------

## Pushes a new layer scene onto the stack, pausing the previous layer.
func push_layer(layer_scene: Node, seasons: Array) -> void:
	if _layer_stack.size() >= 3:
		push_warning("GameLayerMgr.push_layer: max stack depth (3) reached")
		return
	if _layer_stack.size() > 0:
		_layer_stack.back().process_mode = Node.PROCESS_MODE_DISABLED
	_active_seasons = seasons
	_layer_stack.append(layer_scene)
	layer_pushed.emit(layer_scene.name)

## Pops the top layer, restoring the previous layer's process mode.
func pop_layer() -> void:
	if _layer_stack.is_empty():
		push_warning("GameLayerMgr.pop_layer: stack is already empty")
		return
	var removed: Node = _layer_stack.pop_back()
	layer_popped.emit(removed.name)
	if _layer_stack.size() > 0:
		_layer_stack.back().process_mode = Node.PROCESS_MODE_INHERIT

## Returns the currently active layer node, or null if stack is empty.
func get_current_layer() -> Node:
	if _layer_stack.is_empty():
		return null
	return _layer_stack.back()

## Returns the current season filter.
func get_active_seasons() -> Array:
	return _active_seasons.duplicate()

# ---------------------------------------------------------------------------
# Decryption level
# ---------------------------------------------------------------------------

func get_decryption_level() -> int:
	return _decryption_level

## Upgrades decryption level (purchased from Slithering Crescent 3D).
## Returns false if already at max level.
func upgrade_decryption(cost_credits: int) -> bool:
	if _decryption_level >= 4:
		return false
	if not CurrencyMgr.spend_credits(cost_credits):
		return false
	_decryption_level += 1
	decryption_level_changed.emit(_decryption_level)
	return true

func serialize() -> Dictionary:
	return {"decryption_level": _decryption_level}

func deserialize(data: Dictionary) -> void:
	_decryption_level = int(data.get("decryption_level", 1))
	decryption_level_changed.emit(_decryption_level)
