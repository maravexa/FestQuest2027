extends Node
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Recovery = preload("res://mods/iconic_elements/scripts/match_recovery.gd")
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var failures := 0
var checks := 0
var emitted := 0
func check(ok: bool, label: String) -> void:
	checks += 1
	print(("  ok " if ok else "FAIL ") + label)
	if not ok: failures += 1
func _ready() -> void:
	if not Guard.require_isolated("Elements authoritative recovery"):
		get_tree().quit(2)
		return
	run.call_deferred()
func run() -> void:
	var path := "user://elements-authoritative-recovery.json"
	if "--recover" in OS.get_cmdline_user_args():
		var loaded: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		check(loaded is Dictionary, "restart reads durable recovery fixture")
		if loaded is Dictionary:
			var restored := Match.new()
			var result: Dictionary = restored.restore_recovery(loaded.payload)
			check(result.get("ok", false), "new process restores native engine: " + str(result.get("error", "")))
			if result.get("ok", false):
				check(restored.ai_step(), "new process executes next accepted AI command")
				check(restored._recovery_journal[-1].digest == loaded.next_digest, "new process next randomized native response matches uninterrupted run")
		finish()
		return
	var catalog := Catalog.new()
	catalog.customizations = {"etg_v_1908": {"attack": 4, "hp": 9}}
	catalog.rebuild([])
	var deck: Array = []
	for _i in 30: deck.append("etg_v_1002")
	var live := Match.new()
	live.recovery_changed.connect(func() -> void: emitted += 1)
	check(live.start(catalog.cards, [deck, deck], [6, 1], 77331, 0, ["etg_v_1908", ""]), "seeded native match with custom Oracle pet starts")
	live.configure_level({"id": 3, "hp": 150, "mark_power": 2, "draw_power": 2, "deck_power": 2, "low_hand_draw": true, "name": "Recovery Opponent"})
	check(live.players[1].max_hp == 150, "challenge config is authoritative")
	check(live.play(0, 0), "accepted pillar play is journalled")
	check(live.end_turn(0), "random pillar generation commits")
	check(live.ai_step(1), "accepted AI command is journalled")
	check(live.sandbox_edit({"operation": "quanta", "side": 0, "element": 6, "value": 23}), "sandbox mutation is journalled")
	check(live.recovery_capability().ok, "source build advertises exact recovery capability")
	check(emitted == 6, "one recovery signal per accepted start/config/action including AI and sandbox")
	var before: int = live._recovery_journal.size()
	check(not live.play(-1, 0) and live._recovery_journal.size() == before and emitted == 6, "rejected commands do not change recovery history")
	live.timer_seconds = 23.5
	live.timer_duration = 60
	live.players[0].name = "Saved Player"
	var exported: Dictionary = live.export_recovery()
	check(exported.get("ok", false), "authoritative recovery exports: " + str(exported.get("error", "")))
	if not exported.get("ok", false):
		finish()
		return
	var payload: Dictionary = JSON.parse_string(JSON.stringify(exported.payload))
	var resumed := Match.new()
	var restored: Dictionary = resumed.restore_recovery(payload)
	check(restored.get("ok", false), "JSON roundtrip restores: " + str(restored.get("error", "")))
	if not restored.get("ok", false):
		finish()
		return
	check(resumed.state_hash == live.state_hash and resumed.revision == live.revision and resumed.opening_side == live.opening_side, "authoritative state and opening side match")
	check(resumed.cards["etg_v_1908"].attack == 4 and resumed.players[0].creatures[0].hp == 9, "frozen customization and Oracle pet survive")
	check(resumed.match_id == live.match_id and resumed.level_id == 3 and resumed.players[0].name == "Saved Player" and resumed.timer_seconds == 23.5, "identity presentation challenge and clock survive")
	check(resumed.get_meta("iconic_elements_sandbox_used", false), "sandbox reward ineligibility survives")
	check(payload.journal[3].command.cmd == "action", "AI history stores resolved action rather than re-running search")
	var detached: Dictionary = live.export_recovery()
	detached.payload.journal.clear()
	check(live._recovery_journal.size() == before, "export does not expose mutable journal references")
	var damaged := payload.duplicate(true)
	damaged.journal[0].digest = "tamper"
	var stable := Recovery.digest(resumed.export_recovery())
	check(not resumed.restore_recovery(damaged).ok and Recovery.digest(resumed.export_recovery()) == stable, "checksum rejection does not mutate live match")
	damaged.checksum = ""
	damaged.erase("checksum")
	damaged["checksum"] = Recovery.digest(damaged)
	var divergent: Dictionary = resumed.restore_recovery(damaged)
	check(not divergent.ok and str(divergent.error).contains("diverged") and Recovery.digest(resumed.export_recovery()) == stable, "replay divergence rejection does not mutate live match")
	damaged = payload.duplicate(true)
	damaged.identity.native_sha256 = "different"
	damaged.erase("checksum")
	damaged["checksum"] = Recovery.digest(damaged)
	var incompatible: Dictionary = resumed.restore_recovery(damaged)
	check(not incompatible.ok and str(incompatible.error).contains("different") and Recovery.digest(resumed.export_recovery()) == stable, "different native build rejected without mutation")
	damaged = payload.duplicate(true)
	damaged.journal[0].command.hp = {"invalid": true}
	damaged.erase("checksum")
	damaged["checksum"] = Recovery.digest(damaged)
	var malformed: Dictionary = resumed.restore_recovery(damaged)
	check(not malformed.ok and str(malformed.error).contains("Malformed challenge") and Recovery.digest(resumed.export_recovery()) == stable, "malformed configure fields reject before coercion without mutation")
	# The native hash omits RNG. Verify actual randomized progression, not just that hash.
	var restart_snapshot: Dictionary = live.export_recovery().payload
	var next_digest := ""
	for i in 60:
		if live.winner >= 0: break
		var left: bool = live.ai_step()
		var right: bool = resumed.ai_step()
		check(left and right and live._recovery_journal[-1].digest == resumed._recovery_journal[-1].digest, "next accepted action/native random outcomes match %d" % i)
		if i == 0: next_digest = live._recovery_journal[-1].digest
	var export_started := Time.get_ticks_usec()
	var measured: Dictionary = live.export_recovery()
	var export_usec := Time.get_ticks_usec() - export_started
	var restore_started := Time.get_ticks_usec()
	var measured_restore: Dictionary = Match.new().restore_recovery(measured.payload)
	var restore_usec := Time.get_ticks_usec() - restore_started
	check(measured_restore.ok, "representative longer journal restores")
	print("RECOVERY PERFORMANCE commands=%d bytes=%d export_usec=%d restore_usec=%d" % [live._recovery_journal.size(), JSON.stringify(measured.payload).length(), export_usec, restore_usec])
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"payload": restart_snapshot, "next_digest": next_digest}))
	file.flush()
	check(file.get_error() == OK, "durable restart fixture written")
	file.close()
	check(live.concede(live.turn), "terminal action commits through normal engine")
	var terminal := Match.new()
	check(terminal.restore_recovery(live.export_recovery().payload).ok and terminal.winner == live.winner, "terminal native state restores without reward dispatch")
	var remote := Match.new()
	remote.receive_view(live.view_for_side(0))
	check(not remote.export_recovery().ok, "remote presentation view cannot be saved as authority")
	finish()
func finish() -> void:
	print("ELEMENTS AUTHORITATIVE RECOVERY: %d checks; %d failures" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
