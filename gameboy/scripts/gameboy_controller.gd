## GameboyController — the diegetic Gameboy UI controller.
## Delegates layer management to GameLayerMgr (invariant #3).
class_name GameboyController
extends CanvasLayer

## Preloaded entry-point scenes.
@export var tcg_main_scene: PackedScene = null
@export var festquest_main_scene: PackedScene = null
@export var datashard_scene: PackedScene = null

## Opens the Gameboy overlay.
func open_gameboy() -> void:
	visible = true

## Closes the Gameboy overlay without changing the layer stack.
func close_gameboy() -> void:
	visible = false

## Launches Icons TCG from the Gameboy menu.
func launch_tcg(season_filter: Array, opponent_config: Resource) -> void:
	if tcg_main_scene == null:
		push_warning("GameboyController.launch_tcg: tcg_main_scene not set")
		return
	var tcg_node: Node = tcg_main_scene.instantiate()
	get_tree().root.add_child(tcg_node)
	GameLayerMgr.push_layer(tcg_node, season_filter)

## Launches FestQuest 2D from the Gameboy menu.
func launch_festquest(season_filter: Array) -> void:
	if festquest_main_scene == null:
		push_warning("GameboyController.launch_festquest: festquest_main_scene not set")
		return
	var fq_node: Node = festquest_main_scene.instantiate()
	get_tree().root.add_child(fq_node)
	GameLayerMgr.push_layer(fq_node, season_filter)

## Pops the current layer and returns to the parent.
func exit_current_layer() -> void:
	var current: Node = GameLayerMgr.get_current_layer()
	GameLayerMgr.pop_layer()
	if current != null:
		current.queue_free()
