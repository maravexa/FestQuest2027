## Plugin save payload and current jukebox preferences.
## Match history is profile-scoped in MatchHistoryMgr; legacy save-slot fields are isolated below.
## The plugin pipeline stores this payload under plugins.icons_and_minions.data.
extends Node

const LegacyPluginState = preload("res://icons_tcg/scripts/persistence/legacy_plugin_state.gd")
const SCHEMA_VERSION: int = 1
const MAX_MATCH_HISTORY: int = LegacyPluginState.MAX_MATCH_HISTORY
signal load_completed

var _legacy = LegacyPluginState.new()
var _jukebox_prefs: Dictionary = {}

# Compatibility entry points for old callers. Never use these for active match recording.
func record_match(opponent_name: String, won: bool, bracket_id: StringName) -> void:
	_legacy.record_match(opponent_name, won, bracket_id)

func get_match_history() -> Array[Dictionary]:
	return _legacy.get_match_history()

func clear_match_history() -> void:
	_legacy.clear_match_history()

func set_sandbox_state(state: Dictionary) -> void:
	_legacy.set_sandbox_state(state)

func get_sandbox_state() -> Dictionary:
	return _legacy.get_sandbox_state()

func set_jukebox_prefs(prefs: Dictionary) -> void:
	_jukebox_prefs = _sanitize_jukebox_prefs(prefs)

func get_jukebox_prefs() -> Dictionary:
	return _jukebox_prefs.duplicate(true)

func serialize() -> Dictionary:
	var data: Dictionary = _legacy.serialize()
	data["version"] = SCHEMA_VERSION
	# Additive key: old payloads need no migration and old readers can ignore preferences.
	data["jukebox_prefs"] = _jukebox_prefs.duplicate(true)
	return data

func deserialize(data: Dictionary) -> void:
	_legacy.deserialize({})
	_jukebox_prefs.clear()
	var version: int = int(LegacyPluginState.number(data.get("version", 1), 1))
	if version > SCHEMA_VERSION:
		push_warning("IconsSaveManager: payload schema v%d is newer than v%d — skipping restore"
			% [version, SCHEMA_VERSION])
		load_completed.emit()
		return
	_legacy.deserialize(data)
	var jukebox: Variant = data.get("jukebox_prefs", {})
	if jukebox is Dictionary and not jukebox.is_empty():
		_jukebox_prefs = _sanitize_jukebox_prefs(jukebox)
	load_completed.emit()

func _sanitize_jukebox_prefs(prefs: Dictionary) -> Dictionary:
	return {
		"visualizer": str(prefs.get("visualizer", "")),
		"palette": str(prefs.get("palette", "")),
		"cycle": LegacyPluginState._boolean(prefs.get("cycle", false)),
		"hold": clampf(LegacyPluginState.number(prefs.get("hold", 15.0), 15.0), 1.0, 600.0),
		"fade": clampf(LegacyPluginState.number(prefs.get("fade", 2.0), 2.0), 0.0, 60.0),
	}
