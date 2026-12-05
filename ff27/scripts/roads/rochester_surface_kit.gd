## Geometry-independent finish specification for streamed Rochester road meshes.
## All inferred markings are GAME profiles; NYS data provides direction, not paint surveys.
extends RefCounted

const TurnaroundRecords = preload("res://ff27/data/rochester/rochester_turnaround_records.gd")
const Finish = preload("res://ff27/scripts/roads/rochester_road_surface.gdshader")
const Aggregate = preload("res://ff27/assets/rochester_surfaces/asphalt_floor.webp")
const NYSClasses = preload("res://ff27/data/rochester/rochester_street_paint_ids.gd")
const TurnProfiles = preload("res://ff27/scripts/roads/rochester_turn_marking_profiles.gd")
const LOW_VOLUME_CENTER := 512 # profile bit above the 9-bit lane/stripe layout
const DASH_M := 3.048
const PERIOD_M := 12.192


static func asphalt() -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = Finish
	mat.set_shader_parameter("aggregate", Aggregate)
	return mat


static func paint_code(row: Array) -> int:
	var name := str(row[7])
	var direction := str(row[8])
	var f := 1
	var r := 0 if direction in ["TF","FT"] else 1
	var flags := 0
	if row.size() > 10 and row[10] is Dictionary and (not row[10].has("nys_paint_class") or row[10].has("paint_mode") or row[10].has("markings") or row[10].has("lanes_forward") or row[10].has("lanes_reverse")):
		var spec: Dictionary = row[10]
		f = clampi(int(spec.get("lanes_forward", f)),0,7)
		r = clampi(int(spec.get("lanes_reverse", r)),0,7)
		# Profiles express lanes in original geometry direction, overriding OneWay.
		direction = "FT"
		if f == 0:
			f = r
			r = 0
			direction = "TF"
		var mode := str(spec.get("paint_mode",spec.get("markings","none")))
		flags = {"center":2,"edge_lines":1,"lane_lines":6,"lane_and_edge_lines":7}.get(mode,0)
	elif TurnProfiles.south_lanes(row):
		f = 2
		flags = 4 # Explicit two same-direction lanes on this imported carriageway only.
	else:
		var category := street_class(row)
		if category == 0:
			return (-1 if direction=="TF" else 1)*(8*f+64*r)
		if category == 3:
			flags = 1 if r == 0 else 0 # One-way ramp: edges, no invented lane divider.
		elif name.begins_with("I-") and r == 0:
			f = 2 # Representative fit; the source does not provide actual lane inventory.
			flags = 5
		elif is_numbered_route(name):
			if r > 0:
				flags = 3 # Numbered two-way road: center and edge lines.
			else:
				flags = 1
		elif category == 1:
			if r > 0:
				flags = 2 # City arterial: opposing travel, no highway-style white edges.
			elif float(row[6]) >= 4.10:
				f = 2
				flags = 4 # Two plausible same-direction travel lanes.
		elif category == 2 and r > 0 and float(row[6]) >= 4.00:
			flags = 2+LOW_VOLUME_CENTER # Softer/narrower double yellow; not passing guidance.
	# flags=0 still allows plain asphalt/curb treatment on single one-way and off-street lanes.
	return (-1 if direction=="TF" else 1)*(8*f+64*r+flags)


## Approach spans in the original row's UV.x, ordered from the driver's left.
## Preserve the road shader's shoulders, encoded travelling direction and lane
## partition. View/editor stamps use the same effective profile, never a
## second guessed lane count.
static func inbound_lane_spans(row: Array, at_a: bool, half_width: float) -> Array[Vector2]:
	var code := paint_code(row)
	var packed := absi(code)&511
	var f := (packed >> 3)&7
	var r := (packed >> 6)&7
	var span := maxf(0.2,half_width-minf(half_width*0.16,0.68 if r==0 and f>=2 else 0.32))
	var lane_width := span*2.0/maxi(1,f+r)
	var forward := (not at_a) if code>=0 else at_a
	var direction := 1.0 if code>=0 else -1.0
	var result: Array[Vector2] = []
	for i in range(f if forward else r):
		var index := r+i if forward else r-i-1
		var left := (-span+(index if forward else index+1)*lane_width)*direction
		var right := (-span+(index+1 if forward else index)*lane_width)*direction
		result.append(Vector2(left,right))
	return result


static func street_class(row: Array) -> int:
	if row.size()>10 and row[10] is Dictionary and row[10].has("nys_paint_class"):
		return int(row[10].nys_paint_class)
	return NYSClasses.CLASS_BY_ID.get(str(row[9]),0)



static func is_numbered_route(name: String) -> bool:
	for shield in ["I-","S-","US-","U-","NY-","SH-","SC-","IC-"]:
		if name.begins_with(shield) and name.length()>shield.length() and name.substr(shield.length(),1).is_valid_int():
			return true
	return false


static func city_marking_clearance(row: Array) -> bool:
	return street_class(row) in [1,2] and not is_numbered_route(str(row[7]))



static func eligible_walk(row: Array) -> bool:
	var center := Vector2(float(row[0])+float(row[2]),float(row[1])+float(row[3]))*0.5
	var name := str(row[7])
	# Approximate contiguous built-up core, including the eastward Park/East/Monroe
	# street network. A game streetscape envelope, not surveyed sidewalk inventory.
	var core := center.length_squared() < 2000.0*2000.0
	var east_side := Rect2(1200.0,-1250.0,2650.0,3000.0).has_point(center)
	var municipal_street: bool = row.size()>10 and row[10] is Dictionary and str(row[10].get("road_class","")) in ["local","collector","arterial"] and row[10].has("nys_fcc")
	return (core or east_side or municipal_street or TurnaroundRecords.SITES.has(str(row[9]))) and minf(float(row[4]),float(row[5])) < 0.11 \
		and maxf(float(row[4]),float(row[5])) < 0.11 and float(row[6]) >= 3.8 \
		and not (name.begins_with("I-") or name.begins_with("Exit") or name.begins_with("Ramp"))


static func _port(row: Array, back: bool) -> String:
	var ix := 2 if back else 0
	return "%d,%d,%d"%[roundi(float(row[ix])*100.0),roundi(float(row[ix+1])*100.0),
		roundi(float(row[5 if back else 4])*100.0)]


static func _key(row: Array) -> String:
	return "%s:%s:%s"%[str(row[9]),_port(row,false),_port(row,true)]


static func stations_for(tile_rows: Dictionary) -> Dictionary:
	# Walk each same-name degree-two chain across source IDs and streaming tile splits.
	# No false phase link across numbered grades, unrelated routes, or corridor forks.
	var lookup := {}
	var edges := {}
	var adjacent := {}
	for tile: String in tile_rows:
		for row: Array in tile_rows[tile]:
			var id := _key(row)
			if edges.has(id):
				continue
			var route := str(row[7])
			if route in ["","Ramp"]:
				route += str(row[9])
			var a := route+"@"+_port(row,false)
			var b := route+"@"+_port(row,true)
			var length := Vector2(row[0],row[1]).distance_to(Vector2(row[2],row[3]))
			edges[id] = [a,b,length]
			for p in [a,b]:
				if not adjacent.has(p):
					adjacent[p] = []
				adjacent[p].append(id)
	var ports := adjacent.keys()
	ports.sort()
	for p: String in ports:
		if adjacent[p].size() == 2:
			continue
		for edge: String in adjacent[p]:
			if not lookup.has(edge):
				_walk(lookup,edges,adjacent,p,edge)
	# Closed circuits have no endpoint. Anchor a single repeatable seam.
	for p: String in ports:
		for edge: String in adjacent[p]:
			if not lookup.has(edge):
				_walk(lookup,edges,adjacent,p,edge)
	return lookup


static func _walk(lookup: Dictionary, edges: Dictionary, adjacent: Dictionary, start: String, first: String) -> void:
	var p := start
	var edge := first
	var distance := 0.0
	while not lookup.has(edge):
		var info: Array = edges[edge]
		var forward: bool = p == info[0]
		var end := distance+float(info[2])
		lookup[edge] = Vector2(distance,end) if forward else Vector2(end,distance)
		p = info[1] if forward else info[0]
		if adjacent[p].size() != 2:
			break
		edge = adjacent[p][1] if adjacent[p][0] == edge else adjacent[p][0]
		distance = end


static func row_stations(cache: Dictionary, row: Array) -> Vector2:
	return cache.get(_key(row),Vector2(0.0,Vector2(row[0],row[1]).distance_to(Vector2(row[2],row[3]))))
