## Bounded spatial index for Rochester at-grade terrain shaping.
## This conditions the same USGS terrain for drawing and ground collision.
## It is not survey data and does not alter the measured height array.
extends RefCounted

const CELL := 32.0
const TILE := 256.0
const SHOULDER_FULL := 8.0
const SHOULDER_FEATHER := 18.0
const ROAD_CLEARANCE := 0.24

var _buckets: Dictionary = {}
var _fine_tiles: Dictionary = {}
var _deck_height: Callable
var _elevation: Callable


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
			var hint := [a,b,float(row[6]),route]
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
		var extent := 1.0-smoothstep(width+SHOULDER_FULL,limit,sqrt(distance_squared))
		var bounded_cut := maxf(source-4.5, minf(source,deck-ROAD_CLEARANCE))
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
