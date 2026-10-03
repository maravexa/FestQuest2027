## Save-slot compatibility fields. Active match history belongs to MatchHistoryMgr.
## Keep the historical API and payload loadable without forwarding it to profile history.
extends RefCounted

const MAX_MATCH_HISTORY: int = 200
var _history: Array[Dictionary] = []
var _sandbox: Dictionary = {}

func record_match(opponent_name: String, won: bool, bracket_id: StringName) -> void:
	_history.append({"opponent": opponent_name, "won": won, "bracket_id": str(bracket_id),
		"timestamp": int(Time.get_unix_time_from_system())})
	_trim()

func get_match_history() -> Array[Dictionary]:
	return _history.duplicate(true)

func clear_match_history() -> void:
	_history.clear()

func set_sandbox_state(state: Dictionary) -> void:
	_sandbox = _normalize_string_keys(state)

func get_sandbox_state() -> Dictionary:
	return _sandbox.duplicate(true)

func serialize() -> Dictionary:
	return {"match_history": _history.duplicate(true), "sandbox_state": _sandbox.duplicate(true)}

func deserialize(data: Dictionary) -> void:
	_history.clear()
	_sandbox.clear()
	var history: Variant = data.get("match_history", [])
	if history is Array:
		for entry: Variant in history:
			if entry is Dictionary:
				_history.append({"opponent": str(entry.get("opponent", "")),
					"won": _boolean(entry.get("won", false)),
					"bracket_id": str(entry.get("bracket_id", "")),
					"timestamp": int(number(entry.get("timestamp", 0), 0))})
	_trim()
	var sandbox: Variant = data.get("sandbox_state", {})
	if sandbox is Dictionary:
		_sandbox = _normalize_string_keys(sandbox)

func _trim() -> void:
	if _history.size() > MAX_MATCH_HISTORY:
		_history = _history.slice(_history.size() - MAX_MATCH_HISTORY)

static func number(value: Variant, fallback: float) -> float:
	if value is int or value is float or (value is String and value.is_valid_float()):
		var result: float = float(value)
		return result if is_finite(result) else fallback
	return fallback

static func _boolean(value: Variant) -> bool:
	return bool(value) if value is bool or value is int or value is float or value is String else false

static func _normalize_string_keys(source: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: Variant in source:
		out[str(key)] = source[key]
	return out.duplicate(true)
