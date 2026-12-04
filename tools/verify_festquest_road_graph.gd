## Standalone road mesh and collision contract; never opens or saves a profile.
extends Node3D

const Baker = preload("res://ff27/scripts/roads/road_graph_baker.gd")
const Presets = preload("res://ff27/scripts/roads/road_graph_presets.gd")

var _passed := 0
var _failed := 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var graph := _fixture()
	var baked := Baker.bake(graph)
	if not _check(baked.ok, "Bake a four-way and grade-separated road fixture: " + str(baked.get("error", ""))):
		_finish()
		return
	var main: Dictionary = baked.junctions.cross
	_check(baked.junctions.size() == 1 and main.segments.size() == 4, "Only explicitly shared nodes create junctions")
	_check(main.outline.size() == 8 and main.faces.size() == 18, "Four-way patch triangulates one eight-vertex outline")
	_check(_all_positive(main.faces), "Junction tops use correct winding")
	var area := _top_area(main.faces)
	_check(area > 1.0 and is_equal_approx(area, _outline_area(main.outline)),
		"Junction top triangles cover the entire outline")
	var all_ports_match := true
	var surface_faces: PackedVector3Array = main.faces.duplicate()
	for id in main.segments:
		var segment: Dictionary = baked.segments[id]
		var at: int = 0 if segment.from == "cross" else segment.left.size() - 1
		all_ports_match = all_ports_match and main.outline.has(segment.left[at]) and main.outline.has(segment.right[at])
		surface_faces.append_array(segment.faces)
	_check(all_ports_match, "Every incident strip and junction share exact port vertices")
	_check(_junction_does_not_cover_strips(main, baked.segments), "No patch interior lies inside a trimmed road strip")
	_check(baked.segments.east.stations_m[0] > 0.0 and is_equal_approx(baked.segments.east.stations_m[-1], 50.0),
		"Lane-paint station retains canonical distance across trimmed geometry")
	_check(is_equal_approx(baked.segments.east.left[0].distance_to(baked.segments.east.right[0]), 8.25),
		"Different lane and shoulder widths persist on unequal junction approaches")
	_check(baked.profiles.collector.speed_limit_mph == 30 and baked.profiles.collector.speed_source == "authored",
		"An authored game limit retains explicit source")
	_check(baked.profiles.highway_carriageway.speed_limit_mph == null and baked.profiles.highway_carriageway.speed_source == null,
		"An unknown limit remains null, even on highways")
	var highway: Dictionary = baked.segments.overpass
	_check(baked.profiles.highway_carriageway.lanes_forward == 3 and baked.profiles.highway_carriageway.lanes_reverse == 0
		and baked.profiles.highway_carriageway.mark_offsets_m.size() == 2,
		"Highway carriageway exposes three directed lanes with two interior markings")
	_check(_all_positive(highway.faces) and is_equal_approx(highway.left[0].y, 6.0),
		"Overpass remains solid above the independent surface")
	_check(baked.nodes.over_a.grade == 1 and baked.nodes.cross.grade == 0, "Node metadata preserves logical grade")
	var lane_graph := graph.duplicate(true)
	lane_graph.profiles.collector.lanes_forward = 2
	lane_graph.profiles.collector.markings = "lane_and_edge_lines"
	var colored := Baker.bake(lane_graph)
	if _check(colored.ok, "Bake an asymmetric alternating lane-paint profile"):
		var spec: Dictionary = colored.profiles.collector
		_check(spec.mark_kinds == PackedStringArray(["edge", "center", "lane", "edge"])
			and is_equal_approx(spec.mark_offsets_m[1], -1.675),
			"Center divider accounts for split between reverse and forward lanes")
	var t_graph := graph.duplicate(true)
	t_graph.segments.erase("north")
	var t := Baker.bake(t_graph)
	_check(t.ok and t.get("junctions", {}).get("cross", {}).get("outline", []).size() == 6, "T junction bakes only three approaches")
	var curve := graph.duplicate(true)
	curve.segments.east.points = [[30, 1.2, 0], [40, 1.5, 4]]
	curve.nodes.east.position = [50, 2.0, 4]
	var curve_baked := Baker.bake(curve)
	_check(curve_baked.ok and curve_baked.get("segments", {}).get("east", {}).get("faces", []).size() == 18,
		"Curve retains intermediate grade/control strips")
	var reload: Variant = JSON.parse_string(JSON.stringify(graph))
	var rebaked := Baker.bake(reload)
	_check(rebaked == baked, "JSON round-trip preserves the deterministic bake")
	var shuffled := graph.duplicate(true)
	shuffled.nodes = _reverse_dict(shuffled.nodes)
	shuffled.segments = _reverse_dict(shuffled.segments)
	shuffled.profiles = _reverse_dict(shuffled.profiles)
	var reordered := Baker.bake(shuffled)
	_check(reordered == baked and reordered.get("segments", {}).keys() == baked.segments.keys(),
		"Dictionary insertion order cannot change visible geometry or emission order")
	var malformed := graph.duplicate(true)
	malformed.segments.east.from = "missing"
	_check(not Baker.bake(malformed).ok, "Missing node is rejected rather than producing a disconnected strip")
	malformed = graph.duplicate(true)
	malformed.profiles.highway_carriageway.speed_limit_mph = 65
	_check(not Baker.bake(malformed).ok, "A guessed/unattributed speed value is rejected")
	malformed = graph.duplicate(true)
	malformed.nodes.east.position = [50, 0, 0.5]
	malformed.nodes.north.position = [55, 0, 0.0]
	_check(not Baker.bake(malformed).ok, "Near-parallel shared-node approaches require explicit cleanup")
	malformed = graph.duplicate(true)
	malformed.segments.east.points = [[0.1, 0, 0]]
	_check(not Baker.bake(malformed).ok, "Near-duplicate control points do not create sliver geometry")
	malformed = graph.duplicate(true)
	malformed.nodes.east.position = [2, 0, 0]
	_check(not Baker.bake(malformed).ok, "Too-short approaches fail without a partial graph")
	malformed = graph.duplicate(true)
	malformed.segments.east.points = [[20, 0, 0], [5, 0, 1]]
	_check(not Baker.bake(malformed).ok, "Folded curve is rejected")
	# Real physics verifies the upper/lower road around an identical planar point.
	surface_faces.append_array(highway.faces)
	_add_top_collision(surface_faces)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var upper := _hit(Vector3(0, 9, 0), Vector3(0, 3, 0))
	var lower := _hit(Vector3(0, 3, 0), Vector3(0, -2, 0))
	var from_under := _hit(Vector3(0, 3, 0), Vector3(0, 9, 0))
	_check(not upper.is_empty() and is_equal_approx(upper.position.y, 6.0), "Physics hits the upper deck from above")
	_check(not lower.is_empty() and is_zero_approx(lower.position.y), "Physics hits the at-grade junction below the overpass")
	_check(from_under.is_empty(), "Road decks have no underside collision in top-only mode")
	var seam_hits := true
	for x in [4.0, 5.0, 6.0, 7.0, 8.0]:
		seam_hits = seam_hits and not _hit(Vector3(x, 3, 0), Vector3(x, -2, 0)).is_empty()
	_check(seam_hits, "Top collision remains contiguous across the trimmed approach")
	_finish()


func _fixture() -> Dictionary:
	var profiles := Presets.profiles()
	profiles.collector.speed_limit_mph = 30
	profiles.collector.speed_source = "authored"
	profiles.collector.shoulder_right_m = 0.95
	return {
		"format": 1, "map_id": "test_rochester", "profiles": profiles,
		"nodes": {
			"cross": {"position": [0, 0, 0], "grade": 0},
			"north": {"position": [0, 0, -50], "grade": 0},
			"south": {"position": [0, 0, 50], "grade": 0},
			"west": {"position": [-50, 0, 0], "grade": 0},
			"east": {"position": [50, 0, 0], "grade": 0},
			"over_a": {"position": [-50, 6, -20], "grade": 1},
			"over_b": {"position": [50, 6, 20], "grade": 1}
		},
		"segments": {
			"south": {"from": "south", "to": "cross", "profile": "painted_pavement"},
			"north": {"from": "cross", "to": "north", "profile": "gravel"},
			"west": {"from": "west", "to": "cross", "profile": "dirt"},
			"east": {"from": "cross", "to": "east", "profile": "collector"},
			"overpass": {"from": "over_a", "to": "over_b", "profile": "highway_carriageway"}
		}
	}


func _add_top_collision(faces: PackedVector3Array) -> void:
	var body := StaticBody3D.new()
	var owner := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	owner.shape = shape
	body.add_child(owner)
	add_child(body)


func _hit(from: Vector3, to: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.hit_back_faces = false
	return get_world_3d().direct_space_state.intersect_ray(query)


func _top_area(faces: PackedVector3Array) -> float:
	var area := 0.0
	for i in range(0, faces.size(), 3):
		area += -(faces[i + 1] - faces[i]).cross(faces[i + 2] - faces[i]).y * 0.5
	return area


func _outline_area(outline: PackedVector3Array) -> float:
	var area := 0.0
	for i in range(outline.size()):
		var a := outline[i]
		var b := outline[(i + 1) % outline.size()]
		area += a.x * b.z - a.z * b.x
	return absf(area * 0.5)


func _all_positive(faces: PackedVector3Array) -> bool:
	for i in range(0, faces.size(), 3):
		if (faces[i + 1] - faces[i]).cross(faces[i + 2] - faces[i]).y >= 0.0:
			return false
	return not faces.is_empty()


func _junction_does_not_cover_strips(junction: Dictionary, segments: Dictionary) -> bool:
	var patch := PackedVector2Array()
	for p: Vector3 in junction.outline:
		patch.append(Vector2(p.x, p.z))
	for id in junction.segments:
		var faces: PackedVector3Array = segments[id].faces
		for i in range(0, faces.size(), 3):
			var mean := (faces[i] + faces[i + 1] + faces[i + 2]) / 3.0
			if Geometry2D.is_point_in_polygon(Vector2(mean.x, mean.z), patch):
				return false
	return true


func _reverse_dict(values: Dictionary) -> Dictionary:
	var out := {}
	var ids := values.keys()
	ids.reverse()
	for id in ids:
		out[id] = values[id]
	return out


func _check(ok: bool, title: String) -> bool:
	if ok:
		_passed += 1
		print("PASS ", title)
	else:
		_failed += 1
		push_error("FAIL " + title)
	return ok


func _finish() -> void:
	print("FestQuest road graph: %d passed, %d failed" % [_passed, _failed])
	get_tree().quit(1 if _failed else 0)
