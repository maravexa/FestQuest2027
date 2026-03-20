## GameLayerMgr — the Gameboy. Manages the layer stack, season context, and decryption level.
## The Gameboy IS this manager (invariant #3). No separate layer manager exists.
## Layer stack depth max: 3 (FF27 paused → FestQuest paused → Icons TCG).
##
## Back-navigation contract (copy this to every pushed scene controller):
##   - Implement func setup(context: Dictionary) -> void if context is needed.
##   - Call GameLayerMgr.pop_layer() to go back — never queue_free() yourself.
##   - Never directly reference the parent layer — use signals or autoloads only.
extends Node

# ---------------------------------------------------------------------------
# Signals
# ---------------------------------------------------------------------------

signal gameboy_opened
signal gameboy_closed
signal layer_pushed(scene_path: String)
signal layer_popped
signal decryption_upgraded(new_level: int)

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------

## Stack entries: {scene_instance: Node, process_mode_backup: int, context: Dictionary, scene_path: String}
var layer_stack: Array[Dictionary] = []

## Active season filter — set from context when pushing a layer.
var current_season_filter: Array = [Constants.Season.S25, Constants.Season.S26, Constants.Season.S27]

## True while the Gameboy overlay is visible.
var gameboy_visible: bool = false

## 1=Common, 2=Odd, 3=Rare, 4=Exotic.
var decryption_level: int = 1

## The overlay CanvasLayer instance (null when Gameboy is closed).
var _gameboy_overlay: Node = null

## The base layer (FF27 or test harness) that is paused when the Gameboy opens.
var _base_layer: Node = null

## The SubViewport inside the overlay where layer content is rendered.
var _content_viewport: SubViewport = null

## The GameboyMenu instance, shown when no layer is pushed on the stack.
var _gameboy_menu: Node = null

## Escalating credit costs to reach each decryption level.
## Index = current level, value = cost to advance to the next level.
const UPGRADE_COSTS: Array[int] = [0, 500, 2000, 8000]

const _OVERLAY_PATH: String = "res://gameboy/scenes/gameboy_overlay.tscn"
const _MENU_NODE_PATH: String = "PanelContainer/SubViewportContainer/SubViewport/GameboyMenu"
const _VIEWPORT_NODE_PATH: String = "PanelContainer/SubViewportContainer/SubViewport"

# ---------------------------------------------------------------------------
# Base layer registration
# ---------------------------------------------------------------------------

## Called by FF27 main or the test harness to register the base scene.
## This scene is paused/resumed when the Gameboy opens/closes.
func register_base_layer(scene: Node) -> void:
	_base_layer = scene

# ---------------------------------------------------------------------------
# Gameboy open / close
# ---------------------------------------------------------------------------

## Opens the Gameboy overlay. Pauses the base (FF27) layer.
func open_gameboy() -> void:
	if gameboy_visible:
		return
	if _base_layer != null and is_instance_valid(_base_layer):
		_base_layer.process_mode = Node.PROCESS_MODE_DISABLED

	var packed: PackedScene = load(_OVERLAY_PATH)
	if packed == null:
		push_warning("GameLayerMgr.open_gameboy: failed to load '%s'" % _OVERLAY_PATH)
		return
	_gameboy_overlay = packed.instantiate()
	get_tree().root.add_child(_gameboy_overlay)

	_content_viewport = _gameboy_overlay.get_node(_VIEWPORT_NODE_PATH)
	_gameboy_menu = _gameboy_overlay.get_node(_MENU_NODE_PATH)

	gameboy_visible = true
	gameboy_opened.emit()

## Closes the Gameboy overlay. Fully unwinds the layer stack and resumes the base layer.
func close_gameboy() -> void:
	if not gameboy_visible:
		return

	# Unwind all pushed layers without triggering individual pop signals.
	while not layer_stack.is_empty():
		var entry: Dictionary = layer_stack.pop_back()
		var scene: Node = entry.get("scene_instance")
		if scene != null and is_instance_valid(scene):
			scene.queue_free()
	layer_popped.emit()

	_content_viewport = null
	_gameboy_menu = null

	if _gameboy_overlay != null and is_instance_valid(_gameboy_overlay):
		_gameboy_overlay.queue_free()
	_gameboy_overlay = null

	gameboy_visible = false

	if _base_layer != null and is_instance_valid(_base_layer):
		_base_layer.process_mode = Node.PROCESS_MODE_INHERIT

	gameboy_closed.emit()

# ---------------------------------------------------------------------------
# Layer stack management
# ---------------------------------------------------------------------------

## Pushes a new scene onto the Gameboy layer stack.
## scene_path: res:// path to a PackedScene.
## context: Dictionary — may contain season_filter, mode, opponent_config, etc.
## Calls setup(context) on the new scene if that method exists.
func push_layer(scene_path: String, context: Dictionary = {}) -> void:
	if layer_stack.size() >= 3:
		push_warning("GameLayerMgr.push_layer: max stack depth (3) reached")
		return
	if _content_viewport == null:
		push_warning("GameLayerMgr.push_layer: no content viewport — is the Gameboy open?")
		return

	# Pause / hide the current top.
	if layer_stack.is_empty():
		if _gameboy_menu != null and is_instance_valid(_gameboy_menu):
			_gameboy_menu.visible = false
	else:
		var top: Dictionary = layer_stack.back()
		var top_scene: Node = top.get("scene_instance")
		if top_scene != null and is_instance_valid(top_scene):
			top["process_mode_backup"] = top_scene.process_mode
			top_scene.process_mode = Node.PROCESS_MODE_DISABLED
			top_scene.visible = false

	# Update season filter from context.
	if context.has("season_filter"):
		current_season_filter = context["season_filter"]

	# Load and instantiate scene.
	var packed: PackedScene = load(scene_path)
	if packed == null:
		push_warning("GameLayerMgr.push_layer: failed to load scene '%s'" % scene_path)
		# Restore menu visibility if we hid it.
		if layer_stack.is_empty() and _gameboy_menu != null and is_instance_valid(_gameboy_menu):
			_gameboy_menu.visible = true
		return

	var scene_instance: Node = packed.instantiate()
	_content_viewport.add_child(scene_instance)

	# Pass context via setup() if the scene implements it.
	if scene_instance.has_method("setup"):
		scene_instance.setup(context)

	layer_stack.append({
		"scene_instance": scene_instance,
		"process_mode_backup": Node.PROCESS_MODE_INHERIT,
		"context": context,
		"scene_path": scene_path,
	})

	layer_pushed.emit(scene_path)

## Pops the top layer. Restores the previous layer or the Gameboy menu.
func pop_layer() -> void:
	if layer_stack.is_empty():
		push_warning("GameLayerMgr.pop_layer: stack is already empty")
		return

	var entry: Dictionary = layer_stack.pop_back()
	var scene: Node = entry.get("scene_instance")
	if scene != null and is_instance_valid(scene):
		scene.queue_free()

	layer_popped.emit()

	if layer_stack.is_empty():
		# Restore the Gameboy menu.
		if _gameboy_menu != null and is_instance_valid(_gameboy_menu):
			_gameboy_menu.visible = true
			_gameboy_menu.process_mode = Node.PROCESS_MODE_INHERIT
	else:
		# Restore the new top.
		var top: Dictionary = layer_stack.back()
		var top_scene: Node = top.get("scene_instance")
		if top_scene != null and is_instance_valid(top_scene):
			top_scene.process_mode = top.get("process_mode_backup", Node.PROCESS_MODE_INHERIT)
			top_scene.visible = true
		# Restore season filter from the restored layer's context.
		var ctx: Dictionary = top.get("context", {})
		if ctx.has("season_filter"):
			current_season_filter = ctx["season_filter"]

## Returns the currently active layer node (top of stack), or null if empty.
func get_active_layer() -> Node:
	if layer_stack.is_empty():
		return null
	return layer_stack.back().get("scene_instance")

## Returns the current stack depth.
func get_stack_depth() -> int:
	return layer_stack.size()

## Returns true if a scene loaded from scene_path is anywhere in the stack.
func is_layer_active(scene_path: String) -> bool:
	for entry: Dictionary in layer_stack:
		if entry.get("scene_path", "") == scene_path:
			return true
	return false

# ---------------------------------------------------------------------------
# Season filter
# ---------------------------------------------------------------------------

func get_active_season_filter() -> Array:
	return current_season_filter.duplicate()

func set_season_filter(seasons: Array) -> void:
	current_season_filter = seasons

## Alias kept for compatibility with BracketSelector which calls get_active_seasons().
func get_active_seasons() -> Array:
	return get_active_season_filter()

# ---------------------------------------------------------------------------
# Decryption
# ---------------------------------------------------------------------------

func get_decryption_level() -> int:
	return decryption_level

## Returns true if the given rarity tier can be opened at the current decryption level.
## COMMON(0) requires level 1+, ODD(1) requires level 2+, etc.
func can_decrypt(rarity: Constants.Rarity) -> bool:
	return int(rarity) < decryption_level

## Returns the credit cost to upgrade to the next decryption level (0 if at max).
func get_upgrade_cost() -> int:
	if decryption_level >= 4:
		return 0
	return UPGRADE_COSTS[decryption_level]

## Upgrades the decryption level by 1, deducting credits. Returns true on success.
func upgrade_decryption() -> bool:
	if decryption_level >= 4:
		return false
	var cost: int = get_upgrade_cost()
	if cost > 0 and not CurrencyMgr.spend_credits(cost):
		return false
	decryption_level += 1
	decryption_upgraded.emit(decryption_level)
	return true

# ---------------------------------------------------------------------------
# Serialization (SaveManager integration)
# ---------------------------------------------------------------------------

## Returns state for SaveManager. Layer stack is NOT saved — player always starts fresh.
func get_save_data() -> Dictionary:
	return {"decryption_level": decryption_level}

func load_save_data(data: Dictionary) -> void:
	decryption_level = int(data.get("decryption_level", 1))

## Legacy names used by earlier save code.
func serialize() -> Dictionary:
	return get_save_data()

func deserialize(data: Dictionary) -> void:
	load_save_data(data)
