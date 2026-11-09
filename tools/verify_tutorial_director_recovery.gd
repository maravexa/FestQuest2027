extends Node
const Director = preload("res://icons_tcg/scripts/tutorial/tutorial_director.gd")
const Fixture = preload("res://tools/verify_tcg_match_checkpoint.gd")
class Host extends CardBattleController:
	func _ready() -> void: pass
	func _exit_tree() -> void: pass
	func _notification(_what: int) -> void: pass
var failures := 0
var hosts: Array[Node] = []
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func director(level: Dictionary) -> TutorialDirector:
	var host := Host.new()
	var factory := Fixture.new()
	host.match_manager = factory.fixture()
	factory.free()
	host.add_child(host.match_manager)
	add_child(host)
	hosts.append(host)
	var value := Director.new()
	host.add_child(value)
	value.setup(host, level)
	return value
func _ready() -> void:
	var root := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		AudioMgr.request_quit(2); return
	run.call_deferred()
func run() -> void:
	var level := {"id": "fixture", "hints": [
		{"id": "first", "when": {"type": "match_start"}, "title": "First", "body": "First hint"},
		{"id": "second", "when": {"type": "match_start"}, "title": "Second", "body": "Second hint"}]}
	var original := director(level)
	original._on_match_started()
	var saved: Dictionary = original.capture_recovery()
	check(saved.ok and saved.state.pending == ["first", "second"], "capture retains unread popup before queued hints")
	var restored := director(level)
	check(restored.restore_recovery(JSON.parse_string(JSON.stringify(saved.state))).ok, "JSON tutorial progress restores")
	check(restored._gate_held() and not restored.is_popup_open(), "restore holds actions before deferred popup")
	await get_tree().process_frame
	check(restored.is_popup_open() and restored._popup_hint_id == "first", "unread first hint is shown again")
	restored.dismiss_current_popup()
	check(restored._popup_hint_id == "second", "next unread hint keeps original order")
	restored.dismiss_current_popup()
	check(not restored._gate_held(), "only dismissing all pending hints releases gate")
	restored._on_match_started()
	check(not restored.is_popup_open(), "already fired hints do not repeat")
	var clean := director(level)
	for bad: Dictionary in [saved.state.merged({"pending": ["second", "first"]}, true), saved.state.merged({"fired": ["first", "first"]}, true), saved.state.merged({"pending": ["unknown"]}, true), saved.state.merged({"match_over": true}, true)]:
		check(not clean.restore_recovery(bad).ok and clean._fired.is_empty() and not clean._gate_held(), "invalid hint history preserves fresh director")
	var changed := level.duplicate(true)
	changed.hints[0].body = "Changed authored hint"
	check(not Director.validate_recovery(saved.state, changed).ok, "authored lesson changes preserve incompatible save")
	original._ai_attack_counts["unexpected"] = 1
	check(not original.capture_recovery().ok, "unexpected AI continuation rejects human checkpoint")
	original._ai_attack_counts.clear()
	original._mm.concede(true)
	var terminal: Dictionary = original.capture_recovery()
	check(terminal.ok and terminal.state.match_over and terminal.state.pending.is_empty(), "terminal capture has no unread hint actions")
	check(not clean.restore_recovery(terminal.state).ok, "terminal hints cannot be installed on a live board")
	for host: Node in hosts: host.queue_free()
	await get_tree().process_frame
	print("TUTORIAL DIRECTOR RECOVERY: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
