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
## drives the animator each frame; this pawn just hands it the per-frame move direction + intents.
##
## WEAPONS — the old-school arena redesign: no clips, no reloading. Two slots hold ABILITY weapons
## derived from the card's abilities (IAWeapon.from_card_ability): an ATTACK slot (the card's attack
## ability) and a DEFENSE slot (its defense ability). One slot is ACTIVE (swap with Q); the active
## weapon fires with LEFT-CLICK at its fire rate until the matching AMMO POOL runs dry. Ammo is held
## per type (MELEE / RANGED / SPELL) on the pawn — a sword draws melee ammo, a bow ranged, and energy hands
## spell. On death the pawn drops both abilities (elemental orbs) + an ammo orb for the active type; a
## picked-up orb replaces the walker's matching slot (equip_attack_weapon / equip_defense_weapon).
class_name IAPawn
extends CharacterBody3D

## Emitted for each pellet fired (so the world/HUD can react). `origin`/`dir` are the hitscan ray;
## `weapon` is the IAWeapon that fired (one resolved ray per strike).
signal shot_started(weapon: IAWeapon)

signal melee_sampled(weapon: IAWeapon, from_phase: float, to_phase: float, swing_id: int)

signal fired(origin: Vector3, dir: Vector3, weapon: IAWeapon)

## Which slot is currently active (fired by LEFT-CLICK).
enum Slot { ATTACK, DEFENSE }

## Movement speed floor + per-card-speed scale (card.speed → m/s), so a faster Icon runs faster.
const MOVE_SPEED_BASE: float = 5.0
const MOVE_SPEED_PER_SPEED: float = 0.4
const HP_MULTIPLIER := 10
const WeaponVisual = preload("res://icon_arena/scripts/render/ia_weapon_visual.gd")
const SpellPose = preload("res://icon_arena/scripts/render/ia_spell_pose.gd")

# --- identity / stats (from IconUnitProfile) ---
var definition: CardDefinition = null
var is_player: bool = false
var max_hp: int = 10 * HP_MULTIPLIER
var current_hp: int = max_hp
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
## The ATTACK-slot ability weapon (card attack ability) and DEFENSE-slot ability weapon (defense ability).
var attack_weapon: IAWeapon = null
var defense_weapon: IAWeapon = null
## Which slot is active. The active weapon is whichever slot this points at (see the active_weapon getter).
var active_slot: Slot = Slot.ATTACK
## The currently-wielded weapon (read-only view over the active slot).
var active_weapon: IAWeapon:
	get:
		return defense_weapon if active_slot == Slot.DEFENSE else attack_weapon

# --- ammo (per type: MELEE / RANGED / SPELL) ---
var _ammo: Dictionary = {}

# --- runtime ---
var _model: Node3D = null
var _animator: HumanoidAnimator = null    # null for primitive models — null-check every use
var _motor: CharacterMotor = null         # shared locomotion core (AIM facing)
var _back_attachment: Node3D = null       # holster anchor on the pawn's back
var _held_visual: Node3D
var _hand_mounts: Dictionary = {}
var _spell_pose: SpellPose
var _spell_energy: Array[Node3D] = []
var _weapon_first_person := false
var _weapon_zoomed := false
var _holster_model: Node3D = null         # the slung (inactive-slot) weapon's placeholder model
var _fire_cd: float = 0.0                  # seconds until the next shot is allowed
var _aim_dir: Vector3 = Vector3.FORWARD    # world-space aim direction shots travel (set by input)
var _alive: bool = true
const MELEE_START := 0.28
const MELEE_END := 0.52
var _attack_weapon: IAWeapon
var _attack_elapsed := 0.0
var _attack_duration := 0.0
var _contact_started := false
var _swing_id := 0



# ---------------------------------------------------------------------------
# Construction
# ---------------------------------------------------------------------------

## Configure this pawn from an Icon card via the shared profile. Builds the body collider, the visual
## (humanoid or primitive), the back-holster anchor, the shared locomotion motor, and the ammo pools.
func setup(card: CardDefinition) -> void:
	definition = card
	var profile: IconUnitProfile = IconUnitProfile.from_card(card)
	max_hp = maxi(profile.hp, 1) * HP_MULTIPLIER
	current_hp = max_hp
	max_shield = maxi(profile.shield_base, 0)
	current_shield = max_shield
	attack = maxi(profile.attack, 1)
	move_speed = MOVE_SPEED_BASE + float(maxi(profile.speed, 1)) * MOVE_SPEED_PER_SPEED

	_build_collider()
	_build_visual(card)
	_build_back_attachment()
	_build_motor()
	_reset_ammo()


func _build_collider() -> void:
	var shape := CapsuleShape3D.new()
	shape.radius = 0.4
	shape.height = 1.8
	var col := CollisionShape3D.new()
	col.shape = shape
	col.position = Vector3(0.0, 0.9, 0.0)  # capsule centred on the body, feet at y=0
	add_child(col)


func _build_visual(card: CardDefinition) -> void:
	var built: Dictionary = preload("res://shared/combat/icon_unit_visual.gd").build(card, -1, true)
	_model = built.get("model", null)
	_animator = built.get("animator", null)  # null for primitives — guarded everywhere below
	if _model != null:
		add_child(_model)
	var mounts: Dictionary = built.get("mounts", {})
	_back_attachment = mounts.get(&"Back")
	for mount_name: StringName in [&"LeftHand", &"RightHand"]:
		if mounts.has(mount_name):
			_hand_mounts[mount_name] = mounts[mount_name]
	if _animator != null and _animator.get_skeleton() != null and not _hand_mounts.is_empty():
		_spell_pose = SpellPose.new()
		_spell_pose.active = false
		_animator.get_skeleton().add_child(_spell_pose)
		_spell_pose.setup(self, _hand_mounts)


## A small Node3D anchored at the pawn's upper back where the holstered weapon's model hangs.
func _build_back_attachment() -> void:
	if _back_attachment != null: return
	_back_attachment = Node3D.new()
	_back_attachment.name = "BackAttachment"
	_back_attachment.position = Vector3(0.0, 1.3, 0.25)  # behind + above the torso
	add_child(_back_attachment)


## Build the shared locomotion motor in AIM facing mode. The body is the facing node (it turns to the
## aim yaw and strafes); the model is the crouch-squash node; the animator (null-safe) is driven by it.
func _build_motor() -> void:
	_motor = CharacterMotor.new()
	_motor.facing_mode = CharacterMotor.FacingMode.AIM
	_motor.move_speed = move_speed
	_motor.setup(self, self, _animator, null if _animator != null and _animator.has_state(HumanoidClipMap.CROUCH_IDLE) else _model)


## Reset every ammo pool to its starting amount.
func _reset_ammo() -> void:
	_ammo.clear()
	for atype: int in IAWeapon.ammo_types():
		_ammo[atype] = IAWeapon.start_ammo(atype)


# ---------------------------------------------------------------------------
# Weapons
# ---------------------------------------------------------------------------

## Derive both slots from this pawn's OWN card (attack ability → attack slot, defense ability → defense
## slot) and make the attack slot active. Called at spawn — a pawn starts "as itself".
func equip_from_card(card: CardDefinition) -> void:
	cancel_attack()
	attack_weapon = IAWeapon.from_card_ability(card, false)
	defense_weapon = IAWeapon.from_card_ability(card, true)
	active_slot = Slot.ATTACK
	_refresh_weapon_presentation()


## Replace the ATTACK slot with a picked-up ability weapon (from an elemental attack orb).
func equip_attack_weapon(w: IAWeapon) -> void:
	cancel_attack()
	attack_weapon = w
	_refresh_weapon_presentation()


## Replace the DEFENSE slot with a picked-up ability weapon (from an elemental defense orb).
func equip_defense_weapon(w: IAWeapon) -> void:
	cancel_attack()
	defense_weapon = w
	_refresh_weapon_presentation()


## Swap which slot is active (ATTACK ⇄ DEFENSE). No-op if the other slot is empty.
func swap_weapon() -> void:
	if active_slot == Slot.ATTACK and defense_weapon == null:
		return
	if active_slot == Slot.DEFENSE and attack_weapon == null:
		return
	cancel_attack()
	active_slot = Slot.DEFENSE if active_slot == Slot.ATTACK else Slot.ATTACK
	_refresh_weapon_presentation()


## The weapon slung on the back is whichever slot is NOT active.
func _holstered_weapon() -> IAWeapon:
	return attack_weapon if active_slot == Slot.DEFENSE else defense_weapon


## Rebuild the weapon meshes and the active spell’s palm effects when equipment changes.
func _refresh_weapon_presentation() -> void:
	if _holster_model != null:
		_holster_model.hide()
		_holster_model.queue_free()
		_holster_model = null
	var slung := _holstered_weapon()
	if slung != null and slung.ammo_type != Constants.AttackType.SPELL:
		_holster_model = WeaponVisual.new()
		_holster_model.setup(slung)
		_holster_model.scale = Vector3.ONE * 0.55
		_back_attachment.add_child(_holster_model)

	if _held_visual != null:
		_held_visual.hide()
		_held_visual.queue_free()
		_held_visual = null
	for energy: Node3D in _spell_energy:
		energy.hide()
		energy.queue_free()
	_spell_energy.clear()
	if is_spell_equipped():
		_attach_spell_energy(&"LeftHand", -1.0)
		_attach_spell_energy(&"RightHand", 1.0)
	elif active_weapon != null:
		_held_visual = WeaponVisual.new()
		_held_visual.setup(active_weapon)
		_held_visual.scale = Vector3.ONE if active_weapon.ammo_type == Constants.AttackType.MELEE else Vector3.ONE * 0.65
		var hand: Node3D = _hand_mounts.get(&"RightHand")
		if hand != null:
			hand.add_child(_held_visual)
		else:
			_held_visual.position = Vector3(0.35, 1.25, -0.4)
			add_child(_held_visual)
	_update_weapon_presentation()


func _attach_spell_energy(mount_name: StringName, side: float) -> void:
	var energy := WeaponVisual.spell_energy(active_weapon.element)
	var hand: Node3D = _hand_mounts.get(mount_name)
	if hand != null:
		energy.position = _spell_pose.palm_offset(hand)
		hand.add_child(energy)
	else:
		# Primitives have no hands. Keep an elemental cue beside the body.
		energy.position = Vector3(side * 0.24, 1.19, -0.46)
		add_child(energy)
	_spell_energy.append(energy)


func is_spell_equipped() -> bool:
	return active_weapon != null and active_weapon.ammo_type == Constants.AttackType.SPELL


func has_spell_hand_mounts() -> bool:
	return not _hand_mounts.is_empty()


func has_spell_arm_pose() -> bool:
	return _spell_pose != null and _spell_pose.has_arms()


func set_weapon_view(first_person: bool, zoomed: bool, camera: Camera3D) -> void:
	_weapon_first_person = first_person
	_weapon_zoomed = zoomed
	if _spell_pose != null:
		_spell_pose.view_camera = camera if first_person and not zoomed else null
	_update_weapon_presentation()


func _update_weapon_presentation() -> void:
	if _held_visual != null:
		_held_visual.visible = _alive and not _weapon_first_person
	var casting_stance := _alive and is_spell_equipped() and not _motor.is_rolling()
	if _spell_pose != null:
		_spell_pose.active = casting_stance
	var show_energy := casting_stance and (not _weapon_first_person or (has_spell_hand_mounts() and not _weapon_zoomed))
	for energy: Node3D in _spell_energy:
		energy.visible = show_energy
		energy.scale = Vector3.ONE * (0.75 if _weapon_first_person else 1.0)


# ---------------------------------------------------------------------------
# Ammo
# ---------------------------------------------------------------------------

## Rounds currently held for an ammo type (MELEE / RANGED / SPELL).
func ammo_for(atype: int) -> int:
	return int(_ammo.get(atype, 0))


## Ammo held for the ACTIVE weapon's type (the HUD readout).
func active_ammo() -> int:
	return ammo_for(active_weapon.ammo_type) if active_weapon != null else 0


## Add ammo to a type's pool (from an ammo orb).
func add_ammo(atype: int, amount: int) -> void:
	_ammo[atype] = ammo_for(atype) + maxi(amount, 0)


# ---------------------------------------------------------------------------
# Movement / aim (driven by the input component each frame)
# ---------------------------------------------------------------------------

## Set the yaw (radians) the body should face (the camera's yaw); the motor eases the body toward it.
func set_aim_yaw(yaw: float) -> void:
	if _motor != null:
		_motor.aim_yaw = yaw


## Set the world-space direction shots travel (the camera's forward, including pitch) so fire() traces
## along the crosshair rather than the body's flat heading.
func aim_direction() -> Vector3:
	return _aim_dir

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
	if not is_on_floor() or _motor.is_rolling(): return false
	cancel_attack()
	return _motor.try_roll(dir)


## Tick a non-controlled pawn (the dummies have no input driver): a stationary motor step settles it on
## the floor (so the animator sees it grounded) and plays the idle clip. A dead pawn holds its pose.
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

## True when the active weapon can fire: alive, has a weapon, cooldown elapsed, and ammo in its pool.
func can_fire() -> bool:
	return _alive and active_weapon != null and _attack_weapon == null and _fire_cd <= 0.0 and active_ammo() > 0 and (_motor == null or not _motor.is_rolling())


## Fire the active weapon: spends ONE round of its ammo type, plays the cast/attack clip, sets the
## fire-rate cooldown, and emits `fired` once per pellet (a shotgun sprays several). Returns true if a
## shot went out.
func fire() -> bool:
	if not can_fire():
		return false
	var w: IAWeapon = active_weapon
	_ammo[w.ammo_type] = ammo_for(w.ammo_type) - 1
	_fire_cd = 1.0 / maxf(w.fire_rate, 0.01)
	_play_fire_anim(w, _fire_cd)
	if _held_visual != null: _held_visual.strike(_fire_cd, _animator == null or w.ammo_type != Constants.AttackType.MELEE)
	if is_spell_equipped() and _spell_pose != null:
		_spell_pose.strike(_fire_cd)
	shot_started.emit(w)
	if w.ammo_type == Constants.AttackType.MELEE:
		_attack_weapon = w
		_attack_elapsed = 0.0
		_attack_duration = _fire_cd
		_contact_started = false
		_swing_id += 1
	else:
		_emit_shots(w)
	return true


## Actions keep their clip through recovery. Playback fits the unchanged card-derived cadence.
func _play_fire_anim(w: IAWeapon, duration: float) -> void:
	if _animator == null: return
	var choices: Array[StringName] = [HumanoidClipMap.CAST, HumanoidClipMap.ATTACK]
	if w.ammo_type == Constants.AttackType.MELEE:
		choices = [HumanoidClipMap.SWORD_A, HumanoidClipMap.ATTACK]
	elif w.ammo_type == Constants.AttackType.RANGED:
		choices = [HumanoidClipMap.GUN_SHOOT, HumanoidClipMap.ATTACK]
	for state: StringName in choices:
		if not _animator.has_state(state): continue
		if _animator.request_action(state, duration):
			var player := _animator.get_player()
			var clip := player.get_animation(_animator.clip_for(state))
			if clip != null: player.speed_scale = clip.length / maxf(duration, 0.01)
			return


## Cancel contact without refunding spent ammo or resetting cadence (no swap/roll exploit).
func cancel_attack() -> void:
	_attack_weapon = null
	_attack_elapsed = 0.0
	if _spell_pose != null: _spell_pose.cancel()
	if _animator != null and _alive: _animator.request_action(HumanoidClipMap.IDLE, 0.0)


func _advance_attack(delta: float) -> void:
	if _attack_weapon == null: return
	if not _alive or (_motor != null and _motor.is_rolling()):
		cancel_attack()
		return
	var before := _attack_elapsed / _attack_duration
	_attack_elapsed += delta
	var after := _attack_elapsed / _attack_duration
	if after >= MELEE_START and before <= MELEE_END:
		if not _contact_started:
			_contact_started = true
			# Existing observers receive one contact event; the world uses swept volume below.
			_emit_shots(_attack_weapon)
		melee_sampled.emit(_attack_weapon, clampf(before,MELEE_START,MELEE_END), clampf(after,MELEE_START,MELEE_END), _swing_id)
	if after >= 1.0: _attack_weapon = null


## Emit the hitscan ray(s) for a shot from the muzzle: `pellets` rays, each jittered inside the spread
## cone. A single-pellet weapon (rifle / sniper) fires straight down the aim direction.
func _emit_shots(w: IAWeapon) -> void:
	var origin: Vector3 = global_position + Vector3(0.0, 1.5, 0.0)
	var pellets: int = maxi(w.pellets, 1)
	for _i: int in pellets:
		var dir: Vector3 = _aim_dir
		if w.spread_deg > 0.0:
			dir = _spread_dir(_aim_dir, w.spread_deg)
		fired.emit(origin, dir, w)


## A direction jittered within a cone of half-angle `deg` around `base` (shotgun spread).
func _spread_dir(base: Vector3, deg: float) -> Vector3:
	var t: Vector3 = base.normalized()
	var up: Vector3 = Vector3.UP if absf(t.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	var right: Vector3 = up.cross(t).normalized()
	var real_up: Vector3 = t.cross(right).normalized()
	var rad: float = deg_to_rad(deg)
	var a: float = tan(randf_range(-rad, rad))
	var b: float = tan(randf_range(-rad, rad))
	return (t + right * a + real_up * b).normalized()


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
	cancel_attack()
	_alive = false
	_update_weapon_presentation()
	velocity = Vector3.ZERO
	if _animator != null and _animator.has_state(HumanoidClipMap.DEATH):
		_animator.set_dead(true)


## Reset to full and stand back up at the spawn point — the bootstrap keeps the shooting loop testable.
func respawn() -> void:
	cancel_attack()
	current_hp = max_hp
	current_shield = max_shield
	_alive = true
	_update_weapon_presentation()
	_fire_cd = 0.0
	velocity = Vector3.ZERO
	global_position = spawn_point
	_reset_ammo()
	if _animator != null:
		_animator.set_dead(false)


# ---------------------------------------------------------------------------
# Tick
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_advance_attack(delta)
	if is_spell_equipped(): _update_weapon_presentation()
	if _fire_cd > 0.0:
		_fire_cd -= delta
