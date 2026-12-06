## Exact, local-space road triangle clearance for ground footways.
## A bridge above a sidewalk is not a cutter. Resist extrapolating a strip's
## terrain grade or class into adjacent geometry; use its fitted surface.
extends RefCounted

const BankClip := preload("res://ff27/scripts/roads/rochester_footway_bank_clip.gd")
const SMALL_AREA := 0.00001
const CELL_M := 8.0
const VERTICAL_BAND_M := 0.42

var _roads: Array[Dictionary] = []
var _bins: Dictionary = {}


func _init(pavement: ArrayMesh) -> void:
	if pavement == null or pavement.get_surface_count() == 0:
		return
	var arrays := pavement.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var ids: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for k: int in range(0,ids.size(),3):
		var a := verts[ids[k]]
		var b := verts[ids[k+1]]
		var c := verts[ids[k+2]]
		var outline := PackedVector2Array([_xz(a),_xz(b),_xz(c)])
		if absf((outline[1]-outline[0]).cross(outline[2]-outline[0])) <= SMALL_AREA:
			continue
		_roads.append({"bounds":BankClip._bounds(outline),"outline":outline,
			"basis":Plane(a,b,c),"lo":minf(a.y,minf(b.y,c.y)),"hi":maxf(a.y,maxf(b.y,c.y))})
	_bins=BankClip._mask_bins(_roads,CELL_M)


## Copy unaffected faces bit-for-bit; retain the fitted walk plane, UV and
## material on the cut remainder. One output mesh also owns collision.
func clip_mesh(mesh: ArrayMesh) -> Dictionary:
	if mesh == null or mesh.get_surface_count() == 0 or _roads.is_empty():
		return {"mesh":mesh,"changed_faces":0,"removed_m2":0.0}
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array=arrays[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array=arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV]!=null else PackedVector2Array()
	var colors:PackedColorArray=arrays[Mesh.ARRAY_COLOR] if arrays[Mesh.ARRAY_COLOR]!=null else PackedColorArray()
	var ids: PackedInt32Array=arrays[Mesh.ARRAY_INDEX]
	var out:=SurfaceTool.new()
	out.begin(Mesh.PRIMITIVE_TRIANGLES)
	var changed:=0
	var removed:=0.0
	var entries:Array=[]
	for k:int in range(0,ids.size(),3):
		var ia:=ids[k]; var ib:=ids[k+1]; var ic:=ids[k+2]
		var a:=verts[ia]; var b:=verts[ib]; var c:=verts[ic]
		var old:=PackedVector3Array([a,b,c])
		var pieces:=_clear(old)
		if pieces.size()==1 and pieces[0]==old:
			entries.append([ia,ib,ic])
			continue
		changed+=1
		var prev_area:=_area(old)
		var remaining:=0.0
		for fragment:PackedVector3Array in pieces:
			remaining+=_area(fragment)
		removed+=maxf(0.0,prev_area-remaining)
		entries.append([ia,ib,ic,pieces])
	if changed==0:
		return {"mesh":mesh,"changed_faces":0,"removed_m2":0.0}
	for entry:Array in entries:
		if entry.size()==3:
			for id:int in entry:
				out.set_normal(norms[id])
				if not uvs.is_empty():
					out.set_uv(uvs[id])
				if not colors.is_empty():
					out.set_color(colors[id])
				out.add_vertex(verts[id])
			continue
		var ia:int=entry[0]; var ib:int=entry[1]; var ic:int=entry[2]
		var p:=_xz(verts[ia]); var pb:=_xz(verts[ib])-p; var pc:=_xz(verts[ic])-p
		var area:=pb.cross(pc)
		for fragment:PackedVector3Array in entry[3]:
			for j:int in range(1,fragment.size()-1):
				var b:=fragment[j]
				var c:=fragment[j+1]
				if absf(_xz(b-fragment[0]).cross(_xz(c-fragment[0])))<=SMALL_AREA:
					continue
				for v:Vector3 in [fragment[0],b,c]:
					var q:=_xz(v)-p
					var wb:=q.cross(pc)/area
					var wc:=pb.cross(q)/area
					out.set_normal((norms[ia]*(1.-wb-wc)+norms[ib]*wb+norms[ic]*wc).normalized())
					if not uvs.is_empty():
						out.set_uv(uvs[ia]*(1.-wb-wc)+uvs[ib]*wb+uvs[ic]*wc)
					if not colors.is_empty():
						out.set_color(colors[ia]*(1.-wb-wc)+colors[ib]*wb+colors[ic]*wc)
					out.add_vertex(v)
	out.index()
	return {"mesh":out.commit(),"changed_faces":changed,"removed_m2":removed}


func _clear(face:PackedVector3Array) -> Array[PackedVector3Array]:
	var outline:=PackedVector2Array([_xz(face[0]),_xz(face[1]),_xz(face[2])])
	if absf((outline[1]-outline[0]).cross(outline[2]-outline[0]))<=SMALL_AREA:
		return [face]
	var bounds:=BankClip._bounds(outline)
	var low:=minf(face[0].y,minf(face[1].y,face[2].y))
	var high:=maxf(face[0].y,maxf(face[1].y,face[2].y))
	var pieces:Array[PackedVector3Array]=[face]
	var walk_plane:=Plane(face[0],face[1],face[2])
	for id:int in BankClip._nearby_ids(bounds,_bins,CELL_M):
		var road:Dictionary=_roads[id]
		if not bounds.intersects(road.bounds) or high<float(road.lo)-VERTICAL_BAND_M or low>float(road.hi)+VERTICAL_BAND_M:
			continue
		if not _interiors_overlap(outline,road.outline):
			continue
		var road_plane:Plane=road.basis
		var cut:=_grade_band(road.outline,walk_plane,road_plane,VERTICAL_BAND_M)
		cut=_grade_band(cut,road_plane,walk_plane,VERTICAL_BAND_M)
		if cut.size()<3:
			continue
		var next:Array[PackedVector3Array]=[]
		for polygon:PackedVector3Array in pieces:
			# First check actual area. Just touching a road edge is correct;
			# cutting even those would split many otherwise unchanged faces.
			var projected:=PackedVector2Array()
			for p:Vector3 in polygon:
				projected.append(_xz(p))
			var intersects:=false
			for overlap:PackedVector2Array in Geometry2D.intersect_polygons(projected,cut):
				if absf(_area_xz(overlap))>SMALL_AREA:
					intersects=true
					break
			if intersects:
				next.append_array(BankClip._subtract(polygon,cut))
			else:
				next.append(polygon)
		pieces=next
		if pieces.is_empty():
			break
	return pieces


static func _grade_band(poly:PackedVector2Array, a:Plane, b:Plane, limit:float)->PackedVector2Array:
	var out:=PackedVector2Array()
	for i:int in poly.size():
		var first:=poly[i]
		var second:=poly[(i+1)%poly.size()]
		var first_d:=limit-_height(a,first)+_height(b,first)
		var second_d:=limit-_height(a,second)+_height(b,second)
		if first_d>=0.0:
			out.append(first)
		if first_d*second_d<0.0:
			out.append(first.lerp(second,first_d/(first_d-second_d)))
	return out


static func _height(p:Plane,at:Vector2)->float:
	return (p.d-p.x*at.x-p.z*at.y)/p.y


static func _area(p:PackedVector3Array)->float:
	var xz:=PackedVector2Array()
	for v:Vector3 in p:
		xz.append(_xz(v))
	return absf(_area_xz(xz))


static func _area_xz(p:PackedVector2Array)->float:
	var twice:=0.0
	for i:int in range(1,p.size()-1):
		twice+=(p[i]-p[0]).cross(p[i+1]-p[0])
	return twice*.5


static func _xz(p:Vector3)->Vector2:
	return Vector2(p.x,p.z)


## Resolve the same footprint along the centerline of each pedestrian path.
## Broken fragments must not make an NPC or generated frontage cross traffic.
## Input/output paths use world coordinates; the compiled guard stays local.
func clip_paths(paths:Array, shift:Vector3, minimum_length:float)->Array:
	var result:Array=[]
	# A centerline on the very edge of asphalt is not a safe pedestrian route.
	# Back off adjacent to a removed interval, not at ordinary tile seams.
	const FOOT_PAD_M := 0.30
	for path:PackedVector3Array in paths:
		var open:=PackedVector3Array()
		for k:int in range(1,path.size()):
			var a:=path[k-1]
			var b:=path[k]
			var length:=a.distance_to(b)
			if length<0.0001:
				continue
			var cuts:=_covered(a-shift,b-shift)
			var cursor:=0.0
			for cut:Vector2 in cuts:
				var start:=clampf(cut.x-FOOT_PAD_M/length,0.0,1.0)
				var end:=clampf(cut.y+FOOT_PAD_M/length,0.0,1.0)
				if start>cursor+0.0001:
					_append(open,a.lerp(b,cursor),a.lerp(b,start))
				_finish(result,open,minimum_length)
				open=PackedVector3Array()
				cursor=maxf(cursor,end)
			if cursor<0.9999:
				_append(open,a.lerp(b,cursor),b)
		_finish(result,open,minimum_length)
	return result


func _covered(a:Vector3,b:Vector3)->Array[Vector2]:
	var result:Array[Vector2]=[]
	var first:=_xz(a)
	var last:=_xz(b)
	var low:=minf(a.y,b.y)
	var high:=maxf(a.y,b.y)
	var bnds:=Rect2(first.min(last),first.max(last)-first.min(last)).grow(.00001)
	for id:int in BankClip._nearby_ids(bnds,_bins,CELL_M):
		var road:Dictionary=_roads[id]
		if not bnds.intersects(road.bounds) or high<float(road.lo)-VERTICAL_BAND_M or low>float(road.hi)+VERTICAL_BAND_M:
			continue
		var line:PackedVector2Array=road.outline
		var sense:=signf((line[1]-line[0]).cross(line[2]-line[0]))
		var band:=Vector2(0.0,1.0)
		for i:int in line.size():
			var edge:Vector2=(line[(i+1)%line.size()]-line[i])*sense
			band=_interval(band,edge.cross(first-line[i]),edge.cross(last-line[i]))
		var plane:Plane=road.basis
		var da:=a.y-_height(plane,first)
		var db:=b.y-_height(plane,last)
		band=_interval(band,VERTICAL_BAND_M-da,VERTICAL_BAND_M-db)
		band=_interval(band,VERTICAL_BAND_M+da,VERTICAL_BAND_M+db)
		if band.y-band.x>0.000001:
			result.append(band)
	result.sort_custom(func(u:Vector2,v:Vector2)->bool: return u.x<v.x)
	return result


static func _interval(span:Vector2, first:float,last:float)->Vector2:
	if first>=0.0 and last>=0.0:
		return span
	if first<0.0 and last<0.0:
		return Vector2(1.0,0.0)
	var cross:=first/(first-last)
	return Vector2(maxf(span.x,cross),span.y) if first<0.0 else Vector2(span.x,minf(span.y,cross))


static func _append(path:PackedVector3Array,a:Vector3,b:Vector3)->void:
	if path.is_empty():
		path.append(a)
	path.append(b)


static func _finish(out:Array,path:PackedVector3Array,length:float)->void:
	if path.size()>1 and path[0].distance_to(path[-1])>=length:
		out.append(path)


static func _interiors_overlap(a:PackedVector2Array,b:PackedVector2Array)->bool:
	return not _outside(a,b) and not _outside(b,a)


static func _outside(a:PackedVector2Array,b:PackedVector2Array)->bool:
	var sense:=signf((a[1]-a[0]).cross(a[2]-a[0]))
	for i:int in 3:
		var origin:=a[i]
		var edge:=a[(i+1)%3]-origin
		var eps:=edge.length()*.00003
		if edge.cross(b[0]-origin)*sense<=eps and edge.cross(b[1]-origin)*sense<=eps and edge.cross(b[2]-origin)*sense<=eps:
			return true
	return false
