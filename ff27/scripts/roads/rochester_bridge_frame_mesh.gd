## Structural reading, not load-bearing engineering. All dimensions in game metres.
## No extra screen passes; the geometry and static collisions share one tile.
extends RefCounted

const Rails=preload("res://ff27/scripts/roads/rochester_bridge_edge_rails.gd")
const WEATHERED_CONCRETE := preload("res://ff27/assets/rochester_surfaces/median_weathered_concrete.webp")

const CONCRETE:=Color(0.50,0.49,0.45)
const ABUTMENT:=Color(0.49,0.46,0.42)
const FLANGE:=Color(0.27,0.29,0.27)
const WEB:=Color(0.38,0.39,0.35)
const BOX:=Color(0.57,0.55,0.48)
const SUBSTRUCTURE:=Color(0.52,0.51,0.47)

static var _steel_finish:StandardMaterial3D


static func material()->StandardMaterial3D:
	var m:=StandardMaterial3D.new()
	m.vertex_color_use_as_albedo=true
	m.vertex_color_is_srgb=true
	m.roughness=.91
	# Reuse the existing street concrete scan. World-space coordinates keep
	# the same texture phase across streamed sections and cap/shaft pieces.
	m.albedo_texture=WEATHERED_CONCRETE
	m.uv1_triplanar=true
	m.uv1_world_triplanar=true
	m.uv1_scale=Vector3.ONE*.42
	return m


static func depth(family:int)->float:
	return .42 if family==0 else 1.03 if family==1 else 1.16


static func mount(root:Node3D,origin:Vector2,plan:Dictionary,m:Material)->Dictionary:
	var shift:=Vector3(origin.x,0.0,origin.y)
	var visual:=SurfaceTool.new()
	visual.begin(Mesh.PRIMITIVE_TRIANGLES)
	var physical:=SurfaceTool.new()
	physical.begin(Mesh.PRIMITIVE_TRIANGLES)
	var ceiling:=SurfaceTool.new()
	ceiling.begin(Mesh.PRIMITIVE_TRIANGLES)
	var length:=0.0
	var barrier_length:=0.0
	var steel_length:=0.0
	var steel_posts:=0
	var steel:SurfaceTool=null
	var steel_collision:SurfaceTool=null
	var heavy_feet:=0
	var wings:Array=plan.get("retaining_wings",[])
	var rail_collision:=SurfaceTool.new()
	rail_collision.begin(Mesh.PRIMITIVE_TRIANGLES)
	for run:Dictionary in plan.get("edge_rails",[]):
		var run_length:=Vector3(run.a).distance_to(run.b)
		if run.get("steel",false):
			if steel_collision==null:
				steel=SurfaceTool.new()
				steel.begin(Mesh.PRIMITIVE_TRIANGLES)
				steel_collision=SurfaceTool.new()
				steel_collision.begin(Mesh.PRIMITIVE_TRIANGLES)
			steel_posts+=Rails.emit_steel(steel,steel_collision,shift,run)
			steel_length+=run_length
		else:
			Rails.emit(visual,rail_collision,shift,run)
		barrier_length+=run_length
	for run:Dictionary in plan.beams:
		_beam(visual,ceiling,shift,run)
		length+=Vector3(run.a.mid).distance_to(run.b.mid)
	for support:Dictionary in plan.supports:
		_support(visual,physical,shift,support)
		for foot:Array in support.feet:
			if foot.size()>3 and Vector2(foot[3])!=Vector2.ZERO:heavy_feet+=1
	if wings.size()>1:
		_retaining_wing(visual,physical,shift,wings)
	var special:Array=plan.get("special_members",[])
	for member:Array in special:
		if member.size()==3:
			_cell_shell(visual,physical if member[2] else null,member[0],shift,member[1])
		elif member.size()>=7 and member[6]:
			if steel==null:
				steel=SurfaceTool.new()
				steel.begin(Mesh.PRIMITIVE_TRIANGLES)
			_member(steel,physical if member[5] else null,member,shift)
		else:
			_member(visual,physical if member[5] else null,member,shift)
	var batch:=ArrayMesh.new()
	if barrier_length-steel_length>.0001 or not plan.beams.is_empty() or not plan.supports.is_empty() or wings.size()>1 or special.any(func(m:Array)->bool:return m.size()<7 or not m[6]):
		visual.set_material(m)
		visual.index()
		visual.commit(batch)
	if steel!=null:
		if _steel_finish==null:
			_steel_finish=Rails.steel_material()
		steel.set_material(_steel_finish)
		steel.index()
		steel.commit(batch)
	var mesh:=MeshInstance3D.new()
	mesh.name="RochesterProceduralBridgeFraming"
	mesh.mesh=batch
	# Below-grade details have no new shadow pass or draw-per-pier.
	mesh.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(mesh)
	if not plan.supports.is_empty() or barrier_length>0.0 or wings.size()>1 or not special.is_empty():
		var body:=StaticBody3D.new()
		body.name="RochesterProceduralBridgeSupports"
		body.add_to_group("rochester_structure_support")
		if not plan.supports.is_empty() or wings.size()>1 or not special.is_empty():
			_add_collision(body,physical,"GroundedSupports")
		if barrier_length>0.0:
			if barrier_length-steel_length>.0001:
				_add_collision(body,rail_collision,"DeckEdgeBarriers")
			if steel_collision!=null:
				_add_collision(body,steel_collision,"SteelDeckEdgeRails")
			body.add_to_group("rochester_bridge_edge_barrier")
		root.add_child(body)
	# Bridge shells are emitted by the validated framing planner, never for
	# generic pavement. Keep the downward/outward normals from the visible
	# members. No collider on top, no closed wall across their tile seams,
	# and no driveable group on this separately identified body.
	if not plan.beams.is_empty():
		var roof:=StaticBody3D.new()
		roof.name="RochesterBridgeCeiling"
		roof.collision_layer=1
		roof.add_to_group("rochester_bridge_ceiling")
		_add_collision(roof,ceiling,"VisibleBridgeSoffit",false)
		root.add_child(roof)
	return {"bay_bridge":plan.get("bay_bridge",{}),"special_members":special.size(),"special_ids":plan.get("special_ids",{}),"metres":length,"edge_barrier_m":barrier_length,"steel_barrier_m":steel_length,"steel_posts":steel_posts,"heavy_feet":heavy_feet,"bays":plan.beams.size(),"supports":plan.supports.size(),
		"bin_count":plan.inventory_ids.size(),"evidence":plan.evidence,"denied":plan.denied}


static func _cell_shell(st:SurfaceTool,col:SurfaceTool,p:PackedVector3Array,shift:Vector3,color:Color)->void:
	var middle:=Vector3.ZERO
	for q:Vector3 in p:middle+=q*.125
	var faces:=[[0,1,5,4],[1,2,6,5],[2,3,7,6],[3,0,4,7],[0,3,2,1],[4,5,6,7]]
	for ids:Array in faces:
		var a:=p[ids[0]];var b:=p[ids[1]];var c:=p[ids[2]];var d:=p[ids[3]]
		var n:Vector3=(d-a).cross(b-a).normalized()
		if n.dot((a+b+c+d)*.25-middle)<0.:
			n=-n
		_quad(st,col,a-shift,b-shift,c-shift,d-shift,n,color)


## Closed oriented rectangular members, merged with the tile batch: no
## individual nodes or physics bodies for each truss diagonal or arch rib.
static func _member(st:SurfaceTool,col:SurfaceTool,r:Array,shift:Vector3)->void:
	var a:Vector3=r[0]-shift;var b:Vector3=r[1]-shift;var d:=a.direction_to(b)
	var w:=d.cross(Vector3.UP)
	if w.length_squared()<.0001:w=Vector3.RIGHT
	w=w.normalized()
	var up:=w.cross(d).normalized()
	var right:Vector3=w*float(r[2])*.5;var high:Vector3=up*float(r[3])*.5;var color:Color=r[4]
	var v:=[right+high,-right+high,-right-high,right-high]
	for i in 4:
		var j:=(i+1)%4
		_quad(st,col,a+v[i],a+v[j],b+v[j],b+v[i],(Vector3(v[i])+Vector3(v[j])).normalized(),color)
	_quad(st,col,a+v[0],a+v[1],a+v[2],a+v[3],-d,color)
	_quad(st,col,b+v[0],b+v[1],b+v[2],b+v[3],d,color)

static func _add_collision(body:StaticBody3D,mesh:SurfaceTool,id:String,backfaces:bool=true)->void:
	var shape:=CollisionShape3D.new()
	shape.name=id
	mesh.index()
	shape.shape=mesh.commit().create_trimesh_shape()
	shape.shape.backface_collision=backfaces
	body.add_child(shape)


static func _beam(st:SurfaceTool,col:SurfaceTool,offset:Vector3,run:Dictionary)->void:
	var a:Dictionary=run.a
	var b:Dictionary=run.b
	var width:=minf(Vector3(a.left).distance_to(a.right),Vector3(b.left).distance_to(b.right))
	var d:=float(run.depth)
	var family:=int(run.family)
	# The approved span's slab and girders collide from the outside, while
	# roadway above keeps sole ownership of surface movement and wheels.
	var slab:=.15 if family>0 else d
	_strip(st,a,b,.014,.986,0.0,slab,CONCRETE,offset,col)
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
			_strip(st,a,b,u-h,u+h,slab,slab+.066,edge,offset,col)
			_strip(st,a,b,u-w,u+w,slab+.066,d-.07,c,offset,col)
			_strip(st,a,b,u-h,u+h,d-.07,d,edge,offset,col)
	else:
		# Deep-box concrete: broad flanges under each half and a tapered
		# web, matching the supported smooth enclosed-girder family.
		for u:float in [.275,.725]:
			_taper_strip(st,a,b,u-.19,u+.19,u-.12,u+.12,slab,d,BOX,offset,col)


static func _strip(st:SurfaceTool,a:Dictionary,b:Dictionary,lo:float,hi:float,top:float,bot:float,
		tint:Color,offset:Vector3,col:SurfaceTool)->void:
	_taper_strip(st,a,b,lo,hi,lo,hi,top,bot,tint,offset,col)


static func _taper_strip(st:SurfaceTool,a:Dictionary,b:Dictionary,lo:float,hi:float,lo_bottom:float,
		hi_bottom:float,top:float,bot:float,tint:Color,offset:Vector3,col:SurfaceTool)->void:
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
	_quad(st,col,a0,b0,b3,a3,-outward,tint)
	_quad(st,col,a1,b1,b2,a2,outward,tint)
	_quad(st,col,a3,b3,b2,a2,Vector3.DOWN,tint.darkened(.07))
	# Low roof faces beneath the asphalt stabilize silhouettes at clipped
	# gaps. Adjacent tiles share the same asphalt edges and flange fractions.


static func _retaining_wing(st:SurfaceTool,col:SurfaceTool,shift:Vector3,seats:Array)->void:
	for i in range(1,seats.size()):
		var a:Array=seats[i-1];var b:Array=seats[i]
		var f0:Vector3=a[0]-shift;var f1:Vector3=b[0]-shift
		var r0:Vector3=a[1]-shift;var r1:Vector3=b[1]-shift
		var fa:=Vector3(f0.x,a[2],f0.z);var fb:=Vector3(f1.x,b[2],f1.z)
		var ra:=Vector3(r0.x,a[2],r0.z);var rb:=Vector3(r1.x,b[2],r1.z)
		var out:Vector3=(f0-r0).normalized()
		_quad(st,col,f0,f1,fb,fa,out,ABUTMENT)
		_quad(st,col,r1,r0,ra,rb,-out,ABUTMENT)
		_quad(st,col,f0,r0,r1,f1,Vector3.UP,CONCRETE)
		if i==1:
			_quad(st,col,r0,f0,fa,ra,(f0-f1).normalized(),ABUTMENT)
		if i==seats.size()-1:
			_quad(st,col,f1,r1,rb,fb,(f1-f0).normalized(),ABUTMENT)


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
			var chamber:Vector2=foot[3] if foot.size()>3 else Vector2.ZERO
			if chamber==Vector2.ZERO:
				_post(st,col,q,top-cap_height+.05,float(foot[1]),radius,shift)
				_box(st,col,q,long,lateral,Vector2(radius*1.75,.96),top-cap_height*.98,top-cap_height*.52,shift,ABUTMENT)
			else:
				_massive_pier(st,col,q,long,lateral,chamber,top,float(foot[1]),shift)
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


## Board-formed face proportions and chamfered edges and a chunky top block. Limited
## silhouette detail with stepped plinth/cap, without per-pier material nodes.
static func _massive_pier(st:SurfaceTool,col:SurfaceTool,p:Vector2,along:Vector2,side:Vector2,
		half:Vector2,top:float,bottom:float,shift:Vector3)->void:
	var h:=maxf(.20,top-bottom)
	var rings:=[Vector2(bottom,1.0),Vector2(bottom+minf(.45,h*.17),1.0),
		Vector2(bottom+minf(.58,h*.24),.86),Vector2(top-minf(.72,h*.29),.77),
		Vector2(top-minf(.47,h*.21),.94),Vector2(top+.028,1.0)]
	var corners:=[Vector2(-.76,-1.0),Vector2(.76,-1.0),Vector2(1.0,-.72),Vector2(1.0,.72),
		Vector2(.76,1.0),Vector2(-.76,1.0),Vector2(-1.0,.72),Vector2(-1.0,-.72)]
	for k in range(1,rings.size()):
		var low:Vector2=rings[k-1]
		var high:Vector2=rings[k]
		for i in corners.size():
			var aa:Vector2=corners[i]*half
			var bb:Vector2=corners[(i+1)%corners.size()]*half
			var a:=side*aa.x+along*aa.y
			var b:=side*bb.x+along*bb.y
			var n:Vector2=(a+b).normalized()
			_quad(st,col,_point(p+a*low.y,low.x)-shift,_point(p+b*low.y,low.x)-shift,
				_point(p+b*high.y,high.x)-shift,_point(p+a*high.y,high.x)-shift,
				Vector3(n.x,0.0,n.y),SUBSTRUCTURE.lerp(Color(.65,.62,.57),.42 if k==4 else .16))
	for i in corners.size():
		var aa:Vector2=corners[i]*half
		var bb:Vector2=corners[(i+1)%corners.size()]*half
		_tri(st,col,_point(p,top+.028)-shift,_point(p+side*aa.x+along*aa.y,top+.028)-shift,
			_point(p+side*bb.x+along*bb.y,top+.028)-shift,Vector3.UP,CONCRETE)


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
