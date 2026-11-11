extends Node
const Coordinator = preload("res://icons_tcg/scripts/persistence/tcg_session_coordinator.gd")
const Fixture = preload("res://tools/verify_tcg_match_checkpoint.gd")
class FixtureBattle:
	extends Node
	var match_manager: TCGMatchManager
	var _sandbox_engaged := false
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

func drain(coordinator: RefCounted) -> void:
	for frame in 1200:
		if not coordinator._pending and not coordinator._queued_again and not coordinator._writer.has_work(): return
		await get_tree().process_frame
	check("autosave completes within bound", false)

func run() -> void:
	ProfileMgr.create_profile("TCG text transport", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	var factory := Fixture.new()
	var battle := FixtureBattle.new()
	battle.match_manager = factory.fixture()
	factory.free()
	add_child(battle)
	battle.add_child(battle.match_manager)
	var manager: TCGMatchManager = battle.match_manager
	var actor: TCGCardInstance = manager.board_state.player_front_row[2]
	actor.mesmerized_by = null
	var coordinator := Coordinator.new()
	coordinator.use_command_journal=true # Retained verified-text transport, not the production save cadence.
	coordinator.attach(battle, {"mode": "quickplay"})
	check("initial graph checkpoint durable", coordinator.checkpoint())
	manager.request_stance(true, actor, Constants.Stance.ATTACK)
	var captured: Dictionary = coordinator._capture_payload(manager)
	check("accepted command offers frozen text", captured.get("ok", false) and captured.has("payload_json"))
	if captured.has("payload_json"):
		check("text matches ordinary normalized payload", captured.payload_json == JSON.stringify(captured.state, "", true, true))
	await drain(coordinator)
	var stages: Dictionary = coordinator.last_autosave_timings_us.get("store", {})
	check("real autosave consumes parsed text without second normalization", stages.has("parse") and stages.has("validate") and int(stages.get("normalize", -1)) == 0 and coordinator.write_error.is_empty())
	var saved: Dictionary = Coordinator.read_current()
	check("journal saved with ordinary recovery shape", saved.get("found", false) and saved.session.payload.get("recovery_kind") == "command_journal" and not saved.session.payload.has("payload_json"))
	manager.event_recorder.events[0].data["older_mutation"] = {"nested": ["new", 17]}
	captured = coordinator._capture_payload(manager)
	check("old nested event mutation rejects stale frozen text", captured.get("ok", false) and not captured.has("payload_json") and not captured.state.has("recovery_kind") and not coordinator._journal_active)
	check("fallback checkpoint durably saves live state", coordinator.checkpoint())
	saved = Coordinator.read_current()
	var restored: Dictionary = Coordinator.restore_payload(saved.session.payload)
	check("fallback preserves old event mutation across recovery", restored.get("ok", false) and restored.manager.event_recorder.events[0].data.get("older_mutation") == {"nested": ["new", 17]})
	if restored.get("ok", false): restored.manager.free()
	manager.request_stance(true, actor, Constants.Stance.DEFENSE)
	captured = coordinator._capture_payload(manager)
	check("next legal command establishes fresh text segment", captured.get("ok", false) and captured.has("payload_json") and coordinator._journal_active)
	await drain(coordinator)
	saved = Coordinator.read_current()
	restored = Coordinator.restore_payload(saved.session.payload)
	check("fresh journal retains changed event and authoritative stance", restored.get("ok", false) and restored.manager.event_recorder.events[0].data.get("older_mutation") == {"nested": ["new", 17]} and restored.manager.board_state.player_front_row[2].stance == actor.stance)
	if restored.get("ok", false): restored.manager.free()
	coordinator.close()
	battle.free()
	print("TCG SAVE TRANSPORT: %s" % ("PASS" if failures == 0 else "FAIL"))
	AudioMgr.request_quit(0 if failures == 0 else 1)
