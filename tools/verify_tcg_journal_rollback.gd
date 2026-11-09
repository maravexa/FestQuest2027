extends Node
const Journal = preload("res://icons_tcg/scripts/persistence/tcg_command_journal.gd")
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
var failures := 0
func check(label: String, value: bool) -> void:
	print(("PASS " if value else "FAIL ") + label)
	if not value: failures += 1
func tape(journal: RefCounted) -> String:
	return JSON.stringify(journal.export_journal().payload, "", true, true)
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
	var actor: TCGCardInstance = manager.board_state.player_front_row[2]
	actor.mesmerized_by = null
	manager.turn_time_limit = 30.0
	manager._turn_time_left = 20.0
	manager._turn_timing_active = true
	var journal := Journal.new()
	check("state admission initializes verifier", journal.begin_from_state(Codec.new().snapshot(manager).state).ok)
	var saved := tape(journal)
	var command := {"type": "stance", "actor": Journal.card_reference(manager, actor), "stance": Constants.Stance.ATTACK, "clock_before": {"remaining": 20.0, "active": true}, "clock_after": {"remaining": 20.0, "active": true}}
	check("legal but divergent command rejects", not journal.capture_completed_state(command, Codec.new().snapshot(manager).state).ok)
	check("divergent mutation leaves accepted tape intact", tape(journal) == saved and actor.stance == Constants.Stance.DEFENSE)
	manager.request_stance(true, actor, Constants.Stance.ATTACK)
	check("next valid capture reconstructs prior verifier", journal.capture_completed_state(command, Codec.new().snapshot(manager).state).ok)
	saved = tape(journal)
	check("repeated no-op cannot become a command", not journal.capture_completed_state(command, Codec.new().snapshot(manager).state).ok and tape(journal) == saved)
	var malformed := {"type": "unsupported", "clock_before": {"remaining": 19.0, "active": true}, "clock_after": {"remaining": 19.0, "active": true}}
	check("clock-mutating malformed dispatch rejects", not journal.capture_completed_state(malformed, Codec.new().snapshot(manager).state).ok and tape(journal) == saved)
	for mutation: String in ["grant_time", "disable_clock"]:
		var impossible: Dictionary = command.duplicate(true)
		impossible.stance = Constants.Stance.DEFENSE
		if mutation == "grant_time": impossible.clock_after.remaining = 21.0
		else: impossible.clock_after.active = false
		check("reject " + mutation + " after legal mutation", not journal.capture_completed_state(impossible, Codec.new().snapshot(manager).state).ok and tape(journal) == saved)
	manager._process(1.0)
	command.stance = Constants.Stance.DEFENSE
	command.clock_before.remaining = 19.0
	command.clock_after.remaining = 19.0
	manager.request_stance(true, actor, Constants.Stance.DEFENSE)
	check("valid retry after malformed clock has exact parity", journal.capture_completed_state(command, Codec.new().snapshot(manager).state).ok)
	saved = tape(journal)
	var bytes: int = journal._encoded_size
	journal._encoded_size = Journal.MAX_BYTES # fault injection at the post-mutation size guard
	command.stance = Constants.Stance.ATTACK
	manager.request_stance(true, actor, Constants.Stance.ATTACK)
	check("size failure after verifier mutation preserves tape", not journal.capture_completed_state(command, Codec.new().snapshot(manager).state).ok and tape(journal) == saved)
	journal._encoded_size = bytes
	check("size failure retry reconstructs exact prior boundary", journal.capture_completed_state(command, Codec.new().snapshot(manager).state).ok)
	var actual_size := tape(journal).to_utf8_buffer().size()
	check("incremental byte budget equals encoded envelope", actual_size == journal._encoded_size)
	var bad: Dictionary = Codec.new().snapshot(manager).state
	bad.version = -1
	saved = tape(journal)
	check("invalid replacement base leaves accepted journal", not journal.begin_from_state(bad).ok and tape(journal) == saved)
	var exported: Dictionary = journal.export_journal().payload
	exported.base.manager.current_turn = {"i": "999"}
	check("exported nested containers cannot poison cached base", tape(journal) == saved)
	var replayed := journal.replay(JSON.parse_string(saved))
	check("all accepted commands still replay exactly", replayed.ok and Journal.state_digest(Codec.new().snapshot(replayed.manager).state) == Journal.state_digest(Codec.new().snapshot(manager).state))
	if replayed.ok: replayed.manager.free()
	var verifier_id: int = journal._verified.get_instance_id()
	var current: Dictionary = Codec.new().snapshot(manager).state
	check("verified rollover resets tape without hydrating manager", journal.rebase_verified_from_state(current).get("reused", false) and journal._verified.get_instance_id() == verifier_id and journal.export_journal().payload.entries.is_empty())
	command.stance = Constants.Stance.DEFENSE
	saved = tape(journal)
	check("failed speculative command invalidates verifier only", not journal.capture_completed_state(command, current).ok and tape(journal) == saved)
	check("rollover refuses invalid verifier without replacing tape", not journal.rebase_verified_from_state(current).ok and tape(journal) == saved)
	check("strict baseline restores invalid verifier", journal.begin_from_state(current).ok)
	manager.active_spawn_points += 1
	current = Codec.new().snapshot(manager).state
	saved = tape(journal)
	check("unknown mutation cannot reuse verified segment", not journal.rebase_verified_from_state(current).ok and tape(journal) == saved)
	check("unknown mutation can establish validated new baseline", journal.begin_from_state(current).ok)
	manager.request_stance(true, actor, Constants.Stance.DEFENSE)
	check("first command after rebuilt baseline verifies", journal.capture_completed_state(command, Codec.new().snapshot(manager).state).ok)
	journal.close()
	check("explicit close does not silently reactivate verifier", not journal.capture_completed_state(command, Codec.new().snapshot(manager).state).ok)
	manager.free()
	print("TCG JOURNAL ROLLBACK: " + ("PASS" if failures == 0 else "FAIL"))
	AudioMgr.request_quit(0 if failures == 0 else 1)
