## Explicit Core and dev-draft stores. Player/VR progress never writes either.
## The runtime reads only Core and can separately fall back to its shipped import.
## Local drafts are explicit to prevent settings from shadowing the map for a player.
extends RefCounted

const Codec = preload("res://ff27/scripts/roads/road_graph_document.gd")
const CORE_ROOT := "res://ff27/data/roads"
const PROFILES_ROOT := "user://profiles/"
const SUFFIX := ".road_graph.json"

var _map_id: String
var _base_sha256: String
var _profile_directory: String


func _init(map_id: String, base_sha256: String, profile_directory := "") -> void:
	_map_id = map_id
	_base_sha256 = base_sha256
	_profile_directory = profile_directory.trim_suffix("/")


func base_sha256() -> String:
	return _base_sha256

func load_core() -> Dictionary:
	if not _valid_binding():
		return Codec.failure(ERR_INVALID_PARAMETER, "Invalid road graph binding.")
	return _read(_core_path())


func load_draft() -> Dictionary:
	if not _valid_binding() or not _draft_allowed():
		return Codec.failure(ERR_UNAUTHORIZED, "The active DEV TOOLS profile is required to read a road draft.")
	return _read(_draft_path())


## expected_revision is the loaded token, or "" to create a missing document.
## A commit compares fresh on-disk bytes and replaces one file atomically; this
## guards a stale editor or sequential writers, not unrelated processes racing.
func save_core(graph: Dictionary, expected_revision: String) -> Dictionary:
	if not _valid_binding():
		return Codec.failure(ERR_INVALID_PARAMETER, "Invalid road graph binding.")
	if not OS.has_feature("editor") or not DevTools.is_dev_tools_enabled():
		return Codec.failure(ERR_UNAUTHORIZED, "Save to Core requires the Godot editor and DEV TOOLS.")
	return _save(_core_path(), graph, expected_revision)


func save_draft(graph: Dictionary, expected_revision: String) -> Dictionary:
	if not _valid_binding() or not _draft_allowed():
		return Codec.failure(ERR_UNAUTHORIZED, "The active DEV TOOLS profile is required to save a road draft.")
	return _save(_draft_path(), graph, expected_revision)


func _read(path: String) -> Dictionary:
	if DirAccess.dir_exists_absolute(path):
		return Codec.failure(ERR_FILE_BAD_PATH, "Road graph path is occupied by a directory.")
	if not FileAccess.file_exists(path):
		return {"ok": true, "found": false, "error": OK, "revision": ""}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return Codec.failure(FileAccess.get_open_error(), "Unable to open road graph.")
	var length := file.get_length()
	if length == 0 or length > Codec.MAX_BYTES:
		file.close()
		return Codec.failure(ERR_FILE_CORRUPT, "Road graph document size is invalid.")
	var bytes := file.get_buffer(length)
	file.close()
	if bytes.size() != length:
		return Codec.failure(ERR_FILE_CORRUPT, "Unable to read the full road graph.")
	return Codec.decode(_map_id, _base_sha256, bytes)


func _save(path: String, graph: Dictionary, expected_revision: String) -> Dictionary:
	if not expected_revision.is_empty() and not Codec.valid_sha256(expected_revision):
		return Codec.failure(ERR_INVALID_PARAMETER, "Invalid expected road revision.")
	var previous := _read(path)
	if not previous.ok:
		return previous
	if previous.revision != expected_revision:
		return Codec.failure(ERR_BUSY, "The saved roads changed; reload before saving.")
	var edit := Codec.encode(_map_id, _base_sha256, graph)
	if not edit.ok:
		return edit
	if edit.revision == previous.revision:
		edit.changed = false
		return edit
	var result := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if result != OK:
		return Codec.failure(result, "Unable to prepare the road graph folder.")
	# Same directory means replace stays on a single filesystem. Only our own
	# unique staging file is ever removed; failures leave the committed file alone.
	var temporary := "%s.%d.%d.tmp" % [path, OS.get_process_id(), Time.get_ticks_usec()]
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return Codec.failure(FileAccess.get_open_error(), "Unable to stage road graph.")
	file.store_buffer(edit.bytes)
	file.flush()
	result = file.get_error()
	file.close()
	if result != OK or FileAccess.get_file_as_bytes(temporary) != edit.bytes:
		DirAccess.remove_absolute(temporary)
		return Codec.failure(ERR_FILE_CANT_WRITE, "Road graph staging verification failed.")
	var latest := _read(path)
	if not latest.ok or latest.revision != expected_revision:
		DirAccess.remove_absolute(temporary)
		return Codec.failure(ERR_BUSY, "The saved roads changed before replacement.")
	result = DirAccess.rename_absolute(temporary, path)
	if result != OK:
		DirAccess.remove_absolute(temporary)
		return Codec.failure(result, "Road graph replacement failed; previous save retained.")
	edit.changed = true
	return edit


func _core_path() -> String:
	return CORE_ROOT.path_join(_map_id + SUFFIX)


func _draft_path() -> String:
	return _profile_directory.path_join("overworld/roads").path_join(_map_id + SUFFIX)


func _valid_binding() -> bool:
	return Codec.valid_id(_map_id) and Codec.valid_sha256(_base_sha256)


func _draft_allowed() -> bool:
	if not DevTools.is_dev_tools_enabled() or not ProfileMgr.has_profile():
		return false
	var active: String = ProfileMgr.get_profile_dir().trim_suffix("/")
	return _profile_directory == active and active.begins_with(PROFILES_ROOT) and not ".." in active.split("/")
