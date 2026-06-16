## IconsTDSaveManager — persistent state for the IconsTD tower-defense layer.
## Registered as the "IconsTDSaveManager" autoload. Owns the player's tower deck
## (up to 8 S25 Icons) and per-level clear progress. Serialized by the plugin
## save pipeline (IconsTDEntry.extract_save / load_save → SaveOrchestrator).
##
## No class_name: an autoload's singleton name and a global class_name must not collide.
## Reference it everywhere as the autoload global `IconsTDSaveManager`.
extends Node

## The maximum number of Icons a tower-defense deck can hold. With one of each Icon allowed per
## match, this is also the most towers that can be on the field at once.
const DECK_SIZE: int = 8

## Emitted when the saved tower deck changes (add/remove/clear).
signal deck_changed(card_ids: Array)
## Emitted when level-clear progress changes.
signal progress_changed

## Ordered list of Icon card_ids the player has chosen as their tower roster.
var _deck: Array[StringName] = []

## Set of cleared level ids → best wave reached / star count (1..3). Missing = not cleared.
var _cleared: Dictionary = {}

# ---------------------------------------------------------------------------
# Deck
# ---------------------------------------------------------------------------

## Returns a copy of the saved tower deck (Icon card_ids, in slot order).
func get_deck() -> Array[StringName]:
	return _deck.duplicate()

## True if the saved deck holds at least one Icon.
func has_deck() -> bool:
	return not _deck.is_empty()

## Replaces the entire deck (trimmed to DECK_SIZE). Used by the deck builder's Save.
func set_deck(card_ids: Array) -> void:
	var trimmed: Array[StringName] = []
	for id: Variant in card_ids:
		var sid: StringName = StringName(str(id))
		if sid != &"" and sid not in trimmed:
			trimmed.append(sid)
		if trimmed.size() >= DECK_SIZE:
			break
	_deck = trimmed
	deck_changed.emit(_deck.duplicate())

## Adds one Icon to the deck if there is room and it is not already present.
## Returns true if the deck changed.
func add_to_deck(card_id: StringName) -> bool:
	if card_id == &"" or card_id in _deck or _deck.size() >= DECK_SIZE:
		return false
	_deck.append(card_id)
	deck_changed.emit(_deck.duplicate())
	return true

## Removes one Icon from the deck. Returns true if the deck changed.
func remove_from_deck(card_id: StringName) -> bool:
	var idx: int = _deck.find(card_id)
	if idx < 0:
		return false
	_deck.remove_at(idx)
	deck_changed.emit(_deck.duplicate())
	return true

func clear_deck() -> void:
	if _deck.is_empty():
		return
	_deck.clear()
	deck_changed.emit(_deck.duplicate())

# ---------------------------------------------------------------------------
# Level progress
# ---------------------------------------------------------------------------

## Marks a level cleared, keeping the best star rating seen (1..3).
func record_clear(level_id: StringName, stars: int) -> void:
	var best: int = int(_cleared.get(level_id, 0))
	if stars > best:
		_cleared[level_id] = stars
		progress_changed.emit()
	elif not _cleared.has(level_id):
		_cleared[level_id] = maxi(stars, 1)
		progress_changed.emit()

func is_cleared(level_id: StringName) -> bool:
	return _cleared.has(level_id)

func get_stars(level_id: StringName) -> int:
	return int(_cleared.get(level_id, 0))

func get_cleared_count() -> int:
	return _cleared.size()

# ---------------------------------------------------------------------------
# Serialization (consumed by IconsTDEntry → SaveOrchestrator)
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	var deck_strings: Array = []
	for id: StringName in _deck:
		deck_strings.append(str(id))
	var cleared_strings: Dictionary = {}
	for id: StringName in _cleared:
		cleared_strings[str(id)] = int(_cleared[id])
	return {
		"deck": deck_strings,
		"cleared": cleared_strings,
	}

func deserialize(data: Dictionary) -> void:
	_deck.clear()
	for raw: Variant in data.get("deck", []):
		var sid: StringName = StringName(str(raw))
		if sid != &"" and sid not in _deck:
			_deck.append(sid)
		# Trim a legacy save (decks could hold 10 before) down to the current DECK_SIZE so the
		# in-memory roster — and thus the field — never exceeds the cap.
		if _deck.size() >= DECK_SIZE:
			break
	_cleared.clear()
	var cleared: Dictionary = data.get("cleared", {})
	for raw_id: Variant in cleared.keys():
		_cleared[StringName(str(raw_id))] = int(cleared[raw_id])
	deck_changed.emit(_deck.duplicate())
	progress_changed.emit()
