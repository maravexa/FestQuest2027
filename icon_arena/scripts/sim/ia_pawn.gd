## IAPawn — a single Icon Arena operative: a CharacterBody3D shooter unit built from an Icon card.
##
## Derives its combat profile from the card via the shared IconUnitProfile (HP, shield, attack, speed) —
## it never re-derives stats. Its visual is IconUnitProfile.build_unit_visual (a humanoid GLB when the
## card maps one, else a primitive); the HumanoidAnimator is null for primitives, so EVERY animator hook
## is null-checked. Movement is code-driven (move/strafe/jump) and fed to the animator each frame.
##
## Two weapon slots: an ACTIVE weapon and a HOLSTERED weapon whose model is parented to a back
## attachment Node3D (so the spare reads as slung across the operative's back). swap() exchanges them.
## A dual_wield flag mirrors the active weapon into a second copy (zoom is suppressed while dual-wielding).
## fire() is a placeholder hitscan: it spends a round and reports the muzzle ray (no projectile yet).
class_name IAPawn
extends CharacterBody3D

## Emitted when this pawn fires (so the world/HUD can react). `origin`/`dir` are the hitscan ray;
## `weapon` is the IAWeapon that fired.
signal fired(origin: Vector3, dir: Vector3, weapon: IAWeapon)

## Gravity (m/s²) and jump launch speed (m/s) — arcade values, tuned for a snappy shooter feel.
const GRAVITY: float = 24.0
const JUMP_SPEED: float = 9.0
## Movement speed floor + per-card-speed scale (card.speed → m/s), so a faster Icon runs faster.
const MOVE_SPEED_BASE: float = 5.0
const MOVE_SPEED_PER_SPEED: float = 0.4
## How fast the body yaws to face the aim direction.
const TURN_LERP: float = 18.0

# --- identity / stats (from IconUnitProfile) ---
var definition: CardDefinition = null
var is_player: bool = false
var max_hp: int = 10
var current_hp: int = 10
var max_shield: int = 0
var current_shield: int = 0
var attack: int = 1
var move_speed: float = MOVE_SPEED_BASE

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
var _back_attachment: Node3D = null       # holster anchor on the pawn's back
var _holster_model: Node3D = null         # the slung weapon's placeholder model
var _fire_cd: float = 0.0                  # seconds until the next shot is allowed
var _aim_yaw: float = 0.0                  # facing the camera/input drives the body to
var _alive: bool = true


# ---------------------------------------------------------------------------
# Construction
# ---------------------------------------------------------------------------

## Configure this pawn from an Icon card via the shared profile. Builds the body collider, the visual
## (humanoid or primitive), and the back-holster anchor.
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
	dual_wield = false
	_refresh_holster_model()


## Swap the active and holstered weapons (the spare comes off the back; the previous active goes onto it).
func swap_weapon() -> void:
	if holstered_weapon == null:
		return
	var tmp: IAWeapon = active_weapon
	active_weapon = holstered_weapon
	holstered_weapon = tmp
	# Swapping disables a dual-wield carried by the previous active weapon.
	dual_wield = false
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

## Set the yaw (radians) the body should face (the camera's yaw); the body eases toward it.
func set_aim_yaw(yaw: float) -> void:
	_aim_yaw = yaw


## Apply a planar move (in the pawn's own yaw frame: +x = right strafe, -z = forward), an optional jump,
## and gravity. `move_input` is a Vector2 (x = strafe, y = forward, each -1..1). Call from the input
## component's physics step; it moves the body and drives the animator.
func step_movement(move_input: Vector2, jump_pressed: bool, delta: float) -> void:
	if not _alive:
		return
	# Ease the body to face the aim yaw.
	rotation.y = lerp_angle(rotation.y, _aim_yaw, clampf(TURN_LERP * delta, 0.0, 1.0))

	var basis := Basis(Vector3.UP, rotation.y)
	var wish := basis * Vector3(move_input.x, 0.0, -move_input.y)
	var planar := Vector2(wish.x, wish.z)
	if planar.length() > 1.0:
		planar = planar.normalized()
	velocity.x = planar.x * move_speed
	velocity.z = planar.y * move_speed

	if is_on_floor():
		if jump_pressed:
			velocity.y = JUMP_SPEED
		elif velocity.y < 0.0:
			velocity.y = 0.0
	else:
		velocity.y -= GRAVITY * delta

	move_and_slide()
	_drive_animator(delta)


## Feed the animator this frame's locomotion (no-op when the model is a primitive).
func _drive_animator(delta: float) -> void:
	if _animator == null:
		return
	var planar_speed: float = Vector2(velocity.x, velocity.z).length()
	_animator.tick(planar_speed, is_on_floor(), velocity.y, delta)


# ---------------------------------------------------------------------------
# Firing (placeholder hitscan)
# ---------------------------------------------------------------------------

## True when the active weapon can fire (a round is chambered and the fire-rate cooldown has elapsed).
func can_fire() -> bool:
	return _alive and active_weapon != null and active_weapon.can_fire() and _fire_cd <= 0.0


## Placeholder hitscan fire: spends a round, plays the cast/attack clip if the rig has one, sets the
## fire-rate cooldown, and emits `fired` with the muzzle ray. Returns true if a shot went out. No
## projectile / actual damage trace yet — that lands after the bootstrap.
func fire() -> bool:
	if not can_fire():
		return false
	if not active_weapon.consume_round():
		return false
	_fire_cd = 1.0 / maxf(active_weapon.fire_rate, 0.01)
	if _animator != null:
		if _animator.has_state(HumanoidClipMap.CAST):
			_animator.request_action(HumanoidClipMap.CAST, 0.0)
		elif _animator.has_state(HumanoidClipMap.ATTACK):
			_animator.request_action(HumanoidClipMap.ATTACK, 0.0)
	var origin: Vector3 = global_position + Vector3(0.0, 1.5, 0.0)
	var dir: Vector3 = -global_transform.basis.z
	fired.emit(origin, dir, active_weapon)
	return true


## Reload the active weapon (discards the partial clip — see IAWeapon.reload).
func reload() -> bool:
	if active_weapon == null:
		return false
	return active_weapon.reload()


# ---------------------------------------------------------------------------
# Damage / death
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
	if _animator != null and _animator.has_state(HumanoidClipMap.DEATH):
		_animator.set_dead(true)


# ---------------------------------------------------------------------------
# Tick
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if _fire_cd > 0.0:
		_fire_cd -= delta
