## A real bounded capsule for each rendered ambient pedestrian, not a terrain
## collider. Vehicle and breakaway-prop code share this contact entry point.
extends AnimatableBody3D

signal impact_received(world_point: Vector3, world_velocity: Vector3, impact: float)
signal melee_received(amount: int, attacker: CharacterBody3D)

const Fight := preload("res://ff27/scripts/rochester/rochester_pedestrian_fight.gd")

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


## The existing standing capsule is also the Rochester melee target. Keep
## ranged/spell masks unchanged; contact with a wall or another deck is a miss.
func can_receive_overworld_melee(source: CharacterBody3D, forward: Vector3) -> bool:
	if not impact_enabled or not _is_on_foot_player(source):
		return false
	var chest := global_position+Vector3.UP*0.92
	var delta := chest-source.global_position
	if absf(delta.y)>0.72:
		return false
	var projected := Vector2(delta.x,delta.z)
	return (projected.length_squared()<0.05 or projected.normalized().dot(Vector2(forward.x,forward.z))>0.17) \
		and Fight.unobstructed(get_world_3d().direct_space_state,source.global_position,chest,source.get_rid())


## Shared melee damage entry, not an impact knockdown. Walkers own the HP.
func apply_damage(amount: int, source: Node=null) -> void:
	if impact_enabled and amount>0 and _is_on_foot_player(source):
		melee_received.emit(amount,source)


func _is_on_foot_player(source: Node) -> bool:
	var ctx := MapContext.instance
	return is_instance_valid(source) and source is CharacterBody3D and ctx!=null and source==ctx.player \
		and source.can_receive_rochester_melee()
