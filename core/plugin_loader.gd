# core/plugin_loader.gd
extends Node

## Discovers, registers, and lifecycle-manages IMiniGame plugins.
## Plugins call register() on themselves — core never imports from addons/.
## Input:  IMiniGame nodes added via register()
## Output: Emits signals; routes start/suspend/resume calls to active plugin.
## Deps:   plugin_api/i_mini_game, plugin_api/game_context

signal plugin_registered(game_id: StringName)
signal plugin_started(game_id: StringName, context: GameContext)
signal plugin_suspended(game_id: StringName)
signal plugin_resumed(game_id: StringName)

## First-party plugins shipped with the game.
## Each entry must provide "script" (path to the IMiniGame .gd) and "node_name".
## Add new entries here as layers are built.
const _FIRST_PARTY_PLUGINS: Array[Dictionary] = [
	{"script": "res://addons/icons_and_minions/icons_and_minions_entry.gd", "node_name": "IconsAndMinionsEntry"},
	{"script": "res://addons/icons_td/icons_td_entry.gd", "node_name": "IconsTDEntry"},
	{"script": "res://addons/empire_icon/empire_icon_entry.gd", "node_name": "EmpireIconEntry"},
	{"script": "res://addons/icon_arena/icon_arena_entry.gd", "node_name": "IconArenaEntry"},
	{"script": "res://addons/icon_brawl/icon_brawl_entry.gd", "node_name": "IconBrawlEntry"},
]

## Registered plugins keyed by game_id.
var _plugins: Dictionary = {}  # StringName → IMiniGame
var _active_id: StringName = &""

# ---------------------------------------------------------------------------
# Bootstrap
# ---------------------------------------------------------------------------

func _ready() -> void:
	_register_first_party_plugins()


func _register_first_party_plugins() -> void:
	for info: Dictionary in _FIRST_PARTY_PLUGINS:
		var script = load(info["script"])
		if script == null:
			push_warning("PluginLoader: Failed to load first-party plugin: %s" % info["script"])
			continue
		var entry: IMiniGame = script.new()
		if entry is Node:
			entry.name = info["node_name"]
			add_child(entry)
		register(entry)

# ---------------------------------------------------------------------------
# Registration
# ---------------------------------------------------------------------------

func register(plugin: IMiniGame) -> void:
	var id: StringName = plugin.get_game_id()
	if id == &"":
		push_warning("PluginLoader.register: plugin returned empty game_id")
		return
	if _plugins.has(id):
		return  # Already registered — silent skip (handles editor + runtime overlap)
	_plugins[id] = plugin
	plugin_registered.emit(id)


func unregister(game_id: StringName) -> void:
	if _active_id == game_id:
		_suspend_active()
	_plugins.erase(game_id)

# ---------------------------------------------------------------------------
# Query
# ---------------------------------------------------------------------------

func get_plugin(game_id: StringName) -> IMiniGame:
	return _plugins.get(game_id, null)


func get_all_game_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	for key: StringName in _plugins.keys():
		ids.append(key)
	return ids


func is_registered(game_id: StringName) -> bool:
	return _plugins.has(game_id)


func get_active_id() -> StringName:
	return _active_id

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

## Start a mini-game by game_id, passing a GameContext.
## Suspends any currently active plugin first.
## Returns false if the game_id is unknown.
func start_game(game_id: StringName, context: GameContext) -> bool:
	var plugin: IMiniGame = _plugins.get(game_id, null)
	if plugin == null:
		push_warning("PluginLoader.start_game: unknown game_id '%s'" % game_id)
		return false
	if _active_id != &"" and _active_id != game_id:
		_suspend_active()
	_active_id = game_id
	context.game_id = game_id
	plugin.start(context)
	plugin_started.emit(game_id, context)
	return true


func suspend_active() -> void:
	_suspend_active()


func resume_game(game_id: StringName) -> void:
	var plugin: IMiniGame = _plugins.get(game_id, null)
	if plugin == null:
		push_warning("PluginLoader.resume_game: unknown game_id '%s'" % game_id)
		return
	_active_id = game_id
	plugin.resume()
	plugin_resumed.emit(game_id)

# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------

func _suspend_active() -> void:
	if _active_id == &"":
		return
	var plugin: IMiniGame = _plugins.get(_active_id, null)
	if plugin != null:
		plugin.suspend()
		plugin_suspended.emit(_active_id)
	_active_id = &""
