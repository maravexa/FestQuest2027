extends RefCounted

const Layout := preload("res://ff27/airports/kroc/layout.gd")
const PATH := "res://ff27/airports/kroc/pavement.bin.gz"
const TAXI := Color("#535c62")
const CONCRETE := Color("#979a92")
var grade: RefCounted
var asphalt: Texture2D
var concrete: Texture2D
var _buffers := {}
var _heights := {}


func elevation(p: Vector3) -> float:
	if grade == null:
		return 0
	var key := Vector2(p.x,p.z)
	if not _heights.has(key):
		_heights[key] = grade.height(p)
	return _heights[key]


func triangle(a: Vector3,b: Vector3,c: Vector3,h: float,color: Color) -> void:
	if not _buffers.has(color):
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		_buffers[color] = tool
	var tool: SurfaceTool = _buffers[color]
	# Godot front faces wind clockwise when viewed from above.
	var vertices := [a,c,b] if (b-a).cross(c-a).y>0.0 else [a,b,c]
	for v: Vector3 in vertices:
		v.y = elevation(v)+h
		tool.set_normal(Vector3.UP)
		tool.set_uv(Vector2(v.x,v.z)/2.3)
		tool.add_vertex(v)


func charted_pavement() -> void:
	var bytes := FileAccess.get_file_as_bytes(PATH).decompress_dynamic(1024*1024,FileAccess.COMPRESSION_GZIP)
	if bytes.size()<4 or bytes.slice(0,4).get_string_from_ascii()!="KRP1" or (bytes.size()-4)%12!=0:
		push_error("Invalid FAA KROC pavement geometry")
		return
	for off in range(4,bytes.size(),12):
		var v := PackedVector3Array()
		for j in range(0,12,4):
			v.append(Vector3(bytes.decode_s16(off+j)*0.1,0,bytes.decode_s16(off+j+2)*0.1))
		var mid := (v[0]+v[1]+v[2])/3.0
		var is_apron := mid.z < Layout.chart(540,430).z and mid.x > Layout.chart(451,430).x
		triangle(v[0],v[1],v[2],0.26,CONCRETE if is_apron else TAXI)


func strip(a: Vector3,b: Vector3,width: float,h: float,color: Color) -> void:
	var axis := b-a
	var side := axis.normalized().cross(Vector3.UP)*width
	var along := maxi(1,ceili(axis.length()/14))
	var across := maxi(1,ceili(width/12))
	for i in range(along):
		var left := a+axis*float(i)/along-side*0.5
		for j in range(across):
			var p := left+side*float(j)/across
			var q := p+side/across
			triangle(p,q,p+axis/along,h,color)
			triangle(q,q+axis/along,p+axis/along,h,color)


func finish(parent: Node3D) -> void:
	for color: Color in _buffers:
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		if color == CONCRETE and concrete:
			material.albedo_texture = concrete
			material.albedo_color = Color("#c6c9c6")
		elif color in [TAXI,Color("#42484a")] and asphalt:
			material.albedo_texture = asphalt
			material.albedo_color = Color("#8e969b") if color==TAXI else Color("#727c82")
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		material.cull_mode = BaseMaterial3D.CULL_BACK
		material.roughness = 1
		var mesh := MeshInstance3D.new()
		mesh.mesh = _buffers[color].commit()
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.material_override = material
		parent.add_child(mesh)
	_buffers.clear()
	_heights.clear()
