## City geometry endpoint contract. NYS XY and z-level tags are already rounded
## to 0.01 in the offline pack. Grade tags identify connections; they do NOT set Y.
## This index never guesses that crossing centerlines or nearby ramps connect.
extends RefCounted

const Authoring = preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")

const ENDPOINT_QUANTIZATION := 100.0
const MIN_LEG_M := 0.06
const MIN_JUNCTION_ANGLE_COS := 0.9781476 # 12 degrees
const MIN_THROUGH_ANGLE_COS := -0.12
const MITER_LIMIT := 1.48

var _ports: Dictionary = {}
# Published only after validating the complete native-source fit.
var ordinary_edge_fit: RefCounted


func build(tile_rows: Dictionary) -> void:
	_ports.clear()
	for tile: String in tile_rows:
		for row: Array in tile_rows[tile]:
			if row.size() < 10 or _point(row, true).distance_to(_point(row, false)) <= MIN_LEG_M:
				continue
			_add_end(row, true, tile)
			_add_end(row, false, tile)


func endpoint_count() -> int:
	return _ports.size()


func port(row: Array, start: bool) -> Dictionary:
	var point := _point(row, start)
	var grade := float(row[4 if start else 5])
	var outbound := point.direction_to(_point(row, not start))
	var row_heading := outbound if start else -outbound
	var lateral := Vector2(-row_heading.y, row_heading.x)
	var ends: Array = _ports.get(_key(point, grade), [])
	var legs: Array[Dictionary] = []
	var tiles := {}
	for slot: Array in ends:
		var edge: Array = slot[0]
		var edge_start: bool = slot[1]
		var far := _point(edge, not edge_start)
		var ray := point.direction_to(far)
		legs.append({
			"point": far, "direction": ray, "length": point.distance_to(far), "tile": slot[2],
			"width": Authoring.half_width_at(edge,0.0 if edge_start else 1.0), "route": str(edge[7]), "id": str(edge[9]), "level": float(edge[5 if edge_start else 4]),
			"start": edge_start, "row": edge
		})
		tiles[slot[2]] = true
	var kind := "end"
	var width := float(Authoring.half_width_at(row,0.0 if start else 1.0))
	if legs.size() == 2:
		var first: Vector2 = legs[0].direction
		var second: Vector2 = legs[1].direction
		if first.dot(second) < MIN_THROUGH_ANGLE_COS:
			# In either row's forward frame, both callers compute the same
			# seam line and magnitude (sign may flip when rows face each other).
			var seam_heading := (first - second).normalized()
			if seam_heading.dot(row_heading) < 0.0:
				seam_heading = -seam_heading
			var seam := Vector2(-seam_heading.y, seam_heading.x)
			lateral = seam * minf(MITER_LIMIT, 1.0 / maxf(lateral.dot(seam), 0.01))
			# A discontinuous class/width must share a common physical mouth
			# then taper outward. Use the narrower footprint at the seam.
			width = minf(float(legs[0].width), float(legs[1].width))
			kind = "through"
		else:
			kind = "ambiguous"
	elif legs.size() >= 3:
		kind = "junction" if _separable(legs) else "ambiguous"
	return {"point":point, "grade":grade, "degree":legs.size(), "tile_seam":tiles.size() > 1,
		"kind":kind, "lateral":lateral, "width":width, "legs":legs}


func _add_end(row: Array, start: bool, tile: String) -> void:
	var here := _point(row, start)
	var there := _point(row, not start)
	var level := float(row[4 if start else 5])
	var key := _key(here, level)
	var ins: Array = _ports.get_or_add(key, [])
	for old: Array in ins:
		var prior: Array = old[0]
		if str(prior[9]) == str(row[9]) and _point(prior, not bool(old[1])).distance_squared_to(there) < 0.000025 				and is_equal_approx(float(prior[5 if old[1] else 4]), float(row[5 if start else 4])):
			return # Duplicated geometry is not an extra approach.
	ins.append([row, start, tile])


static func _separable(legs: Array[Dictionary]) -> bool:
	for i in range(legs.size()):
		var a: Vector2 = legs[i].direction
		for j in range(i + 1, legs.size()):
			if a.dot(legs[j].direction) > MIN_JUNCTION_ANGLE_COS:
				return false
	return true


static func _key(point: Vector2, grade: float) -> Vector3i:
	return Vector3i(roundi(point.x * ENDPOINT_QUANTIZATION), roundi(point.y * ENDPOINT_QUANTIZATION),
		roundi(grade * ENDPOINT_QUANTIZATION))


static func _point(row: Array, start: bool) -> Vector2:
	var i := 0 if start else 2
	return Vector2(float(row[i]), float(row[i + 1]))
