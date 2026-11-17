extends Node
const OwnedWriter = preload("res://empire_icon/scripts/persistence/ei_owned_session_writer.gd")
const GenericWriter = preload("res://shared/persistence/async_session_writer.gd")
const Store = preload("res://shared/persistence/active_session_store.gd")
const Codec = preload("res://empire_icon/scripts/persistence/ei_world_codec.gd")
const ContentPacket = preload("res://empire_icon/scripts/persistence/ei_content_packet.gd")
const CapturePacket = preload("res://empire_icon/scripts/persistence/ei_capture_packet.gd")
const STARTER := "res://shared/data/decks/s25_starter_decks/imperial_legion.tres"

class WorldFixture extends "res://tools/verify_empire_recovery.gd":
	func _ready() -> void: pass

class GatedStore extends "res://shared/persistence/active_session_store.gd":
	var entered := Semaphore.new()
	var release := Semaphore.new()
	func _commit_validated(record: Dictionary, depth: int, expected: int, receipt: bool, timings: Dictionary, started: int) -> Dictionary:
		entered.post()
		release.wait()
		return super._commit_validated(record, depth, expected, receipt, timings, started)

class BarrierWriter extends "res://empire_icon/scripts/persistence/ei_owned_session_writer.gd":
	var release_gate: Semaphore
	var barriers := 0
	func _complete_thread() -> void:
		if _thread != null and release_gate != null:
			barriers += 1
			release_gate.post()
		super._complete_thread()

class ProbeResource extends Resource:
	static var constructed := 0
	static var property_reads := 0
	func _init() -> void: constructed += 1
	func _get_property_list() -> Array[Dictionary]:
		property_reads += 1
		return []

class CommitSpyStore extends "res://shared/persistence/active_session_store.gd":
	var calls := 0
	func commit_receipt(id: String, payload: Dictionary, context: Dictionary = {}, revision: int = -1) -> Dictionary:
		calls += 1
		return super.commit_receipt(id, payload, context, revision)

class StartGate extends RefCounted:
	var delegate: RefCounted
	var entered: Semaphore
	var release: Semaphore
	func consume() -> Dictionary:
		entered.post()
		release.wait()
		return delegate.consume()

class PacketStartWriter extends "res://empire_icon/scripts/persistence/ei_owned_session_writer.gd":
	var entered := Semaphore.new()
	var release := Semaphore.new()
	func _start_encoded_job(job: RefCounted, began: int) -> Error:
		var gate := StartGate.new()
		gate.delegate = job
		gate.entered = entered
		gate.release = release
		return super._start_encoded_job(gate, began)

class PauseCheckpoint extends RefCounted:
	var writer: RefCounted
	var completed: Dictionary = {}
	func checkpoint() -> bool:
		completed = writer.finish()
		return int(completed.get("error", FAILED)) == OK
	func close() -> void: writer.close()

var failures := 0
var checks := 0
var deletion_completed := false
var packets_completed := false

func _check(ok: bool, label: String) -> void:
	checks += 1
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	_run.call_deferred()

func _nested(depth: int) -> Dictionary:
	var value: Variant = "leaf"
	for i in depth: value = {"next": value}
	return value

func _bytes(store: RefCounted) -> Array[String]:
	return [FileAccess.get_file_as_string(store._path(0)) if FileAccess.file_exists(store._path(0)) else "", FileAccess.get_file_as_string(store._path(1)) if FileAccess.file_exists(store._path(1)) else ""]

func _run() -> void:
	ModLoader.set_mod_enabled("example_ei", false)
	ModLoader.set_mod_enabled("example_td", false)
	ProfileMgr.create_profile("Empire owned writer A", STARTER)
	var owner := str(ProfileMgr.get_profile_id())
	var directory := str(ProfileMgr.get_profile_dir())
	var fixture := WorldFixture.new()
	add_child(fixture)
	var world: EIWorld = await fixture.fixture()
	var snapshot: Dictionary = world.capture_state()
	_check(Codec.validate(snapshot).ok, "actual small-world capture validates before the ownership test")
	var expected: Dictionary = JSON.parse_string(JSON.stringify(snapshot, "", true, true))
	var caller_alias: Dictionary = snapshot
	var gate := GatedStore.new(owner, directory, "empire_icon_owned")
	var writer := OwnedWriter.new(owner, directory, "empire_icon_owned")
	writer._worker_store = gate
	var context := {"receipt": {"run": "retained", "practice": false}}
	_check(writer.submit_captured_receipt("owned_run", snapshot, context, 0) == OK, "fresh Codec.capture graph transfers into one worker")
	# The native-byte handoff is detached even if a caller retained an alias.
	snapshot = {}
	caller_alias.resources[0].fields.amount = {"float64": "0000000000000000"}
	gate.entered.wait()
	_check(writer.has_work() and not writer.is_ready() and writer._fallback.is_empty() and not FileAccess.file_exists(gate._path(1)), "submission is queued work, never a durable receipt before finish")
	_check(writer.submit_captured_receipt("replacement", {"fresh": true}, {}, 0) == ERR_BUSY, "busy refusal cannot replace the in-flight owned job")
	world._resource_nodes[0].amount -= 7.0
	world._resource_nodes[0]._visual_cfg["owned_writer_probe"] = "changed live metadata"
	world._units[0].carried[1] = 99.0
	world.player_economy()._stock[1] = 25
	context.receipt.practice = true
	gate.release.post()
	var completed: Dictionary = writer.finish()
	var store := Store.new(owner, directory, "empire_icon_owned")
	var loaded: Dictionary = store.load_session()
	_check(completed.error == OK and completed.revision == 1 and completed.session.is_empty() and completed._timing_us.has("validate"), "finish returns only a committed receipt after normal Store validation")
	_check(Store.plain_equal(loaded.session.payload, expected) and not loaded.session.context.receipt.practice, "caller alias, live world/cache and context mutations cannot change the byte-detached snapshot")
	_check(not writer.has_work() and writer.finish().is_empty(), "completion is consumed once through inherited finish")
	writer.close()
	# Later jobs use the ordinary Store rather than the deliberately gated test store.
	writer = OwnedWriter.new(owner, directory, "empire_icon_owned")
	var retained := _bytes(store)
	_check(writer.submit_captured_receipt("owned_run", _nested(64), {}, 1) == OK and writer.finish().error == ERR_INVALID_PARAMETER, "worker rejects full-record overdepth before writing")
	_check(writer.submit_captured_receipt("owned_run", {"invalid": NAN}, {}, 1) == OK and writer.finish().error == ERR_INVALID_PARAMETER, "worker still rejects invalid numeric leaves")
	_check(writer.submit_captured_receipt("owned_run", {"oversized": "x".repeat(Store.MAX_BYTES)}, {}, 1) == OK and writer.finish().error == ERR_OUT_OF_MEMORY, "worker enforces the unchanged eight-MiB envelope limit")
	var node := Node.new()
	var resource := ProbeResource.new()
	var constructions: int = ProbeResource.constructed
	var property_reads: int = ProbeResource.property_reads
	var decoded: Dictionary = bytes_to_var(var_to_bytes({"node": node, "resource": resource}))
	_check(decoded.node != node and decoded.resource != resource and decoded.node.get_class() == "EncodedObjectAsID" and decoded.resource.get_class() == "EncodedObjectAsID", "safe native decode produces inert object-ID wrappers, never live Node or Resource references")
	_check(writer.submit_captured_receipt("owned_run", {"node": node, "resource": resource}, {}, 1) == OK and writer.finish().error == ERR_INVALID_PARAMETER, "ordinary Store admission rejects object-ID wrappers decoded on the worker")
	_check(ProbeResource.constructed == constructions and ProbeResource.property_reads == property_reads, "safe encode/decode neither instantiates resource scripts nor inspects their properties")
	node.free()
	_check(_bytes(store) == retained and store.load_session().revision == 1, "invalid owned payloads preserve both prior generation bytes")
	_check(writer.submit_captured_receipt("owned_run", {"stale": true}, {}, 0) == OK and writer.finish().error == ERR_BUSY and _bytes(store) == retained, "owned path retains stale-CAS rejection and disk bytes")
	_check(writer.submit_captured_receipt("bad/path", {"valid": true}, {}, 1) == ERR_INVALID_PARAMETER and not writer.has_work(), "invalid session identity is rejected before thread start")
	_check(writer.submit_captured_receipt("owned_run", {"valid": true}, {"unsupported": self}, 1) == ERR_INVALID_PARAMETER and not writer.has_work(), "borrowed object context cannot cross the worker boundary")
	_check(writer.submit_captured_receipt("owned_run", {"valid": true}, _nested(64), 1) == ERR_INVALID_PARAMETER and not writer.has_work(), "borrowed context keeps the full-record depth budget at main-thread admission")
	writer.close()
	await _packet_paths(owner, directory, world)
	await _generic_and_fallback(owner, directory)
	_synchronous_barriers(owner, directory)
	failures += preload("res://tools/session_input_cache_cases.gd").new().run()
	await _pause_barrier(owner, directory, world)
	# A new active profile cannot change an already captured job's immutable scope.
	var later := OwnedWriter.new(owner, directory, "empire_icon_owned_later")
	_check(later.submit_captured_receipt("later_run", {"owner": owner}, {}, 0) == OK, "owner-scoped work starts before a profile switch")
	ProfileMgr.create_profile("Empire owned writer B", STARTER)
	var other := str(ProfileMgr.get_profile_id())
	_check(later.finish().error == OK and not Store.new(other, ProfileMgr.get_profile_dir(), "empire_icon_owned_later").load_session().found, "later profile receives no old-owner checkpoint")
	_check(Store.new(owner, directory, "empire_icon_owned_later").load_session().found, "queued work finishes only in its original profile directory")
	later.close()
	await _deletion_barrier()
	ProfileMgr.switch_profile(owner)
	if "--ei-owned-writer-benchmark" in OS.get_cmdline_user_args(): await _benchmark(owner, directory)
	fixture.queue_free()
	await get_tree().process_frame
	for template in UnitModelFactory._cache.values():
		if is_instance_valid(template): template.free()
	UnitModelFactory._cache.clear()
	_check(deletion_completed and packets_completed and checks >= 53, "owned-writer fixture reaches its complete lifecycle path")
	print("EMPIRE OWNED WRITER: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func _packet_paths(owner: String, directory: String, world: EIWorld) -> void:
	var expected: Dictionary = world.capture_state()
	var capture := CapturePacket.new()
	_check(capture.prime(world, expected), "exact admitted world primes the resource packet cache")
	var packet: Dictionary = capture.capture(world)
	var content: Dictionary = ContentPacket.capture()
	_check(bool(packet.get("supported", false)) and bool(content.get("supported", false)), "actual admitted source content and world produce checkpoint packets")
	if not bool(packet.get("supported", false)) or not bool(content.get("supported", false)): return
	var signature: String = world._content_signature
	var resolved: Dictionary = ContentPacket.resolve(content.bytes)
	_check(resolved.get("ok", false) and resolved.signature == signature, "actual captured content resolves to the existing persisted identity")
	var writer := PacketStartWriter.new(owner, directory, "empire_icon_packet")
	var spy := CommitSpyStore.new(owner, directory, "empire_icon_packet")
	writer._worker_store = spy
	var caller_payload: PackedByteArray = packet.bytes.duplicate()
	var caller_content: PackedByteArray = content.bytes.duplicate()
	var context := {"content": signature, "note": {"before": true}}
	_check(writer.submit_checkpoint_packet("packet_run", caller_payload, caller_content, context, 0) == OK, "packet path starts a registered byte-only checkpoint job")
	writer.entered.wait()
	_check(writer.has_work() and not writer.is_ready() and spy.calls == 0, "packet queue acknowledgement precedes content resolution and every Store operation")
	_check(writer.submit_checkpoint_packet("replacement", packet.bytes, content.bytes, context, 0) == ERR_BUSY, "packet busy refusal preserves the original detached job")
	caller_payload.fill(0)
	caller_content.fill(0)
	context.content = "changed caller context"
	context.note.before = false
	writer.release.post()
	var completed: Dictionary = writer.finish()
	var store := Store.new(owner, directory, "empire_icon_packet")
	var loaded: Dictionary = store.load_session()
	_check(completed.error == OK and completed.revision == 1 and spy.calls == 1 and Store.plain_equal(loaded.session.payload, expected) and loaded.session.context.note.before, "packet worker verifies copied content then publishes the exact original snapshot despite caller mutations")
	writer.close()
	var ordinary := OwnedWriter.new(owner, directory, "empire_icon_packet")
	spy = CommitSpyStore.new(owner, directory, "empire_icon_packet")
	ordinary._worker_store = spy
	var retained := _bytes(store)
	var bad_packet := var_to_bytes({"schema": 1, "core": var_to_bytes({"resources": []}), "resources": [["bad tuple"]]})
	_check(ordinary.submit_checkpoint_packet("packet_run", bad_packet, content.bytes, {"content": "0".repeat(64)}, 1) == OK and ordinary.finish().error == ERR_INVALID_DATA and spy.calls == 0, "content mismatch rejects before malformed world resolution or any Store call")
	_check(ordinary.submit_checkpoint_packet("packet_run", packet.bytes, var_to_bytes({"invalid": true}), {"content": signature}, 1) == OK and ordinary.finish().error == ERR_INVALID_DATA and spy.calls == 0, "malformed content packet cannot reach Store publication")
	_check(ordinary.submit_checkpoint_packet("packet_run", bad_packet, content.bytes, {"content": signature}, 1) == OK and ordinary.finish().error == ERR_INVALID_DATA and spy.calls == 0, "malformed world packet cannot reach Store publication after valid content")
	var minimal_core := var_to_bytes({"schema": 1, "core": var_to_bytes({"content": signature, "resources": []}), "resources": []})
	_check(ordinary.submit_checkpoint_packet("packet_run", minimal_core, content.bytes, {"content": signature}, 1) == OK and ordinary.finish().error == ERR_INVALID_DATA and spy.calls == 0 and _bytes(store) == retained, "genuine content cannot admit a schema-less minimal world core or reach Store")
	var changed_packet: Dictionary = bytes_to_var(packet.bytes)
	var changed_core: Dictionary = bytes_to_var(changed_packet.core)
	changed_core.content = "different world content"
	changed_packet.core = var_to_bytes(changed_core)
	_check(ordinary.submit_checkpoint_packet("packet_run", var_to_bytes(changed_packet), content.bytes, {"content": signature}, 1) == OK and ordinary.finish().error == ERR_INVALID_DATA and spy.calls == 0, "resolved world content must match the freshly verified context")
	_check(_bytes(store) == retained and store.load_session().revision == 1, "all failed packet admissions preserve both committed generation bytes")
	_check(ordinary.submit_checkpoint_packet("packet_run", packet.bytes, content.bytes, {"content": signature}, 0) == OK and ordinary.finish().error == ERR_BUSY and spy.calls == 1 and _bytes(store) == retained, "valid packets retain ordinary Store CAS rejection")
	ordinary.close()
	var fallback := OwnedWriter.new(owner, directory, "empire_icon_packet_fallback", false)
	_check(fallback.submit_checkpoint_packet("packet_sync", packet.bytes, content.bytes, {"content": signature}, 0) == OK and fallback.finish().error == OK and Store.plain_equal(Store.new(owner, directory, "empire_icon_packet_fallback").load_session().session.payload, expected), "synchronous packet fallback keeps the same verified payload and receipt contract")
	fallback.close()
	packets_completed = true

func _generic_and_fallback(owner: String, directory: String) -> void:
	var writer := OwnedWriter.new(owner, directory, "empire_icon_owned_generic")
	var borrowed := {"values": [{"id": "before"}]}
	var context := {"nested": {"before": true}}
	_check(writer.submit_receipt("generic_run", borrowed, context, 0) == OK, "inherited generic receipt submission remains available")
	borrowed["values"][0].id = "after"
	context.nested.before = false
	var completed: Dictionary = writer.finish()
	var loaded: Dictionary = Store.new(owner, directory, "empire_icon_owned_generic").load_session()
	_check(completed.error == OK and loaded.session.payload["values"][0].id == "before" and loaded.session.context.nested.before, "inherited generic method still detaches arbitrary borrowed payload and context")
	_check(writer.submit("generic_run", borrowed, context, 1) == OK and writer.finish().revision == 2, "inherited full-result submission interoperates after the owned adapter")
	_check(writer.submit_captured_receipt("generic_run", {"owned_again": true}, {}, 2) == OK and writer.finish().revision == 3, "byte handoff interoperates after an inherited prepared submission")
	var next_borrowed := {"value": "before"}
	_check(writer.submit_receipt("generic_run", next_borrowed, {}, 3) == OK, "generic prepared submission accepts work after a byte handoff")
	next_borrowed.value = "after"
	_check(writer.finish().revision == 4 and Store.new(owner, directory, "empire_icon_owned_generic").load_session().session.payload.value == "before", "returning to generic submission preserves its defensive copy semantics")
	writer.close()
	var fallback := OwnedWriter.new(owner, directory, "empire_icon_owned_fallback", false)
	_check(fallback.submit_captured_receipt("fallback_run", {"fresh": [1, 2]}, {"mode": "sync"}, 0) == OK and fallback.has_work() and fallback.is_ready(), "threadless owned submission keeps the ordinary queued-result interface")
	completed = fallback.finish()
	_check(completed.error == OK and completed.revision == 1 and completed.session.is_empty() and not fallback.has_work(), "threadless finish provides the same durable metadata receipt")
	_check(Store.new(owner, directory, "empire_icon_owned_fallback").load_session().session.payload.fresh == [1.0, 2.0], "threadless owned path writes the unchanged Store representation")
	fallback.close()
	var discarded = OwnedWriter.new(owner, directory, "empire_icon_owned_predelete")
	_check(discarded.submit_captured_receipt("predelete_run", {"captured": true}, {}, 0) == OK, "binary job starts before its adapter is released")
	discarded = null
	_check(Store.new(owner, directory, "empire_icon_owned_predelete").load_session().found, "inherited predelete keeps the binary job alive and drains it safely")

func _pause_barrier(owner: String, directory: String, world: EIWorld) -> void:
	var gate := GatedStore.new(owner, directory, "empire_icon_owned_pause")
	var writer := BarrierWriter.new(owner, directory, "empire_icon_owned_pause")
	writer._worker_store = gate
	writer.release_gate = gate.release
	_check(writer.submit_captured_receipt("pause_run", world.capture_state(), {}, 0) == OK, "fresh actual-world checkpoint queues before pause")
	gate.entered.wait()
	var checkpoint := PauseCheckpoint.new()
	checkpoint.writer = writer
	var host := EIMatchController.new()
	add_child(host)
	host.set_process(false)
	host._setup_profile = owner
	host._world = world
	host._session = checkpoint
	host._show_pause_menu()
	_check(writer.barriers == 1 and checkpoint.completed.get("error") == OK and not writer.has_work() and not world.simulation_enabled, "actual pause drains the registered inherited thread before returning")
	host._world = null
	host.queue_free()
	await get_tree().process_frame

func _deletion_barrier() -> void:
	ProfileMgr.create_profile("Empire owned deletion", STARTER)
	var owner := str(ProfileMgr.get_profile_id())
	var directory := str(ProfileMgr.get_profile_dir())
	var gate := GatedStore.new(owner, directory, "empire_icon_owned_delete")
	var writer := BarrierWriter.new(owner, directory, "empire_icon_owned_delete")
	writer._worker_store = gate
	writer.release_gate = gate.release
	_check(writer.submit_captured_receipt("delete_run", {"captured": true}, {}, 0) == OK, "deletion fixture begins a genuinely pending worker")
	gate.entered.wait()
	_check(ProfileMgr.delete_profile(owner) and writer.barriers == 1, "actual ProfileMgr deletion finds the subclass in the shared matching-scope registry")
	var completed: Dictionary = writer.finish()
	_check(completed.error == OK and writer.is_ready() == false, "deletion drains but preserves the durable result for its normal owner")
	await get_tree().process_frame
	await get_tree().process_frame
	_check(not DirAccess.dir_exists_absolute(directory), "completed worker cannot recreate the deleted profile directory")
	writer.close()
	deletion_completed = true

func _benchmark(owner: String, directory: String) -> void:
	var world := EIWorld.new()
	add_child(world)
	await world.build_match(EILibrary.maps()[0], 0, [3], [], [0])
	world.capture_state() # Warm immutable resource metadata exactly as production does.
	var generic := GenericWriter.new(owner, directory, "empire_icon_owned_bench_generic")
	var ordinary_capture: Dictionary = world.capture_state()
	var started := Time.get_ticks_usec()
	var generic_code: int = generic.submit_receipt("benchmark_run", ordinary_capture, {"benchmark": true}, 0)
	var generic_submit := Time.get_ticks_usec() - started
	ordinary_capture = {}
	var generic_result: Dictionary = generic.finish()
	var owned := OwnedWriter.new(owner, directory, "empire_icon_owned_bench_owned")
	var fresh_capture: Dictionary = world.capture_state()
	started = Time.get_ticks_usec()
	var owned_code: int = owned.submit_captured_receipt("benchmark_run", fresh_capture, {"benchmark": true}, 0)
	var owned_submit := Time.get_ticks_usec() - started
	fresh_capture = {}
	var owned_result: Dictionary = owned.finish()
	var baseline: Dictionary = Store.new(owner, directory, "empire_icon_owned_bench_generic").load_session()
	var optimized: Dictionary = Store.new(owner, directory, "empire_icon_owned_bench_owned").load_session()
	_check(generic_code == OK and owned_code == OK and generic_result.error == OK and owned_result.error == OK and Store.plain_equal(baseline.session.payload, optimized.session.payload), "production-map generic and owned paths publish equal authoritative payloads")
	print("EMPIRE OWNED WRITER BENCHMARK: " + JSON.stringify({"map": str(EILibrary.maps()[0].id), "resources": world._resource_nodes.size(), "generic_submit_main_usec": generic_submit, "owned_submit_main_usec": owned_submit, "owned_worker_timings_usec": owned_result.get("_timing_us", {})}))
	var packet_capture := CapturePacket.new()
	_check(packet_capture.prime(world, world.capture_state()), "production packet benchmark primes existing immutable metadata")
	var total_started := Time.get_ticks_usec()
	var content_packet: Dictionary = ContentPacket.capture()
	var content_usec := Time.get_ticks_usec() - total_started
	started = Time.get_ticks_usec()
	var packet: Dictionary = packet_capture.capture(world)
	var capture_usec := Time.get_ticks_usec() - started
	var packet_writer := OwnedWriter.new(owner, directory, "empire_icon_owned_bench_packet")
	started = Time.get_ticks_usec()
	var packet_code := FAILED
	if bool(packet.get("supported", false)) and bool(content_packet.get("supported", false)):
		packet_code = packet_writer.submit_checkpoint_packet("benchmark_run", packet.bytes, content_packet.bytes, {"content": world._content_signature, "benchmark": true}, 0)
	var submit_usec := Time.get_ticks_usec() - started
	var total_usec := Time.get_ticks_usec() - total_started
	var packet_result: Dictionary = packet_writer.finish()
	var packet_loaded: Dictionary = Store.new(owner, directory, "empire_icon_owned_bench_packet").load_session()
	_check(packet_code == OK and packet_result.get("error") == OK and Store.plain_equal(packet_loaded.get("session", {}).get("payload", {}), baseline.session.payload), "production packet path publishes the same authoritative payload as the original writer")
	print("EMPIRE PACKET WRITER BENCHMARK: " + JSON.stringify({"map": str(EILibrary.maps()[0].id), "resources": world._resource_nodes.size(), "content_main_usec": content_usec, "capture_main_usec": capture_usec, "submit_main_usec": submit_usec, "total_main_usec": total_usec, "worker_timings_usec": packet_result.get("_timing_us", {})}))
	packet_writer.close()
	generic.close()
	owned.close()
	world.queue_free()
	await get_tree().process_frame

func _synchronous_barriers(owner: String, directory: String) -> void:
	var game := "empire_barrier_cache"
	var writer := OwnedWriter.new(owner, directory, game)
	_check(writer.commit_captured_receipt("barrier_run", {"n": 1}, {}, 0).get("revision") == 1, "first explicit barrier creates a durable receipt")
	var store: RefCounted = writer._worker_store
	_check(writer.submit_captured_receipt("barrier_run", {"n": 2}, {}, 1) == OK and writer.finish().get("revision") == 2, "worker follows the explicit barrier through the same store")
	var retained := _bytes(store)
	var noop: Dictionary = writer.commit_captured_receipt("barrier_run", {"n": 2}, {}, 2)
	_check(noop.error == OK and noop.revision == 2 and _bytes(store) == retained, "joined worker then unchanged explicit barrier preserves revision and both generation bytes")
	var path: String = store._path(0)
	var original := FileAccess.get_file_as_string(path)
	var corrupted := original.left(original.length() - 1) + "!"
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(corrupted)
	file.close()
	var refused: Dictionary = writer.commit_captured_receipt("barrier_run", {"n": 3}, {}, 2)
	_check(refused.error == ERR_FILE_CORRUPT and FileAccess.get_file_as_string(path) == corrupted and FileAccess.get_file_as_string(store._path(1)) == retained[1], "same-length corruption bypasses no checks despite warm cache; both disk generations preserved")
	file = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(original)
	file.close()
	var external := Store.new(owner, directory, game)
	_check(external.commit_receipt("barrier_run", {"n": 3}, {}, 2).revision == 3, "independent owner advances disk generation")
	retained = _bytes(store)
	_check(writer.commit_captured_receipt("barrier_run", {"n": 4}, {}, 2).error == ERR_BUSY and _bytes(store) == retained, "explicit barrier re-reads changed bytes and rejects stale CAS with warm cache")
	_check(writer.commit_captured_receipt("barrier_run", {"n": 4}, {}, 3).revision == 4, "current revision safely continues after external write")
	_check(external.retire("barrier_run", 4).revision == 5, "independent retirement publishes tombstone")
	retained = _bytes(store)
	_check(writer.commit_captured_receipt("barrier_run", {"n": 4}, {}, 4).error == ERR_BUSY and _bytes(store) == retained, "warm explicit barrier detects retirement and cannot resurrect stale state")
	writer.close()
	var gate := GatedStore.new(owner, directory, "empire_barrier_busy")
	writer = OwnedWriter.new(owner, directory, "empire_barrier_busy")
	writer._worker_store = gate
	_check(writer.submit_captured_receipt("busy_run", {"n": 1}, {}, 0) == OK, "gated worker starts for exclusive barrier ownership")
	gate.entered.wait()
	_check(writer.commit_captured_receipt("busy_run", {"n": 2}, {}, 0).error == ERR_BUSY, "explicit barrier refuses running worker without accessing its cache")
	gate.release.post()
	writer._complete_thread()
	_check(writer.has_work() and writer.commit_captured_receipt("busy_run", {"n": 2}, {}, 0).error == ERR_BUSY, "joined but unconsumed worker still owns its durable result and blocks explicit save")
	_check(writer.finish().revision == 1, "refused concurrent barrier leaves worker durable result intact")
	writer.close()
