extends RefCounted
const Store = preload("res://shared/persistence/active_session_store.gd")
const ROOT := "user://input_cache_fixture/"
var failures := 0
var comparisons := 0
func check(ok: bool, label: String) -> void:
	if not ok: failures += 1
	print(("PASS " if ok else "FAIL ") + label)
func _bytes(store: RefCounted) -> Array:
	return [FileAccess.get_file_as_bytes(store._path(0)), FileAccess.get_file_as_bytes(store._path(1))]
func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()
func _pair(legacy: RefCounted, fast: RefCounted, payload: Dictionary, context: Dictionary, revision: int) -> Dictionary:
	var a: Dictionary = legacy.commit_receipt("input_run", payload, context, revision)
	var b: Dictionary = fast.commit_receipt("input_run", payload, context, revision)
	comparisons += 1
	check(a.error == b.error and a.revision == b.revision and a.found == b.found and _bytes(legacy) == _bytes(fast), "default/opt-in durable bytes and receipt parity %d" % comparisons)
	return b
func run() -> int:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"): return 1
	var legacy := Store.new("input_profile", ROOT + "legacy", "parity")
	var fast := Store.new("input_profile", ROOT + "fast", "parity", true)
	var typed: Array[StringName] = [&"snow 雪", &"line\nquote\"", &"slash\\"]
	var empty_objects: Array[Resource] = []
	var corpus: Array = [null, false, true, "雪\n\"\\", &"named", 0, -1, Store.MAX_SAFE_INTEGER, -Store.MAX_SAFE_INTEGER, 0.0, -0.0, 0.12345678901234567, float(Store.MAX_SAFE_INTEGER), [], {}, typed, empty_objects, {&"a": [1, "雪"], "b": false}]
	var revision := 0
	for value: Variant in corpus:
		var payload := {"value": value, "tail": {"int": 7, "float": 7.0}}
		var context := {"label": &"plain", "list": [true, 0.5]}
		var saved := _pair(legacy, fast, payload, context, revision)
		check(saved.error == OK, "valid native corpus admitted")
		revision = int(saved.revision)
		var repeated := _pair(legacy, fast, payload, context, revision)
		check(repeated._timing_us.get("exact_input_noop", false) and repeated._timing_us.validate >= 0 and repeated._timing_us.normalize == 0, "exact repeat retains full admission and skips normalization")
		check(not legacy.last_timings_us.has("exact_input_noop"), "default Store keeps the original path")
		var reordered := {"tail": {"float": 7.0, "int": 7}, "value": value}
		check(_pair(legacy, fast, reordered, context, revision)._timing_us.get("exact_input_noop", false), "sorted exact input ignores dictionary insertion order")
	var stable: Array = _bytes(fast)
	for value: Variant in [NAN, INF, -INF, Store.MAX_SAFE_INTEGER + 1, Vector2.ZERO, self, Callable(self, "run"), PackedByteArray([1])]:
		check(_pair(legacy, fast, {"value": value}, {}, revision).error == ERR_INVALID_PARAMETER and _bytes(fast) == stable, "invalid native input refuses before cached JSON equality")
		check(_pair(legacy, fast, {}, {"value": value}, revision).error == ERR_INVALID_PARAMETER and _bytes(fast) == stable, "invalid context refuses before cached JSON equality")
	var seeded := _pair(legacy, fast, {"value": null}, {}, revision); revision = int(seeded.revision)
	stable = _bytes(fast)
	check(_pair(legacy, fast, {"value": NAN}, {}, revision).error == ERR_INVALID_PARAMETER and _bytes(fast) == stable, "NAN cannot serialize to a cached null and bypass admission")
	check(_pair(legacy, fast, {"value": null}, {}, revision - 1).error == ERR_BUSY and _bytes(fast) == stable, "exact input cannot bypass stale CAS")
	var cyclic := {}; cyclic["self"] = cyclic
	check(_pair(legacy, fast, cyclic, {}, revision).error == ERR_INVALID_PARAMETER, "cyclic graph fails admission before JSON encoding")
	cyclic.erase("self")
	var deep: Variant = "boundary"
	for index in 63: deep = {"next": deep}
	var boundary := _pair(legacy, fast, deep, {}, revision); revision = int(boundary.revision)
	check(boundary.error == OK and _pair(legacy, fast, deep, {}, revision)._timing_us.get("exact_input_noop", false), "full depth64 record retains cached no-op semantics")
	check(_pair(legacy, fast, {"too_deep": deep}, {}, revision).error == ERR_INVALID_PARAMETER, "depth65 input remains rejected")
	var shared := {"items": [1, 2]}
	var aliased := {"left": shared, "right": shared}
	var aliased_saved := _pair(legacy, fast, aliased, {}, revision); revision = int(aliased_saved.revision)
	shared.items[1] = 3
	var mutated := _pair(legacy, fast, aliased, {}, revision)
	check(mutated.revision == revision + 1 and not mutated._timing_us.get("exact_input_noop", false), "late caller/alias mutation takes the ordinary durable path")
	revision = int(mutated.revision)
	var returned := fast.load_session(); returned.session.payload.left.items[0] = 999
	check(fast.load_session().session.payload.left.items == [1.0, 3.0] and _pair(legacy, fast, aliased, {}, revision)._timing_us.get("exact_input_noop", false), "public reads cannot mutate the private normalized record or input proof")
	check(fast.commit_json_receipt("input_run", JSON.stringify(aliased), {}, revision).error == OK and fast._last_graph_input.is_empty(), "text API retains its independent normalized-input path")
	check(_pair(legacy, fast, aliased, {}, revision).revision == revision and _pair(legacy, fast, aliased, {}, revision)._timing_us.get("exact_input_noop", false), "validated graph can prime a cold no-op proof without changing bytes")
	var large := {"text": "x".repeat(Store.MAX_BYTES / 4 + 32)}
	var large_saved := _pair(legacy, fast, large, {}, revision)
	check(large_saved.error == OK and fast._last_graph_input.is_empty(), "bounded cache eligibility never lowers the supported durable payload size")
	revision = int(large_saved.revision)
	check(_pair(legacy, fast, large, {}, revision).revision == revision and fast._last_graph_input.is_empty(), "large valid no-op retains ordinary normalization and byte preservation")
	_check_disk_binding()
	print("SESSION INPUT CACHE: %s (%d failures; %d parity comparisons)" % ["PASS" if failures == 0 else "FAIL", failures, comparisons])
	return failures
func _check_disk_binding() -> void:
	var fast := Store.new("binding_profile", ROOT + "binding", "binding", true)
	check(fast.commit_receipt("binding_run", {"v": 1}, {}, 0).revision == 1 and fast.commit_receipt("binding_run", {"v": 2}, {}, 1).revision == 2, "disk-binding fixture primes both generations")
	var older := FileAccess.get_file_as_string(fast._path(1))
	var stable := _bytes(fast)
	_write(fast._path(1), older.replace('"v":1', '"v":9'))
	var damaged := _bytes(fast)
	check(fast.commit_receipt("binding_run", {"v": 2}, {}, 2).error == ERR_FILE_CORRUPT and _bytes(fast) == damaged, "cached latest input still validates corruption in the older generation")
	_write(fast._path(1), older)
	check(_bytes(fast) == stable and fast.commit_receipt("binding_run", {"v": 2}, {}, 2)._timing_us.get("exact_input_noop", false), "restored exact disk record permits the bound proof again")
	var external := Store.new("binding_profile", ROOT + "binding", "binding")
	check(external.commit_receipt("binding_run", {"v": 2}, {"external": true}, 2).revision == 3, "external context edit advances disk")
	stable = _bytes(fast)
	check(fast.commit_receipt("binding_run", {"v": 2}, {}, 2).error == ERR_BUSY and _bytes(fast) == stable, "fresh disk revision invalidates cached input before CAS")
	var continued := fast.commit_receipt("binding_run", {"v": 2}, {}, 3)
	check(continued.revision == 4 and not continued._timing_us.get("exact_input_noop", false), "same payload with changed disk context uses fresh normalization and replacement")
	check(external.retire("binding_run", 4).revision == 5, "external retirement is durable")
	stable = _bytes(fast)
	check(fast.commit_receipt("binding_run", {"v": 2}, {}, 4).error == ERR_BUSY and _bytes(fast) == stable, "stale cache cannot resurrect an externally retired record")
