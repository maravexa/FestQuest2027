## Keep intact fixtures in the existing static collision and render batches.
## Only a body hit by the player becomes individual, short-lived debris.
extends StaticBody3D

const SIGN := &"sign"
const LIGHT := &"streetlamp"
const SIGNAL := &"signal"
const PEDESTRIAN_LAYER := 1 << 10
const DEBRIS_LAYER := 1 << 12
const MAX_DEBRIS := 24
# Gameplay tuning for virtual props; not specifications for any real fixture.
const RESISTANCE := {SIGN: 5.4, LIGHT: 23.0, SIGNAL: 30.0}
const VEHICLE_FORCE := [1.60,1.0]

var _intact: Dictionary = {}


func own_fixture(shape: CollisionShape3D,base: Transform3D,history: Dictionary,
		key: String,kind: StringName,break_callback := Callable()) -> Dictionary:
	var fixture := {"shape":shape,"base":base,"history":history,"key":key,"kind":kind,
		"batched":[],"detached":[],"fall_shapes":[],"pending":false,"callback":break_callback}
	_intact[shape.get_instance_id()] = fixture
	shape.disabled = history.has(key)
	return fixture


static func register_batched(fixture: Dictionary,batch: MultiMeshInstance3D,index: int,
		form: Transform3D,blackout: bool = false) -> void:
	fixture.batched.append({"batch":batch,"index":index,"form":form,"blackout":blackout})
	if fixture.history.has(fixture.key):
		batch.multimesh.set_instance_transform(index,_hidden(form))


static func add_fall_box(fixture: Dictionary,dimensions: Vector3,pose: Transform3D) -> void:
	var bounds := BoxShape3D.new()
	bounds.size = dimensions
	fixture.fall_shapes.append({"shape":bounds,"form":pose})


static func register_detached(fixture: Dictionary,node: Node3D) -> void:
	# The named street posts are already capped individual visuals. Move
	# the existing render hierarchy instead of cloning its text materials.
	fixture.detached.append(node)
	if fixture.history.has(fixture.key):
		node.hide()


static func _hidden(form: Transform3D) -> Transform3D:
	# Don't compact the MultiMesh or reorder physics shapes on impact; other
	# systems use these stable indices to update lenses and fitted feet.
	return Transform3D(Basis.from_scale(Vector3.ZERO),form.origin)


static func hit_score(normal: Vector3,velocity: Vector3,motorcycle: bool) -> float:
	if not normal.is_finite() or not velocity.is_finite():
		return 0.0
	var planar := Vector3(velocity.x,0.0,velocity.z)
	return maxf(0.0,-planar.dot(normal.normalized()))*VEHICLE_FORCE[int(motorcycle)]


func update_fixture_transform(shape: CollisionShape3D,pose: Transform3D) -> void:
	var fixture: Dictionary = _intact.get(shape.get_instance_id(),{})
	if fixture.is_empty() or fixture.history.has(fixture.key):
		return
	fixture.base = pose
	for piece: Dictionary in fixture.batched:
		piece.form = pose
		piece.batch.multimesh.set_instance_transform(piece.index,pose)


func _fixture_for(shape_index: int) -> Dictionary:
	if shape_index < 0 or shape_index >= PhysicsServer3D.body_get_shape_count(get_rid()):
		return {}
	var shape := shape_owner_get_owner(shape_find_owner(shape_index)) as CollisionShape3D
	return _intact.get(shape.get_instance_id(),{}) if is_instance_valid(shape) else {}


func rochester_fixture_inertia(shape_index: int) -> float:
	match _fixture_for(shape_index).get("kind"):
		SIGN: return 0.16
		LIGHT: return 1.30
		SIGNAL: return 1.75
		_: return 1.0


func apply_rochester_vehicle_contact(shape_index: int,normal: Vector3,velocity: Vector3,motorcycle: bool) -> bool:
	var fixture := _fixture_for(shape_index)
	if fixture.is_empty() or fixture.pending or fixture.history.has(fixture.key):
		return false
	var score := hit_score(normal,velocity,motorcycle)
	if score < float(RESISTANCE[fixture.kind]):
		return false
	fixture.pending = true
	_apply_break.call_deferred(fixture,normal,velocity,score)
	return true


func _apply_break(fixture: Dictionary,normal: Vector3,velocity: Vector3,score: float) -> void:
	if not is_inside_tree() or not is_instance_valid(fixture.shape) or fixture.shape.disabled:
		return
	fixture.history[fixture.key] = true
	fixture.shape.disabled = true
	var holder := _debris_holder()
	while holder.get_child_count() >= MAX_DEBRIS:
		var oldest := holder.get_child(0)
		holder.remove_child(oldest)
		oldest.queue_free()
	var base: Transform3D = global_transform*fixture.base
	var debris := FallingFixture.new()
	debris.name = "BrokenRoadFixture"
	debris.kind = fixture.kind
	debris.collision_layer = DEBRIS_LAYER
	debris.collision_mask = 1 | PEDESTRIAN_LAYER
	debris.contact_monitor = true
	debris.max_contacts_reported = 8
	debris.continuous_cd = true
	debris.linear_damp = 0.75
	debris.angular_damp = 0.48
	debris.physics_material_override = PhysicsMaterial.new()
	debris.physics_material_override.bounce = 0.17
	debris.physics_material_override.friction = 0.61
	debris.mass = _debris_mass(fixture.kind)
	debris.add_to_group("rochester_falling_fixture")
	var stem := CollisionShape3D.new()
	stem.shape = fixture.shape.shape
	stem.transform = base.affine_inverse()*fixture.shape.global_transform
	debris.add_child(stem)
	var collision_parts: Array = fixture.fall_shapes
	for part: Dictionary in collision_parts:
		var shape := CollisionShape3D.new()
		shape.shape = part.shape
		shape.transform = part.form
		debris.add_child(shape)
	for piece: Dictionary in fixture.batched:
		var batch: MultiMeshInstance3D = piece.batch
		var form: Transform3D = piece.form
		var visual := MeshInstance3D.new()
		visual.mesh = batch.multimesh.mesh
		visual.transform = base.affine_inverse()*batch.global_transform*form
		visual.cast_shadow = batch.cast_shadow
		if piece.blackout and visual.mesh.get_surface_count() > 0:
			var source := visual.mesh.surface_get_material(0) as StandardMaterial3D
			var dark := source.duplicate() as StandardMaterial3D if is_instance_valid(source) else StandardMaterial3D.new()
			dark.emission_enabled = false
			dark.albedo_color = source.albedo_color.darkened(0.75) if is_instance_valid(source) else Color(0.032,0.035,0.04)
			visual.material_override = dark
		debris.add_child(visual)
		batch.multimesh.set_instance_transform(piece.index,_hidden(form))
	holder.add_child(debris)
	debris.global_transform = base
	for piece: Node3D in fixture.detached:
		piece.reparent(debris,true)
	var travel := Vector3(velocity.x,0.0,velocity.z)
	var forward := (-Vector3(normal.x,0.0,normal.z)).normalized() if travel.is_zero_approx() else travel.normalized()
	var torque_axis := Vector3.UP.cross(forward)
	debris.linear_velocity = forward*clampf(1.4+score*0.055,1.5,5.0)+Vector3.UP*0.34
	debris.angular_velocity = torque_axis*clampf(1.4+score*0.026,1.5,3.6)
	var callback: Callable = fixture.callback
	if callback.is_valid():
		callback.call()


func _debris_holder() -> Node3D:
	# A broken fixture's state outlives the streamed visual cell, but debris
	# belongs to this Overworld session, not the root application or saves.
	var ancestor: Node = self
	var world: Node = get_tree().current_scene
	while ancestor != null:
		if ancestor.has_method("is_content_ready"):
			world = ancestor
			break
		ancestor = ancestor.get_parent()
	if not is_instance_valid(world):
		world = get_tree().root
	var holder := world.get_node_or_null("RochesterFixtureDebris") as Node3D
	if holder == null:
		holder = Node3D.new()
		holder.name = "RochesterFixtureDebris"
		world.add_child(holder)
	return holder


static func _debris_mass(kind: StringName) -> float:
	match kind:
		SIGNAL: return 2.4
		LIGHT: return 1.7
		_: return 0.58


class FallingFixture extends RigidBody3D:
	var kind: StringName
	var _hit: Dictionary = {}
	var _age := 0.0

	func _physics_process(dt: float) -> void:
		_age += dt
		if _age >= 55.0:
			queue_free()

	func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
		var center := state.transform*state.center_of_mass_local
		for i in state.get_contact_count():
			var target := state.get_contact_collider_object(i) as Node3D
			if not is_instance_valid(target) or not target.has_method("receive_rochester_impact"):
				continue
			var id := target.get_instance_id()
			if _hit.has(id):
				continue
			var point := state.get_contact_collider_position(i)
			var speed := state.get_contact_local_velocity_at_position(i)
			var impulse := -state.get_contact_impulse(i)/mass
			# The solver may already have removed inward speed by the time
			# this contact is delivered. Preserve the actual solved impulse.
			if impulse.length_squared() > speed.length_squared():
				speed = impulse
			var toward := center.direction_to(target.global_position)
			var strength := maxf(speed.dot(toward),speed.length()*0.78)
			if strength < 0.35:
				continue
			_hit[id] = true
			var severity := 2.4+clampf(strength*mass*0.28,0.0,4.0)
			target.call_deferred("receive_rochester_impact",point, speed, severity)
