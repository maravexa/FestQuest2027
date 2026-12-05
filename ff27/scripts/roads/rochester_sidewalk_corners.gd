## Walk-and-curb returns around validated asphalt junctions. Port boundaries are
## shared with their approach ribbons. No sidewalks are painted across live lanes.
extends RefCounted

const Kit = preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const Space = preload("res://ff27/scripts/roads/rochester_footway_space.gd")
const BankClip = preload("res://ff27/scripts/roads/rochester_footway_bank_clip.gd")
const WIDTH_M := 1.85
const LIP_M := 0.145
const BEVEL_M := 0.38
const MIN_AREA := 0.00001
const ROOM_FEATHER_M := 3.0
const FULL_BUDGET_M := WIDTH_M+0.28
const RECOVERY_SCALES := [1.0, 0.95, 0.90, 0.85, 0.80, 0.75, 0.70]


static func plan(patch: Dictionary, roads: Dictionary) -> Array:
	var layout: Array = []
	for arc: Dictionary in patch.get("corners",[]):
		if not Kit.eligible_walk(arc.start_row) or not Kit.eligible_walk(arc.end_row):
			continue
		var stations := sections(arc,roads,patch.get("faces",PackedVector3Array()))
		if not stations.is_empty():
			layout.append(stations)
	return layout


static func corner_mask(stations:Array[Dictionary])->Dictionary:
	return BankClip.mask(_band_polygon(stations,"low","outer",WIDTH_M).xz)


static func emit(walk: SurfaceTool, curb: SurfaceTool, patches: Array, origin: Vector2,
		banks: SurfaceTool = null, sampler: RefCounted = null, roads: Dictionary = {},
		plans: Dictionary = {}, masks: Array[Dictionary] = []) -> int:
	var count := 0
	for patch: Dictionary in patches:
		var layout: Array = plans[patch] if plans.has(patch) else plan(patch,roads)
		for stations: Array[Dictionary] in layout:
			var shift := Vector3(origin.x, 0.0, origin.y)
			var sliced: bool = stations[0].triangulated
			if sliced:
				_emit_band(walk, _band_polygon(stations,"inner","outer",WIDTH_M), shift)
				_emit_band(curb, _band_polygon(stations,"low","inner",BEVEL_M), shift)
			for i in range(1,stations.size()):
				var a: Dictionary = stations[i-1]
				var b: Dictionary = stations[i]
				if not sliced:
					_quad(walk,a.inner-shift,a.outer-shift,b.outer-shift,b.inner-shift,
						a.station,b.station,WIDTH_M,Vector3.UP)
					_quad(curb,a.low-shift,a.inner-shift,b.inner-shift,b.low-shift,
						a.station,b.station,BEVEL_M,Vector3.UP)
				if banks!=null and sampler!=null:
					BankClip.emit(banks,sampler,_apron(sampler,a),_apron(sampler,b),shift,masks)
			count += stations.size()-1
	return count


## The ribbon and the corner query the same absolute mouth, direction and
## carriageway halo. Neither tile residency nor the patch owner sets its width.
static func mouth_room(row: Array, lip: Vector3, outward: Vector2, roads: Dictionary) -> float:
	if roads.is_empty() or not Space._one_way(row):
		return INF
	var p := _xz(lip)
	var peers := Space.peers(row,Space.neighborhood(roads,p))
	return Space.budget(p,outward.normalized()*2.0*float(row[6]),peers)


static func sections(arc: Dictionary, roads: Dictionary = {},
		asphalt: PackedVector3Array = PackedVector3Array()) -> Array[Dictionary]:
	var path: PackedVector3Array = arc.edge
	if path.size() < 2:
		return []
	var start: Vector2 = arc.start_out
	var end: Vector2 = arc.end_out
	if start.cross(_xz(path[1]-path[0])) < MIN_AREA or end.cross(_xz(path[-1]-path[-2])) < MIN_AREA:
		return [] # Bad/inverted port; do not search by crossing onto asphalt.
	var room_a := mouth_room(arc.start_row,path[0],start,roads)
	var room_b := mouth_room(arc.end_row,path[-1],end,roads)
	var offsets := PackedVector2Array()
	var distance := PackedFloat32Array()
	var metres := 0.0
	for i: int in path.size():
		var outward: Vector2
		if i == 0:
			outward = start
		elif i == path.size()-1:
			outward = end
		else:
			var from := _xz(path[i]-path[i-1]).normalized()
			var to := _xz(path[i+1]-path[i]).normalized()
			var a_norm := Vector2(from.y,-from.x)
			var b_norm := Vector2(to.y,-to.x)
			var mid := (a_norm+b_norm).normalized()
			outward = mid*minf(1.20,1.0/maxf(0.2,mid.dot(a_norm)))
		if outward.length_squared() < 0.01:
			return []
		if i > 0:
			metres += _xz(path[i]-path[i-1]).length()
		offsets.append(outward)
		distance.append(metres)
	var stations := _shape(path,offsets,distance,room_a,room_b,1.0)
	var restricted := minf(room_a,room_b) < FULL_BUDGET_M
	if _legacy_quads(stations) and not restricted:
		return stations # Keep unchanged strips on already-good, unrestricted corners.
	if restricted and _ordered(stations) and _simple_outline(stations):
		return stations
	# On a tight inside radius, a quad can fold because the smooth rim no
	# longer has one directly matching outside vertex per road-edge sample.
	# Independently triangulate the two bounded bands, then recover by a
	# small interior contraction only if their full-width outlines still cross.
	for scale: float in RECOVERY_SCALES:
		stations = _shape(path,offsets,distance,room_a,room_b,scale)
		if not _simple_outline(stations):
			continue
		var sidewalk := _band_polygon(stations,"inner","outer",WIDTH_M)
		var curb := _band_polygon(stations,"low","inner",BEVEL_M)
		if _valid_recovery(sidewalk,curb,asphalt):
			stations[0].triangulated = true
			stations[0].recovered = true
			return stations
	return []

static func _shape(path: PackedVector3Array, offsets: PackedVector2Array, distance: PackedFloat32Array,
		room_a: float, room_b: float, scale: float) -> Array[Dictionary]:
	var stations: Array[Dictionary] = []
	for i: int in path.size():
		var p := path[i]
		var outward := offsets[i]
		var room: float = room_a if i == 0 else (room_b if i == path.size()-1 else INF)
		var multiplier := 1.0 if i == 0 or i == path.size()-1 else scale
		if i > 0 and i < path.size()-1:
			var full := maxf(FULL_BUDGET_M,WIDTH_M*outward.length()*multiplier)
			if room_a < FULL_BUDGET_M:
				room = lerpf(room_a,full,smoothstep(0.0,ROOM_FEATHER_M,distance[i]))
			if room_b < FULL_BUDGET_M:
				room = minf(room,lerpf(room_b,full,smoothstep(0.0,ROOM_FEATHER_M,distance[-1]-distance[i])))
		var at_lip := p+Vector3.UP*LIP_M
		var dir := Vector3(outward.x,0.0,outward.y)*multiplier
		var q: Array[Vector3] = [p,at_lip+dir*BEVEL_M,at_lip+dir*WIDTH_M+Vector3.UP*0.012]
		if is_finite(room):
			q = Space.fit(q,room)
		stations.append({"inner":q[1],"outer":q[2],"low":q[0],"station":distance[i],
			"out":outward,"room":room,"recovered":false,"triangulated":false})
	return stations


static func _ordered(stations: Array[Dictionary]) -> bool:
	for i: int in range(1,stations.size()):
		var a: Dictionary = stations[i-1]
		var b: Dictionary = stations[i]
		if not _band(a.low,a.inner,b.inner,b.low) or not _band(a.inner,a.outer,b.outer,b.inner):
			return false
	return true


## Same diagonals used by emit, permitting a zero-width curb/footway only
## when peer clearance ran out. An inverted triangle is not a taper.
static func _band(a: Vector3,b: Vector3,c: Vector3,d: Vector3) -> bool:
	var ab := _xz(b-a)
	var ac := _xz(c-a)
	var ad := _xz(d-a)
	return ab.cross(ac) >= -MIN_AREA and ac.cross(ad) >= -MIN_AREA


static func _legacy_quads(stations: Array[Dictionary]) -> bool:
	for i: int in range(1,stations.size()):
		var prior: Dictionary = stations[i-1]
		var curr: Dictionary = stations[i]
		var delta := _xz(curr.inner-prior.inner)
		if _xz(prior.outer-prior.inner).cross(delta) < 0.0005 or _xz(curr.outer-curr.inner).cross(delta) < 0.0005:
			return false
	return true


static func _simple_outline(stations: Array[Dictionary]) -> bool:
	return _simple(_band_polygon(stations,"low","outer",WIDTH_M).xz)


static func _band_polygon(stations:Array[Dictionary], low:String, high:String, width:float)->Dictionary:
	var points := PackedVector3Array()
	var uv := PackedVector2Array()
	for i: int in range(stations.size()*2):
		var outer := i>=stations.size()
		var j := i if not outer else stations.size()*2-1-i
		var s:Dictionary = stations[j]
		var point: Vector3 = s[high if outer else low]
		if points.is_empty() or point.distance_squared_to(points[-1])>0.00000001:
			points.append(point)
			uv.append(Vector2(width if outer else 0.0,s.station))
	if points.size()>1 and points[0].distance_squared_to(points[-1])<=0.00000001:
		points.resize(points.size()-1)
		uv.resize(uv.size()-1)
	var ring := PackedVector2Array()
	for p: Vector3 in points:
		ring.append(_xz(p))
	return {"world":points,"uv":uv,"xz":ring}


static func _simple(ring: PackedVector2Array) -> bool:
	if ring.size()<3:
		return false
	for a: int in ring.size():
		for b: int in range(a+2,ring.size()):
			if a == 0 and b == ring.size()-1:
				continue
			if Geometry2D.segment_intersects_segment(ring[a],ring[(a+1)%ring.size()],
					ring[b],ring[(b+1)%ring.size()]) != null:
				return false
	return true


static func _valid_recovery(sidewalk: Dictionary, curb: Dictionary, asphalt: PackedVector3Array) -> bool:
	var a: PackedVector2Array = sidewalk.xz
	var b: PackedVector2Array = curb.xz
	if not _simple(a) or not _simple(b):
		return false
	if Geometry2D.triangulate_polygon(a).is_empty() or Geometry2D.triangulate_polygon(b).is_empty():
		return false
	if _overlap(a,b)>0.001:
		return false
	if asphalt.size()>=9:
		var ring := PackedVector2Array()
		for i: int in range(1,asphalt.size(),3):
			ring.append(_xz(asphalt[i]))
		if _overlap(a,ring)>0.001 or _overlap(b,ring)>0.001:
			return false
	return true


static func _overlap(a: PackedVector2Array,b:PackedVector2Array) -> float:
	var area:=0.0
	for island: PackedVector2Array in Geometry2D.intersect_polygons(a,b):
		var twice := 0.0
		for i: int in range(1,island.size()-1):
			twice += (island[i]-island[0]).cross(island[i+1]-island[0])
		area+=absf(twice)*0.5
	return area


static func _emit_band(tool:SurfaceTool, data:Dictionary, shift:Vector3)->void:
	var order := Geometry2D.triangulate_polygon(data.xz)
	for i:int in range(0,order.size(),3):
		var triangle: Array[int] = [order[i],order[i+1],order[i+2]]
		var a: Vector3 = data.world[triangle[0]]
		var b: Vector3 = data.world[triangle[1]]
		var c: Vector3 = data.world[triangle[2]]
		var normal := (b-a).cross(c-a).normalized()
		if normal.y > 0.0:
			triangle.reverse()
		else:
			normal = -normal
		for j:int in triangle:
			tool.set_normal(normal)
			tool.set_uv(data.uv[j])
			tool.add_vertex(data.world[j]-shift)


static func _apron(sampler: RefCounted, section: Dictionary) -> PackedVector3Array:
	return Space.apron(sampler,section.outer,section.out,section.room-_xz(section.outer-section.low).length())


static func _quad(tool: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,d: Vector3,
		s0: float,s1: float,width: float,face: Vector3) -> void:
	var pts := [a,b,c,d]
	var uv := [Vector2(0,s0),Vector2(width,s0),Vector2(width,s1),Vector2(0,s1)]
	for order: Array in [[0,1,2],[0,2,3]]:
		var raw: Vector3 = (pts[order[1]]-pts[order[0]]).cross(pts[order[2]]-pts[order[0]])
		if absf(raw.dot(face)) < 0.0000001:
			continue
		var normal := raw.normalized()
		if normal.dot(face) > 0.0:
			order.reverse()
		else:
			normal = -normal
		for i: int in order:
			tool.set_normal(normal)
			tool.set_uv(uv[i])
			tool.add_vertex(pts[i])


static func _xz(v: Vector3) -> Vector2:
	return Vector2(v.x,v.z)
