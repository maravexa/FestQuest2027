## IconArenaSaveManager — persistent state for the Icon Arena shooter layer.
## Registered as the "IconArenaSaveManager" autoload. Owns the player's squad roster (the Icons they
## can field as operatives) and match win/loss + per-map clear progress. Serialized by the plugin save
## pipeline (IconArenaEntry.extract_save / load_save → SaveOrchestrator).
##
## No class_name: an autoload's singleton name and a global class_name must not collide.
## Reference it everywhere as the autoload global `IconArenaSaveManager`. Mirrors EmpireIconSaveManager,
## trimmed to a flat roster (no faction — shooters pick operatives, not guilds).
extends Node

## A squad roster holds up to this many Icons (operatives the player can deploy).
const DECK_SIZE: int = 8

signal roster_changed(card_ids: Array)
signal progress_changed

## Ordered operative Icon card_ids the player has rostered.
var _roster: Array[StringName] = []
## map_id -> true once won at least once.
var _cleared: Dictionary = {}
var _wins: int = 0
var _losses: int = 0

# ---------------------------------------------------------------------------
# Roster (the ProfileBar / UnifiedMods deck callbacks bind to get_deck/set_deck)
# ---------------------------------------------------------------------------

func get_deck() -> Array[StringName]:
	return _roster.duplicate()

func has_deck() -> bool:
	return not _roster.is_empty()

func set_deck(card_ids: Array) -> void:
	var trimmed: Array[StringName] = []
	for id: Variant in card_ids:
		var sid: StringName = StringName(str(id))
		if sid != &"" and sid not in trimmed:
			trimmed.append(sid)
		if trimmed.size() >= DECK_SIZE:
			break
	_roster = trimmed
	roster_changed.emit(_roster.duplicate())

func add_to_deck(card_id: StringName) -> bool:
	if card_id == &"" or card_id in _roster or _roster.size() >= DECK_SIZE:
		return false
	_roster.append(card_id)
	roster_changed.emit(_roster.duplicate())
	return true

func remove_from_deck(card_id: StringName) -> bool:
	var idx: int = _roster.find(card_id)
	if idx < 0:
		return false
	_roster.remove_at(idx)
	roster_changed.emit(_roster.duplicate())
	return true

# ---------------------------------------------------------------------------
# Match progress
# ---------------------------------------------------------------------------

func record_result(map_id: StringName, won: bool) -> void:
	if won:
		_wins += 1
		_cleared[map_id] = true
	else:
		_losses += 1
	progress_changed.emit()

func is_cleared(map_id: StringName) -> bool:
	return _cleared.has(map_id)

func get_wins() -> int:
	return _wins

func get_losses() -> int:
	return _losses

func get_cleared_count() -> int:
	return _cleared.size()

# ---------------------------------------------------------------------------
# Serialization (consumed by IconArenaEntry → SaveOrchestrator)
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	var roster_strings: Array = []
	for id: StringName in _roster:
		roster_strings.append(str(id))
	var cleared_strings: Array = []
	for id: StringName in _cleared.keys():
		cleared_strings.append(str(id))
	return {
		"roster": roster_strings,
		"cleared": cleared_strings,
		"wins": _wins,
		"losses": _losses,
	}

func deserialize(data: Dictionary) -> void:
	_roster.clear()
	for raw: Variant in data.get("roster", []):
		var sid: StringName = StringName(str(raw))
		if sid != &"" and sid not in _roster:
			_roster.append(sid)
	_cleared.clear()
	for raw_id: Variant in data.get("cleared", []):
		_cleared[StringName(str(raw_id))] = true
	_wins = int(data.get("wins", 0))
	_losses = int(data.get("losses", 0))
	roster_changed.emit(_roster.duplicate())
	progress_changed.emit()
