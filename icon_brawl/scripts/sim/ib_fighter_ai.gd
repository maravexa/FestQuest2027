## IBFighterAI — the reactive opponent brain for an Icon Brawl fighter.
##
## Produces the SAME intent fields as IBPlayerInput (move_x, jump_pressed, the attack / dodge / grab edges,
## shield_held, …) so the fighter drives an AI through the EXACT same code path it uses for a human. That
## means the AI gets DI, shielding, dodging, grabbing, the input buffer, smash charge and ledge recovery for
## free — decide() just chooses which "buttons" to press each frame from the match situation.
##
## decide(me, foe, stage, enabled, delta) reads both fighters' states (distance, the foe's attack phase,
## whether it is shielding) and the stage (for recovery / DI) and sets the intent fields. Held intents
## (move_x, shield_held, the aim modifiers) are recomputed every frame; the one-shot edges (…_pressed) are
## cleared each frame and set only on the frame the AI commits, gated by an action cooldown so it never mashes.
##
## Easy has a slower approach and a readable attack rhythm. Normal through Expert
## use the full defensive and punish reactions. Untyped `me` / `foe` avoid a cyclic class_name dependency with IBFighter.
class_name IBFighterAI
extends IBPlayerInput

# --- ranges (world X) the decisions key off ---
## Within this of a foe whose attack is LIVE → defend (shield / dodge).
const THREAT_RANGE: float = 2.4
## Within this of a foe stuck in attack RECOVERY → dash in and punish.
const PUNISH_RANGE: float = 3.0
## Within this of a SHIELDING foe → grab it.
const GRAB_RANGE: float = 1.7
## Within this → close enough to land an attack.
const ATTACK_RANGE: float = 1.7
## Closer than this with nothing better to do → back off and re-space.
const SPACING_MIN: float = 1.0
const EASY_APPROACH := 0.48
const EASY_WINDUP := 0.48
const EASY_RECOVERY := 0.95

enum Drill { IDLE, JUMP, GUARD, COMBAT }
var drill := Drill.COMBAT
var difficulty: int = 2
## Min seconds between offensive commitments (set from difficulty when an attack/grab fires).
var _action_cd: float = 0.0
## The last attack kind chosen (to vary moves and dodge the staling penalty).
var _last_attack: int = -1
var _easy_opening := 0.0
var _tech_cd := 0.0
var _descent_platform := -1
var _descent_direction := 0


func set_difficulty(d: int) -> void:
	difficulty = clampi(d, 1, 4)


## Mirror of IBPlayerInput.attack_direction() (0 = side, 1 = up, 2 = down) so the fighter reads it the same.
func attack_direction() -> int:
	if up_held:
		return 1
	if down_held:
		return 2
	return 0


## Choose this frame's intents. Called once per physics frame by the fighter (in place of IBPlayerInput.poll).
func decide(me, foe, stage, enabled: bool, delta: float) -> void:
	_clear_edges()
	_tech_cd = maxf(0.0, _tech_cd - delta)
	if _action_cd > 0.0:
		_action_cd -= delta
	# Held intents reset each frame, recomputed below.
	move_x = 0.0
	shield_held = false
	up_held = false
	down_held = false
	if drill != Drill.COMBAT:
		jump_pressed = drill == Drill.JUMP and me.is_on_floor() and _action_cd <= 0.0
		if jump_pressed:
			_action_cd = 0.8
		shield_held = drill == Drill.GUARD
		return
	if not enabled or foe == null or not is_instance_valid(foe):
		return

	if me._held_by != null:
		if _action_cd <= 0.0:
			jump_pressed = true
			_action_cd = 0.14 + 0.055 * float(4 - difficulty)
		return

	var here: Vector3 = me.global_position
	var there: Vector3 = foe.global_position
	var dx: float = there.x - here.x
	var dy: float = there.y - here.y
	var dist: float = absf(dx)
	var to_foe: int = 1 if dx >= 0.0 else -1

	# 1. SURVIVAL — while stunned, DI toward the stage centre (up if low).
	if me.is_stunned():
		_easy_opening = 0.0
		_descent_platform = -1
		move_x = signf(_stage_center_x(stage) - here.x)
		up_held = here.y < _stage_floor_y(stage)
		return

	# Tech only after stun, once per deliberate attempt; never grant the AI a held auto-tech.
	if difficulty >= 2 and me._movement.launched and _tech_cd <= 0.0 and me.test_move(me.global_transform, me.velocity * 0.14):
		_tech_cd = 0.35
		shield_pressed = _alert()
	# An elevated solid roof cannot be dropped through. Keep walking off its useful
	# edge until the entire capsule is below it; Down prevents an accidental ledge regrab.
	if _descent_platform >= 0:
		var roof: Vector4 = stage.platform_rect(_descent_platform)
		if here.y + 1.8 < roof.y - roof.w - 0.05 or (me.is_on_floor() and me._movement.support_index(me) != _descent_platform):
			_descent_platform = -1
		else:
			move_x = float(_descent_direction)
			down_held = true
			return
	# Away edges use the same wall/grace eligibility as a player's stick flick.
	if me._movement.wall_time > 0.0 and not me.is_on_floor():
		horizontal_pressed = me._movement.wall_direction
		move_x = float(horizontal_pressed)
		return

	# A fresh tap takes the one-way route to an opponent below.
	var support: int = me._movement.support_index(me)
	if support >= 0 and stage.stage_def.is_pass_through(support) and dy < -2.0:
		down_pressed = true
		return
	if support > 0 and not stage.stage_def.is_pass_through(support) and dy < -2.0:
		var roof: Vector4 = stage.platform_rect(support)
		var floor_x: float = stage.main_floor_top().x
		var half_width: float = stage.main_floor_half_width()
		var best_cost := INF
		for direction: int in [-1, 1]:
			var edge := roof.x + direction * roof.z
			var cost := absf(edge - there.x) + (100.0 if absf(edge - floor_x) > half_width else 0.0)
			if cost < best_cost:
				best_cost = cost
				_descent_direction = direction
		_descent_platform = support
		move_x = float(_descent_direction)
		down_held = true
		return

	# 2. ON A LEDGE — climb straight back onto the stage.
	if me.is_on_ledge():
		jump_pressed = true
		return

	# 3. RECOVERY — knocked off-stage: drift back, then double-jump / up-special to climb.
	if me.is_off_stage():
		move_x = signf(_stage_center_x(stage) - here.x)
		if here.y < _stage_floor_y(stage) - 0.5:
			if me.can_double_jump():
				jump_pressed = true
			else:
				up_held = true
				special_pressed = true  # up-special recovery boost (free even with no meter)
		return

	# On-stage neutral: keep facing the foe (so an attack swings the right way).
	me.ai_face(to_foe)

	if difficulty == 1:
		_beginner_intent(me, dist, dy, to_foe, delta)
		return

	# Charge a ranged special while the foe stays out of punish range.
	if me._charging and me._current_move.kind == 2:
		special_held = dist > 3.6 and absf(dy) < 1.1 and me.charge_ratio() < (0.38 + 0.1 * difficulty)
		return

	if _identity_cast(me, foe, dist, dy, to_foe):
		return

	# Zoners threaten at range when their projectile special is affordable.
	if me.archetype == "zoner" and me.meter_ratio() >= 0.4 and dist > 3.5 and dist < 12.0 and absf(dy) < 1.1:
		if _action_cd <= 0.0:
			_attack_with(2)
		return

	# 4. DEFEND — the foe's attack is live and close: shield, or (higher difficulty) roll away.
	if dist < THREAT_RANGE and foe.is_attack_active():
		if difficulty >= 3 and _coin(0.45):
			dodge_pressed = true
			move_x = float(-to_foe)
		else:
			shield_held = true
		return

	# 5. WHIFF-PUNISH — the foe is stuck in attack recovery: dash in and hit it (the big reward for a read).
	if dist < PUNISH_RANGE and foe.is_attack_recovering():
		if dist < ATTACK_RANGE and _action_cd <= 0.0:
			_attack_with(1)  # a strong punish
		else:
			move_x = float(to_foe)
		return

	# 6. ANTI-SHIELD — the foe is turtling behind its shield: grab it.
	if dist < GRAB_RANGE and foe.is_shielding() and _action_cd <= 0.0:
		grab_pressed = true
		_action_cd = _action_gap()
		return

	# 7. ATTACK — in range and the foe is open: a varied attack (and only if "alert", a difficulty gate).
	if dist < ATTACK_RANGE and _action_cd <= 0.0 and _alert():
		up_held = dy > 1.05
		down_held = not me.is_on_floor() and dy < -0.8
		_attack_with(_pick_attack(me))
		return

	# 8. APPROACH / SPACE — close the gap, or make room if crowding with nothing to do; hop at a foe above.
	if dist > ATTACK_RANGE * 0.85:
		move_x = float(to_foe)
	elif dist < SPACING_MIN:
		move_x = float(-to_foe)
	if dy > 2.5 and me.is_on_floor() and _coin(0.04):
		jump_pressed = true


func _identity_cast(me, foe, distance: float, height: float, direction: int) -> bool:
	if me.identity_specials.is_empty() or _action_cd > 0.0 or not me._free_for_recovery():
		return false
	var slot := -1
	if me.archetype == "zoner":
		if foe.is_attack_active() and distance < 1.65 and difficulty >= 3:
			slot = 3
		elif absf(height) < 1.4 and distance >= 3.0 and distance < 8.5:
			slot = 0 if distance > 4.6 else 1
		elif height > 1.3 and distance < 1.8:
			slot = 2
	elif me.definition.id in [&"tf_slippin_cyd", &"tf_sliding_christian"]:
		if not me.is_on_floor() and height < -1.6 and distance < 1.0:
			slot = 3
		elif distance > 3.0 and distance < 5.0 and absf(height) < 0.8 and _coin(0.10):
			slot = 1
	elif me.definition.id == &"il_blademaster_rio" and distance < 1.95:
		if foe.is_attack_active() and difficulty >= 3:
			slot = 3
		elif _coin(0.12):
			slot = 2 if height > 0.85 else 1
	if slot < 0 or not me.special.available(me.identity_specials[slot]):
		return false
	if slot == 1: move_x = float(direction)
	up_held = slot == 2
	down_held = slot == 3
	_attack_with(2)
	_action_cd = maxf(_action_cd, 0.70)
	return true


func _beginner_intent(me, distance: float, height: float, direction: int, delta: float) -> void:
	if not me._free_for_recovery() or _action_cd > 0.0:
		_easy_opening = 0.0
		return
	if distance > ATTACK_RANGE:
		move_x = float(direction) * EASY_APPROACH
		_easy_opening = 0.0
		return
	_easy_opening += delta
	if _easy_opening < EASY_WINDUP:
		return
	_easy_opening = 0.0
	if absf(height) <= 1.7:
		up_held = height > 0.9
		down_held = not me.is_on_floor() and height < -0.8
		weak_pressed = true
		_action_cd = EASY_RECOVERY
	elif height > 1.7 and me.is_on_floor():
		jump_pressed = true
		_action_cd = EASY_RECOVERY


## Set the pressed edge for an attack `kind` (0 weak / 1 strong / 2 special), remember it, and start the gap.
func _attack_with(kind: int) -> void:
	match kind:
		1:
			strong_pressed = true
		2:
			special_pressed = true
		_:
			weak_pressed = true
	_last_attack = kind
	_action_cd = _action_gap()


## Pick a varied attack: occasionally the special (if meter affords it), often a strong, else a quick jab —
## avoiding an immediate repeat so the staling penalty stays low.
func _pick_attack(me) -> int:
	var roll: float = randf()
	if difficulty >= 2 and me.meter_ratio() >= 0.4 and roll < 0.2:
		return 2
	if roll < 0.55 and _last_attack != 1:
		return 1
	return 0


## Seconds between offensive commitments — higher difficulty presses the advantage faster.
func _action_gap() -> float:
	return clampf(0.6 - float(difficulty) * 0.1, 0.18, 0.6)


## A reaction-quality gate (lower difficulty sometimes lets an opening pass).
func _alert() -> bool:
	return randf() < clampf(0.4 + float(difficulty) * 0.15, 0.0, 1.0)


## Clear the one-shot edge intents at the start of each decision (set true only when committing).
func _clear_edges() -> void:
	up_pressed = false
	down_pressed = false
	shield_pressed = false
	horizontal_pressed = 0
	jump_pressed = false
	weak_pressed = false
	strong_pressed = false
	special_pressed = false
	dodge_pressed = false
	grab_pressed = false
	strong_held = false
	special_held = false


func _coin(p: float) -> bool:
	return randf() < p


func _stage_center_x(stage) -> float:
	return stage.main_floor_top().x if stage != null else 0.0


func _stage_floor_y(stage) -> float:
	return stage.main_floor_top().y if stage != null else 0.0


func reset() -> void:
	super.reset()
	_tech_cd = 0.0
	_action_cd = 0.0
	_easy_opening = 0.0
	_descent_platform = -1
	_descent_direction = 0
