## GameLayerMgr — controls the CyberGIRL (Gameplay Inventory Reality Link), the diegetic
## handheld device that manages the layer stack, season context, and decryption level.
## The CyberGIRL IS this manager (invariant #3). No separate layer manager exists.
## Layers nest by pausing their parent (e.g. FF27 paused → Icons TCG).
extends Node

# ---------------------------------------------------------------------------
# Signals
# ---------------------------------------------------------------------------

signal cyber_girl_opened
signal cyber_girl_closed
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

## True while the CyberGIRL overlay is visible.
var cyber_girl_visible: bool = false

## 1=Common, 2=Odd, 3=Rare, 4=Exotic.
var decryption_level: int = 1

## When a mini-game is launched standalone (straight from the title screen rather than pushed
## onto the CyberGIRL stack), the layer stack stays empty for its whole lifetime, so the
## mini-game's Exit (which calls pop_layer()) has no host to return to. The launcher sets this to
## the scene the Exit should change back to; pop_layer() consumes it as a one-shot. Empty means no
## standalone launch is in progress (the normal CyberGIRL-hosted flow).
var standalone_return_scene: String = ""

## The overlay CanvasLayer instance (null when CyberGIRL is closed).
var _cyber_girl_overlay: Node = null

## The base layer (FF27 or test harness) that is paused when the CyberGIRL opens.
var _base_layer: Node = null

## The SubViewport inside the overlay where layer content is rendered.
var _content_viewport: SubViewport = null

## The CyberGirlMenu instance, shown when no layer is pushed on the stack.
var _cyber_girl_menu: Node = null

## Escalating credit costs to reach each decryption level.
## Index = current level, value = cost to advance to the next level.
const UPGRADE_COSTS: Array[int] = [0, 500, 2000, 8000]

const _OVERLAY_PATH: String = "res://cyber_girl/scenes/cyber_girl_overlay.tscn"
const _MENU_NODE_PATH: String = "PanelContainer/SubViewportContainer/SubViewport/CyberGirlMenu"
const _VIEWPORT_NODE_PATH: String = "PanelContainer/SubViewportContainer/SubViewport"

# ---------------------------------------------------------------------------
# Base layer registration
# ---------------------------------------------------------------------------

## Called by FF27 main or the test harness to register the base scene.
## This scene is paused/resumed when the CyberGIRL opens/closes.
func register_base_layer(scene: Node) -> void:
	_base_layer = scene

## Reaches SaveManager through the scene tree rather than its global autoload identifier.
## SaveManager already references GameLayerMgr by its global identifier (for the layer
## stack + save data), so referencing SaveManager back by global here would form a
## SaveManager <-> GameLayerMgr static autoload cycle. Godot resolves such cyclic
## autoload edges in a non-deterministic order, which intermittently leaves *other*
## autoload globals (notably ProfileMgr / StatsMgr) unregistered when scene scripts
## compile, surfacing as "Identifier not found" errors across the Icons & Minions UI.
## The /root/ lookup resolves at runtime and keeps the relationship a one-way DAG edge
## (see profile_manager.gd::_sibling for the full rationale).
func _save_mgr() -> Node:
	return get_node("/root/SaveManager")

# ---------------------------------------------------------------------------
# CyberGIRL open / close
# ---------------------------------------------------------------------------

## Opens the CyberGIRL overlay. Pauses the base (FF27) layer.
func open_cyber_girl() -> void:
	if cyber_girl_visible:
		return

	# Capture viewport thumbnail BEFORE the overlay covers the game view.
	var vp: Viewport = get_viewport()
	if vp != null:
		var tex: ViewportTexture = vp.get_texture()
		if tex != null:
			var img: Image = tex.get_image()
			if img != null:
				img.resize(384, 216, Image.INTERPOLATE_LANCZOS)
				_save_mgr().set_cached_thumbnail(img)

	if _base_layer != null and is_instance_valid(_base_layer):
		_base_layer.process_mode = Node.PROCESS_MODE_DISABLED

	var packed: PackedScene = load(_OVERLAY_PATH)
	if packed == null:
		push_warning("GameLayerMgr.open_cyber_girl: failed to load '%s'" % _OVERLAY_PATH)
		return
	_cyber_girl_overlay = packed.instantiate()
	get_tree().root.add_child(_cyber_girl_overlay)

	_content_viewport = _cyber_girl_overlay.get_node(_VIEWPORT_NODE_PATH)
	_cyber_girl_menu = _cyber_girl_overlay.get_node(_MENU_NODE_PATH)

	cyber_girl_visible = true
	cyber_girl_opened.emit()

## Closes the CyberGIRL overlay. Fully unwinds the layer stack and resumes the base layer.
func close_cyber_girl() -> void:
	if not cyber_girl_visible:
		return

	# Unwind all pushed layers without triggering individual pop signals.
	while not layer_stack.is_empty():
		var entry: Dictionary = layer_stack.pop_back()
		var scene: Node = entry.get("scene_instance")
		if scene != null and is_instance_valid(scene):
			scene.queue_free()
	# No minigame layer is open any more — release the reserved minigame worker lane.
	JobSystem.set_minigame_active(false)
	layer_popped.emit()

	_content_viewport = null
	_cyber_girl_menu = null

	if _cyber_girl_overlay != null and is_instance_valid(_cyber_girl_overlay):
		_cyber_girl_overlay.queue_free()
	_cyber_girl_overlay = null

	cyber_girl_visible = false

	if _base_layer != null and is_instance_valid(_base_layer):
		_base_layer.process_mode = Node.PROCESS_MODE_INHERIT

	cyber_girl_closed.emit()

# ---------------------------------------------------------------------------
# Standalone launch (outside the CyberGIRL host)
# ---------------------------------------------------------------------------

## Launches a mini-game scene directly as the root scene — e.g. straight from the title screen,
## bypassing the CyberGIRL overlay and its layer stack. The mini-game runs unmodified; its Exit
## (pop_layer with an empty stack) returns to return_scene via pop_layer()'s standalone fallback.
## Standalone scenes are not handed a context (setup() is only called for pushed layers), so they
## fall back to their own default season filter — which is exactly the menu-launch behaviour.
func launch_standalone(scene_path: String, return_scene: String) -> void:
	standalone_return_scene = return_scene
	get_tree().change_scene_to_file(scene_path)

# ---------------------------------------------------------------------------
# Layer stack management
# ---------------------------------------------------------------------------

## Pushes a new scene onto the CyberGIRL layer stack.
## scene_path: res:// path to a PackedScene.
## context: Dictionary — may contain season_filter, mode, opponent_config, etc.
## Calls setup(context) on the new scene if that method exists.
func push_layer(scene_path: String, context: Variant = null) -> void:
	# --- Normalize context to GameContext ---
	var game_ctx: GameContext = GameContext.normalize(context)

	# --- Plugin dispatch ---
	var plugin: IMiniGame = PluginLoader.get_plugin(scene_path)
	if plugin != null:
		plugin.start(game_ctx)

	if layer_stack.size() >= 3:
		push_warning("GameLayerMgr.push_layer: max stack depth (3) reached")
		return
	if _content_viewport == null:
		if game_ctx.launch_mode == "standalone":
			var return_scene := str(game_ctx.extras.get("return_scene", ""))
			if return_scene.is_empty():
				push_warning("GameLayerMgr.push_layer: standalone launch requires return_scene")
				return
			launch_standalone(scene_path, return_scene)
			return
		push_warning("GameLayerMgr.push_layer: no content viewport — is the CyberGIRL open?")
		return

	# Pause / hide the current top.
	if layer_stack.is_empty():
		if _cyber_girl_menu != null and is_instance_valid(_cyber_girl_menu):
			_cyber_girl_menu.visible = false
	else:
		var top: Dictionary = layer_stack.back()
		var top_scene: Node = top.get("scene_instance")
		if top_scene != null and is_instance_valid(top_scene):
			top["process_mode_backup"] = top_scene.process_mode
			top_scene.process_mode = Node.PROCESS_MODE_DISABLED
			top_scene.visible = false

	# Update season filter from context.
	if not game_ctx.season_filter.is_empty():
		current_season_filter = game_ctx.season_filter

	# Load and instantiate scene.
	var packed: PackedScene = load(scene_path)
	if packed == null:
		push_warning("GameLayerMgr.push_layer: failed to load scene '%s'" % scene_path)
		# Restore menu visibility if we hid it.
		if layer_stack.is_empty() and _cyber_girl_menu != null and is_instance_valid(_cyber_girl_menu):
			_cyber_girl_menu.visible = true
		return

	var scene_instance: Node = packed.instantiate()
	_content_viewport.add_child(scene_instance)

	# Pass context via setup() if the scene implements it.
	if scene_instance.has_method("setup"):
		scene_instance.setup(game_ctx.to_dict())

	# Build stored context: omit season_filter if empty to preserve pop_layer
	# restore semantics (pop_layer only updates current_season_filter when the
	# key is present, matching the original Dictionary-based contract).
	var stored_ctx: Dictionary = game_ctx.to_dict()
	if game_ctx.season_filter.is_empty():
		stored_ctx.erase("season_filter")

	layer_stack.append({
		"scene_instance": scene_instance,
		"process_mode_backup": Node.PROCESS_MODE_INHERIT,
		"context": stored_ctx,
		"scene_path": scene_path,
	})

	# A minigame layer is now open (the overworld is paused) — reserve the minigame worker lane so an
	# active match's heavy CPU (Icons TCG AI scoring) runs off the main thread without starving it.
	JobSystem.set_minigame_active(true)

	layer_pushed.emit(scene_path)

	# --- Emit lifecycle signal ---
	SignalBus.layer_became_active.emit(scene_path, game_ctx)

## Pops the top layer. Restores the previous layer or the CyberGIRL menu.
func pop_layer() -> void:
	if layer_stack.is_empty():
		# Standalone launch (no CyberGIRL host): a mini-game opened directly from the title screen
		# runs with an empty stack, so its Exit lands here. Return to the launching scene instead of
		# warning. One-shot — cleared as it is consumed. Guarded on cyber_girl_visible so a genuine
		# erroneous double-pop inside the CyberGIRL still surfaces as a warning.
		if not standalone_return_scene.is_empty() and not cyber_girl_visible:
			var return_scene: String = standalone_return_scene
			standalone_return_scene = ""
			get_tree().change_scene_to_file(return_scene)
			return
		push_warning("GameLayerMgr.pop_layer: stack is already empty")
		return

	var entry: Dictionary = layer_stack.pop_back()
	var scene: Node = entry.get("scene_instance")
	if scene != null and is_instance_valid(scene):
		scene.queue_free()

	layer_popped.emit()

	if layer_stack.is_empty():
		# Last layer closed — release the reserved minigame worker lane.
		JobSystem.set_minigame_active(false)
		# Restore the CyberGIRL menu.
		if _cyber_girl_menu != null and is_instance_valid(_cyber_girl_menu):
			_cyber_girl_menu.visible = true
			_cyber_girl_menu.process_mode = Node.PROCESS_MODE_INHERIT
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

## The seasons the active layer allows, narrowed to those the profile has actually unlocked. The
## layer context is a CEILING, not a grant: FF27 nominally spans S25+S26+S27, but a player who has
## not cleared the Season 25 campaign still sees only S25 — no S26/S27 brackets, guilds or cards.
## StatsMgr owns the unlock state; it always leaves at least S25 in the list.
func get_active_season_filter() -> Array:
	var stats: Node = get_node_or_null("/root/StatsMgr")
	if stats == null:
		return current_season_filter.duplicate()
	return stats.filter_unlocked_seasons(current_season_filter)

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
	if cost > 0 and not CurrencyMgr.spend_credits(cost, "Layer entry", "ff27"):
		return false
	decryption_level += 1
	decryption_upgraded.emit(decryption_level)
	return true

# ---------------------------------------------------------------------------
# Serialization (SaveManager integration)
# ---------------------------------------------------------------------------

## Returns state for SaveManager. Layer stack is NOT saved — on load the player always
## starts fresh with the CyberGIRL closed. Only decryption_level persists.
func get_save_data() -> Dictionary:
	return {"decryption_level": decryption_level}

func load_save_data(data: Dictionary) -> void:
	decryption_level = int(data.get("decryption_level", 1))

## Legacy names used by earlier save code.
func serialize() -> Dictionary:
	return get_save_data()

func deserialize(data: Dictionary) -> void:
	load_save_data(data)
