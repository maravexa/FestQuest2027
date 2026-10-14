extends Node

var failures := 0


func _ready() -> void:
	var arena := IAPlayerInput.new()
	Input.action_press(&"arena_move_forward")
	Input.action_press(&"arena_move_right")
	var arena_axis: Vector2 = arena._read_move_axis()
	_check(arena_axis.is_equal_approx(Vector2.ONE.normalized()), "Arena movement consumes namespaced settings actions with bounded diagonal magnitude")
	Input.action_release(&"arena_move_right")
	_check(arena._read_move_axis().is_equal_approx(Vector2.UP * -1), "Arena forward retains positive forward convention")
	Input.action_press(&"arena_move_backward")
	_check(arena._read_move_axis() == Vector2.ZERO, "Opposing Arena actions cancel")
	Input.action_release(&"arena_move_backward")
	Input.action_release(&"arena_move_forward")

	var brawl := IBPlayerInput.new()
	Input.action_press(&"brawl_move_left")
	Input.action_press(&"brawl_jump")
	Input.action_press(&"brawl_attack_weak")
	brawl.poll()
	_check(brawl.move_x == -1.0, "Brawl movement consumes namespaced settings actions")
	_check(brawl.jump_pressed and brawl.up_held, "Brawl jump action drives jump and attack direction")
	_check(brawl.weak_pressed, "Brawl attack action drives its edge-triggered intent")
	Input.action_release(&"brawl_move_left")
	Input.action_release(&"brawl_jump")
	Input.action_release(&"brawl_attack_weak")
	brawl.poll()

	var arena_actions: Array = MiniGameSettings.controls_for(&"arena").map(
		func(spec: Dictionary) -> StringName: return spec.action)
	_check(&"arena_ability" in arena_actions and &"arena_scoreboard" in arena_actions,
		"Arena implemented actions remain configurable")
	_check(&"arena_reload" not in arena_actions, "settings omit unimplemented Arena reload")
	arena.free()
	brawl = null

	print("MINIGAME REBINDING: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)


func _check(ok: bool, label: String) -> void:
	if ok:
		print("  PASS: ", label)
	else:
		failures += 1
		push_error("  FAIL: " + label)
