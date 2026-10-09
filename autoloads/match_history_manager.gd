## MatchHistoryMgr — per-profile Icons TCG match history + replay storage.
##
## Fed by CardBattleController._save_match_history at the end of every real match (tutorial
## lessons, sandbox-touched matches and LAN guest views are excluded at the source). Each record —
## {header, log, events, snapshots}, built by MatchReplayRecorder — is split here into:
##   • an INDEX ENTRY (the header + per-match stats), kept in match_history.json for the Match
##     History list and its summary pane, newest first, capped at MAX_ENTRIES;
##   • a REPLAY BLOB, the full record gzip-compressed into match_history/<id>.replay, loaded only
##     when the player actually presses Watch Replay.
##
## Storage is PROFILE-scoped and immediate (user://profiles/<id>/…), following StatsMgr /
## CardSkinMgr — but deliberately WITHOUT the second, save-slot serialization those managers have:
## history is a chronicle of matches actually played, and loading an older save slot must not
## un-play them (and replay blobs have no business inside a save file). For the same reason
## ProfileArchive excludes match_history/ from exported .iconsprofile archives.
##
## No class_name: an autoload's singleton name and a global class_name must not collide.
## Registered in project.godot after the ProfileMgr cluster; reach it via the autoload global
## MatchHistoryMgr (or get_node("/root/MatchHistoryMgr") from profile-cluster code).
extends Node

const ProfileJSON = preload("res://shared/util/profile_json.gd")

## Emitted whenever the history list changes (a match recorded, a reload, a profile switch).
signal history_changed

## Index schema version (the replay blob carries its own — MatchReplayRecorder.RECORD_VERSION).
const SCHEMA_VERSION: int = 1
const INDEX_FILE: String = "match_history.json"
const REPLAY_DIR: String = "match_history"
## Hard cap on retained matches. Every entry beyond it is dropped oldest-first, replay blob
## included, so history can never grow a profile without bound (~40 gzipped replays is a few MB).
const MAX_ENTRIES: int = 40

## History entries, NEWEST FIRST. Each is the record's header plus {"id": String,
## "has_replay": bool}; see CardBattleController._build_history_header for the header fields.
var _entries: Array[Dictionary] = []

## Monotonic disambiguator for ids minted in the same second.
var _id_serial: int = 0
## An unreadable index is preserved and blocks new commits until an explicit reload succeeds.
var _load_failed: bool = false


func _ready() -> void:
	if _profile() != null and _profile().has_profile():
		_load_from_disk()


## Records one finished match. `record` is MatchReplayRecorder.finalize()'s output; its header
## becomes the index entry and the whole record becomes the replay blob.
func record_match(record: Dictionary, profile_id: String = "") -> Error:
	if _profile() == null or not _profile().has_profile():
		return ERR_UNCONFIGURED
	if not profile_id.is_empty() and profile_id != str(_profile().get_profile_id()):
		return ERR_UNAUTHORIZED
	if _load_failed:
		return ERR_FILE_CORRUPT
	var header: Dictionary = (record.get("header", {}) as Dictionary).duplicate(true)
	if header.is_empty():
		return ERR_INVALID_DATA
	var previous_serial: int = _id_serial
	var id: String = _next_record_id()
	header["id"] = id
	header["has_replay"] = _write_replay(id, record)
	var previous_entries: Array[Dictionary] = _entries.duplicate(true)
	_entries.push_front(header)
	var dropped_entries: Array[Dictionary] = []
	while _entries.size() > MAX_ENTRIES:
		dropped_entries.append(_entries.pop_back())
	var saved: Error = _save_to_disk()
	if saved != OK:
		_entries = previous_entries
		_id_serial = previous_serial
		if bool(header["has_replay"]):
			_delete_replay(id)
		return saved
	for dropped: Dictionary in dropped_entries:
		_delete_replay(str(dropped.get("id", "")))
	history_changed.emit()
	return OK


## Reloads/restarts can reset the serial within the same wall-clock second. Never overwrite a
## previous replay (including an orphan left by an interrupted commit) when allocating a new one.
func _next_record_id() -> String:
	var timestamp: int = int(Time.get_unix_time_from_system())
	while true:
		_id_serial += 1
		var candidate: String = "m%d_%d" % [timestamp, _id_serial]
		var used := FileAccess.file_exists(_replay_path(candidate)) \
			or DirAccess.dir_exists_absolute(_replay_path(candidate))
		for entry: Dictionary in _entries:
			if str(entry.get("id", "")) == candidate:
				used = true
				break
		if not used:
			return candidate
	return ""


## Every recorded match, newest first (deep copies — mutate freely).
func list_matches() -> Array[Dictionary]:
	return _entries.duplicate(true)


## Loads one match's full replay record ({header, log, events, snapshots}), or {} when the blob is
## missing / unreadable (the entry then shows summary-only in the UI).
func load_replay(id: String) -> Dictionary:
	var path: String = _replay_path(id)
	if path.is_empty() or not FileAccess.file_exists(path):
		return {}
	var file: FileAccess = FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_GZIP)
	if file == null:
		return {}
	var data: Variant = file.get_var()
	if data is Dictionary:
		return data as Dictionary
	push_warning("MatchHistoryMgr: replay '%s' did not decode to a Dictionary" % id)
	return {}


# ---------------------------------------------------------------------------
# ProfileMgr lifecycle (mirrors StatsMgr / CardSkinMgr — see _resync_managers)
# ---------------------------------------------------------------------------

## A brand-new profile starts with an empty history (its directory holds no replays yet).
func reset_for_new_profile() -> void:
	_entries.clear()
	_id_serial = 0
	_load_failed = false
	history_changed.emit()

## Re-reads the active profile's history from disk (profile switch / Refresh Profile).
func reload_from_disk() -> void:
	_entries.clear()
	_load_failed = false
	if _profile() != null and _profile().has_profile():
		_load_from_disk()
	history_changed.emit()


# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------

## Reach ProfileMgr through the tree, matching the rest of the profile cluster (its cyclic
## dependencies make the compile-time global unreliable inside the cluster itself).
func _profile() -> Node:
	return get_node_or_null("/root/ProfileMgr")

func _replay_dir() -> String:
	if _profile() == null or not _profile().has_profile():
		return ""
	return str(_profile().get_profile_path(REPLAY_DIR))

func _replay_path(id: String) -> String:
	if id.is_empty() or not id.is_valid_filename():
		return ""
	var dir: String = _replay_dir()
	return "" if dir.is_empty() else dir.path_join(id + ".replay")

## Gzip-writes the full record. Returns true on success (drives the entry's has_replay flag).
func _write_replay(id: String, record: Dictionary) -> bool:
	var dir: String = _replay_dir()
	if dir.is_empty():
		return false
	DirAccess.make_dir_recursive_absolute(dir)
	var file: FileAccess = FileAccess.open_compressed(_replay_path(id), FileAccess.WRITE, FileAccess.COMPRESSION_GZIP)
	if file == null:
		push_warning("MatchHistoryMgr: could not write replay '%s' (%s)" % [id, error_string(FileAccess.get_open_error())])
		return false
	file.store_var(record)
	return true

func _delete_replay(id: String) -> void:
	var path: String = _replay_path(id)
	if not path.is_empty() and FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)

func _save_to_disk() -> Error:
	if _profile() == null or not _profile().has_profile():
		return ERR_UNCONFIGURED
	var path: String = _profile().get_profile_path(INDEX_FILE)
	var result: Error = ProfileJSON.write(path, {"version": SCHEMA_VERSION, "entries": _entries})
	if result != OK:
		push_warning("MatchHistoryMgr: could not write %s (%s)" % [path, error_string(result)])
	return result

func _load_from_disk() -> void:
	_entries.clear()
	var path: String = _profile().get_profile_path(INDEX_FILE)
	if not FileAccess.file_exists(path):
		return
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		_load_failed = true
		return
	var parser := JSON.new()
	var parse_status: Error = parser.parse(file.get_as_text())
	var parsed: Variant = parser.data if parse_status == OK else null
	if not (parsed is Dictionary):
		push_warning("MatchHistoryMgr: %s is not valid JSON — starting empty" % INDEX_FILE)
		_load_failed = true
		return
	var data: Dictionary = parsed as Dictionary
	if int(data.get("version", 1)) > SCHEMA_VERSION:
		push_warning("MatchHistoryMgr: index schema v%d is newer than v%d — skipping load"
			% [int(data.get("version", 1)), SCHEMA_VERSION])
		_load_failed = true
		return
	var raw_entries: Variant = data.get("entries", [])
	if not (raw_entries is Array):
		_load_failed = true
		return
	for raw: Variant in (raw_entries as Array):
		# Never normalize a partially corrupt index and later overwrite the original bytes. One bad
		# entry makes the whole index read-only until the user repairs it or a later reload succeeds.
		if not (raw is Dictionary):
			_entries.clear()
			_load_failed = true
			return
		var entry: Dictionary = raw as Dictionary
		var entry_id: Variant = entry.get("id", null)
		var replay_flag: Variant = entry.get("has_replay", null)
		if not (entry_id is String) or (entry_id as String).is_empty() \
				or not (entry_id as String).is_valid_filename() or not (replay_flag is bool):
			_entries.clear()
			_load_failed = true
			return
		# A blob deleted out from under the index (or a failed write) degrades to summary-only.
		if bool(entry.get("has_replay", false)) and not FileAccess.file_exists(_replay_path(str(entry.get("id", "")))):
			entry["has_replay"] = false
		_entries.append(entry)
	if _entries.size() > MAX_ENTRIES:
		_entries.resize(MAX_ENTRIES)
