# core/plugin_loader.gd
extends Node

## Discovers, registers, and lifecycle-manages IMiniGame plugins.
## Plugins call register() on themselves — core never imports from addons/.
## Input:  IMiniGame nodes added via register()
## Output: Emits signals; routes start/suspend/resume calls to active plugin.
## Deps:   plugin_api/i_mini_game, plugin_api/game_context

signal plugin_registered(game_id: StringName)
signal plugin_unregistered(game_id: StringName)
signal plugin_started(game_id: StringName, context: GameContext)
signal plugin_suspended(game_id: StringName)
signal plugin_resumed(game_id: StringName)

## First-party plugins shipped with the game.
## Each entry must provide "script" (path to the IMiniGame .gd), "node_name", and "game_id" —
## the id the plugin's own get_game_id() returns, declared here so a build can be filtered
## (BuildProfile.is_game_available) WITHOUT loading the plugin script to ask.
## Add new entries here as layers are built.
const _FIRST_PARTY_PLUGINS: Array[Dictionary] = [
	{"script": "res://addons/icons_and_minions/icons_and_minions_entry.gd", "node_name": "IconsAndMinionsEntry", "game_id": &"icons_and_minions"},
	{"script": "res://addons/icons_td/icons_td_entry.gd", "node_name": "IconsTDEntry", "game_id": &"icons_td"},
	{"script": "res://addons/empire_icon/empire_icon_entry.gd", "node_name": "EmpireIconEntry", "game_id": &"empire_icon"},
	{"script": "res://addons/icon_arena/icon_arena_entry.gd", "node_name": "IconArenaEntry", "game_id": &"icon_arena"},
	{"script": "res://addons/icon_brawl/icon_brawl_entry.gd", "node_name": "IconBrawlEntry", "game_id": &"icon_brawl"},
]

## Registered plugins keyed by game_id.
var _plugins: Dictionary = {}  # StringName → IMiniGame
var _active_id: StringName = &""
const UIDescriptor = preload("res://plugin_api/mini_game_ui_descriptor.gd")

# ---------------------------------------------------------------------------
# Bootstrap
# ---------------------------------------------------------------------------

func _ready() -> void:
	_register_first_party_plugins()


## Instantiates and registers every first-party plugin this build ships. The portable Icons TCG
## standalone ships only the card game, so BuildProfile filters the sibling mini-games out here —
## the single place they enter the runtime. Nothing downstream needs a second check: an unregistered
## game_id is already an unknown one to get_plugin() / start_game().
func _register_first_party_plugins() -> void:
	for info: Dictionary in _FIRST_PARTY_PLUGINS:
		if not BuildProfile.is_game_available(info["game_id"]):
			continue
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
	if _plugins.erase(game_id):
		plugin_unregistered.emit(game_id)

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


## Validated, detached presentation metadata for one trusted registered plugin.
func get_ui_descriptor(game_id: StringName, include_live_copy: bool = true) -> Dictionary:
	var plugin: IMiniGame = get_plugin(game_id)
	if plugin == null:
		return {}
	var raw: Variant = plugin.get_ui_descriptor()
	var errors: PackedStringArray = UIDescriptor.validate(game_id, raw)
	if not errors.is_empty():
		push_warning("PluginLoader: invalid UI descriptor for '%s': %s" % [game_id, "; ".join(errors)])
		raw = {}
	var descriptor: Dictionary = UIDescriptor.normalize(game_id, raw as Dictionary)
	if include_live_copy:
		if not raw.has("display_name"):
			descriptor.display_name = plugin.get_display_name()
		descriptor.description = plugin.get_description()
		if not raw.has("icon_hint"):
			descriptor.icon_hint = plugin.get_icon_hint()
	return descriptor


## Launcher-visible descriptors in deterministic plugin-defined order.
func get_ui_descriptors(include_live_copy: bool = true) -> Array[Dictionary]:
	var descriptors: Array[Dictionary] = []
	for game_id: StringName in get_all_game_ids():
		var descriptor := get_ui_descriptor(game_id, include_live_copy)
		if not descriptor.is_empty() and descriptor.launcher_visible:
			descriptors.append(descriptor)
	descriptors.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a.sort_order) != int(b.sort_order):
			return int(a.sort_order) < int(b.sort_order)
		return str(a.game_id) < str(b.game_id))
	return descriptors


## Finds the descriptor that explicitly owns a pause context. Empty when no plugin claims it.
func get_ui_descriptor_for_context(context_id: StringName) -> Dictionary:
	for game_id: StringName in get_all_game_ids():
		var descriptor := get_ui_descriptor(game_id, false)
		if context_id in descriptor.pause_context_ids:
			return descriptor
	return {}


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
