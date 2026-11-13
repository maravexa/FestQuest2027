extends "res://shared/progression/mini_game_profile_store.gd"
## Profile-owned Empire roster and progression with compatible plugin-slot keys.
const HERO_DECK_SIZE: int = 4
signal faction_changed(faction: int)
signal hero_deck_changed(card_ids: Array)

func _init() -> void:
	game_id = &"empire_icon"
	roster_key = "hero_deck"
	roster_limit = HERO_DECK_SIZE
	faction_scoped = true
	hero_rarities_only = true

func get_hero_deck() -> Array[StringName]:
	return get_deck()

func has_hero_deck() -> bool:
	return has_deck()

func set_hero_deck(ids: Array) -> bool:
	return set_deck(ids)

func add_hero(id: StringName) -> bool:
	return add_to_deck(id)

func remove_hero(id: StringName) -> bool:
	return remove_from_deck(id)

func _emit_state() -> void:
	super._emit_state()
	faction_changed.emit(get_faction())
	hero_deck_changed.emit(get_hero_deck())


func _faction_supported(faction: int) -> bool:
	if super._faction_supported(faction): return true
	var library: GDScript = load("res://empire_icon/scripts/ei_library.gd")
	return library.is_known_faction(faction)


func _has_custom_gameplay() -> bool:
	var library: GDScript = load("res://empire_icon/scripts/ei_library.gd")
	return get_faction() not in library.S25_GUILDS or library.has_registered_gameplay_content()


## Recovery adopts only a validated attempt, never an earlier progression document.
func valid_session_receipt(receipt: Dictionary) -> bool:
	if receipt.size() != 5 or not receipt.get("run_id") is String or not _run_id_valid(receipt.run_id): return false
	if receipt.get("profile_id") != _current_profile_id() or receipt.get("profile_id") != _profile_id: return false
	if receipt.get("game_id") != str(game_id) or not receipt.get("content_id") is String or not receipt.get("practice") is bool: return false
	return not EILibrary.get_map(StringName(receipt.content_id)).is_empty()

func snapshot_run_receipt(receipt: Dictionary) -> Dictionary:
	var id := str(receipt.get("run_id", ""))
	if not valid_session_receipt(receipt): return {}
	if _runs.has(id):
		var owner: Dictionary = _runs[id].run
		for key: String in ["profile_id", "game_id", "content_id"]:
			if owner.get(key) != receipt.get(key): return {}
		var frozen := owner.duplicate(true)
		frozen.practice = bool(frozen.practice) or bool(receipt.practice) or _has_modified_rules()
		owner.practice = bool(frozen.practice)
		return frozen
	return receipt.duplicate(true) if (_state.get("receipts", {}) as Dictionary).has(id) else {}

## Terminal qualification is frozen before persistence; retrying cannot requalify it.
func adopt_session_receipt(receipt: Dictionary, terminal: Dictionary = {}) -> Dictionary:
	if not valid_session_receipt(receipt): return {"ok": false, "error": "Invalid or foreign Empire match receipt."}
	var id: String = receipt.run_id
	if not terminal.is_empty() and (terminal.size() != 1 or not terminal.get("won") is bool):
		return {"ok": false, "error": "Invalid pending Empire result."}
	if (_state.get("receipts", {}) as Dictionary).has(id):
		var saved: Dictionary = _state.receipts[id]
		if saved.content_id != receipt.content_id or (not terminal.is_empty() and saved.won != terminal.won) or saved.qualified != (not bool(receipt.practice)):
			return {"ok": false, "error": "Empire result conflicts with its committed receipt."}
		return {"ok": true, "error": ""}
	if _runs.has(id):
		var owner: Dictionary = _runs[id].run
		for key: String in ["profile_id", "game_id", "content_id"]:
			if owner.get(key) != receipt.get(key): return {"ok": false, "error": "Empire attempt identity conflicts."}
		var pending: Dictionary = _runs[id].terminal
		if not pending.is_empty() and (terminal.is_empty() or pending.won != terminal.won or pending.qualified != (not bool(receipt.practice))):
			return {"ok": false, "error": "Empire pending result conflicts with its frozen receipt."}
		# Assistance is monotonic even when an older checkpoint is resumed in-process.
		receipt = receipt.duplicate(true)
		receipt.practice = bool(receipt.practice) or bool(owner.practice) if terminal.is_empty() else bool(receipt.practice)
	if terminal.is_empty():
		receipt = receipt.duplicate(true)
		receipt.practice = bool(receipt.practice) or _has_modified_rules()
	_runs[id] = {"run": receipt.duplicate(true), "terminal": {}}
	if not terminal.is_empty():
		_runs[id].terminal = {"won": terminal.won, "qualified": not bool(receipt.practice),
			"profile_id": receipt.profile_id, "game_id": str(game_id), "content_id": receipt.content_id}
	return {"ok": true, "error": ""}
