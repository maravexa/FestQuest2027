# addons/icon_arena/plugin.gd
@tool
class_name IconArenaPlugin
extends EditorPlugin

## EditorPlugin entry point for the Icon Arena third-person shooter addon.
## Registers an IconArenaEntry node with PluginLoader at runtime.
## This file stays small — all game logic lives in other files.
## Deps: plugin_api/ only (never imports from core/ or other addons/). Mirrors EmpireIconPlugin.

const GAME_ID: StringName = &"icon_arena"

var _entry_node: IconArenaEntry = null

func _enter_tree() -> void:
	_register_runtime_plugin()


func _exit_tree() -> void:
	_unregister_runtime_plugin()


func _register_runtime_plugin() -> void:
	var loader: Node = _get_plugin_loader()
	if loader == null:
		# Running in editor without the runtime tree — skip silently.
		return
	_entry_node = IconArenaEntry.new()
	_entry_node.name = "IconArenaEntry"
	loader.add_child(_entry_node)
	if loader.has_method("register"):
		loader.register(_entry_node)


func _unregister_runtime_plugin() -> void:
	var loader: Node = _get_plugin_loader()
	if loader != null and loader.has_method("unregister"):
		loader.unregister(GAME_ID)
	if _entry_node != null and is_instance_valid(_entry_node):
		_entry_node.queue_free()
	_entry_node = null


func _get_plugin_loader() -> Node:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	return tree.root.get_node_or_null("PluginLoader")
