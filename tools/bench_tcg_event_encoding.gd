extends Node
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
func expanded(row: Array) -> Dictionary:
	var out := {}
	for index in Codec.EVENT_FIELDS.size():
		var key: String = Codec.EVENT_FIELDS[index]
		if index in [0, 1, 3, 4, 8, 12, 14, 15]: out[key] = {"i": row[index]}
		elif index in [2, 6, 10, 13]: out[key] = {"n": row[index]}
		else: out[key] = row[index]
	return out
func _ready() -> void:
	var root := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()
func run() -> void:
	var events: Array[CombatEvent] = []
	var card := TCGCardInstance.create_from_definition(CardDatabase.get_card(&"tf_scraphopper"), true)
	for index in 1137:
		var event := CombatEvent.new()
		event.seq = index
		event.kind = &"attack"
		event.actor_id = &"tf_scraphopper"
		event.amount = index % 10
		event.data = {"damage": index % 10, "dodged": index % 3 == 0, "creature": card, "nested": [{true: index}, [1, 2, 3]]}
		events.append(event)
	var generic_times := []
	var direct_times := []
	var okay := true
	for iteration in 5:
		var generic := Codec.new()
		var direct := Codec.new()
		var expected := []
		var actual := []
		var start := Time.get_ticks_usec()
		for event: CombatEvent in events: expected.append(generic._fields(event, Codec.EVENT_FIELDS))
		generic_times.append(Time.get_ticks_usec() - start)
		start = Time.get_ticks_usec()
		for event: CombatEvent in events: actual.append(direct._event_row(event))
		direct_times.append(Time.get_ticks_usec() - start)
		okay = okay and JSON.stringify(expected, "", true, true) == JSON.stringify(actual.map(expanded), "", true, true) and generic._values == direct._values
	var near_limit := Codec.new()
	var generic_limit := Codec.new()
	near_limit._values = Codec.MAX_VALUES - 10
	generic_limit._values = Codec.MAX_VALUES - 10
	near_limit._event_row(events[0])
	generic_limit._fields(events[0], Codec.EVENT_FIELDS)
	okay = okay and not near_limit._error.is_empty() and near_limit._values == generic_limit._values
	# A subsequent mutable overflow payload is observed; no prefix is cached.
	events[0].data.nested[0][true] = 999
	var changed := Codec.new()
	var changed_generic := Codec.new()
	okay = okay and JSON.stringify(expanded(changed._event_row(events[0])), "", true, true) == JSON.stringify(changed_generic._fields(events[0], Codec.EVENT_FIELDS), "", true, true)
	print("EVENT ENCODING generic_usec=", generic_times, " direct_usec=", direct_times)
	print("TCG EVENT ENCODING: ", "PASS" if okay else "FAIL")
	AudioMgr.request_quit(0 if okay else 1)
