## The complete Genesee: projected USGS outlines, shared atlas and scoped ocean shading.
## Coordinates and depth are visual/playtest estimates, not hydrology or boating.
extends RefCounted
const SOURCE := "res://ff27/data/rochester/rochester-genesee.gis.gz"
const Ocean := preload("res://ff27/shaders/ocean.gdshader")
const GROUP := 64
const MAX_BYTES := 12*1024*1024
const HIGH_UPPER := 148.05
const HIGH_LOWER := 119.35
const HIGH_MIN_Z := -975.0
const HIGH_MAX_Z := -850.0
const MIDDLE := -2670.0
const LOWER := -2968.0
const MOUTH_Y := 75.18
const NONE := -1.0e9

var ready := false
var _groups := {}
var _bounds := {}
var _lip_provider: Callable
var _material: ShaderMaterial
var _wave_clock := 0.0
var _clock_step := 0.0

func load_pack(lip_provider: Callable = Callable()) -> bool:
	_lip_provider=lip_provider
	if not FileAccess.file_exists(SOURCE):
		return false
	var raw:=FileAccess.get_file_as_bytes(SOURCE).decompress_dynamic(MAX_BYTES,FileAccess.COMPRESSION_GZIP)
	var data: Variant=JSON.parse_string(raw.get_string_from_utf8())
	if not data is Dictionary or int(data.get("format",0))!=1 or int(data.get("epsg",0))!=26918 \
			or data.get("origin",[])!=[287550.0,4781100.0] or int(data.get("group_m",0))!=GROUP:
		return false
	for text_key: String in data.get("cells",{}):
		var key:=int(text_key)
		var rows:Array=data.cells[text_key]
		var bb:=Rect2()
		var values:=PackedFloat32Array()
		for row:Array in rows:
			if row.size()!=6 or float(row[1])-float(row[0]) <= 0:
				return false
			if values.is_empty():
				bb=Rect2(float(row[2]),float(row[0]),1.0,1.0)
			for item: Variant in row:
				values.append(float(item))
			bb=bb.expand(Vector2(row[2],row[0])).expand(Vector2(row[3],row[0]))
			bb=bb.expand(Vector2(row[4],row[1])).expand(Vector2(row[5],row[1]))
		_groups[key]=values
		_bounds[key]=bb
	ready=_groups.size()>200
	return ready

func _lip(x: float) -> float:
	if _lip_provider.is_valid():
		return float(_lip_provider.call(x))
	if x < -125.0:
		return lerpf(-913.0,-899.0,clampf((x+194.0)/69.0,0.0,1.0))
	if x < -43.0:
		return lerpf(-899.0,-906.0,(x+125.0)/82.0)
	return lerpf(-906.0,-940.0,clampf((x+43.0)/83.0,0.0,1.0))

## The exposed river profile follows DEM pools, with explicit elevation breaks.
## The small Upper river weir and two downstream falls are simplified.
func pool_elevation(p: Vector2, high_side: int = -1) -> float:
	var z:=p.y
	if z > 480.0:
		return lerpf(155.15,156.30,smoothstep(480.0,6144.0,z))
	if z > 330.0:
		return lerpf(147.63,155.15,smoothstep(330.0,480.0,z))
	if z >= HIGH_MAX_Z:
		return 147.63+0.42*(1.0-smoothstep(HIGH_MAX_Z,500.0,z))
	if z > HIGH_MIN_Z:
		return HIGH_UPPER if (high_side==1 or (high_side==-1 and z>=_lip(p.x))) else HIGH_LOWER
	if z >= MIDDLE:
		return lerpf(116.5,HIGH_LOWER,smoothstep(MIDDLE,HIGH_MIN_Z,z))
	if z >= LOWER:
		return lerpf(106.6,108.0,smoothstep(LOWER,MIDDLE,z))
	return lerpf(MOUTH_Y,76.4,smoothstep(-4100.0,LOWER,z))

# Rows are ordered by scan-band end. Streaming can test thousands of
# terrain or footprint points without scanning unrelated water farther north.
static func _first_span(rows:PackedFloat32Array,z:float)->int:
	var low:=0
	var high:=rows.size()/6
	while low<high:
		var mid: int=(low+high)/2
		if rows[mid*6+1]<z:
			low=mid+1
		else:
			high=mid
	return low*6


## Bank coordinates at this cross-section of the occupied channel, not a
## single bounding box through islands or adjacent channels.
func channel_banks(p: Vector2) -> Vector2:
	var key:=floori(p.y/GROUP)
	var bound:Rect2=_bounds.get(key,Rect2())
	if not bound.grow(0.002).has_point(p):
		return Vector2.INF
	var rows:PackedFloat32Array=_groups.get(key,PackedFloat32Array())
	for i in range(_first_span(rows,p.y),rows.size(),6):
		if p.y < rows[i]:
			break
		var f:float=(p.y-rows[i])/(rows[i+1]-rows[i])
		var l:=lerpf(rows[i+2],rows[i+4],f)
		var r:=lerpf(rows[i+3],rows[i+5],f)
		if p.x>=l and p.x<=r:
			return Vector2(l,r)
	return Vector2.INF


func wet(p: Vector2) -> bool:
	return channel_banks(p).is_finite()


func bed_depth(p: Vector2) -> float:
	var banks:=channel_banks(p)
	if not banks.is_finite():
		return 0.0
	var width:=banks.y-banks.x
	var from_bank:=minf(p.x-banks.x,banks.y-p.x)
	# 3DEP maps the surface of water, not the bottom. These are game depth
	# profiles. 6.4 m is the authorized lower harbor channel anchor; natural
	# tributaries/side channels scale down instead of becoming slots.
	var max_depth:=lerpf(3.9,4.8,1.0-smoothstep(-5200.0,-950.0,p.y))
	max_depth=lerpf(max_depth,6.40,1.0-smoothstep(-11410.0,-9900.0,p.y))
	var capacity:=minf(max_depth,maxf(0.16,width*0.145))
	var shore:=clampf(width*0.21,2.25,14.0)
	return lerpf(minf(0.18,capacity),capacity,smoothstep(0.0,shore,from_bank))


func overlaps(footprint: PackedVector2Array)->bool:
	if not ready or footprint.size()<3:
		return false
	var rect:=Rect2(footprint[0],Vector2.ZERO)
	for p:Vector2 in footprint:
		rect=rect.expand(p)
	for key in range(floori(rect.position.y/GROUP),floori(rect.end.y/GROUP)+1):
		var bound:Rect2=_bounds.get(key,Rect2())
		if not bound.intersects(rect,true):
			continue
		var rows:PackedFloat32Array=_groups.get(key,PackedFloat32Array())
		for i in range(_first_span(rows,rect.position.y),rows.size(),6):
			if rows[i]>rect.end.y:
				break
			var low:=minf(rows[i+2],rows[i+4])
			var high:=maxf(rows[i+3],rows[i+5])
			if low>rect.end.x or high<rect.position.x:
				continue
			if not Geometry2D.intersect_polygons(_quad(rows,i),footprint).is_empty():
				return true
	return false

func submerged_terrain(point:Vector2,terrain_y:float)->float:
	# Once wet, submerge the raster even where an original bridge or water
	# pixel was at/above the waterline. Separate road deck sampling stays raw.
	var depth:=bed_depth(point) if ready else 0.0
	return minf(terrain_y,pool_elevation(point)-depth) if depth>0.0 else terrain_y

func _quad(rows: PackedFloat32Array, i:int)->PackedVector2Array:
	return PackedVector2Array([Vector2(rows[i+2],rows[i]),Vector2(rows[i+3],rows[i]),
		Vector2(rows[i+5],rows[i+1]),Vector2(rows[i+4],rows[i+1])])

func map_meshes()->Array:
	var groups:Dictionary={}
	for key:int in _groups:
		var id:=floori(float(key)/16.0)
		var triangles:PackedVector2Array=groups.get(id,PackedVector2Array())
		var rows:PackedFloat32Array=_groups[key]
		for i in range(0,rows.size(),6):
			var q:=_quad(rows,i)
			triangles.append_array(PackedVector2Array([q[0],q[1],q[2],q[0],q[2],q[3]]))
		groups[id]=triangles
	var out:Array=[]
	for points:PackedVector2Array in groups.values():
		out.append({"triangles":points})
	return out

func material()->ShaderMaterial:
	if _material:
		return _material
	_material=ShaderMaterial.new()
	_material.shader=Ocean
	_material.set_shader_parameter("mesh_depth",true)
	_material.set_shader_parameter("wave_amp",0.0)
	_material.set_shader_parameter("quality",1)
	_material.set_shader_parameter("use_planar",false)
	_material.set_shader_parameter("reflect_strength",0.37)
	_material.set_shader_parameter("col_mid",Color(0.08,0.29,0.42,0.99))
	_material.set_shader_parameter("col_deep",Color(0.035,0.16,0.27,0.99))
	_material.set_shader_parameter("col_shallow",Color(0.16,0.43,0.48,0.97))
	_material.set_shader_parameter("col_foam",Color(0.88,0.94,0.94,0.66))
	_material.set_shader_parameter("col_seafoam",Color(0.90,0.97,0.98,0.36))
	_material.set_shader_parameter("murk_depth",3.0)
	_material.set_shader_parameter("deep_depth",7.0)
	return _material

func update_material(delta:float,camera:Camera3D,cycle:DayNightCycle)->void:
	if not _material or not is_instance_valid(camera):
		return
	_wave_clock+=delta
	_clock_step+=delta
	if _clock_step<0.033:
		return
	_clock_step=0.0
	_material.set_shader_parameter("wave_time",_wave_clock)
	_material.set_shader_parameter("cam_pos",camera.global_position)
	_material.set_shader_parameter("quality",mini(VideoSettings.water_quality(),1))
	if is_instance_valid(cycle) and is_instance_valid(cycle.sun_light):
		var sun:=cycle.sun_light
		var moon:=sun.get_parent().get_node_or_null("RochesterMoonLight") as DirectionalLight3D
		var moon_energy:=moon.light_energy if is_instance_valid(moon) and moon.visible else 0.0
		var visible_sun:=sun.light_energy if sun.visible else 0.0
		_material.set_shader_parameter("mesh_light",clampf(0.07+visible_sun+moon_energy,0.07,1.0))
		_material.set_shader_parameter("sun_dir",sun.global_basis.z)
		_material.set_shader_parameter("sun_color",sun.light_color)

func _cut(poly:PackedVector2Array,axis:int,value:float,sign_:float)->PackedVector2Array:
	var out:=PackedVector2Array()
	for i in range(poly.size()):
		var p:=poly[i-1]
		var q:=poly[i]
		var a:float=(p[axis]-value)*sign_
		var b:float=(q[axis]-value)*sign_
		if (a>=0.0)!=(b>=0.0):
			out.append(p.lerp(q,a/(a-b)))
		if b>=0.0:
			out.append(q)
	return out

func _cut_lip(poly:PackedVector2Array,upper:bool)->PackedVector2Array:
	var out:=PackedVector2Array()
	var sign_:=1.0 if upper else -1.0
	for i in range(poly.size()):
		var p:=poly[i-1]
		var q:=poly[i]
		var a:float=(p.y-_lip(p.x))*sign_
		var b:float=(q.y-_lip(q.x))*sign_
		if (a>=0.0)!=(b>=0.0):
			# Piecewise surveyed front, not assumed parallel to the tile row.
			var low:=0.0
			var high:=1.0
			for _j in range(8):
				var mid:float=(low+high)*0.5
				var c:=p.lerp(q,mid)
				if ((c.y-_lip(c.x))*sign_>=0.0)==(a>=0.0):
					low=mid
				else:
					high=mid
			var cut:=p.lerp(q,(low+high)*0.5)
			cut.y=_lip(cut.x)
			out.append(cut)
		if b>=0.0:
			out.append(q)
	return out

func _polygon(out:SurfaceTool,poly:PackedVector2Array,band_depth:float,side:int = -1)->void:
	if poly.size()<3:
		return
	var indices:=Geometry2D.triangulate_polygon(poly)
	for i:int in indices:
		var p:Vector2=poly[i]
		out.set_color(Color(band_depth/16.0,0.0,0.0,1.0))
		out.set_normal(Vector3.UP)
		out.add_vertex(Vector3(p.x,pool_elevation(p,side),p.y))

func _build_strip(out:SurfaceTool,quad:PackedVector2Array)->void:
	var mid_z:float=(quad[0].y+quad[3].y)*0.5
	var wide:=maxf(quad[1].x-quad[0].x,quad[2].x-quad[3].x)
	if wide<0.02 or mid_z<-11746.0:
		return
	# Depth bands are measured in metres from the two wet edges. The outer
	# metre reuses Vampirates foam; no particle emitter on every metre of river.
	var previous:=0.0
	var shore:=minf(0.18,1.25/maxf(wide,0.1))
	for band in [Vector2(shore,0.65),Vector2(1.0-shore,6.2),Vector2(1.0,0.65)]:
		var q:=PackedVector2Array([quad[0].lerp(quad[1],previous),quad[0].lerp(quad[1],band.x),
			quad[3].lerp(quad[2],band.x),quad[3].lerp(quad[2],previous)])
		previous=band.x
		if mid_z>HIGH_MIN_Z and mid_z<HIGH_MAX_Z:
			_polygon(out,_cut_lip(q,true),band.y,1)
			_polygon(out,_cut_lip(q,false),band.y,0)
		elif q[0].y<MIDDLE and q[2].y>MIDDLE:
			var upper:=_cut(q,1,MIDDLE,1.0)
			var lower:=_cut(q,1,MIDDLE,-1.0)
			for i in range(lower.size()):
				lower[i].y=minf(lower[i].y,MIDDLE-0.001)
			_polygon(out,upper,band.y)
			_polygon(out,lower,band.y)
		elif q[0].y<LOWER and q[2].y>LOWER:
			var upper:=_cut(q,1,LOWER,1.0)
			var lower:=_cut(q,1,LOWER,-1.0)
			for i in range(lower.size()):
				lower[i].y=minf(lower[i].y,LOWER-0.001)
			_polygon(out,upper,band.y)
			_polygon(out,lower,band.y)
		else:
			_polygon(out,q,band.y)

func mount(parent:Node3D,paced := false)->void:
	if not ready:
		return
	var root:=Node3D.new()
	root.name="GeneseeRiver"
	parent.add_child(root)
	var batches:Dictionary={}
	var start_usec := Time.get_ticks_usec()
	for key:int in _groups:
		if paced and Time.get_ticks_usec()-start_usec>7000:
			await parent.get_tree().process_frame
			if not is_instance_valid(root) or not root.is_inside_tree():
				return
			start_usec = Time.get_ticks_usec()
		var id:=floori(float(key)/8.0)
		var surface:SurfaceTool=batches.get(id)
		if surface==null:
			surface=SurfaceTool.new()
			surface.begin(Mesh.PRIMITIVE_TRIANGLES)
			surface.set_material(material())
			batches[id]=surface
		var rows:PackedFloat32Array=_groups[key]
		for i in range(0,rows.size(),6):
			_build_strip(surface,_quad(rows,i))
	for id:int in batches:
		if paced and Time.get_ticks_usec()-start_usec>7000:
			await parent.get_tree().process_frame
			if not is_instance_valid(root) or not root.is_inside_tree():
				return
			start_usec = Time.get_ticks_usec()
		var surface:SurfaceTool=batches[id]
		var mesh:=surface.commit()
		if mesh==null or mesh.get_surface_count()==0:
			continue
		var view:=MeshInstance3D.new()
		view.name="Reach_%d" % id
		view.mesh=mesh
		view.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		view.add_to_group("rochester_genesee_water")
		root.add_child(view)



	_mount_minor_drop(root,MIDDLE,"MiddleFallsCascade")
	_mount_minor_drop(root,LOWER,"LowerFallsCascade")


func _mount_minor_drop(root:Node3D,z:float,label:String)->void:
	var rows:PackedFloat32Array=_groups.get(floori(z/GROUP),PackedFloat32Array())
	var surface:=SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(material())
	var emitted:=0
	for i in range(_first_span(rows,z),rows.size(),6):
		if rows[i]>z:
			break
		var t:=inverse_lerp(rows[i],rows[i+1],z)
		var a:=lerpf(rows[i+2],rows[i+4],t)
		var b:=lerpf(rows[i+3],rows[i+5],t)
		if b-a<1.4:
			continue
		var x:float=(a+b)*0.5
		var upper:=pool_elevation(Vector2(x,z+0.02))
		var lower:=pool_elevation(Vector2(x,z-0.02))
		if upper-lower<0.5:
			continue
		for point:Vector3 in [Vector3(a,upper,z),Vector3(b,upper,z),Vector3(b,lower-0.2,z-0.45),
			Vector3(a,upper,z),Vector3(b,lower-0.2,z-0.45),Vector3(a,lower-0.2,z-0.45)]:
			surface.set_color(Color(0.12/16.0,0,0,1))
			surface.set_normal(Vector3.FORWARD)
			surface.add_vertex(point)
			emitted+=1
	if emitted==0:
		return
	var drop:=MeshInstance3D.new()
	drop.name=label
	drop.mesh=surface.commit()
	drop.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(drop)
