## Runtime cuts are indexed against the source rows, never inferred from crossing
## footprints. A junction either owns its whole patch or leaves every arm intact.
extends RefCounted

const SurfaceKit = preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const MotorwayFork = preload("res://ff27/scripts/roads/rochester_motorway_fork.gd")
const MAX_CHAIN_M := 110.0
const MIN_CENTRELINE_DOT := 0.76
const MAX_TRIM_M := 42.0
const ROUND_SAMPLES := 4
const CITY_ROUND_MAX := 14
const CITY_ROUND_STEP_M := 0.70

var endpoints: Dictionary = {} # row -> {true: source t cut from a, false: cut from b}
var by_tile: Dictionary = {}
var stats: Dictionary = {}
var _net: RefCounted
var _height: Callable

func build(rows_by_tile: Dictionary, topo: RefCounted, height: Callable, pilot_point: Vector2) -> void:
	_net = topo
	_height = height
	endpoints.clear()
	by_tile.clear()
	stats = {"created":0, "short_or_turn":0, "ambiguous":0, "stage_height":0, "crossed_outline":0, "multirow_arms":0}
	var checked := {}
	for rows: Array in rows_by_tile.values():
		for row: Array in rows:
			for start: bool in [true,false]:
				var i := 0 if start else 2
				var center := Vector2(row[i],row[i+1])
				var level := float(row[4 if start else 5])
				var key := Vector3i(roundi(center.x*100.0),roundi(center.y*100.0),roundi(level*100.0))
				if checked.has(key) or center.distance_squared_to(pilot_point)<0.0001:
					continue
				checked[key] = true
				# Declared at-grade convergence already owns its entire deck.
				# A city-style fan here would duplicate the paint and collider.
				if MotorwayFork.owns_join(row,center,level):
					continue
				var port: Dictionary = _net.port(row,start)
				if port.kind == "junction":
					_bake(center,level,port.legs)
				elif port.degree >= 3:
					stats.ambiguous += 1

func _bake(center: Vector2, level: float, legs: Array, refine_curves: bool = true) -> void:
	var arms := legs.duplicate()
	arms.sort_custom(func(a:Dictionary,b:Dictionary)->bool: return a.direction.angle() < b.direction.angle())
	var lowest := INF
	var highest := -INF
	var owner := str(arms[0].tile)
	var ports: Array[Dictionary] = []
	for arm: Dictionary in arms:
		var y := float(_height.call(center,level,arm.route))
		lowest=minf(lowest,y)
		highest=maxf(highest,y)
		if str(arm.tile)<owner:
			owner=str(arm.tile)
	if highest-lowest > 0.1:
		stats.stage_height += 1
		return # Synthetic bridge subsection disagrees in height despite matching topological tag.
	for i in arms.size():
		var arm: Dictionary = arms[i]
		var width := float(arm.width)
		var trim := maxf(2.5, width*0.75)
		for offset in [-1,1]:
			var other: Dictionary = arms[posmod(i+int(offset),arms.size())]
			var gap := fposmod((other.direction.angle()-arm.direction.angle())*int(offset),TAU)
			var fit := maxf(width,other.width)/tan(minf(PI*0.49,gap*0.5))
			trim = maxf(trim,fit+clampf(width*0.68,1.4,4.8))
		if trim > MAX_TRIM_M:
			stats.short_or_turn += 1
			return
		var port := _walk_to_mouth(arm,trim)
		if port.is_empty():
			stats.short_or_turn += 1
			return
		ports.append(port)

	# Sorted outward rays delimit clockwise wedges in XZ (Godot front face from above).
	# Only curved outside sectors receive fascias. Flat mouths match un-crowned
	# approach stations exactly; no z-biased overlaid center collider.
	var ring := PackedVector3Array()
	var fascia_lines := PackedVector3Array()
	var corners: Array[Dictionary] = []
	for i in ports.size():
		var one: Dictionary = ports[i]
		var two: Dictionary = ports[(i+1)%ports.size()]
		var lo: Vector3 = one.lo
		var hi: Vector3 = one.hi
		var next: Vector3 = two.lo
		ring.append(lo)
		# The approaching deck has two crown bands. Matching both of its port
		# edges avoids a raster T-junction along an otherwise straight mouth.
		ring.append((lo+hi)*0.5)
		ring.append(hi)
		var a := Vector2(hi.x,hi.z)
		var b := Vector2(next.x,next.z)
		var p: Variant = Geometry2D.line_intersects_line(a,one.dir,b,two.dir)
		var previous := hi
		var perimeter := PackedVector3Array([hi])
		if p is Vector2 and p.distance_to(a)<MAX_TRIM_M and p.distance_to(b)<MAX_TRIM_M and (p-a).dot(one.dir)<-0.05 and (p-b).dot(two.dir)<-0.05:
			var samples := ROUND_SAMPLES
			if refine_curves and SurfaceKit.eligible_walk(one.row) and SurfaceKit.eligible_walk(two.row):
				# Refine only the actual curved corners. Keep highway and
				# non-urban topology and triangle budgets unchanged.
				samples = clampi(ceili((a.distance_to(p)+p.distance_to(b))/CITY_ROUND_STEP_M),ROUND_SAMPLES,CITY_ROUND_MAX)
			for k in range(1,samples):
				var t := float(k)/samples
				var point: Vector2 = a.lerp(p,t).lerp(p.lerp(b,t),t)
				var pos := Vector3(point.x,lerpf(hi.y,next.y,t),point.y)
				ring.append(pos)
				perimeter.append(pos)
				fascia_lines.append(previous)
				fascia_lines.append(pos)
				previous = pos
		fascia_lines.append(previous)
		fascia_lines.append(next)
		perimeter.append(next)
		corners.append({"edge":perimeter,"start_out":Vector2(-one.dir.y,one.dir.x),
			"end_out":Vector2(two.dir.y,-two.dir.x),"start_row":one.row,"end_row":two.row})

	var faces := PackedVector3Array()
	var middle := Vector3(center.x,(lowest+highest)*0.5,center.y)
	for i in ring.size():
		var a := ring[i]
		var b := ring[(i+1)%ring.size()]
		var d1 := Vector2(a.x,a.z)-center
		var d2 := Vector2(b.x,b.z)-center
		if d1.cross(d2) < 0.0001:
			if refine_curves:
				# Sharper GIS forks may pass at the conservative four steps
				# but fold at the tighter curvature. Prefer their existing
				# continuous deck to losing the accepted junction entirely.
				_bake(center,level,legs,false)
			else:
				stats.crossed_outline += 1
			return # Reject folded fan, including mouths that kink beyond their wedge.
		faces.append(middle)
		faces.append(a)
		faces.append(b)
	var tile_patches: Array = by_tile.get_or_add(owner,[])
	tile_patches.append({"faces":faces, "fascia":fascia_lines, "center":middle, "ports":ports.size(),"corners":corners})
	for i in ports.size():
		var port: Dictionary=ports[i]
		if port.cuts.size()>1:
			stats.multirow_arms+=1
		for cut: Array in port.cuts:
			var changes: Dictionary = endpoints.get_or_add(cut[0],{})
			changes[cut[1]] = {"t":cut[2]}
		var last: Array = port.cuts[-1]
		var with_next := SurfaceKit.eligible_walk(port.row) and SurfaceKit.eligible_walk(ports[(i+1)%ports.size()].row)
		var with_previous := SurfaceKit.eligible_walk(port.row) and SurfaceKit.eligible_walk(ports[posmod(i-1,ports.size())].row)
		var signs := {1:with_next,-1:with_previous} if last[1] else {-1:with_next,1:with_previous}
		var cut_at_mouth: Dictionary = endpoints[last[0]][last[1]]
		cut_at_mouth.corners = signs
		cut_at_mouth.mouth_left = port.hi if last[1] else port.lo
		cut_at_mouth.mouth_right = port.lo if last[1] else port.hi
	stats.created+=1

func _walk_to_mouth(first: Dictionary, distance: float) -> Dictionary:
	var row: Array = first.row
	var start: bool = first.start
	var forward: Vector2 = first.direction
	var route_id: String = first.id
	var arc := 0.0
	var cuts: Array = []
	var mouth := {}
	# Reserving 51% of the straight chain beyond our cut means two neighboring
	# junctions cannot consume the same bit of carriageway, even across a tile.
	for step in 40:
		var i := 0 if start else 2
		var j := 2-i
		var a := Vector2(row[i],row[i+1])
		var b := Vector2(row[j],row[j+1])
		var dir := a.direction_to(b)
		var len := a.distance_to(b)
		if len < 0.06 or (mouth.is_empty() and dir.dot(forward)<MIN_CENTRELINE_DOT):
			return {}
		if mouth.is_empty():
			var spent := clampf(distance-arc,0.0,len)
			var t := spent/len if start else 1.0-spent/len
			cuts.append([row,start,t])
			if arc+len >= distance:
				var pos := a+dir*spent
				var y := float(_height.call(pos,lerpf(row[4],row[5],t),row[7]))
				var offset := Vector2(-dir.y,dir.x)*float(row[6])
				mouth={"row":row,"dir":dir, "lo":Vector3(pos.x-offset.x,y,pos.y-offset.y),
					"hi":Vector3(pos.x+offset.x,y,pos.y+offset.y),"cuts":cuts}
		arc+=len
		if arc >= distance*2.06+0.12:
			return mouth
		if arc>MAX_CHAIN_M:
			break
		var end: Dictionary = _net.port(row,not start)
		if end.kind != "through":
			break
		var onward := {}
		for leg: Dictionary in end.legs:
			if leg.row != row and str(leg.id)==route_id and is_equal_approx(leg.width,first.width):
				onward=leg
				break
		if onward.is_empty():
			break
		row=onward.row
		start=onward.start
	return {}

