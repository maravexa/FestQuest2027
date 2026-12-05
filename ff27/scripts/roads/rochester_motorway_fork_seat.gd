## Bounded ground seating under same-grade motorway forks, using exactly the
## same top triangles as rendering and road collision. Extending the auxiliary
## shoulder past its GIS centerline must not leave grass or terrain on it.
extends RefCounted

const Fork = preload("res://ff27/scripts/roads/rochester_motorway_fork.gd")
const Sections = preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const CELL_M := 10.0
const FEATHER_M := 8.0
const EDGE_BUFFER_M := 4.0
const CLEARANCE_M := .23
const MAX_LOCAL_CUT_M := 1.30

var _cells := {}


func build(roads: Dictionary, sample_sections: Callable) -> void:
	_cells.clear()
	for rows: Array in roads.values():
		for row: Array in rows:
			var rule: Dictionary=Fork.get_spec(row)
			if rule.is_empty() or row[4]!=0.0 or row[5]!=0.0:
				continue
			var path: Array=sample_sections.call(row,{},false)
			for i in range(1,path.size()):
				var a:=Sections.for_strip(path[i-1],path[i])
				var b:=Sections.for_strip(path[i],path[i-1])
				if not a.lane_meta.has("merge_site") and not b.lane_meta.has("merge_site"):
					continue
				_add_triangle(a.left,a.mid,b.left)
				_add_triangle(a.mid,b.mid,b.left)
				_add_triangle(a.mid,a.right,b.mid)
				_add_triangle(a.right,b.right,b.mid)


func cap(at:Vector2, ground:float)->float:
	var cell:=Vector2i((at/CELL_M).floor())
	if not _cells.has(cell):
		return ground
	var best_dist:=FEATHER_M*FEATHER_M
	var best_y:=INF
	for f: Array in _cells[cell]:
		if ground<=float(f[7])-CLEARANCE_M or not Rect2(f[8]).has_point(at):
			continue
		var a:Vector2=f[0]
		var v:Vector2=f[1]
		var w:Vector2=f[2]
		var d:=at-a
		var u:=d.cross(w)*float(f[6])
		var t:=v.cross(d)*float(f[6])
		var dist:=0.0
		if u<0.0 or t<0.0 or u+t>1.0:
			var one := Geometry2D.get_closest_point_to_segment(at,a,a+v)
			var two := Geometry2D.get_closest_point_to_segment(at,a+v,a+w)
			var three := Geometry2D.get_closest_point_to_segment(at,a+w,a)
			var near:=one
			dist=at.distance_squared_to(one)
			var d2:=at.distance_squared_to(two)
			if d2<dist:
				dist=d2
				near=two
			var d3:=at.distance_squared_to(three)
			if d3<dist:
				dist=d3
				near=three
			if dist>best_dist+.000001:
				continue
			d=near-a
			u=d.cross(w)*float(f[6])
			t=v.cross(d)*float(f[6])
		var y:=float(f[3])+u*float(f[4])+t*float(f[5])
		if absf(dist-best_dist)<.000001:
			best_y=minf(best_y,y)
		else:
			best_y=y
			best_dist=dist
	if not is_finite(best_y):
		return ground
	var blend:=1.0-smoothstep(EDGE_BUFFER_M,FEATHER_M,sqrt(best_dist))
	return minf(ground,lerpf(ground,maxf(ground-MAX_LOCAL_CUT_M,best_y-CLEARANCE_M),blend))


func _add_triangle(a:Vector3,b:Vector3,c:Vector3)->void:
	var aa:=Vector2(a.x,a.z)
	var bb:=Vector2(b.x,b.z)
	var cc:=Vector2(c.x,c.z)
	var u:=bb-aa
	var v:=cc-aa
	var determinant:=u.cross(v)
	if absf(determinant)<.00001:
		return
	var low:=aa.min(bb).min(cc)-Vector2.ONE*FEATHER_M
	var high:=aa.max(bb).max(cc)+Vector2.ONE*FEATHER_M
	var lo:=Vector2i((low/CELL_M).floor())
	var hi:=Vector2i((high/CELL_M).floor())
	var t: Array=[aa,u,v,a.y,b.y-a.y,c.y-a.y,1.0/determinant,minf(a.y,minf(b.y,c.y)),Rect2(low,high-low)]
	for z: int in range(lo.y,hi.y+1):
		for x: int in range(lo.x,hi.x+1):
			_cells.get_or_add(Vector2i(x,z),[]).append(t)
