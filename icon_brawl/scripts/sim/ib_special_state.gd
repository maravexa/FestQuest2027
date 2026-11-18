extends RefCounted
## Built-in identities compose a travel mode, timed defenses and the normal move FSM.
const Visual = preload("res://icon_brawl/scripts/render/ib_spell_visual.gd")
const WARD_CAPACITY := [0.0, 60.0, 80.0, 40.0]
const WARD_ABSORB := [0.0, 1.0, 0.8, 0.4]
const WARD_ELEMENT := [5, 1, 2, 0]

var cooldowns: Dictionary = {}
var ward := 0
var ward_points := 0.0
var ward_time := 0.0
var ward_regen_delay := 0.0
var parry := 0.0
var freeze := 0.0
var burn := 0.0
var burn_rate := 0.0
var air_mode := &""
var air_time := 0.0
var air_element := 5
var dive_hit: Dictionary = {}
var dive_height := 0.0
var hops := 0
var chain_left := 0
var _footstooled: Dictionary = {}
var _dive_touched: Dictionary = {}
var _auras: Dictionary = {}


func available(move: IBAttackDef) -> bool:
	return not cooldowns.has(move.id)


func commit(move: IBAttackDef) -> void:
	var cooldown: float = move.kit.get("cooldown", 0.0)
	if cooldown > 0.0:
		cooldowns[move.id] = cooldown
	chain_left = 2 if move.kit.get("action") == &"blade_chain" else 0


func tick(fighter: IBFighter, delta: float) -> void:
	for id: StringName in cooldowns.keys():
		cooldowns[id] -= delta
		if cooldowns[id] <= 0.0:
			cooldowns.erase(id)
	ward_time = maxf(0.0, ward_time - delta)
	ward_regen_delay = maxf(0.0, ward_regen_delay - delta)
	if ward_time <= 0.0:
		ward = 0
		ward_points = 0.0
	elif ward == 2 and ward_regen_delay <= 0.0:
		ward_points = minf(80.0, ward_points + 11.0 * delta)
	parry = maxf(0.0, parry - delta)
	freeze = maxf(0.0, freeze - delta)
	if burn > 0.0:
		var damage: Dictionary = absorb(burn_rate * minf(delta, burn), false)
		fighter.damage_model.add_damage(damage.damage)
		burn = maxf(0.0, burn - delta)
	air_time = maxf(0.0, air_time - delta)
	if air_time <= 0.0:
		cancel_air()
	sync_auras(fighter, visual_state())
	animate_auras(delta)


func apply_ailment(fighter: IBFighter, frost: float, fire: float, stun: float) -> void:
	if frost > 0.0:
		freeze = maxf(freeze, frost)
		cancel_air()
		var prior_stun := fighter._hitstun_time
		fighter._apply_hitstun(0.0, false)
		fighter._hitstun_time = maxf(prior_stun, fighter._hitstun_time)
		fighter.velocity = Vector3.ZERO
	if fire > 0.0:
		burn_rate = maxf(fire, burn_rate if burn > 0.0 else 0.0)
		burn = 2.0
	if stun > 0.0:
		fighter._hitstun_time = maxf(fighter._hitstun_time, stun)


func absorb(strength: float, is_projectile: bool) -> Dictionary:
	if ward == 0:
		return {"damage": strength}
	var kind := ward
	var absorbed: float = strength * float(WARD_ABSORB[kind])
	ward_points = maxf(0.0, ward_points - absorbed)
	ward_regen_delay = 0.7
	if ward_points <= 0.0:
		ward = 0
		ward_time = 0.0
	return {"damage": strength - absorbed, "reflect": is_projectile and kind == 1,
		"ward": kind}


func activate(fighter: IBFighter, move: IBAttackDef, hit: Dictionary) -> void:
	var kit := move.kit
	var action: StringName = kit.get("action", &"")
	if kit.has("air") and not fighter._recovery_used:
		_air_start(fighter, kit)
	match action:
		&"ward":
			ward = int(kit.ward)
			ward_points = WARD_CAPACITY[ward]
			ward_time = 5.0
			ward_regen_delay = 0.0
		&"parry":
			parry = move.active
		&"lightning", &"mist", &"healing", &"barrier":
			if fighter.match_ctrl != null:
				var center := fighter.global_position + Vector3.UP * 0.85
				var shape := Visual.FIELD
				var duration := 0.55
				var healing := action == &"healing"
				if action == &"lightning":
					shape = Visual.THUNDER
				elif action == &"barrier":
					shape = Visual.BARRIER
					duration = 7.0
				elif healing:
					duration = 2.15
				elif action == &"mist":
					duration = 0.85
				hit.follow_caster = healing or action == &"mist"
				hit.world_pos = center
				fighter.match_ctrl.spawn_spell_field(fighter, shape, center, hit, duration, healing)
				if shape == Visual.THUNDER:
					fighter.match_ctrl.present_cast(center + Vector3.UP * 2.0, int(hit.element), move.presentation)
		&"dive":
			if fighter.is_on_floor():
				_impact(fighter, hit, 0.0)
			else:
				air_mode = &"dive"
				air_time = 2.5
				dive_height = fighter.global_position.y
				dive_hit = hit
				_dive_touched.clear()
				fighter.velocity.y = -17.0
	sync_auras(fighter, visual_state())


func _air_start(fighter: IBFighter, kit: Dictionary) -> void:
	var mode: StringName = kit.air
	fighter._recovery_used = true
	fighter._jump_cut_time = 0.0
	var heading := signf(fighter.velocity.x)
	if is_zero_approx(heading):
		heading = signf(fighter.input.move_x) if absf(fighter.input.move_x) > 0.2 else float(fighter._facing)
	if mode == &"bounce":
		if not fighter._swing_grounded:
			fighter.velocity.x = heading * 5.5
			fighter.velocity.y = maxf(fighter.velocity.y, 7.8)
		return
	air_mode = mode
	air_time = kit.duration
	air_element = kit.get("element", 5)
	fighter.velocity.y = 10.5 if mode == &"footstool" else maxf(4.8, fighter.velocity.y)
	if mode == &"glide":
		fighter.velocity.x = heading * 5.0
	if mode == &"footstool":
		fighter._jumps_left = 0
		hops = 2
		_footstooled.clear()


func move(fighter: IBFighter, delta: float) -> void:
	if air_mode == &"float":
		fighter.velocity.y = maxf(fighter.velocity.y, -0.7)
	elif air_mode == &"glide":
		fighter.velocity.y = maxf(fighter.velocity.y, -2.0)
	elif air_mode == &"dive":
		fighter.velocity.y = minf(fighter.velocity.y, -17.0)
		return
	elif air_mode == &"footstool" and not fighter.is_on_floor() and hops > 0 and fighter.input.jump_pressed:
		hops -= 1
		fighter._jump_buffer_time = 0.0
		fighter.velocity.y = 10.5
	if air_mode in [&"float", &"glide"]:
		var steer: float = fighter.input.move_x
		if absf(steer) > 0.2:
			fighter.velocity.x = move_toward(fighter.velocity.x, steer * 6.8, delta * 42.0)
		elif air_mode == &"glide":
			var heading := signf(fighter.velocity.x) if absf(fighter.velocity.x) > 0.2 else float(fighter._facing)
			fighter.velocity.x = heading * maxf(4.2, absf(fighter.velocity.x))


func after_move(fighter: IBFighter, landed: bool, before: Vector3) -> void:
	if air_mode == &"dive":
		_dive_contacts(fighter, before)
	if landed and air_mode != &"":
		if air_mode == &"dive":
			_impact(fighter, dive_hit, maxf(0.0, dive_height - fighter.global_position.y))
		cancel_air()
	elif air_mode == &"footstool" and fighter.velocity.y <= 0.0 and fighter.match_ctrl != null:
		_footstool(fighter, before)


func _footstool(fighter: IBFighter, before: Vector3) -> void:
	for target: IBFighter in fighter.match_ctrl._fighters:
		var head := target.global_position.y + 1.55
		var id := target.get_instance_id()
		if target == fighter or target.is_invulnerable() or _footstooled.has(id):
			continue
		if absf(target.global_position.x - fighter.global_position.x) > 0.72:
			continue
		if before.y >= head - 0.04 and fighter.global_position.y <= head + 0.04:
			_footstooled[id] = true
			fighter.velocity.y = 10.2
			target.take_hit(fighter._attack_strength * 0.68, Vector3.DOWN, 0.85, true)
			fighter.match_ctrl.on_hit_connected(target.hurt_center(), 5)
			return


func _dive_contacts(fighter: IBFighter, before: Vector3) -> void:
	if fighter.match_ctrl == null or dive_hit.is_empty():
		return
	var start := before + Vector3.UP * 0.28
	var end := fighter.global_position + Vector3.UP * 0.28
	for target: IBFighter in fighter.match_ctrl._fighters:
		if fighter.match_ctrl.are_allies(fighter, target) or target.is_invulnerable() or _dive_touched.has(target.get_instance_id()):
			continue
		var point := target.hurt_center()
		var contact := Geometry3D.get_closest_point_to_segment(point, start, end)
		if contact.distance_squared_to(point) > 0.86 * 0.86:
			continue
		_dive_touched[target.get_instance_id()] = true
		var hit := dive_hit.duplicate(true)
		hit.world_pos = contact
		hit.attack_source = &"field"
		fighter.match_ctrl._resolver._apply_hit(fighter, hit, target)


func _impact(fighter: IBFighter, hit: Dictionary, distance: float) -> void:
	if hit.is_empty() or fighter.match_ctrl == null:
		return
	var crater := hit.duplicate(true)
	crater.radius = 1.05 + minf(distance * 0.27, 2.15)
	crater.strength *= 1.0 + minf(distance * 0.09, 0.85)
	crater.world_pos = fighter.global_position + Vector3.UP * 0.38
	crater.radial = true
	crater.prior_contacts = _dive_touched.duplicate()
	fighter.match_ctrl.spawn_spell_field(fighter, Visual.DIVE, crater.world_pos, crater, 0.24, false)


func cancel_air() -> void:
	air_mode = &""
	air_time = 0.0
	dive_hit = {}
	_dive_touched.clear()
	hops = 0
	_footstooled.clear()


func visual_state() -> Array:
	return [ward, clampf(ward_points / WARD_CAPACITY[ward], 0.0, 1.0) if ward > 0 else 0.0,
		int(freeze > 0.0) | (int(burn > 0.0) << 1) | (int(parry > 0.0) << 2) | (int(air_mode == &"glide" and air_element == 0) << 3)]


func sync_auras(fighter: IBFighter, sample: Array) -> void:
	var desired: Dictionary = {}
	var kind: int = sample[0]
	if kind > 0:
		desired[Visual.GREATER + kind - 1] = [WARD_ELEMENT[kind], 1.14 + float(sample[1]) * 0.31]
	var flags: int = sample[2]
	if flags & 1: desired[Visual.FROZEN] = [2, 1.05]
	if flags & 2: desired[Visual.BURN] = [0, 0.63]
	if flags & 4: desired[Visual.PARRY] = [5, 1.18]
	if flags & 8: desired[Visual.DISK] = [0, 1.35]
	for shape: int in _auras.keys():
		if not desired.has(shape):
			_auras[shape].hide()
			_auras[shape].queue_free()
			_auras.erase(shape)
	for shape: int in desired:
		var aura: Node3D = _auras.get(shape)
		if aura == null:
			aura = Visual.build(shape, desired[shape][0])
			fighter.add_child(aura)
			aura.position.y = 0.14 if shape == Visual.DISK else 0.9
			_auras[shape] = aura
		aura.scale = Vector3.ONE * float(desired[shape][1])


func animate_auras(delta: float) -> void:
	var disk: Node3D = _auras.get(Visual.DISK)
	if disk != null:
		disk.rotation.y += delta * 15.0


func reset(fighter: IBFighter) -> void:
	cooldowns.clear()
	ward = 0
	ward_time = 0.0
	ward_points = 0.0
	parry = 0.0
	freeze = 0.0
	burn = 0.0
	burn_rate = 0.0
	chain_left = 0
	cancel_air()
	sync_auras(fighter, visual_state())
