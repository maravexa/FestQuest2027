extends Node3D
## Real side contacts and rigid-body collapse on a plain Godot course. No
## controller mocks: the kinematic hull obtains the same collider shape index
## that the player vehicle passes from its crash handler.
const Props := preload("res://ff27/scripts/roads/rochester_breakaway_props.gd")
const Walk := preload("res://ff27/scripts/roads/rochester_pedestrian_signals.gd")
const Stops := preload("res://ff27/scripts/roads/rochester_stop_signs.gd")
const REPORT := "FQ_BREAKAWAY "
var _fail := 0


class Witness extends AnimatableBody3D:
	var knocks := 0
	var point := Vector3.INF
	var velocity := Vector3.ZERO
	func receive_rochester_impact(at: Vector3,incoming: Vector3,severity: float) -> bool:
		if severity < 2.4:
			return false
		knocks += 1
		point = at
		velocity = incoming
		return true


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var floor_ := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	floor_shape.shape = _box(Vector3(140,1,70))
	floor_shape.position.y = -0.5
	floor_.add_child(floor_shape)
	add_child(floor_)
	var history: Dictionary = {}
	var tile := Node3D.new()
	add_child(tile)
	var fixtures := _fixtures(tile,history)
	var driver := CharacterBody3D.new()
	var hull := CollisionShape3D.new()
	hull.shape = _box(Vector3(0.7,0.72,1.6))
	driver.add_child(hull)
	add_child(driver)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var body: StaticBody3D = fixtures
	var small: CollisionShape3D = body.get_child(0)
	var large: CollisionShape3D = body.get_child(1)
	var signal_pole: CollisionShape3D = body.get_child(2)
	var contact := _approach(driver,Vector3(-8,0.58,0))
	_check("fixture starts as an actual static shape and not an individual RigidBody",
		is_instance_valid(contact) and contact.get_collider()==body and get_tree().get_nodes_in_group("rochester_falling_fixture").is_empty())
	if contact==null:
		get_tree().quit(1)
		return
	_check("small sign survives crawling or glancing contact",
		not body.apply_rochester_vehicle_contact(contact.get_collider_shape_index(),contact.get_normal(),Vector3.FORWARD*2.0,true)
		and not body.apply_rochester_vehicle_contact(contact.get_collider_shape_index(),Vector3.RIGHT,Vector3.FORWARD*43.0,true))
	_check("same sign breaks from a moderate bike hit, once",
		body.apply_rochester_vehicle_contact(contact.get_collider_shape_index(),contact.get_normal(),Vector3.FORWARD*8.0,true)
		and not body.apply_rochester_vehicle_contact(contact.get_collider_shape_index(),contact.get_normal(),Vector3.FORWARD*8.0,true))
	contact = _approach(driver,Vector3(2,0.58,0))
	_check("large pole survives a comparable bike hit but yields to stronger car force",
		contact!=null and not body.apply_rochester_vehicle_contact(contact.get_collider_shape_index(),contact.get_normal(),Vector3.FORWARD*16.8,true)
		and body.apply_rochester_vehicle_contact(contact.get_collider_shape_index(),contact.get_normal(),Vector3.FORWARD*16.8,false))
	contact = _approach(driver,Vector3(12,0.58,0))
	_check("signal mast resists ordinary bike and car hits but breaks at a higher gameplay impact",
		contact!=null and not body.apply_rochester_vehicle_contact(contact.get_collider_shape_index(),contact.get_normal(),Vector3.FORWARD*16.8,false)
		and body.apply_rochester_vehicle_contact(contact.get_collider_shape_index(),contact.get_normal(),Vector3.FORWARD*34.0,true))
	driver.queue_free()
	var witness := Witness.new()
	witness.collision_layer = Props.PEDESTRIAN_LAYER
	witness.collision_mask = 0
	witness.add_to_group("rochester_pedestrian_hitbox")
	var profile := CollisionShape3D.new()
	profile.shape = _box(Vector3(0.65,1.7,0.75))
	profile.position.y = 0.85
	witness.add_child(profile)
	witness.position = Vector3(2,0,-6.65)
	add_child(witness)
	var on_foot := Witness.new()
	on_foot.collision_layer = 1
	on_foot.collision_mask = 0
	var foot_profile := CollisionShape3D.new()
	foot_profile.shape = _box(Vector3(0.65,1.8,0.75))
	foot_profile.position.y = 0.9
	on_foot.add_child(foot_profile)
	on_foot.position = Vector3(12,0,-7.65)
	add_child(on_foot)
	await get_tree().physics_frame
	var debris := get_tree().get_nodes_in_group("rochester_falling_fixture")
	_check("exactly three visible parts detach and their original static shapes become disabled",
		debris.size()==3 and small.disabled and large.disabled and signal_pole.disabled
			and debris.all(func(n: Node)->bool: return n.get_child_count()>=2))
	if debris.size()!=3:
		get_tree().quit(1)
		return
	var max_tip := 0.0
	for _i in 108:
		await get_tree().physics_frame
		max_tip = maxf(max_tip,absf(debris[1].global_basis.y.z))
	_check("gravity tips the large body and its real collider strikes a pedestrian once",
		max_tip>0.66 and witness.knocks==1 and witness.point.is_finite() and witness.velocity.is_finite())
	_check("a falling mast can impact an on-foot receiver on the world collision layer",
		on_foot.knocks == 1 and on_foot.point.is_finite() and on_foot.velocity.is_finite())
	print(REPORT,"pedestrian_contacts=",witness.knocks," foot_contacts=",on_foot.knocks," tip=",max_tip," point=",witness.point,
		" bodies=",debris.map(func(n: Node)->Vector3: return n.global_position))
	tile.queue_free()
	await get_tree().process_frame
	var remount := Node3D.new()
	add_child(remount)
	var remounted := _fixtures(remount,history)
	await get_tree().physics_frame
	_check("stream remount keeps those original posts broken without spawning duplicates",
		remounted.get_children().all(func(n: Node)->bool: return n.disabled) and get_tree().get_nodes_in_group("rochester_falling_fixture").size()==3)
	await _test_source_stop()
	await _test_walk_indicators()
	get_tree().quit(1 if _fail else 0)


func _test_source_stop() -> void:
	var stop := Stops.new()
	stop.configure(func(_p: Vector2,_level: float,_street: String)->float: return 0.0)
	var tile: Vector2i = stop.by_tile.keys()[0]
	var holder := Node3D.new()
	add_child(holder)
	stop.mount_tile(holder,tile,Vector2(tile)*256.0,func(_p: Vector2)->float: return 0.0)
	await get_tree().physics_frame
	var posts := holder.get_node_or_null("StopSignPostCollisions")
	_check("production source-backed stop signs use the same physical cutover path",
		is_instance_valid(posts) and posts.get_child_count()==stop.by_tile[tile].size()
			and posts.apply_rochester_vehicle_contact(0,Vector3.BACK,Vector3.FORWARD*8.0,true))
	await get_tree().physics_frame
	_check("production stop transitions from its actual batched prototype to visible debris",
		posts.get_child(0).disabled and get_tree().get_nodes_in_group("rochester_falling_fixture").back().get_child(1) is MeshInstance3D)


func _test_walk_indicators() -> void:
	var control := Walk.new()
	var power_damage: Dictionary = {}
	var crossing := {"source_id":"test-east","a":Vector3(31,0,-8),"b":Vector3(37,0,-8),
		"out_a":Vector2(0,1),"out_b":Vector2(0,1),"half_depth_m":0.9,
		"provenance":Walk.PROVENANCE}
	control.configure([crossing],{"test-east":{"axis":0}})
	control.track_damage(power_damage)
	var parent := Node3D.new()
	add_child(parent)
	control.mount(parent,Vector2.ZERO)
	var visual := parent.get_node("PedestrianSignalHeads")
	var body := parent.get_node("PedestrianSignalHeads/PedestrianPosts/WalkPostCollisions")
	var green := {"lamp":"green","axis":1,"duration":30.0}
	control.refresh(green,1.0)
	await get_tree().physics_frame
	_check("both stock crossing heads start in the correct WALK phase with two compact post colliders",
		control.state("test-east",green,1.0).may_enter and control._shown==PackedInt32Array([1,1])
			and body.get_child_count()==2 and visual.get_child_count()==3)
	body.apply_rochester_vehicle_contact(0,Vector3.BACK,Vector3.FORWARD*9.0,true)
	await get_tree().physics_frame
	_check("one broken WALK head does not clear the opposite powered indication",
		body.get_child(0).disabled and not body.get_child(1).disabled and control.state("test-east",green,1.0).may_enter)
	body.apply_rochester_vehicle_contact(1,Vector3.BACK,Vector3.FORWARD*9.0,true)
	await get_tree().physics_frame
	var last := get_tree().get_nodes_in_group("rochester_falling_fixture").back() as RigidBody3D
	var display := last.get_child(last.get_child_count()-1) as MeshInstance3D
	var material := display.material_override as StandardMaterial3D if is_instance_valid(display) else null
	_check("both destroyed WALK indicators fall with dark displays and no longer give WALK",
		body.get_child(1).disabled and control._shown==PackedInt32Array([0,0])
		and not control.state("test-east",green,1.0).may_enter
		and is_instance_valid(material) and not material.emission_enabled)
	parent.queue_free()


func _fixtures(parent: Node3D,history: Dictionary) -> StaticBody3D:
	var body := Props.new()
	parent.add_child(body)
	var metal := CylinderMesh.new()
	metal.height = 1.0
	metal.top_radius = 0.14
	metal.bottom_radius = 0.14
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = metal
	multi.instance_count = 3
	var batch := MultiMeshInstance3D.new()
	batch.multimesh = multi
	parent.add_child(batch)
	for i in 3:
		var height := [2.75,5.2,6.4][i] as float
		var at := Vector3(float(i)*10.0-8.0,0,-4)
		var stem := CollisionShape3D.new()
		stem.shape = _box(Vector3(0.28,height,0.28))
		stem.position = at+Vector3.UP*height*0.5
		body.add_child(stem)
		var form := Transform3D(Basis.from_scale(Vector3(1,height,1)),stem.position)
		multi.set_instance_transform(i,form)
		var fixture := body.own_fixture(stem,Transform3D(Basis.IDENTITY,at),history,str(i),
			[Props.SIGN,Props.LIGHT,Props.SIGNAL][i])
		Props.register_batched(fixture,batch,i,form)
	return body


func _approach(driver: CharacterBody3D,at: Vector3) -> KinematicCollision3D:
	driver.global_position = at
	return driver.move_and_collide(Vector3.FORWARD*5.0)


func _box(size_: Vector3) -> BoxShape3D:
	var result := BoxShape3D.new()
	result.size = size_
	return result


func _check(label: String,result: bool) -> void:
	print(REPORT, "PASS " if result else "FAIL ", label)
	_fail += int(not result)
