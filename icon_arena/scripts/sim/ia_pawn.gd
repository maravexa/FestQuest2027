## IAPawn — a single Icon Arena operative: a CharacterBody3D shooter unit built from an Icon card.
##
## Derives its combat profile from the card via the shared IconUnitProfile (HP, shield, attack, speed) —
## it never re-derives stats. Its visual is IconUnitProfile.build_unit_visual (a humanoid GLB when the
## card maps one, else a primitive); the HumanoidAnimator is null for primitives, so EVERY animator hook
## is null-checked.
##
## Locomotion is delegated to the shared CharacterMotor (the SAME component the FF27 overworld player
## uses), in AIM facing mode: the body always turns to face the camera/aim yaw and strafes, with the
## overworld's sprint / crouch / jump / dodge-roll feel. The motor squashes the model on crouch and
## drives the animator each frame; this pawn just hands it the per-frame move direction + intents from
## the input component.
##
## Two weapon slots: an ACTIVE weapon and a HOLSTERED weapon whose model is parented to a back
## attachment Node3D (so the spare reads as slung across the operative's back). swap() exchanges them.
## A dual_wield flag mirrors the active weapon into a second copy: the primary fires from the right
## hand (fire), the off-hand from the left (fire_offhand), each with its own cooldown; zoom is
## suppressed while dual-wielding. fire() is a hitscan that spends a round and reports the muzzle ray
## (origin + aim direction) via `fired` — the world turns that into a tracer + damage trace.
class_name IAPawn
extends CharacterBody3D

## Emitted when this pawn fires (so the world/HUD can react). `origin`/`dir` are the hitscan ray;
## `weapon` is the IAWeapon that fired.
signal fired(origin: Vector3, dir: Vector3, weapon: IAWeapon)

## Movement speed floor + per-card-speed scale (card.speed → m/s), so a faster Icon runs faster. This
## feeds the motor's base walk speed; sprint/crouch multipliers then layer on top in the motor.
const MOVE_SPEED_BASE: float = 5.0
const MOVE_SPEED_PER_SPEED: float = 0.4

# --- identity / stats (from IconUnitProfile) ---
var definition: CardDefinition = null
var is_player: bool = false
var max_hp: int = 10
var current_hp: int = 10
var max_shield: int = 0
var current_shield: int = 0
var attack: int = 1
var move_speed: float = MOVE_SPEED_BASE

# --- match scoring / spawn ---
## Kills scored by this pawn and times it has died — read by the TAB scoreboard.
var kills: int = 0
var deaths: int = 0
## Where this pawn (re)spawns; set by the world at spawn time.
var spawn_point: Vector3 = Vector3.ZERO

# --- weapons ---
## The currently-wielded weapon.
var active_weapon: IAWeapon = null
## The slung (back-holstered) weapon; its model lives on _back_attachment.
var holstered_weapon: IAWeapon = null
## When true the pawn carries two copies of the active weapon; zoom is suppressed (input enforces it too).
var dual_wield: bool = false

# --- runtime ---
var _model: Node3D = null
var _animator: HumanoidAnimator = null    # null for primitive models — null-check every use
var _motor: CharacterMotor = null         # shared locomotion core (AIM facing)
var _back_attachment: Node3D = null       # holster anchor on the pawn's back
var _holster_model: Node3D = null         # the slung weapon's placeholder model
var _fire_cd: float = 0.0                  # seconds until the next primary shot is allowed
var _offhand_cd: float = 0.0               # seconds until the next off-hand (dual-wield) shot is allowed
var _aim_dir: Vector3 = Vector3.FORWARD    # world-space aim direction shots travel (set by input from the camera)
var _alive: bool = true


# ---------------------------------------------------------------------------
# Construction
# ---------------------------------------------------------------------------

## Configure this pawn from an Icon card via the shared profile. Builds the body collider, the visual
## (humanoid or primitive), the back-holster anchor, and the shared locomotion motor.
func setup(card: CardDefinition) -> void:
	definition = card
	var profile: IconUnitProfile = IconUnitProfile.from_card(card)
	max_hp = maxi(profile.hp, 1)
	current_hp = max_hp
	max_shield = maxi(profile.shield_base, 0)
	current_shield = max_shield
	attack = maxi(profile.attack, 1)
	move_speed = MOVE_SPEED_BASE + float(maxi(profile.speed, 1)) * MOVE_SPEED_PER_SPEED

	_build_collider()
	_build_visual(card)
	_build_back_attachment()
	_build_motor()


func _build_collider() -> void:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.4
	shape.height = 1.8
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(0.0, 0.9, 0.0)  # capsule centred on the body, feet at y=0
	add_child(col)


func _build_visual(card: CardDefinition) -> void:
	var built: Dictionary = IconUnitProfile.build_unit_visual(card)
	_model = built.get("model", null)
	_animator = built.get("animator", null)  # null for primitives — guarded everywhere below
	if _model != null:
		add_child(_model)


## A small Node3D anchored at the pawn's upper back where the holstered weapon's model hangs.
func _build_back_attachment() -> void:
	_back_attachment = Node3D.new()
	_back_attachment.name = "BackAttachment"
	_back_attachment.position = Vector3(0.0, 1.3, 0.25)  # behind + above the torso
	add_child(_back_attachment)


## Build the shared locomotion motor in AIM facing mode. The body is the facing node (it turns to the
## aim yaw and strafes); the model is the crouch-squash node; the animator (null-safe) is driven by the
## motor. Stamina hooks stay at their unlimited defaults — an arcade shooter never tires.
func _build_motor() -> void:
	_motor = CharacterMotor.new()
	_motor.facing_mode = CharacterMotor.FacingMode.AIM
	_motor.move_speed = move_speed
	_motor.setup(self, self, _animator, _model)


# ---------------------------------------------------------------------------
# Weapons
# ---------------------------------------------------------------------------

## Equip the active + holstered weapons (fresh instances). Rebuilds the back-holster model and clears
## the dual-wield flag (re-set it via set_dual_wield after equipping a dual-wieldable active weapon).
func equip(active: IAWeapon, holstered: IAWeapon) -> void:
	active_weapon = active
	holstered_weapon = holstered
	if active_weapon != null:
		active_weapon.ensure_loaded()
	if holstered_weapon != null:
		holstered_weapon.ensure_loaded()
	# A dual-wieldable active weapon is carried in both hands (so RIGHT-CLICK fires the off-hand);
	# a non-dual weapon keeps RIGHT-CLICK as aim-down-sights zoom.
	set_dual_wield(true)
	_refresh_holster_model()


## Swap the active and holstered weapons (the spare comes off the back; the previous active goes onto it).
func swap_weapon() -> void:
	if holstered_weapon == null:
		return
	var tmp: IAWeapon = active_weapon
	active_weapon = holstered_weapon
	holstered_weapon = tmp
	# Re-evaluate dual-wield for the new active weapon (on for a dual-wieldable sidearm, off otherwise).
	set_dual_wield(true)
	_refresh_holster_model()


## Toggle dual-wielding. Only valid when the active weapon is dual_wieldable; otherwise forced off.
func set_dual_wield(on: bool) -> void:
	dual_wield = on and active_weapon != null and active_weapon.dual_wieldable


## (Re)build the placeholder model slung on the back attachment for the holstered weapon. A cheap low-poly
## box stands in for the gun mesh (budget: one MeshInstance3D, explicit tessellation isn't needed for a box).
func _refresh_holster_model() -> void:
	if _holster_model != null and is_instance_valid(_holster_model):
		_holster_model.queue_free()
		_holster_model = null
	if holstered_weapon == null or _back_attachment == null:
		return
	var box := BoxMesh.new()
	box.size = Vector3(0.12, 0.12, 0.7)
	var mi := MeshInstance3D.new()
	mi.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.22, 0.24, 0.28)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_holster_model = mi
	_back_attachment.add_child(_holster_model)


## True if the active weapon can aim-down-sights right now (has a zoom FOV AND is not dual-wielded).
func can_zoom() -> bool:
	return active_weapon != null and active_weapon.can_zoom() and not dual_wield


# ---------------------------------------------------------------------------
# Movement / aim (driven by the input component each frame)
# ---------------------------------------------------------------------------

## Set the yaw (radians) the body should face (the camera's yaw); the motor eases the body toward it.
func set_aim_yaw(yaw: float) -> void:
	if _motor != null:
		_motor.aim_yaw = yaw


## Set the world-space direction shots travel (the camera's forward, including pitch) so fire() traces
## along the crosshair rather than the body's flat heading.
func set_aim_dir(dir: Vector3) -> void:
	if dir.length_squared() > 0.0001:
		_aim_dir = dir.normalized()


## Advance one physics frame of locomotion via the shared motor: `move_dir` is the world-space desired
## travel direction (zero = idle), with the held sprint/crouch intents and a just-pressed jump. Drives
## the animator too. No-op while dead.
func step_locomotion(move_dir: Vector3, sprint: bool, crouch: bool, jump_pressed: bool, delta: float) -> void:
	if not _alive or _motor == null:
		return
	_motor.step(move_dir, sprint, crouch, jump_pressed, delta)
	_motor.sync_animator(delta)


## Start a dodge roll in `dir` (shared overworld feel via the motor). Returns true if it started.
func try_roll(dir: Vector3) -> bool:
	if not _alive or _motor == null:
		return false
	return _motor.try_roll(dir)


## Tick a non-controlled pawn (the dummies have no input driver): a stationary motor step settles it on
## the floor (so the animator sees it grounded) and plays the idle clip. A dead pawn just holds its
## death pose.
func idle_tick(delta: float) -> void:
	if _motor == null:
		return
	if _alive:
		_motor.step(Vector3.ZERO, false, false, false, delta)
	_motor.sync_animator(delta)


## Show/hide this pawn's body model — used to hide the local player's own model in first-person view.
func set_model_visible(v: bool) -> void:
	if _model != null:
		_model.visible = v


# ---------------------------------------------------------------------------
# Firing (hitscan)
# ---------------------------------------------------------------------------

## True when the active weapon can fire the primary (a round is chambered and the cooldown has elapsed).
func can_fire() -> bool:
	return _alive and active_weapon != null and active_weapon.can_fire() and _fire_cd <= 0.0


## Primary fire (right hand). Spends a round, plays the cast/attack clip, sets the fire-rate cooldown,
## and emits `fired` with the muzzle ray. Returns true if a shot went out.
func fire() -> bool:
	if not can_fire():
		return false
	if not active_weapon.consume_round():
		return false
	_fire_cd = 1.0 / maxf(active_weapon.fire_rate, 0.01)
	_play_fire_anim()
	_emit_shot(1.0)
	return true


## Off-hand fire (left hand) — only while dual-wielding. Has its own cooldown so holding both buttons
## doubles the volume of fire; shares the active weapon's ammo pool (bootstrap).
func fire_offhand() -> bool:
	if not _alive or active_weapon == null or not dual_wield:
		return false
	if _offhand_cd > 0.0 or not active_weapon.can_fire():
		return false
	if not active_weapon.consume_round():
		return false
	_offhand_cd = 1.0 / maxf(active_weapon.fire_rate, 0.01)
	_play_fire_anim()
	_emit_shot(-1.0)
	return true


## Play the fire gesture on the rig (cast clip, else a generic attack). No-op without an animator/clip.
func _play_fire_anim() -> void:
	if _animator == null:
		return
	if _animator.has_state(HumanoidClipMap.CAST):
		_animator.request_action(HumanoidClipMap.CAST, 0.0)
	elif _animator.has_state(HumanoidClipMap.ATTACK):
		_animator.request_action(HumanoidClipMap.ATTACK, 0.0)


## Emit the hitscan ray for a shot. `side` (+1 right / -1 left) offsets the muzzle laterally so the two
## dual-wielded guns read as separate barrels; the direction is the aim direction (camera forward).
func _emit_shot(side: float) -> void:
	var lateral: Vector3 = global_transform.basis.x * (0.3 * side)
	var origin: Vector3 = global_position + Vector3(0.0, 1.5, 0.0) + lateral
	fired.emit(origin, _aim_dir, active_weapon)


## Reload the active weapon (discards the partial clip — see IAWeapon.reload).
func reload() -> bool:
	if active_weapon == null:
		return false
	return active_weapon.reload()


# ---------------------------------------------------------------------------
# Damage / death / respawn
# ---------------------------------------------------------------------------

## Apply incoming damage: shield soaks first, then HP. Returns true if this hit killed the pawn.
func take_damage(amount: int) -> bool:
	if not _alive or amount <= 0:
		return false
	var remaining: int = amount
	if current_shield > 0:
		var soaked: int = mini(current_shield, remaining)
		current_shield -= soaked
		remaining -= soaked
	if remaining > 0:
		current_hp -= remaining
	if current_hp <= 0:
		current_hp = 0
		_die()
		return true
	return false


func is_alive() -> bool:
	return _alive


func _die() -> void:
	_alive = false
	velocity = Vector3.ZERO
	if _animator != null and _animator.has_state(HumanoidClipMap.DEATH):
		_animator.set_dead(true)


## Reset to full and stand back up at the spawn point — the bootstrap keeps the shooting loop testable.
func respawn() -> void:
	current_hp = max_hp
	current_shield = max_shield
	_alive = true
	_fire_cd = 0.0
	_offhand_cd = 0.0
	velocity = Vector3.ZERO
	global_position = spawn_point
	if _animator != null:
		_animator.set_dead(false)
	if active_weapon != null:
		active_weapon.reload()


# ---------------------------------------------------------------------------
# Tick
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if _fire_cd > 0.0:
		_fire_cd -= delta
	if _offhand_cd > 0.0:
		_offhand_cd -= delta
