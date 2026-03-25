# core/save_orchestrator.gd
extends Node

## Collects and restores per-mini-game save data across all registered plugins.
## SaveManager calls extract_all() before writing and restore_all() after reading.
## This keeps SaveManager ignorant of which plugins are registered.
## Input:  PluginLoader registry (via autoload path)
## Output: Dictionary slice written to save["plugins"]
## Deps:   plugin_api/i_mini_game, plugin_api/i_save_slot, core/plugin_loader

## Key used inside the top-level save dictionary.
const MINIGAME_KEY: String = "plugins"

# ---------------------------------------------------------------------------
# Extract (called during save_game)
# ---------------------------------------------------------------------------

## Returns {game_id_str: {version, data}} for every registered plugin.
## Plugins with no state return an empty data dict — still written so the
## key exists for future restore calls.
func extract_all() -> Dictionary:
	var result: Dictionary = {}
	var loader: Node = _get_loader()
	if loader == null:
		return result
	for id: StringName in loader.get_all_game_ids():
		var plugin: IMiniGame = loader.get_plugin(id)
		if plugin == null:
			continue
		result[str(id)] = {
			"version": plugin.get_save_version(),
			"data": plugin.extract_save(),
		}
	return result

# ---------------------------------------------------------------------------
# Restore (called during load_game)
# ---------------------------------------------------------------------------

## Distributes save data back to each plugin by game_id.
## data is the dict stored at save["plugins"].
## Unknown game_ids warn and skip — data remains in the save for when the plugin is re-enabled.
func restore_all(data: Dictionary) -> void:
	var loader: Node = _get_loader()
	if loader == null:
		return
	for raw_id: String in data.keys():
		var id: StringName = StringName(raw_id)
		var plugin: IMiniGame = loader.get_plugin(id)
		if plugin == null:
			push_warning("SaveOrchestrator: No plugin '%s' registered, skipping restore" % raw_id)
			continue
		var envelope: Dictionary = data[raw_id]
		if envelope.has("data") and envelope["data"] is Dictionary:
			plugin.load_save(envelope["data"])

# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------

func _get_loader() -> Node:
	var node: Node = get_node_or_null("/root/PluginLoader")
	if node == null:
		push_warning("SaveOrchestrator: PluginLoader autoload not found")
		return null
	return node
