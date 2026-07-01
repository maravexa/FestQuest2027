class_name OverworldMagic
extends Node3D

## Overworld magical combat for the player, active whenever the Mage Staff is equipped. Mirrors the
## melee controller's left-mouse model, but casts purple spell projectiles instead of swinging:
##
##   - Press holds a glowing purple charge orb at the LEFT (free) casting hand; it grows from a small
##     bead up to half the player's height over CHARGE_TIME (2 s).
##   - Release fires a SpellProjectile sized to the orb's current size, from that hand. A quick tap
##     fires a small fast bolt; a full hold fires the big, slow-charged orb.
##   - The player can ABORT a charge with a right-click tap (no projectile) — see cancel(play_exit).
##
## Magic cost (PlayerVitals) is spent ONLY at the cast, scaling with charge — MAGIC_COST_FAST (4) for a
## 0-charge tap up to MAGIC_COST_FULL (20) for a full hold. Charging itself is free, so you can wind up
## with an empty pool; but if the pool can't cover the cost when you release, the spell FIZZLES (nothing
## spent, no projectile, the lower-the-hand EXIT plays). Damage also scales with charge.
##
## The HELD charge POSE is NOT driven here: PlayerController's shared upper-body stance overlay holds the
## `SPELL_CHARGE` pose on the arms while the legs keep walking at half speed (the same overlay the shield
## block uses — see PlayerController._update_stance). This module only plays the momentary one-shots:
## CAST (`Spell_Simple_Shoot`) on a successful fire, or SPELL_EXIT (lower the hand) on a fizzle / cancel.

## Equipping this item (TWO_HANDED slot) turns on magic mode; PlayerController routes left-mouse here.
const STAFF_ITEM: StringName = &"mage_staff"

const CHARGE_TIME: float = 2.0          # seconds to grow from min to max
const PLAYER_HEIGHT: float = 1.8
const MIN_DIAMETER: float = 0.18        # a quick-tap bead
const MAX_DIAMETER: float = PLAYER_HEIGHT * 0.5   # fully charged = half the player's height
const FAST_DAMAGE: int = 4              # damage of an uncharged tap
const MAX_DAMAGE: int = 12              # damage of a full charge
## Magic-point cost, scaling with charge: a 0-charge quick tap costs MAGIC_COST_FAST; a full charge
## costs MAGIC_COST_FULL. Spent ONLY at the cast (release) — charging is free, so you can wind up with
## an empty pool, but the spell fizzles if the pool can't cover the cost when you let go.
const MAGIC_COST_FAST: int = 4
const MAGIC_COST_FULL: int = 20
const FIRE_COOLDOWN: float = 0.25       # min seconds between casts
const CAST_HEIGHT: float = 1.1          # fallback cast-origin height above the feet
const CAST_FORWARD: float = 0.45        # how far ahead of the hand / body the orb sits

var _body: CharacterBody3D = null
var _model: Node3D = null
var _camera: Camera3D = null            # the player's active camera — spells fire toward its crosshair
var _animator: HumanoidAnimator = null
var _hand: Node3D = null
var _hand_searched: bool = false
## Which hand attachment this module casts from (set per-hand by PlayerController; see set_hand).
var _hand_name: StringName = &"LeftHand"

var _charging: bool = false
var _charge: float = 0.0
var _cooldown: float = 0.0
var _orb: MeshInstance3D = null
## The equipped spell driving this cast: a SpellData hand-spell id, or &"" for the staff's built-in bolt.
## Set by PlayerController each press so the staff AND hand spells share this one charge-orb magic system.
var _spell_id: StringName = &""

## Emitted on release when the cast is a hand SPELL (a buff): PlayerController applies its effect. The staff
## (and any future projectile spell) instead fires a SpellProjectile here, so both kinds share the wind-up.
signal spell_cast(spell_id: StringName)


## Wires the controller's body + visible model. Call once after the player is built.
func setup(body: CharacterBody3D, model: Node3D) -> void:
	_body = body
	_model = model


## Wires the player's camera so casts aim toward the crosshair (screen centre) — including up at the sky
## or down at the ground — rather than straight along the body's heading.
func set_camera(camera: Camera3D) -> void:
	_camera = camera


## Updates the animator (and re-finds the casting hand) when the player rebuilds its model.
func set_animator(animator: HumanoidAnimator) -> void:
	_animator = animator
	_hand = null
	_hand_searched = false


## Binds this module to the hand attachment it casts from (RightHand / LeftHand). PlayerController sets it
## per-hand so a right-hand spell fires from the right hand and a left-hand spell from the left.
func set_hand(hand_name: StringName) -> void:
	_hand_name = hand_name
	_hand = null
	_hand_searched = false


## Sets the spell this controller casts (a SpellData hand-spell id, or &"" for the staff bolt). Called by
## PlayerController on each press so left-click drives whatever magic is equipped — staff or hand spell.
func set_spell(id: StringName) -> void:
	_spell_id = id


## True while a spell is charging — exposed in case the controller wants to react.
func is_charging() -> bool:
	return _charging


## Left button pressed: begin charging (spawn the orb), unless still on cooldown. Charging is FREE — it
## spawns even with an empty magic pool. The held charge POSE is driven by PlayerController's shared
## upper-body stance overlay (the same one the shield block uses), so the arms hold the spell pose while
## the legs still walk at half speed — see PlayerController._update_stance.
func on_press() -> void:
	if _charging or _cooldown > 0.0:
		return
	_charging = true
	_charge = 0.0
	_spawn_orb()


## Left button released: spend the charge-scaled magic cost and fire a projectile sized + powered by how
## long the orb charged. Magic is spent ONLY here (never while charging). If the pool can't cover the
## cost the spell FIZZLES: nothing is spent, no projectile flies, and the lower-the-hand EXIT plays.
func on_release() -> void:
	if not _charging:
		return
	_charging = false
	var frac: float = clampf(_charge / CHARGE_TIME, 0.0, 1.0)
	if not PlayerVitals.spend_magic(_resolved_cost(frac)):
		cancel(true)   # too little magic → fizzle with the lower-the-hand EXIT beat (no shot)
		return
	if _spell_id != &"" and SpellData.is_spell(_spell_id):
		# A hand SPELL (buff) — PlayerController applies its effect; the orb was the shared wind-up.
		spell_cast.emit(_spell_id)
	else:
		var diameter: float = lerpf(MIN_DIAMETER, MAX_DIAMETER, frac)
		var damage: int = maxi(1, int(round(lerpf(float(FAST_DAMAGE), float(MAX_DAMAGE), frac) * SkillEffects.get_mult(SkillEffectDef.Channel.SPELL_DAMAGE))))
		_fire(diameter, damage)
	_clear_orb()
	_cooldown = FIRE_COOLDOWN * SkillEffects.get_mult(SkillEffectDef.Channel.SPELL_COOLDOWN)
	if _animator != null:
		_animator.request_action(HumanoidClipMap.CAST)


## The magic cost for a charge fraction in [0,1]: MAGIC_COST_FAST at 0 charge → MAGIC_COST_FULL at full.
func _cost_for(frac: float) -> int:
	return int(round(lerpf(float(MAGIC_COST_FAST), float(MAGIC_COST_FULL), clampf(frac, 0.0, 1.0))))


## The cost actually spent on release: a hand spell's fixed magic_cost, else the staff's charge-scaled cost.
func _resolved_cost(frac: float) -> int:
	if _spell_id != &"" and SpellData.is_spell(_spell_id):
		return SpellData.get_magic_cost(_spell_id)
	# Pride "Efficient Casting / Archmage" reduce the staff's charge-scaled magic cost (MAGIC_COST).
	return maxi(1, int(round(_cost_for(frac) * SkillEffects.get_mult(SkillEffectDef.Channel.MAGIC_COST))))


## The magic cost that WOULD be spent if released right now (drives the HUD's flash preview while
## charging). Meaningful only while charging.
func current_cost() -> int:
	return _resolved_cost(_charge / CHARGE_TIME)


## Aborts a charge WITHOUT firing. `play_exit` plays the EXIT lower-the-hand clip — used by the
## right-click cancel; the forced cancels (roll / swim / boat / fly / block / weapon-swap / menu)
## leave it off since their own animation takes over the body immediately.
func cancel(play_exit: bool = false) -> void:
	if not _charging and _orb == null:
		return
	_charging = false
	_charge = 0.0
	_clear_orb()
	if play_exit and _animator != null:
		_animator.request_action(HumanoidClipMap.SPELL_EXIT)


## Per-frame: tick the cooldown and, while charging, grow the orb and keep it at the casting hand.
func tick(delta: float) -> void:
	if _cooldown > 0.0:
		_cooldown -= delta
	if not _charging:
		return
	# Pride "Quick Study" speeds the charge accrual (SPELL_CHARGE < 1.0 = faster); ×1.0 with no perk. The
	# frac normalisation still divides by CHARGE_TIME, so full charge is just reached in less real time.
	_charge = minf(_charge + delta / maxf(0.05, SkillEffects.get_mult(SkillEffectDef.Channel.SPELL_CHARGE)), CHARGE_TIME)
	if _orb != null:
		var frac: float = _charge / CHARGE_TIME
		_orb.scale = Vector3.ONE * lerpf(MIN_DIAMETER, MAX_DIAMETER, frac)
		_orb.global_position = _cast_origin()


func _spawn_orb() -> void:
	# The charge orb matches the shot it becomes: tinted by the spell's element (staff = MAGIC).
	var col: Color = ElementPalette.for_element(_projectile_element()).core_color()
	_orb = SpellProjectile.build_glow_sphere(MIN_DIAMETER, col)
	add_child(_orb)
	_orb.global_position = _cast_origin()
	# A glow light on the orb itself (mirrors the projectile).
	var light: OmniLight3D = OmniLight3D.new()
	light.light_color = col
	light.light_energy = 1.6
	light.omni_range = 2.5
	light.shadow_enabled = false
	light.add_to_group(ProfilerGroups.LIGHTS)
	_orb.add_child(light)


func _clear_orb() -> void:
	if _orb != null and is_instance_valid(_orb):
		_orb.queue_free()
	_orb = null


func _fire(diameter: float, damage: int) -> void:
	if _body == null or _model == null:
		return
	var origin: Vector3 = _cast_origin()
	var proj: SpellProjectile = SpellProjectile.new()
	# Parent to the world (the overworld shell), so the bolt flies independently of the player.
	var world: Node = _body.get_parent()
	if world == null:
		return
	world.add_child(proj)
	proj.setup(origin, _aim_direction(origin), diameter, damage, _body, _projectile_element(), _projectile_shape())


## The element + shape of the currently-cast projectile. The staff's built-in bolt is MAGIC / BALL;
## structured as helpers so future element-tinted staves or projectile spells can override per cast.
func _projectile_element() -> int:
	return Constants.ElementType.MAGIC


func _projectile_shape() -> int:
	return ProjectileShape.Kind.BALL


## The direction the bolt should fly: toward the point under the crosshair (screen centre). A ray is cast
## from the camera through the centre; the bolt heads from its hand origin toward whatever that ray hits
## (so it lands where the player is looking — floor, wall, sky). Falls back to the body's flat heading
## when there is no camera. The caster's own body is excluded so the aim ray ignores the player.
func _aim_direction(origin: Vector3) -> Vector3:
	if _camera == null:
		return Vector3(sin(_model.rotation.y), 0.0, cos(_model.rotation.y))
	var vp: Viewport = _camera.get_viewport()
	var center: Vector2 = vp.get_visible_rect().size * 0.5
	var ray_from: Vector3 = _camera.project_ray_origin(center)
	var ray_dir: Vector3 = _camera.project_ray_normal(center)
	var target: Vector3 = ray_from + ray_dir * 1000.0
	var space: PhysicsDirectSpaceState3D = _body.get_world_3d().direct_space_state
	if space != null:
		var q := PhysicsRayQueryParameters3D.create(ray_from, target, (1 << 0) | (1 << 2))
		q.exclude = [_body.get_rid()]
		var hit: Dictionary = space.intersect_ray(q)
		if not hit.is_empty():
			target = hit["position"]
	var dir: Vector3 = target - origin
	if dir.length_squared() < 0.0001:
		return Vector3(sin(_model.rotation.y), 0.0, cos(_model.rotation.y))
	return dir.normalized()


## The spell's spawn point: the casting hand (when the rig exposes one) nudged forward, else a point
## in front of the player at hand height.
func _cast_origin() -> Vector3:
	var fwd: Vector3 = Vector3(sin(_model.rotation.y), 0.0, cos(_model.rotation.y))
	_ensure_hand()
	if _hand != null and is_instance_valid(_hand):
		return _hand.global_position + fwd * CAST_FORWARD
	return _body.global_position + fwd * (CAST_FORWARD + 0.15) + Vector3(0.0, CAST_HEIGHT, 0.0)


## Lazily finds the LEFT-hand attachment — the free casting hand the spell fires from (the staff is
## held in the right). Re-run after a model rebuild via set_animator().
func _ensure_hand() -> void:
	if _hand_searched:
		return
	_hand_searched = true
	if _model != null:
		_hand = _model.find_child(String(_hand_name), true, false) as Node3D
