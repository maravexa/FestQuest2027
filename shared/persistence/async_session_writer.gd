extends RefCounted
## One detached storage job. Only the main thread may call this adapter.
## Explicit save, settlement, retirement and teardown must drain it first.
const Store = preload("res://shared/persistence/active_session_store.gd")
static var _writers: Array[WeakRef] = []
var _profile_id: String
var _profile_dir: String
var _game_id: String
var _use_threads: bool
var _thread: Thread
var _worker_store: RefCounted
var _busy := false
var _fallback: Dictionary = {}
var last_submit_usec := 0

func _init(profile_id: String, profile_dir: String, game_id: String, use_threads: bool = true) -> void:
	_profile_id = profile_id
	_profile_dir = profile_dir
	_game_id = game_id
	_use_threads = use_threads
	var live: Array[WeakRef] = []
	for reference: WeakRef in _writers:
		if reference.get_ref() != null: live.append(reference)
	live.append(weakref(self))
	_writers = live

## Directory deletion is a stronger barrier than profile switching: no pending
## worker may recreate files after deletion. Keep the result for its normal owner.
static func drain_profile(profile_id: String, profile_dir: String) -> void:
	for reference: WeakRef in _writers:
		var writer: RefCounted = reference.get_ref()
		if writer != null and writer._profile_id == profile_id and writer._profile_dir == profile_dir:
			writer._complete_thread()

func _complete_thread() -> void:
	if _thread != null:
		_fallback = _thread.wait_to_finish()
		_thread = null

## Containers are copied before handing ownership to the worker. No game objects,
## scene nodes, autoloads, or cached main-thread store are used by the storage job.
func submit(session_id: String, payload: Dictionary, context: Dictionary, expected_revision: int) -> Error:
	return _submit(session_id, payload, context, expected_revision, false)

func submit_receipt(session_id: String, payload: Dictionary, context: Dictionary, expected_revision: int) -> Error:
	return _submit(session_id, payload, context, expected_revision, true)

func submit_json(session_id: String, payload_json: String, context: Dictionary, expected_revision: int) -> Error:
	return _submit_json(session_id, payload_json, context, expected_revision, false)

func submit_json_receipt(session_id: String, payload_json: String, context: Dictionary, expected_revision: int) -> Error:
	return _submit_json(session_id, payload_json, context, expected_revision, true)

func _submit_json(session_id: String, payload_json: String, context: Dictionary, expected_revision: int, receipt: bool) -> Error:
	var started_usec := Time.get_ticks_usec()
	if _busy: return ERR_BUSY
	if _worker_store == null:
		_worker_store = Store.new(_profile_id, _profile_dir, _game_id)
	var prepared: Error = _worker_store.prepare_json_commit(session_id, payload_json, context, expected_revision, receipt)
	if prepared != OK:
		last_submit_usec = Time.get_ticks_usec() - started_usec
		return prepared
	return _start_prepared(started_usec)

func _submit(session_id: String, payload: Dictionary, context: Dictionary, expected_revision: int, receipt: bool) -> Error:
	var started_usec := Time.get_ticks_usec()
	if _busy: return ERR_BUSY
	if _worker_store == null:
		_worker_store = Store.new(_profile_id, _profile_dir, _game_id)
	var prepared: Error = _worker_store.prepare_commit(session_id, payload, context, expected_revision, receipt)
	if prepared != OK:
		last_submit_usec = Time.get_ticks_usec() - started_usec
		return prepared
	return _start_prepared(started_usec)

func _start_prepared(started_usec: int) -> Error:
	_busy = true
	var operation: Callable = _worker_store.consume_prepared
	if _use_threads:
		_thread = Thread.new()
		var started := _thread.start(operation)
		if started == OK:
			last_submit_usec = Time.get_ticks_usec() - started_usec
			return OK
		_thread = null
	# Builds without worker support retain the exact durable synchronous contract.
	_fallback = operation.call()
	last_submit_usec = Time.get_ticks_usec() - started_usec
	return OK

func has_work() -> bool:
	return _busy

func is_ready() -> bool:
	return _busy and (_thread == null or not _thread.is_alive())

## Returns the committed result, never an acknowledgement of merely queued work.
## Calling while work is running is an intentional synchronous durability barrier.
func finish() -> Dictionary:
	if not _busy: return {}
	_complete_thread()
	var result: Dictionary = _fallback
	_fallback = {}
	_busy = false
	return result

func close() -> void:
	finish()

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		# Script methods cannot be dispatched after RefCounted enters deletion.
		if _thread != null and _thread.is_started():
			_thread.wait_to_finish()
