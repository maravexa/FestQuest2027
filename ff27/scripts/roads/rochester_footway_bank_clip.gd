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


## A rendered, collidable road strip is a keepout just like a recovered
## footway corner. Use its exact triangles, not a wider GIS line buffer.
static func pavement_strip(a:Dictionary,b:Dictionary)->Dictionary:
	var world:Array[Vector3]=[a.left,a.mid,a.right,b.left,b.mid,b.right]
	var xz:=PackedVector2Array()
	var bottom:=INF
	var top:=-INF
	for p:Vector3 in world:
		xz.append(_xz(p))
		bottom=minf(bottom,p.y)
		top=maxf(top,p.y)
	var parts:Array[PackedVector2Array]=[
		PackedVector2Array([xz[0],xz[1],xz[3]]),PackedVector2Array([xz[1],xz[4],xz[3]]),
		PackedVector2Array([xz[1],xz[2],xz[4]]),PackedVector2Array([xz[2],xz[5],xz[4]])]
	return {"bounds":_bounds(xz),"pieces":parts,"floor":bottom,"ceiling":top}


## Tile-neighbourhood input is prefiltered; use small local cells instead of
## scanning a dense interchange's entire strip list for each bank triangle.
const BIN_M := 24.0
static func _mask_bins(keepouts:Array[Dictionary], cell_m:float=BIN_M)->Dictionary:
	var bins:={}
	for id:int in keepouts.size():
		var rect:Rect2=keepouts[id].bounds
		var lo:=Vector2i((rect.position/cell_m).floor())
		var hi:=Vector2i((rect.end/cell_m).floor())
		for y in range(lo.y,hi.y+1):
			for x in range(lo.x,hi.x+1):
				bins.get_or_add(Vector2i(x,y),[]).append(id)
	return bins


static func _nearby_ids(bounds:Rect2,bins:Dictionary, cell_m:float=BIN_M)->Array:
	var lo:=Vector2i((bounds.position/cell_m).floor())
	var hi:=Vector2i((bounds.end/cell_m).floor())
	if lo==hi: return bins.get(lo,[])
	var result:={}
	for y in range(lo.y,hi.y+1):
		for x in range(lo.x,hi.x+1):
			for id:int in bins.get(Vector2i(x,y),[]):
				result[id]=true
	# Keep deterministic original clipping order independent of cell.
	var ids:=result.keys()
	ids.sort()
	return ids


## Clip the finished union of road shoulders and network-walk banks. They
## currently share a single mesh/body; perform this before either is mounted.
static func clear_compiled_pavement(mesh:ArrayMesh,shift:Vector3,keepouts:Array[Dictionary])->ArrayMesh:
	if keepouts.is_empty() or mesh==null or mesh.get_surface_count()==0:
		return mesh
	var raw:Array=mesh.surface_get_arrays(0)
	var verts:PackedVector3Array=raw[Mesh.ARRAY_VERTEX]
	var colors:PackedColorArray=raw[Mesh.ARRAY_COLOR]
	var normals:PackedVector3Array=raw[Mesh.ARRAY_NORMAL]
	var index:PackedInt32Array=raw[Mesh.ARRAY_INDEX]
	var out:=SurfaceTool.new()
	out.begin(Mesh.PRIMITIVE_TRIANGLES)
	var edited:=0
	var bins:=_mask_bins(keepouts)
	for i:int in range(0,index.size(),3):
		var ids:Array[int]=[index[i],index[i+1],index[i+2]]
		var face:=PackedVector3Array([verts[ids[0]]+shift,verts[ids[1]]+shift,verts[ids[2]]+shift])
		var bounds:=_bounds(PackedVector2Array([_xz(face[0]),_xz(face[1]),_xz(face[2])]))
		var low:=minf(face[0].y,minf(face[1].y,face[2].y))
		var high:=maxf(face[0].y,maxf(face[1].y,face[2].y))
		var active:Array[PackedVector2Array]=[]
		for id:int in _nearby_ids(bounds,bins):
			var keeper:Dictionary=keepouts[id]
			if not bounds.intersects(keeper.bounds) or high<float(keeper.floor)-.015 or low>float(keeper.ceiling)+2.5:
				continue
			for poly:PackedVector2Array in keeper.pieces:
				if bounds.intersects(_bounds(poly)):
					active.append(poly)
		if active.is_empty():
			for v:int in ids:
				out.set_normal(normals[v])
				out.set_color(colors[v])
				out.add_vertex(verts[v])
			continue
		edited+=1
		var fragments:Array[PackedVector3Array]=[face]
		for cut:PackedVector2Array in active:
			var remain:Array[PackedVector3Array]=[]
			for polygon:PackedVector3Array in fragments:
				remain.append_array(_subtract(polygon,cut))
			fragments=remain
			if fragments.is_empty():
				break
		for poly:PackedVector3Array in fragments:
			for j:int in range(1,poly.size()-1):
				var n:Vector3=(poly[j]-poly[0]).cross(poly[j+1]-poly[0])
				if absf(n.y)<.0000001:
					continue
				for v:Vector3 in [poly[0],poly[j],poly[j+1]]:
					out.set_normal(normals[ids[0]])
					out.set_color(Banks.ground_tint(v.y,_xz(v)))
					out.add_vertex(v-shift)
	if edited==0:
		return mesh
	out.index()
	return out.commit()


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
