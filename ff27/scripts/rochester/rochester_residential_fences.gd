## Deterministic residential side/rear boundaries. One common mesh recipe
## per style, one collision batch per tile, no individual fence scripts.
extends RefCounted

const CLEAR := preload("res://ff27/scripts/roads/rochester_fixture_clearance.gd")
const PACK := "res://ff27/data/rochester/rochester-residential-boundaries.json.gz"
const TILE := 256.0
const BAY := 2.50
const MAX_BAYS := 450
const CLEARANCE := 0.21
const HEIGHT := [1.20,1.67,1.27]
const COLORS := [Color("#aeb6b3"),Color("#d4c0a2"),Color("#353a3c")]
const TIMBER := preload("res://ff27/assets/rochester_surfaces/rail_weathered_timber_color.webp")
const TIMBER_NORMAL := preload("res://ff27/assets/rochester_surfaces/rail_weathered_timber_normal.webp")
const GALVANIZED := preload("res://ff27/assets/rochester_surfaces/rail_galvanized_color.webp")
const GROUP := &"rochester_residential_fence"

var _tiles: Dictionary = {}
var _meshes: Array[ArrayMesh] = []
var _read := false


func records(tile:Vector2i)->Array:
	if not _read:
		_read=true
		var file:=FileAccess.open(PACK,FileAccess.READ)
		if file and file.get_length()>0 and file.get_length()<6_000_000:
			var raw:=file.get_buffer(file.get_length()).decompress_dynamic(24_000_000,FileAccess.COMPRESSION_GZIP)
			var d:Variant=JSON.parse_string(raw.get_string_from_utf8())
			if d is Dictionary:
				var origin:Variant=d.get("origin")
				if int(d.get("schema",0))==1 and int(d.get("epsg",0))==26918 \
						and origin is Array and origin.size()==2 and int(origin[0])==287550 and int(origin[1])==4781100 \
						and d.get("tiles") is Dictionary:
					_tiles=d.tiles
	return _tiles.get("%d,%d"%[tile.x,tile.y],[])


func mount_tile(root:Node3D,tile:Vector2i,ground:Callable,blocked:Callable,slice:Callable)->void:
	var rows:=records(tile)
	if rows.is_empty():
		return
	var batches:=[[],[],[]]
	var faces:=PackedVector3Array()
	var placed:Array[Dictionary]=[]
	var origin:=Vector3(tile.x*TILE,0,tile.y*TILE)
	for i in rows.size():
		if i%2==0 and slice.is_valid():
			await slice.call()
			if not is_instance_valid(root):
				return
		var row:Array=rows[i]
		if row.size()!=7:
			continue
		var a:=Vector2(row[0],row[1])
		var b:=Vector2(row[2],row[3])
		var kind:=int(row[4])
		var length:=a.distance_to(b)
		if kind<0 or kind>=HEIGHT.size() or length<0.40 or length>362.1 or not a.is_finite() or not b.is_finite():
			continue
		var midpoint:=(a+b)*0.5
		if Vector2i((midpoint/TILE).floor())!=tile:
			continue
		var n:=ceili(length/BAY)
		var dir:=a.direction_to(b)
		var side:=dir.orthogonal()*CLEARANCE
		for j in n:
			if j>0 and j%8==0 and slice.is_valid():
				await slice.call()
				if not is_instance_valid(root):
					return
			var p:=a.lerp(b,float(j)/n)
			var q:=a.lerp(b,float(j+1)/n)
			var rect:=PackedVector2Array([p+side-dir*0.08,p-side-dir*0.08,q-side+dir*0.08,q+side+dir*0.08])
			if bool(blocked.call(rect)):
				continue
			var ay:=float(ground.call(p))
			var by:=float(ground.call(q))
			if not is_finite(ay) or not is_finite(by) or absf(ay-by)>0.58:
				continue
			var pa:=Vector3(p.x,ay-0.08,p.y)-origin
			var pb:=Vector3(q.x,by-0.08,q.y)-origin
			var fits:=true
			for t:float in [0.0,0.25,0.50,0.75,1.0]:
				if CLEAR.hits([root],origin+pa.lerp(pb,t),CLEARANCE):
					fits=false
					break
			if not fits:
				continue
			var longitudinal:=pb-pa
			var normal:=Vector3(-dir.y,0,dir.x)
			batches[kind].append(Transform3D(Basis(longitudinal,Vector3.UP,normal),pa))
			var up:=Vector3.UP*float(HEIGHT[kind])
			faces.append_array(PackedVector3Array([pa,pb,pa+up,pa+up,pb,pb+up]))
			placed.append({"a":p,"b":q,"style":kind,"group":int(row[5]),"station":float(row[6])+length*j/n,"ay":ay,"by":by})
			if placed.size()>=MAX_BAYS:
				break
		if placed.size()>=MAX_BAYS:
			break
	if placed.is_empty():
		return
	_prepare_meshes()
	for kind in 3:
		var items:Array=batches[kind]
		if items.is_empty():
			continue
		var batch:=MultiMesh.new()
		batch.transform_format=MultiMesh.TRANSFORM_3D
		batch.mesh=_meshes[kind]
		batch.instance_count=items.size()
		for i in items.size():
			batch.set_instance_transform(i,items[i])
		var render:=MultiMeshInstance3D.new()
		render.name=["RochesterChainLink","RochesterTimberFence","RochesterWroughtIron"][kind]
		render.multimesh=batch
		render.visibility_range_end=180.0
		render.visibility_range_end_margin=14.0
		render.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(render)
	var body:=StaticBody3D.new()
	body.name="RochesterResidentialFenceCollider"
	body.add_to_group(GROUP)
	body.collision_layer=1
	body.collision_mask=0
	var shape:=ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shape.backface_collision=true
	var collision:=CollisionShape3D.new()
	collision.shape=shape
	body.add_child(collision)
	root.add_child(body)
	root.set_meta(GROUP,placed)


## Reusable one-unit bay in local X with its reported height in Y. The
## tile uses transform scaling in X, leaving the encoded heights alone.
func prototype(style:int)->ArrayMesh:
	if style<0 or style>=HEIGHT.size():
		return null
	_prepare_meshes()
	return _meshes[style]


func _prepare_meshes()->void:
	if not _meshes.is_empty():
		return
	for kind in 3:
		var m:=StandardMaterial3D.new()
		m.vertex_color_use_as_albedo=true
		m.roughness=0.91 if kind==1 else 0.68
		m.metallic=0.0 if kind==1 else 0.57
		m.cull_mode=BaseMaterial3D.CULL_DISABLED
		if kind==1:
			m.albedo_texture=TIMBER
			m.normal_enabled=true
			m.normal_texture=TIMBER_NORMAL
			m.normal_scale=0.54
		elif kind==0:
			m.albedo_texture=GALVANIZED
		var s:=SurfaceTool.new()
		s.begin(Mesh.PRIMITIVE_TRIANGLES)
		s.set_material(m)
		var h:float=HEIGHT[kind]
		var tint:Color=COLORS[kind]
		for post:float in [0.,1.]:
			_box(s,Vector3(post,(h+0.035)*0.5,0),Vector3(0.027 if kind!=1 else 0.045,h+0.035,0.061 if kind!=1 else 0.108),tint.darkened(0.19))
		if kind==0:
			# Opaque individual strands form real holes and cast no alpha
			# overdraw. Two back-to-back directions make a diamond weave.
			for step in range(-10,22):
				for slope:float in [-2.7,2.7]:
					var x:=float(step)*0.048
					var bottom_x:=x if slope>0.0 else x+h/2.7
					var top_x:=bottom_x+h/slope
					var lo:=maxf(0.016,minf(bottom_x,top_x))
					var hi:=minf(0.984,maxf(bottom_x,top_x))
					if hi-lo<0.012:
						continue
					var from:=Vector3(lo,0.06+(lo-bottom_x)*slope,0)
					var to:=Vector3(hi,0.06+(hi-bottom_x)*slope,0)
					_wire(s,from,to,0.0035,tint)
			for y:float in [0.076,h-0.018]:
				_box(s,Vector3(0.5,y,0),Vector3(1.0,0.038,0.035),tint.lightened(0.11))
		elif kind==1:
			for j in 18:
				var top:=h-float(posmod(j*11,7))*0.007
				_box(s,Vector3((j+0.5)/18.0,(top+0.045)*0.5,0),Vector3(0.052,top-0.045,0.044),
					tint.lerp(Color("#998060"),float(posmod(j*13,11))*0.036))
			for y:float in [0.31,h-0.24]:
				_box(s,Vector3(0.5,y,0.027),Vector3(1.0,0.088,0.057),tint.darkened(0.17))
		else:
			for j in 15:
				var x:float=(j+0.5)/15.0
				_box(s,Vector3(x,h*0.52,0),Vector3(0.008,h*0.83,0.024),tint)
				_box(s,Vector3(x,h*0.945,0),Vector3(0.017,0.051,0.034),tint.lightened(0.15))
			for y:float in [0.15,h-0.16]:
				_box(s,Vector3(0.5,y,0),Vector3(1.0,0.035,0.045),tint.darkened(0.20))
		s.generate_normals()
		s.generate_tangents()
		s.index()
		_meshes.append(s.commit())


static func _wire(s:SurfaceTool,a:Vector3,b:Vector3,width:float,tint:Color)->void:
	var direction:=(b-a).normalized()
	var d:=Vector3(-direction.y,direction.x,0)*width
	_quad(s,a-d,b-d,b+d,a+d,tint)


static func _box(s:SurfaceTool,p:Vector3,size:Vector3,tint:Color)->void:
	var h:=size*0.5
	var v:=[p+Vector3(-h.x,-h.y,-h.z),p+Vector3(h.x,-h.y,-h.z),p+Vector3(h.x,h.y,-h.z),p+Vector3(-h.x,h.y,-h.z),
		p+Vector3(-h.x,-h.y,h.z),p+Vector3(h.x,-h.y,h.z),p+Vector3(h.x,h.y,h.z),p+Vector3(-h.x,h.y,h.z)]
	for face:Array in [[0,1,2,3],[5,4,7,6],[4,0,3,7],[1,5,6,2],[3,2,6,7],[4,5,1,0]]:
		_quad(s,v[face[0]],v[face[1]],v[face[2]],v[face[3]],tint)


static func _quad(s:SurfaceTool,a:Vector3,b:Vector3,c:Vector3,d:Vector3,tint:Color)->void:
	var n:=Plane(a,b,c).normal.abs()
	for p:Vector3 in [a,b,c,a,c,d]:
		var uv:=Vector2(p.x*2.5,p.y) if n.z>=n.x else Vector2(p.z+p.x*0.48,p.y)
		if n.y>0.50:
			uv=Vector2(p.x*2.5,p.z+p.y*0.36)
		s.set_uv(uv)
		s.set_color(tint)
		s.add_vertex(p)
