extends Node
const Writer = preload("res://shared/persistence/async_session_writer.gd")
const Store = preload("res://shared/persistence/active_session_store.gd")
class GatedStore extends "res://shared/persistence/active_session_store.gd":
	var entered := Semaphore.new()
	var release := Semaphore.new()
	func _commit_validated(record: Dictionary, maximum_depth: int, expected_revision: int, receipt: bool, timings: Dictionary, started: int) -> Dictionary:
		entered.post()
		release.wait()
		return super._commit_validated(record, maximum_depth, expected_revision, receipt, timings, started)
var failures := 0
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func nested(depth: int, leaf: Variant) -> Dictionary:
	var value: Variant = leaf
	for _level in depth: value = {"next": value}
	return value
func leaf_at(value: Variant, depth: int) -> Variant:
	for _level in depth:
		if not value is Dictionary or not value.has("next"): return null
		value = value.next
	return value
func set_leaf(value: Dictionary, depth: int, leaf: Variant) -> void:
	var cursor := value
	for _level in depth - 1: cursor = cursor.next
	cursor.next = leaf
func _ready() -> void:
	var root := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		AudioMgr.request_quit(2)
		return
	_run.call_deferred()
func _run() -> void:
	var gated := GatedStore.new("fixture", "user://gated_prepared/", "tcg")
	check(gated.prepare_commit("gated_run", {"owned": true}, {}, 0, true) == OK, "gated job prepares before thread start")
	var gate_thread := Thread.new()
	var gate_started := gate_thread.start(gated.consume_prepared)
	check(gate_started == OK, "gated worker starts")
	if gate_started == OK:
		gated.entered.wait()
		check(gated._job_state == Store.JobState.RUNNING and gated._prepared_job.is_empty(), "running worker exclusively holds consumed job")
		check(gated.cancel_prepared() == ERR_BUSY and gated.prepare_commit("replacement", {}, {}, 0) == ERR_BUSY and gated.consume_prepared().error == ERR_BUSY and gated.commit_receipt("replacement", {}).error == ERR_BUSY and gated.load_session().error == ERR_BUSY, "running operation cannot be canceled replaced or consumed twice")
		gated.release.post()
		var completed: Dictionary = gate_thread.wait_to_finish()
		check(completed.error == OK and completed.revision == 1 and gated._job_state == Store.JobState.IDLE and gated._prepared_job.is_empty(), "worker completion returns store to empty idle state")
	else:
		gated.cancel_prepared()
	var retry_writer := Writer.new("fixture", "user://prepared_failure/", "tcg")
	var retry_store := Store.new("fixture", "user://prepared_failure/", "tcg")
	var retry_temp: String = retry_store._path(1) + ".tmp"
	DirAccess.make_dir_recursive_absolute(retry_temp)
	check(retry_writer.submit_receipt("retry_run", {"failed": true}, {}, 0) == OK and retry_writer.finish().error != OK and retry_writer._worker_store._job_state == Store.JobState.IDLE and retry_writer._worker_store._prepared_job.is_empty(), "failed prepared disk write clears pending worker data")
	DirAccess.remove_absolute(retry_temp)
	check(retry_writer.submit_receipt("retry_run", {"retried": true}, {}, 0) == OK and retry_writer.finish().revision == 1 and retry_store.load_session().session.payload == {"retried": true}, "retry commits only the newly prepared payload")
	retry_writer.close()
	for threaded: bool in [true, false]:
		var game := "deep_thread" if threaded else "deep_fallback"
		var deep_writer := Writer.new("fixture", "user://deep_async_fixture/", game, threaded)
		var deep_store := Store.new("fixture", "user://deep_async_fixture/", game)
		var deep_payload := nested(63, "before")
		var deep_context := nested(63, "context_before")
		check(deep_writer.submit("deep_run", deep_payload, deep_context, 0) == OK, "depth64 full record accepted in " + game)
		set_leaf(deep_payload, 63, "after")
		set_leaf(deep_context, 63, "context_after")
		var deep_result: Dictionary = deep_writer.finish()
		check(deep_result.error == OK and leaf_at(deep_result.session.payload, 63) == "before" and leaf_at(deep_result.session.context, 63) == "context_before", "deep worker handoff isolates post-submit mutations in " + game)
		check(deep_writer.submit("deep_run", deep_payload, deep_context, 1) == OK and deep_writer.finish().revision == 2 and leaf_at(deep_store.load_session().session.payload, 63) == "after", "deep leaf change advances revision in " + game)
		var before := FileAccess.get_file_as_string(deep_store._path(0))
		var rejected := nested(64, "untouched")
		check(deep_writer.submit("deep_run", rejected, {}, 2) == ERR_INVALID_PARAMETER and not deep_writer.has_work() and leaf_at(rejected, 64) == "untouched", "overdepth payload rejected before worker handoff in " + game)
		check(deep_writer.submit("deep_run", {}, nested(64, "context"), 2) == ERR_INVALID_PARAMETER and not deep_writer.has_work(), "overdepth context rejected before worker handoff in " + game)
		check(deep_writer.submit("deep_run", nested(60, self), {}, 2) == ERR_INVALID_PARAMETER and not deep_writer.has_work(), "nested game object never crosses worker boundary in " + game)
		check(FileAccess.get_file_as_string(deep_store._path(0)) == before and deep_store.load_session().revision == 2, "rejected handoffs preserve committed files in " + game)
		check(deep_writer.submit("deep_run", {"oversized": "x".repeat(Store.MAX_BYTES)}, {}, 2) == OK and deep_writer.finish().error == ERR_OUT_OF_MEMORY and deep_store.load_session().revision == 2, "oversized worker record fails without replacing checkpoint in " + game)
		deep_writer.close()
		var receipt_writer := Writer.new("fixture", "user://receipt_async_fixture/", game, threaded)
		var receipt_store := Store.new("fixture", "user://receipt_async_fixture/", game)
		var receipt_payload := nested(63, "queued_before")
		check(receipt_writer.submit_receipt("receipt_run", receipt_payload, {}, 0) == OK, "worker accepts metadata-only result mode in " + game)
		set_leaf(receipt_payload, 63, "queued_after")
		var receipt_result: Dictionary = receipt_writer.finish()
		check(receipt_result.error == OK and receipt_result.revision == 1 and receipt_result.session.is_empty() and receipt_result._timing_us.has("read_validate") and receipt_writer.last_submit_usec >= 0, "receipt worker returns durability and phase metrics in " + game)
		check(leaf_at(receipt_store.load_session().session.payload, 63) == "queued_before", "receipt handoff still detaches caller containers in " + game)
		check(receipt_writer.submit_receipt("receipt_run", receipt_payload, {}, 0) == OK and receipt_writer.finish().error == ERR_BUSY, "receipt worker preserves CAS failures in " + game)
		check(receipt_writer.submit_receipt("receipt_run", nested(64, "too_deep"), {}, 1) == ERR_INVALID_PARAMETER and not receipt_writer.has_work(), "receipt path validates before worker handoff in " + game)
		receipt_writer.close()
	var shallow := Store.copy_plain(nested(Store.NATIVE_COPY_DEPTH, "edge"))
	check(shallow.ok and leaf_at(shallow.value, Store.NATIVE_COPY_DEPTH) == "edge", "native copy fast-path boundary preserves leaf")
	check(not Store.plain_equal({"leaf": true}, {"leaf": 1}) and Store.plain_equal({"leaf": 1}, {"leaf": 1.0}), "deep equality distinguishes bool and preserves JSON numeric normalization")
	var scope := "user://async_fixture/"
	var writer := Writer.new("fixture", scope, "tcg")
	var payload := {"cards": [{"id": "before", "values": [1, 2, 3]}]}
	var context := {"mode": "quickplay"}
	check(writer.submit("run", payload, context, 0) == OK, "worker accepts one detached job")
	payload.cards[0].id = "after"
	payload.cards[0].values.append(4)
	context.mode = "changed"
	check(writer.submit("run", {}, {}, 0) == ERR_BUSY, "second writer cannot race in-flight job")
	var result: Dictionary = writer.finish()
	check(result.error == OK and result.revision == 1 and result.session.payload.cards[0].id == "before" and result.session.payload.cards[0]["values"].size() == 3 and result.session.context.mode == "quickplay", "worker owns detached containers and returns committed revision")
	check(not writer.has_work() and writer.finish().is_empty(), "barrier drains job exactly once")
	check(writer.submit("run", {}, {}, 0) == OK and writer.finish().error == ERR_BUSY, "stale revision preserved through worker")
	check(writer.submit("run", {"next": true}, {}, 1) == OK, "next revision scheduled")
	while not writer.is_ready(): await get_tree().process_frame
	result = writer.finish()
	check(result.error == OK and result.revision == 2, "main thread polls completed work")
	var store := Store.new("fixture", scope, "tcg")
	check(store.retire("run", result.revision).error == OK and not store.load_session().found, "drain before retirement prevents checkpoint resurrection")
	check(writer.submit("old_profile_run", {}, {}, 3) == OK, "old scope job scheduled")
	var other := Writer.new("other", "user://other_async_fixture/", "tcg", false)
	check(other.submit("other_run", {"profile": "other"}, {}, 0) == OK and other.finish().error == OK, "threadless fallback retains durability")
	writer.close()
	check(store.load_session().session.session_id == "old_profile_run" and Store.new("other", "user://other_async_fixture/", "tcg").load_session().session.session_id == "other_run", "immutable profile scopes cannot cross-write")
	var failed := Writer.new("fixture", scope, "tcg")
	var temp: String = store._path(1) + ".tmp"
	DirAccess.make_dir_recursive_absolute(temp)
	check(failed.submit("old_profile_run", {"changed": true}, {}, 4) == OK and failed.finish().error != OK and store.load_session().revision == 4, "worker write failure preserves committed checkpoint")
	DirAccess.remove_absolute(temp)
	var closing := Writer.new("fixture", scope, "tcg")
	closing.submit("old_profile_run", {"final": true}, {}, 4)
	closing = null
	check(store.load_session().revision == 5, "teardown drains live worker without losing final job")
	ProfileMgr.create_profile("Async deletion fixture", "res://icons_tcg/data/test/test_player_deck.tres")
	var deleted_id := str(ProfileMgr.get_profile_id())
	var deleted_dir := str(ProfileMgr.get_profile_dir())
	var deleting := Writer.new(deleted_id, deleted_dir, "tcg")
	deleting.submit("delete_run", {"cards": payload}, {}, 0)
	check(ProfileMgr.delete_profile(deleted_id), "actual profile deletion drains matching workers first")
	check(deleting.is_ready() and deleting.finish().error == OK, "deletion barrier retains completion for the coordinator")
	await get_tree().process_frame
	await get_tree().process_frame
	check(not DirAccess.dir_exists_absolute(deleted_dir), "worker cannot recreate deleted profile directory")
	print("ASYNC SESSION WRITER: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
