extends Node
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
const Journal = preload("res://icons_tcg/scripts/persistence/tcg_command_journal.gd")
func _ready() -> void:
	var root := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()
func report(label: String, values: Array) -> void:
	var total := 0
	for value: int in values: total += value
	var sorted := values.duplicate()
	sorted.sort()
	print(label, " mean_us=", total / values.size(), " max_us=", sorted[-1], " p95_us=", sorted[int(ceil(sorted.size() * 0.95)) - 1], " samples=", values)
func run() -> void:
	var source := preload("res://tools/verify_tcg_match_checkpoint.gd").new()
	var manager: TCGMatchManager = source.fixture()
	source.free()
	var actor: TCGCardInstance = manager.board_state.player_front_row[2]
	actor.mesmerized_by = null
	var journal := Journal.new()
	var start := Time.get_ticks_usec()
	var begun: Dictionary = journal.begin(manager)
	print("JOURNAL BEGIN usec=", Time.get_ticks_usec() - start)
	if not begun.ok:
		print("BENCH FAIL ", begun)
		AudioMgr.request_quit(1)
		return
	var prepare := []
	var captures := []
	var exports := []
	for index in 32:
		start = Time.get_ticks_usec()
		var snapshot: Dictionary = Codec.new().snapshot(manager)
		Journal.state_digest(snapshot.state)
		prepare.append(Time.get_ticks_usec() - start)
		var stance := Constants.Stance.ATTACK if actor.stance == Constants.Stance.DEFENSE else Constants.Stance.DEFENSE
		var command := {"type": "stance", "actor": Journal.card_reference(manager, actor), "stance": stance}
		if not manager.request_stance(true, actor, stance).ok:
			print("BENCH FAIL stance ", index)
			break
		start = Time.get_ticks_usec()
		var captured: Dictionary = journal.capture_completed(command, manager)
		captures.append(Time.get_ticks_usec() - start)
		if not captured.ok:
			print("BENCH FAIL capture ", index, " ", captured.error)
			break
		start = Time.get_ticks_usec()
		journal.export_journal()
		exports.append(Time.get_ticks_usec() - start)
	report("JOURNAL PREPARE", prepare)
	report("JOURNAL CAPTURE", captures)
	report("JOURNAL EXPORT", exports)
	var payload: Dictionary = journal.export_journal().payload
	start = Time.get_ticks_usec()
	var recovered: Dictionary = journal.replay(JSON.parse_string(JSON.stringify(payload, "", true, true)))
	print("JOURNAL REPLAY32 usec=", Time.get_ticks_usec() - start)
	var ok: bool = recovered.ok and payload.entries.size() == 32 and Journal.state_digest(Codec.new().snapshot(recovered.manager).state) == Journal.state_digest(Codec.new().snapshot(manager).state)
	if recovered.ok: recovered.manager.free()
	journal.close()
	manager.free()
	print("TCG JOURNAL PERFORMANCE: ", "PASS" if ok else "FAIL")
	AudioMgr.request_quit(0 if ok else 1)
