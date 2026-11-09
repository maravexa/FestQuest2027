extends RefCounted
## Immutable replay inputs. ActiveSessionStore owns the atomic committed manifest.
## There is no native state checkpoint: restore still validates and replays every command.
const Recovery = preload("res://mods/iconic_elements/scripts/match_recovery.gd")
const FORMAT := "iconic_elements.chunked_recovery"
const VERSION := 1
const CHUNK_SIZE := 32
const MAX_BYTES := Recovery.MAX_BYTES
const MAX_CHUNKS := 625 # Recovery.MAX_COMMANDS / CHUNK_SIZE
var _profile_id: String
var _profile_dir: String
var _session_id: String
var _engine: WeakRef
var _base: Dictionary = {}
var _initial_digest := ""
var last_written_bytes := 0
var last_prepared_commands := 0
var last_read_bytes := 0

func _init(profile_id: String, profile_dir: String, session_id: String) -> void:
	_profile_id = profile_id
	_profile_dir = profile_dir
	_session_id = session_id

static func is_manifest(payload: Dictionary) -> bool:
	return payload.get("format") == FORMAT

func _identifier(value: String) -> bool:
	if value.is_empty() or value.length() > 128: return false
	for ch: String in value:
		if not "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-".contains(ch): return false
	return true

func _binding_valid() -> bool:
	return _identifier(_profile_id) and _identifier(_session_id) and _profile_dir.begins_with("user://") and not ".." in _profile_dir.split("/")

func _directory() -> String:
	return _profile_dir.path_join("active_sessions").path_join("iconic_elements_chunks").path_join(_session_id)

func _hash_valid(value: Variant) -> bool:
	if not value is String or value.length() != 64: return false
	for ch: String in value:
		if not "0123456789abcdef".contains(ch): return false
	return true

func _integer(value: Variant, minimum: int, maximum: int) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == floorf(float(value)) and value >= minimum and value <= maximum

func _reference_valid(value: Variant) -> bool:
	return value is Dictionary and value.size() == 2 and _hash_valid(value.get("hash")) and _integer(value.get("bytes"), 1, MAX_BYTES)

func _commands_valid(commands: Variant, expected: int) -> bool:
	if not commands is Array or commands.size() != expected or not Recovery.bounded(commands): return false
	for entry: Variant in commands:
		if not entry is Dictionary or entry.size() != 2 or not entry.get("command") is Dictionary or not _hash_valid(entry.get("digest")): return false
	return true

func _manifest_valid(value: Dictionary) -> bool:
	if not _binding_valid() or not is_manifest(value) or value.get("version") != VERSION or value.size() != 8: return false
	if not _reference_valid(value.get("base")) or not value.get("chunks") is Array or value.chunks.size() > MAX_CHUNKS: return false
	if not value.get("state") is Dictionary or value.state.size() != 5 or not Recovery.bounded(value.state) or not _hash_valid(value.get("last_digest")): return false
	for key: String in ["level_id", "timer_seconds", "timer_duration", "players", "sandbox_used"]:
		if not value.state.has(key): return false
	if not _integer(value.get("command_count"), 0, Recovery.MAX_COMMANDS): return false
	var total: int = int(value.command_count)
	if value.chunks.size() != total / CHUNK_SIZE or not _commands_valid(value.get("tail"), total % CHUNK_SIZE): return false
	var bytes: int = int(value.base.bytes) + JSON.stringify(value.tail).to_utf8_buffer().size()
	for reference: Variant in value.chunks:
		if not _reference_valid(reference): return false
		bytes += int(reference.bytes)
	return bytes <= MAX_BYTES

func _write_blob(kind: String, data: Variant) -> Dictionary:
	if not _binding_valid() or not Recovery.bounded(data): return Recovery.failure("Invalid recovery chunk binding or values.")
	var document := {"version": VERSION, "profile_id": _profile_id, "game_id": "iconic_elements",
		"session_id": _session_id, "kind": kind, "data": data}
	var encoded := JSON.stringify(document, "", true, true)
	var bytes := encoded.to_utf8_buffer()
	if bytes.size() > MAX_BYTES: return Recovery.failure("Recovery chunk exceeds the supported size.")
	var reference := {"hash": encoded.sha256_text(), "bytes": bytes.size()}
	var path := _directory().path_join(str(reference.hash) + ".json")
	if FileAccess.file_exists(path):
		var existing := FileAccess.open(path, FileAccess.READ)
		if existing == null or existing.get_length() != bytes.size() or existing.get_buffer(bytes.size()) != bytes:
			return Recovery.failure("Existing recovery chunk differs; saved files were preserved.")
		last_read_bytes += bytes.size()
		return {"ok": true, "reference": reference}
	if DirAccess.make_dir_recursive_absolute(_directory()) != OK: return Recovery.failure("Unable to create recovery chunk directory.")
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null: return Recovery.failure("Unable to stage recovery chunk; previous save retained.")
	file.store_buffer(bytes)
	file.flush()
	var result := file.get_error()
	file.close()
	if result != OK: return Recovery.failure("Recovery chunk write failed; previous save retained.")
	var staged := FileAccess.open(temporary, FileAccess.READ)
	if staged == null or staged.get_length() != bytes.size() or staged.get_buffer(bytes.size()) != bytes:
		return Recovery.failure("Recovery chunk verification failed; previous save retained.")
	staged.close()
	if DirAccess.rename_absolute(temporary, path) != OK: return Recovery.failure("Recovery chunk publication failed; previous save retained.")
	last_written_bytes += bytes.size()
	return {"ok": true, "reference": reference}

func _read_blob(reference: Dictionary, kind: String) -> Dictionary:
	if not _binding_valid() or not _reference_valid(reference): return Recovery.failure("Invalid recovery chunk reference.")
	var file := FileAccess.open(_directory().path_join(str(reference.hash) + ".json"), FileAccess.READ)
	if file == null or file.get_length() != int(reference.bytes): return Recovery.failure("Recovery chunk is missing or has changed; saved files were preserved.")
	var encoded := file.get_as_text()
	last_read_bytes += int(reference.bytes)
	if encoded.sha256_text() != reference.hash: return Recovery.failure("Recovery chunk checksum mismatch; saved files were preserved.")
	var raw: Variant = JSON.parse_string(encoded)
	if not raw is Dictionary or raw.size() != 6 or raw.get("version") != VERSION or raw.get("profile_id") != _profile_id or raw.get("game_id") != "iconic_elements" or raw.get("session_id") != _session_id or raw.get("kind") != kind or not Recovery.bounded(raw.get("data")):
		return Recovery.failure("Recovery chunk identity or format is invalid; saved files were preserved.")
	return {"ok": true, "data": raw.data}

## Only newly sealed chunks are written. Already committed chunks are immutable and
## were verified before their first manifest publication; every restore revalidates them.
func prepare(engine: RefCounted, previous: Dictionary = {}) -> Dictionary:
	last_written_bytes = 0
	last_prepared_commands = 0
	last_read_bytes = 0
	if not _binding_valid() or str(engine.match_id) != _session_id: return Recovery.failure("Recovery chunk belongs to a different session.")
	if not previous.is_empty() and not _manifest_valid(previous): return Recovery.failure("Unsupported recovery manifest; previous save retained.")
	var needs_base: bool = _engine == null or _engine.get_ref() != engine or _base.is_empty()
	var header: Dictionary = engine.export_recovery_header(needs_base)
	if not bool(header.get("ok", false)): return header
	var total: int = int(header.command_count)
	if needs_base:
		var written := _write_blob("base", header.base)
		if not bool(written.get("ok", false)): return written
		_base = written.reference
		_initial_digest = str(header.base.initial_digest)
		_engine = weakref(engine)
	if not previous.is_empty():
		if previous.base.hash != _base.hash or int(previous.base.bytes) != int(_base.bytes) or int(previous.command_count) > total: return Recovery.failure("Recovery history changed; previous save retained.")
		if int(previous.command_count) > 0:
			var last: Dictionary = engine.export_recovery_commands(int(previous.command_count) - 1, 1)
			if not bool(last.get("ok", false)) or last.commands[0].digest != previous.last_digest: return Recovery.failure("Recovery history diverged; previous save retained.")
	var references: Array = previous.get("chunks", []).duplicate(true)
	var first := references.size() * CHUNK_SIZE
	while total - first >= CHUNK_SIZE:
		var exported: Dictionary = engine.export_recovery_commands(first, CHUNK_SIZE)
		if not bool(exported.get("ok", false)): return exported
		if not _commands_valid(exported.commands, CHUNK_SIZE): return Recovery.failure("Invalid recovery command chunk.")
		var written := _write_blob("commands", exported.commands)
		if not bool(written.get("ok", false)): return written
		references.append(written.reference)
		last_prepared_commands += CHUNK_SIZE
		first += CHUNK_SIZE
	var tail: Dictionary = engine.export_recovery_commands(first, total - first)
	if not bool(tail.get("ok", false)): return tail
	last_prepared_commands += tail.commands.size()
	var last_digest: String
	if total > 0:
		last_digest = str(engine.export_recovery_commands(total - 1, 1).commands[0].digest)
	else:
		last_digest = _initial_digest
	var manifest := {"format": FORMAT, "version": VERSION, "base": _base.duplicate(),
		"chunks": references, "tail": tail.commands, "command_count": total,
		"state": header.state, "last_digest": last_digest}
	if not _manifest_valid(manifest): return Recovery.failure("Recovery manifest exceeds its supported limits.")
	return {"ok": true, "payload": manifest}

func _base_valid(data: Variant) -> bool:
	return data is Dictionary and data.size() == 5 and data.get("version") == Recovery.VERSION and data.get("match_id") == _session_id and data.get("identity") is Dictionary and data.get("setup") is Dictionary and _hash_valid(data.get("initial_digest"))

func materialize(manifest: Dictionary) -> Dictionary:
	last_read_bytes = 0
	if not _manifest_valid(manifest): return Recovery.failure("Malformed or unsupported recovery manifest; files preserved.")
	var loaded := _read_blob(manifest.base, "base")
	if not bool(loaded.get("ok", false)): return loaded
	if not _base_valid(loaded.data): return Recovery.failure("Recovery base belongs to a different match.")
	var payload: Dictionary = loaded.data
	var journal: Array = []
	for reference: Dictionary in manifest.chunks:
		var chunk := _read_blob(reference, "commands")
		if not bool(chunk.get("ok", false)): return chunk
		if not _commands_valid(chunk.data, CHUNK_SIZE): return Recovery.failure("Malformed recovery command chunk.")
		journal.append_array(chunk.data)
	return _materialize_finish(payload, journal, manifest)

func _materialize_finish(payload: Dictionary, journal: Array, manifest: Dictionary) -> Dictionary:
	journal.append_array(manifest.tail.duplicate(true))
	var last: String = str(journal[-1].digest) if not journal.is_empty() else str(payload.get("initial_digest", ""))
	if last != manifest.last_digest: return Recovery.failure("Recovery manifest has a mismatched command boundary.")
	payload.merge(manifest.state, true)
	payload["journal"] = journal
	if not Recovery.bounded(payload) or JSON.stringify(payload).to_utf8_buffer().size() > MAX_BYTES: return Recovery.failure("Materialized recovery exceeds the supported limit.")
	payload["checksum"] = Recovery.digest(payload)
	return {"ok": true, "payload": payload}

## Chunk reads/validation yield individually before the existing detached native replay.
## Final portable checksum and native initialization remain bounded synchronous work.
func materialize_async(manifest: Dictionary, guard: Callable = Callable()) -> Dictionary:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null: return Recovery.failure("Recovery requires an active scene tree.")
	last_read_bytes = 0
	if not _manifest_valid(manifest): return Recovery.failure("Malformed or unsupported recovery manifest; files preserved.")
	if guard.is_valid() and not guard.call(): return Recovery.failure("Recovery was canceled; saved match preserved.")
	await tree.process_frame
	if guard.is_valid() and not guard.call(): return Recovery.failure("Recovery was canceled; saved match preserved.")
	var loaded := _read_blob(manifest.base, "base")
	if not bool(loaded.get("ok", false)): return loaded
	if not _base_valid(loaded.data): return Recovery.failure("Recovery base belongs to a different match or format.")
	var payload: Dictionary = loaded.data
	var journal: Array = []
	for reference: Dictionary in manifest.chunks:
		await tree.process_frame
		if guard.is_valid() and not guard.call(): return Recovery.failure("Recovery was canceled; saved match preserved.")
		var chunk := _read_blob(reference, "commands")
		if not bool(chunk.get("ok", false)): return chunk
		if not _commands_valid(chunk.data, CHUNK_SIZE): return Recovery.failure("Malformed recovery command chunk.")
		journal.append_array(chunk.data)
	await tree.process_frame
	if guard.is_valid() and not guard.call(): return Recovery.failure("Recovery was canceled; saved match preserved.")
	return _materialize_finish(payload, journal, manifest)
