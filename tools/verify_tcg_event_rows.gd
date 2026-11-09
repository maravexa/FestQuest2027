extends Node
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
const Journal = preload("res://icons_tcg/scripts/persistence/tcg_command_journal.gd")
var failures := 0
func check(label: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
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
	var event: CombatEvent = manager.event_recorder.events[-1]
	event.t_ms = -9223372036854775807 - 1
	event.amount = 9223372036854775807
	event.kind = &"row_probe"
	event.keyword = &"probe_keyword"
	var orphan := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"tf_scraphopper"), true)
	event.data = {"references": [orphan, orphan], "nested": {true: [1, "x"], 7: {"value": 4}}}
	var codec := Codec.new()
	var state: Dictionary = codec.snapshot(manager).state
	check("explicit codec3 event schema1", state.version == 3 and state.event_schema == 1)
	check("exact signed64 strings", state.events[-1][1] == "-9223372036854775808" and state.events[-1][14] == "9223372036854775807")
	var loaded: Dictionary = codec.restore(JSON.parse_string(JSON.stringify(state, "", true, true)))
	check("full JSON restore", loaded.ok)
	if loaded.ok:
		var restored: TCGMatchManager = loaded.manager
		var actual: CombatEvent = restored.event_recorder.events[-1]
		var scalar_parity := true
		for field: String in Codec.EVENT_FIELDS.slice(0, 16):
			scalar_parity = scalar_parity and actual.get(field) == event.get(field) and typeof(actual.get(field)) == typeof(event.get(field))
		check("all scalar types and values roundtrip", scalar_parity)
		check("event-only card reference and alias restored", actual.data.references[0] is TCGCardInstance and actual.data.references[0] == actual.data.references[1] and actual.data.references[0].definition.id == orphan.definition.id)
		check("nested typed keys roundtrip", actual.data.nested.has(true) and actual.data.nested.has(7) and actual.data.nested[7].value == 4)
		restored.free()
	var prior := JSON.stringify(state, "", true, true)
	event.amount = 11
	event.data.nested[7].value = 9
	var changed: Dictionary = codec.snapshot(manager).state
	check("old scalar and nested mutation captured without count change", changed.events.size() == state.events.size() and changed.events[-1][14] == "11" and Journal.state_digest(changed) != Journal.state_digest(state))
	check("previous capture detached", JSON.stringify(state, "", true, true) == prior)
	for mode in ["old", "future", "width", "type", "leading_zero", "overflow", "data", "sequence"]:
		var bad: Dictionary = Journal._plain(state)
		match mode:
			"old": bad.version = 2
			"future": bad.event_schema = 2
			"width": bad.events[-1].pop_back()
			"type": bad.events[-1][1] = 5
			"leading_zero": bad.events[-1][14] = "01"
			"overflow": bad.events[-1][14] = "9223372036854775808"
			"data": bad.events[-1][16] = {"a": []}
			"sequence": bad.events[-1][0] = "999"
		check("reject malformed " + mode, not Codec.new().restore(bad).ok)
	var encoder := Codec.new()
	var decoder := Codec.new()
	var scalar := CombatEvent.new()
	scalar.data = {"nested": [1, true, {"x": 2}]}
	var row := encoder._event_row(scalar)
	decoder._restore_event_row(row)
	check("decode structural budget parity", encoder._values == decoder._values and decoder._error.is_empty())
	var old: Dictionary = Journal._plain(state)
	old.version = 2
	var file := FileAccess.open("user://codec2-preserved.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(old, "", true, true))
	file.close()
	var bytes := FileAccess.get_file_as_bytes("user://codec2-preserved.json")
	check("legacy rejection preserves stored bytes", not Codec.new().restore(JSON.parse_string(bytes.get_string_from_utf8())).ok and bytes == FileAccess.get_file_as_bytes("user://codec2-preserved.json"))
	manager.free()
	print("TCG EVENT ROW CONTRACT: ", "PASS" if failures == 0 else "FAIL")
	AudioMgr.request_quit(0 if failures == 0 else 1)
