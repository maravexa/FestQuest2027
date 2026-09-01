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


func _ready() -> void:
	if _profile() != null and _profile().has_profile():
		_load_from_disk()


## Records one finished match. `record` is MatchReplayRecorder.finalize()'s output; its header
## becomes the index entry and the whole record becomes the replay blob.
func record_match(record: Dictionary) -> void:
	if _profile() == null or not _profile().has_profile():
		return
	var header: Dictionary = (record.get("header", {}) as Dictionary).duplicate(true)
	if header.is_empty():
		return
	_id_serial += 1
	var id: String = "m%d_%d" % [int(Time.get_unix_time_from_system()), _id_serial]
	header["id"] = id
	header["has_replay"] = _write_replay(id, record)
	_entries.push_front(header)
	while _entries.size() > MAX_ENTRIES:
		var dropped: Dictionary = _entries.pop_back()
		_delete_replay(str(dropped.get("id", "")))
	_save_to_disk()
	history_changed.emit()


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
	history_changed.emit()

## Re-reads the active profile's history from disk (profile switch / Refresh Profile).
func reload_from_disk() -> void:
	_entries.clear()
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

func _save_to_disk() -> void:
	if _profile() == null or not _profile().has_profile():
		return
	var path: String = _profile().get_profile_path(INDEX_FILE)
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("MatchHistoryMgr: could not write %s" % path)
		return
	file.store_string(JSON.stringify({"version": SCHEMA_VERSION, "entries": _entries}, "\t"))

func _load_from_disk() -> void:
	_entries.clear()
	var path: String = _profile().get_profile_path(INDEX_FILE)
	if not FileAccess.file_exists(path):
		return
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not (parsed is Dictionary):
		push_warning("MatchHistoryMgr: %s is not valid JSON — starting empty" % INDEX_FILE)
		return
	var data: Dictionary = parsed as Dictionary
	if int(data.get("version", 1)) > SCHEMA_VERSION:
		push_warning("MatchHistoryMgr: index schema v%d is newer than v%d — skipping load"
			% [int(data.get("version", 1)), SCHEMA_VERSION])
		return
	var raw_entries: Variant = data.get("entries", [])
	if not (raw_entries is Array):
		return
	for raw: Variant in (raw_entries as Array):
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = raw as Dictionary
		# A blob deleted out from under the index (or a failed write) degrades to summary-only.
		if bool(entry.get("has_replay", false)) and not FileAccess.file_exists(_replay_path(str(entry.get("id", "")))):
			entry["has_replay"] = false
		_entries.append(entry)
	if _entries.size() > MAX_ENTRIES:
		_entries.resize(MAX_ENTRIES)
