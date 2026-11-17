extends "res://shared/persistence/async_session_writer.gd"
## Internal EI capture handoff. Native object-disabled bytes detach the captured
## graph before threading; no caller container, Node or Resource enters the job.
## Generic inherited submit/submit_receipt keep their existing copy contract.
## This changes only the in-memory handoff: ordinary Store.commit_receipt still
## validates and writes exactly the existing JSON envelope and payload format.

const ContentPacket = preload("res://empire_icon/scripts/persistence/ei_content_packet.gd")
const CapturePacket = preload("res://empire_icon/scripts/persistence/ei_capture_packet.gd")

var _encoded_job: RefCounted

class EncodedCommit extends RefCounted:
	var store: RefCounted
	var session_id: String
	var payload_bytes: PackedByteArray
	var context: Dictionary
	var expected_revision: int
	func consume() -> Dictionary:
		# Godot 4 separates safe bytes_to_var from bytes_to_var_with_objects.
		# Encoded object IDs remain inert EncodedObjectAsID values, which the
		# Store's full plain-data admission rejects before any disk write.
		var payload: Variant = bytes_to_var(payload_bytes)
		payload_bytes = PackedByteArray()
		if not payload is Dictionary:
			return store._result(ERR_INVALID_PARAMETER, "Captured state must decode to a dictionary.")
		return store.commit_receipt(session_id, payload, context, expected_revision)

class PacketCommit extends RefCounted:
	var store: RefCounted
	var session_id: String
	var payload_bytes: PackedByteArray
	var content_bytes: PackedByteArray
	var context: Dictionary
	var expected_revision: int
	func consume() -> Dictionary:
		var content: Dictionary = ContentPacket.resolve(content_bytes)
		content_bytes = PackedByteArray()
		if not bool(content.get("ok", false)):
			return store._result(ERR_INVALID_DATA, str(content.get("error", "Invalid captured content packet.")))
		if content.get("signature") != context.get("content"):
			return store._result(ERR_INVALID_DATA, "Empire content changed before this checkpoint; previous recovery is preserved.")
		var captured: Dictionary = CapturePacket.resolve(payload_bytes)
		payload_bytes = PackedByteArray()
		if not bool(captured.get("ok", false)):
			return store._result(ERR_INVALID_DATA, str(captured.get("error", "Invalid captured world packet.")))
		var payload: Dictionary = captured.payload
		if payload.get("content") != context.get("content"):
			return store._result(ERR_INVALID_DATA, "Empire world and captured content disagree; previous recovery is preserved.")
		return store.commit_receipt(session_id, payload, context, expected_revision)

## Main-thread explicit barrier after finish() has joined and consumed any worker.
## Reuse this owner's validated cache, but Store still reads/hashes both disk slots
## before every commit. Never expose cached graphs or permit concurrent ownership.
func commit_captured_receipt(session_id: String, payload: Dictionary, context: Dictionary, expected_revision: int) -> Dictionary:
	if _busy: return {"error": ERR_BUSY, "message": "Finish the pending Empire checkpoint before an explicit save."}
	if _worker_store == null:
		_worker_store = Store.new(_profile_id, _profile_dir, _game_id, true)
	return _worker_store.commit_receipt(session_id, payload, context, expected_revision)

func submit_captured_receipt(session_id: String, payload: Dictionary, context: Dictionary, expected_revision: int) -> Error:
	var started_usec := Time.get_ticks_usec()
	if _busy:
		last_submit_usec = Time.get_ticks_usec() - started_usec
		return ERR_BUSY
	if _worker_store == null:
		_worker_store = Store.new(_profile_id, _profile_dir, _game_id, true)
	if not _worker_store._valid_identity(session_id) or not _worker_store._valid_binding():
		last_submit_usec = Time.get_ticks_usec() - started_usec
		return ERR_INVALID_PARAMETER
	# Context sits one level below the record root, exactly as in Store admission.
	var detached_context: Dictionary = Store.copy_plain(context, 1)
	if not detached_context.ok:
		last_submit_usec = Time.get_ticks_usec() - started_usec
		return ERR_INVALID_PARAMETER
	var job := EncodedCommit.new()
	job.store = _worker_store
	job.session_id = session_id
	job.payload_bytes = var_to_bytes(payload)
	job.context = detached_context.value
	job.expected_revision = expected_revision
	return _start_encoded_job(job, started_usec)

## The coordinator checks the small payload header against its launch on main.
## Both packets are detached again here; worker content admission precedes world
## reconstruction and every Store operation. The on-disk record remains unchanged.
func submit_checkpoint_packet(session_id: String, payload_bytes: PackedByteArray, content_bytes: PackedByteArray, context: Dictionary, expected_revision: int) -> Error:
	var started_usec := Time.get_ticks_usec()
	if _busy:
		last_submit_usec = Time.get_ticks_usec() - started_usec
		return ERR_BUSY
	if _worker_store == null:
		_worker_store = Store.new(_profile_id, _profile_dir, _game_id, true)
	if not _worker_store._valid_identity(session_id) or not _worker_store._valid_binding():
		last_submit_usec = Time.get_ticks_usec() - started_usec
		return ERR_INVALID_PARAMETER
	var detached_context: Dictionary = Store.copy_plain(context, 1)
	if not detached_context.ok:
		last_submit_usec = Time.get_ticks_usec() - started_usec
		return ERR_INVALID_PARAMETER
	var job := PacketCommit.new()
	job.store = _worker_store
	job.session_id = session_id
	job.payload_bytes = payload_bytes.duplicate()
	job.content_bytes = content_bytes.duplicate()
	job.context = detached_context.value
	job.expected_revision = expected_revision
	return _start_encoded_job(job, started_usec)

func _start_encoded_job(job: RefCounted, started_usec: int) -> Error:
	# The job has no back-reference to this writer. Dropping the writer can
	# therefore use the inherited predelete durability barrier safely.
	# Thread Callables do not retain a RefCounted target. Keep the job alive
	# until inherited finish/predelete has joined the registered worker.
	_encoded_job = job
	var operation: Callable = job.consume
	_busy = true
	if _use_threads:
		_thread = Thread.new()
		if _thread.start(operation) == OK:
			last_submit_usec = Time.get_ticks_usec() - started_usec
			return OK
		_thread = null
	# Reuse inherited completion fields and registry. Profile deletion, finish(),
	# close() and predelete all drain this same thread/result, including fallback.
	_fallback = operation.call()
	last_submit_usec = Time.get_ticks_usec() - started_usec
	return OK

func finish() -> Dictionary:
	var completed: Dictionary = super.finish()
	_encoded_job = null
	return completed
