extends Node
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
const Journal = preload("res://icons_tcg/scripts/persistence/tcg_command_journal.gd")
func legacy_event(codec: RefCounted, event: CombatEvent) -> Dictionary:
	codec._values += 16
	var data: Variant = codec._encode(event.data)
	return {"seq": {"i": str(event.seq)}, "t_ms": {"i": str(event.t_ms)}, "kind": {"n": str(event.kind)}, "turn": {"i": str(event.turn)}, "phase": {"i": str(event.phase)}, "actor": event.actor, "actor_id": {"n": str(event.actor_id)}, "actor_sq": event.actor_sq, "actor_side": {"i": str(event.actor_side)}, "target": event.target, "target_id": {"n": str(event.target_id)}, "target_sq": event.target_sq, "target_side": {"i": str(event.target_side)}, "keyword": {"n": str(event.keyword)}, "amount": {"i": str(event.amount)}, "element": {"i": str(event.element)}, "data": data}
func expanded(row: Array) -> Dictionary:
	var out := {}
	for index in Codec.EVENT_FIELDS.size():
		var key: String = Codec.EVENT_FIELDS[index]
		if index in [0, 1, 3, 4, 8, 12, 14, 15]: out[key] = {"i": row[index]}
		elif index in [2, 6, 10, 13]: out[key] = {"n": row[index]}
		else: out[key] = row[index]
	return out
func normalize_tagged(state: Dictionary) -> Dictionary:
	var result := state.duplicate()
	var rows := []
	for row: Dictionary in state.events:
		var copy := row.duplicate()
		copy.t_ms = {"i": "0"}
		rows.append(copy)
	result.events = rows
	return result
func normalize_rows(state: Dictionary) -> Dictionary:
	var result := state.duplicate()
	var rows := []
	for row: Array in state.events:
		var copy := row.duplicate()
		copy[1] = "0"
		rows.append(copy)
	result.events = rows
	return result
func _ready() -> void:
	var root := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()
func run() -> void:
	var source := preload("res://tools/verify_tcg_match_checkpoint.gd").new()
	var manager: TCGMatchManager = source.fixture()
	source.free()
	var body: TCGCardInstance = manager.board_state.player_front_row[2]
	while manager.event_recorder.events.size() < 1137:
		var event := CombatEvent.new()
		event.seq = manager.event_recorder.events.size()
		event.kind = &"attack"
		event.actor = "Scraphopper"
		event.actor_id = body.definition.id
		event.turn = event.seq / 20
		event.amount = event.seq % 10
		event.data = {"damage": event.amount, "dodged": false, "creature": body, "nested": [{true: event.seq}, [1, 2, 3]]}
		manager.event_recorder.events.append(event)
	var codec := Codec.new()
	var start := Time.get_ticks_usec()
	var snapshot: Dictionary = codec.snapshot(manager)
	print("ROWS FULL CURRENT SNAPSHOT usec=", Time.get_ticks_usec() - start)
	if not snapshot.ok:
		print("ROWS FAIL ", snapshot.error)
		AudioMgr.request_quit(1)
		return
	var times := {"tagged_encode": [], "row_encode": [], "tagged_copy": [], "row_copy": [], "tagged_normalize_hash": [], "row_normalize_hash": [], "tagged_bytes": 0, "row_bytes": 0}
	var okay := true
	for iteration in 4:
		codec._values = 0
		var old_events := []
		start = Time.get_ticks_usec()
		for event: CombatEvent in manager.event_recorder.events: old_events.append(legacy_event(codec, event))
		times.tagged_encode.append(Time.get_ticks_usec() - start)
		var values: int = codec._values
		codec._values = 0
		var rows := []
		start = Time.get_ticks_usec()
		for event: CombatEvent in manager.event_recorder.events: rows.append(codec._event_row(event))
		times.row_encode.append(Time.get_ticks_usec() - start)
		okay = okay and codec._values == values
		for index in rows.size(): okay = okay and JSON.stringify(expanded(rows[index]), "", true, true) == JSON.stringify(old_events[index], "", true, true)
		var old_state: Dictionary = snapshot.state.duplicate()
		old_state.events = old_events
		var new_state: Dictionary = snapshot.state.duplicate()
		new_state.events = rows
		start = Time.get_ticks_usec()
		Journal._plain(old_state)
		times.tagged_copy.append(Time.get_ticks_usec() - start)
		start = Time.get_ticks_usec()
		Journal._plain(new_state)
		times.row_copy.append(Time.get_ticks_usec() - start)
		start = Time.get_ticks_usec()
		JSON.stringify(Journal._plain(normalize_tagged(old_state)), "", true, true).sha256_text()
		times.tagged_normalize_hash.append(Time.get_ticks_usec() - start)
		start = Time.get_ticks_usec()
		JSON.stringify(Journal._plain(normalize_rows(new_state)), "", true, true).sha256_text()
		times.row_normalize_hash.append(Time.get_ticks_usec() - start)
		times.tagged_bytes = JSON.stringify(old_state, "", true, true).to_utf8_buffer().size()
		times.row_bytes = JSON.stringify(new_state, "", true, true).to_utf8_buffer().size()
	print("ROWS PHASE COSTS ", JSON.stringify(times))
	manager.free()
	print("TCG EVENT ROWS: ", "PASS" if okay else "FAIL")
	AudioMgr.request_quit(0 if okay else 1)
