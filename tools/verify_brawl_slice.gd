extends Node
var failures := 0
var checks := 0
class FixtureMatch extends IBMatchController:
	var cards: Array[CardDefinition] = []
	func _resolve_roster() -> Array[CardDefinition]: return cards
	func _settle(_won: bool) -> void: _settlement = {"saved": true, "qualified": false}

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func card(id: String) -> CardDefinition:
	var c := CardDefinition.new()
	c.id = StringName(id)
	c.card_name = id
	c.hp = 10
	c.attack = 1
	c.defense = 5
	c.speed = 2
	return c

func _ready() -> void:
	await get_tree().process_frame
	var m := FixtureMatch.new()
	m.cards = [card("one"), card("two")]
	add_child(m)
	m.setup({"fighter_id": "two", "opponent_id": "one", "stocks": 1, "time_limit": 60})
	m._vp.process_mode = Node.PROCESS_MODE_DISABLED
	m.set_physics_process(false)
	check(m._fighters[0].definition.id == &"two" and m._fighters[1].definition.id == &"one", "Explicit fighter selection")
	check(m._stocks == [1, 1], "Quick rules")
	var a := m._fighters[0]
	var b := m._fighters[1]
	a.global_position = Vector3(-1, 1, 0)
	b.global_position = Vector3(1, 1, 0)
	a._set_facing(1)
	a._begin_attack(IBFighter.AttackKind.WEAK, IBFighter.AttackDir.SIDE)
	check(a.live_hitbox.is_empty(), "Startup has no hitbox")
	a._update_attack_state(0.051)
	check(not a.live_hitbox.is_empty(), "Active publishes hitbox")
	m._resolver._physics_process(1.0 / 60.0)
	check(b.damage_model.damage_percent > 0, "Active overlap damages target")
	var damage := b.damage_model.damage_percent
	m._resolver._physics_process(1.0 / 60.0)
	check(is_equal_approx(damage, b.damage_model.damage_percent), "One hit per swing")
	a._update_attack_state(0.1)
	check(a.live_hitbox.is_empty(), "Recovery removes hitbox")
	a.respawn(); b.respawn()
	check(b.is_invulnerable(), "Respawn protection")
	a._start_swing(IBMoveLibrary.get_move(0), 0, 0)
	check(not a.is_invulnerable(), "Attacking ends spawn protection")
	a.respawn(); b.respawn()
	a._iframe_time = 0; b._iframe_time = 0
	b._shield_active = true
	check(b.take_hit(0.5, Vector3.RIGHT) == IBFighter.HitResult.BLOCKED, "Held shield blocks")
	check(b.damage_model.damage_percent == 0, "Blocked damage does not accrue")
	check(b.take_hit(100, Vector3.RIGHT) == IBFighter.HitResult.BROKEN, "Shield breaks")
	a.respawn(); b.respawn()
	a._iframe_time = 0; b._iframe_time = 0
	a.global_position = Vector3(-0.5, 1, 0); b.global_position = Vector3(0.5, 1, 0)
	a._set_facing(1); b._set_facing(-1)
	a._start_swing(IBMoveLibrary.get_move(0), 0, 0); b._start_swing(IBMoveLibrary.get_move(0), 0, 0)
	a._update_attack_state(0.051); b._update_attack_state(0.051)
	m._resolver._physics_process(0.016)
	check(a.damage_model.damage_percent == 0 and b.damage_model.damage_percent == 0, "Equal priority clashes")
	check(a.live_hitbox.is_empty() and b.live_hitbox.is_empty(), "Clash cancels both swings")
	a.respawn(); b.respawn()
	a.apply_hitstop(0.1)
	Input.action_press(&"brawl_attack_weak")
	a._physics_process(0.016)
	Input.action_release(&"brawl_attack_weak")
	a._physics_process(0.016)
	check(a._buffered_action == IBFighter.BufferAction.WEAK, "Tap during hitstop remains buffered")
	a.respawn(); b.respawn()
	a._iframe_time = 0; b._iframe_time = 0
	a._begin_attack(IBFighter.AttackKind.SPECIAL, IBFighter.AttackDir.UP)
	check(a.velocity.y == IBFighter.RECOVERY_BOOST and a._recovery_used, "Aerial recovery works without meter")
	a.velocity.y = 0
	a._begin_attack(IBFighter.AttackKind.SPECIAL, IBFighter.AttackDir.UP)
	check(a.velocity.y == 0, "Recovery once per airtime")
	a.respawn(); a._iframe_time = 0
	a._begin_dodge()
	a._dodge_time = IBFighter.DODGE_DURATION - 0.1
	check(a.is_invulnerable(), "Dodge middle window invulnerable")
	a._dodge_time = 0.01
	check(not a.is_invulnerable(), "Dodge recovery vulnerable")
	a.respawn(); b.respawn()
	a._iframe_time = 0; b._iframe_time = 0
	b._shield_active = true
	a.on_grab_connect(b)
	check(b.damage_model.damage_percent == 0 and b._held_by == a, "Grab bypasses shield and holds without damage")
	a.throw_held(IBFighter.AttackDir.SIDE)
	check(b.damage_model.damage_percent > 0 and b._held_by == null, "Explicit throw releases the victim and applies damage")
	b.respawn()
	b._iframe_time = 0.0
	a._hitstop_time = 0.0
	a._end_grab()
	a.on_grab_connect(b)
	a.input.weak_pressed = true
	a.tick_grab_hold(0.015)
	var pummel_damage := b.damage_model.damage_percent
	a.tick_grab_hold(0.015)
	check(pummel_damage > 0.0 and b.damage_model.damage_percent == pummel_damage and b.velocity.is_zero_approx(), "Pummel adds damage without launching and is rate limited")
	a.input.weak_pressed = false
	for i: int in 4:
		b.input.jump_pressed = true
		a.tick_grab_hold(0.10)
		b.input.jump_pressed = false
	check(b._held_by == null and a._grab_hold == null and not b.is_grabbable(), "Four fresh escape presses release both fighters with regrab grace")
	b._regrab_grace = 0.0
	a._end_grab()
	a.on_grab_connect(b)
	a.take_hit(1.0, Vector3.LEFT)
	check(b._held_by == null and a._grab_hold == null, "A hit on the holder releases the pair")
	a.respawn()
	b.respawn()
	a.on_grab_connect(b)
	a.tick_grab_hold(1.3)
	check(a._grab_hold == null and b._held_by == null, "A hold expires without a forced throw")
	a.respawn()
	a._begin_charge(IBMoveLibrary.get_move(1), 0)
	a.input.strong_held = true
	a._update_charge(0.35)
	check(a.charge_ratio() > 0 and a.live_hitbox.is_empty(), "Charge holds attack before release")
	a.input.strong_held = false
	a._update_charge(0.016)
	check(not a._charging and a.is_in_attack(), "Charge release begins startup")
	a.clear_buffered_input()
	check(a._buffered_action == IBFighter.BufferAction.NONE, "Pause clears action buffer")
	var input := IBPlayerInput.new()
	Input.action_press(&"brawl_aim_up"); input.poll()
	check(input.up_held and not input.jump_pressed, "Aim up does not jump")
	Input.action_release(&"brawl_aim_up")
	Input.action_press(&"brawl_jump"); input.poll()
	check(input.jump_pressed and not input.up_held, "Jump does not aim up")
	Input.action_release(&"brawl_jump")
	check(IBMatchController.timeout_winner([2, 1], [100, 0]) == 0, "Timeout prioritizes stocks")
	check(IBMatchController.timeout_winner([1, 1], [50, 20]) == 1, "Timeout lower damage wins")
	check(IBMatchController.timeout_winner([1, 1], [20, 20]) == -1, "Timeout exact tie")
	check(IBMatchController.timeout_winner([0, 2, 2, 1], [0, 40, 30, 1]) == 2, "Four-seat timeout excludes eliminated seats and breaks ties by percent")
	check(IBMatchController.timeout_winner([1, 3, 3, 2], [0, 20, 20, 1]) == -1, "Four-seat timeout honors a tie among leaders")
	m.on_fighter_ko(a); m.on_fighter_ko(a); m.on_fighter_ko(b)
	m._physics_process(0.016)
	check(m._stocks == [0, 0], "Same-tick KOs batch and duplicates ignored")
	check(not m._ended_won and "tie" in m._result_reason, "Double KO grants no victory")
	m.queue_free()
	await get_tree().process_frame
	var training := FixtureMatch.new()
	training.cards = [card("one"), card("two")]
	add_child(training)
	training.setup({"training": true})
	training._vp.process_mode = Node.PROCESS_MODE_DISABLED
	training.set_physics_process(false)
	training.on_fighter_ko(training._fighters[1]); training._physics_process(10)
	check(training._stocks == [3, 3] and training._end_overlay == null, "Training has unlimited stocks/time")
	check(not training._ai_enabled and training._run.practice, "Training is practice with idle dummy")
	training._fighters[1].damage_model.damage_percent = 100
	training._reset_training()
	check(training._fighters[1].damage_model.damage_percent == 0 and training._fighters[0].meter_ratio() == 1, "Training reset clears damage and refills meter")
	var touch = load("res://icon_brawl/scripts/input/ib_touch_controls.gd").new()
	add_child(touch)
	touch.setup([], {})
	touch.size = Vector2(960, 540)
	for region: Dictionary in touch._regions:
		check(Rect2(0, 0, 1, 1).encloses(region.rect), "Touch region remains on screen")
	touch._update_region(0, Vector2(149, 335))
	check(not Input.is_action_pressed(&"brawl_jump"), "Touch movement never jumps")
	touch.reset()
	touch.queue_free(); training.queue_free()
	await get_tree().process_frame
	failures += await load("res://tools/verify_brawl_movement.gd").new().run(self)
	failures += await load("res://tools/verify_brawl_balance.gd").new().run(self)
	failures += await load("res://tools/verify_brawl_fighters.gd").new().run(self)
	failures += await load("res://tools/verify_brawl_expansion.gd").new().run(self)
	failures += await load("res://tools/verify_brawl_motion.gd").new().run(self)
	failures += await load("res://tools/verify_brawl_identities.gd").new().run(self)
	await get_tree().create_timer(0.6).timeout
	for template: Node in UnitModelFactory._cache.values(): template.free()
	UnitModelFactory._cache.clear()
	AudioMgr.stop_music(0.0)
	print("BRAWL SLICE: %d checks; %d failures" % [checks, failures])
	AudioMgr.request_quit.call_deferred(1 if failures else 0)
