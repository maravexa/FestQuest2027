## TournamentMgr — global registry for all BracketProgress instances.
## Replaces the static registry that was embedded in BracketProgress.
## Owned by the cross-layer spine so SaveManager can iterate all brackets.
extends Node

## bracket_id (StringName) → BracketProgress
var _brackets: Dictionary = {}

# ---------------------------------------------------------------------------
# Registry API
# ---------------------------------------------------------------------------

## Returns an existing BracketProgress for the given id, or creates a new one.
func get_or_create(bracket_id: StringName) -> BracketProgress:
	if _brackets.has(bracket_id):
		return _brackets[bracket_id]
	var bp: BracketProgress = BracketProgress.new()
	bp.bracket_id = bracket_id
	_brackets[bracket_id] = bp
	return bp

## Returns the BracketProgress for a given id, or null if not found.
func get_progress(bracket_id: StringName) -> BracketProgress:
	return _brackets.get(bracket_id, null)

## Returns a copy of all registered BracketProgress instances.
func get_all() -> Dictionary:
	return _brackets.duplicate()

## Clears all registered progress (called before loading a save).
func clear_all() -> void:
	_brackets.clear()

# ---------------------------------------------------------------------------
# Serialization (called by SaveManager)
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	var result: Dictionary = {}
	for bracket_id: StringName in _brackets.keys():
		result[str(bracket_id)] = _brackets[bracket_id].serialize()
	return result

func deserialize(data: Dictionary) -> void:
	_brackets.clear()
	for key: String in data.keys():
		var bp: BracketProgress = BracketProgress.from_dict(data[key])
		_brackets[bp.bracket_id] = bp
