## EmpireIconSaveManager — persistent state for the Empire Icon RTS layer.
## Registered as the "EmpireIconSaveManager" autoload. Owns the player's chosen guild faction,
## their 4-hero Icon deck, and match win/loss + per-map clear progress. Serialized by the plugin
## save pipeline (EmpireIconEntry.extract_save / load_save → SaveOrchestrator).
##
## No class_name: an autoload's singleton name and a global class_name must not collide.
## Reference it everywhere as the autoload global `EmpireIconSaveManager`.
extends Node

## A hero deck holds exactly this many Icons (one summoned per civ level-up).
const HERO_DECK_SIZE: int = 4

signal faction_changed(faction: int)
signal hero_deck_changed(card_ids: Array)
signal progress_changed

## Chosen guild faction (Constants.GuildFaction). Defaults to Imperial Legion.
var _faction: int = Constants.GuildFaction.IMPERIAL_LEGION
## Ordered hero Icon card_ids (rare/exotic) summoned across the four civ level-ups.
var _hero_deck: Array[StringName] = []
## map_id -> true once cleared.
var _cleared: Dictionary = {}
var _wins: int = 0
var _losses: int = 0

# ---------------------------------------------------------------------------
# Faction
# ---------------------------------------------------------------------------

func get_faction() -> int:
	return _faction

func set_faction(faction: int) -> void:
	if faction == _faction:
		return
	_faction = faction
	faction_changed.emit(_faction)

# ---------------------------------------------------------------------------
# Hero deck
# ---------------------------------------------------------------------------

func get_hero_deck() -> Array[StringName]:
	return _hero_deck.duplicate()

func has_hero_deck() -> bool:
	return not _hero_deck.is_empty()

func set_hero_deck(card_ids: Array) -> void:
	var trimmed: Array[StringName] = []
	for id: Variant in card_ids:
		var sid: StringName = StringName(str(id))
		if sid != &"" and sid not in trimmed:
			trimmed.append(sid)
		if trimmed.size() >= HERO_DECK_SIZE:
			break
	_hero_deck = trimmed
	hero_deck_changed.emit(_hero_deck.duplicate())

func add_hero(card_id: StringName) -> bool:
	if card_id == &"" or card_id in _hero_deck or _hero_deck.size() >= HERO_DECK_SIZE:
		return false
	_hero_deck.append(card_id)
	hero_deck_changed.emit(_hero_deck.duplicate())
	return true

func remove_hero(card_id: StringName) -> bool:
	var idx: int = _hero_deck.find(card_id)
	if idx < 0:
		return false
	_hero_deck.remove_at(idx)
	hero_deck_changed.emit(_hero_deck.duplicate())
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
# Serialization (consumed by EmpireIconEntry → SaveOrchestrator)
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	var deck_strings: Array = []
	for id: StringName in _hero_deck:
		deck_strings.append(str(id))
	var cleared_strings: Array = []
	for id: StringName in _cleared.keys():
		cleared_strings.append(str(id))
	return {
		"faction": _faction,
		"hero_deck": deck_strings,
		"cleared": cleared_strings,
		"wins": _wins,
		"losses": _losses,
	}

func deserialize(data: Dictionary) -> void:
	_faction = int(data.get("faction", Constants.GuildFaction.IMPERIAL_LEGION))
	_hero_deck.clear()
	for raw: Variant in data.get("hero_deck", []):
		var sid: StringName = StringName(str(raw))
		if sid != &"" and sid not in _hero_deck:
			_hero_deck.append(sid)
	_cleared.clear()
	for raw_id: Variant in data.get("cleared", []):
		_cleared[StringName(str(raw_id))] = true
	_wins = int(data.get("wins", 0))
	_losses = int(data.get("losses", 0))
	faction_changed.emit(_faction)
	hero_deck_changed.emit(_hero_deck.duplicate())
	progress_changed.emit()
