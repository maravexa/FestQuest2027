extends Node
const Journal = preload("res://icons_tcg/scripts/persistence/tcg_command_journal.gd")
const Codec = preload("res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd")
var checks := 0
var failures := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func chain(count: int, leaf: Variant) -> Variant:
	var value: Variant = leaf
	for _index in count: value = {"next": value}
	return value

func signature(journal: RefCounted) -> Dictionary:
	var exported: Dictionary = journal.export_journal()
	return {"base_json": journal._base_json, "native": journal._base_native_copy_safe,
		"size": journal._encoded_size, "export": JSON.stringify(exported, "", true, true)}

func verify_export(journal: RefCounted, label: String) -> Dictionary:
	var exported: Dictionary = journal.export_journal()
	check(exported.get("ok", false), label + " exports")
	if not exported.get("ok", false): return {}
	var payload: Dictionary = exported.payload
	var text_export: Dictionary = journal.export_serialized_journal()
	check(text_export.get("ok", false) and text_export.payload_json == JSON.stringify(payload, "", true, true), label + " frozen text equals ordinary full-precision sorted JSON")
	# The unchanged generic canonicalizer is the oracle, not the cached byte builder.
	var expected := {"version": Journal.VERSION, "base": Journal._plain(journal._canonical_base), "entries": Journal._plain(journal._entries)}
	var canonical := JSON.stringify(expected, "", true, true)
	check(journal._base_json == JSON.stringify(expected.base, "", true, true), label + " baseline JSON matches canonical bytes")
	check(Journal._payload_json(journal._base_json, journal._entries) == canonical, label + " cached envelope has identical sorted JSON")
	check(payload.checksum == canonical.sha256_text(), label + " checksum matches full serialization")
	check(Journal._exact_state_equal(payload.base, expected.base) and Journal._exact_state_equal(payload.entries, expected.entries), label + " exported graph matches generic copy")
	var bytes := JSON.stringify(payload, "", true, true).to_utf8_buffer().size()
	check(journal._encoded_size == bytes and Journal._payload_size(journal._base_json, journal._entries) == bytes, label + " exact UTF8 size including checksum")
	return payload

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()

func run() -> void:
	check(Journal._native_container_depth_safe(chain(16, "leaf")), "native clone proof accepts16 container levels")
	check(not Journal._native_container_depth_safe(chain(17, "leaf")), "native clone proof rejects17 container levels")
	var array_depth: Variant = "leaf"
	for _index in 16: array_depth = [array_depth]
	check(Journal._native_container_depth_safe(array_depth) and not Journal._native_container_depth_safe([array_depth]), "array containers obey the same proof boundary")
	var factory := preload("res://tools/verify_tcg_match_checkpoint.gd").new()
	var manager: TCGMatchManager = factory.fixture()
	factory.free()
	# The reusable graph fixture intentionally mesmerizes its attacker; this action fixture
	# clears that setup condition before either authoritative baseline is captured.
	var actor: TCGCardInstance = manager.board_state.player_front_row[2]
	actor.mesmerized_by = null
	var chosen_stance: Constants.Stance = Constants.Stance.ATTACK if actor.stance == Constants.Stance.DEFENSE else Constants.Stance.DEFENSE
	manager.event_recorder.events[0].actor = "雪🙂 actor \"quoted\" \\ slash\nline"
	manager.event_recorder.events[0].data["escaped\"key"] = "\tλ\\tail"
	var first: Dictionary = Codec.new().snapshot(manager).state
	var journal := Journal.new()
	check(journal.begin_from_state(first).ok, "actual live checkpoint begins journal")
	if journal._base.is_empty():
		manager.free(); finish(); return
	check(journal._base_native_copy_safe, "ordinary actual snapshot qualifies for proven native clone")
	var first_payload := verify_export(journal, "initial Unicode baseline")
	check(journal._base_json.to_utf8_buffer().size() > journal._base_json.length(), "Unicode fixture measures bytes rather than character count")
	var initial_signature := signature(journal)
	first.events[0][5] = "caller input changed"
	first.events[0][Codec.EVENT_DATA_INDEX].d[0][1] = "caller nested input changed"
	check(signature(journal) == initial_signature, "begin detaches scalar and nested caller input")
	first_payload.base.events[0][5] = "caller output changed"
	first_payload.base.cards[0].fields.current_hp.i = "999"
	first_payload.base.events[0][Codec.EVENT_DATA_INDEX].d[0][1] = "caller nested output changed"
	check(signature(journal) == initial_signature, "native export clones isolate rows cards and nested data")
	var command := {"type": "stance", "actor": Journal.card_reference(manager, actor), "stance": chosen_stance}
	var action: Dictionary = manager.request_stance(true, actor, chosen_stance)
	check(action.get("ok", false), "actual engine accepts stance command: " + str(action.get("reason", "")))
	var captured: Dictionary = journal.capture_completed(command, manager)
	check(captured.get("ok", false), "completed command verifies against detached engine")
	if not captured.get("ok", false):
		journal.close(); manager.free(); finish(); return
	var saved_tape := verify_export(journal, "accepted command")
	check(saved_tape.entries.size() == 1 and journal._base_json == initial_signature.base_json, "accepted command retains immutable baseline cache")
	var current: Dictionary = Codec.new().snapshot(manager).state
	current.events[0][Codec.EVENT_TIME_INDEX] = "987654"
	check(journal.rebase_verified_from_state(current).ok, "successful rollover reuses verified current state")
	var retained: Dictionary = verify_export(journal, "rebased current checkpoint")
	check(retained.base.events[0][Codec.EVENT_TIME_INDEX] == "987654", "retained rollover preserves fresh observational timestamp strings")
	check(journal._base_json != initial_signature.base_json and journal._entries.is_empty(), "successful rollover refreshes baseline bytes and resets entries")
	var retained_json: String = journal._base_json
	var next_stance: Constants.Stance = Constants.Stance.ATTACK if actor.stance == Constants.Stance.DEFENSE else Constants.Stance.DEFENSE
	var next_command := {"type": "stance", "actor": Journal.card_reference(manager, actor), "stance": next_stance}
	check(manager.request_stance(true, actor, next_stance).get("ok", false) and journal.capture_completed(next_command, manager).ok, "new command after retained rollover verifies")
	check(journal._base_json == retained_json and JSON.stringify(Journal._plain(journal.export_journal().payload.base), "", true, true) == retained_json, "later fused capture cannot mutate retained baseline graph")
	check(journal._base_native_copy_safe == Journal._native_snapshot_depth_safe(journal._canonical_base), "retained baseline depth proof agrees with independent full traversal")
	verify_export(journal, "command after retained rollover")
	var rebased_signature := signature(journal)
	current.events[0][5] = "post-rebase caller mutation"
	check(signature(journal) == rebased_signature, "rebase owns detached baseline")
	var mismatched: Dictionary = Codec.new().snapshot(manager).state
	mismatched.rng.state = "-1"
	check(not journal.rebase_verified_from_state(mismatched).ok and signature(journal) == rebased_signature, "failed continuity proof preserves cache and tape")
	check(journal.resume(saved_tape).ok, "verified resume replaces current baseline")
	verify_export(journal, "resumed accepted tape")
	check(journal._base_json == initial_signature.base_json and journal._entries.size() == 1, "resume refreshes cached bytes and entry size")
	var resumed_signature := signature(journal)
	saved_tape.base.events[0][5] = "post-resume caller mutation"
	saved_tape.entries[0].command.type = "changed"
	check(signature(journal) == resumed_signature, "resume detaches both imported baseline and commands")
	var malformed: Dictionary = journal.export_journal().payload
	malformed.checksum = "0".repeat(64)
	check(not journal.resume(malformed).ok and signature(journal) == resumed_signature, "failed resume preserves accepted cache and tape")
	var invalid: Dictionary = Codec.new().snapshot(manager).state
	invalid.version = -1
	check(not journal.begin_from_state(invalid).ok and signature(journal) == resumed_signature, "failed begin preserves accepted cache and tape")
	check(not journal.capture_completed({"type": "unsupported"}, manager).ok and signature(journal) == resumed_signature, "rejected command preserves baseline bytes and accepted entries")
	journal.close()
	check(signature(journal) == resumed_signature, "close preserves existing export behavior and cached metadata")
	verify_export(journal, "export after close")
	# Actual codec-valid deep event data must use the bounded copy fallback, not native duplicate.
	manager.event_recorder.events[0].data["deep"] = chain(20, "deep 雪 escaped")
	var deep_state: Dictionary = Codec.new().snapshot(manager).state
	check(journal.begin_from_state(deep_state).ok and not journal._base_native_copy_safe, "actual deep checkpoint selects bounded fallback")
	next_stance = Constants.Stance.ATTACK if actor.stance == Constants.Stance.DEFENSE else Constants.Stance.DEFENSE
	next_command = {"type": "stance", "actor": Journal.card_reference(manager, actor), "stance": next_stance}
	check(manager.request_stance(true, actor, next_stance).get("ok", false) and journal.capture_completed(next_command, manager).ok, "deep canonical after-image verifies a real command")
	check(journal.rebase_verified_from_state(Codec.new().snapshot(manager).state).ok and not journal._base_native_copy_safe, "deep retained rollover establishes its bounded-copy proof")
	deep_state = Codec.new().snapshot(manager).state
	var deep_payload := verify_export(journal, "deep fallback")
	var deep_signature := signature(journal)
	deep_payload.base.events[0][5] = "deep output changed"
	deep_payload.base.events[0][Codec.EVENT_DATA_INDEX].d.append(["new", "mutated"])
	check(signature(journal) == deep_signature, "deep fallback export cannot mutate cached baseline")
	var fresh_factory := preload("res://tools/verify_tcg_match_checkpoint.gd").new()
	var fresh_manager: TCGMatchManager = fresh_factory.fixture()
	fresh_factory.free()
	var shallow: Dictionary = Codec.new().snapshot(fresh_manager).state
	check(journal.begin_from_state(shallow).ok and journal._base_native_copy_safe, "new shallow begin refreshes previous deep-copy proof")
	var deep_tape := Journal.new()
	check(deep_tape.begin_from_state(deep_state).ok, "deep resume fixture admitted")
	var import_deep: Dictionary = deep_tape.export_journal().payload
	check(journal.resume(import_deep).ok and not journal._base_native_copy_safe and journal._base_json == deep_signature.base_json, "resume refreshes native-depth proof for deep baseline")
	verify_export(journal, "resumed deep baseline")
	deep_tape.close()
	journal.close()
	manager.free()
	fresh_manager.free()
	finish()

func finish() -> void:
	print("TCG JOURNAL EXPORT CACHE CHECKS: %d; FAILURES: %d" % [checks, failures])
	print("TCG JOURNAL EXPORT CACHE: " + ("PASS" if failures == 0 else "FAIL"))
	AudioMgr.request_quit(0 if failures == 0 else 1)
