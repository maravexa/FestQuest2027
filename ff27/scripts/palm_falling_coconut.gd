class_name PalmFallingCoconut
extends Area3D

## A coconut shaken loose from a palm: it falls under gravity and, on contact, either BONKS the player on
## the head (15 damage + a 1s stun + the hit-react) or settles as a ground pickup (a coconut NutPickup the
## player gathers with E). Built entirely in code; HarvestableBush._shake (the standing palm) spawns one per
## canopy coconut and parents it to the world.

const GRAVITY: float = 16.0
const LIFETIME: float = 6.0
const HEAD_DAMAGE: int = 15
const STUN_SECONDS: float = 1.0
const NUT_SCENE: PackedScene = preload("res://ff27/scenes/props/nut_pickup.tscn")
const COCONUT_COLOR: Color = Color(0.42, 0.3, 0.18)

var _vel: Vector3 = Vector3.ZERO
var _life: float = LIFETIME
var _source: Node = null
var _item_id: String = "coconut"
var _resolved: bool = false


## Arms the faller at `origin`, ignoring `source` (its own palm) on contact, granting `item_id` as a pickup.
func setup(origin: Vector3, source: Node, item_id: String = "coconut") -> void:
	global_position = origin
	_source = source
	_item_id = item_id
	add_child(_build_mesh())
	var shape: CollisionShape3D = CollisionShape3D.new()
	var sph: SphereShape3D = SphereShape3D.new()
	sph.radius = 0.16
	shape.shape = sph
	add_child(shape)
	collision_layer = 0
	collision_mask = 1 << 0   # the solid world layer (terrain + the player body)
	monitoring = true
	monitorable = false
	body_entered.connect(_on_body_entered)


func _build_mesh() -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radial_segments = 8
	sphere.rings = 4
	sphere.radius = 0.14
	sphere.height = 0.28
	mi.mesh = sphere
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = COCONUT_COLOR
	mat.roughness = 1.0
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _physics_process(delta: float) -> void:
	_vel.y -= GRAVITY * delta
	# Sweep the fall step and stop at the FIRST solid below: a coconut accelerating under gravity moves
	# far enough per frame to tunnel through the thin terrain heightmap that a bare Area3D overlap would
	# miss — which is why coconuts used to drop through the ground. The ray catches it every time.
	var next: Vector3 = global_position + _vel * delta
	var hit: Dictionary = SpellProjectile.sweep_segment(get_world_3d().direct_space_state,
			global_position, next, collision_mask, _source_rid())
	if not hit.is_empty():
		global_position = hit.get("position", next)
		_resolve_contact(hit.get("collider") as Node3D)
		return
	global_position = next
	_life -= delta
	if _life <= 0.0:
		_land()


## body_entered backstop for a contact the per-frame ray starts already inside.
func _on_body_entered(body: Node3D) -> void:
	if _resolved or body == _source:
		return
	_resolve_contact(body)


## Resolves a contact: a coconut that lands on the player's head BONKS them; anything else solid (the
## ground, a prop) settles it as a gatherable pickup. Guarded against double-resolve.
func _resolve_contact(body: Node3D) -> void:
	if _resolved or body == _source:
		return
	if body != null and body.is_in_group(&"player"):
		# Bonk: a coconut from the canopy lands on the player's head.
		_resolved = true
		PlayerVitals.damage(HEAD_DAMAGE)
		if body.has_method("apply_stun"):
			body.apply_stun(STUN_SECONDS)
		ImpactBurst.spawn(get_parent(), global_position, Constants.ElementType.PHYSICAL)
		queue_free()
		return
	# Hit the ground (or anything else solid) → settle as a gatherable pickup.
	_land()


## The originating palm's body RID, so the fall sweep never stops on its own trunk.
func _source_rid() -> RID:
	return (_source as CollisionObject3D).get_rid() if _source is CollisionObject3D else RID()


## Becomes a ground pickup at the landing point, then frees itself.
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
			world.add_child(pickup)
			pickup.global_position = global_position
	queue_free()
