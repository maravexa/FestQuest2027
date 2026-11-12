extends RefCounted
## Single-process profile storage. Committed journals are replayed before new writes.
const JOURNAL := "profile_transaction.json"
static var _revisions: Dictionary = {}

static func revision(scope: String) -> int:
	return int(_revisions.get(scope, 0))

static func read(path: String, fallback: Dictionary = {}) -> Dictionary:
	RuntimeWorkMetrics.record(&"profile.read", 0)
	if not FileAccess.file_exists(path):
		return {"error": OK, "data": fallback.duplicate(true)}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"error": FileAccess.get_open_error(), "data": {}}
	var parser := JSON.new()
	var result := parser.parse(file.get_as_text())
	if result != OK or not parser.data is Dictionary:
		return {"error": ERR_FILE_CORRUPT, "data": {}}
	return {"error": OK, "data": parser.data}

static func write(path: String, value: Dictionary) -> Error:
	RuntimeWorkMetrics.record(&"profile.write", 0)
	RuntimeWorkMetrics.record(StringName("profile.write:"+path.get_file()),0)
	# Never replace an unreadable existing document, including during journal replay.
	var previous := read(path)
	if previous.error != OK:
		return previous.error
	var result := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if result != OK:
		return result
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(value, "\t"))
	file.flush()
	result = file.get_error()
	file.close()
	return DirAccess.rename_absolute(temporary, path) if result == OK else result

static func valid_name(value: Variant) -> bool:
	return value is String and not value.is_empty() and value == value.get_file() and value.ends_with(".json") and value != JOURNAL

static func _checksum(value: Dictionary) -> String:
	# JSON numbers reload as floats; hash their round-tripped representation.
	return JSON.stringify(JSON.parse_string(JSON.stringify(value))).sha256_text()

static func recover(scope: String, completing: bool = false) -> Error:
	var path := scope.path_join(JOURNAL)
	if not FileAccess.file_exists(path):
		return OK
	var loaded := read(path)
	if loaded.error != OK:
		return loaded.error
	var record: Dictionary = loaded.data
	if record.get("version") != 1 or not record.get("files") is Dictionary or record.files.is_empty():
		return ERR_FILE_CORRUPT
	if str(record.get("checksum", "")) != _checksum(record.files):
		return ERR_FILE_CORRUPT
	if not record.get("before_files") is Dictionary or record.before_files.size() != record.files.size() or str(record.get("before_checksum", "")) != _checksum(record.before_files):
		return ERR_FILE_CORRUPT
	if not record.get("order") is Array or record.order.size() != record.files.size():
		return ERR_FILE_CORRUPT
	var seen: Dictionary = {}
	for name: Variant in record.order:
		if not valid_name(name) or not record.files.has(name) or seen.has(name):
			return ERR_FILE_CORRUPT
		seen[name] = true
		if not record.before_files.has(name) or (record.before_files[name] != null and not record.before_files[name] is Dictionary):
			return ERR_FILE_CORRUPT
	var committed_files: Dictionary = record.files
	if record.has("rollback_files"):
		if not record.rollback_files is Dictionary or str(record.get("rollback_checksum", "")) != _checksum(record.rollback_files):
			return ERR_FILE_CORRUPT
		if record.rollback_files.size() != record.files.size():
			return ERR_FILE_CORRUPT
		for name: String in record.order:
			if not record.rollback_files.get(name) is Dictionary:
				return ERR_FILE_CORRUPT
		if not completing:
			record.files = record.rollback_files
	# Validate every target before touching any file.
	for name: Variant in record.files:
		if not valid_name(name) or not record.files[name] is Dictionary:
			return ERR_FILE_CORRUPT
		var existing := read(scope.path_join(name))
		if existing.error != OK:
			return existing.error
		# Only our before/after versions may be replayed. Preserve unexpected edits,
		# including syntactically valid but damaged participant documents.
		if not FileAccess.file_exists(scope.path_join(name)):
			if record.before_files[name] != null:
				return ERR_FILE_CORRUPT
		elif _checksum(existing.data) != _checksum(committed_files[name]):
			if record.before_files[name] == null or _checksum(existing.data) != _checksum(record.before_files[name]):
				return ERR_FILE_CORRUPT
	for name: String in record.order:
		var result := write(scope.path_join(name), record.files[name])
		if result != OK:
			return result
	var removed := DirAccess.remove_absolute(path)
	if removed == OK:
		_revisions[scope] = revision(scope) + 1
	return removed

static func commit(scope: String, files: Dictionary, rollback_files: Dictionary = {}) -> Error:
	var recovered := recover(scope)
	if recovered != OK:
		return recovered
	if files.is_empty():
		return ERR_INVALID_PARAMETER
	var before_files: Dictionary = {}
	for name: Variant in files:
		if not valid_name(name) or not files[name] is Dictionary:
			return ERR_INVALID_PARAMETER
		var existing := read(scope.path_join(name))
		if existing.error != OK:
			return existing.error
		before_files[name] = existing.data if FileAccess.file_exists(scope.path_join(name)) else null
	var record := {"version": 1, "files": files, "order": files.keys(), "checksum": _checksum(files), "before_files": before_files, "before_checksum": _checksum(before_files)}
	if not rollback_files.is_empty():
		if rollback_files.keys() != files.keys():
			return ERR_INVALID_PARAMETER
		record.rollback_files = rollback_files
		record.rollback_checksum = _checksum(rollback_files)
	var result := write(scope.path_join(JOURNAL), record)
	return recover(scope, true) if result == OK else result
