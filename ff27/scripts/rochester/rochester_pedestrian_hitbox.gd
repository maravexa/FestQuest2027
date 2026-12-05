## A real bounded capsule for each rendered ambient pedestrian, not a terrain
## collider. Vehicle and breakaway-prop code share this contact entry point.
extends AnimatableBody3D

signal impact_received(world_point: Vector3, world_velocity: Vector3, impact: float)

const LAYER := 1 << 10
const MIN_IMPACT := 2.4
const HEIGHT := 1.68
const RADIUS := 0.27

var impact_enabled := false


func _ready() -> void:
	add_to_group("rochester_pedestrian_hitbox")
	# Follow the existing walk root transform directly; no self-motion solver.
	sync_to_physics = false
	collision_layer = 0
	collision_mask = 0
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = RADIUS
	capsule.height = HEIGHT
	shape.shape = capsule
	shape.position.y = HEIGHT*0.5
	add_child(shape)


func set_contact_active(value: bool) -> void:
	impact_enabled = value
	collision_layer = LAYER if value else 0


func receive_rochester_impact(world_point: Vector3, world_velocity: Vector3, impact: float) -> bool:
	if not impact_enabled or not world_point.is_finite() or not world_velocity.is_finite() 			or not is_finite(impact) or impact<MIN_IMPACT:
		return false
	impact_received.emit(world_point,world_velocity,impact)
	return not impact_enabled # The actor accepts by latching the standing hitbox off.
