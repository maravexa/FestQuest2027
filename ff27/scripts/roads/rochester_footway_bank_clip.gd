## Grade aprons may turn back through a short, concave sidewalk. Subtract
## only verified recovered-corner footprints, in XZ, leaving the original
## apron elevation plane on surviving triangles.
extends RefCounted

const Banks := preload("res://ff27/scripts/roads/rochester_shoulder_banks.gd")
const EPS := 0.00005

static func mask(ring: PackedVector2Array) -> Dictionary:
	var pieces: Array[PackedVector2Array] = []
	var indices := Geometry2D.triangulate_polygon(ring)
	for i: int in range(0,indices.size(),3):
		pieces.append(PackedVector2Array([ring[indices[i]],ring[indices[i+1]],ring[indices[i+2]]]))
	return {"bounds":_bounds(ring),"pieces":pieces}


static func emit(tool: SurfaceTool, sampler: RefCounted, a: PackedVector3Array,
		b: PackedVector3Array, shift: Vector3, keepouts: Array[Dictionary]) -> void:
	if keepouts.is_empty():
		sampler.emit(tool,a,b,shift)
		return
	var bounds := _bounds(PackedVector2Array([_xz(a[0]),_xz(b[0]),_xz(a[1]),_xz(b[1])]))
	var affecting: Array[PackedVector2Array] = []
	for keepout: Dictionary in keepouts:
		if bounds.intersects(keepout.bounds):
			for shape: PackedVector2Array in keepout.pieces:
				if bounds.intersects(_bounds(shape)):
					affecting.append(shape)
	if affecting.is_empty():
		sampler.emit(tool,a,b,shift)
		return
	var first := PackedVector3Array([a[0],b[0],a[1]])
	var second := PackedVector3Array([a[1],b[0],b[1]])
	for face: PackedVector3Array in [first,second]:
		var remaining: Array[PackedVector3Array] = [face]
		for cutter: PackedVector2Array in affecting:
			var cleared: Array[PackedVector3Array] = []
			for polygon: PackedVector3Array in remaining:
				cleared.append_array(_subtract(polygon,cutter))
			remaining=cleared
			if remaining.is_empty():
				break
		for polygon: PackedVector3Array in remaining:
			for i: int in range(1,polygon.size()-1):
				var tri: Array[Vector3] = [polygon[0],polygon[i],polygon[i+1]]
				var normal := (tri[1]-tri[0]).cross(tri[2]-tri[0])
				if absf(normal.y)<0.0000001:
					continue
				if normal.y>0.0:
					tri.reverse()
				for vertex: Vector3 in tri:
					var at := _xz(vertex)
					tool.set_normal(sampler._grade.shading_normal(at))
					tool.set_color(Banks.ground_tint(vertex.y,at))
					tool.add_vertex(vertex-shift)


## Difference of convex pieces. Each exterior piece is disjoint; holes
## need no special triangulation. Intersections interpolate the same Y.
static func _subtract(subject: PackedVector3Array, clip: PackedVector2Array) -> Array[PackedVector3Array]:
	var side := signf((clip[1]-clip[0]).cross(clip[2]-clip[0]))
	if side == 0.0:
		return [subject]
	var inside := subject
	var fragments: Array[PackedVector3Array] = []
	for i: int in clip.size():
		var origin := clip[i]
		var edge := (clip[(i+1)%clip.size()]-origin).normalized()*side
		var next := PackedVector3Array()
		var outside := PackedVector3Array()
		for j: int in inside.size():
			var a := inside[j]
			var b := inside[(j+1)%inside.size()]
			var d1 := edge.cross(_xz(a)-origin)
			var d2 := edge.cross(_xz(b)-origin)
			d1 = 0.0 if absf(d1)<EPS else d1
			d2 = 0.0 if absf(d2)<EPS else d2
			if d1 >= 0.0:
				next.append(a)
			if d1 <= 0.0:
				outside.append(a)
			if d1*d2 < 0.0:
				var at := a.lerp(b,d1/(d1-d2))
				next.append(at)
				outside.append(at)
		if outside.size()>=3:
			fragments.append(outside)
		inside=next
		if inside.size()<3:
			break
	return fragments


static func _bounds(points: PackedVector2Array) -> Rect2:
	var bounds := Rect2(points[0],Vector2.ZERO)
	for p: Vector2 in points:
		bounds=bounds.expand(p)
	return bounds


static func _xz(p: Vector3) -> Vector2:
	return Vector2(p.x,p.z)
