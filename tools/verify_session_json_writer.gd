extends Node
const Store = preload("res://shared/persistence/active_session_store.gd")
const Writer = preload("res://shared/persistence/async_session_writer.gd")
var failures := 0
var checks := 0
class GatedTextStore extends "res://shared/persistence/active_session_store.gd":
	var entered := Semaphore.new()
	var release := Semaphore.new()
	func _commit_parsed(record: Dictionary, maximum_depth: int, expected_revision: int, receipt: bool, timings: Dictionary, started: int) -> Dictionary:
		entered.post()
		release.wait()
		return super._commit_parsed(record, maximum_depth, expected_revision, receipt, timings, started)
func check(ok: bool, label: String) -> void:
	checks += 1
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func nested(depth: int, leaf: Variant) -> Variant:
	var value: Variant = leaf
	for index in depth: value = {"next": value}
	return value
func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		AudioMgr.request_quit(2); return
	run.call_deferred()
func run() -> void:
	var payload := {"exact": "9223372036854775807", "unicode": "雪🙂 quoted\" slash\\\nline", "numbers": [0, -0.0, 42.0, 0.12345678901234567, Store.MAX_SAFE_INTEGER], "flags": [null, true, false], "deep": nested(20, {"leaf": 1})}
	var context := {"mode": &"quickplay", &"named_key": [1, false, "text"]}
	var text := JSON.stringify(payload, "", true, true)
	var legacy := Store.new("fixture", "user://json_parity_legacy/", "tcg")
	var parsed := Store.new("fixture", "user://json_parity_text/", "tcg")
	var old_result := legacy.commit("run", payload, context, 0)
	var new_result := parsed.commit_json("run", text, context, 0)
	check(old_result.error == OK and new_result.error == OK and JSON.stringify(old_result, "", true, true) == JSON.stringify(new_result, "", true, true), "ordinary graph/text results retain exact normalized shape and values")
	check(FileAccess.get_file_as_bytes(legacy._path(1)) == FileAccess.get_file_as_bytes(parsed._path(1)), "schema1 record and checksum bytes match legacy graph commit")
	var bytes := FileAccess.get_file_as_string(parsed._path(1))
	check(parsed.commit_json_receipt("run", text, context, 1).revision == 1 and FileAccess.get_file_as_string(parsed._path(1)) == bytes, "text no-op preserves revision and bytes")
	check(parsed.commit_json_receipt("run", text, context, 0).error == ERR_BUSY and parsed.load_session().revision == 1, "text no-op cannot bypass stale CAS")
	new_result.session.payload.deep.next = "caller output mutation"
	check(parsed.load_session().session.payload.deep.next is Dictionary, "text results never expose private cache containers")
	var prepared := Store.new("fixture", "user://json_prepared/", "tcg")
	var input_context := {"nested": {"value": "before"}}
	check(prepared.prepare_json_commit("run", text, input_context, 0, true) == OK and prepared._job_state == Store.JobState.READY, "text job seals immutable payload/context before consumption")
	check(not prepared._prepared_job.has("record") and prepared._prepared_job.payload_json is String and prepared._prepared_job.context_json is String, "queued text job contains no payload graph")
	input_context.nested.value = "after"
	text = "broken caller text"
	check(prepared.prepare_json_commit("other", "{}", {}, 0) == ERR_BUSY and prepared.prepare_commit("other", {}, {}, 0) == ERR_BUSY and prepared.commit_json("other", "{}", {}, 0).error == ERR_BUSY, "READY text job cannot be replaced or raced by either API")
	var done := prepared.consume_prepared()
	check(done.error == OK and done.session.is_empty() and done._timing_us.has("parse") and done._timing_us.has("validate") and done._timing_us.normalize == 0, "text receipt reports real parse/validation separately from normalization")
	check(prepared.load_session().session.context.nested.value == "before" and prepared.load_session().session.payload.exact == "9223372036854775807", "sealed text/context exclude post-admission caller mutations")
	check(prepared.consume_prepared().error == ERR_DOES_NOT_EXIST and prepared._job_state == Store.JobState.IDLE, "text job consumes exactly once and releases state")
	check(prepared.prepare_json_commit("run", "{}", {}, 1) == OK and prepared.cancel_prepared() == OK and prepared.load_session().revision == 1, "unstarted text cancellation preserves durable state")
	for malformed: String in ["{", "null", "true", "42", "[]", '"scalar"', '{"unsafe":9223372036854775807}', JSON.stringify(nested(64, "too deep"))]:
		check(prepared.prepare_json_commit("run", malformed, {}, 1, true) == OK, "plain text can be queued without claiming durable validation")
		check(prepared.consume_prepared().error == ERR_INVALID_PARAMETER and prepared._job_state == Store.JobState.IDLE and prepared.load_session().revision == 1, "malformed/non-dict/unsafe/overdepth text cannot publish and permits retry")
	check(prepared.prepare_json_commit("run", "{}", {"object": self}, 1) == ERR_INVALID_PARAMETER and prepared.prepare_json_commit("run", "{}", {7: "bad key"}, 1) == ERR_INVALID_PARAMETER, "context game objects and non-string keys reject before serialization")
	check(prepared.prepare_json_commit("run", "x".repeat(Store.MAX_BYTES + 1), {}, 1) == ERR_OUT_OF_MEMORY and prepared._job_state == Store.JobState.IDLE, "oversized text admission remains bounded")
	var boundary := JSON.stringify(nested(63, "leaf"), "", true, true)
	check(prepared.commit_json("run", boundary, {}, 1).error == OK and prepared.load_session().revision == 2, "parsed payload retains full record depth64 boundary")
	var original_older := FileAccess.get_file_as_string(prepared._path(1))
	var bad_file := FileAccess.open(prepared._path(1), FileAccess.WRITE); bad_file.store_string("bad older slot"); bad_file.close()
	check(prepared.commit_json_receipt("run", boundary, {}, 2).error == ERR_FILE_CORRUPT and FileAccess.get_file_as_string(prepared._path(1)) == "bad older slot", "text commits revalidate both generations and preserve corruption")
	bad_file = FileAccess.open(prepared._path(1), FileAccess.WRITE); bad_file.store_string(original_older); bad_file.close()
	check(prepared.retire("run", 2).error == OK and not prepared.load_session().found, "ordinary terminal tombstone supersedes text generations")
	var gated := GatedTextStore.new("fixture", "user://json_gated/", "tcg")
	check(gated.prepare_json_commit("run", "{}", {}, 0, true) == OK, "gated text job prepares")
	var thread := Thread.new(); var started := thread.start(gated.consume_prepared)
	check(started == OK, "gated text worker starts")
	if started == OK:
		gated.entered.wait()
		check(gated._job_state == Store.JobState.RUNNING and gated.cancel_prepared() == ERR_BUSY and gated.prepare_json_commit("other", "{}", {}, 0) == ERR_BUSY and gated.consume_prepared().error == ERR_BUSY and gated.load_session().error == ERR_BUSY, "RUNNING text ownership blocks cancel/read/replacement/double consume")
		gated.release.post(); var result: Dictionary = thread.wait_to_finish()
		check(result.error == OK and gated._job_state == Store.JobState.IDLE, "gated text publication releases its one-shot job")
	else: gated.cancel_prepared()
	for threaded: bool in [true, false]:
		var scope := "user://json_writer_%s/" % threaded
		var writer := Writer.new("fixture", scope, "tcg", threaded)
		var store := Store.new("fixture", scope, "tcg")
		var frozen := JSON.stringify(payload, "", true, true)
		var writer_context := {"owner": "before"}
		check(writer.submit_json_receipt("run", frozen, writer_context, 0) == OK and writer.has_work(), "threaded/fallback text admission is pending rather than durable acknowledgement")
		frozen = "changed caller string"; writer_context.owner = "after"
		check(writer.submit_json_receipt("run", "{}", {}, 0) == ERR_BUSY, "writer retains a single text job")
		var result: Dictionary = writer.finish()
		check(result.error == OK and result.revision == 1 and result.session.is_empty() and store.load_session().session.context.owner == "before", "threaded/fallback text job preserves frozen input and durable receipt")
		check(writer.submit_json_receipt("run", "{}", {}, 0) == OK and writer.finish().error == ERR_BUSY, "text worker preserves CAS failures")
		check(writer.submit_json_receipt("run", "{", {}, 1) == OK and writer.finish().error == ERR_INVALID_PARAMETER and not writer.has_work(), "text decode failure clears worker for retry")
		var blocker: String = store._path(0) + ".tmp"; DirAccess.make_dir_recursive_absolute(blocker)
		check(writer.submit_json_receipt("run", '{"retry":true}', {}, 1) == OK and writer.finish().error != OK and store.load_session().revision == 1, "text write failure preserves last committed generation")
		DirAccess.remove_absolute(blocker)
		check(writer.submit_json("run", '{"retry":true}', {}, 1) == OK and writer.finish().revision == 2 and store.load_session().session.payload.retry, "text worker retries and supports full results")
		check(writer.submit_receipt("run", {"graph": true}, {}, 2) == OK and writer.finish().revision == 3, "same writer interleaves text and legacy graph jobs safely")
		writer.close()
	ProfileMgr.create_profile("JSON deletion fixture", "res://icons_tcg/data/test/test_player_deck.tres")
	var profile_id := str(ProfileMgr.get_profile_id()); var profile_dir := str(ProfileMgr.get_profile_dir())
	var deleting := Writer.new(profile_id, profile_dir, "tcg")
	check(deleting.submit_json_receipt("run", JSON.stringify(payload, "", true, true), {}, 0) == OK and ProfileMgr.delete_profile(profile_id), "actual profile deletion drains a matching text worker first")
	check(deleting.is_ready() and deleting.finish().error == OK, "deletion preserves completed text result for its owner")
	await get_tree().process_frame
	await get_tree().process_frame
	check(not DirAccess.dir_exists_absolute(profile_dir), "text worker cannot recreate deleted profile directory")
	print("SESSION JSON WRITER: %d checks; %d failures" % [checks, failures])
	print("SESSION JSON WRITER: " + ("PASS" if failures == 0 else "FAIL"))
	AudioMgr.request_quit(0 if failures == 0 else 1)
