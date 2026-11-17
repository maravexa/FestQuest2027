extends RefCounted
## Single-process, profile-bound recovery records; engine payloads never load as objects.
## Two committed generations survive interrupted replacement. Corruption fails closed:
## falling back across an unreadable retirement could resurrect an already settled run.
const SCHEMA := 1
const MAX_BYTES := 8 * 1024 * 1024
const MAX_REVISION := 2147483647
const MAX_SAFE_INTEGER := 9007199254740991
const MAX_DEPTH := 64
const NATIVE_COPY_DEPTH := 16
var _profile_id: String
var _profile_dir: String
var _game_id: String
# Cache only validated immutable records; every access still reads and hashes disk bytes.
var _slot_cache: Dictionary = {}
# Opt-in, single-owner proof of the original input to a private normalized record.
# Never return this text or use it without fresh disk/CAS and plain-data admission.
# Conservative character bound caps both UTF-32 storage and worst-case UTF-8.
var _cache_graph_input := false
var _last_graph_input: Dictionary = {}
var last_timings_us: Dictionary = {}
var last_prepare_usec := 0
enum JobState { IDLE, READY, RUNNING }
var _job_state := JobState.IDLE
var _job_lock := Mutex.new()
var _prepared_job: Dictionary = {}

func _init(profile_id: String, profile_dir: String, game_id: String, cache_graph_input: bool = false) -> void:
	_profile_id = profile_id
	_profile_dir = profile_dir
	_game_id = game_id
	_cache_graph_input = cache_graph_input

func _valid_identity(value: String) -> bool:
	if value.is_empty() or value.length() > 128: return false
	for ch: String in value:
		if not "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-".contains(ch): return false
	return true

func _valid_binding() -> bool:
	return _valid_identity(_profile_id) and _valid_identity(_game_id) and _profile_dir.begins_with("user://") and not ".." in _profile_dir.split("/")

func _path(slot: int) -> String:
	return _profile_dir.path_join("active_sessions").path_join(_game_id + "." + str(slot) + ".json")

func _result(code: int, message: String = "", session: Dictionary = {}) -> Dictionary:
	var detached := copy_plain(session)
	if not detached.ok:
		return {"error": ERR_INVALID_DATA, "message": "Recovery result exceeds the plain-data contract.", "found": false, "revision": 0, "session": {}, "recovered": false}
	return {"error": code, "message": message, "found": code == OK and not session.is_empty() and not bool(session.get("retired", false)),
		"revision": int(session.get("revision", 0)), "session": detached.value, "recovered": false}

## Validation precedes any copy. Native deep duplicate has its own smaller recursion cap;
## use it only for proven shallow inputs, never as validation or a deep-data boundary.
static func copy_plain(value: Variant, initial_depth: int = 0) -> Dictionary:
	var maximum := _plain_depth(value, initial_depth)
	if maximum < 0:
		return {"ok": false, "error": "Recovery contains unsupported values or exceeds the full-record depth limit.", "value": null, "maximum_depth": -1}
	var copied: Variant = value
	if value is Dictionary or value is Array:
		copied = value.duplicate(true) if maximum - initial_depth <= NATIVE_COPY_DEPTH else _copy_validated(value)
	return {"ok": true, "error": "", "value": copied, "maximum_depth": maximum}

static func _plain_depth(value: Variant, depth: int = 0) -> int:
	if depth < 0 or depth > MAX_DEPTH: return -1
	var kind := typeof(value)
	if kind == TYPE_STRING or kind == TYPE_NIL or kind == TYPE_BOOL or kind == TYPE_STRING_NAME: return depth
	if kind == TYPE_INT: return depth if value >= -MAX_SAFE_INTEGER and value <= MAX_SAFE_INTEGER else -1
	if kind == TYPE_FLOAT: return depth if is_finite(value) and absf(value) <= MAX_SAFE_INTEGER else -1
	if kind == TYPE_ARRAY:
		if value.is_empty(): return depth
		if depth == MAX_DEPTH: return -1
		var maximum := depth + 1
		for entry: Variant in value:
			var child_kind := typeof(entry)
			if child_kind == TYPE_STRING or child_kind == TYPE_NIL or child_kind == TYPE_BOOL or child_kind == TYPE_STRING_NAME: continue
			if child_kind == TYPE_INT:
				if entry < -MAX_SAFE_INTEGER or entry > MAX_SAFE_INTEGER: return -1
				continue
			if child_kind == TYPE_FLOAT:
				if not is_finite(entry) or absf(entry) > MAX_SAFE_INTEGER: return -1
				continue
			if child_kind != TYPE_ARRAY and child_kind != TYPE_DICTIONARY: return -1
			var child := _plain_depth(entry, depth + 1)
			if child < 0: return -1
			maximum = maxi(maximum, child)
		return maximum
	if kind == TYPE_DICTIONARY:
		if value.is_empty(): return depth
		if depth == MAX_DEPTH: return -1
		var maximum := depth + 1
		for key: Variant in value:
			if not (key is String or key is StringName): return -1
			var entry: Variant = value[key]
			var child_kind := typeof(entry)
			if child_kind == TYPE_STRING or child_kind == TYPE_NIL or child_kind == TYPE_BOOL or child_kind == TYPE_STRING_NAME: continue
			if child_kind == TYPE_INT:
				if entry < -MAX_SAFE_INTEGER or entry > MAX_SAFE_INTEGER: return -1
				continue
			if child_kind == TYPE_FLOAT:
				if not is_finite(entry) or absf(entry) > MAX_SAFE_INTEGER: return -1
				continue
			if child_kind != TYPE_ARRAY and child_kind != TYPE_DICTIONARY: return -1
			var child := _plain_depth(entry, depth + 1)
			if child < 0: return -1
			maximum = maxi(maximum, child)
		return maximum
	return -1

static func _copy_validated(value: Variant) -> Variant:
	if value is Dictionary:
		var copied := {}
		for key: Variant in value: copied[key] = _copy_validated(value[key])
		return copied
	if value is Array:
		var copied := []
		for item: Variant in value: copied.append(_copy_validated(item))
		return copied
	return value

## Only validated plain values; do not use native container equality above its depth cap.
static func plain_equal(left: Variant, right: Variant) -> bool:
	if left is Dictionary:
		if not right is Dictionary or left.size() != right.size(): return false
		for key: Variant in left:
			if not right.has(key) or not plain_equal(left[key], right[key]): return false
		return true
	if left is Array:
		if not right is Array or left.size() != right.size(): return false
		for index in left.size():
			if not plain_equal(left[index], right[index]): return false
		return true
	if (left is int or left is float) and (right is int or right is float): return left == right
	return typeof(left) == typeof(right) and left == right

func _json_safe(value: Variant, depth: int = 0) -> bool:
	return _plain_depth(value, depth) >= 0

func _checksum(record: Dictionary) -> String:
	# Normalize numeric representation to the same JSON round trip used on disk.
	return JSON.stringify(JSON.parse_string(JSON.stringify(record, "", true, true)), "", true, true).sha256_text()

## Private results may borrow validated cache records. No private record crosses a public
## boundary; callers receive a single detached clone using its already-proven depth.
func _private_result(code: int, message: String = "", session: Dictionary = {}, maximum_depth: int = 0, checksum: String = "") -> Dictionary:
	return {"error": code, "message": message, "found": code == OK and not session.is_empty() and not bool(session.get("retired", false)),
		"revision": int(session.get("revision", 0)), "session": session, "recovered": false,
		"maximum_depth": maximum_depth, "record_checksum": checksum}

func _export_result(value: Dictionary, receipt: bool = false) -> Dictionary:
	var session: Dictionary = {}
	if not receipt and not value.session.is_empty():
		session = value.session.duplicate(true) if int(value.maximum_depth) <= NATIVE_COPY_DEPTH else _copy_validated(value.session)
	return {"error": value.error, "message": value.message, "found": value.found,
		"revision": value.revision, "session": session, "recovered": false}

func _read_slot(path: String) -> Dictionary:
	if not _begin_operation(): return _result(ERR_BUSY, "Recovery store has a pending operation.")
	var result := _export_result(_read_slot_private(path))
	_end_operation()
	return result

func _read_slot_private(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		_slot_cache.erase(path)
		return _private_result(OK)
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null: return _private_result(FileAccess.get_open_error(), "Unable to read recovery record.")
	if file.get_length() > MAX_BYTES:
		return _private_result(ERR_FILE_CORRUPT, "Recovery record exceeds the supported size.")
	var raw := file.get_as_text()
	var digest := raw.sha256_text()
	if _slot_cache.has(path) and _slot_cache[path].digest == digest:
		var cached: Dictionary = _slot_cache[path]
		return _private_result(OK, "", cached.record, cached.maximum_depth, cached.checksum)
	var parser := JSON.new()
	if parser.parse(raw) != OK:
		return _private_result(ERR_FILE_CORRUPT, "Malformed recovery record; files preserved.")
	var parsed: Variant = parser.data
	if not parsed is Dictionary or not parsed.get("record") is Dictionary or not parsed.get("checksum") is String:
		return _private_result(ERR_FILE_CORRUPT, "Malformed recovery record; files preserved.")
	var record: Dictionary = parsed.record
	var maximum_depth := _plain_depth(record)
	if maximum_depth < 0 or parsed.checksum != JSON.stringify(record, "", true, true).sha256_text():
		return _private_result(ERR_FILE_CORRUPT, "Recovery checksum mismatch; files preserved.")
	if not (record.get("schema") is int or record.get("schema") is float) or record.schema != SCHEMA:
		return _private_result(ERR_UNAVAILABLE, "Unsupported recovery schema; files preserved.")
	if record.get("profile_id") != _profile_id or record.get("game_id") != _game_id:
		return _private_result(ERR_INVALID_DATA, "Recovery identity mismatch; files preserved.")
	var revision: Variant = record.get("revision")
	if not (revision is int or revision is float) or revision != floor(revision) or revision < 1 or revision > MAX_REVISION:
		return _private_result(ERR_FILE_CORRUPT, "Invalid recovery revision.")
	if not record.get("session_id") is String or not _valid_identity(record.session_id) or not record.get("retired") is bool or not record.get("payload") is Dictionary or not record.get("context") is Dictionary:
		return _private_result(ERR_FILE_CORRUPT, "Invalid recovery envelope.")
	_slot_cache[path] = {"digest": digest, "record": record, "maximum_depth": maximum_depth, "checksum": str(parsed.checksum)}
	return _private_result(OK, "", record, maximum_depth, str(parsed.checksum))

func _read_generations_private() -> Dictionary:
	if not _valid_binding(): return {"error": ERR_INVALID_PARAMETER, "message": "Invalid recovery profile binding.", "roots": [], "latest": _private_result(OK)}
	var roots: Array = []
	var latest := _private_result(OK)
	for slot in 2:
		var loaded := _read_slot_private(_path(slot))
		if loaded.error != OK:
			return {"error": loaded.error, "message": loaded.message, "roots": [], "latest": loaded}
		if loaded.session.is_empty(): continue
		if not latest.session.is_empty() and int(latest.revision) == int(loaded.revision) and latest.record_checksum != loaded.record_checksum:
			return {"error": ERR_FILE_CORRUPT, "message": "Conflicting recovery generations.", "roots": [], "latest": _private_result(ERR_FILE_CORRUPT, "Conflicting recovery generations.")}
		roots.append(loaded)
		if latest.session.is_empty() or loaded.revision > latest.revision: latest = loaded
	return {"error": OK, "message": "", "roots": roots, "latest": latest}

## Both generations are retention roots. Consumers receive detached records only.
func read_generations() -> Dictionary:
	if not _begin_operation(): return {"error": ERR_BUSY, "message": "Recovery store has a pending operation.", "generations": [], "revision": 0}
	var result := _export_generations()
	_end_operation()
	return result

func _export_generations() -> Dictionary:
	var records := _read_generations_private()
	if records.error != OK: return {"error": records.error, "message": records.message, "generations": [], "revision": 0}
	var generations: Array = []
	for root: Dictionary in records.roots: generations.append(_export_result(root).session)
	return {"error": OK, "message": "", "generations": generations, "revision": int(records.latest.revision)}

func load_session() -> Dictionary:
	if not _begin_operation(): return _result(ERR_BUSY, "Recovery store has a pending operation.")
	var result := _load_session()
	_end_operation()
	return result

func _load_session() -> Dictionary:
	var started := Time.get_ticks_usec()
	var records := _read_generations_private()
	var timings := {"read_validate": Time.get_ticks_usec() - started}
	var before_copy := Time.get_ticks_usec()
	var result := _export_result(records.latest) if records.error == OK else _result(int(records.error), str(records.message))
	timings["result_copy"] = Time.get_ticks_usec() - before_copy
	return _timed(result, timings, started)

func commit(session_id: String, payload: Dictionary, context: Dictionary = {}, expected_revision: int = -1) -> Dictionary:
	return _commit(session_id, payload, context, expected_revision, false, false)

## Same durable operation, without exporting the private cached payload graph.
func commit_receipt(session_id: String, payload: Dictionary, context: Dictionary = {}, expected_revision: int = -1) -> Dictionary:
	return _commit(session_id, payload, context, expected_revision, false, true)

## Text inputs contain no game objects. Parse a new owned graph and validate it before
## the ordinary durable operation; graph APIs keep their existing admission semantics.
func commit_json(session_id: String, payload_json: String, context: Dictionary = {}, expected_revision: int = -1) -> Dictionary:
	return _commit_json(session_id, payload_json, context, expected_revision, false)

func commit_json_receipt(session_id: String, payload_json: String, context: Dictionary = {}, expected_revision: int = -1) -> Dictionary:
	return _commit_json(session_id, payload_json, context, expected_revision, true)

func _commit_json(session_id: String, payload_json: String, context: Dictionary, expected_revision: int, receipt: bool) -> Dictionary:
	if not _begin_operation(): return _result(ERR_BUSY, "Recovery store has a pending operation.")
	var started := Time.get_ticks_usec()
	var timings := {}
	var code := _json_admission(session_id, payload_json, context)
	if code != OK:
		var rejected := _complete(_private_result(code, "Recovery text or context exceeds its plain-data contract."), receipt, timings, started)
		_end_operation()
		return rejected
	var context_json := JSON.stringify(context, "", true, true)
	timings.context_prepare = Time.get_ticks_usec() - started
	var decoded := _decode_json_candidate(session_id, payload_json, context_json)
	timings.merge(decoded.timings)
	var result: Dictionary
	if decoded.error != OK:
		result = _complete(_private_result(decoded.error, decoded.message), receipt, timings, started)
	else:
		result = _commit_parsed(decoded.record, decoded.maximum_depth, expected_revision, receipt, timings, started)
	_end_operation()
	return result

func _json_admission(session_id: String, payload_json: String, context: Dictionary) -> Error:
	if not _valid_identity(session_id) or not _valid_binding() or not _json_safe(context, 1): return ERR_INVALID_PARAMETER
	if payload_json.length() > MAX_BYTES: return ERR_OUT_OF_MEMORY
	return OK

## Each parsed graph is new and private. The envelope comes from this bound Store,
## never from text-supplied profile/game/session/revision fields.
func _decode_json_candidate(session_id: String, payload_json: String, context_json: String) -> Dictionary:
	var started := Time.get_ticks_usec()
	var payload := JSON.new()
	var context := JSON.new()
	if payload.parse(payload_json) != OK or not payload.data is Dictionary or context.parse(context_json) != OK or not context.data is Dictionary:
		return {"error": ERR_INVALID_PARAMETER, "message": "Recovery text must contain plain JSON dictionaries.", "timings": {"parse": Time.get_ticks_usec() - started}}
	# JSON.parse supplies floats for numbers. Match the legacy normalized envelope.
	var record := {"schema": float(SCHEMA), "profile_id": _profile_id, "game_id": _game_id,
		"session_id": session_id, "revision": 0.0, "retired": false, "payload": payload.data, "context": context.data}
	var timings := {"parse": Time.get_ticks_usec() - started}
	var phase := Time.get_ticks_usec()
	var maximum_depth := _plain_depth(record)
	timings.validate = Time.get_ticks_usec() - phase
	if maximum_depth < 0:
		return {"error": ERR_INVALID_PARAMETER, "message": "Recovery contains unsupported values; 64-bit state must use decimal strings.", "timings": timings}
	return {"error": OK, "record": record, "maximum_depth": maximum_depth, "timings": timings}

func retire(session_id: String, expected_revision: int = -1) -> Dictionary:
	return _commit(session_id, {}, {}, expected_revision, true, false)

func _timed(result: Dictionary, timings: Dictionary, started: int, diagnostic_receipt: bool = false) -> Dictionary:
	timings["total"] = Time.get_ticks_usec() - started
	last_timings_us = timings.duplicate()
	if diagnostic_receipt: result["_timing_us"] = timings
	return result

func _complete(value: Dictionary, receipt: bool, timings: Dictionary, started: int) -> Dictionary:
	var before := Time.get_ticks_usec()
	var result := _export_result(value, receipt)
	timings["result_copy"] = Time.get_ticks_usec() - before
	return _timed(result, timings, started, receipt)

func _commit(session_id: String, payload: Dictionary, context: Dictionary, expected_revision: int, retired: bool, receipt: bool) -> Dictionary:
	if not _begin_operation(): return _result(ERR_BUSY, "Recovery store has a pending operation.")
	var result := _commit_fresh(session_id, payload, context, expected_revision, retired, receipt)
	_end_operation()
	return result

func _commit_fresh(session_id: String, payload: Dictionary, context: Dictionary, expected_revision: int, retired: bool, receipt: bool) -> Dictionary:
	var started := Time.get_ticks_usec()
	var timings: Dictionary = {}
	# Full candidate shape is validated once before normalization or copying. Revision
	# is replaced below only with a validated bounded integer; depth cannot increase.
	var record := {"schema": SCHEMA, "profile_id": _profile_id, "game_id": _game_id,
		"session_id": session_id, "revision": 0, "retired": retired, "payload": payload, "context": context}
	var maximum_depth := _plain_depth(record)
	timings["validate"] = Time.get_ticks_usec() - started
	if not _valid_identity(session_id) or maximum_depth < 0:
		return _complete(_private_result(ERR_INVALID_PARAMETER, "Recovery contains unsupported values; 64-bit state must use decimal strings."), receipt, timings, started)
	return _commit_validated(record, maximum_depth, expected_revision, receipt, timings, started)

## Only fresh validated input or the store's private prepared job reaches this body.
## Public callers cannot submit a borrowed "validated" token or record reference.
func _commit_validated(record: Dictionary, maximum_depth: int, expected_revision: int, receipt: bool, timings: Dictionary, started: int) -> Dictionary:
	return _commit_record(record, maximum_depth, expected_revision, receipt, timings, started, false)

func _commit_parsed(record: Dictionary, maximum_depth: int, expected_revision: int, receipt: bool, timings: Dictionary, started: int) -> Dictionary:
	return _commit_record(record, maximum_depth, expected_revision, receipt, timings, started, true)

# Called only after the ordinary full admission and durable disk checks. Text is
# immutable and private, and equality is exact rather than a traversal/hash guess.
func _remember_graph_input(input_json: String, checksum: String, revision: int) -> void:
	_last_graph_input = {}
	if _cache_graph_input and not input_json.is_empty() and input_json.length() <= MAX_BYTES / 4:
		_last_graph_input = {"json": input_json, "checksum": checksum, "revision": revision}

func _commit_record(record: Dictionary, maximum_depth: int, expected_revision: int, receipt: bool, timings: Dictionary, started: int, normalized: bool) -> Dictionary:
	var session_id: String = str(record.session_id)
	var retired: bool = bool(record.retired)
	var phase := Time.get_ticks_usec()
	var records := _read_generations_private()
	timings["read_validate"] = Time.get_ticks_usec() - phase
	if records.error != OK: return _complete(_private_result(int(records.error), str(records.message)), receipt, timings, started)
	var previous: Dictionary = records.latest
	if retired and not previous.session.is_empty() and previous.session.session_id == session_id and previous.session.retired:
		return _complete(previous, receipt, timings, started)
	if expected_revision >= 0 and expected_revision != previous.revision:
		return _complete(_private_result(ERR_BUSY, "Recovery changed since it was read."), receipt, timings, started)
	if previous.found and previous.session.session_id != session_id:
		return _complete(_private_result(ERR_ALREADY_IN_USE, "Another unfinished match must be resumed or explicitly discarded first."), receipt, timings, started)
	if retired and (previous.session.is_empty() or previous.session.session_id != session_id):
		return _complete(_private_result(ERR_DOES_NOT_EXIST, "Cannot retire a different or missing match."), receipt, timings, started)
	var input_json := ""
	if _cache_graph_input and not normalized and not retired:
		phase = Time.get_ticks_usec()
		input_json = JSON.stringify(record, "", true, true)
		timings["input_encode"] = Time.get_ticks_usec() - phase
		phase = Time.get_ticks_usec()
		if previous.found and not _last_graph_input.is_empty() and _last_graph_input.revision == previous.revision and _last_graph_input.checksum == previous.record_checksum and _last_graph_input.json == input_json:
			timings["normalize"] = 0
			timings["noop_compare"] = Time.get_ticks_usec() - phase
			timings["exact_input_noop"] = true
			return _complete(previous, receipt, timings, started)
	if normalized: record.revision = float(previous.revision + 1)
	elif input_json.is_empty(): record.revision = previous.revision + 1
	phase = Time.get_ticks_usec()
	# Opt-in graph inputs already paid for the same sorted/full-precision encoding.
	# Parse that text once and replace only the validated bounded revision leaf.
	if not normalized:
		record = JSON.parse_string(input_json if not input_json.is_empty() else JSON.stringify(record, "", true, true))
		if not input_json.is_empty():
			record.revision = float(previous.revision + 1)
			if input_json.length() > MAX_BYTES / 4: input_json = ""
	timings["normalize"] = 0 if normalized else Time.get_ticks_usec() - phase
	phase = Time.get_ticks_usec()
	var unchanged := false
	if previous.found and not retired:
		unchanged = (previous.session.payload == record.payload and previous.session.context == record.context) if maximum_depth <= NATIVE_COPY_DEPTH else (plain_equal(previous.session.payload, record.payload) and plain_equal(previous.session.context, record.context))
	timings["noop_compare"] = Time.get_ticks_usec() - phase
	if unchanged:
		_remember_graph_input(input_json, previous.record_checksum, int(previous.revision))
		return _complete(previous, receipt, timings, started)
	if previous.revision >= MAX_REVISION: return _complete(_private_result(ERR_OUT_OF_MEMORY, "Recovery revision limit reached."), receipt, timings, started)
	phase = Time.get_ticks_usec()
	var canonical := JSON.stringify(record, "", true, true)
	var checksum := canonical.sha256_text()
	# Preserve sorted envelope keys and full precision without encoding the record twice.
	var encoded := "{\"checksum\":\"" + checksum + "\",\"record\":" + canonical + "}"
	timings["encode"] = Time.get_ticks_usec() - phase
	if encoded.to_utf8_buffer().size() > MAX_BYTES: return _complete(_private_result(ERR_OUT_OF_MEMORY, "Recovery record exceeds 8 MiB; previous checkpoint retained."), receipt, timings, started)
	phase = Time.get_ticks_usec()
	var path := _path(int(record.revision) % 2)
	var result := DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	if result != OK: return _complete(_private_result(result, "Unable to create recovery directory."), receipt, timings, started)
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null: return _complete(_private_result(FileAccess.get_open_error(), "Unable to write recovery checkpoint; previous checkpoint retained."), receipt, timings, started)
	file.store_string(encoded)
	file.flush()
	result = file.get_error()
	file.close()
	if result != OK: return _complete(_private_result(result, "Recovery write failed; previous checkpoint retained."), receipt, timings, started)
	var staged := FileAccess.open(temporary, FileAccess.READ)
	if staged == null: return _complete(_private_result(FileAccess.get_open_error(), "Unable to verify recovery checkpoint."), receipt, timings, started)
	if staged.get_as_text() != encoded:
		return _complete(_private_result(ERR_FILE_CORRUPT, "Recovery write verification failed; previous checkpoint retained."), receipt, timings, started)
	staged.close()
	result = DirAccess.rename_absolute(temporary, path)
	if result != OK: return _complete(_private_result(result, "Recovery replacement failed; previous checkpoint retained."), receipt, timings, started)
	timings["write_verify_replace"] = Time.get_ticks_usec() - phase
	phase = Time.get_ticks_usec()
	_slot_cache[path] = {"digest": encoded.sha256_text(), "record": record, "maximum_depth": maximum_depth, "checksum": checksum}
	_remember_graph_input(input_json, checksum, int(record.revision))
	timings["cache_publish"] = Time.get_ticks_usec() - phase
	return _complete(_private_result(OK, "", record, maximum_depth, checksum), receipt, timings, started)

## Single-owner lifecycle also prevents public reads/commits from racing a prepared worker.
func _begin_operation() -> bool:
	_job_lock.lock()
	if _job_state != JobState.IDLE:
		_job_lock.unlock()
		return false
	_job_state = JobState.RUNNING
	_job_lock.unlock()
	return true

func _end_operation() -> void:
	_job_lock.lock()
	_prepared_job = {}
	_job_state = JobState.IDLE
	_job_lock.unlock()

## Called before Thread.start. Validation and detachment are one main-thread admission:
## caller objects never enter the pending job, and no owned containers are returned.
func prepare_commit(session_id: String, payload: Dictionary, context: Dictionary = {}, expected_revision: int = -1, receipt: bool = false) -> Error:
	var started := Time.get_ticks_usec()
	_job_lock.lock()
	if _job_state != JobState.IDLE:
		_job_lock.unlock()
		return ERR_BUSY
	var candidate := {"schema": SCHEMA, "profile_id": _profile_id, "game_id": _game_id,
		"session_id": session_id, "revision": 0, "retired": false, "payload": payload, "context": context}
	if not _valid_identity(session_id) or not _valid_binding():
		_job_lock.unlock()
		last_prepare_usec = Time.get_ticks_usec() - started
		return ERR_INVALID_PARAMETER
	var detached := copy_plain(candidate)
	if not detached.ok:
		_job_lock.unlock()
		last_prepare_usec = Time.get_ticks_usec() - started
		return ERR_INVALID_PARAMETER
	_prepared_job = {"record": detached.value, "maximum_depth": detached.maximum_depth,
		"expected_revision": expected_revision, "receipt": receipt}
	_job_state = JobState.READY
	_job_lock.unlock()
	last_prepare_usec = Time.get_ticks_usec() - started
	return OK

## Only immutable text and scalar metadata enter this prepared job. Context is validated
## before serialization; the payload's newly parsed graph is validated by its consumer.
func prepare_json_commit(session_id: String, payload_json: String, context: Dictionary = {}, expected_revision: int = -1, receipt: bool = false) -> Error:
	var started := Time.get_ticks_usec()
	_job_lock.lock()
	if _job_state != JobState.IDLE:
		_job_lock.unlock()
		return ERR_BUSY
	var code := _json_admission(session_id, payload_json, context)
	if code != OK:
		_job_lock.unlock()
		last_prepare_usec = Time.get_ticks_usec() - started
		return code
	_prepared_job = {"encoding": "json", "session_id": session_id, "payload_json": payload_json,
		"context_json": JSON.stringify(context, "", true, true), "expected_revision": expected_revision, "receipt": receipt}
	_job_state = JobState.READY
	_job_lock.unlock()
	last_prepare_usec = Time.get_ticks_usec() - started
	return OK

## Cancellation can discard an unstarted job, never interrupt an atomic durable operation.
func cancel_prepared() -> Error:
	_job_lock.lock()
	if _job_state == JobState.RUNNING:
		_job_lock.unlock()
		return ERR_BUSY
	if _job_state != JobState.READY:
		_job_lock.unlock()
		return ERR_DOES_NOT_EXIST
	_prepared_job = {}
	_job_state = JobState.IDLE
	_job_lock.unlock()
	return OK

## No payload arguments cross this handoff. The worker consumes only this store's
## private, previously validated detached graph, exactly once; fallback uses the same path.
func consume_prepared() -> Dictionary:
	var started := Time.get_ticks_usec()
	_job_lock.lock()
	if _job_state != JobState.READY:
		var code := ERR_BUSY if _job_state == JobState.RUNNING else ERR_DOES_NOT_EXIST
		_job_lock.unlock()
		return _result(code, "No ready recovery job is available.")
	var job: Dictionary = _prepared_job
	_prepared_job = {}
	_job_state = JobState.RUNNING
	_job_lock.unlock()
	var result: Dictionary
	if job.get("encoding", "graph") == "json":
		var decoded := _decode_json_candidate(job.session_id, job.payload_json, job.context_json)
		if decoded.error != OK:
			result = _complete(_private_result(decoded.error, decoded.message), bool(job.receipt), decoded.timings, started)
		else:
			result = _commit_parsed(decoded.record, decoded.maximum_depth, int(job.expected_revision), bool(job.receipt), decoded.timings, started)
	else:
		# Graph validation belongs to main-thread preparation; text parsing creates and
		# validates a new graph here. These are different measured admission paths.
		result = _commit_validated(job.record, int(job.maximum_depth), int(job.expected_revision), bool(job.receipt), {"validate": 0}, started)
	_end_operation()
	return result
