extends Node3D
## A bounded authoritative projectile. Visual arrival never schedules damage.
var owner_fighter: IBFighter
var controller: IBMatchController
var hitbox: Dictionary = {}
var remaining := 1.5
var direction := Vector3.RIGHT
var previous_position := Vector3.ZERO
var network_id := 0
var _speed := 16.0
var _wave := 0.0
var _age := 0.0
var _bounces := 0


func configure(owner: IBFighter, host: IBMatchController, hb: Dictionary) -> void:
	owner_fighter = owner
	controller = host
	hitbox = hb.duplicate(true)
	var kit: Dictionary = hb.get("kit", {})
	_speed = kit.get("speed", 16.0)
	remaining = kit.get("life", 1.5)
	_wave = kit.get("wave", 0.0)
	global_position = hb.world_pos
	previous_position = global_position
	var aim: Vector3 = hb.knock_dir
	direction = Vector3(signf(aim.x), 0.0, 0.0) if absf(aim.x) > 0.05 else Vector3(0.0, signf(aim.y), 0.0)
	add_child(ProjectileFx3D.build_core_mesh(int(hb.element), ProjectileShape.Kind.BALL, IBFighter._shot_diameter(hb.radius)))
	process_physics_priority = 90


func _physics_process(delta: float) -> void:
	if not is_instance_valid(owner_fighter) or owner_fighter._ko_pending:
		queue_free()
		return
	remaining -= delta
	previous_position = global_position
	var previous_age := _age
	_age += delta
	global_position += direction * _speed * delta
	if _wave > 0.0:
		global_position.y += _wave * (sin(_age * 29.0) - sin(previous_age * 29.0))
	if remaining <= 0.0 or controller._stage.is_out_of_bounds(global_position):
		queue_free()
		return
	var ray := PhysicsRayQueryParameters3D.create(previous_position, global_position, IBStage.LAYER_SOLID)
	if not get_world_3d().direct_space_state.intersect_ray(ray).is_empty():
		queue_free()


func resolve_contact(resolver: Node) -> void:
	if is_queued_for_deletion():
		return
	if controller.intercept_spell_projectile(self):
		queue_free()
		return
	for target: IBFighter in controller._fighters:
		if controller.are_allies(owner_fighter, target) or target.is_invulnerable():
			continue
		var point := target.hurt_center()
		var nearest := Geometry3D.get_closest_point_to_segment(point, previous_position, global_position)
		if nearest.distance_to(point) <= float(hitbox.radius) + 0.5:
			hitbox.world_pos = global_position
			if not resolver._apply_hit(owner_fighter, hitbox, target, self):
				queue_free()
			return


func reflect_from(defender: IBFighter) -> bool:
	if _bounces >= 4:
		return false
	_bounces += 1
	owner_fighter = defender
	direction = -direction
	hitbox.knock_dir = Vector3(direction.x, direction.y if absf(direction.y) > 0.0 else 0.35, 0.0).normalized()
	previous_position = global_position
	return true
