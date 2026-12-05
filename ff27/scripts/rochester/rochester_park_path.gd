## Shape, terrain seat and streamed collision for a small, fitted park walkway.
## Positions use world metres. The same immutable section list feeds every tile.
extends RefCounted

const TILE := 256.0
const PITCH := 1.4
const CONCRETE = preload("res://ff27/assets/rochester_surfaces/smooth_concrete_floor.webp")
const WALK_FINISH = preload("res://ff27/scripts/roads/rochester_walk_surface.gdshader")
const GUARD := Color("#3e4a4d")

var sections: Array[Dictionary] = []
var batches: Dictionary = {}
var bounds := Rect2()
var _graphics: ShaderMaterial
var _rails: StandardMaterial3D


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
	if rx > width + 8.0:
		return ground
	# Blend a bounded shoulder and leave the gorge/water far outside the
	# surveyed travel envelope. Final terrain-water carving still has priority.
	var weight := (1.0-smoothstep(width+4.2,width+8.0,rx))
	var desired := float(closest.y)-0.26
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
	return fit.y if fit.distance <= fit.width-0.28 else INF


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
			res={"distance":sqrt(ds),"y":lerpf(a.y,b.y,t),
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
	for i: int in batches[tile]:
		var a: Dictionary=sections[i]
		var b: Dictionary=sections[i+1]
		var mid_a: Vector3=a.center-origin
		var mid_b: Vector3=b.center-origin
		var edge_a: Vector3=a.side*a.half
		var edge_b: Vector3=b.side*b.half
		_walk_quad(walk,mid_a-edge_a,mid_b-edge_b,mid_b+edge_b,mid_a+edge_a,a.s,b.s)
		for sign:float in [-1.0,1.0]:
			var high_a:=mid_a+edge_a*sign
			var high_b:=mid_b+edge_b*sign
			var low_a:=_wall_foot(high_a,origin,terrain_at)
			var low_b:=_wall_foot(high_b,origin,terrain_at)
			detail_helper._emit_quad(walls,high_a,low_a,low_b,high_b,a.side*sign,Color("#676563"))
		if float(a.s)<9.0:
			continue
		var ga:=mid_a+edge_a*0.92
		var gb:=mid_b+edge_b*0.92
		var top:=Vector3.UP*1.10
		detail_helper._box(rails,ga+top,gb+top,0.075,0.09,GUARD)
		detail_helper._box(rails,ga+top*0.54,gb+top*0.54,0.052,0.06,GUARD)
		if i%3==0 or n_rails==0:
			detail_helper._box(rails,ga-Vector3.UP*0.08,ga+top,0.075,0.075,GUARD)
		guard_collision.append_array(PackedVector3Array([ga,gb,gb+top,ga,gb+top,ga+top]))
		n_rails+=1
	if _graphics==null:
		_graphics=ShaderMaterial.new()
		_graphics.shader=WALK_FINISH
		_graphics.set_shader_parameter("scan",CONCRETE)
		_graphics.set_shader_parameter("poured_dark",Color("#4b5050"))
		_graphics.set_shader_parameter("poured_light",Color("#717573"))
		_rails=StandardMaterial3D.new()
		_rails.vertex_color_use_as_albedo=true
		_rails.metallic=0.44
		_rails.roughness=0.61
	var view:MeshInstance3D=detail_helper._surface(parent,walk,"RochesterTerraceWalk",_graphics)
	detail_helper._surface(parent,walls,"RochesterTerraceRetainingEdge",_rails)
	var body:=StaticBody3D.new()
	body.name="RochesterTerraceWalkCollider"
	body.add_to_group("rochester_ground_surface")
	body.add_to_group("rochester_park_path")
	var collider:=CollisionShape3D.new()
	collider.shape=view.mesh.create_trimesh_shape()
	body.add_child(collider)
	parent.add_child(body)
	if n_rails>0:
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


static func _walk_quad(tool: SurfaceTool,a: Vector3,b:Vector3,c:Vector3,d:Vector3,s0:float,s1:float)->void:
	var points:=[a,b,c,a,c,d]
	var uv:=[Vector2(0,s0),Vector2(0,s1),Vector2(1,s1),Vector2(0,s0),Vector2(1,s1),Vector2(1,s0)]
	for j in [0,2,1,3,5,4] if -(b-a).cross(c-a).y<0 else [0,1,2,3,4,5]:
		tool.set_normal(Vector3.UP)
		tool.set_uv(uv[j])
		tool.add_vertex(points[j])
