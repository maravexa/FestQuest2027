## Shape, terrain seat and streamed collision for a small, fitted park walkway.
## Positions use world metres. The same immutable section list feeds every tile.
extends RefCounted

const TILE := 256.0
const PITCH := 1.4
const CONCRETE = preload("res://ff27/assets/rochester_surfaces/smooth_concrete_floor.webp")
const WALK_FINISH = preload("res://ff27/scripts/roads/rochester_walk_surface.gdshader")
const Rail := preload("res://ff27/scripts/rochester/rochester_railing.gd")
const RoadSections := preload("res://ff27/scripts/roads/rochester_road_sections.gd")
const ROAD_EDGE_MARGIN := 0.012
const ROAD_LANDING_BLEND := 14.0
const EDGE_HEIGHT_BLEND := 2.50

var sections: Array[Dictionary] = []
var batches: Dictionary = {}
var bounds := Rect2()
var _graphics: ShaderMaterial
var _rails: StandardMaterial3D
var _retaining: StandardMaterial3D
var railing_finish := Rail.Finish.GALVANIZED_STEEL
var pavement_masks: Array[Dictionary] = []
var _entry_station := INF
var _entry_height := INF


func prepare(controls: Array[Vector3], widths: PackedFloat32Array) -> bool:
	if controls.size() < 2 or controls.size() != widths.size():
		return false
	for i in controls.size():
		if not controls[i].is_finite() or widths[i] < 1.0 or widths[i] > 6.0:
			return false
		if i > 0 and Vector2(controls[i].x,controls[i].z).distance_squared_to(
				Vector2(controls[i-1].x,controls[i-1].z)) < 0.09:
			return false
	batches.clear()
	sections.clear()
	var chain: Array[Vector4] = []
	for i in controls.size()-1:
		var a := controls[i]
		var b := controls[i+1]
		var n := maxi(1,ceili(a.distance_to(b)/PITCH))
		for j in n:
			var t := float(j)/n
			# Keep height on surveyed/fitted station lines; smooth horizontal curvature
			# across knobs without spline overshoot down a steep embankment.
			var pre := a*2.0-b if i==0 else controls[i-1]
			var post := b*2.0-a if i+2>=controls.size() else controls[i+2]
			var v := a.cubic_interpolate(b,pre,post,t)
			chain.append(Vector4(v.x,lerpf(a.y,b.y,t),v.z,lerpf(widths[i],widths[i+1],t)))
	var e := controls[-1]
	chain.append(Vector4(e.x,e.y,e.z,widths[-1]))
	var particular := 0.0
	bounds = Rect2(Vector2(chain[0].x,chain[0].z),Vector2.ZERO)
	for i in chain.size():
		var p := chain[i]
		var a := chain[maxi(0,i-1)]
		var b := chain[mini(chain.size()-1,i+1)]
		var tangent := Vector2(b.x-a.x,b.z-a.z).normalized()
		var middle := Vector3(p.x,p.y,p.z)
		if not sections.is_empty():
			particular+=middle.distance_to(sections[-1].center)
		var lateral := Vector3(-tangent.y,0,tangent.x)
		sections.append({"center":middle,"side":lateral,"half":p.w,"s":particular})
		bounds=bounds.expand(Vector2(p.x,p.z))
	for i in sections.size()-1:
		var a: Vector3=sections[i].center
		var b: Vector3=sections[i+1].center
		# Either cell can stream first. Shared endpoints cover the entire one
		# station-width overhang, and each strip has only one owner.
		var m := (a+b)*0.5
		var tile := Vector2i(floori(m.x/TILE),floori(m.z/TILE))
		batches.get_or_add(tile,[]).append(i)
	return true


## Compile the same fitted top edges the production road renderer receives.
## A grade-separated strip never comes through this ground-level tie.
func fit_pavement_edges(strips: Array[Array]) -> void:
	pavement_masks.clear()
	for strip in strips:
		for i in range(1,strip.size()):
			var a:=RoadSections.for_strip(strip[i-1],strip[i])
			var b:=RoadSections.for_strip(strip[i],strip[i-1])
			var points:=PackedVector2Array()
			var heights:=PackedFloat32Array()
			for v:Vector3 in [a.left,b.left,b.right,a.right]:
				points.append(Vector2(v.x,v.z))
				heights.append(v.y)
			var bnd:=Rect2(points[0],Vector2.ZERO)
			for pt:Vector2 in points:
				bnd=bnd.expand(pt)
			if not bnd.intersects(bounds.grow(6.0)):
				continue
			if Geometry2D.is_polygon_clockwise(points):
				points.reverse()
				heights.reverse()
			pavement_masks.append({"outline":points,"bounds":bnd.grow(0.05),"heights":heights})
	# Find the measured pavement exit of the trail center once. The ramp
	# blends by distance along the walkway, rather than rising abruptly as
	# the closest pavement edge changes near the end of a road.
	_entry_station=INF
	_entry_height=INF
	for i in range(1,sections.size()):
		var a:Dictionary=sections[i-1]
		var b:Dictionary=sections[i]
		if not paved_at(_xz(a.center)) or paved_at(_xz(b.center)):
			continue
		var lo:=0.0
		var hi:=1.0
		for _iteration in 14:
			var t:=(lo+hi)*0.5
			if paved_at(_xz(a.center.lerp(b.center,t))):
				lo=t
			else:
				hi=t
		_entry_station=lerpf(a.s,b.s,hi)
		_entry_height=_road_edge(_xz(a.center.lerp(b.center,hi)),b.center.y).y
		break


func paved_at(p:Vector2) -> bool:
	for mask:Dictionary in pavement_masks:
		if mask.bounds.has_point(p) and Geometry2D.is_point_in_polygon(p,mask.outline):
			return true
	return false


func _road_edge(p:Vector2, base:float)->Vector2:
	var best:=ROAD_LANDING_BLEND*ROAD_LANDING_BLEND
	var height:=base
	for mask:Dictionary in pavement_masks:
		if not mask.bounds.grow(ROAD_LANDING_BLEND).has_point(p):
			continue
		var outline:PackedVector2Array=mask.outline
		var elevations:PackedFloat32Array=mask.heights
		for i in outline.size():
			var j:=(i+1)%outline.size()
			var a:=outline[i]
			var b:=outline[j]
			var dist2:=a.distance_squared_to(b)
			if dist2<0.0001:
				continue
			var t:=clampf((p-a).dot(b-a)/dist2,0.0,1.0)
			var ds:=p.distance_squared_to(a.lerp(b,t))
			if ds<best:
				best=ds
				height=lerpf(elevations[i],elevations[j],t)+0.008
	return Vector2(sqrt(best),height)


## Match the exact crossfall in a short boundary collar. The rest is one
## centreline ramp, so paving fragments cannot inject a second hard step.
func approach_height(p:Vector2, base:float) -> float:
	if not is_finite(_entry_station):
		return base
	var edge:=_road_edge(p,base)
	if edge.x>=ROAD_LANDING_BLEND:
		return base
	var fit:=_nearest(p)
	var d:=maxf(0.0,float(fit.station)-_entry_station)
	var ramp:=lerpf(_entry_height,base,smoothstep(0.0,ROAD_LANDING_BLEND,d))
	return lerpf(edge.y,ramp,smoothstep(ROAD_EDGE_MARGIN,EDGE_HEIGHT_BLEND,edge.x))


func _at_approach(v:Vector3,origin:Vector3) -> Vector3:
	return Vector3(v.x,approach_height(_xz(v+origin),v.y),v.z)


func line() -> PackedVector2Array:
	var result := PackedVector2Array()
	for frame: Dictionary in sections:
		var p: Vector3 = frame.center
		result.append(Vector2(p.x,p.z))
	return result


func seat(point: Vector2, ground: float) -> float:
	if not bounds.grow(11.0).has_point(point) or sections.is_empty():
		return ground
	var closest := _nearest(point)
	var rx := float(closest.distance)
	var width := float(closest.width)
	if rx > width + 8.0 or paved_at(point):
		return ground
	# Blend a bounded shoulder and leave the gorge/water far outside the
	# surveyed travel envelope. Final terrain-water carving still has priority.
	var weight := (1.0-smoothstep(width+4.2,width+8.0,rx))
	var desired := approach_height(point,float(closest.y))-0.26
	return lerpf(ground,desired,weight)


func reserves(point: Vector2,extent: Vector2 = Vector2.ZERO) -> bool:
	if not bounds.grow(15.0 + extent.length()).has_point(point) or sections.is_empty():
		return false
	var fit := _nearest(point)
	return float(fit.distance) <= float(fit.width)+2.0+extent.length()


func height_hint(point: Vector2) -> float:
	if not bounds.grow(4.0).has_point(point) or sections.is_empty():
		return INF
	var fit := _nearest(point)
	return approach_height(point,fit.y) if fit.distance <= fit.width-0.28 and not paved_at(point) else INF


func _nearest(point: Vector2) -> Dictionary:
	var distance := INF
	var res := {}
	for i in sections.size()-1:
		var a: Vector3=sections[i].center
		var b: Vector3=sections[i+1].center
		var delta := Vector2(b.x-a.x,b.z-a.z)
		var at := Vector2(a.x,a.z)
		if delta.length_squared() < 0.0001:
			continue
		var t := clampf((point-at).dot(delta)/delta.length_squared(),0.0,1.0)
		var ds := point.distance_squared_to(at+delta*t)
		if ds < distance:
			distance=ds
			res={"distance":sqrt(ds),"y":lerpf(a.y,b.y,t),"station":lerpf(sections[i].s,sections[i+1].s,t),
				"width":lerpf(sections[i].half,sections[i+1].half,t)}
	return res


func mount_tile(parent: Node3D,tile: Vector2i, detail_helper: RefCounted, terrain_at: Callable) -> void:
	if not batches.has(tile):
		return
	var origin := Vector3(tile.x*TILE,0,tile.y*TILE)
	var walk := SurfaceTool.new()
	walk.begin(Mesh.PRIMITIVE_TRIANGLES)
	var walls := SurfaceTool.new()
	walls.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rails := SurfaceTool.new()
	rails.begin(Mesh.PRIMITIVE_TRIANGLES)
	var guard_collision := PackedVector3Array()
	var n_rails := 0
	var walk_triangles := 0
	var wall_segments := 0
	for i: int in batches[tile]:
		var a: Dictionary=sections[i]
		var b: Dictionary=sections[i+1]
		var mid_a: Vector3=a.center-origin
		var mid_b: Vector3=b.center-origin
		var edge_a: Vector3=a.side*a.half
		var edge_b: Vector3=b.side*b.half
		walk_triangles+=_walk_quad(walk,mid_a-edge_a,mid_b-edge_b,mid_b+edge_b,mid_a+edge_a,a.s,b.s,origin)
		for sign:float in [-1.0,1.0]:
			var high_a:=mid_a+edge_a*sign
			var high_b:=mid_b+edge_b*sign
			# Clip the supporting face too; a road may cut an edge mid-station.
			for segment:PackedVector3Array in _trim_edge(high_a,high_b,origin):
				wall_segments+=1
				var top_a:=_at_approach(segment[0],origin)
				var top_b:=_at_approach(segment[1],origin)
				var lo_a:=_wall_foot(top_a,origin,terrain_at)
				var lo_b:=_wall_foot(top_b,origin,terrain_at)
				detail_helper._emit_quad(walls,top_a,lo_a,lo_b,top_b,a.side*sign,Color("#676563"))
		if float(a.s)<9.0:
			continue
		var ga:=_at_approach(mid_a+edge_a*0.92,origin)
		var gb:=_at_approach(mid_b+edge_b*0.92,origin)
		var top:=Vector3.UP*1.10
		Rail.member(rails,ga+top,gb+top,0.075,0.09,a.s)
		Rail.member(rails,ga+top*0.54,gb+top*0.54,0.052,0.06,a.s)
		if i%3==0 or n_rails==0:
			Rail.member(rails,ga-Vector3.UP*0.08,ga+top,0.075,0.075,a.s)
		guard_collision.append_array(PackedVector3Array([ga,gb,gb+top,ga,gb+top,ga+top]))
		n_rails+=1
	if _graphics==null:
		_graphics=ShaderMaterial.new()
		_graphics.shader=WALK_FINISH
		_graphics.set_shader_parameter("scan",CONCRETE)
		_graphics.set_shader_parameter("poured_dark",Color("#4b5050"))
		_graphics.set_shader_parameter("poured_light",Color("#717573"))
		_retaining=StandardMaterial3D.new()
		_retaining.vertex_color_use_as_albedo=true
		_retaining.roughness=0.83
	if _rails==null or _rails.get_meta(&"finish",-1)!=railing_finish:
		_rails=Rail.make_material(railing_finish)
		_rails.set_meta(&"finish",railing_finish)
	if walk_triangles==0:
		return
	var view:MeshInstance3D=detail_helper._surface(parent,walk,"RochesterTerraceWalk",_graphics)
	if wall_segments>0:
		detail_helper._surface(parent,walls,"RochesterTerraceRetainingEdge",_retaining)
	var body:=StaticBody3D.new()
	body.name="RochesterTerraceWalkCollider"
	body.add_to_group("rochester_ground_surface")
	body.add_to_group("rochester_park_path")
	var collider:=CollisionShape3D.new()
	collider.shape=view.mesh.create_trimesh_shape()
	body.add_child(collider)
	parent.add_child(body)
	if n_rails>0:
		rails.generate_tangents()
		detail_helper._surface(parent,rails,"RochesterTerraceRailing",_rails)
		var wall:=ConcavePolygonShape3D.new()
		wall.set_faces(guard_collision)
		wall.backface_collision=true
		var fence:=CollisionShape3D.new()
		fence.shape=wall
		var guard:=StaticBody3D.new()
		guard.name="RochesterTerraceGuardCollider"
		guard.add_to_group("rochester_park_railing")
		guard.add_child(fence)
		parent.add_child(guard)


static func _wall_foot(edge:Vector3,origin:Vector3,terrain_at:Callable)->Vector3:
	var h:=float(terrain_at.call(Vector2(edge.x+origin.x,edge.z+origin.z)))
	return Vector3(edge.x,minf(edge.y-0.04,h-0.10),edge.z)


func _walk_quad(tool: SurfaceTool,a: Vector3,b:Vector3,c:Vector3,d:Vector3,s0:float,s1:float,origin:Vector3)->int:
	var count:=0
	for tri:PackedVector3Array in [PackedVector3Array([a,b,c]),PackedVector3Array([a,c,d])]:
		var fragments: Array[PackedVector3Array] = [tri]
		for mask: Dictionary in pavement_masks:
			if not _local_bounds(tri,origin).intersects(mask.bounds):
				continue
			var next: Array[PackedVector3Array]=[]
			for part:PackedVector3Array in fragments:
				next.append_array(_subtract(part,mask.outline,origin))
			fragments=next
		var axis:=Vector2(b.x-a.x,b.z-a.z).normalized()
		var span:=maxf(0.01,Vector2(b.x-a.x,b.z-a.z).length())
		var cross:=Vector2(d.x-a.x,d.z-a.z)
		for poly:PackedVector3Array in fragments:
			for j in range(1,poly.size()-1):
				var v0:=_at_approach(poly[0],origin)
				var v1:=_at_approach(poly[j],origin)
				var v2:=_at_approach(poly[j+1],origin)
				var area:=-(v1-v0).cross(v2-v0)
				if area.length_squared()<0.00000002:
					continue
				var n:=area.normalized()
				count+=1
				for v:Vector3 in [v0,v2,v1] if n.y<0 else [v0,v1,v2]:
					var delta:=Vector2(v.x-a.x,v.z-a.z)
					var t:=clampf(delta.dot(axis)/span,0.0,1.0)
					tool.set_normal(n if n.y>=0 else -n)
					tool.set_uv(Vector2(delta.dot(cross)/maxf(0.01,cross.length_squared()),lerpf(s0,s1,t)))
					tool.add_vertex(v)
	return count


static func _local_bounds(p:PackedVector3Array,o:Vector3)->Rect2:
	var a:=_xz(p[0]+o)
	var b:=Rect2(a,Vector2.ZERO)
	for point in p:
		b=b.expand(_xz(point+o))
	return b.grow(0.013)


static func _xz(p:Vector3)->Vector2:
	return Vector2(p.x,p.z)


## Subtract a convex production strip by partitioning along its edges. This
## yields convex fragments even when a clip creates a hole in the source face.
static func _subtract(poly:PackedVector3Array,clip:PackedVector2Array,o:Vector3)->Array[PackedVector3Array]:
	var result:Array[PackedVector3Array]=[]
	var inside:=poly
	for i in clip.size():
		if inside.size()<3:
			break
		var a:=clip[i]-_xz(o)
		var b:=clip[(i+1)%clip.size()]-_xz(o)
		var edge:=b-a
		var outward:=Vector2(edge.y,-edge.x).normalized()*ROAD_EDGE_MARGIN
		a+=outward
		b+=outward
		var keep:=PackedVector3Array()
		var out:=PackedVector3Array()
		for j in inside.size():
			var p:=inside[j]
			var q:=inside[(j+1)%inside.size()]
			var dp:=(b-a).cross(_xz(p)-a)
			var dq:=(b-a).cross(_xz(q)-a)
			if dp>=0:
				keep.append(p)
			else:
				out.append(p)
			if (dp>0 and dq<0) or (dp<0 and dq>0):
				var hit:=p.lerp(q,dp/(dp-dq))
				keep.append(hit)
				out.append(hit)
		if out.size()>=3:
			result.append(out)
		inside=keep
	return result


func _trim_edge(a:Vector3,b:Vector3,o:Vector3)->Array[PackedVector3Array]:
	var cuts: Array[float]=[0.0,1.0]
	var p:=_xz(a+o)
	var q:=_xz(b+o)
	for mask:Dictionary in pavement_masks:
		if not _local_bounds(PackedVector3Array([a,b]),o).intersects(mask.bounds):
			continue
		var poly:PackedVector2Array=mask.outline
		for i in poly.size():
			var hit:Variant=Geometry2D.segment_intersects_segment(p,q,poly[i],poly[(i+1)%poly.size()])
			if hit is Vector2:
				cuts.append(clampf(p.distance_to(hit)/maxf(0.01,p.distance_to(q)),0.0,1.0))
	cuts.sort()
	var result:Array[PackedVector3Array]=[]
	for i in range(1,cuts.size()):
		if cuts[i]-cuts[i-1]>0.00001 and not paved_at(p.lerp(q,(cuts[i]+cuts[i-1])*0.5)):
			result.append(PackedVector3Array([a.lerp(b,cuts[i-1]),a.lerp(b,cuts[i])]))
	return result
