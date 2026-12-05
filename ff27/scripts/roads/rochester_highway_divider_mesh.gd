## Low-poly metric cross sections, not licensed device CAD or a road-design spec.
extends RefCounted

const CONCRETE := Color(0.56,0.55,0.52)
const MEDIAN_SHADER = preload("res://ff27/scripts/roads/rochester_highway_median.gdshader")
const CLEAN_CONCRETE = preload("res://ff27/assets/rochester_surfaces/smooth_concrete_floor.webp")
const WORN_CONCRETE = preload("res://ff27/assets/rochester_surfaces/median_weathered_concrete.webp")
const STEEL := Color(0.62,0.64,0.64)
const GALVANIZED_TRACK := Color(0.52,0.56,0.58)
const END_REFLECTOR := Color(0.89,0.67,0.17)
const STEEL_POST_STEP := 3.81
# Model-scale reference: NYSDOT sheet 606-14 standard (not wide) single slope:
# 42 in exposed, 24 in base and an 8 in nominal top. The local model starts
# below the pavement; add the toe seating offset to the exposed height.
const DECK_SEAT := 0.16
const CONCRETE_ABOVE_DECK := 42.0 * 0.0254
const CONCRETE_TOP := DECK_SEAT + CONCRETE_ABOVE_DECK
const RIGID_HALF_M := 12.0 * 0.0254
const GENERIC_HALF_M := 9.0 * 0.0254
const GENERIC_NARROW_HALF_M := 0.15
# The generic RIS class does not establish device hardware. Use a narrow
# modeled single slope at the same full visible height where shoulders pinch.
const SOLID_GENERIC := [
	Vector2(-GENERIC_HALF_M,0.00),Vector2(-GENERIC_HALF_M,DECK_SEAT),
	Vector2(-0.1016,CONCRETE_TOP-0.0254),Vector2(-0.0762,CONCRETE_TOP),
	Vector2(0.0762,CONCRETE_TOP),Vector2(0.1016,CONCRETE_TOP-0.0254),
	Vector2(GENERIC_HALF_M,DECK_SEAT),Vector2(GENERIC_HALF_M,0.00),
]
const SOLID_RIGID := [
	Vector2(-RIGID_HALF_M,0.00),Vector2(-RIGID_HALF_M,DECK_SEAT),
	Vector2(-0.1016,CONCRETE_TOP-0.0254),Vector2(-0.0762,CONCRETE_TOP),
	Vector2(0.0762,CONCRETE_TOP),Vector2(0.1016,CONCRETE_TOP-0.0254),
	Vector2(RIGID_HALF_M,DECK_SEAT),Vector2(RIGID_HALF_M,0.00),
]
# Continuous pressed W profile on the lane side, with a closed rear face.
# Posts and terminal collars use this same mesh/collision instead of one body each.
const STEEL_BEAM := [
	Vector2(-0.08,0.56),Vector2(-0.12,0.61),Vector2(-0.12,0.65),
	Vector2(-0.06,0.71),Vector2(-0.12,0.77),Vector2(-0.12,0.83),
	Vector2(-0.08,0.88),Vector2(0.05,0.88),Vector2(0.05,0.56),
]


static func half_width(kind:int)->float:
	return 0.12 if kind==6 else GENERIC_HALF_M if kind==4 else RIGID_HALF_M


static func material()->ShaderMaterial:
	var result := ShaderMaterial.new()
	result.shader = MEDIAN_SHADER
	result.set_shader_parameter("clean_scan",CLEAN_CONCRETE)
	result.set_shader_parameter("worn_scan",WORN_CONCRETE)
	result.set_shader_parameter("wear_override",-1.0)
	return result


static func mount(root:Node3D,origin:Vector2,runs:Array,finish:Material)->Dictionary:
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shift:=Vector3(origin.x,0.0,origin.y)
	var stats:Dictionary={"runs":runs.size(),"metres":0.0,"terminals":0,"type_m":{},"posts":0}
	for item:Dictionary in runs:
		var frames:Array=item.frames
		var kind:=int(item.kind)
		var shape:Array=STEEL_BEAM if kind==6 else SOLID_RIGID if kind==7 else SOLID_GENERIC
		var color:=STEEL if kind==6 else CONCRETE
		var length:=0.0
		for i in range(1,frames.size()):
			var a:Dictionary=frames[i-1]
			var b:Dictionary=frames[i]
			_ribbon(st,a,b,shape,color,shift)
			length+=Vector3(a.p).distance_to(Vector3(b.p))
			if kind==6:
				stats.posts+=_posts(st,a,b,shift)
		# Ordinary tile/weld overlap has no square nose or hazard stripe.
		# Only known inventory transitions receive a visible terminus.
		for head in [true,false]:
			var end:Dictionary=frames[0] if head else frames[-1]
			var adjacent:Dictionary=frames[1] if head else frames[-2]
			var taper:Vector3=Vector3(end.p)-Vector3(adjacent.p)
			taper.y=0.0
			taper=taper.normalized()
			_cap(st,end,shape,taper,color,shift)
			if bool(item.start_terminal if head else item.end_terminal):
				_endhead(st,end,taper,kind,shift)
				stats.terminals+=1
		stats.metres+=length
		stats.type_m[kind]=float(stats.type_m.get(kind,0.0))+length
	st.index()
	var mesh:=st.commit()
	var visual:=MeshInstance3D.new()
	visual.name="RochesterHighwayDividers"
	visual.mesh=mesh
	visual.material_override=finish
	# One tile mesh, no extra spotlights/material pass. Contact silhouettes
	# do not require extra shadow draw calls at a streamed distance.
	visual.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visual.set_meta("estimated_alignment",true)
	visual.set_meta("inventory_stats",stats)
	root.add_child(visual)
	var body:=StaticBody3D.new()
	body.name="RochesterHighwayDividerCollision"
	body.add_to_group("rochester_highway_divider")
	var shape_node:=CollisionShape3D.new()
	var trimesh:=mesh.create_trimesh_shape()
	trimesh.backface_collision=true
	shape_node.shape=trimesh
	body.add_child(shape_node)
	root.add_child(body)
	return stats


## A rectangular or folded constant-profile steel member using the same mesh
## emission (winding, station UV, indexing) as the highway hardware. Symmetric
## contours may also be reused as simple collision instead of hull proxies.
static func append_steel_member(st:SurfaceTool,a:Dictionary,b:Dictionary,profile:Array,tint:Color,
		offset:Vector3)->void:
	_ribbon(st,a,b,profile,tint,offset)


## Feet are seated by the caller; do not emit a hidden downward spike.
static func append_steel_post(st:SurfaceTool,p:Vector3,normal:Vector3,direction:Vector3,
		dims:Vector3,tint:Color)->void:
	_box(st,p,normal,direction,dims,tint)


static func _ribbon(st:SurfaceTool,a:Dictionary,b:Dictionary,profile:Array,color:Color,offset:Vector3)->void:
	var contour:=0.0
	for j in profile.size():
		var q:Vector2=profile[j]
		var r:Vector2=profile[(j+1)%profile.size()]
		var qa:=_point_scale(a,q)
		var ra:=_point_scale(a,r)
		var qb:=_point_scale(b,q)
		var along:Vector3=Vector3(b.p)+Vector3(b.n)*qb.x-Vector3(a.p)-Vector3(a.n)*qa.x
		var across:Vector3=Vector3(a.n)*(ra.x-qa.x)+Vector3.UP*(ra.y-qa.y)
		var normal:=along.cross(across).normalized()
		var expected:Vector3=Vector3(a.n)*(q.y-r.y)+Vector3.UP*(r.x-q.x)
		if normal.dot(expected)<0.0:
			normal=-normal
		var tint:=color
		if color==STEEL and j in [2,4,7]:
			tint=GALVANIZED_TRACK
		var next:=contour+q.distance_to(r)
		var uv:=PackedVector2Array([Vector2(a.station,contour),Vector2(b.station,contour),
			Vector2(b.station,next),Vector2(a.station,next)])
		_quad(st,_at(a,q,offset),_at(b,q,offset),_at(b,r,offset),_at(a,r,offset),normal,tint,
			uv,Vector4(1.0,q.y,q.y,r.y) if color==CONCRETE else Vector4.ZERO,r.y)
		contour=next


static func _cap(st:SurfaceTool,f:Dictionary,profile:Array,n:Vector3,tint:Color,offset:Vector3)->void:
	# Triangulating the concave W face as a fan could spill into lanes.
	var points:=PackedVector2Array(profile)
	var tris:=Geometry2D.triangulate_polygon(points)
	for i in range(0,tris.size(),3):
		var a:=points[tris[i]]
		var b:=points[tris[i+1]]
		var c:=points[tris[i+2]]
		_triangle(st,_at(f,a,offset),_at(f,b,offset),_at(f,c,offset),n,tint,
			PackedVector2Array([a,b,c]),Vector4(1.0,a.y,b.y,c.y) if tint==CONCRETE else Vector4.ZERO)


static func _posts(st:SurfaceTool,a:Dictionary,b:Dictionary,offset:Vector3)->int:
	var sta0:=float(a.station)
	var sta1:=float(b.station)
	var low:=minf(sta0,sta1)
	var high:=maxf(sta0,sta1)
	if high-low<0.001:
		return 0
	var direction:=Vector3(b.p)-Vector3(a.p)
	direction.y=0.0
	direction=direction.normalized()
	var count:=0
	for i in range(ceili((low-0.00001)/STEEL_POST_STEP),ceili((high-0.00001)/STEEL_POST_STEP)):
		var t:=clampf((i*STEEL_POST_STEP-sta0)/(sta1-sta0),0.0,1.0)
		var n:=Vector3(a.n).lerp(b.n,t).normalized()
		var point:=Vector3(a.p).lerp(b.p,t)-offset
		_box(st,point+n*0.005,n,direction,Vector3(0.105,0.88,0.10),GALVANIZED_TRACK)
		count+=1
	return count


static func _endhead(st:SurfaceTool,f:Dictionary,tangent:Vector3,kind:int,offset:Vector3)->void:
	var p:=Vector3(f.p)-offset
	var n:Vector3=f.n
	if kind==6:
		# A modeled square rail nose at an inventory transition. It does
		# not imply NYSDOT recorded this hardware model or end offset.
		_box(st,p+Vector3.UP*0.56+tangent*0.018,n,tangent,Vector3(0.27,0.34,0.13),STEEL)
	var elevation:=0.69 if kind==6 else CONCRETE_TOP*0.57
	var w:=0.084 if kind==6 else 0.075
	var h:=0.066
	var base:=p+Vector3.UP*elevation+tangent*(0.084 if kind==6 else 0.002)
	_quad(st,base-n*w-Vector3.UP*h,base+n*w-Vector3.UP*h,
		base+n*w+Vector3.UP*h,base-n*w+Vector3.UP*h,tangent,END_REFLECTOR)


static func _box(st:SurfaceTool,p:Vector3,n:Vector3,d:Vector3,dims:Vector3,tint:Color)->void:
	var x:=n*dims.x*0.5
	var z:=d*dims.z*0.5
	var y:=Vector3.UP*dims.y
	var v:=[p-x-z,p+x-z,p+x+z,p-x+z,p-x-z+y,p+x-z+y,p+x+z+y,p-x+z+y]
	_quad(st,v[0],v[1],v[5],v[4],-d,tint)
	_quad(st,v[1],v[2],v[6],v[5],n,tint)
	_quad(st,v[2],v[3],v[7],v[6],d,tint)
	_quad(st,v[3],v[0],v[4],v[7],-n,tint)
	_quad(st,v[4],v[5],v[6],v[7],Vector3.UP,tint)


static func _point_scale(frame:Dictionary,p:Vector2)->Vector2:
	return Vector2(p.x*float(frame.get("profile_scale",1.0)),p.y)


static func _at(frame:Dictionary,p:Vector2,origin:Vector3)->Vector3:
	var q:=_point_scale(frame,p)
	return Vector3(frame.p)+Vector3(frame.n)*q.x+Vector3.UP*q.y-origin


static func _quad(st:SurfaceTool,a:Vector3,b:Vector3,c:Vector3,d:Vector3,n:Vector3,tint:Color,
		uv:PackedVector2Array=PackedVector2Array(),payload:Vector4=Vector4.ZERO,d_height:float=0.0)->void:
	if uv.is_empty():
		_triangle(st,a,b,c,n,tint)
		_triangle(st,a,c,d,n,tint)
	else:
		_triangle(st,a,b,c,n,tint,uv.slice(0,3),payload)
		_triangle(st,a,c,d,n,tint,PackedVector2Array([uv[0],uv[2],uv[3]]),
			Vector4(payload.x,payload.y,payload.w,d_height))


static func _triangle(st:SurfaceTool,a:Vector3,b:Vector3,c:Vector3,n:Vector3,tint:Color,
		uv:PackedVector2Array=PackedVector2Array(),payload:Vector4=Vector4.ZERO)->void:
	var swap := (b-a).cross(c-a).dot(n)>0.0 # Godot uses clockwise triangles
	var points:=[a,b,c]
	for i:int in [0,2,1] if swap else [0,1,2]:
		st.set_normal(n)
		st.set_color(tint)
		st.set_uv(uv[i] if not uv.is_empty() else Vector2.ZERO)
		st.set_uv2(Vector2(payload.x,payload[i+1]))
		st.add_vertex(points[i])
