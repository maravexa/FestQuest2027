## Stable binding between an authoring document and actual imported arms.
## Width, paint and junction speed are editable here; topology outside these ports stays imported.
extends RefCounted

const Baker = preload("res://ff27/scripts/roads/road_graph_baker.gd")
const TILE := Vector2i(-1, -2)
const CENTER := Vector2(-88.06, -285.06)
const ID := "west_main_fitzhugh"
const LEGACY_HALF_M := 4.2
const ARMS := {
	"437631335": "West Main Street",
	"437631336": "North Fitzhugh Street",
	"437631424": "West Main Street",
	"437631723": "South Fitzhugh Street"
}


## Called only during map ingestion, before grade/road caches and streamed meshes.
## A malformed or unsupported edit never partially modifies the imported rows.
static func prepare(rows: Array, deck_at: Callable, saved: Dictionary = {}) -> Dictionary:
	var cuts := {}
	var road_ids := {}
	var nodes := {ID: {"position": [CENTER.x, deck_at.call(CENTER, 0.0, "West Main Street"), CENTER.y], "grade": 0}}
	var segments := {}
	for i in range(rows.size()):
		var row: Array = rows[i]
		if row.size() < 10:
			continue
		var a := Vector2(float(row[0]), float(row[1]))
		var b := Vector2(float(row[2]), float(row[3]))
		var at_a := a.distance_squared_to(CENTER) < 0.0004
		var at_b := b.distance_squared_to(CENTER) < 0.0004
		if not at_a and not at_b:
			continue
		# A bridge sharing only the planar center is not one of the four arms.
		if not is_zero_approx(float(row[4])) and not is_zero_approx(float(row[5])):
			continue
		var road_id := str(row[9])
		if at_a == at_b or ARMS.get(road_id) != row[7] or road_ids.has(road_id) or not is_equal_approx(float(row[6]), LEGACY_HALF_M):
			return {}
		if not is_zero_approx(float(row[4])) or not is_zero_approx(float(row[5])):
			return {}
		var end := b if at_a else a
		road_ids[road_id] = i
		cuts[i] = {"from_center": at_a, "source_id": road_id}
		nodes[road_id] = {"position": [end.x, deck_at.call(end, 0.0, ARMS[road_id]), end.y], "grade": 0}
		segments[road_id] = {"from": ID, "to": road_id, "profile": "matching_legacy"}
	if cuts.size() != ARMS.size():
		return {}
	var graph := {
		"format": 1, "map_id": "fq_rochester", "nodes": nodes, "segments": segments,
		"profiles": {"matching_legacy": {
			"kind": "local", "surface": "asphalt", "markings": "none",
			"lanes_forward": 1, "lanes_reverse": 1, "lane_width_m": 3.5,
			"shoulder_left_m": 0.7, "shoulder_right_m": 0.7
		}}
	}
	var seed := graph.duplicate(true)
	var authored := false
	if saved.get("ok", false) and saved.get("found", false):
		if accepts_profile_edit(seed, saved.graph):
			authored = true
			graph = saved.graph
		else:
			push_warning("Rochester: saved West Main graph exceeds its supported editable fields; using imported roads.")
	var baked := Baker.bake(graph, func(segment: String, p: Vector2) -> float: return deck_at.call(p, 0.0, ARMS[segment]))
	if not baked.ok or not baked.junctions.has(ID):
		return prepare(rows, deck_at) if authored else {}
	var profile: Dictionary = baked.profiles.matching_legacy
	for id in road_ids:
		var arm: Dictionary = baked.segments[id]
		var point: Vector3 = arm.centerline[0]
		cuts[road_ids[id]].point = Vector2(point.x, point.z)
		cuts[road_ids[id]].left = arm.left[0]
		cuts[road_ids[id]].right = arm.right[0]
		if authored:
			var row: Array = rows[road_ids[id]].duplicate()
			var cut: Dictionary = cuts[road_ids[id]]
			row[6] = profile.left_m
			var metadata := {"paint_mode": profile.markings, "from_center": cut.from_center,
				"source_length_m": Vector2(row[0], row[1]).distance_to(Vector2(row[2], row[3])),
				"legacy_half_m": LEGACY_HALF_M, "lane_width_m": profile.lane_width_m,
				"kind": profile.kind, "speed_limit_mph": profile.speed_limit_mph,
				"lanes_forward": profile.lanes_forward, "lanes_reverse": profile.lanes_reverse,
				"shoulder_left_m": graph.profiles.matching_legacy.shoulder_left_m,
				"shoulder_right_m": graph.profiles.matching_legacy.shoulder_right_m}
			row.append(metadata)
			rows[road_ids[id]] = row
	var patch: Dictionary = baked.junctions[ID]
	return {"cuts": cuts, "outline": patch.outline, "faces": patch.faces, "authoring_seed": seed, "applied_revision": saved.get("revision", "") if authored else ""}


## The shipping editor can change a profile, not move imported intersections,
## reroute traffic or change zoning. Refuse a valid-but-incompatible document.
static func accepts_profile_edit(seed: Dictionary, candidate: Dictionary) -> bool:
	if not candidate.get("profiles", {}).has("matching_legacy"):
		return false
	var expected: Dictionary = seed.duplicate(true)
	var edit: Dictionary = candidate.profiles.matching_legacy
	expected.profiles.matching_legacy.lane_width_m = edit.lane_width_m
	expected.profiles.matching_legacy.markings = edit.markings
	var speed: Variant = edit.get("speed_limit_mph")
	if speed != null:
		if not (speed is int or speed is float) or float(speed)!=floorf(float(speed)) \
				or float(speed)<5.0 or float(speed)>85.0 or edit.get("speed_source")!="authored":
			return false
		expected.profiles.matching_legacy["speed_limit_mph"] = speed
		expected.profiles.matching_legacy["speed_source"] = "authored"
	# A JSON round-trip normalizes ints/floats from native source vs saved data.
	return JSON.parse_string(JSON.stringify(expected, "", true, true)) == candidate


## Linear station comes from the *original* source endpoints, not the trimmed
## junction ports. The last meters taper to the unchanged neighboring import.
static func half_width_at(row: Array, source_t: float) -> float:
	if row.size()>10 and row[10] is Dictionary and row[10].has("inventory_half_ends"):
		# Junction and topology mouths see the same conservative inventory
		# port, instead of the largest outer shoulder anywhere in the row.
		var pair:=Vector2(row[10].inventory_half_ends)
		return lerpf(pair.x,pair.y,clampf(source_t,0.0,1.0))
	if row.size() <= 10 or not row[10] is Dictionary or not row[10].has("legacy_half_m"):
		return float(row[6])
	var m: Dictionary = row[10]
	var distance_to_unedited: float = (1.0 - source_t if m.from_center else source_t) * m.source_length_m
	return lerpf(float(m.legacy_half_m), float(row[6]), smoothstep(0.0, 8.0, distance_to_unedited))
