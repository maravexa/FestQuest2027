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

## Unknown, malformed and future envelopes survive the next extraction verbatim.
var _retained_slots: Dictionary = {}

# ---------------------------------------------------------------------------
# Extract (called during save_game)
# ---------------------------------------------------------------------------

## Returns {game_id_str: {version, data}} for every registered plugin.
## Plugins with no state return an empty data dict — still written so the
## key exists for future restore calls.
func extract_all() -> Dictionary:
	var result: Dictionary = _retained_slots.duplicate(true)
	var loader: Node = _get_loader()
	if loader == null:
		return result
	for id: StringName in loader.get_all_game_ids():
		var plugin: IMiniGame = loader.get_plugin(id)
		if plugin == null or _retained_slots.has(str(id)):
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
	_retained_slots = data.duplicate(true)
	var loader: Node = _get_loader()
	if loader == null: return
	for raw_id: Variant in data.keys():
		if not raw_id is String: continue
		var plugin: IMiniGame = loader.get_plugin(StringName(raw_id))
		if plugin == null:
			push_warning("SaveOrchestrator: No plugin '%s' registered, preserving restore envelope" % raw_id)
			continue
		var envelope: Variant = data[raw_id]
		if not envelope is Dictionary or not envelope.get("data") is Dictionary: continue
		var source_version: Variant = envelope.get("version", 0)
		if not (source_version is int or source_version is float) or not is_finite(float(source_version)) or float(source_version) != floorf(float(source_version)) or float(source_version) < 0.0 or float(source_version) > 2147483647.0:
			continue
		if plugin.load_save_versioned(envelope.data, int(source_version)):
			_retained_slots.erase(raw_id)


# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------

func _get_loader() -> Node:
	var node: Node = get_node_or_null("/root/PluginLoader")
	if node == null:
		push_warning("SaveOrchestrator: PluginLoader autoload not found")
		return null
	return node
