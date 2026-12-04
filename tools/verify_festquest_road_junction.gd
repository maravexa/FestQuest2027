## Tests the one played Rochester junction, not an isolated duplicate map.
extends "res://tools/verify_festquest_rochester.gd"

const Patch = preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")
const WEST := Vector2(-113.1, -277.7)
const EAST := Vector2(-69.65, -290.5)
const SOUTH := Vector2(-81.9, -266.5)


func _exercise() -> void:
	Engine.physics_ticks_per_second = 120
	Engine.time_scale = 2.0
	var tree := get_tree()
	var boot := Time.get_ticks_msec()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene, "Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene, "Start Game")
	await tree.scene_changed
	var router := tree.current_scene.get_node("MapRouter") as MapRouter
	while router.current_map_id != &"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec() - boot > 40_000:
			_check("production menu reached Rochester", false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var patch: Dictionary = map._west_main_patch
	var cell: Node3D = map._loaded.get(Patch.TILE)
	_check("main Overworld loads only the four real West Main × Fitzhugh junction ends",
		not patch.is_empty() and patch.get("cuts", {}).size() == 4 and is_instance_valid(cell)
		and cell.get_meta("road_junction", "") == Patch.ID)
	if patch.is_empty() or not is_instance_valid(cell):
		tree.quit(1)
		return
	var roads: Array = map._roads[map._key(Patch.TILE)]
	var stale_rows := roads.duplicate(true)
	var removed: int = patch.cuts.keys()[0]
	_check("a stale source ID fails closed before cutting any legacy road", int(stale_rows[removed][4]) == 0 and
		_verify_stale(stale_rows, removed, map))
	await _verify_real_mesh(map, cell, patch)
	var player := MapContext.instance.player
	for ride: CharacterBody3D in [map.get_node("Sedan"), map.get_node("Motorcycle")]:
		await _drive_at_junction(map, player, ride, [WEST, EAST], "crosses straight")
		await _drive_at_junction(map, player, ride, [WEST, Patch.CENTER, SOUTH], "turns onto South Fitzhugh")
	tree.quit(0 if _fail == 0 else 1)


func _verify_stale(rows: Array, index: int, map: Node3D) -> bool:
	rows[index][9] = "stale-source-id"
	return Patch.prepare(rows, Callable(map, "_deck_height")).is_empty()


func _verify_real_mesh(map: Node3D, cell: Node3D, patch: Dictionary) -> void:
	var origin := cell.position
	var road: MeshInstance3D = cell.get_node("RochesterRoadDeck")
	var collider: CollisionShape3D = cell.get_node("RochesterRoadCollider").get_child(0)
	var faces: PackedVector3Array = collider.shape.get_faces()
	# UV2.y deliberately separates painted approaches from the unpainted
	# intersection. Attribute discontinuity duplicates vertex indices; both
	# representations must have the *identical physical coordinate*.
	var arrays := road.mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var channels: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var port_ends_match := true
	for cut: Dictionary in patch.cuts.values():
		for endpoint: Vector3 in [cut.left, cut.right]:
			var body := false
			var mouth := false
			for i in points.size():
				if (points[i] + origin).distance_to(endpoint) < 0.0001:
					body = body or channels[i].y == 0.0
					mouth = mouth or channels[i].y != 0.0
			port_ends_match = port_ends_match and body and mouth
	_check("all eight ports share precise coordinates across independent road/junction paint domains", port_ends_match)
	_check("the single cell road collider is top-only, and side geometry is render-only",
		not collider.shape.backface_collision and cell.get_node("RochesterDeckEdges").get_child_count() == 0)
	var around: Array[Vector2] = []
	for x in range(-3, 4):
		for z in range(-3, 4):
			var offset := Vector2(float(x) + 0.162, float(z) + 0.287)
			if offset.length() < 3.5:
				around.append(Patch.CENTER + offset)
	for cut: Dictionary in patch.cuts.values():
		var away: Vector2 = Patch.CENTER.direction_to(cut.point)
		var side := Vector2(away.y, -away.x)
		for advance in [-0.75, -0.23, 0.23, 0.75]:
			for offset in [-2.17, 0.17, 2.17]:
				around.append(cut.point + away * advance + side * offset)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var slices := 0
	var rays := 0
	var vertical := 0.0
	for p in around:
		var base: float = map._deck_height(p, 0.0, "West Main Street")
		var query := PhysicsRayQueryParameters3D.create(Vector3(p.x, base + 0.8, p.y), Vector3(p.x, base - 0.8, p.y), 1)
		var hit := map.get_world_3d().direct_space_state.intersect_ray(query)
		rays += int(not hit.is_empty() and hit.collider.is_in_group("rochester_road_surface"))
		if not hit.is_empty():
			vertical = maxf(vertical, absf(hit.position.y - base))
		var local := p - Vector2(origin.x, origin.z)
		var surface_count := 0
		for i in range(0, faces.size(), 3):
			var a := Vector2(faces[i].x, faces[i].z)
			var b := Vector2(faces[i + 1].x, faces[i + 1].z)
			var c := Vector2(faces[i + 2].x, faces[i + 2].z)
			if minf((b - a).cross(local - a), minf((c - b).cross(local - b), (a - c).cross(local - c))) >= 0.0:
				surface_count += 1
		slices += int(surface_count == 1)
	_check("one and only one road face at each of %d junction/port samples (%d singly covered)" %
		[around.size(), slices], slices == around.size())
	_check("real upward drive contact at %d/%d samples, max %.3f m from legacy height" %
		[rays, around.size(), vertical], rays == around.size() and vertical < 0.12)


func _drive_at_junction(map: Node3D, player: CharacterBody3D, ride: CharacterBody3D,
		points: Array, title: String) -> void:
	var start: Vector2 = points[0]
	var heading: Vector2 = start.direction_to(points[1])
	ride.global_position = Vector3(start.x, map._deck_height(start, 0.0, "West Main Street") + 0.48, start.y)
	ride.rotation.y = atan2(-heading.x, -heading.y)
	player.global_position = ride.global_position + Vector3(2.0, 1.35, 0)
	for i in range(8):
		await get_tree().physics_frame
	player.global_position = ride.global_position + Vector3(2.0, 1.35, 0)
	if not ride.try_enter(player):
		_check(str(ride.name) + " mounts for junction driving", false)
		return
	map._occupied = ride
	var next := 1
	var frames := 0
	var on_ground := 0
	var nearest := INF
	var path_error := 0.0
	# Allow the slower bike to finish after the turn at 4.65 m/s.
	while next < points.size() and frames < 1250:
		var p := Vector2(ride.global_position.x, ride.global_position.z)
		var target: Vector2 = points[next]
		if p.distance_to(target) < (2.9 if next == points.size() - 1 else 2.0):
			next += 1
			continue
		var projected := Geometry2D.get_closest_point_to_segment(p, points[next - 1], target)
		var carrot := projected.move_toward(target, 2.75)
		if next < points.size() - 1 and carrot.distance_to(target) < 0.05:
			carrot = target.move_toward(points[next + 1], 2.75 - projected.distance_to(target))
		var facing := Vector2(-ride.global_basis.z.x, -ride.global_basis.z.z)
		var angle := facing.angle_to(p.direction_to(carrot))
		Input.action_release("move_left")
		Input.action_release("move_right")
		Input.action_press("move_right" if angle > 0.0 else "move_left", clampf(absf(angle) * 1.8, 0.0, 1.0))
		Input.action_press("move_forward", (6.0 if points.size() == 2 else 4.65) / ride.top_speed)
		nearest = minf(nearest, p.distance_to(Patch.CENTER))
		path_error = maxf(path_error, p.distance_to(projected))
		on_ground += int(ride.is_on_floor())
		frames += 1
		await get_tree().physics_frame
	Input.action_release("move_left")
	Input.action_release("move_right")
	Input.action_release("move_forward")
	var route: String = map.street_at(ride.global_position - Vector3.UP * 0.18)
	ride.release_driver(false)
	map._occupied = null
	_check("%s %s (%d/%d waypoints, %.2f m closest, %.2f m path error, %d/%d grounded, %s)" %
		[ride.name, title, next, points.size(), nearest, path_error, on_ground, frames, route],
		next == points.size() and nearest < 3.0 and path_error < 3.6 and on_ground > frames * 0.9
		and route == ("West Main Street" if points.size() == 2 else "South Fitzhugh Street"))
