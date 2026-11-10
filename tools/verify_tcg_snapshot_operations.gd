extends Node
## Independent parity oracle: the generic helpers stay unchanged by the fast path.
const Journal = preload("res://icons_tcg/scripts/persistence/tcg_command_journal.gd")
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
var checks := 0
var failures := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func fixture() -> Dictionary:
	return {"version": Codec.VERSION, "event_schema": Codec.EVENT_SCHEMA,
		"events": [["0", "123", "attack", "2", "1", "Actor", "actor_id", "e2", "1", "Target", "target_id", "b4", "0", "BURN", "7", "3", {"d": []}]]}

func clone(state: Dictionary) -> Dictionary:
	return Journal._plain(state)

func same_value(left: Variant, right: Variant) -> bool:
	if left == null or right == null: return left == null and right == null
	return Journal._exact_state_equal(left, right)

func copy_parity(state: Dictionary, label: String) -> void:
	for normalize: bool in [false, true]:
		var expected: Variant = Journal._plain(Journal._observational_state(state) if normalize else state)
		var actual: Variant = Journal._plain_snapshot(state, normalize)
		check(same_value(actual, expected), label + (" normalized copy" if normalize else " exact copy"))

func compare_parity(left: Dictionary, right: Dictionary, expected: bool, label: String) -> void:
	var generic: bool = Journal._exact_state_equal(Journal._observational_state(left), Journal._observational_state(right))
	check(generic == expected, label + " generic oracle")
	check(Journal._exact_snapshot_equal(left, right) == generic and Journal._exact_snapshot_equal(right, left) == generic, label + " specialized parity both directions")
	for pair: Array in [[left, right], [right, left]]:
		var fused: Variant = Journal._matching_snapshot(pair[0], pair[1])
		var canonical_expected: Variant = Journal._plain(Journal._observational_state(pair[0])) if generic else null
		check(same_value(fused, canonical_expected), label + " fused comparison/canonical-copy parity")

func malformed(state: Dictionary, label: String) -> void:
	check(not Journal._exact_snapshot_equal(state, state), label + " comparison fails closed")
	check(Journal._plain_snapshot(state) == null and Journal._plain_snapshot(state, true) == null, label + " copy fails closed")
	check(Journal._matching_snapshot(state, state) == null, label + " fused traversal fails closed")

func chain(depth: int, leaf: Variant) -> Variant:
	var result: Variant = leaf
	for _index in depth: result = {"next": result}
	return result

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()

func run() -> void:
	var state := fixture()
	copy_parity(state, "minimal valid snapshot")
	compare_parity(state, clone(state), true, "identical rows")
	for column in Codec.EVENT_DATA_INDEX:
		var changed := clone(state)
		changed.events[0][column] += "_changed"
		compare_parity(state, changed, column == Codec.EVENT_TIME_INDEX, "prefix value %d" % column)
		copy_parity(changed, "prefix value %d" % column)
		for invalid: Variant in [null, true, 1, 1.25, &"name", [], {"nested": 1}, self]:
			changed = clone(state)
			changed.events[0][column] = invalid
			malformed(changed, "prefix type %d/%s" % [column, type_string(typeof(invalid))])
	for column: int in Codec.EVENT_INTEGER_INDICES:
		for exact: String in ["-9223372036854775808", "9223372036854775807"]:
			var changed := clone(state)
			changed.events[0][column] = exact
			copy_parity(changed, "signed64 string %d" % column)
	var rows := clone(state)
	var second: Array = Journal._plain(state.events[0])
	second[0] = "1"
	rows.events.append(second)
	var reordered := clone(rows)
	reordered.events.reverse()
	compare_parity(rows, reordered, false, "row ordering")
	var shorter := clone(rows)
	shorter.events.pop_back()
	compare_parity(rows, shorter, false, "row count")
	for width in [0, Codec.EVENT_FIELDS.size() - 1, Codec.EVENT_FIELDS.size() + 1]:
		var invalid := clone(state)
		invalid.events[0].resize(width)
		malformed(invalid, "row width %d" % width)
	var invalid_row := clone(state)
	invalid_row.events = [7]
	malformed(invalid_row, "non-array row")
	for header: String in ["version", "event_schema"]:
		for invalid: Variant in [null, true, "1", 99, 1.25]:
			var changed := clone(state)
			changed[header] = invalid
			malformed(changed, "invalid header " + header)
		var missing := clone(state)
		missing.erase(header)
		malformed(missing, "missing header " + header)
	var json_numbers := clone(state)
	json_numbers.version = float(Codec.VERSION)
	json_numbers.event_schema = float(Codec.EVENT_SCHEMA)
	compare_parity(state, json_numbers, true, "JSON numeric header equivalence")
	copy_parity(json_numbers, "JSON numeric header equivalence")
	var absent := clone(state)
	absent.erase("events")
	malformed(absent, "missing events")
	absent = clone(state)
	absent.events = {}
	malformed(absent, "non-array events")
	var overflow := clone(state)
	overflow.events[0][Codec.EVENT_DATA_INDEX] = {"d": [["flag", true], ["precise", {"f": 1.234567890123451}], ["card", {"r": 0}], ["events", {"a": [{"i": "4"}]}]]}
	copy_parity(overflow, "tagged overflow and nested events key")
	var altered := clone(overflow)
	altered.events[0][Codec.EVENT_DATA_INDEX].d[0][1] = 1
	compare_parity(overflow, altered, false, "overflow bool differs from int")
	altered = clone(overflow)
	altered.events[0][Codec.EVENT_DATA_INDEX].d[1][1].f = 1.234567890123454
	compare_parity(overflow, altered, false, "overflow near floats")
	altered = clone(overflow)
	altered.events[0][Codec.EVENT_DATA_INDEX].d[2][1].r = 1
	compare_parity(overflow, altered, false, "overflow card identity")
	altered = clone(overflow)
	altered.events[0][Codec.EVENT_DATA_INDEX].d.reverse()
	compare_parity(overflow, altered, false, "tagged dictionary pair ordering")
	altered = clone(overflow)
	altered.events[0][Codec.EVENT_DATA_INDEX].d[2][1].r = 0.0
	compare_parity(overflow, altered, true, "safe integral overflow equivalence")
	copy_parity(altered, "safe integral overflow canonicalization")
	var deep := clone(state)
	deep.events[0][Codec.EVENT_DATA_INDEX] = chain(40, {"f": 1.234567890123451})
	copy_parity(deep, "deep overflow")
	var deep_changed := clone(deep)
	var cursor: Dictionary = deep_changed.events[0][Codec.EVENT_DATA_INDEX]
	for _index in 40: cursor = cursor.next
	cursor.f = 1.234567890123454
	compare_parity(deep, deep_changed, false, "deep changed leaf")
	# Depth is root=0, events=1, row=2, overflow=3, with scalar leaf at 256.
	var boundary := fixture()
	boundary.events[0][Codec.EVENT_DATA_INDEX] = chain(253, "last")
	var generic_boundary: Variant = Journal._plain(boundary)
	check(generic_boundary is Dictionary and Journal._plain_snapshot(boundary) is Dictionary and same_value(generic_boundary, Journal._plain_snapshot(boundary)), "exact depth256 copy boundary")
	boundary.events[0][Codec.EVENT_DATA_INDEX] = chain(254, "over")
	check(Journal._plain(boundary) == null and Journal._plain_snapshot(boundary) == null, "depth257 copy rejected")
	var limit: int = Codec.MAX_VALUES * 8
	# Tiny fixture has exactly23 values. Shared status exercises the limit without huge allocation.
	for remaining in [23, 22, 6, 1, 0]:
		var generic_status := [true, limit - remaining]
		var fast_status := [true, limit - remaining]
		var generic: Variant = Journal._plain_value(state, 0, generic_status)
		var specialized: Variant = Journal._plain_snapshot_with_status(state, false, fast_status)
		check(generic_status == fast_status and same_value(generic if generic_status[0] else null, specialized), "exact node budget remaining%d" % remaining)
		var fused_status := [true, limit - remaining]
		var fused: Variant = Journal._matching_snapshot_with_status(state, state, fused_status)
		check(fused_status == generic_status and same_value(fused, Journal._plain(Journal._observational_state(state)) if generic_status[0] else null), "fused shared node budget remaining%d" % remaining)
		check(bool(fast_status[0]) == (remaining == 23), "node budget acceptance remaining%d" % remaining)
	var invalid_status := [false, 0]
	check(Journal._plain_snapshot_with_status(state, false, invalid_status) == null and invalid_status == [false, 0], "pre-failed copy budget stays failed")
	var output: Dictionary = Journal._plain_snapshot(overflow)
	output.events[0][5] = "changed output"
	output.events[0][Codec.EVENT_DATA_INDEX].d[1][1].f = 9.0
	check(overflow.events[0][5] == "Actor" and overflow.events[0][Codec.EVENT_DATA_INDEX].d[1][1].f == 1.234567890123451, "returned snapshot owns rows and deep overflow")
	overflow.events[0][Codec.EVENT_DATA_INDEX].d[0][1] = false
	check(output.events[0][Codec.EVENT_DATA_INDEX].d[0][1] == true, "caller mutation cannot alter an exported copy")
	var before: Dictionary = Journal._plain(deep)
	Journal._exact_snapshot_equal(deep, deep_changed)
	Journal._plain_snapshot(deep, true)
	check(Journal._exact_state_equal(before, deep), "comparison and normalization never mutate source history")
	var cyclic := {}
	cyclic.self = cyclic
	var cyclic_state := fixture()
	cyclic_state.events[0][Codec.EVENT_DATA_INDEX] = cyclic
	check(Journal._plain_snapshot(cyclic_state) == null and not Journal._exact_snapshot_equal(cyclic_state, cyclic_state) and Journal._matching_snapshot(cyclic_state, cyclic_state) == null, "cyclic overflow fails closed")
	cyclic.erase("self")
	# One real engine snapshot exercises graph/card/RNG fields beyond the small row fixture.
	var factory := preload("res://tools/verify_tcg_match_checkpoint.gd").new()
	var manager: TCGMatchManager = factory.fixture()
	factory.free()
	var captured: Dictionary = Codec.new().snapshot(manager)
	check(captured.get("ok", false), "actual authoritative snapshot available")
	if captured.get("ok", false):
		var actual: Dictionary = captured.state
		copy_parity(actual, "actual engine graph")
		compare_parity(actual, clone(actual), true, "actual graph equality")
		var changed := clone(actual)
		changed.cards.reverse()
		compare_parity(actual, changed, false, "actual card graph ordering")
		changed = clone(actual)
		changed.rng.state = "-1"
		compare_parity(actual, changed, false, "actual exact RNG identity")
		var generic_digest := JSON.stringify(Journal._plain(Journal._observational_state(actual)), "", true, true).sha256_text()
		check(Journal.state_digest(actual) == generic_digest, "durable digest remains byte-identical to generic canonicalization")
		var first_input: Dictionary = Codec.new().snapshot(manager).state
		first_input.events[0][Codec.EVENT_DATA_INDEX].d.append(["normalization", {"a": [{"f": 42.0}, {"f": -0.0}, {"f": 1.234567890123451}, {"i": "9223372036854775807"}]}])
		var second_input: Dictionary = Journal._plain(first_input)
		second_input.events[0][Codec.EVENT_TIME_INDEX] = "changed observational time"
		var first_before := JSON.stringify(first_input, "", true, true)
		var second_before := JSON.stringify(second_input, "", true, true)
		var fused: Dictionary = Journal._matching_snapshot(first_input, second_input)
		check(JSON.stringify(fused, "", true, true) == JSON.stringify(Journal._plain(Journal._observational_state(first_input)), "", true, true), "fused exact floats/signed64 retain generic canonical bytes")
		fused.events[0][Codec.EVENT_DATA_INDEX].d[-1][1].a[0].f = 999
		check(JSON.stringify(first_input, "", true, true) == first_before and JSON.stringify(second_input, "", true, true) == second_before, "fused output owns nested data independently of both inputs")
		var fused_boundary := fixture()
		fused_boundary.events[0][Codec.EVENT_DATA_INDEX] = chain(253, 42.0)
		check(Journal._matching_snapshot(fused_boundary, fused_boundary) is Dictionary, "fused traversal accepts exact depth256")
		fused_boundary = fixture()
		fused_boundary.events[0][Codec.EVENT_DATA_INDEX] = chain(254, 42.0)
		check(Journal._matching_snapshot(fused_boundary, fused_boundary) == null, "fused traversal rejects depth257")
	manager.free()
	print("TCG SNAPSHOT OPERATIONS CHECKS: %d; FAILURES: %d" % [checks, failures])
	print("TCG SNAPSHOT OPERATIONS: " + ("PASS" if failures == 0 else "FAIL"))
	AudioMgr.request_quit(0 if failures == 0 else 1)
