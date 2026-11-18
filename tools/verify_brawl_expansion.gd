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
	print("BRAWL EXPANSION: %d checks; %d failures" % [checks, failures])
	return failures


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
