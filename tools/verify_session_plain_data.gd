extends Node
const Store = preload("res://shared/persistence/active_session_store.gd")
const MAX_DEPTH = Store.MAX_DEPTH
const MAX_SAFE_INTEGER = Store.MAX_SAFE_INTEGER
var failures := 0
var checks := 0
func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
func chain(depth: int, leaf: Variant) -> Variant:
	var result: Variant = leaf
	for index in depth: result = [result] if index % 2 else {"next": result}
	return result
func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		AudioMgr.request_quit(2); return
	run.call_deferred()
func run() -> void:
	var corpus: Array = [null, true, false, "text 雪 \\\"", &"name", 0, 1, -1, MAX_SAFE_INTEGER, -MAX_SAFE_INTEGER, MAX_SAFE_INTEGER + 1, -MAX_SAFE_INTEGER - 1, 0.0, -0.0, 0.12345678901234567, float(MAX_SAFE_INTEGER), float(MAX_SAFE_INTEGER) + 1.0, INF, -INF, NAN, [], {}, [1, true, "text"], {"one": [1, null, false], &"two": &"value"}, {7: "bad key"}, PackedStringArray(["not plain"]), PackedByteArray([1]), Vector2.ZERO, self, Callable(self, "run"), self.ready, RID()]
	for value: Variant in corpus:
		for initial_depth in [-1, 0, 1, 15, 16, 63, 64, 65]:
			check(Store._plain_depth(value, initial_depth) == legacy_depth(value, initial_depth), "scalar/mixed type/depth parity %s/%d" % [type_string(typeof(value)), initial_depth])
	for depth in [0, 1, 15, 16, 17, 62, 63, 64, 65]:
		for leaf: Variant in ["leaf", [], {}, MAX_SAFE_INTEGER, MAX_SAFE_INTEGER + 1, self]:
			var value: Variant = chain(depth, leaf)
			var actual := Store._plain_depth(value)
			check(actual == legacy_depth(value), "mixed container depth/type parity %d" % depth)
			if leaf is String: check(actual == (depth if depth <= MAX_DEPTH else -1), "explicit scalar leaf boundary %d" % depth)
	check(Store._plain_depth({"empty": []}, 63) == 64 and Store._plain_depth({"scalar": 1}, 63) == 64, "empty-container and scalar children count at full depth64")
	check(Store._plain_depth({"empty": []}, 64) == -1 and Store._plain_depth({"scalar": 1}, 64) == -1, "nonempty depth64 parent cannot hide depth65 child")
	var aliased := {"branch": ["leaf"]}
	check(Store._plain_depth([aliased, {"nested": aliased}]) == legacy_depth([aliased, {"nested": aliased}]), "shared aliases are visited at every actual depth")
	var cyclic := {}; cyclic["self"] = cyclic
	check(Store._plain_depth(cyclic) == -1 and legacy_depth(cyclic) == -1, "cyclic dictionary fails before copying")
	cyclic.erase("self")
	var cycle_array := []; cycle_array.append(cycle_array)
	check(Store._plain_depth(cycle_array) == -1 and legacy_depth(cycle_array) == -1, "cyclic array fails before copying")
	cycle_array.clear()
	for depth in [15, 16, 17, 63]:
		var input := {"branch": chain(depth - 1, "original")}
		var copied := Store.copy_plain(input)
		check(copied.ok and copied.maximum_depth == depth and Store.plain_equal(copied.value, input), "full detached copy depth %d" % depth)
		input["branch"] = "changed input"
		check(copied.value.branch is Array or copied.value.branch is Dictionary, "copy isolates caller mutation depth %d" % depth)
	var path := OS.get_environment("TCG_PLAIN_BENCH_INPUT")
	if not path.is_empty():
		var value: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		check(value is Dictionary, "actual checkpoint benchmark parses")
		var before := JSON.stringify(value, "", true, true)
		var legacy_us: Array = []; var current_us: Array = []
		for index in 7:
			var started := Time.get_ticks_usec(); var old_depth := legacy_depth(value); legacy_us.append(Time.get_ticks_usec() - started)
			started = Time.get_ticks_usec(); var new_depth := Store._plain_depth(value); current_us.append(Time.get_ticks_usec() - started)
			check(old_depth == new_depth and new_depth > 0, "actual checkpoint maximum depth parity")
		check(JSON.stringify(value, "", true, true) == before, "validation never changes actual checkpoint data")
		print("SESSION PLAIN VALIDATION BENCH: ", JSON.stringify({"bytes": before.to_utf8_buffer().size(), "legacy_us": legacy_us, "current_us": current_us}))
	print("SESSION PLAIN DATA: %d checks; %d failures" % [checks, failures])
	print("SESSION PLAIN DATA: " + ("PASS" if failures == 0 else "FAIL"))
	AudioMgr.request_quit(0 if failures == 0 else 1)

# Original recursive implementation retained as an independent traversal oracle.
static func legacy_depth(value: Variant, depth: int = 0) -> int:
	if depth < 0 or depth > MAX_DEPTH: return -1
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_STRING, TYPE_STRING_NAME: return depth
		TYPE_INT: return depth if value >= -MAX_SAFE_INTEGER and value <= MAX_SAFE_INTEGER else -1
		TYPE_FLOAT: return depth if is_finite(value) and absf(value) <= MAX_SAFE_INTEGER else -1
		TYPE_ARRAY:
			var maximum := depth
			for entry: Variant in value:
				var child := legacy_depth(entry, depth + 1)
				if child < 0: return -1
				maximum = maxi(maximum, child)
			return maximum
		TYPE_DICTIONARY:
			var maximum := depth
			for key: Variant in value:
				if not (key is String or key is StringName): return -1
				var child := legacy_depth(value[key], depth + 1)
				if child < 0: return -1
				maximum = maxi(maximum, child)
			return maximum
	return -1
