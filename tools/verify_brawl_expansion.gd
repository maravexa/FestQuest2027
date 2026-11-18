extends RefCounted

const Catalog = preload("res://icon_brawl/data/ib_fighter_catalog.gd")
const Stream = preload("res://icon_brawl/scripts/net/ib_lan_input.gd")
const Direction = IBFighter.AttackDir
var failures := 0
var checks := 0


func run(host: Node) -> int:
	var view := IBMatchController.new()
	host.add_child(view)
	view.setup({"stage_id": &"ib_flatform", "training": true, "fighter_id": &"tf_slippin_cyd"})
	var fighter := view._fighters[0]
	var foe := view._fighters[1]
	var floor_top := view._stage.main_floor_top().y
	for _i: int in 30:
		await host.get_tree().physics_frame
	check(fighter.is_on_floor(), "Fighter lands before crouch coverage")
	Input.action_press(&"brawl_drop")
	await _frames(host, 3)
	check(fighter._crouching and fighter.hurt_center().y < floor_top + 0.65, "Crouch lowers body and hurt center while keeping its feet grounded")
	Input.action_press(&"brawl_move_right")
	Input.action_press(&"brawl_attack_weak")
	await _frames(host, 2)
	check(fighter._current_attack_dir == Direction.LOW_DIAGONAL and fighter._swing_grounded, "Ground Down + Right + Weak selects the low diagonal")
	Input.action_release(&"brawl_attack_weak")
	Input.action_release(&"brawl_move_right")
	Input.action_release(&"brawl_drop")
	await _frames(host, 22)
	Input.action_press(&"brawl_jump")
	await _frames(host, 2)
	Input.action_release(&"brawl_jump")
	check(not fighter.is_on_floor() and not fighter._crouching, "Jump restores full height")
	fighter._set_facing(1)
	fighter._swing_grounded = false
	check(fighter._hitbox_offset(Direction.UP, 1.4).y > fighter.hurt_center().y - fighter.global_position.y, "Up-air reaches overhead")
	check(fighter._hitbox_offset(Direction.DOWN, 1.4).y < 0.0 and fighter._knockback_direction(Direction.DOWN) == Vector3.DOWN, "Down-air strikes and launches below the feet")
	check(fighter._hitbox_offset(Direction.AIR_NEUTRAL, 1.4).x < fighter._hitbox_offset(Direction.SIDE, 1.4).x, "Neutral-air has a tighter hitbox")
	Input.action_press(&"brawl_move_left")
	await _frames(host, 3)
	Input.action_press(&"brawl_attack_weak")
	await _frames(host, 2)
	check(fighter._current_attack_dir == Direction.AIR_BACK and fighter._hitbox_offset(Direction.AIR_BACK, 1.4).x < 0, "Air drift keeps jump facing and enables back-air")
	Input.action_release(&"brawl_attack_weak")
	Input.action_release(&"brawl_move_left")
	fighter.set_physics_process(false)
	foe.set_physics_process(false)
	fighter.respawn()
	foe.respawn()
	foe._iframe_time = 0.0
	foe.global_position = Vector3(9, floor_top, 0)
	fighter.global_position = Vector3(-1.0, floor_top, 0)
	fighter._set_facing(1)
	var data := Catalog.create(str(fighter.definition.id), "zoner")
	var shot := Catalog.resolve(data, "0:2:0")
	fighter._begin_charge(shot, Direction.SIDE)
	var first_size := fighter._charge_visual.scale.x
	fighter.input.special_held = true
	fighter._update_charge(0.5)
	check(fighter.charge_ratio() == 0.5 and fighter._charge_visual.scale.x > first_size, "Holding Special grows the prefire orb")
	fighter.input.strong_held = true
	fighter.input.special_held = false
	fighter._update_charge(0.016)
	fighter._update_attack_state(0.2)
	var projectile = view._projectiles.back().get_ref()
	check(float(projectile.hitbox.radius) > shot.radius and float(projectile.hitbox.strength) > fighter._attack_strength * shot.damage_mult, "Released shot retains both size and damage charge")
	check(fighter.live_hitbox.is_empty() and fighter._charge_visual == null, "Charge swaps in one projectile and no melee hitbox")
	var heavy := Catalog.resolve(Catalog.create(str(fighter.definition.id), "heavy"), "0:2:0")
	var burst := Catalog.resolve(Catalog.create(str(fighter.definition.id)), "0:2:0")
	check(heavy.damage_mult > burst.damage_mult and heavy.startup > burst.startup and heavy.recovery > burst.recovery, "Heavy breaker trades time for damage")
	var spin := Catalog.resolve(Catalog.create(str(fighter.definition.id), "rushdown"), "0:2:0")
	fighter._start_swing(spin, Direction.SIDE, 0.0)
	fighter._update_attack_state(spin.startup + 0.01)
	check(spin.hit_count == 3 and fighter.live_hitbox.radial and is_equal_approx(fighter.live_hitbox.world_pos.x, fighter.global_position.x), "Spin has a two-sided pulse centered on the fighter")
	for i: int in IBPlayerInput.TAUNT_ACTIONS.size():
		var action := IBPlayerInput.TAUNT_ACTIONS[i]
		var binding := MiniGameSettings.get_pad_binding(&"brawl", action)
		check(int(binding.get("button", -1)) == [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_RIGHT, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT][i], "Taunt has its rebindable D-pad default")
		var event := InputEventJoypadButton.new()
		event.device = 0
		event.button_index = binding.button
		event.pressed = true
		Input.parse_input_event(event.duplicate())
		Input.flush_buffered_events()
		await host.get_tree().process_frame
		fighter.input.poll()
		check(fighter.input.taunt_pressed == i + 1, "Controller generates taunt edge %s (got %d)" % [action, fighter.input.taunt_pressed])
		fighter._show_taunt(i + 1)
		check(fighter._taunt_label.text == IBFighter.TAUNT_NAMES[i + 1], "Taunt visibly identifies the animation")
		fighter.input.poll()
		check(fighter.input.taunt_pressed == 0, "Holding D-pad does not repeat taunt")
		event = event.duplicate()
		event.pressed = false
		Input.parse_input_event(event.duplicate())
		Input.flush_buffered_events()
		await host.get_tree().process_frame
		fighter.input.poll()
	_verify_input_transport()
	view.queue_free()
	await host.get_tree().process_frame
	await _verify_live_regressions(host)
	print("BRAWL EXPANSION: %d checks; %d failures" % [checks, failures])
	return failures


func _verify_live_regressions(host: Node) -> void:
	var view := IBMatchController.new()
	host.add_child(view)
	view.setup({"stage_id": &"ib_skybridge", "training": true, "fighter_id": &"tf_slippin_cyd", "opponent_id": &"il_empress_rachel"})
	var player := view._fighters[0]
	var foe := view._fighters[1]
	var floor := view._stage.main_floor_top().y
	var shelf := view._stage.platform_rect(3)
	var shelf_top := shelf.y + shelf.w
	check(player._model != null and player._model.name == &"CharacterModel_demontwink" and player._animator != null, "An unmapped core Icon uses the animated DemonTwink MakeHuman body")
	player.global_position = Vector3(0.0, shelf_top + 0.1, 0.0)
	await _frames(host, 12)
	check(player.is_on_floor() and player._movement.support_index(player) == 3, "Player lands on the actual top Skybridge shelf")
	_key(KEY_S, true)
	await _frames(host, 19)
	check(player.is_on_floor(), "Holding keyboard Down crouches without dropping")
	_key(KEY_S, false)
	await _frames(host, 2)
	_key(KEY_S, true)
	await _frames(host, 6)
	_key(KEY_S, false)
	check(player.global_position.y < shelf_top - 0.15 and not player.is_on_floor(), "Two real Down presses at a beginner pace drop through Skybridge")

	player.respawn()
	player.global_position = Vector3(0.0, shelf_top + 0.1, 0.0)
	await _frames(host, 12)
	_pad_y(0.9)
	await _frames(host, 5)
	_pad_y(0.0)
	await _frames(host, 3)
	_pad_y(0.9)
	await _frames(host, 7)
	_pad_y(0.0)
	check(player.global_position.y < shelf_top - 0.15 and not player.is_on_floor(), "Two controller stick flicks drop the fighter through the actual shelf")

	player.respawn()
	player.global_position = Vector3(0.0, floor + 0.05, 0.0)
	foe.set_physics_process(false)
	foe._iframe_time = 0.0
	await _frames(host, 9)
	foe.global_position = Vector3(0.35, floor + 2.75, 0.0)
	_key(KEY_W, true)
	_key(KEY_UP, true)
	_key(KEY_J, true)
	await _frames(host, 3)
	check(not player._swing_grounded and player._current_attack_dir == Direction.UP and player._current_move.id == &"aerial", "Jump + Up + Weak selects the up-air on the takeoff tick")
	var tracked_hitbox := false
	for i: int in 10:
		await host.get_tree().physics_frame
		if not player.live_hitbox.is_empty():
			tracked_hitbox = (player.live_hitbox.world_pos - player.global_position).is_equal_approx(player._hitbox_offset(Direction.UP, player._current_move.reach))
	check(tracked_hitbox, "The moving up-air hitbox tracks the fighter's current position")
	check(foe.damage_model.damage_percent > 0 and foe.velocity.y > 0, "The real up-air connects and launches an opponent overhead")
	_key(KEY_J, false)
	_key(KEY_UP, false)
	_key(KEY_W, false)

	player.respawn()
	player.global_position = Vector3(0.0, floor + 0.05, 0.0)
	foe.global_position = Vector3(8.0, floor + 0.05, 0.0)
	await _frames(host, 9)
	_key(KEY_W, true)
	_key(KEY_S, true)
	_key(KEY_K, true)
	await _frames(host, 4)
	check(not player._swing_grounded and player._current_attack_dir == Direction.DOWN and player._current_move.id == &"air_spike", "Jump + Down + Strong starts a spike instead of a grounded charge")
	check(player.velocity.y > 0.0, "Down-aim preserves the rising jump")
	_key(KEY_W, false)
	_key(KEY_S, false)
	_key(KEY_K, false)
	await _frames(host, 2)

	player.respawn()
	foe.respawn()
	foe.set_physics_process(false)
	foe._iframe_time = 0.0
	player.global_position = Vector3(0.0, floor + 3.4, 0.0)
	await _frames(host, 2)
	foe.global_position = Vector3(0.55, floor + 1.5, 0.0)
	_key(KEY_S, true)
	_key(KEY_K, true)
	await _frames(host, 3)
	check(not player._swing_grounded and player._current_attack_dir == Direction.DOWN and player._current_move.id == &"air_spike", "Airborne Down + Strong selects the down-air")
	await _frames(host, 13)
	check(foe.damage_model.damage_percent > 0 and foe.velocity.y < 0, "The real down-air connects and sends an opponent downward (damage %s, launch %s, footing %s, move state %s)" % [foe.damage_model.damage_percent, foe.velocity.y, player.is_on_floor(), player._attack_state])
	_key(KEY_S, false)
	_key(KEY_K, false)
	view.queue_free()
	await host.get_tree().process_frame

	view = IBMatchController.new()
	host.add_child(view)
	view.setup({"stage_id": &"ib_flatform", "ai_difficulty": 1, "fighter_id": &"tf_slippin_cyd", "opponent_id": &"il_empress_rachel"})
	player = view._fighters[0]
	foe = view._fighters[1]
	floor = view._stage.main_floor_top().y
	player.global_position = Vector3(-4.5, floor + 0.04, 0.0)
	foe.global_position = Vector3(4.5, floor + 0.04, 0.0)
	await _frames(host, 12)
	check(absf(foe.velocity.x) > 0.1 and absf(foe.velocity.x) <= foe._run_speed * 0.5, "Easy approaches at less than half run speed")
	_key(KEY_SPACE, true)
	player.global_position = Vector3(-0.75, floor + 0.04, 0.0)
	foe.global_position = Vector3(0.75, floor + 0.04, 0.0)
	var grabbed := false
	var early_attack := false
	var tested_attack := false
	for frame: int in 170:
		await host.get_tree().physics_frame
		grabbed = grabbed or player._held_by != null or foe._grab_state != IBFighter.GrabState.NONE
		tested_attack = tested_attack or foe.is_in_attack()
		if frame < 24:
			early_attack = early_attack or tested_attack
	check(not grabbed, "Easy does not counter a sustained real Shield input with a grab")
	check(not early_attack and tested_attack, "Easy yields an opening before applying real attack pressure")
	foe.respawn()
	player.respawn()
	foe.set_ai_difficulty(2)
	player.global_position = Vector3(-0.75, floor + 0.04, 0.0)
	foe.global_position = Vector3(0.75, floor + 0.04, 0.0)
	await _frames(host, 14)
	check(foe._grab_state != IBFighter.GrabState.NONE, "Normal still counters a close held shield with a grab")
	_key(KEY_SPACE, false)
	view.queue_free()
	await host.get_tree().process_frame


func _key(code: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _pad_y(value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = 0
	event.axis = JOY_AXIS_LEFT_Y
	event.axis_value = value
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _verify_input_transport() -> void:
	var stream := Stream.new()
	var bad := PackedInt32Array([1, 128, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
	var now := Time.get_ticks_msec()
	check(not stream.accept(bad, now, 1), "LAN rejects out-of-range axes")
	bad[1] = 127
	bad[3] = 200
	check(not stream.accept(bad, now, 1), "LAN rejects impossible edge increments")
	var good := bad.duplicate()
	good[0] = 2
	good[3] = 1
	check(stream.accept(good, now, 1), "LAN counter survives one skipped input datagram")
	check(not stream.accept(good, now, 2), "LAN rejects a replayed sequence")
	stream.poll()
	check(stream.jump_pressed and is_equal_approx(stream.move_x, 1.0), "LAN claims one validated edge and held state")
	stream.poll()
	check(not stream.jump_pressed, "LAN never replays a consumed edge")
	good[0] = 3
	check(not stream.accept(good, now, 1), "LAN bounds ingress to one frame per physics tick")
	check(stream.accept(good, now - Stream.FRESH_MS - 1, 2), "LAN tracks an accepted packet timestamp")
	stream.poll()
	check(stream.inactive and stream.move_x == 0.0, "LAN stale inputs clear held movement and charge")


func _frames(host: Node, count: int) -> void:
	for _i: int in count:
		await host.get_tree().physics_frame


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
