extends Node
const Store = preload("res://shared/persistence/active_session_store.gd")
const ROOT := "user://session_store_fixture/"
var failures := 0
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func raw_write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()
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
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		AudioMgr.request_quit(2)
		return
	var writing := "--write" in OS.get_cmdline_user_args()
	var store := Store.new("fixture", ROOT, "tcg")
	if writing:
		check(not store.load_session().found, "new scope has no session")
		check(store.commit("run1", {"rng": "-9223372036854775808", "cards": ["a", "b"]}, {"mode": "quickplay"}, 0).error == OK, "first checkpoint")
		check(store.commit("run1", {"rng": "9223372036854775807", "cards": ["b", "a"], "clock": 0.12345678901234567}, {"mode": "quickplay"}, 1).revision == 2, "second generation")
		raw_write(store._path(1) + ".tmp", "{incomplete replacement")
		var deep := Store.new("fixture", ROOT, "deep")
		var payload := nested(63, "9223372036854775807")
		var accepted: Dictionary = deep.commit("deep_run", payload, {}, 0)
		check(accepted.error == OK and leaf_at(accepted.session.payload, 63) == "9223372036854775807", "full record depth64 returns complete detached payload")
		check(leaf_at(payload, 63) == "9223372036854775807", "deep caller payload remains intact")
		check(deep.commit("deep_run", nested(64, "too_deep"), {}, 1).error == ERR_INVALID_PARAMETER and deep.load_session().revision == 1, "record envelope depth counted before write")
		check(deep.commit("deep_run", {}, nested(64, "too_deep_context"), 1).error == ERR_INVALID_PARAMETER and deep.load_session().revision == 1, "context obeys same full record depth budget")
	else:
		var deep := Store.new("fixture", ROOT, "deep")
		var deepest: Dictionary = deep.load_session()
		check(deepest.error == OK and leaf_at(deepest.session.payload, 63) == "9223372036854775807", "fresh process reads full boundary-depth payload")
		var changed := nested(63, "changed_deep_leaf")
		var changed_result: Dictionary = deep.commit("deep_run", changed, {}, 1)
		check(changed_result.error == OK and changed_result.revision == 2 and leaf_at(changed_result.session.payload, 63) == "changed_deep_leaf", "deep leaf change cannot compare equal and skip revision")
		check(deep.commit("deep_run", changed, {}, 2).revision == 2, "identical deep checkpoint remains a no-op")
		set_leaf(changed_result.session.payload, 63, "caller_mutation")
		check(leaf_at(deep.load_session().session.payload, 63) == "changed_deep_leaf", "deep returned record cannot mutate validated cache")
		check(not deepest.has("_timing_us") and not deepest.has("maximum_depth") and not deepest.has("record_checksum"), "full public result shape hides diagnostics and private cache metadata")
		var receipts := Store.new("fixture", ROOT, "receipts")
		var receipt_input := nested(63, "receipt_before")
		var receipt: Dictionary = receipts.commit_receipt("receipt_run", receipt_input, {}, 0)
		check(receipt.error == OK and receipt.revision == 1 and receipt.found and receipt.session.is_empty() and receipt._timing_us.has("validate"), "metadata receipt preserves durable status without exporting payload")
		set_leaf(receipt_input, 63, "receipt_after")
		check(leaf_at(receipts.load_session().session.payload, 63) == "receipt_before", "receipt commit privately owns normalized input")
		var receipt_roots: Dictionary = receipts.read_generations()
		set_leaf(receipt_roots.generations[0].payload, 63, "root_mutation")
		check(leaf_at(receipts.load_session().session.payload, 63) == "receipt_before", "private retention roots never escape through public reads")
		var stable_bytes := FileAccess.get_file_as_string(receipts._path(1))
		check(receipts.commit_receipt("receipt_run", nested(63, "receipt_before"), {}, 1).revision == 1 and FileAccess.get_file_as_string(receipts._path(1)) == stable_bytes, "receipt no-op keeps generation and bytes")
		check(receipts.commit_receipt("receipt_run", receipt_input, {}, 1).revision == 2, "receipt deep modification advances generation")
		check(receipts.commit_receipt("receipt_run", receipt_input, {}, 1).error == ERR_BUSY, "receipt no-op cannot bypass stale CAS")
		raw_write(receipts._path(1), "bad older generation")
		check(receipts.commit_receipt("receipt_run", receipt_input, {}, 2).error == ERR_FILE_CORRUPT and receipts.read_generations().generations.is_empty(), "receipt validates both generations even when newest is cached")
		raw_write(receipts._path(1), stable_bytes)
		check(receipts.retire("receipt_run", 2).error == OK and not receipts.load_session().found, "receipt path retains ordinary retirement semantics")
		var conflicts := Store.new("fixture", ROOT, "conflict")
		conflicts.commit("conflict_run", {"value": 1}, {}, 0)
		conflicts.commit("conflict_run", {"value": 2}, {}, 1)
		var conflicting: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(conflicts._path(0)))
		conflicting.record.revision = 1
		conflicting.checksum = conflicts._checksum(conflicting.record)
		var conflict_bytes := JSON.stringify(conflicting, "", true, true)
		raw_write(conflicts._path(0), conflict_bytes)
		check(conflicts.read_generations().error == ERR_FILE_CORRUPT and conflicts.commit_receipt("conflict_run", {"value": 3}, {}, 1).error == ERR_FILE_CORRUPT and FileAccess.get_file_as_string(conflicts._path(0)) == conflict_bytes, "same-revision different valid checksums fail closed and preserve files")
		var prepared := Store.new("fixture", ROOT, "prepared")
		var prepared_payload := nested(63, "private_before")
		var prepared_context := nested(63, "context_before")
		check(prepared.prepare_commit("prepared_run", prepared_payload, prepared_context, 0, true) == OK and prepared._job_state == Store.JobState.READY, "prepared job validates and owns full boundary-depth record")
		set_leaf(prepared_payload, 63, "private_after")
		set_leaf(prepared_context, 63, "context_after")
		check(prepared.prepare_commit("replacement", {}, {}, 0) == ERR_BUSY and prepared.commit("replacement", {}).error == ERR_BUSY and prepared.load_session().error == ERR_BUSY and prepared.read_generations().error == ERR_BUSY, "ready job cannot be replaced or raced by another operation")
		var consumed: Dictionary = prepared.consume_prepared()
		check(consumed.error == OK and consumed.revision == 1 and consumed.session.is_empty() and consumed._timing_us.validate == 0 and prepared._job_state == Store.JobState.IDLE and prepared._prepared_job.is_empty(), "worker consumes validated private job once and releases ownership")
		var prepared_loaded: Dictionary = prepared.load_session()
		check(leaf_at(prepared_loaded.session.payload, 63) == "private_before" and leaf_at(prepared_loaded.session.context, 63) == "context_before", "prepared ownership excludes caller mutations after admission")
		check(prepared.consume_prepared().error == ERR_DOES_NOT_EXIST and prepared.load_session().revision == 1, "consumed job cannot be replayed")
		check(prepared.prepare_commit("prepared_run", nested(64, "too_deep"), {}, 1) == ERR_INVALID_PARAMETER and prepared._job_state == Store.JobState.IDLE and prepared._prepared_job.is_empty(), "invalid preparation leaves no pending job")
		check(prepared.prepare_commit("prepared_run", {"cancel": true}, {}, 1) == OK and prepared.cancel_prepared() == OK and prepared.consume_prepared().error == ERR_DOES_NOT_EXIST and prepared.load_session().revision == 1, "canceling a ready job preserves durable revision")
		check(prepared.cancel_prepared() == ERR_DOES_NOT_EXIST, "empty job cancellation is explicit")
		check(prepared.prepare_commit("prepared_run", {"stale": true}, {}, 0) == OK and prepared.consume_prepared().error == ERR_BUSY and prepared._job_state == Store.JobState.IDLE and prepared._prepared_job.is_empty(), "failed durable CAS consumes and clears prepared job")
		check(prepared.prepare_commit("prepared_run", {"retry": true}, {}, 1) == OK and prepared.consume_prepared().revision == 2, "failed prepared job permits a fresh successful retry")
		var loaded: Dictionary = store.load_session()
		check(loaded.error == OK and loaded.found and loaded.revision == 2 and loaded.session.payload.rng == "9223372036854775807" and loaded.session.payload.cards == ["b", "a"] and loaded.session.payload.clock == 0.12345678901234567, "fresh process retains exact state and ignores abandoned temp")
		check(store.commit("run1", {}, {}, 1).error == ERR_BUSY and store.load_session().revision == 2, "stale writer cannot clobber checkpoint")
		var roots: Dictionary = store.read_generations()
		check(roots.error == OK and roots.generations.size() == 2 and roots.revision == 2, "retention roots include both validated generations")
		roots.generations[0].payload["tamper"] = true
		check(not store.load_session().session.payload.has("tamper"), "retention roots are detached from cached validation")
		var before_bytes := FileAccess.get_file_as_string(store._path(0))
		check(store.commit("run1", loaded.session.payload, loaded.session.context, 2).revision == 2 and FileAccess.get_file_as_string(store._path(0)) == before_bytes, "identical checkpoint does not write or advance revision")
		check(store.commit("run1", loaded.session.payload, loaded.session.context, 1).error == ERR_BUSY, "identical stale checkpoint still rejects CAS")
		loaded.session.payload.cards.append("caller mutation")
		check(store.load_session().session.payload.cards == ["b", "a"], "returned containers cannot poison validated cache")
		var tampered := before_bytes.replace("quickplay", "quickplax")
		raw_write(store._path(0), tampered)
		check(store.load_session().error == ERR_FILE_CORRUPT, "same-length disk corruption detected after cache warming")
		raw_write(store._path(0), before_bytes)
		check(store.load_session().revision == 2, "restored disk bytes validate after corruption")
		check(store.commit("run2", {}).error == ERR_ALREADY_IN_USE, "new match cannot erase unfinished session")
		check(Store.new("different", ROOT, "tcg").load_session().error != OK, "wrong profile cannot load")
		check(Store.new("fixture", ROOT, "../escape").load_session().error != OK, "unsafe identity rejected")
		check(store.commit("run1", {"unsafe_rng": 9223372036854775807}).error == ERR_INVALID_PARAMETER, "unsafe numeric precision rejected")
		check(store.commit("run1", {"object": self}).error == ERR_INVALID_PARAMETER, "objects never serialized")
		check(store.commit("run1", {"big": "x".repeat(Store.MAX_BYTES)}).error == ERR_OUT_OF_MEMORY and store.load_session().revision == 2, "oversized checkpoint preserves prior state")
		var temporary: String = store._path(1) + ".tmp"
		DirAccess.remove_absolute(temporary)
		DirAccess.make_dir_recursive_absolute(temporary)
		check(store.commit("run1", {}).error != OK and store.load_session().revision == 2, "failed temporary write preserves both generations")
		DirAccess.remove_absolute(temporary)
		check(store.retire("run1", 2).error == OK and not store.load_session().found, "terminal tombstone supersedes older active snapshot")
		check(store.retire("run1", 2).error == OK and store.load_session().revision == 3, "retirement retry is idempotent")
		# Invalidating the terminal slot must not fall back to the older active run.
		var terminal_path: String = store._path(1)
		var original := FileAccess.get_file_as_string(terminal_path)
		raw_write(terminal_path, "broken")
		check(store.load_session().error == ERR_FILE_CORRUPT and not store.load_session().found, "corrupt tombstone cannot resurrect settled match")
		check(store.read_generations().error == ERR_FILE_CORRUPT and store.read_generations().generations.is_empty(), "corrupt generation exposes no partial cleanup roots")
		check(store.commit("run2", {}).error == ERR_FILE_CORRUPT and FileAccess.get_file_as_string(terminal_path) == "broken", "corruption preserved on attempted overwrite")
		raw_write(terminal_path, original)
		var future: Dictionary = JSON.parse_string(original)
		future.record.schema = 2
		future.checksum = store._checksum(future.record)
		raw_write(terminal_path, JSON.stringify(future))
		check(store.load_session().error == ERR_UNAVAILABLE and store.commit("run2", {}).error == ERR_UNAVAILABLE, "future schema preserved and blocks overwrite")
		raw_write(terminal_path, original)
		check(store.commit("run2", {"new": true}, {}, 3).error == OK, "explicit retirement permits next match")
		var other := Store.new("fixture", ROOT, "cache")
		var first := other.commit("cache_run", {"value": 1}, {"label": "first"}, 0)
		check(first.error == OK and other.commit("cache_run", {"value": 1}, {"label": "second"}, 1).revision == 2, "context change creates a new generation")
		DirAccess.remove_absolute(other._path(0))
		check(other.load_session().revision == 1, "deleted generation cannot be served from cache")
	print("ACTIVE SESSION %s: %s (%d failures)" % ["WRITE" if writing else "RESTART", "PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
