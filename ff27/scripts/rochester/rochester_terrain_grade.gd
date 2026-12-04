## Bounded spatial index for Rochester at-grade terrain shaping.
## This conditions the same USGS terrain for drawing and ground collision.
## It is not survey data and does not alter the measured height array.
extends RefCounted
const Kit = preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
# The cut tapers at the city boundary; it does not move authored bridge decks.
const CITY_CUT_M := 0.48
const CUT_SEAT_CLEARANCE_M := 0.14

const CELL := 32.0
const TILE := 256.0
const SHOULDER_FULL := 8.0
const SHOULDER_FEATHER := 18.0
const ROAD_CLEARANCE := 0.24

var _buckets: Dictionary = {}
var _cut_protection: Dictionary = {}
const PROTECTION_RADIUS := 18.0
var _fine_tiles: Dictionary = {}
var _deck_height: Callable
var _elevation: Callable


static func street_cut(p: Vector2, level: float, route: String) -> float:
	if _protected_route(route):
		return 0.0
	var core := 1.0-smoothstep(1520.0,1950.0,p.length())
	var east := smoothstep(1180.0,1450.0,p.x)*(1.0-smoothstep(3350.0,3820.0,p.x))
	east *= smoothstep(-1250.0,-900.0,p.y)*(1.0-smoothstep(1400.0,1750.0,p.y))
	return CITY_CUT_M*maxf(core,east)*(1.0-smoothstep(0.0,0.45,absf(level)))


static func _protected_route(route: String) -> bool:
	return Kit.is_numbered_route(route) or route.begins_with("Exit") or route.begins_with("Ramp") or route.begins_with("to ")


func prepare_cut_transitions(roads: Dictionary) -> void:
	# When a protected route and a cut street use the same source port,
	# they must agree on one height. Taper an approach into the original
	# ground alignment instead of rejecting that entire junction.
	var seen := {}
	for rows: Array in roads.values():
		for row: Array in rows:
			if not _protected_route(str(row[7])):
				continue
			for index: int in [0,2]:
				if absf(float(row[4+int(index==2)]))>0.10:
					continue
				var point := Vector2(row[index],row[index+1])
				if street_cut(point,0.0,"")<0.001 or seen.has(point):
					continue
				seen[point] = true
				var lo := _cell(point-Vector2.ONE*PROTECTION_RADIUS)
				var hi := _cell(point+Vector2.ONE*PROTECTION_RADIUS)
				for x in range(lo.x,hi.x+1):
					for z in range(lo.y,hi.y+1):
						_cut_protection.get_or_add(Vector2i(x,z),[]).append(point)


func cut_at(p: Vector2,level: float,route: String) -> float:
	var cut := street_cut(p,level,route)
	if cut<0.001:
		return 0.0
	var min_dist := PROTECTION_RADIUS*PROTECTION_RADIUS
	for point: Vector2 in _cut_protection.get(_cell(p),[]):
		min_dist=minf(min_dist,p.distance_squared_to(point))
	return cut*smoothstep(0.0,PROTECTION_RADIUS*PROTECTION_RADIUS,min_dist)


func build(roads: Dictionary, heights: Callable, deck: Callable) -> void:
	_elevation = heights
	_deck_height = deck
	for key: String in roads:
		var parts := key.split(",",false,1)
		var tile := Vector2i(int(parts[0]),int(parts[1]))
		var downtown := (Vector2(tile)*TILE + Vector2(128,128)).distance_squared_to(Vector2(350,-350)) <= 2400.0*2400.0
		for row: Array in roads[key]:
			var route := str(row[7])
			if downtown or route.begins_with("I-") or route.begins_with("S-"):
				_fine_tiles[tile] = true
			# Do not infer deck grades from a topological z level. Ground
			# conditioning is only permitted when both endpoints are at grade.
			if maxf(absf(float(row[4])),absf(float(row[5]))) > 0.001:
				continue
			var a := Vector2(float(row[0]),float(row[1]))
			var b := Vector2(float(row[2]),float(row[3]))
			if a.distance_squared_to(b) < 0.01:
				continue
			var marker := a.lerp(b,0.5)
			if float(deck.call(marker,0.0,route))-float(heights.call(marker.x,marker.y)) > 0.60:
				continue # independently authored elevated bridge approach
			var radius := float(row[6])+SHOULDER_FEATHER
			var hint := [a,b,float(row[6]),route,Kit.eligible_walk(row)]
			var start := _cell(a.min(b)-Vector2.ONE*radius)
			var end := _cell(a.max(b)+Vector2.ONE*radius)
			for x in range(start.x,end.x+1):
				for z in range(start.y,end.y+1):
					var bucket_key := Vector2i(x,z)
					if not _buckets.has(bucket_key):
						_buckets[bucket_key] = []
					_buckets[bucket_key].append(hint)


func is_fine(tile: Vector2i) -> bool:
	return _fine_tiles.has(tile)


func sample(p: Vector2) -> float:
	var source := float(_elevation.call(p.x,p.y))
	var result := source
	for hint: Array in _buckets.get(_cell(p),[]):
		var closest := Geometry2D.get_closest_point_to_segment(p,hint[0],hint[1])
		var distance_squared := p.distance_squared_to(closest)
		var width := float(hint[2])
		var limit := width+SHOULDER_FEATHER
		if distance_squared >= limit*limit:
			continue
		var deck := float(_deck_height.call(closest,0.0,hint[3]))
		# The bridge transition can start between source segment samples. Never
		# lower the bare terrain under the independently elevated portion.
		if deck-float(_elevation.call(closest.x,closest.y)) > 0.60:
			continue
		# Under the city carriageway, reserve clearance; beyond the walk
		# the cut returns to the existing terrain, not to a lowered trench.
		# Keep the wider inherited shoulder cut for freeway/raised approaches.
		var is_street: bool = hint[4] and cut_at(closest,0.0,hint[3])>0.10
		var extent := 1.0-smoothstep(width+SHOULDER_FULL,limit,sqrt(distance_squared))
		var clearance := ROAD_CLEARANCE
		if is_street:
			var distance := sqrt(distance_squared)
			extent = 1.0-smoothstep(width+5.0,width+12.0,distance)
			clearance = lerpf(ROAD_CLEARANCE,CUT_SEAT_CLEARANCE_M,smoothstep(width,width+3.0,distance))
		var bounded_cut := maxf(source-4.5, minf(source,deck-clearance))
		result = minf(result,lerpf(source,bounded_cut,extent))
	return result


func sample_vertex(tile: Vector2i, ix: int, iz: int, divisions: int) -> float:
	var step := TILE/float(divisions)
	var p := Vector2(tile)*TILE+Vector2(ix,iz)*step
	# At a mixed-resolution border, every fine midpoint lies on the
	# neighboring coarse edge exactly; both ends use the same sampler.
	if divisions == 32:
		var along_z := (ix == 0 and not is_fine(tile+Vector2i.LEFT)) or (ix == 32 and not is_fine(tile+Vector2i.RIGHT))
		if along_z and iz % 2 != 0:
			return (sample(p-Vector2(0,step))+sample(p+Vector2(0,step)))*0.5
		var along_x := (iz == 0 and not is_fine(tile+Vector2i.UP)) or (iz == 32 and not is_fine(tile+Vector2i.DOWN))
		if along_x and ix % 2 != 0:
			return (sample(p-Vector2(step,0))+sample(p+Vector2(step,0)))*0.5
	return sample(p)


func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x/CELL),floori(p.y/CELL))
