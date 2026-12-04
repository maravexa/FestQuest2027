## Bounded spatial index for Rochester at-grade terrain shaping.
## This conditions the same USGS terrain for drawing and ground collision.
## It is not survey data and does not alter the measured height array.
extends RefCounted
const Kit = preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
# The cut tapers at the city boundary; it does not move authored bridge decks.
const CITY_CUT_M := 0.48
const CUT_SEAT_CLEARANCE_M := 0.14

const CELL := 16.0
const TILE := 256.0
const SHOULDER_FULL := 8.0
const SHOULDER_FEATHER := 18.0
const ROAD_CLEARANCE := 0.24
const FITTED_ROAD_CLEARANCE := 0.46

var _buckets: Dictionary = {}
var _cut_protection: Dictionary = {}
const PROTECTION_RADIUS := 18.0
const GEOMETRY_SAMPLE_M := 4.0
const NORMAL_SAMPLE_M := 8.0
const NORMAL_STRIDE := 2
const PLAYTEST_DETAIL := [Vector2(-108,-275),Vector2(2100,370)]
const DETAIL_RADIUS_M := 290.0
var _fine_tiles: Dictionary = {}
var _height_cache: Dictionary = {}
var _normal_cache: Dictionary = {}
var _relief := FastNoiseLite.new()
var _deck_height: Callable
var _elevation: Callable
var _use_rochester_reference := false


static func street_cut(p: Vector2, level: float, route: String) -> float:
	if _protected_route(route):
		return 0.0
	return _unprotected_cut(p)*(1.0-smoothstep(0.0,0.45,absf(level)))


static func _unprotected_cut(p: Vector2) -> float:
	var core := 1.0-smoothstep(1520.0,1950.0,p.length())
	var east := smoothstep(1180.0,1450.0,p.x)*(1.0-smoothstep(3350.0,3820.0,p.x))
	east *= smoothstep(-1250.0,-900.0,p.y)*(1.0-smoothstep(1400.0,1750.0,p.y))
	return CITY_CUT_M*maxf(core,east)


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
	return _protect_cut(p,street_cut(p,level,route))


func _protect_cut(p: Vector2, cut: float) -> float:
	if cut<0.001:
		return 0.0
	var here := _cell(p)
	if not _cut_protection.has(here):
		return cut
	var min_dist := PROTECTION_RADIUS*PROTECTION_RADIUS
	for point: Vector2 in _cut_protection[here]:
		min_dist=minf(min_dist,p.distance_squared_to(point))
	return cut*smoothstep(0.0,PROTECTION_RADIUS*PROTECTION_RADIUS,min_dist)


func build(roads: Dictionary, heights: Callable, deck: Callable, use_rochester_reference: bool = false, alignment: RefCounted = null) -> void:
	_elevation = heights
	_deck_height = deck
	_use_rochester_reference = use_rochester_reference
	_relief.seed = 42765
	_relief.frequency = 0.061
	_relief.fractal_octaves = 2
	for key: String in roads:
		var parts := key.split(",",false,1)
		var tile := Vector2i(int(parts[0]),int(parts[1]))
		var downtown := (Vector2(tile)*TILE + Vector2(128,128)).distance_squared_to(Vector2(350,-350)) <= 2400.0*2400.0
		for row: Array in roads[key]:
			var route := str(row[7])
			if downtown or route.begins_with("I-") or route.begins_with("S-"):
				_fine_tiles[tile] = true
			var a := Vector2(float(row[0]),float(row[1]))
			var b := Vector2(float(row[2]),float(row[3]))
			if a.distance_squared_to(b) < 0.01:
				continue
			var fitted: bool = alignment!=null and alignment.intersects_segment(a,b,route,row[4],row[5])
			var ordinary: bool = alignment!=null and alignment.ordinary.matches_segment(a,b,route,row[4],row[5])
			if not fitted and maxf(absf(float(row[4])),absf(float(row[5]))) > 0.001:
				continue
			var marker := a.lerp(b,0.5)
			# The upper profile never depresses ground below a bridge simply
			# because a topology tag changed. A fitted *cut* may seat the land
			# near a formerly elevated row that now approaches the true slope.
			var marker_level := lerpf(float(row[4]),float(row[5]),0.5)
			if not fitted and float(deck.call(marker,marker_level,route))-float(heights.call(marker.x,marker.y)) > 0.60:
				continue
			var width := float(row[6])
			var radius := width+SHOULDER_FEATHER
			# When the standard at-grade sampler is in use, the height callback is
			# exactly DEM + .25 - cut, except I-490's separately modeled bridge.
			# Resolve route identity once when reading the GIS, not per projection.
			var hint := [a,b,width,route,Kit.eligible_walk(row),radius*radius,
				not _protected_route(route),route=="I-490" or fitted or ordinary,
				width*width,(width+10.0)*(width+10.0),float(row[4]),float(row[5]),fitted]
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


func divisions_at(tile: Vector2i) -> int:
	var center := (Vector2(tile)+Vector2(0.5,0.5))*TILE
	for place: Vector2 in PLAYTEST_DETAIL:
		if center.distance_squared_to(place) < DETAIL_RADIUS_M*DETAIL_RADIUS_M:
			return 64
	return 32 if is_fine(tile) else 16


func begin_patch() -> void:
	_height_cache.clear()
	_normal_cache.clear()


func sample(p: Vector2) -> float:
	var source := float(_elevation.call(p.x,p.y))
	var result := source
	var detail := 1.0
	for hint: Array in _buckets.get(_cell(p),[]):
		var closest := Geometry2D.get_closest_point_to_segment(p,hint[0],hint[1])
		var distance_squared := p.distance_squared_to(closest)
		if distance_squared >= float(hint[5]):
			continue
		if detail>0.0:
			detail=minf(detail,smoothstep(hint[8],hint[9],distance_squared))
		var width := float(hint[2])
		var cut := _protect_cut(closest,_unprotected_cut(closest)) if hint[6] else 0.0
		var is_street: bool = hint[4] and cut>0.10
		var distance := sqrt(distance_squared)
		if is_street and distance>=width+12.0:
			continue
		var deck: float
		if _use_rochester_reference and not hint[7]:
			var raw := source if distance_squared==0.0 else float(_elevation.call(closest.x,closest.y))
			deck=raw+0.25-cut
			# h - raw <= .25 here; the separately authored bridge may exceed .60.
		else:
			var level := 0.0
			if hint[12]:
				var a: Vector2=hint[0]
				var b: Vector2=hint[1]
				level=lerpf(hint[10],hint[11],clampf(a.distance_to(closest)/a.distance_to(b),0.0,1.0))
			deck=float(_deck_height.call(closest,level,hint[3]))
			if deck-float(_elevation.call(closest.x,closest.y))>0.60:
				continue
		var extent := 1.0-smoothstep(width+SHOULDER_FULL,width+SHOULDER_FEATHER,distance)
		var clearance := FITTED_ROAD_CLEARANCE if hint[12] else ROAD_CLEARANCE
		if is_street:
			extent=1.0-smoothstep(width+5.0,width+12.0,distance)
			clearance=lerpf(ROAD_CLEARANCE,CUT_SEAT_CLEARANCE_M,smoothstep(width,width+3.0,distance))
		var bounded_cut := maxf(source-4.5, minf(source,deck-clearance))
		result = minf(result,lerpf(source,bounded_cut,extent))
	# Survey grid stays unchanged. Subtle game-authored relief on unpaved land
	# is suppressed around road cuts, so it cannot poke through driving surfaces.
	return result+_relief.get_noise_2d(p.x,p.y)*0.21*detail


# Every 4m node samples the exact same world point. Cache only while building
# one cell (plus its visible apron fringe), not a persistent metro-scale grid.
func _sample_grid(grid: Vector2i) -> float:
	if not _height_cache.has(grid):
		_height_cache[grid] = sample(Vector2(grid)*GEOMETRY_SAMPLE_M)
	return _height_cache[grid]


func _normal_grid(grid: Vector2i) -> Vector3:
	if not _normal_cache.has(grid):
		var p := grid*NORMAL_STRIDE
		var dx := _sample_grid(p+Vector2i.RIGHT*NORMAL_STRIDE)-_sample_grid(p+Vector2i.LEFT*NORMAL_STRIDE)
		var dz := _sample_grid(p+Vector2i.DOWN*NORMAL_STRIDE)-_sample_grid(p+Vector2i.UP*NORMAL_STRIDE)
		_normal_cache[grid] = Vector3(-dx,NORMAL_SAMPLE_M*2.0,-dz).normalized()
	return _normal_cache[grid]


func shading_normal(p: Vector2) -> Vector3:
	var u := p/NORMAL_SAMPLE_M
	var g := Vector2i(floori(u.x),floori(u.y))
	var w := u-Vector2(g)
	var a := _normal_grid(g)
	if w.length_squared() < 0.000001:
		return a
	var b := _normal_grid(g+Vector2i.RIGHT)
	var c := _normal_grid(g+Vector2i.DOWN)
	if w.x+w.y <= 1.0:
		return a*(1.0-w.x-w.y)+b*w.x+c*w.y
	return _normal_grid(g+Vector2i(1,1))*(w.x+w.y-1.0)+b*(1.0-w.y)+c*(1.0-w.x)


# At a heterogeneous boundary, constrain the fine profile to the coarse
# geometric edge. Normals interpolate that same coarse varying, not a second
# smooth curve on the fine side (which would light a continuous mesh as a crack).
func _edge_span(tile: Vector2i, ix: int, iz: int, divisions: int) -> Vector2i:
	if ix==0 or ix==divisions:
		var neighbor := divisions_at(tile+(Vector2i.LEFT if ix==0 else Vector2i.RIGHT))
		if neighbor < divisions:
			var ratio := divisions/neighbor
			var r := iz%ratio
			if r != 0:
				return Vector2i(0,ratio)
	if iz==0 or iz==divisions:
		var neighbor := divisions_at(tile+(Vector2i.UP if iz==0 else Vector2i.DOWN))
		if neighbor < divisions:
			var ratio := divisions/neighbor
			var r := ix%ratio
			if r != 0:
				return Vector2i(ratio,0)
	return Vector2i.ZERO


func vertex_frame(tile: Vector2i, ix: int, iz: int, divisions: int) -> Vector4:
	var stride := int(TILE/GEOMETRY_SAMPLE_M)/divisions
	var p := tile*int(TILE/GEOMETRY_SAMPLE_M)+Vector2i(ix,iz)*stride
	var seam := _edge_span(tile,ix,iz,divisions)
	if seam == Vector2i.ZERO:
		var n := shading_normal(Vector2(p)*GEOMETRY_SAMPLE_M)
		return Vector4(n.x,n.y,n.z,_sample_grid(p))
	var r := ix%seam.x if seam.x>0 else iz%seam.y
	var ratio := seam.x if seam.x>0 else seam.y
	var direction := Vector2i.RIGHT if seam.x>0 else Vector2i.DOWN
	var lo := p-direction*stride*r
	var hi := lo+seam*stride
	var t := float(r)/ratio
	var n := shading_normal(Vector2(lo)*GEOMETRY_SAMPLE_M).lerp(shading_normal(Vector2(hi)*GEOMETRY_SAMPLE_M),t)
	return Vector4(n.x,n.y,n.z,lerpf(_sample_grid(lo),_sample_grid(hi),t))


func sample_vertex(tile: Vector2i, ix: int, iz: int, divisions: int) -> float:
	var stride := int(TILE/GEOMETRY_SAMPLE_M)/divisions
	var p := tile*int(TILE/GEOMETRY_SAMPLE_M)+Vector2i(ix,iz)*stride
	var seam := _edge_span(tile,ix,iz,divisions)
	if seam == Vector2i.ZERO:
		return _sample_grid(p)
	var r := ix%seam.x if seam.x>0 else iz%seam.y
	var ratio := seam.x if seam.x>0 else seam.y
	var direction := Vector2i.RIGHT if seam.x>0 else Vector2i.DOWN
	var lo := p-direction*stride*r
	return lerpf(_sample_grid(lo),_sample_grid(lo+seam*stride),float(r)/ratio)


func _cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x/CELL),floori(p.y/CELL))
