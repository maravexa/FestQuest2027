class_name PalmFallingCoconut
extends RigidBody3D

## A coconut shaken (or knocked) loose from a palm: a real RigidBody3D that falls, bounces and rolls under
## physics, and on contact either BONKS the player on the head (30 damage + a 2s stun + the hit-react) or,
## once it comes to rest, settles as a ground pickup (a coconut NutPickup gathered with E). Built entirely
## in code; HarvestableBush spawns one per canopy coconut that a shake / attack roll knocks free and parents
## it to the world.
##
## Physics (per the RigidBody upgrade of the tree-felling / coconut mechanics): the coconut uses the engine
## solver — gravity, terrain/prop collision, and a little restitution so it bounces and rolls realistically
## instead of the old scripted point integrator. A collision exception with its own palm keeps it from
## fighting the trunk it drops past. It converts to a NutPickup when it sleeps (comes to rest) or its life
## expires.

const GRAVITY_SCALE: float = 1.6          # ×project gravity → the old punchy ~15.7 m/s² fall
const LIFETIME: float = 8.0
const HEAD_DAMAGE: int = 30
const STUN_SECONDS: float = 2.0
const RADIUS: float = 0.32
const MASS: float = 0.8
## A gentle outward scatter so a cluster shaken at once doesn't drop in a perfect stack.
const SCATTER_SPEED: float = 1.2
## The head BONK bounce: the coconut pops UP and OUT off the skull it hits (m/s) instead of vanishing,
## so it visibly ricochets, then falls again and settles as a ground pickup.
const BONK_BOUNCE_UP: float = 5.0
const BONK_BOUNCE_OUT: float = 2.5
const NUT_SCENE: PackedScene = preload("res://ff27/scenes/props/nut_pickup.tscn")
const COCONUT_COLOR: Color = Color(0.42, 0.3, 0.18)
## The coconut must be airborne at least this long before a rest can settle it — stops a coconut that
## spawns already touching something from converting to a pickup on frame one.
const MIN_AIRTIME: float = 0.25

var _life: float = LIFETIME
var _airtime: float = 0.0
var _source: Node = null
var _item_id: String = "coconut"
var _resolved: bool = false
## True once it has bonked a head — the damage/stun happen once, but the coconut keeps living so it can
## bounce off and later settle as a pickup.
var _bonked: bool = false


## Arms the faller at `origin`, ignoring `source` (its own palm) on contact, granting `item_id` as a pickup.
## `impulse_dir` (optional) biases the initial scatter so a knocked coconut flies off in a direction.
func setup(origin: Vector3, source: Node, item_id: String = "coconut", impulse_dir: Vector3 = Vector3.ZERO) -> void:
	global_position = origin
	_source = source
	_item_id = item_id

	mass = MASS
	gravity_scale = GRAVITY_SCALE
	# layer 0 / mask world-layer-1: the coconut is invisible to other queries but still collides with the
	# terrain, props and the player body (all on layer 1), so it rests on the ground and can bonk the player.
	collision_layer = 0
	collision_mask = 1 << 0
	contact_monitor = true
	max_contacts_reported = 4
	can_sleep = true
	physics_material_override = _bounce_material()

	add_child(_build_mesh())
	var shape: CollisionShape3D = CollisionShape3D.new()
	var sph: SphereShape3D = SphereShape3D.new()
	sph.radius = RADIUS
	shape.shape = sph
	add_child(shape)

	# Don't fight the trunk it drops past on spawn.
	if _source is CollisionObject3D:
		add_collision_exception_with(_source as CollisionObject3D)

	# A small random scatter (biased by impulse_dir when an attack knocked it loose) so shaken coconuts
	# spread instead of stacking.
	var scatter: Vector3 = impulse_dir
	if scatter.length_squared() < 0.001:
		var a: float = float(get_instance_id() % 628) * 0.01   # deterministic-ish spread without Math.random
		scatter = Vector3(cos(a), 0.0, sin(a))
	scatter.y = 0.0
	if scatter.length_squared() > 0.001:
		linear_velocity = scatter.normalized() * SCATTER_SPEED

	body_entered.connect(_on_body_entered)
	sleeping_state_changed.connect(_on_sleeping_changed)


func _build_mesh() -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radial_segments = 8
	sphere.rings = 4
	sphere.radius = 0.28
	sphere.height = 0.56
	mi.mesh = sphere
	# Wear the same fern-tinted coconut material as the canopy coconuts so a knocked-loose nut matches.
	mi.material_override = PalmMeshBuilder.coconut_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## A little restitution + friction so the coconut bounces once or twice then rolls to a stop.
func _bounce_material() -> PhysicsMaterial:
	var pm: PhysicsMaterial = PhysicsMaterial.new()
	pm.bounce = 0.25
	pm.friction = 0.9
	return pm


func _physics_process(delta: float) -> void:
	_airtime += delta
	_life -= delta
	if _life <= 0.0 and not _resolved:
		_land()


## A coconut that touches the player's head BONKS them (damage + stun + burst) ONCE and then physically
## BOUNCES off the skull instead of vanishing; other contacts are handled by the rest→pickup path.
func _on_body_entered(body: Node) -> void:
	if _resolved or _bonked or body == _source:
		return
	if body is Node3D and (body as Node3D).is_in_group(&"player"):
		_bonked = true
		PlayerVitals.damage(HEAD_DAMAGE)
		if body.has_method("apply_stun"):
			body.apply_stun(STUN_SECONDS)
		ImpactBurst.spawn(get_parent(), global_position, Constants.ElementType.PHYSICAL)
		_bounce_off_head(body as Node3D)


## Ricochets the coconut UP and AWAY from the head it just bonked (with a bit of spin), so it visibly
## bounces off rather than disappearing. It stays a live RigidBody — gravity pulls it back down and it
## settles into a gatherable pickup once it comes to rest (see _on_sleeping_changed).
func _bounce_off_head(body: Node3D) -> void:
	var away: Vector3 = global_position - body.global_position
	away.y = 0.0
	if away.length_squared() < 0.001:
		var a: float = float(get_instance_id() % 628) * 0.01   # a deterministic sideways nudge if straight overhead
		away = Vector3(cos(a), 0.0, sin(a))
	away = away.normalized()
	linear_velocity = away * BONK_BOUNCE_OUT + Vector3.UP * BONK_BOUNCE_UP
	angular_velocity = Vector3(away.z, 1.0, -away.x) * 6.0
	sleeping = false
	# Restart the airtime guard so the fresh bounce must land again before it can convert to a pickup.
	_airtime = 0.0


## The RigidBody has come to rest (or woken). On rest, once it's had a moment of airtime, settle it as a
## gatherable pickup.
func _on_sleeping_changed() -> void:
	if sleeping and not _resolved and _airtime >= MIN_AIRTIME:
		_land()


## Becomes a ground pickup at the landing point, then frees itself. A single-coconut pickup (amount 1) so a
## palm never yields more coconuts than the ≤3 that physically fell.
func _land() -> void:
	if _resolved:
		return
	_resolved = true
	var world: Node = get_parent()
	if world != null and NUT_SCENE != null:
		var pickup: Node3D = NUT_SCENE.instantiate() as Node3D
		if pickup != null:
			if "item_id" in pickup:
				pickup.item_id = _item_id
			if "amount" in pickup:
				pickup.amount = 1
			world.add_child(pickup)
			pickup.global_position = global_position
	queue_free()
