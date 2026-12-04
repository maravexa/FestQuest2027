## Structural reading, not load-bearing engineering. All dimensions in game metres.
## Bathes no extra screen passes; the visual batch and just the solid supports own one tile.
extends RefCounted

const CONCRETE:=Color(0.50,0.49,0.45)
const ABUTMENT:=Color(0.49,0.46,0.42)
const FLANGE:=Color(0.27,0.29,0.27)
const WEB:=Color(0.38,0.39,0.35)
const BOX:=Color(0.57,0.55,0.48)
const SUBSTRUCTURE:=Color(0.52,0.51,0.47)


static func material()->StandardMaterial3D:
	var m:=StandardMaterial3D.new()
	m.vertex_color_use_as_albedo=true
	m.vertex_color_is_srgb=true
	m.roughness=.91
	return m


static func depth(family:int)->float:
	return .42 if family==0 else 1.03 if family==1 else 1.16


static func mount(root:Node3D,origin:Vector2,plan:Dictionary,m:Material)->Dictionary:
	var shift:=Vector3(origin.x,0.0,origin.y)
	var visual:=SurfaceTool.new()
	visual.begin(Mesh.PRIMITIVE_TRIANGLES)
	var physical:=SurfaceTool.new()
	physical.begin(Mesh.PRIMITIVE_TRIANGLES)
	var length:=0.0
	for run:Dictionary in plan.beams:
		_beam(visual,shift,run)
		length+=Vector3(run.a.mid).distance_to(run.b.mid)
	for support:Dictionary in plan.supports:
		_support(visual,physical,shift,support)
	visual.index()
	var mesh:=MeshInstance3D.new()
	mesh.name="RochesterProceduralBridgeFraming"
	mesh.mesh=visual.commit()
	mesh.material_override=m
	# Below-grade details have no new shadow pass or draw-per-pier.
	mesh.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mesh)
	if not plan.supports.is_empty():
		var body:=StaticBody3D.new()
		body.name="RochesterProceduralBridgeSupports"
		body.add_to_group("rochester_structure_support")
		var shape:=CollisionShape3D.new()
		physical.index()
		shape.shape=physical.commit().create_trimesh_shape()
		shape.shape.backface_collision=true
		body.add_child(shape)
		root.add_child(body)
	return {"metres":length,"bays":plan.beams.size(),"supports":plan.supports.size(),
		"bin_count":plan.inventory_ids.size(),"evidence":plan.evidence,"denied":plan.denied}


static func _beam(st:SurfaceTool,offset:Vector3,run:Dictionary)->void:
	var a:Dictionary=run.a
	var b:Dictionary=run.b
	var width:=minf(Vector3(a.left).distance_to(a.right),Vector3(b.left).distance_to(b.right))
	var d:=float(run.depth)
	var family:=int(run.family)
	# Soffit slab seals the road's exposed underside even on short sections.
	# No new collider: the roadway continues to own movement and wheels.
	var slab:=.15 if family>0 else d
	_strip(st,a,b,.014,.986,0.0,slab,CONCRETE,offset)
	if family==0 or d<=.31:
		return
	if family==1:
		var n:=clampi(floori(width/2.95),2,7)
		var c:=WEB if run.metal else BOX
		var edge:=FLANGE if run.metal else SUBSTRUCTURE
		for j in n:
			var u:=.10+.8*(float(j)+.5)/n
			var h:=minf(.027,.24/maxf(1.0,width))
			var w:=h*.46 if run.metal else h*.72
			_strip(st,a,b,u-h,u+h,slab,slab+.066,edge,offset)
			_strip(st,a,b,u-w,u+w,slab+.066,d-.07,c,offset)
			_strip(st,a,b,u-h,u+h,d-.07,d,edge,offset)
	else:
		# Deep-box concrete: broad flanges under each half and a tapered
		# web, matching the supported smooth enclosed-girder family.
		for u:float in [.275,.725]:
			_taper_strip(st,a,b,u-.19,u+.19,u-.12,u+.12,slab,d,BOX,offset)


static func _strip(st:SurfaceTool,a:Dictionary,b:Dictionary,lo:float,hi:float,top:float,bot:float,
		tint:Color,offset:Vector3)->void:
	_taper_strip(st,a,b,lo,hi,lo,hi,top,bot,tint,offset)


static func _taper_strip(st:SurfaceTool,a:Dictionary,b:Dictionary,lo:float,hi:float,lo_bottom:float,
		hi_bottom:float,top:float,bot:float,tint:Color,offset:Vector3)->void:
	var a0:=_v(a,lo,top,offset)
	var a1:=_v(a,hi,top,offset)
	var a2:=_v(a,hi_bottom,bot,offset)
	var a3:=_v(a,lo_bottom,bot,offset)
	var b0:=_v(b,lo,top,offset)
	var b1:=_v(b,hi,top,offset)
	var b2:=_v(b,hi_bottom,bot,offset)
	var b3:=_v(b,lo_bottom,bot,offset)
	var outward:Vector3=Vector3(a.right)-Vector3(a.left)
	outward.y=0;outward=outward.normalized()
	_quad(st,null,a0,b0,b3,a3,-outward,tint)
	_quad(st,null,a1,b1,b2,a2,outward,tint)
	_quad(st,null,a3,b3,b2,a2,Vector3.DOWN,tint.darkened(.07))
	# Low roof faces beneath the asphalt stabilize silhouettes at clipped
	# gaps. Adjacent tiles share the same asphalt edges and flange fractions.


static func _support(st:SurfaceTool,col:SurfaceTool,shift:Vector3,item:Dictionary)->void:
	var p:Vector2=item.p
	var long:Vector2=item.upstream
	var lateral:Vector2=item.side
	var top:=float(item.top)
	var cap_height:=.45 if item.abut else .62
	var cap_positions:Array=[]
	for foot:Array in item.feet:
		var q:Vector2=foot[0]
		var radius:=float(foot[2])
		cap_positions.append((q-p).dot(lateral))
		if item.abut:
			# Shallow seats and tapered wall wings. Split the cross section
			# so an identified lower access path is never sealed wholesale.
			_box(st,col,q,long,lateral,Vector2(radius*2.05,1.17),float(foot[1]),top-cap_height*.5,
				shift,ABUTMENT)
			_box(st,col,q,long,lateral,Vector2(radius*2.15,1.23),top-cap_height*.62,top+.03,shift,CONCRETE)
		else:
			_post(st,col,q,top-cap_height+.05,float(foot[1]),radius,shift)
			_box(st,col,q,long,lateral,Vector2(radius*1.75,.96),top-cap_height*.98,top-cap_height*.52,shift,ABUTMENT)
	if item.abut:
		return
	var lo:float=cap_positions.min()
	var hi:float=cap_positions.max()
	var span:=clampf((hi-lo)+1.34,1.35,float(item.width))
	# Upper crosshead may span safe footing positions; crossing clearance
	# has already been checked at the longitudinal section and cap depth.
	_box(st,col,p+lateral*((hi+lo)*.5),long,lateral,Vector2(span,float(item.seat_len)),
		top-cap_height*.54,top+.027,shift,SUBSTRUCTURE)
	_box(st,null,p+lateral*((hi+lo)*.5),long,lateral,Vector2(span-.08,float(item.seat_len)*.83),
		top-cap_height*.65,top-cap_height*.49,shift,CONCRETE)


static func _post(st:SurfaceTool,col:SurfaceTool,p:Vector2,top:float,bottom:float,r:float,shift:Vector3)->void:
	var hgt:=maxf(top-bottom,.10)
	var profile:Array[Vector2]=[Vector2(bottom,r*.93),Vector2(bottom+minf(.36,hgt*.22),r*.93),
		Vector2(bottom+minf(.56,hgt*.30),r*.77),Vector2(top-minf(.48,hgt*.22),r*.73),Vector2(top,r*.96)]
	for k in range(1,profile.size()):
		var h:=profile[k-1]
		var g:=profile[k]
		for i in 8:
			var a:=TAU*float(i)/8
			var b:=TAU*float(i+1)/8
			var va:=Vector2(cos(a),sin(a));var vb:=Vector2(cos(b),sin(b))
			var n:Vector2=(va+vb).normalized()
			_quad(st,col,_point(p+va*h.y,h.x)-shift,_point(p+vb*h.y,h.x)-shift,
				_point(p+vb*g.y,g.x)-shift,_point(p+va*g.y,g.x)-shift,Vector3(n.x,0.0,n.y),SUBSTRUCTURE)


static func _box(st:SurfaceTool,col:SurfaceTool,p:Vector2,long:Vector2,side:Vector2,size:Vector2,y0:float,y1:float,
		shift:Vector3,tint:Color)->void:
	var x:=side*size.x*.5
	var z:=long*size.y*.5
	var corners:=[p-x-z,p+x-z,p+x+z,p-x+z]
	for i in 4:
		var a:Vector2=corners[i]
		var b:Vector2=corners[(i+1)%4]
		var d:Vector2=((a+b)*.5-p).normalized()
		_quad(st,col,_point(a,y0)-shift,_point(b,y0)-shift,_point(b,y1)-shift,_point(a,y1)-shift,
			Vector3(d.x,0.0,d.y),tint)
	_quad(st,col,_point(corners[0],y1)-shift,_point(corners[1],y1)-shift,_point(corners[2],y1)-shift,
		_point(corners[3],y1)-shift,Vector3.UP,tint)
	_quad(st,col,_point(corners[3],y0)-shift,_point(corners[2],y0)-shift,_point(corners[1],y0)-shift,
		_point(corners[0],y0)-shift,Vector3.DOWN,tint.darkened(.12))


static func _v(frame:Dictionary,t:float,drop:float,shift:Vector3)->Vector3:
	var l:Vector3=frame.left
	var r:Vector3=frame.right
	var p:=l.lerp(r,t)
	p.y=minf(l.y,r.y)-.24-drop
	return p-shift


static func _point(p:Vector2,y:float)->Vector3:
	return Vector3(p.x,y,p.y)


static func _quad(st:SurfaceTool,col:SurfaceTool,a:Vector3,b:Vector3,c:Vector3,d:Vector3,n:Vector3,tint:Color)->void:
	_tri(st,col,a,b,c,n,tint)
	_tri(st,col,a,c,d,n,tint)


static func _tri(st:SurfaceTool,col:SurfaceTool,a:Vector3,b:Vector3,c:Vector3,n:Vector3,tint:Color)->void:
	var raw:Vector3=(b-a).cross(c-a)
	if raw.length_squared()<1e-12:
		return
	var face:=raw.normalized()
	if n.dot(face)<0:
		face=-face
	var flip:=raw.dot(face)>0
	for p:Vector3 in [a,c,b] if flip else [a,b,c]:
		st.set_normal(face)
		st.set_color(tint)
		st.add_vertex(p)
		if col!=null:
			col.add_vertex(p)
