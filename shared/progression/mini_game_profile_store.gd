extends Node
## Profile-owned progression adapter for 3D mini-games. Slot payloads are recovery input.
const RosterRules = preload("res://shared/types/card_roster_rules.gd")
const VERSION := 1
const COUNTER_MAX := 2147483647

signal roster_changed(card_ids: Array)
signal progress_changed
signal persistence_failed(reason: String)

var game_id: StringName
var roster_key := "roster"
var roster_limit := 8
var faction_scoped := false
var hero_rarities_only := false
var _state: Dictionary = {}
var _profile_id := ""
var _load_failed := false
var _last_error := ""
var _runs: Dictionary = {}

func _ready() -> void:
	reload_from_disk()
	var loader: Node = get_node_or_null("/root/ModLoader")
	if loader != null:
		loader.mod_enabled_changed.connect(_on_mod_enabled_changed)
		loader.mod_list_changed.connect(_on_mod_content_changed)

func _profile() -> Node:
	return get_node("/root/ProfileMgr")

func _current_profile_id() -> String:
	return str(_profile().get_profile_id()) if _profile().has_profile() else ""

func _empty() -> Dictionary:
	return {"version": VERSION, "profile_id": _profile_id, roster_key: [], "reserve_ids": [],
		"cleared": [], "wins": 0, "losses": 0, "practice_wins": 0, "practice_losses": 0,
		"receipts": {}, "legacy_imports": [], "roster_configured": false, "faction": int(Constants.GuildFaction.IMPERIAL_LEGION)}

func file_name() -> String:
	return str(game_id) + ".json"

func _path() -> String:
	return str(_profile().get_profile_path(file_name()))

func _rules(faction: int = -1) -> RefCounted:
	var resolved_faction: int = get_faction() if faction < 0 else faction
	var rules: RefCounted = RosterRules.new()
	rules.total_limit = roster_limit
	rules.class_limits = {Constants.CardClass.ICON: roster_limit}
	rules.seasons = [Constants.Season.S25]
	rules.eligibility = func(card: CardDefinition) -> bool:
		return (not faction_scoped or int(card.faction) == resolved_faction) and (not hero_rarities_only or card.rarity in [Constants.Rarity.RARE, Constants.Rarity.EXOTIC])
	return rules

func _normalized(ids: Array) -> Dictionary:
	return _rules().normalize(ids)

func get_deck() -> Array[StringName]:
	var ids: Array = (_state.get(roster_key, []) as Array).duplicate()
	if not bool(_state.get("roster_configured", false)) and ids.is_empty() and (_state.get("reserve_ids", []) as Array).is_empty():
		# Defaults draw only from owned eligible Icons; installation never grants a roster.
		var available: Array = CardCollectionMgr.get_available_cards([Constants.Season.S25])
		available.sort_custom(func(a: CardDefinition, b: CardDefinition) -> bool: return String(a.id) < String(b.id))
		for card: CardDefinition in available:
			if _rules().accepts(card) and CardCollectionMgr.has_card(card.id): ids.append(card.id)
			if ids.size() >= roster_limit: break
	ids.append_array(_state.get("reserve_ids", []))
	var normalized := _normalized(ids)
	var result: Array[StringName] = []
	result.assign(normalized.card_ids)
	return result

func resolve_roster() -> Array[CardDefinition]:
	var cards: Array[CardDefinition] = []
	for id: StringName in get_deck():
		var card: CardDefinition = CardDatabase.get_card(id)
		if card != null: cards.append(card)
	return cards

func has_deck() -> bool:
	return not get_deck().is_empty()

func set_deck(ids: Array) -> bool:
	var selected: Array = ids.duplicate()
	# Dormant unsupported identities survive edits; an explicitly removed active identity does not.
	var active: Array[StringName] = get_deck()
	for id: Variant in _state.get("reserve_ids", []):
		if StringName(str(id)) not in active and id not in selected: selected.append(id)
	var candidate := _state.duplicate(true)
	var normalized := _normalized(selected)
	candidate[roster_key] = normalized.card_ids
	candidate.reserve_ids = normalized.reserve_ids
	candidate.roster_configured = true
	return _commit(candidate)

func add_to_deck(id: StringName) -> bool:
	var ids := get_deck()
	var card: CardDefinition = CardDatabase.get_card(id)
	if not _rules().add_error(ids, card).is_empty(): return false
	ids.append(id)
	var candidate := _state.duplicate(true)
	var normalized := _normalized(ids + _state.get("reserve_ids", []))
	candidate[roster_key] = normalized.card_ids
	candidate.reserve_ids = normalized.reserve_ids
	candidate.roster_configured = true
	return _commit(candidate)

func remove_from_deck(id: StringName) -> bool:
	var ids: Array = (_state.get(roster_key, []) as Array).duplicate()
	ids.append_array(_state.get("reserve_ids", []))
	# A default roster has not yet been persisted.
	if ids.is_empty(): ids.assign(get_deck())
	if id not in ids: return false
	ids.erase(id)
	var candidate := _state.duplicate(true)
	var normalized := _normalized(ids)
	candidate[roster_key] = normalized.card_ids
	candidate.reserve_ids = normalized.reserve_ids
	candidate.roster_configured = true
	return _commit(candidate)

## The Empire adapter supplies reviewed authored faction IDs without introducing 3D deps here.
func _faction_supported(faction: int) -> bool:
	return faction in Constants.GUILD_LOAD_ORDER

func get_faction() -> int:
	return int(_state.get("faction", Constants.GuildFaction.IMPERIAL_LEGION))

func set_faction(faction: int) -> void:
	if not _faction_supported(faction) or faction == get_faction(): return
	var candidate := _state.duplicate(true)
	candidate.faction = faction
	var ids: Array = (candidate[roster_key] as Array).duplicate()
	ids.append_array(candidate.reserve_ids)
	var normalized: Dictionary = _rules(faction).normalize(ids)
	candidate[roster_key] = normalized.card_ids
	candidate.reserve_ids = normalized.reserve_ids
	_commit(candidate)

func get_wins() -> int:
	return int(_state.get("wins", 0))

func get_losses() -> int:
	return int(_state.get("losses", 0))

func is_cleared(content_id: StringName) -> bool:
	return str(content_id) in _state.get("cleared", [])

func get_cleared_count() -> int:
	return (_state.get("cleared", []) as Array).size()

func get_last_error() -> String:
	return _last_error

func _has_hooks() -> bool:
	var loader: Node = get_node_or_null("/root/ModLoader")
	if loader == null: return false
	for mod: Dictionary in loader.get_mods_for_game(game_id):
		if not bool(mod.get("enabled", true)) or bool(mod.get("builtin", false)): continue
		if FileAccess.file_exists(str(mod.get("path", "")).path_join("hook.gd")): return true
	return false

## Presentation settings do not change qualification. Active mod cards can affect opponent pools.
func _has_modified_rules() -> bool:
	if _has_hooks() or _has_custom_gameplay(): return true
	for card: CardDefinition in CardDatabase.query([Constants.Season.S25], [], &""):
		if str(card.id).begins_with("mod_"): return true
	return false

func _has_custom_gameplay() -> bool:
	return false

func _on_mod_enabled_changed(_mod_id: StringName, enabled: bool) -> void:
	if enabled: _on_mod_content_changed()

func _on_mod_content_changed() -> void:
	if _runs.is_empty(): return
	var current: String = _current_profile_id()
	if _profile_id != current or not _has_modified_rules(): return
	for entry: Dictionary in _runs.values():
		if str(entry.run.profile_id) == current and entry.terminal.is_empty(): entry.run.practice = true

func begin_run(content_id: StringName, practice: bool = false) -> Dictionary:
	var run := {"run_id": Crypto.new().generate_random_bytes(16).hex_encode(),
		"profile_id": _current_profile_id(), "game_id": str(game_id), "content_id": str(content_id),
		"practice": practice or _has_modified_rules()}
	_runs[run.run_id] = {"run": run.duplicate(true), "terminal": {}}
	return run

func mark_run_assisted(run: Dictionary) -> void:
	var id := str(run.get("run_id", ""))
	if _runs.has(id) and _runs[id].terminal.is_empty():
		_runs[id].run.practice = true

func settle_run(run: Dictionary, won: bool) -> Dictionary:
	var id := str(run.get("run_id", ""))
	if not _runs.has(id):
		if (_state.get("receipts", {}) as Dictionary).has(id) and str(run.get("profile_id", "")) == _profile_id and str(run.get("game_id", "")) == str(game_id) and _profile_id == _current_profile_id():
			if str(run.get("content_id", "")) != str(_state.receipts[id].content_id): return _result(false, false, false, "Invalid match receipt identity.")
			return _result(true, bool(_state.receipts[id].qualified), true, "")
		return _result(false, false, false, "Unknown match receipt.")
	var entry: Dictionary = _runs[id]
	var owner: Dictionary = entry.run
	for field: String in ["profile_id", "game_id", "content_id"]:
		if run.get(field) != owner.get(field): return _result(false, false, false, "Invalid match receipt identity.")
	if entry.terminal.is_empty():
		entry.terminal = {"won": won, "qualified": not bool(owner.practice) and (str(owner.profile_id) != _current_profile_id() or not _has_modified_rules()),
			"profile_id": str(owner.profile_id), "game_id": str(game_id), "content_id": str(owner.content_id)}
	if owner.profile_id.is_empty() or owner.profile_id != _profile_id or _profile_id != _current_profile_id():
		return _result(false, false, false, "This match belongs to a different profile.")
	var terminal: Dictionary = entry.terminal
	if (_state.get("receipts", {}) as Dictionary).has(id):
		_runs.erase(id)
		return _result(true, bool(_state.receipts[id].qualified), true, "")
	var candidate := _state.duplicate(true)
	var prefix := "" if bool(terminal.qualified) else "practice_"
	var key := prefix + ("wins" if bool(terminal.won) else "losses")
	candidate[key] = mini(COUNTER_MAX, int(candidate.get(key, 0)) + 1)
	if bool(terminal.qualified) and bool(terminal.won) and owner.content_id not in candidate.cleared:
		candidate.cleared.append(str(owner.content_id))
	candidate.receipts[id] = terminal.duplicate()
	var saved := _commit(candidate)
	if saved:
		_runs.erase(id)
		var registry: Node = get_node_or_null("/root/ModRegistry")
		if registry != null:
			registry.observe(&"mini_game_result", {"api_version": 1, "game_id": str(game_id),
				"profile_id": str(owner.profile_id), "run_id": id, "outcome": "victory" if bool(terminal.won) else "defeat",
				"qualified": bool(terminal.qualified), "metrics": {"content_id": str(owner.content_id), "wins": int(candidate.wins), "losses": int(candidate.losses)}})
	if saved and bool(terminal.qualified) and str(owner.profile_id) == _current_profile_id():
		var achievements: Node = get_node_or_null("/root/AchievementMgr")
		if achievements != null: achievements.check_all()
	return _result(saved, bool(terminal.qualified), false, "" if saved else _last_error)

func _result(saved: bool, qualified: bool, duplicate: bool, error: String) -> Dictionary:
	return {"saved": saved, "qualified": qualified, "duplicate": duplicate, "error": error}

## Compatibility for callers without a retained attempt; new match hosts retain begin_run().
func record_result(content_id: StringName, won: bool) -> void:
	settle_run(begin_run(content_id), won)

func serialize() -> Dictionary:
	return _state.duplicate(true)

func _whole_number(value: Variant, maximum: int = COUNTER_MAX) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == floorf(float(value)) and float(value) >= 0.0 and float(value) <= maximum

func _identity_array(value: Variant) -> bool:
	if not value is Array or value.size() > 10000: return false
	var seen: Dictionary = {}
	for identity: Variant in value:
		if not (identity is String or identity is StringName) or str(identity).is_empty() or str(identity).length() > 512 or seen.has(str(identity)): return false
		seen[str(identity)] = true
	return true

func _run_id_valid(id: String) -> bool:
	if id.length() != 32: return false
	for character: String in id:
		if character not in "0123456789abcdef": return false
	return true

func _valid_document(data: Dictionary) -> bool:
	if not _whole_number(data.get("version")) or int(data.version) != VERSION: return false
	if not data.get("profile_id") is String or str(data.profile_id).is_empty(): return false
	for key: String in [roster_key, "reserve_ids", "cleared"]:
		if not _identity_array(data.get(key)): return false
	for identity: Variant in data[roster_key]:
		if identity in data.reserve_ids: return false
	if not data.get("legacy_imports") is Array or data.legacy_imports.size() > 128: return false
	for imported: Variant in data.legacy_imports:
		if not imported is Dictionary: return false
	if not data.get("roster_configured", false) is bool: return false
	for key: String in ["wins", "losses", "practice_wins", "practice_losses", "faction"]:
		if not _whole_number(data.get(key)): return false
	if not data.get("receipts") is Dictionary: return false
	for raw_id: Variant in data.receipts:
		if not raw_id is String or not _run_id_valid(raw_id): return false
		var receipt: Variant = data.receipts[raw_id]
		if not receipt is Dictionary or receipt.size() != 5: return false
		if not receipt.get("won") is bool or not receipt.get("qualified") is bool: return false
		if receipt.get("profile_id") != data.profile_id or receipt.get("game_id") != str(game_id): return false
		if not receipt.get("content_id") is String or str(receipt.content_id).length() > 512: return false
	return true

func _valid_legacy(data: Dictionary) -> bool:
	if not data.get(roster_key, []) is Array: return false
	for raw: Variant in data.get(roster_key, []):
		if not (raw is String or raw is StringName) or str(raw).length() > 512: return false
	for key: String in ["wins", "losses", "faction"]:
		if data.has(key) and not _whole_number(data[key]): return false
	if data.has("version") and (not _whole_number(data.version) or int(data.version) > VERSION): return false
	return true

func deserialize(data: Dictionary) -> void:
	if data.is_empty() or _profile_id.is_empty() or _load_failed: return
	var candidate := _state.duplicate(true)
	# Existing profile documents are authoritative; old/foreign slot state is recovery data only.
	if FileAccess.file_exists(_path()) or not _valid_legacy(data) or str(data.get("profile_id", _profile_id)) != _profile_id:
		if data not in candidate.legacy_imports: candidate.legacy_imports.append(data.duplicate(true))
		_commit(candidate)
		return
	# Unscoped historic counters were never qualified. Preserve them without inventing wins.
	if faction_scoped and _faction_supported(int(data.get("faction", get_faction()))):
		candidate.faction = int(data.get("faction", get_faction()))
	var normalized: Dictionary = _rules(int(candidate.faction)).normalize(data.get(roster_key, []))
	candidate.roster_configured = not (data.get(roster_key, []) as Array).is_empty()
	candidate[roster_key] = normalized.card_ids
	candidate.reserve_ids = normalized.reserve_ids
	candidate.legacy_imports.append(data.duplicate(true))
	_commit(candidate)

func reset_for_new_profile() -> void:
	_profile_id = _current_profile_id()
	_load_failed = false
	_state = _empty()
	_last_error = ""
	if not _profile_id.is_empty() and FileAccess.file_exists(_path()):
		reload_from_disk()
	else:
		_emit_state()

func reload_from_disk() -> void:
	_profile_id = _current_profile_id()
	_state = _empty()
	_load_failed = false
	_last_error = ""
	if _profile_id.is_empty() or not FileAccess.file_exists(_path()):
		_emit_state()
		_on_mod_content_changed()
		return
	var file := FileAccess.open(_path(), FileAccess.READ)
	var parsed: Variant = JSON.parse_string(file.get_as_text()) if file != null else null
	if file != null: file.close()
	if not parsed is Dictionary or not _valid_document(parsed) or str(parsed.get("profile_id", "")) != _profile_id:
		_load_failed = true
		_fail("Progress could not be read; restore its file before saving.")
	else:
		_state.merge(parsed, true)
		if not parsed.has("roster_configured"):
			_state.roster_configured = not (_state[roster_key] as Array).is_empty() or not (_state.reserve_ids as Array).is_empty()
	_emit_state()
	_on_mod_content_changed()

func _commit(candidate: Dictionary) -> bool:
	if _profile_id.is_empty() or _profile_id != _current_profile_id(): return _fail("Select a profile before saving progress.")
	if _load_failed: return _fail("Progress could not be read; restore its file before saving.")
	candidate.version = VERSION
	candidate.profile_id = _profile_id
	if not _valid_document(candidate): return _fail("Progress document is invalid; previous progress is unchanged.")
	var temporary := _path() + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null: return _fail("Progress not saved. Previous progress is unchanged; retry saving.")
	file.store_string(JSON.stringify(candidate, "\t"))
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK or DirAccess.rename_absolute(temporary, _path()) != OK:
		DirAccess.remove_absolute(temporary)
		return _fail("Progress not saved. Previous progress is unchanged; retry saving.")
	_state = candidate.duplicate(true)
	_last_error = ""
	_emit_state()
	return true

func _fail(reason: String) -> bool:
	_last_error = reason
	persistence_failed.emit(reason)
	return false

func _emit_state() -> void:
	roster_changed.emit(get_deck())
	progress_changed.emit()


## Only the explicit profile-archive adoption path may change a validated document's owner.
## Unknown/corrupt schemas stay byte-for-byte intact and remain quarantined at load.
func rebind_imported_document(directory: String, incoming_profile_id: String) -> bool:
	var path: String = directory.path_join(file_name())
	if not FileAccess.file_exists(path): return true
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary or not _valid_document(parsed): return true
	parsed.profile_id = incoming_profile_id
	for id: String in parsed.receipts:
		parsed.receipts[id].profile_id = incoming_profile_id
	var temporary: String = path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null: return false
	file.store_string(JSON.stringify(parsed, "\t"))
	file.flush()
	var error: Error = file.get_error()
	file.close()
	if error != OK or DirAccess.rename_absolute(temporary, path) != OK:
		DirAccess.remove_absolute(temporary)
		return false
	return true
