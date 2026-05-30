## IconsSaveManager — per-layer save manager for the Icons TCG.
## Handles TCG-specific persistent state independently from the cross-layer spine.
## Slot-aligned with SaveManager (slot 0 = autosave, slots 1-5 = manual).
## Follows the same serialize()/deserialize() contract as cross-layer autoloads.
extends Node

@warning_ignore("unused_signal")
signal save_completed
signal load_completed
@warning_ignore("unused_signal")
signal save_failed
@warning_ignore("unused_signal")
signal load_failed

## TCG match history entry: {opponent_name, result, bracket_id, timestamp}
var _match_history: Array[Dictionary] = []

## Sandbox state persists across sessions (sandbox deck selections, etc.)
var _sandbox_state: Dictionary = {}

# ---------------------------------------------------------------------------
# Match history
# ---------------------------------------------------------------------------

## Records the result of a completed match.
func record_match(opponent_name: String, result: String, bracket_id: StringName) -> void:
	_match_history.append({
		"opponent_name": opponent_name,
		"result": result,
		"bracket_id": str(bracket_id),
		"timestamp": Time.get_datetime_string_from_system(),
	})

## Returns all recorded matches.
func get_match_history() -> Array[Dictionary]:
	return _match_history.duplicate()

# ---------------------------------------------------------------------------
# Sandbox state
# ---------------------------------------------------------------------------

func set_sandbox_state(state: Dictionary) -> void:
	_sandbox_state = state.duplicate()

func get_sandbox_state() -> Dictionary:
	return _sandbox_state.duplicate()

# ---------------------------------------------------------------------------
# Serialization (called by SaveManager)
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	return {
		"match_history": _match_history.duplicate(true),
		"sandbox_state": _sandbox_state.duplicate(),
	}

func deserialize(data: Dictionary) -> void:
	_match_history.clear()
	for entry: Dictionary in data.get("match_history", []):
		_match_history.append(entry)
	_sandbox_state = data.get("sandbox_state", {}).duplicate()
	load_completed.emit()
