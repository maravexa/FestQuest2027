## Buffered background fabric around detailed parcels. A small city massing
## vocabulary in one draw per tile instead of anonymous colored cubes.
## Doesn't change parcel extents or the collision box reservations.
extends RefCounted

const Finish = preload("res://ff27/scripts/rochester/rochester_massing.gdshader")
const MATERIAL_ROWS := [
	[Color("#9c6952"),Color("#c89e7c"),Color("#a77767"),Color("#7e6f67")],
	[Color("#9b9383"),Color("#967860"),Color("#a5967a"),Color("#837b6e")],
	[Color("#8b8d87"),Color("#a1a2a0"),Color("#7e878d"),Color("#b0a291")]
]
const COVERAGE_DIMENSIONS := [
	Vector3(10.0,7.5,7.5),Vector3(12.0,11.0,9.0),
	Vector3(14.0,20.0,10.0),Vector3(14.0,10.0,12.0)]
static var _material: ShaderMaterial
static var _coverage_material: ShaderMaterial
static var _emission := 0.34


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = Finish
	return _material


static func coverage_material() -> ShaderMaterial:
	if _coverage_material == null:
		_coverage_material = ShaderMaterial.new()
		_coverage_material.shader = Finish
		_coverage_material.set_shader_parameter("footprint_instances",true)
		_coverage_material.set_shader_parameter("window_strength",_emission)
	return _coverage_material


static func coverage_template(style: int) -> ArrayMesh:
	var dims: Vector3 = COVERAGE_DIMENSIONS[style]
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	_emit(tool,-dims*0.5,dims,style,Color.WHITE,style)
	tool.index()
	return tool.commit()


static func set_emission_strength(strength: float) -> void:
	_emission=strength
	material().set_shader_parameter("window_strength",strength)
	if _coverage_material != null:
		_coverage_material.set_shader_parameter("window_strength",strength)


static func landmark(size: Vector3, center: Vector3, label: StringName) -> MeshInstance3D:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var seed := posmod(str(label).hash(),8192)
	var palette: Array = MATERIAL_ROWS[2]
	_emit(tool,-size*0.5,size,2,palette[seed%palette.size()],seed)
	tool.index()
	var result := MeshInstance3D.new()
	result.name = label
	result.position = center
	result.mesh = tool.commit()
	result.material_override = material()
	# The static skyline previously had only render meshes, so an ordinary
	# physics-only road audit could drive right through the obstructing tower.
	var body := StaticBody3D.new()
	body.name = "LandmarkCollision"
	body.collision_layer = 1
	body.collision_mask = 0
	body.add_to_group("rochester_building_surface")
	body.add_to_group("rochester_skyline_surface")
	var bounds := result.mesh.get_aabb()
	var box := BoxShape3D.new()
	box.size = bounds.size
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position = bounds.get_center()
	body.add_child(shape)
	result.add_child(body)
	return result


func mount(forms: Array[Transform3D], tile: Vector2i) -> MeshInstance3D:
	if forms.is_empty():
		return null
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in range(forms.size()):
		var form := forms[i]
		var dims := form.basis.get_scale()
		var random := posmod(hash(Vector3i(tile.x,tile.y,i)), 8192)
		var style := 0 if dims.y < 12.5 else (1 if dims.y < 22.0 and random%5 != 0 else 2)
		var wall: Color = MATERIAL_ROWS[style][random%4]
		_emit(tool, form.origin-dims*0.5, dims, style, wall, random)
	tool.index()
	var result := MeshInstance3D.new()
	result.mesh = tool.commit()
	result.name = "RochesterLegacyCityBlocks"
	# Preserve the deterministic collision/indexing contract used by QA and by
	# the greenery kit, without relying on GPU instance buffer readback.
	result.set_meta("authored_blocks",forms)
	result.material_override = material()
	return result


static func _emit(tool: SurfaceTool, low: Vector3, size: Vector3, style: int, wall: Color, variant: int) -> void:
	var high := low+size
	var trim := wall.lerp(Color("#d3cbbb"),0.45)
	var roof := Color("#555653").lerp(wall,0.10)
	var foundation := low.y+minf(size.y*0.15,1.12)
	var roof_base := high.y - (minf(size.x,size.z)*0.13 if style==0 else 0.68)
	_sides(tool,low,Vector3(high.x,foundation,high.z),wall.darkened(0.22),0)
	var surround := Vector3(0.10,0.0,0.10)
	_sides(tool,Vector3(low.x,foundation,low.z)+surround,Vector3(high.x,roof_base,high.z)-surround,wall,style+1,float(variant % 1024))
	var y := roof_base-0.36
	_box(tool,Vector3(low.x,y,low.z),Vector3(high.x,y+0.20,high.z),trim)
	# Close the foundation's 10 cm setback without covering the inner wall.
	var f := Vector3(low.x,foundation,low.z)
	var g := Vector3(high.x,foundation,high.z)
	_quad(tool,f,Vector3(g.x,f.y,f.z),g,Vector3(f.x,g.y,g.z),Vector3.UP,trim.darkened(0.25),0,g.x-f.x,g.z-f.z)
	if style==0:
		_gable(tool,Vector3(low.x,roof_base,low.z),high,roof,wall,variant%2==1)
	else:
		_box(tool,Vector3(low.x,roof_base-0.08,low.z),Vector3(high.x,roof_base+0.10,high.z),roof)
		var cap := Vector3(high.x,roof_base+0.42,high.z)
		var foot := Vector3(low.x,roof_base+0.06,low.z)
		_box(tool,foot,Vector3(cap.x,cap.y,foot.z+0.22),trim)
		_box(tool,Vector3(foot.x,foot.y,cap.z-0.22),cap,trim)
		_box(tool,Vector3(foot.x,foot.y,foot.z+0.22),Vector3(foot.x+0.22,cap.y,cap.z-0.22),trim)
		_box(tool,Vector3(cap.x-0.22,foot.y,foot.z+0.22),Vector3(cap.x,cap.y,cap.z-0.22),trim)
		_box(tool,Vector3(low.x+size.x*0.20,roof_base+0.08,low.z+size.z*0.26),
			Vector3(low.x+size.x*0.47,high.y,low.z+size.z*0.61),trim.darkened(0.19))


static func _sides(tool: SurfaceTool,a: Vector3,b: Vector3,tint: Color,style: int, seed := 0.0) -> void:
	var w := b.x-a.x
	var d := b.z-a.z
	var h := b.y-a.y
	_quad(tool,a,a+Vector3(w,0,0),Vector3(b.x,b.y,a.z),Vector3(a.x,b.y,a.z),Vector3.FORWARD,tint,style,w,h,seed)
	_quad(tool,Vector3(b.x,a.y,b.z),Vector3(a.x,a.y,b.z),Vector3(a.x,b.y,b.z),b,Vector3.BACK,tint,style,w,h,fmod(seed+357.0,1024.0))
	_quad(tool,Vector3(a.x,a.y,b.z),a,Vector3(a.x,b.y,a.z),Vector3(a.x,b.y,b.z),Vector3.LEFT,tint,style,d,h,fmod(seed+584.0,1024.0))
	_quad(tool,Vector3(b.x,a.y,a.z),Vector3(b.x,a.y,b.z),b,Vector3(b.x,b.y,a.z),Vector3.RIGHT,tint,style,d,h,fmod(seed+789.0,1024.0))


static func _box(tool: SurfaceTool,a: Vector3,b: Vector3,tint: Color) -> void:
	_sides(tool,a,b,tint,0)
	_quad(tool,Vector3(a.x,b.y,a.z),Vector3(b.x,b.y,a.z),b,Vector3(a.x,b.y,b.z),Vector3.UP,tint,0,b.x-a.x,b.z-a.z)


static func _gable(tool: SurfaceTool,a: Vector3,b: Vector3,roof:Color,wall:Color,sideways: bool) -> void:
	var corners := [a,Vector3(b.x,a.y,a.z),Vector3(b.x,a.y,b.z),Vector3(a.x,a.y,b.z)]
	if sideways:
		corners.push_back(corners.pop_front())
	var m0: Vector3 = (corners[0]+corners[1])*0.5
	var m1: Vector3 = (corners[2]+corners[3])*0.5
	m0.y=b.y
	m1.y=b.y
	_triangle(tool,corners[0],corners[1],m0,Vector3.RIGHT if sideways else Vector3.FORWARD,wall)
	_triangle(tool,corners[2],corners[3],m1,Vector3.LEFT if sideways else Vector3.BACK,wall)
	_quad(tool,corners[1],corners[2],m1,m0,Vector3.UP,roof,0,1.0,1.0)
	_quad(tool,corners[3],corners[0],m0,m1,Vector3.UP,roof,0,1.0,1.0)


static func _triangle(tool: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,wanted: Vector3,tint: Color) -> void:
	var cross := (b-a).cross(c-a).normalized()
	var reverse := cross.dot(wanted)>0.0
	tool.set_color(tint)
	tool.set_uv2(Vector2.ZERO)
	tool.set_uv(Vector2.ZERO)
	tool.set_normal(cross if reverse else -cross)
	for v: Vector3 in ([a,c,b] if reverse else [a,b,c]):
		tool.add_vertex(v)


static func _quad(tool: SurfaceTool,a: Vector3,b: Vector3,c: Vector3,d: Vector3,wanted: Vector3,tint: Color,style: int,w: float,h: float,seed := 0.0) -> void:
	var normals := (b-a).cross(c-a).normalized()
	var reverse := normals.dot(wanted)>0.0
	var order := [0,2,1,0,3,2] if reverse else [0,1,2,0,2,3]
	var points := [a,b,c,d]
	var uvs := [Vector2.ZERO,Vector2(w,0),Vector2(w,h),Vector2(0,h)]
	for i: int in order:
		tool.set_color(tint)
		tool.set_uv(uvs[i])
		tool.set_uv2(Vector2(float(style)+seed/1024.0,w))
		tool.set_normal(normals if reverse else -normals)
		tool.add_vertex(points[i])
