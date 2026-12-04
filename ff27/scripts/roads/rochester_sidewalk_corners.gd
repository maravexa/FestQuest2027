## Walk-and-curb returns around validated asphalt junctions. Port boundaries are
## shared with their approach ribbons. No sidewalks are painted across live lanes.
extends RefCounted

const Kit = preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const WIDTH_M := 1.85
const LIP_M := 0.145
const BEVEL_M := 0.38
const MIN_AREA := 0.0005


static func emit(walk: SurfaceTool, curb: SurfaceTool, patches: Array, origin: Vector2, banks: SurfaceTool = null, sampler: RefCounted = null) -> int:
	var count := 0
	for patch: Dictionary in patches:
		for arc: Dictionary in patch.get("corners",[]):
			if not Kit.eligible_walk(arc.start_row) or not Kit.eligible_walk(arc.end_row):
				continue
			var stations := sections(arc)
			if stations.is_empty():
				continue
			var shift := Vector3(origin.x, 0.0, origin.y)
			for i in range(1,stations.size()):
				var a: Dictionary = stations[i-1]
				var b: Dictionary = stations[i]
				_quad(walk,a.inner-shift,a.outer-shift,b.outer-shift,b.inner-shift,
					a.station,b.station,WIDTH_M,Vector3.UP)
				_quad(curb,a.low-shift,a.inner-shift,b.inner-shift,b.low-shift,
					a.station,b.station,BEVEL_M,Vector3.UP)
				if banks!=null and sampler!=null:
					sampler.emit(banks,sampler.apron(a.outer,a.out),sampler.apron(b.outer,b.out),shift)
			count += stations.size()-1
	return count


static func sections(arc: Dictionary) -> Array[Dictionary]:
	var path: PackedVector3Array = arc.edge
	var stations: Array[Dictionary] = []
	if path.size() < 2:
		return stations
	var distance := 0.0
	for i in range(path.size()):
		var p := path[i]
		var outward: Vector2
		if i == 0:
			outward = arc.start_out
		elif i == path.size()-1:
			outward = arc.end_out
		else:
			var from := _xz(p-path[i-1]).normalized()
			var to := _xz(path[i+1]-p).normalized()
			var a_norm := Vector2(from.y,-from.x)
			var b_norm := Vector2(to.y,-to.x)
			var mid := (a_norm+b_norm).normalized()
			outward = mid*minf(1.20,1.0/maxf(0.2,mid.dot(a_norm)))
		if outward.length_squared() < 0.01:
			return []
		var edge := p+Vector3.UP*LIP_M
		var out3 := Vector3(outward.x,0.0,outward.y)
		if i > 0:
			distance += _xz(p-path[i-1]).length()
		stations.append({"inner":edge+out3*BEVEL_M,"outer":edge+out3*WIDTH_M+Vector3.UP*0.012,
			"low":p,"station":distance,"out":outward})
		if i > 0:
			var prior: Dictionary = stations[i-1]
			var curr: Dictionary = stations[i]
			# Reject folded strips instead of generating doubled walk collision.
			var u := _xz(prior.outer-prior.inner)
			var d := _xz(curr.inner-prior.inner)
			var v := _xz(curr.outer-curr.inner)
			if u.cross(d) < MIN_AREA or v.cross(d) < MIN_AREA:
				return []
	return stations


static func _quad(tool: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,d: Vector3,
		s0: float,s1: float,width: float,face: Vector3) -> void:
	var pts := [a,b,c,d]
	var uv := [Vector2(0,s0),Vector2(width,s0),Vector2(width,s1),Vector2(0,s1)]
	var normal := (b-a).cross(d-a).normalized()
	var order := [0,1,2,0,2,3]
	if normal.dot(face) > 0.0:
		order = [0,2,1,0,3,2]
	else:
		normal = -normal
	for i: int in order:
		tool.set_normal(normal)
		tool.set_uv(uv[i])
		tool.add_vertex(pts[i])


static func _xz(v: Vector3) -> Vector2:
	return Vector2(v.x,v.z)
