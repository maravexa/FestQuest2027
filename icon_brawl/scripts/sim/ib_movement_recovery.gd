extends RefCounted
## Brawl-local recovery state. Input is sampled through hit-stop; simulation clocks freeze with it.
## Launch eligibility is independent of stun. Only fresh stage contacts can be teched.
const TECH_WINDOW := 0.18
const TECH_MIN_SPEED := 4.0
const DROP_TAP_WINDOW := 0.24
const AWAY_WINDOW := 0.13
const WALL_GRACE := 0.10
const WALL_SPEED := 7.5
const WALL_CONTROL_TIME := 0.10

var launched := false
var tech_time := 0.0
var away_time := 0.0
var away_direction := 0
var wall_time := 0.0
var wall_direction := 0
var wall_control_time := 0.0
var dropped_platform := -1
var _tap_support := -1
var _tap_time := 0.0
var _drop_support := -1
var _fresh_tech := false
var _fresh_away := false
var _contacts: Dictionary = {}
var _wall_key := ""
var _used_wall := ""
var _used_wall_x := 0.0
var _separated_after_jump := false
var tech_count := 0
var wall_jump_count := 0

func capture(fighter) -> void:
	var intent = fighter.input
	if intent == null: return
	if intent.shield_pressed:
		tech_time = TECH_WINDOW
		_fresh_tech = true
	if intent.horizontal_pressed != 0:
		away_direction = intent.horizontal_pressed
		away_time = AWAY_WINDOW
		_fresh_away = true
	# A short release drops. A held crouch or a directional action cancels the tap.
	if (intent.jump_pressed or intent.weak_pressed or intent.strong_pressed or intent.special_pressed
		or intent.grab_pressed or intent.dodge_pressed or intent.shield_pressed or intent.up_held):
		_tap_support = -1
		_drop_support = -1
		return
	if intent.down_pressed:
		var support := support_index(fighter)
		if fighter._free_for_recovery() and support >= 0 and fighter.stage.stage_def.is_pass_through(support):
			_tap_support = support
			_tap_time = DROP_TAP_WINDOW
	if _tap_support >= 0 and not intent.down_held:
		if _tap_time > 0.0 and support_index(fighter) == _tap_support:
			_drop_support = _tap_support
		_tap_support = -1

func tick(fighter, delta: float) -> void:
	if not _fresh_tech: tech_time = maxf(0.0, tech_time - delta)
	if not _fresh_away: away_time = maxf(0.0, away_time - delta)
	_tap_time = maxf(0.0, _tap_time - delta)
	_fresh_tech = false
	_fresh_away = false
	wall_time = maxf(0.0, wall_time - delta)
	wall_control_time = maxf(0.0, wall_control_time - delta)
	if _tap_support >= 0 and (_tap_time <= 0.0 or _tap_support != support_index(fighter)):
		_tap_support = -1
	if dropped_platform >= 0 and fighter.stage != null:
		var rect: Vector4 = fighter.stage.platform_rect(dropped_platform)
		if fighter.global_position.y < rect.y - rect.w - 0.04 or absf(fighter.global_position.x - rect.x) > rect.z + 0.5:
			dropped_platform = -1
	if not _used_wall.is_empty() and absf(fighter.global_position.x - _used_wall_x) > 0.55:
		_separated_after_jump = true

func support_index(fighter) -> int:
	if fighter.stage == null or not fighter.is_on_floor(): return -1
	for i: int in fighter.get_slide_collision_count():
		var hit: KinematicCollision3D = fighter.get_slide_collision(i)
		if hit.get_normal().y > 0.7:
			var index: int = fighter.stage.platform_index(hit.get_collider())
			if index >= 0: return index
	# Floor snap can keep the body grounded without reporting a slide contact.
	var below := KinematicCollision3D.new()
	if fighter.test_move(fighter.global_transform, Vector3.DOWN * 0.08, below, fighter.safe_margin, false, 4):
		for i: int in below.get_collision_count():
			if below.get_normal(i).y > 0.7:
				var index: int = fighter.stage.platform_index(below.get_collider(i))
				if index >= 0: return index
	return -1

func try_drop(fighter) -> bool:
	if _drop_support < 0:
		return false
	var support := _drop_support
	_drop_support = -1
	if not fighter._free_for_recovery() or support_index(fighter) != support:
		return false
	dropped_platform = support
	fighter.velocity.y = -2.0
	fighter._jump_buffer_time = 0.0
	return true

## Preserve the approach for a buffered away press on the actual contact tick.
## Otherwise steering away could erase the collision before its wall-jump is evaluated.
func approaching_wall(fighter, delta: float) -> bool:
	if away_time <= 0.0 or fighter.is_on_floor() or fighter.stage == null: return false
	var hit := KinematicCollision3D.new()
	if not fighter.test_move(fighter.global_transform, fighter.velocity * delta, hit): return false
	var index: int = fighter.stage.platform_index(hit.get_collider())
	return index >= 0 and not fighter.stage.stage_def.is_pass_through(index) and absf(hit.get_normal().x) > 0.7 and int(signf(hit.get_normal().x)) == away_direction

func pending() -> bool:
	return (launched and tech_time > 0.0) or away_time > 0.0

func stage_contacts(fighter) -> Dictionary:
	var contacts: Dictionary = {}
	if fighter.stage == null: return contacts
	for i: int in fighter.get_slide_collision_count():
		var hit: KinematicCollision3D = fighter.get_slide_collision(i)
		var index: int = fighter.stage.platform_index(hit.get_collider())
		if index < 0: continue
		var normal := hit.get_normal()
		if absf(normal.x) < 0.9 and absf(normal.y) < 0.9: continue
		if fighter.stage.stage_def.is_pass_through(index) and normal.y < 0.9: continue
		# Only axis-aligned stage faces count, not capsule/box corner glancing contacts.
		var direction := Vector2i(int(signf(normal.x)), 0) if absf(normal.x) > 0.7 else Vector2i(0, int(signf(normal.y)))
		var key := "%d:%d:%d" % [index, direction.x, direction.y]
		contacts[key] = {"normal": Vector3(direction.x, direction.y, 0), "index": index, "point": hit.get_position()}
	return contacts

## Called after move_and_slide, using velocity saved BEFORE collision response.
func resolve(fighter, incoming: Vector3) -> bool:
	var current := stage_contacts(fighter)
	var impact := ""
	var speed := TECH_MIN_SPEED
	var keys := current.keys()
	keys.sort() # Deterministic equal-speed corner ties.
	for key: String in keys:
		var contact: Dictionary = current[key]
		var approach := -incoming.dot(contact.normal)
		if not _contacts.has(key) and approach >= speed:
			if impact.is_empty() or approach > speed:
				impact = key
				speed = approach
		if absf(contact.normal.x) > 0.7 and not fighter.stage.stage_def.is_pass_through(contact.index):
			if key == _used_wall and _separated_after_jump and not _contacts.has(key): _used_wall = ""
			_wall_key = key
			wall_direction = int(contact.normal.x)
			wall_time = WALL_GRACE
	_contacts = current
	var recovered := false
	if not impact.is_empty() and launched and tech_time > 0.0 and fighter._free_for_recovery():
		tech_time = 0.0
		fighter._do_tech()
		tech_count += 1
		recovered = true
	# Tech precedes the wall jump; its successful wall contact stays available this tick.
	if not fighter.is_on_floor() and wall_time > 0.0 and away_time > 0.0 and away_direction == wall_direction and _used_wall != _wall_key and fighter._free_for_recovery():
		fighter.velocity = Vector3(wall_direction * WALL_SPEED, fighter._jump_velocity, 0.0)
		fighter._set_facing(wall_direction)
		fighter._jump_buffer_time = 0.0
		fighter._buffered_action = IBFighter.BufferAction.NONE
		fighter._buffer_time = 0.0
		away_time = 0.0
		wall_control_time = WALL_CONTROL_TIME
		_used_wall = _wall_key
		_separated_after_jump = false
		# Keep the contacted face position for genuine separation, including grace jumps.
		if current.has(_wall_key): _used_wall_x = current[_wall_key].point.x
		else: _used_wall_x = fighter.global_position.x - wall_direction * 0.45
		wall_jump_count += 1
		recovered = true
	if fighter.is_on_floor() and fighter._hitstun_time <= 0.0:
		launched = false
		wall_time = 0.0
	if recovered:
		fighter._buffered_action = IBFighter.BufferAction.NONE
		fighter._buffer_time = 0.0
	return recovered

func clear_input(fighter) -> void:
	tech_time = 0.0
	away_time = 0.0
	away_direction = 0
	wall_time = 0.0
	wall_direction = 0
	wall_control_time = 0.0
	dropped_platform = -1
	_tap_support = -1
	_tap_time = 0.0
	_drop_support = -1
	_fresh_tech = false
	_fresh_away = false
	_wall_key = ""
	# Existing contact after suspension is not a new impact.
	_contacts = stage_contacts(fighter)
	if fighter.stage != null: fighter.stage.clear_one_way_exceptions(fighter)

func reset(fighter) -> void:
	clear_input(fighter)
	launched = false
	_used_wall = ""
	_separated_after_jump = false
	_contacts.clear()
