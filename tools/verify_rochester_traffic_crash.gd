extends Node3D
## Production pooled traffic contact plus real Godot rigid-body rebound, with
## a deterministic course independent of city streaming and NPC route timing.
const Traffic = preload("res://ff27/scripts/rochester/rochester_road_traffic.gd")
var _fail := 0


class ImpactReceiver extends AnimatableBody3D:
	var hits := 0
	var impact_velocity := Vector3.ZERO

	func receive_rochester_impact(_point: Vector3, shove: Vector3, _severity: float) -> bool:
		hits += 1
		impact_velocity = shove
		return true


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_box(Vector3(0, -0.52, 0), Vector3(60, 1, 60))
	_box(Vector3(0, 1, -4.35), Vector3(12, 2, 0.6))
	var traffic := Traffic.new()
	add_child(traffic)
	traffic._build_contacts()
	var car := {"id": 42, "heading": Vector3.FORWARD, "speed": 1.0}
	traffic._actors.append(car)
	traffic._sync_contacts({42: {"transform": Transform3D(Basis.IDENTITY, Vector3.BACK * 9.0), "distance": 20.0}})
	await get_tree().physics_frame
	var contact: AnimatableBody3D = traffic._contact[traffic._contact_ids.find(42)]
	var actor := ImpactReceiver.new()
	actor.collision_layer = Traffic.PEDESTRIAN_HITBOX_LAYER
	actor.collision_mask = 0
	var hitbox := CollisionShape3D.new()
	var hit_shape := CapsuleShape3D.new()
	hitbox.shape = hit_shape
	hitbox.position.y = 0.9
	actor.position.z = 4.0
	actor.add_child(hitbox)
	add_child(actor)
	await get_tree().physics_frame
	contact.position.z = 5.2
	for frame in 5:
		await get_tree().physics_frame
	_check("walking-speed overlap does not fire a crash", actor.hits == 0)
	contact.position.z = 9.0
	for frame in 5:
		await get_tree().physics_frame
	car.speed = 7.5
	contact.position.z = 5.2
	for frame in 5:
		await get_tree().physics_frame
	_check("routed car physical overlap delivers one forward impact | %d, %s" % [actor.hits, actor.impact_velocity], actor.hits == 1 and actor.impact_velocity.z < -7.0)
	actor.queue_free()
	car.speed = 1.0
	contact.position.z = 0.0
	contact.receive_rochester_vehicle_impact(Vector3(0, 0.6, 2), Vector3.BACK, Vector3.FORWARD * 0.4, false)
	_check("parking nudge does not promote a routed car", traffic._crash_bodies.is_empty())
	contact.receive_rochester_vehicle_impact(Vector3(0, 0.6, 2), Vector3.BACK, Vector3.FORWARD * 17.0, false)
	var body := traffic._crash_bodies.get(42) as RigidBody3D
	_check("strong contact promotes that same car, without duplicate hulls",
		is_instance_valid(body) and contact.collision_layer == 0 and traffic._actors.size() == 1)
	if not is_instance_valid(body):
		get_tree().quit(1)
		return
	var min_z := 0.0
	var max_reverse := 0.0
	for i in 105:
		await get_tree().physics_frame
		min_z = minf(min_z, body.global_position.z)
		max_reverse = maxf(max_reverse, body.linear_velocity.z)
	_check("the struck vehicle physically moves and rebounds from a wall | %.2f m, %.2f m/s" % [min_z, max_reverse],
		min_z < -1.3 and max_reverse > 0.4)
	_check("vehicle remains intact and keeps actor identity", body.get_child_count() == 1 and int(car.id) == 42)
	get_tree().quit(1 if _fail else 0)


func _box(at: Vector3, dimensions: Vector3) -> void:
	var body := StaticBody3D.new()
	body.position = at
	var slot := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = dimensions
	slot.shape = box
	body.add_child(slot)
	add_child(body)


func _check(label: String, result: bool) -> void:
	print("FQ_TRAFFIC_CRASH ", "PASS " if result else "FAIL ", label)
	_fail += int(not result)
