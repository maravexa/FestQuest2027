## Runtime cuts are indexed against the source rows, never inferred from crossing
## footprints. A junction either owns its whole patch or leaves every arm intact.
extends RefCounted

const Turnaround = preload("res://ff27/scripts/roads/rochester_turnaround.gd")
const SurfaceKit = preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const MotorwayFork = preload("res://ff27/scripts/roads/rochester_motorway_fork.gd")
const MAX_CHAIN_M := 110.0
const MIN_CENTRELINE_DOT := 0.76
const MAX_TRIM_M := 42.0
const ROUND_SAMPLES := 4
const CITY_ROUND_MAX := 14
const CITY_ROUND_STEP_M := 0.70
# Registered NYS 2023 aerial: near-tangent Clinton/Byron curb and four
# exact NYS Streets rows. A moved endpoint or added leg refuses the fit.
const CLINTON_BYRON := Vector2(708.30,494.80)
const CLINTON_PORTS := {
	"437633563":[Vector2(703.09,489.64),24.0],
	"441656495":[Vector2(704.53,482.57),27.0],
	"437633818":[Vector2(716.83,512.00),15.0],
	"448371080":[Vector2(689.60,499.33),14.0],
}
const CLINTON_RESERVE_RATIO := 1.35
const REGISTERED_MAX_GRADE := .045
const REGISTERED_MAX_PORT_ADJUST_M := .17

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
	stats = {"created":0, "short_or_turn":0, "ambiguous":0, "stage_height":0, "crossed_outline":0, "multirow_arms":0, "turnarounds":0, "turnarounds_rejected":0}
	var checked := {}
	var turnaround_candidates: Array[Dictionary] = []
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
				elif port.degree == 1 and port.kind == "end":
					var item := Turnaround.spec(row,center,level)
					if not item.is_empty():
						turnaround_candidates.append({"data":item,"arm":port.legs[0]})
	# Let genuine nearby intersections claim their mouths first.
	for candidate: Dictionary in turnaround_candidates:
		if _bake_turnaround(candidate.data,candidate.arm):
			stats.turnarounds += 1
		else:
			stats.turnarounds_rejected += 1


func _bake_turnaround(data: Array, arm: Dictionary) -> bool:
	var mouth := _walk_to_mouth(arm,float(data[1]),1.35)
	if mouth.is_empty():
		return false
	# Never undo an intersection's cut, even when two sites are close.
	for cut: Array in mouth.cuts:
		if (endpoints.get(cut[0],{}) as Dictionary).has(cut[1]):
			return false
	var patch := Turnaround.patch(data,arm,mouth,_height)
	if patch.is_empty():
		return false
	(by_tile.get_or_add(arm.tile,[]) as Array).append(patch)
	for cut: Array in mouth.cuts:
		var changes: Dictionary = endpoints.get_or_add(cut[0],{})
		changes[cut[1]] = {"t":cut[2]}
	var last: Array = mouth.cuts[-1]
	var opening: Dictionary = endpoints[last[0]][last[1]]
	opening.corners = {1:true,-1:true}
	opening.mouth_left = mouth.hi if last[1] else mouth.lo
	opening.mouth_right = mouth.lo if last[1] else mouth.hi
	return true

func _bake(center: Vector2, level: float, legs: Array, refine_curves: bool = true) -> void:
	var arms := legs.duplicate()
	arms.sort_custom(func(a:Dictionary,b:Dictionary)->bool: return a.direction.angle() < b.direction.angle())
	var lowest := INF
	var highest := -INF
	var owner := str(arms[0].tile)
	var ports: Array[Dictionary] = []
	var registered := _matches_clinton_profile(center,level,arms)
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
		if registered:
			trim=float(CLINTON_PORTS[str(arm.id)][1])
		if trim > MAX_TRIM_M:
			stats.short_or_turn += 1
			return
		var port := _walk_to_mouth(arm,trim,CLINTON_RESERVE_RATIO if registered else 2.06)
		if port.is_empty():
			stats.short_or_turn += 1
			return
		ports.append(port)
	var middle := Vector3(center.x,(lowest+highest)*0.5,center.y)
	var plane := Vector2.ZERO
	if registered:
		# A planar fitted patch tracks the existing local road grades. The
		# grade bound prevents skinny concave ears from becoming tiny walls
		# and each approach uses these very same adjusted mouth vertices.
		plane=_fit_registered_plane(middle,ports)
		if not plane.is_finite():
			stats.stage_height+=1
			return
		for port:Dictionary in ports:
			port.lo=_on_plane(port.lo,middle,plane)
			port.hi=_on_plane(port.hi,middle,plane)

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
				if registered:
					pos=_on_plane(pos,middle,plane)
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
	if registered:
		faces=_registered_faces(ring)
		if faces.is_empty():
			stats.crossed_outline+=1
			return
	else:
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

static func _matches_clinton_profile(center:Vector2,level:float,arms:Array)->bool:
	if center.distance_squared_to(CLINTON_BYRON)>.0001 or absf(level)>=.001 or arms.size()!=CLINTON_PORTS.size():
		return false
	var seen:={}
	for arm:Dictionary in arms:
		var id:=str(arm.id)
		var spec:Array=CLINTON_PORTS.get(id,[])
		if spec.is_empty() or seen.has(id) or absf(float(arm.level))>=.001 \
				or Vector2(arm.point).distance_squared_to(Vector2(spec[0]))>.0001:
			return false
		seen[id]=true
	return true


static func _fit_registered_plane(center:Vector3,ports:Array[Dictionary])->Vector2:
	# Unweighted least-squares gradients, with the authoritative common node
	# height fixed. Refuse if measured mouths are too steep or incompatible.
	var x2:=0.0
	var z2:=0.0
	var xz:=0.0
	var xh:=0.0
	var zh:=0.0
	for port:Dictionary in ports:
		var mid:Vector3=(Vector3(port.lo)+Vector3(port.hi))*.5-center
		x2+=mid.x*mid.x
		z2+=mid.z*mid.z
		xz+=mid.x*mid.z
		xh+=mid.x*mid.y
		zh+=mid.z*mid.y
	var determinant:=x2*z2-xz*xz
	if determinant<.00001:
		return Vector2.INF
	var slope:=Vector2(xh*z2-zh*xz,zh*x2-xh*xz)/determinant
	if slope.length()>REGISTERED_MAX_GRADE:
		return Vector2.INF
	for port:Dictionary in ports:
		for key:String in ["lo","hi"]:
			var v:Vector3=port[key]
			if absf(_on_plane(v,center,slope).y-v.y)>REGISTERED_MAX_PORT_ADJUST_M:
				return Vector2.INF
	return slope


static func _on_plane(p:Vector3,center:Vector3,slope:Vector2)->Vector3:
	return Vector3(p.x,center.y+slope.dot(Vector2(p.x-center.x,p.z-center.z)),p.z)


static func _registered_faces(ring:PackedVector3Array)->PackedVector3Array:
	# Concavity is real at the curb island. A simple bounded polygon never
	# needs overlapping fan triangles. Reject self intersections explicitly.
	var polygon:=PackedVector2Array()
	for v:Vector3 in ring:
		polygon.append(Vector2(v.x,v.z))
	for i:int in polygon.size():
		for j:int in range(i+2,polygon.size()):
			if i==0 and j==polygon.size()-1:
				continue
			if Geometry2D.segment_intersects_segment(polygon[i],polygon[(i+1)%polygon.size()],
					polygon[j],polygon[(j+1)%polygon.size()])!=null:
				return PackedVector3Array()
	var ids:=Geometry2D.triangulate_polygon(polygon)
	var faces:=PackedVector3Array()
	for i:int in range(0,ids.size(),3):
		var a:=ids[i]
		var b:=ids[i+1]
		var c:=ids[i+2]
		if (polygon[b]-polygon[a]).cross(polygon[c]-polygon[a])<0.0:
			var tmp:=b
			b=c
			c=tmp
		faces.append(ring[a])
		faces.append(ring[b])
		faces.append(ring[c])
	return faces


func _walk_to_mouth(first: Dictionary, distance: float, reserve_ratio:float=2.06) -> Dictionary:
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
		if arc >= distance*reserve_ratio+0.12:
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

