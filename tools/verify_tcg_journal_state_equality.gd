extends Node
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
const Journal = preload("res://icons_tcg/scripts/persistence/tcg_command_journal.gd")
var failures := 0
func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func equivalent(journal: RefCounted, original: Dictionary, changed: Dictionary, expected: bool, label: String) -> void:
	var native: bool = journal.matches_state(changed)
	var digest: bool = Journal.state_digest(original) == Journal.state_digest(changed)
	check(label, native == expected and native == digest)
func _ready() -> void:
	var root := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()
func run() -> void:
	var factory := preload("res://tools/verify_tcg_match_checkpoint.gd").new()
	var manager: TCGMatchManager = factory.fixture()
	factory.free()
	manager.turn_time_limit = 30.0
	manager._turn_time_left = 1.234567890123451
	manager._turn_timing_active = true
	var state: Dictionary = Codec.new().snapshot(manager).state
	var journal := Journal.new()
	check("baseline accepted", journal.begin_from_state(state).ok)
	equivalent(journal, state, state, true, "same immutable state matches")
	var changed: Dictionary = JSON.parse_string(JSON.stringify(state, "", true, true))
	equivalent(journal, state, changed, true, "JSON int-float metadata representation matches")
	changed.manager._turn_time_left.f = 1.234567890123454
	equivalent(journal, state, changed, false, "close nested floats remain distinct")
	changed = state.duplicate(true)
	changed.manager._turn_timing_active = 1
	equivalent(journal, state, changed, false, "boolean is not an integer")
	changed = state.duplicate(true)
	changed.manager.current_turn.i = int(changed.manager.current_turn.i)
	equivalent(journal, state, changed, false, "tagged integer string type remains exact")
	changed = state.duplicate(true)
	changed.rng.state = "-1"
	equivalent(journal, state, changed, false, "full 64-bit RNG string compared")
	changed = state.duplicate(true)
	changed.cards.reverse()
	equivalent(journal, state, changed, false, "card array order remains significant")
	changed = state.duplicate(true)
	changed.events[0][Codec.EVENT_TIME_INDEX] = "99999999"
	equivalent(journal, state, changed, true, "only observational event time ignored")
	changed.events[0][0] = "999"
	equivalent(journal, state, changed, false, "event sequence is still authoritative")
	changed = state.duplicate(true)
	changed.extra = true
	equivalent(journal, state, changed, false, "extra field rejected by continuity comparison")
	changed = state.duplicate(true)
	changed.erase("rng")
	equivalent(journal, state, changed, false, "missing field rejected by continuity comparison")
	changed = state.duplicate(true)
	changed.events = [7]
	check("malformed event container cannot match", not journal.matches_state(changed))
	var before := JSON.stringify(state, "", true, true)
	journal.matches_state(state)
	check("normalization never mutates caller state", JSON.stringify(state, "", true, true) == before)
	var deep := {"leaf": 1}
	for index in 40: deep = {"next": deep}
	manager.event_recorder.events[-1].data["deep_fixture"] = deep
	var deep_state: Dictionary = Codec.new().snapshot(manager).state
	check("deep codec-valid after-image admitted", journal.begin_from_state(deep_state).ok)
	equivalent(journal, deep_state, Codec.new().snapshot(manager).state, true, "deep identical state safely matches")
	var leaf: Dictionary = deep
	while leaf.has("next"): leaf = leaf.next
	leaf.leaf = 2
	equivalent(journal, deep_state, Codec.new().snapshot(manager).state, false, "deep differing leaf cannot hit native recursion false-positive")
	check("large integer cannot equal rounded floating value", not Journal._exact_state_equal({"f": 9007199254740993}, {"f": 9007199254740992.0}))
	check("safe integral float matches exact integer", Journal._exact_state_equal({"f": 42}, {"f": 42.0}))
	var cyclic := {}
	cyclic.self = cyclic
	check("cyclic plain copy fails closed", Journal._plain(cyclic) == null)
	cyclic.erase("self")
	var saved_tape: Dictionary = journal.export_journal().payload
	var cyclic_payload: Dictionary = saved_tape.duplicate()
	cyclic_payload.base = cyclic_payload
	check("cyclic replay fails before engine serialization", not journal.replay(cyclic_payload).ok)
	cyclic_payload.erase("base")
	journal.close()
	check("closed journal cannot claim continuity", not journal.matches_state(state))
	manager.free()
	print("TCG JOURNAL STATE EQUALITY: ", "PASS" if failures == 0 else "FAIL")
	AudioMgr.request_quit(0 if failures == 0 else 1)
