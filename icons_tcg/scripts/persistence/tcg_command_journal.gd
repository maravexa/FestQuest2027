extends RefCounted
## Verified completed-action tape used by local recovery when engine commands replay exactly.
## Unsupported boundaries retain the coordinator's authoritative snapshot fallback.
## Inputs reference an exact zone/slot/card identity. Public engine APIs remain the legality authority.
## Only completed human decisions are recorded; end_turn replays the entire deterministic
## AI response to the next human boundary. No coroutine/presentation continuation is serialized.
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
const VERSION := 2
const MAX_COMMANDS := 4096
const MAX_BYTES := 8 * 1024 * 1024
const ZONES := ["front_row", "back_row", "hand", "deck", "graveyard"]
const COMMAND_KEYS := {
	"paid_draw": ["type"], "spawn": ["type", "card", "slot"],
	"equip": ["type", "card", "target"], "stance": ["type", "actor", "stance"],
	"attack": ["type", "actor", "target", "stance", "direction"],
	"end_turn": ["type"], "concede": ["type"], "timeout": ["type"],
	"direct_volley": ["type", "actors"],
	"special": ["type", "card", "target", "aux"],
	"conjure": ["type", "actor", "stance", "source_side", "chosen"],
	"recycle": ["type", "actor", "stance", "source_side", "chosen"],
	"restless": ["type", "actor"],
	"launch": ["type", "actor", "stance", "sacrifice", "target"],
}
var error := ""
var _base: Dictionary = {}
var _entries: Array[Dictionary] = []
var _verified: TCGMatchManager
# Plain immutable after-image of the last accepted command. Only failure needs reconstruction.
var _verified_state: Dictionary = {}
var _verified_digest := ""
var _canonical_base: Dictionary = {}
var _base_json := ""
var _base_native_copy_safe := false
var last_resume_timings_us: Dictionary = {}
var _encoded_size := 0
# Diagnostic phase timings only; never part of durable state or admission decisions.
var last_prepare_timings_us: Dictionary = {}
var last_capture_timings_us: Dictionary = {}
var last_export_timings_us: Dictionary = {}

func close() -> void:
	_discard_verifier()
	_verified_state = {}
	_verified_digest = ""

func _discard_verifier() -> void:
	if is_instance_valid(_verified): _verified.free()
	_verified = null

func begin(manager: TCGMatchManager) -> Dictionary:
	if manager == null: return _failure("Missing match.")
	var captured: Dictionary = Codec.new().snapshot(manager)
	if not captured.ok: return _failure(str(captured.error))
	return begin_from_state(captured.state)

## Caller supplies the one authoritative snapshot already captured at the admission boundary.
func begin_from_state(state: Dictionary) -> Dictionary:
	var started := Time.get_ticks_usec()
	var phase := started
	last_prepare_timings_us = {}
	error = ""
	var loaded: Dictionary = Codec.new().restore(state)
	last_prepare_timings_us.restore = Time.get_ticks_usec() - phase
	if not loaded.ok: return _failure(str(loaded.error))
	if loaded.terminal or not str(loaded.get("tutorial_id", "")).is_empty():
		loaded.manager.free()
		return _failure("Command journals require an ordinary live starting checkpoint.")
	phase = Time.get_ticks_usec()
	var copied: Variant = _plain_snapshot(state)
	last_prepare_timings_us.canonical_copy = Time.get_ticks_usec() - phase
	if not copied is Dictionary:
		loaded.manager.free()
		return _failure("Checkpoint contains unsupported or cyclic structure.")
	var metadata := _base_metadata(copied)
	last_prepare_timings_us.cache_json = metadata.json_usec
	last_prepare_timings_us.native_depth = metadata.depth_usec
	close()
	_verified = loaded.manager
	_install_base(copied, metadata)
	_verified_state = _base
	# The base was already canonicalized for persistence; do not walk it twice for its digest.
	phase = Time.get_ticks_usec()
	_verified_digest = JSON.stringify(_observational_state(_canonical_base), "", true, true).sha256_text()
	last_prepare_timings_us.hash = Time.get_ticks_usec() - phase
	_entries.clear()
	phase = Time.get_ticks_usec()
	_encoded_size = _payload_size(_base_json, [])
	last_prepare_timings_us.size = Time.get_ticks_usec() - phase
	last_prepare_timings_us.total = Time.get_ticks_usec() - started
	return {"ok": true, "digest": _verified_digest}

## Segment rollover can retain a verifier only after exact continuity proof. A failed proof leaves
## the accepted tape intact; the caller may use begin_from_state for a fully validated new baseline.
func rebase_verified_from_state(state: Dictionary) -> Dictionary:
	var started := Time.get_ticks_usec()
	var phase := started
	last_prepare_timings_us = {}
	error = ""
	if not is_instance_valid(_verified) or _verified.match_state != TCGMatchManager.MatchState.IN_PROGRESS or not matches_state(state):
		return _failure("Verified segment no longer matches the requested baseline.")
	last_prepare_timings_us.compare = Time.get_ticks_usec() - phase
	phase = Time.get_ticks_usec()
	# Continuity proves equality except observational time. Reuse only privately owned
	# canonical after-image data; import the fresh timestamp strings through new row shells.
	var copied := _verified_state.duplicate()
	var rows := []
	for index in state.events.size():
		var row: Array = _verified_state.events[index].duplicate()
		row[Codec.EVENT_TIME_INDEX] = state.events[index][Codec.EVENT_TIME_INDEX]
		rows.append(row)
	copied["events"] = rows
	last_prepare_timings_us.retained_copy = Time.get_ticks_usec() - phase
	var metadata := _base_metadata(copied)
	last_prepare_timings_us.cache_json = metadata.json_usec
	last_prepare_timings_us.native_depth = metadata.depth_usec
	_install_base(copied, metadata)
	_entries.clear()
	phase = Time.get_ticks_usec()
	_encoded_size = _payload_size(_base_json, [])
	last_prepare_timings_us.size = Time.get_ticks_usec() - phase
	last_prepare_timings_us.total = Time.get_ticks_usec() - started
	return {"ok": true, "digest": _verified_digest, "reused": true}

## Metadata belongs only to an already detached, validated segment baseline. No live snapshot
## or event prefix is cached. All three baseline assignments are published together below.
static func _base_metadata(base: Dictionary) -> Dictionary:
	var started := Time.get_ticks_usec()
	var serialized := JSON.stringify(base, "", true, true)
	var json_usec := Time.get_ticks_usec() - started
	started = Time.get_ticks_usec()
	var native_safe := _native_snapshot_depth_safe(base)
	return {"json": serialized, "native_safe": native_safe, "json_usec": json_usec, "depth_usec": Time.get_ticks_usec() - started}

func _install_base(base: Dictionary, metadata: Dictionary) -> void:
	_base = base
	_canonical_base = base
	_base_json = metadata.json
	_base_native_copy_safe = metadata.native_safe

static func _native_container_depth_safe(value: Variant, depth: int = 1) -> bool:
	if not (value is Dictionary or value is Array): return true
	if depth > 16: return false
	if value is Dictionary:
		for key: Variant in value:
			var child: Variant = value[key]
			if (child is Dictionary or child is Array) and not _native_container_depth_safe(child, depth + 1): return false
	else:
		for child: Variant in value:
			if (child is Dictionary or child is Array) and not _native_container_depth_safe(child, depth + 1): return false
	return true

static func _native_snapshot_depth_safe(base: Dictionary) -> bool:
	# _plain_snapshot has already validated every fixed scalar column as a String.
	# Root/events/row are container depths1/2/3; only overflow may contain more containers.
	for key: Variant in base:
		if key == "events":
			for row: Array in base.events:
				if not _native_container_depth_safe(row[Codec.EVENT_DATA_INDEX], 4): return false
		elif not _native_container_depth_safe(base[key], 2): return false
	return true

static func _payload_json(base_json: String, entries: Array) -> String:
	# JSON.stringify(..., sort_keys=true) sorts these three fixed keys in this exact order.
	return '{"base":' + base_json + ',"entries":' + JSON.stringify(entries, "", true, true) + ',"version":' + str(VERSION) + '}'

static func _payload_size(base_json: String, entries: Array) -> int:
	# The comma introducing checksum replaces the closing brace of the one-field object.
	return _payload_json(base_json, entries).to_utf8_buffer().size() + JSON.stringify({"checksum": "0".repeat(64)}, "", true, true).to_utf8_buffer().size() - 1

func capture_completed(command: Dictionary, manager: TCGMatchManager) -> Dictionary:
	var captured := _capture(manager)
	if not captured.ok: return _failure(str(captured.error))
	return capture_completed_state(command, captured.state)

## Incremental detached replay. Accepted tape and live state never change on failure; a damaged
## verifier is discarded and reconstructed lazily from its last accepted after-image on retry.
func capture_completed_state(command: Dictionary, state: Dictionary) -> Dictionary:
	var started := Time.get_ticks_usec()
	var phase := started
	last_capture_timings_us = {}
	error = ""
	if _verified_state.is_empty(): return _failure("Start a journal at a supported checkpoint first.")
	if _entries.size() >= MAX_COMMANDS: return _failure("Command journal limit reached.")
	if not is_instance_valid(_verified):
		var restored: Dictionary = Codec.new().restore(_verified_state)
		if not restored.ok: return _failure(str(restored.error))
		_verified = restored.manager
	last_capture_timings_us.restore = Time.get_ticks_usec() - phase
	if _verified.match_state != TCGMatchManager.MatchState.IN_PROGRESS: return _failure("The journal has already ended.")
	phase = Time.get_ticks_usec()
	if not _dispatch(_verified, command):
		_discard_verifier()
		return {"ok": false, "error": error}
	last_capture_timings_us.dispatch = Time.get_ticks_usec() - phase
	phase = Time.get_ticks_usec()
	var replayed := _capture(_verified)
	last_capture_timings_us.codec_capture = Time.get_ticks_usec() - phase
	if not replayed.ok:
		_discard_verifier()
		return _failure(str(replayed.error))
	phase = Time.get_ticks_usec()
	var unchanged := _exact_snapshot_equal(replayed.state, _verified_state)
	last_capture_timings_us.compare_noop = Time.get_ticks_usec() - phase
	if unchanged:
		_discard_verifier()
		return _failure("The completed action differs from deterministic replay or made no change; the command was not recorded.")
	phase = Time.get_ticks_usec()
	# Compare every field and construct its canonical detached copy in one traversal.
	# Neither the live caller snapshot nor an earlier accepted after-image is mutated.
	var canonical: Variant = _matching_snapshot(replayed.state, state)
	last_capture_timings_us.compare_and_copy = Time.get_ticks_usec() - phase
	if not canonical is Dictionary:
		_discard_verifier()
		return _failure("The completed action differs from deterministic replay or cannot be canonicalized; the command was not recorded.")
	phase = Time.get_ticks_usec()
	var serialized := JSON.stringify(canonical, "", true, true)
	last_capture_timings_us.json = Time.get_ticks_usec() - phase
	phase = Time.get_ticks_usec()
	var digest := serialized.sha256_text()
	last_capture_timings_us.hash = Time.get_ticks_usec() - phase
	phase = Time.get_ticks_usec()
	var entry: Dictionary = _plain({"command": command, "digest": digest})
	var entry_size := JSON.stringify(entry, "", true, true).to_utf8_buffer().size() + (0 if _entries.is_empty() else 1)
	last_capture_timings_us.entry_size = Time.get_ticks_usec() - phase
	if _encoded_size + entry_size > MAX_BYTES:
		_discard_verifier()
		return _failure("Command journal exceeds its supported size.")
	_entries.append(entry)
	_encoded_size += entry_size
	_verified_state = canonical
	_verified_digest = digest
	last_capture_timings_us.total = Time.get_ticks_usec() - started
	return {"ok": true, "sequence": _entries.size(), "digest": digest}

func export_journal() -> Dictionary:
	return _export_journal(false)

## Frozen text describes this export, never subsequent mutations of returned containers.
func export_serialized_journal() -> Dictionary:
	return _export_journal(true)

func _export_journal(include_json: bool) -> Dictionary:
	var started := Time.get_ticks_usec()
	var phase := started
	last_export_timings_us = {}
	if _base.is_empty(): return _failure("No command journal is active.")
	# Base and entries were canonicalized once at acceptance. Returned containers remain detached.
	var base_copy: Variant = _canonical_base.duplicate(true) if _base_native_copy_safe else _plain_snapshot(_canonical_base)
	last_export_timings_us.base_copy = Time.get_ticks_usec() - phase
	if not base_copy is Dictionary: return _failure("Journal baseline cannot be canonicalized.")
	phase = Time.get_ticks_usec()
	var entries_copy := _entries.duplicate(true)
	last_export_timings_us.entry_copy = Time.get_ticks_usec() - phase
	var payload := {"version": VERSION, "base": base_copy, "entries": entries_copy}
	phase = Time.get_ticks_usec()
	var serialized := _payload_json(_base_json, entries_copy)
	last_export_timings_us.json = Time.get_ticks_usec() - phase
	phase = Time.get_ticks_usec()
	payload["checksum"] = serialized.sha256_text()
	last_export_timings_us.hash = Time.get_ticks_usec() - phase
	var result := {"ok": true, "payload": payload}
	if include_json:
		phase = Time.get_ticks_usec()
		# The canonical base is the first field. String indices and length both use
		# codepoints, so Unicode/escapes retain the exact ordinary sorted JSON bytes.
		result["payload_json"] = serialized.insert('{"base":'.length() + _base_json.length(), ',"checksum":"' + str(payload.checksum) + '"')
		last_export_timings_us.json_envelope = Time.get_ticks_usec() - phase
	last_export_timings_us.total = Time.get_ticks_usec() - started
	return result

## All commands and state digests validate on a detached manager. Publication happens only after the
## final entry, and no failed prefix can replace a caller's live game or dispatch progression.
func replay(raw: Dictionary) -> Dictionary:
	return _replay(raw, false)

func _replay(raw: Dictionary, retain_canonical: bool) -> Dictionary:
	error = ""
	if raw.size() != 4 or raw.get("version") != VERSION or not raw.get("base") is Dictionary or not raw.get("entries") is Array or not raw.get("checksum") is String:
		return _failure("Malformed command journal.")
	if raw.entries.size() > MAX_COMMANDS: return _failure("Command journal exceeds its supported size.")
	var payload := raw.duplicate()
	payload.erase("checksum")
	# All command scalars are bool/string/integral bounded numbers; JSON float spelling is normalized.
	var canonical: Variant = _plain(payload)
	if not canonical is Dictionary: return _failure("Unsupported or cyclic command journal structure.")
	payload = canonical
	if JSON.stringify(payload, "", true, true).to_utf8_buffer().size() + JSON.stringify({"checksum": raw.checksum}, "", true, true).to_utf8_buffer().size() - 1 > MAX_BYTES: return _failure("Command journal exceeds its supported size.")
	if JSON.stringify(payload, "", true, true).sha256_text() != raw.checksum: return _failure("Command journal checksum differs.")
	var loaded: Dictionary = Codec.new().restore(payload.base)
	if not loaded.ok: return _failure(str(loaded.error))
	var candidate: TCGMatchManager = loaded.manager
	if loaded.terminal or not str(loaded.get("tutorial_id", "")).is_empty():
		candidate.free()
		return _failure("Command journals require a live starting checkpoint.")
	var canonical_state: Variant = _plain_snapshot(payload.base, true)
	if not canonical_state is Dictionary:
		candidate.free()
		return _failure("Journal baseline cannot be canonicalized.")
	var previous_digest := JSON.stringify(canonical_state, "", true, true).sha256_text()
	var final_state: Dictionary = payload.base
	for entry: Variant in payload.entries:
		if not entry is Dictionary or entry.size() != 2 or not entry.get("command") is Dictionary or not entry.get("digest") is String:
			candidate.free()
			return _failure("Malformed command entry.")
		if not _dispatch(candidate, entry.command):
			candidate.free()
			return {"ok": false, "error": error}
		var captured := _capture(candidate)
		canonical_state = _plain_snapshot(captured.state, true) if captured.ok else null
		var digest := JSON.stringify(canonical_state, "", true, true).sha256_text() if canonical_state is Dictionary else ""
		if not captured.ok or digest == previous_digest or digest != entry.digest:
			candidate.free()
			return _failure("Command replay diverged from the recorded state.")
		previous_digest = digest
		final_state = captured.state
	var result := {"ok": true, "manager": candidate, "commands": payload.entries.size(), "state": final_state, "digest": previous_digest}
	if retain_canonical: result.canonical_state = canonical_state
	return result

## Exact structural equality of trusted codec after-images. Dictionary key order is immaterial;
## array order, types encoded by the codec, close floats, clocks and all RNG state remain compared.
func matches_state(state: Dictionary) -> bool:
	return not _verified_state.is_empty() and _exact_snapshot_equal(_verified_state, state)

## Never invoke native equality on containers: Godot can report equal past its recursion cap.
## Codec depth64 expands through tagged dictionaries/arrays to fewer than256 container levels.
## Scalar int/float equivalence matches _plain, without its allocations or a second durable hash.
static func _exact_state_equal(left: Variant, right: Variant, depth: int = 0) -> bool:
	if depth > 256: return false
	var kind := typeof(left)
	var other := typeof(right)
	if kind != other:
		if kind == TYPE_INT and other == TYPE_FLOAT:
			return is_finite(right) and abs(right) <= 9007199254740991.0 and right == floor(right) and left == int(right)
		if kind == TYPE_FLOAT and other == TYPE_INT:
			return is_finite(left) and abs(left) <= 9007199254740991.0 and left == floor(left) and int(left) == right
		return false
	if kind == TYPE_DICTIONARY:
		if left.size() != right.size(): return false
		for key: Variant in left:
			if not key is String or not right.has(key) or not _exact_state_equal(left[key], right[key], depth + 1): return false
		return true
	if kind == TYPE_ARRAY:
		if left.size() != right.size(): return false
		for index in left.size():
			if not _exact_state_equal(left[index], right[index], depth + 1): return false
		return true
	if kind not in [TYPE_NIL, TYPE_BOOL, TYPE_STRING, TYPE_INT, TYPE_FLOAT]: return false
	return left == right

## Only explicit codec snapshots use the event-row specialization. Arbitrary dictionaries in
## overflow data still follow the unchanged generic traversal, even when named "events".
static func _snapshot_shape(state: Dictionary) -> bool:
	return (state.get("version") is int or state.get("version") is float) and state.version == Codec.VERSION \
		and (state.get("event_schema") is int or state.get("event_schema") is float) and state.event_schema == Codec.EVENT_SCHEMA \
		and state.get("events") is Array

static func _exact_snapshot_equal(left: Dictionary, right: Dictionary) -> bool:
	if not _snapshot_shape(left) or not _snapshot_shape(right) or left.size() != right.size(): return false
	for key: Variant in left:
		if not key is String or not right.has(key): return false
		if key != "events":
			if not _exact_state_equal(left[key], right[key], 1): return false
			continue
		var lhs: Array = left.events
		var rhs: Array = right.events
		if lhs.size() != rhs.size(): return false
		for index in lhs.size():
			var a: Variant = lhs[index]
			var b: Variant = rhs[index]
			if not a is Array or not b is Array or a.size() != Codec.EVENT_FIELDS.size() or b.size() != Codec.EVENT_FIELDS.size(): return false
			for column in Codec.EVENT_DATA_INDEX:
				if not a[column] is String or not b[column] is String: return false
				if column != Codec.EVENT_TIME_INDEX and a[column] != b[column]: return false
			if not _exact_state_equal(a[Codec.EVENT_DATA_INDEX], b[Codec.EVENT_DATA_INDEX], 3): return false
	return true

static func _plain_snapshot(state: Dictionary, normalize_time: bool = false) -> Variant:
	var status := [true, 0]
	return _plain_snapshot_with_status(state, normalize_time, status)

## Shared status is the same [valid, visited_values] contract as _plain_value, including
## the root, events array, each row and all sixteen scalar values. This seam also tests limits.
static func _plain_snapshot_with_status(state: Dictionary, normalize_time: bool, status: Array) -> Variant:
	if not status[0] or not _snapshot_shape(state):
		status[0] = false
		return null
	status[1] += 1 # root at depth zero
	if status[1] > Codec.MAX_VALUES * 8:
		status[0] = false
		return null
	var result := {}
	for key: Variant in state:
		if not (key is String or key is StringName):
			status[0] = false
			return null
		if str(key) != "events":
			result[str(key)] = _plain_value(state[key], 1, status)
			if not status[0]: return null
			continue
		status[1] += 1 # events array at depth one
		if status[1] > Codec.MAX_VALUES * 8:
			status[0] = false
			return null
		var rows := []
		for raw: Variant in state[key]:
			status[1] += 1 # row at depth two
			if status[1] > Codec.MAX_VALUES * 8 or not raw is Array or raw.size() != Codec.EVENT_FIELDS.size():
				status[0] = false
				return null
			# Validate all fixed scalars, then copy them natively at one container level.
			# Near the budget limit retain the generic visit/failure position exactly.
			var remaining: int = Codec.MAX_VALUES * 8 - status[1]
			for column in Codec.EVENT_DATA_INDEX:
				if column >= remaining or not raw[column] is String:
					status[1] += column + 1
					status[0] = false
					return null
			status[1] += Codec.EVENT_DATA_INDEX
			var row: Array = raw.duplicate() # shallow; overflow receives a bounded detached copy
			if normalize_time: row[Codec.EVENT_TIME_INDEX] = "0"
			row[Codec.EVENT_DATA_INDEX] = _plain_value(raw[Codec.EVENT_DATA_INDEX], 3, status)
			if not status[0]: return null
			rows.append(row)
		result["events"] = rows
	return result

## Fused equivalent of exact snapshot comparison followed by normalized bounded copy.
## It accepts only the same exact fields/types as the comparator and returns no borrowed data.
static func _matching_snapshot(left: Dictionary, right: Dictionary) -> Variant:
	var status := [true, 0]
	return _matching_snapshot_with_status(left, right, status)

static func _matching_snapshot_with_status(left: Dictionary, right: Dictionary, status: Array) -> Variant:
	if not status[0] or not _snapshot_shape(left) or not _snapshot_shape(right) or left.size() != right.size():
		status[0] = false
		return null
	status[1] += 1
	if status[1] > Codec.MAX_VALUES * 8:
		status[0] = false
		return null
	var result := {}
	for key: Variant in left:
		if not key is String or not right.has(key):
			status[0] = false
			return null
		if key != "events":
			result[key] = _matching_value(left[key], right[key], 1, status)
			if not status[0]: return null
			continue
		var lhs: Array = left.events
		var rhs: Array = right.events
		status[1] += 1
		if status[1] > Codec.MAX_VALUES * 8 or lhs.size() != rhs.size():
			status[0] = false
			return null
		var rows := []
		for index in lhs.size():
			status[1] += 1
			var a: Variant = lhs[index]
			var b: Variant = rhs[index]
			if status[1] > Codec.MAX_VALUES * 8 or not a is Array or not b is Array or a.size() != Codec.EVENT_FIELDS.size() or b.size() != Codec.EVENT_FIELDS.size():
				status[0] = false
				return null
			var remaining: int = Codec.MAX_VALUES * 8 - status[1]
			for column in Codec.EVENT_DATA_INDEX:
				if column >= remaining or not a[column] is String or not b[column] is String or (column != Codec.EVENT_TIME_INDEX and a[column] != b[column]):
					status[1] += column + 1
					status[0] = false
					return null
			status[1] += Codec.EVENT_DATA_INDEX
			var row: Array = a.duplicate() # shallow shell; nested data is copied below
			row[Codec.EVENT_TIME_INDEX] = "0"
			row[Codec.EVENT_DATA_INDEX] = _matching_value(a[Codec.EVENT_DATA_INDEX], b[Codec.EVENT_DATA_INDEX], 3, status)
			if not status[0]: return null
			rows.append(row)
		result["events"] = rows
	return result

static func _matching_value(left: Variant, right: Variant, depth: int, status: Array) -> Variant:
	status[1] += 1
	if depth > 256 or status[1] > Codec.MAX_VALUES * 8:
		status[0] = false
		return null
	var kind := typeof(left)
	var other := typeof(right)
	if kind != other:
		if kind == TYPE_INT and other == TYPE_FLOAT and is_finite(right) and abs(right) <= 9007199254740991.0 and right == floor(right) and left == int(right): return left
		if kind == TYPE_FLOAT and other == TYPE_INT and is_finite(left) and abs(left) <= 9007199254740991.0 and left == floor(left) and int(left) == right: return int(left)
		status[0] = false
		return null
	if kind == TYPE_DICTIONARY:
		if left.size() != right.size():
			status[0] = false
			return null
		var result := {}
		for key: Variant in left:
			if not key is String or not right.has(key):
				status[0] = false
				return null
			result[key] = _matching_value(left[key], right[key], depth + 1, status)
			if not status[0]: return null
		return result
	if kind == TYPE_ARRAY:
		if left.size() != right.size():
			status[0] = false
			return null
		var result := []
		for index in left.size():
			result.append(_matching_value(left[index], right[index], depth + 1, status))
			if not status[0]: return null
		return result
	if kind not in [TYPE_NIL, TYPE_BOOL, TYPE_STRING, TYPE_INT, TYPE_FLOAT] or left != right or (kind == TYPE_FLOAT and not is_finite(left)):
		status[0] = false
		return null
	if kind == TYPE_FLOAT and left == floor(left) and abs(left) <= 9007199254740991.0: return int(left)
	return left

static func state_digest(state: Dictionary) -> String:
	# Retain the public generic digest helper used for independent precision proofs.
	# Admission and snapshot comparison still require the explicit codec schema.
	if not _snapshot_shape(state):
		var generic := _observational_state(state)
		if generic.is_empty(): return ""
		return JSON.stringify(_plain(generic), "", true, true).sha256_text()
	var stable: Variant = _plain_snapshot(state, true)
	if not stable is Dictionary: return ""
	return JSON.stringify(stable, "", true, true).sha256_text()

static func _observational_state(state: Dictionary) -> Dictionary:
	# Never change caller containers. Only event wall time is observational, never gameplay input.
	var stable := state.duplicate()
	var events: Variant = state.get("events", [])
	if not events is Array: return {}
	var normalized_events := []
	for raw: Variant in events:
		if not raw is Array or raw.size() != Codec.EVENT_FIELDS.size(): return {}
		var event: Array = raw.duplicate()
		event[Codec.EVENT_TIME_INDEX] = "0"
		normalized_events.append(event)
	stable.events = normalized_events
	return stable

static func _plain(value: Variant) -> Variant:
	var status := [true, 0]
	var copied: Variant = _plain_value(value, 0, status)
	return copied if status[0] else null

static func _plain_value(value: Variant, depth: int, status: Array) -> Variant:
	status[1] += 1
	if depth > 256 or status[1] > Codec.MAX_VALUES * 8:
		status[0] = false
		return null
	if value is Dictionary:
		var result := {}
		for key: Variant in value:
			if not (key is String or key is StringName):
				status[0] = false
				return null
			result[str(key)] = _plain_value(value[key], depth + 1, status)
			if not status[0]: return null
		return result
	if value is Array:
		var result := []
		for item: Variant in value:
			result.append(_plain_value(item, depth + 1, status))
			if not status[0]: return null
		return result
	if value is float:
		if not is_finite(value):
			status[0] = false
			return null
		if value == floor(value) and abs(value) <= 9007199254740991.0: return int(value)
	if typeof(value) not in [TYPE_NIL, TYPE_BOOL, TYPE_STRING, TYPE_STRING_NAME, TYPE_INT, TYPE_FLOAT]: status[0] = false
	return value

static func card_reference(manager: TCGMatchManager, card: TCGCardInstance) -> Dictionary:
	if card == null or manager == null or manager.board_state == null: return {}
	for side: bool in [true, false]:
		for zone: String in ZONES:
			var row: Array = manager.board_state.get(("player_" if side else "opponent_") + zone)
			var index := row.find(card)
			if index >= 0: return {"side": side, "zone": zone, "index": index, "definition": str(card.definition.id)}
	return {}

func _resolve(manager: TCGMatchManager, value: Variant) -> TCGCardInstance:
	if not value is Dictionary or value.size() != 4 or not value.get("side") is bool or value.get("zone") not in ZONES or not value.get("definition") is String or not _int(value.get("index"), 0, 8191):
		_failure("Malformed card reference.")
		return null
	var row: Array = manager.board_state.get(("player_" if value.side else "opponent_") + str(value.zone))
	var index := int(value.index)
	if index >= row.size() or row[index] == null or str(row[index].definition.id) != value.definition:
		_failure("Card reference no longer identifies the recorded card.")
		return null
	return row[index]

func _dispatch(manager: TCGMatchManager, command: Dictionary) -> bool:
	if manager.match_state != TCGMatchManager.MatchState.IN_PROGRESS or not manager.is_player_turn or manager.current_phase != Constants.TurnPhase.PLAY:
		_failure("Command requires a human PLAY boundary.")
		return false
	command = command.duplicate()
	var clock_before: Variant = command.get("clock_before")
	var clock_after: Variant = command.get("clock_after")
	command.erase("clock_before")
	command.erase("clock_after")
	if (clock_before == null) != (clock_after == null):
		_failure("Both clock boundaries are required.")
		return false
	if manager.turn_time_limit > 0.0 and clock_before == null:
		_failure("Timed commands require explicit clock boundaries.")
		return false
	if clock_before != null:
		if not _valid_clock(manager, clock_before) or not _valid_clock(manager, clock_after):
			_failure("Invalid command clock boundary.")
			return false
		if float(clock_before.remaining) > manager._turn_time_left:
			_failure("Command clock moved backwards.")
			return false
		if clock_before.active != manager._turn_timing_active and not (command.get("type") == "timeout" and manager._turn_timing_active and clock_before.remaining == 0.0 and not clock_before.active):
			_failure("Command clock activity changed outside a timeout.")
			return false
		manager._turn_time_left = float(clock_before.remaining)
		manager._turn_timing_active = clock_before.active
	var cause := "forfeit"
	if command.get("type") == "concede" and command.has("cause"):
		if not command.cause is String or command.cause not in ["forfeit", "concede"]:
			_failure("Unsupported concession cause.")
			return false
		cause = command.cause
		command.erase("cause")
	var kind: Variant = command.get("type")
	if not kind is String or not COMMAND_KEYS.has(kind) or command.size() != COMMAND_KEYS[kind].size():
		_failure("Unsupported command kind or fields.")
		return false
	for field: String in COMMAND_KEYS[kind]:
		if not command.has(field):
			_failure("Missing command field: " + field)
			return false
	var card: TCGCardInstance
	var actor: TCGCardInstance
	var target: TCGCardInstance
	if command.has("card"):
		card = _resolve(manager, command.card)
		if card == null: return false
		if command.card.side != true or command.card.zone != "hand":
			_failure("Played card must identify the player's current hand.")
			return false
	if command.has("actor"):
		actor = _resolve(manager, command.actor)
		if actor == null: return false
	if command.has("target") and (kind not in ["special", "attack"] or command.target != null):
		target = _resolve(manager, command.target)
		if target == null: return false
	if command.has("stance") and not _int(command.stance, 0, 1):
		_failure("Invalid stance.")
		return false
	if kind == "spawn" and not _int(command.slot, 0, Constants.FRONT_ROW_SIZE - 1):
		_failure("Invalid spawn slot.")
		return false
	if kind == "attack" and (not _int(command.direction, -1, 1) or int(command.direction) == 0):
		_failure("Invalid attack direction.")
		return false
	var volley: Array[TCGCardInstance] = []
	if kind == "direct_volley":
		if not command.actors is Array or command.actors.is_empty() or command.actors.size() > 32:
			_failure("Invalid selected volley.")
			return false
		for reference: Variant in command.actors:
			var creature := _resolve(manager, reference)
			if creature == null: return false
			if volley.has(creature):
				_failure("Duplicate volley attacker.")
				return false
			volley.append(creature)
	if kind == "timeout" and (manager.turn_time_limit <= 0.0 or manager._turn_time_left != 0.0 or manager._turn_timing_active):
		_failure("Timeout requires an expired clock.")
		return false
	var chosen: TCGCardInstance
	var sacrifice: TCGCardInstance
	if kind in ["conjure", "recycle"]:
		if not command.source_side is bool:
			_failure("Invalid graveyard source side.")
			return false
		if command.chosen != null:
			chosen = _resolve(manager, command.chosen)
			if chosen == null: return false
	if kind == "launch":
		sacrifice = _resolve(manager, command.sacrifice)
		if sacrifice == null: return false
	var auxiliary: Variant = null
	if kind == "special" and command.aux != null:
		var decoded := _resolve_auxiliary(manager, command.aux)
		if not decoded.ok: return false
		auxiliary = decoded.value
	var revision := manager._state_revision
	var turn := manager.current_turn
	var accepted := true
	var delay := manager.ai_action_delay
	manager.ai_action_delay = 0.0
	match kind:
		"direct_volley": accepted = manager.request_direct_volley(volley).ok
		"timeout": manager.force_end_turn()
		"conjure": accepted = manager.request_conjure_minion(actor, int(command.stance), command.source_side, chosen)
		"recycle": accepted = manager.request_recycle_gear(actor, int(command.stance), command.source_side, chosen)
		"restless": accepted = manager.request_restless_bones(actor)
		"launch": manager.request_launch_attack(actor, int(command.stance), sacrifice, target)
		"special": accepted = manager.request_play_special(int(command.card.index), target, auxiliary)
		"paid_draw": accepted = manager.request_purchase_draw()
		"spawn": accepted = manager.request_spawn(int(command.card.index), Constants.BoardRow.FRONT, int(command.slot))
		"equip": accepted = manager.request_equip_gear(int(command.card.index), target)
		"stance": accepted = manager.request_stance(true, actor, int(command.stance)).ok
		"attack": manager.request_attack(actor, int(command.stance), target, int(command.direction))
		"end_turn": manager.request_end_play_phase()
		"concede": manager.concede(true, cause)
	manager.ai_action_delay = delay
	if clock_after != null:
		# Presentation may consume remaining time, but cannot grant time in the same turn or
		# invent a pause/unpause. A new turn's reset is performed by the engine itself.
		if clock_after.active != manager._turn_timing_active or float(clock_after.remaining) > manager._turn_time_left:
			_failure("Command clock differs from authoritative turn progression.")
			return false
		if manager.match_state != TCGMatchManager.MatchState.IN_PROGRESS and clock_after.active:
			_failure("Terminal command clock is active.")
			return false
		manager._turn_time_left = float(clock_after.remaining)
		manager._turn_timing_active = clock_after.active
	if not accepted or (kind in ["attack", "end_turn", "launch"] and manager._state_revision == revision and manager.current_turn == turn and manager.match_state == TCGMatchManager.MatchState.IN_PROGRESS):
		_failure("The command was rejected or did not reach a supported boundary.")
		return false
	return true

func _capture(manager: TCGMatchManager) -> Dictionary:
	if manager == null: return {"ok": false, "error": "Missing match."}
	return Codec.new().snapshot_terminal(manager) if manager.match_state in [TCGMatchManager.MatchState.VICTORY, TCGMatchManager.MatchState.DEFEAT] else Codec.new().snapshot(manager)

func _int(value: Variant, minimum: int, maximum: int) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and value == floor(value) and value >= minimum and value <= maximum

func _failure(message: String) -> Dictionary:
	error = message
	return {"ok": false, "error": message}

## Tagged alternatives avoid confusing a card reference with directional geometry metadata.
func _resolve_auxiliary(manager: TCGMatchManager, value: Variant) -> Dictionary:
	if not value is Dictionary or value.size() != 2 or not value.has("kind") or not value.has("value"):
		return _failure("Malformed special choice.")
	match value.kind:
		"card":
			var card := _resolve(manager, value.value)
			if card == null: return {"ok": false}
			return {"ok": true, "value": card}
		"cards":
			if not value.value is Array or value.value.size() > 64: return _failure("Invalid special choice list.")
			var cards: Array[TCGCardInstance] = []
			for item: Variant in value.value:
				var card := _resolve(manager, item)
				if card == null: return {"ok": false}
				if cards.has(card): return _failure("Repeated special choice identity.")
				cards.append(card)
			return {"ok": true, "value": cards}
		"direction":
			if not _int(value.value, -1, 1) or int(value.value) == 0: return _failure("Invalid special direction.")
			return {"ok": true, "value": {"direction": int(value.value)}}
	return _failure("Unsupported special choice kind.")

func _valid_clock(manager: TCGMatchManager, value: Variant) -> bool:
	return value is Dictionary and value.size() == 2 and value.get("active") is bool and (value.get("remaining") is int or value.get("remaining") is float) and is_finite(float(value.remaining)) and value.remaining >= 0.0 and value.remaining <= manager.turn_time_limit and (not value.active or manager.turn_time_limit > 0.0)

## Import only a fully verified tape; a corrupt prefix cannot replace the prior live verifier.
func resume(raw: Dictionary) -> Dictionary:
	var started := Time.get_ticks_usec()
	var phase := started
	last_resume_timings_us = {}
	var loaded := _replay(raw, true)
	last_resume_timings_us.replay = Time.get_ticks_usec() - phase
	if not loaded.ok: return loaded
	phase = Time.get_ticks_usec()
	var copied: Variant = _plain_snapshot(raw.base)
	var entries: Array[Dictionary] = []
	for entry: Dictionary in raw.entries: entries.append(_plain(entry))
	last_resume_timings_us.canonical_copy = Time.get_ticks_usec() - phase
	if not copied is Dictionary:
		loaded.manager.free()
		return _failure("Journal baseline cannot be canonicalized.")
	var metadata := _base_metadata(copied)
	last_resume_timings_us.cache_json = metadata.json_usec
	last_resume_timings_us.native_depth = metadata.depth_usec
	phase = Time.get_ticks_usec()
	var encoded_size := _payload_size(metadata.json, entries)
	last_resume_timings_us.size = Time.get_ticks_usec() - phase
	close()
	_verified = loaded.manager
	_install_base(copied, metadata)
	_entries = entries
	_verified_state = loaded.canonical_state
	_verified_digest = loaded.digest
	_encoded_size = encoded_size
	last_resume_timings_us.total = Time.get_ticks_usec() - started
	return {"ok": true, "digest": _verified_digest}
