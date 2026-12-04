## Offline/local authored road patch baker. Geometry stays independent of runtime scene and tile ownership.
## Graph v1: map_id; nodes by ID {position: [x,y,z] in local meters, grade: integer};
## profiles by ID (see _profile); segments by ID {from, to, profile, points?: [[x,y,z]...] }.
## Segment control points exclude its two endpoints. Same X/Z is not a connection:
## artists explicitly share a node ID to join roads, or use separate nodes for stacked decks.
extends RefCounted

const FORMAT := 1
const MIN_LEG_M := 0.25
const MIN_ANGLE := PI / 12.0
const JUNCTION_MARGIN_M := 0.35
const MAX_MITER := 2.5
const MAX_CONTROL_POINTS := 96
const EPSILON := 0.0001
const MARKINGS := ["none", "center", "lane_lines", "edge_lines", "lane_and_edge_lines"]
const SPEED_SOURCES := ["authored", "posted"]


## Return either {ok:false, error} or one immutable-by-convention result of JSON graph input.
## Geometry triangles use Godot's clockwise winding as seen from above. A consumer may
## attach a collider to these faces; render deck sides are deliberately not baked into them.
static func bake(graph: Dictionary, sample_port_height: Callable = Callable()) -> Dictionary:
	if not _integer(graph.get("format"), FORMAT, FORMAT) or not _valid_id(graph.get("map_id")):
		return _error("Expected a format-1 graph with a stable map_id.")
	for key in ["nodes", "profiles", "segments"]:
		if not graph.get(key) is Dictionary:
			return _error("Missing graph dictionary: " + key)
	var nodes: Dictionary = graph.nodes
	var profiles: Dictionary = graph.profiles
	var segments: Dictionary = graph.segments
	var normalized_nodes := {}
	var normalized_profiles := {}
	var normalized_segments := {}
	var approaches := {}
	for id in _sorted_ids(nodes):
		if not _valid_id(id) or not nodes[id] is Dictionary:
			return _error("Invalid node ID or payload.")
		var node: Dictionary = nodes[id]
		var pos: Variant = _vector(node.get("position"))
		if pos == null or not _integer(node.get("grade"), -32, 32):
			return _error("Invalid position or grade for node '%s'." % id)
		normalized_nodes[id] = {"position": pos, "grade": int(node.grade)}
		approaches[id] = []
	for id in _sorted_ids(profiles):
		if not _valid_id(id) or not profiles[id] is Dictionary:
			return _error("Invalid profile ID or payload.")
		var normalized := _profile(profiles[id])
		if normalized.is_empty():
			return _error("Invalid width, lanes, surface, markings or speed limit on profile '%s'." % id)
		normalized_profiles[id] = normalized
	for id in _sorted_ids(segments):
		if not _valid_id(id) or not segments[id] is Dictionary:
			return _error("Invalid segment ID or payload.")
		var segment: Dictionary = segments[id]
		var a: Variant = segment.get("from")
		var b: Variant = segment.get("to")
		var profile_id: Variant = segment.get("profile")
		if not _valid_id(a) or not _valid_id(b) or not _valid_id(profile_id) or a == b:
			return _error("Invalid endpoint or profile IDs on segment '%s'." % id)
		if not normalized_nodes.has(a) or not normalized_nodes.has(b) or not normalized_profiles.has(profile_id):
			return _error("Missing node or profile on segment '%s'." % id)
		var points := PackedVector3Array([normalized_nodes[a].position])
		var controls: Variant = segment.get("points", [])
		if not controls is Array or controls.size() > MAX_CONTROL_POINTS:
			return _error("Invalid or excessive control points on segment '%s'." % id)
		for p in controls:
			var control: Variant = _vector(p)
			if control == null:
				return _error("Invalid control point on segment '%s'." % id)
			points.append(control)
		points.append(normalized_nodes[b].position)
		for i in range(1, points.size()):
			if _xz(points[i] - points[i - 1]).length() < MIN_LEG_M:
				return _error("Duplicate/short planar leg on segment '%s'." % id)
		var profile: Dictionary = normalized_profiles[profile_id]
		var start := _approach(id, points[0], points[1], profile.left_m, profile.right_m)
		var end := _approach(id, points[-1], points[-2], profile.right_m, profile.left_m)
		approaches[a].append(start)
		approaches[b].append(end)
		normalized_segments[id] = {
			"from": a, "to": b, "profile_id": profile_id, "points": points, "start": start, "end": end
		}
	var junctions := {}
	for id in _sorted_ids(approaches):
		var ports: Array = approaches[id]
		if ports.is_empty():
			continue
		ports.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return a.angle < b.angle if not is_equal_approx(a.angle, b.angle) else a.segment < b.segment)
		if ports.size() > 1:
			for i in range(ports.size()):
				var previous: Dictionary = ports[posmod(i - 1, ports.size())]
				var port: Dictionary = ports[i]
				var next: Dictionary = ports[(i + 1) % ports.size()]
				var angle := minf(fposmod(port.angle - previous.angle, TAU), fposmod(next.angle - port.angle, TAU))
				if angle < MIN_ANGLE:
					return _error("Road approaches at node '%s' are closer than 15 degrees; adjust or merge them." % id)
				# Each port fits inside its angular wedge. Adjacent approaches cannot
				# intrude on the patch when lane widths/shoulders differ.
				var radius := maxf(port.left_m, port.right_m)
				port.trim_m = maxf(radius * 0.55, radius / tan(minf(angle * 0.5, PI * 0.49))) + JUNCTION_MARGIN_M
				if port.trim_m > port.first_leg_m - MIN_LEG_M:
					return _error("Not enough straight approach length for junction '%s', segment '%s'." % [id, port.segment])
		var outline := PackedVector3Array()
		var port_ids := PackedStringArray()
		for port in ports:
			var center: Vector3 = port.position.lerp(port.next, port.trim_m / port.first_leg_m)
			# Legacy terrain-conforming roads can supply the exact cut elevation.
			# Pure authored graphs use their interpolated segment grade by default.
			if sample_port_height.is_valid() and port.trim_m > EPSILON:
				var height: Variant = sample_port_height.call(port.segment, _xz(center))
				if not _number(height, -10_000_000.0, 10_000_000.0):
					return _error("Invalid sampled elevation at node '%s'." % id)
				center.y = float(height)
			var basis: Vector2 = port.heading
			port.left = center + _point(_left(basis) * port.left_m)
			port.right = center - _point(_left(basis) * port.right_m)
			port.center = center
			outline.append(port.left)
			outline.append(port.right)
			port_ids.append(port.segment)
		if ports.size() > 1:
			var faces := _faces_for(outline)
			if faces.is_empty():
				return _error("Degenerate junction outline on node '%s'." % id)
			junctions[id] = {"grade": normalized_nodes[id].grade, "segments": port_ids, "outline": outline, "faces": faces}
	var baked_segments := {}
	for id in _sorted_ids(normalized_segments):
		var segment: Dictionary = normalized_segments[id]
		var profile: Dictionary = normalized_profiles[segment.profile_id]
		var baked := _bake_segment(segment, profile)
		if not baked.ok:
			return _error("Segment '%s': %s" % [id, baked.error])
		baked_segments[id] = baked.data
	return {
		"ok": true, "format": FORMAT, "map_id": graph.map_id, "profiles": normalized_profiles,
		"nodes": normalized_nodes, "segments": baked_segments, "junctions": junctions
	}


static func _profile(p: Dictionary) -> Dictionary:
	var forward: Variant = p.get("lanes_forward")
	var reverse: Variant = p.get("lanes_reverse")
	var width: Variant = p.get("lane_width_m")
	var shoulder_left: Variant = p.get("shoulder_left_m", 0.0)
	var shoulder_right: Variant = p.get("shoulder_right_m", 0.0)
	var kind: Variant = p.get("kind")
	var surface: Variant = p.get("surface")
	var marking: Variant = p.get("markings")
	var speed: Variant = p.get("speed_limit_mph")
	var source: Variant = p.get("speed_source")
	if not _integer(forward, 0, 8) or not _integer(reverse, 0, 8) or int(forward) + int(reverse) == 0:
		return {}
	if not _number(width, 1.5, 8.0) or not _number(shoulder_left, 0.0, 15.0) or not _number(shoulder_right, 0.0, 15.0):
		return {}
	if not _valid_id(kind) or not _valid_id(surface) or not marking in MARKINGS:
		return {}
	if speed != null and (not _integer(speed, 5, 120) or not source in SPEED_SOURCES):
		return {}
	if speed == null and source != null:
		return {}
	var lane_total := int(forward) + int(reverse)
	var half := float(width) * lane_total / 2.0
	# Signed offsets are positive to the right when facing from the segment's
	# source node to its destination. Reverse lanes occupy the left side.
	var offsets := PackedFloat32Array()
	var paint := PackedStringArray()
	var edges: bool = marking in ["edge_lines", "lane_and_edge_lines"]
	if edges:
		offsets.append(-half)
		paint.append("edge")
	if marking in ["lane_lines", "lane_and_edge_lines"]:
		for i in range(1, lane_total):
			offsets.append(-half + i * float(width))
			paint.append("center" if i == int(reverse) else "lane")
	elif marking == "center" and int(forward) > 0 and int(reverse) > 0:
		offsets.append(-half + int(reverse) * float(width))
		paint.append("center")
	if edges:
		offsets.append(half)
		paint.append("edge")
	return {
		"kind": kind, "surface": surface, "markings": marking, "speed_limit_mph": null if speed == null else int(speed),
		"speed_source": source, "lanes_forward": int(forward), "lanes_reverse": int(reverse), "lane_width_m": float(width),
		"shoulder_left_m": float(shoulder_left), "shoulder_right_m": float(shoulder_right),
		"left_m": half + float(shoulder_left), "right_m": half + float(shoulder_right), "mark_offsets_m": offsets, "mark_kinds": paint
	}


static func _approach(id: String, pos: Vector3, next: Vector3, left_m: float, right_m: float) -> Dictionary:
	var leg := _xz(next - pos)
	var heading := leg.normalized()
	return {
		"segment": id, "heading": heading, "angle": fposmod(heading.angle(), TAU), "position": pos,
		"next": next, "first_leg_m": leg.length(), "left_m": left_m, "right_m": right_m,
		"trim_m": 0.0
	}


static func _bake_segment(segment: Dictionary, profile: Dictionary) -> Dictionary:
	var points: PackedVector3Array = segment.points
	var start: Dictionary = segment.start
	var end: Dictionary = segment.end
	# Both end trims can fit individually but cross each other on a 2-point segment.
	if points.size() == 2 and start.trim_m + end.trim_m > start.first_leg_m - MIN_LEG_M:
		return _error("Junction trims cross; lengthen edge or consolidate junctions.")
	var left := PackedVector3Array([start.left])
	var right := PackedVector3Array([start.right])
	var center := PackedVector3Array([start.center])
	var stations := PackedFloat32Array([start.trim_m])
	var station := 0.0
	for i in range(1, points.size() - 1):
		var prev := _xz(points[i] - points[i - 1])
		var next := _xz(points[i + 1] - points[i])
		station += prev.length()
		var normal_a := _left(prev.normalized())
		var normal_b := _left(next.normalized())
		var miter := (normal_a + normal_b).normalized()
		var projection := miter.dot(normal_b)
		if projection < 1.0 / MAX_MITER:
			return _error("Turn too sharp for road width; author a longer bend.")
		left.append(points[i] + _point(miter * (profile.left_m / projection)))
		right.append(points[i] - _point(miter * (profile.right_m / projection)))
		center.append(points[i])
		stations.append(station)
	left.append(end.right)
	right.append(end.left)
	center.append(end.center)
	stations.append(station + end.first_leg_m - end.trim_m)
	var outline := left.duplicate()
	for i in range(right.size() - 1, -1, -1):
		outline.append(right[i])
	if not _simple_outline(outline):
		return _error("Road boundaries intersect or contain duplicate points; widen turn radius.")
	var faces := PackedVector3Array()
	for i in range(left.size() - 1):
		# Use cross-section strips (rather than triangulating the whole polygon)
		# to preserve authored elevations along a curved or changing-grade road.
		if _area_xz(left[i], left[i + 1], right[i]) <= EPSILON or _area_xz(left[i + 1], right[i + 1], right[i]) <= EPSILON:
			return _error("A road span folds at a control point; widen turn radius.")
		faces.append_array(PackedVector3Array([left[i], left[i + 1], right[i], left[i + 1], right[i + 1], right[i]]))
	return {"ok": true, "data": {
		"from": segment.from, "to": segment.to, "profile_id": segment.profile_id,
		"left": left, "right": right, "centerline": center, "stations_m": stations, "faces": faces
	}}


static func _faces_for(outline: PackedVector3Array) -> PackedVector3Array:
	if not _simple_outline(outline):
		return PackedVector3Array()
	var flat := PackedVector2Array()
	for p in outline:
		flat.append(_xz(p))
	var triangles := Geometry2D.triangulate_polygon(flat)
	var faces := PackedVector3Array()
	for i in range(0, triangles.size(), 3):
		var a := outline[triangles[i]]
		var b := outline[triangles[i + 1]]
		var c := outline[triangles[i + 2]]
		var area := _area_xz(a, b, c)
		if absf(area) <= EPSILON:
			return PackedVector3Array()
		faces.append_array(PackedVector3Array([a, b, c] if area > 0.0 else [a, c, b]))
	return faces


static func _simple_outline(outline: PackedVector3Array) -> bool:
	for i in range(outline.size()):
		var end_i := (i + 1) % outline.size()
		var a := _xz(outline[i])
		var b := _xz(outline[end_i])
		if a.distance_squared_to(b) < EPSILON:
			return false
		for j in range(i + 2, outline.size()):
			var end_j := (j + 1) % outline.size()
			if end_j == i:
				continue
			var c := _xz(outline[j])
			var d := _xz(outline[end_j])
			if Geometry2D.segment_intersects_segment(a, b, c, d) != null:
				return false
			# Parallel touching/folded edges are not reliably returned by the
			# segment-intersection helper; also reject an endpoint on the other edge.
			if Geometry2D.get_closest_point_to_segment(c, a, b).distance_squared_to(c) < EPSILON:
				return false
			if Geometry2D.get_closest_point_to_segment(a, c, d).distance_squared_to(a) < EPSILON:
				return false
	return true


static func _vector(value: Variant) -> Variant:
	if not value is Array or value.size() != 3:
		return null
	for n in value:
		if not _number(n, -10_000_000.0, 10_000_000.0):
			return null
	return Vector3(value[0], value[1], value[2])


static func _sorted_ids(d: Dictionary) -> Array:
	var ids := d.keys()
	ids.sort_custom(func(a: Variant, b: Variant) -> bool: return str(a) < str(b))
	return ids


static func _valid_id(value: Variant) -> bool:
	if not value is String or value.is_empty() or value.length() > 96:
		return false
	for c in value:
		if not c in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-.":
			return false
	return true


static func _number(value: Variant, low: float, high: float) -> bool:
	return (value is float or value is int) and is_finite(float(value)) and float(value) >= low and float(value) <= high


static func _integer(value: Variant, low: int, high: int) -> bool:
	return _number(value, low, high) and float(value) == float(int(value))


static func _point(xz: Vector2) -> Vector3:
	return Vector3(xz.x, 0.0, xz.y)


static func _xz(p: Vector3) -> Vector2:
	return Vector2(p.x, p.z)


static func _left(dir: Vector2) -> Vector2:
	return Vector2(dir.y, -dir.x)


static func _area_xz(a: Vector3, b: Vector3, c: Vector3) -> float:
	return _xz(b - a).cross(_xz(c - a))


static func _error(message: String) -> Dictionary:
	return {"ok": false, "error": message}
