## Starter-map architecture. Batched opaque/emissive meshes; no per-seat nodes or lights.
extends Node3D
const SIDES := 8
const ROWS := 5
const ROW_DEPTH := 2.0
const FIRST_ROW_HEIGHT := 7.0
const ROW_RISE := 0.75
const BOX_SIDE := 4
const PLATFORM_HEIGHT := 2.4
var retaining_height := FIRST_ROW_HEIGHT
var apothem := 30.0
var outer_apothem := 40.0
var wall_top := 22.0
var navigation_blockers: Array[Rect2] = []
var _batches: Dictionary = {}
var _materials: Dictionary = {}
var gates: Array[Vector3] = []
var wall_bodies: Array[StaticBody3D] = []
var retaining_bodies: Array[StaticBody3D] = []

static func normal_for(side: int) -> Vector3:
	var angle := float(side) * TAU / SIDES
	return Vector3(sin(angle), 0, cos(angle))

static func inside(point: Vector3, radius: float, clearance := 0.0) -> bool:
	for side: int in SIDES:
		if point.dot(normal_for(side)) > radius - clearance: return false
	return true

func build(radius: float, wall_height: float, stone: Material, floor_material: Material, escape_envelope := 0.0) -> void:
	apothem = radius
	outer_apothem = apothem + ROW_DEPTH * ROWS
	# A continuous vertical face separates play from the stands. Edited cover must
	# not turn into a launch pad over it; retain two metres above the jump envelope.
	retaining_height = maxf(FIRST_ROW_HEIGHT, ceilf(escape_envelope + 2.0))
	wall_top = maxf(retaining_height + 15.0, wall_height)
	_materials = {"stone": stone, "floor": floor_material,
		"trim": _material(Color("c1a579")), "seat": _material(Color("373b46")),
		"recess": _material(Color("131d29")), "metal": _material(Color("756040")),
		"banner": _material(Color("713043")),
		"light": _material(Color("ffc784"), true), "gate_light": _material(Color("76d7e5"), true)}
	_build_floor()
	for side: int in SIDES:
		_build_seating(side)
		_build_outer_wall(side)
		_build_gate(side)
	_build_box()
	_build_platform()
	for key: String in _batches:
		var surface: SurfaceTool = _batches[key]
		surface.generate_tangents()
		var mesh := MeshInstance3D.new()
		mesh.name = "Coliseum_" + key
		mesh.mesh = surface.commit()
		mesh.material_override = _materials[key]
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if key in ["light", "gate_light", "recess", "seat"] else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(mesh)

func _material(color: Color, emissive := false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.88
	if emissive:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 1.2
	return material

func _edge(radius: float, side: int) -> Array[Vector3]:
	var normal := normal_for(side)
	var tangent := Vector3(normal.z, 0, -normal.x)
	return [normal * radius - tangent * radius * tan(PI / SIDES), normal * radius + tangent * radius * tan(PI / SIDES)]

func _ring(side: int, inner: float, outer: float, bottom: float, top: float, material: String, collision_kind := "") -> StaticBody3D:
	var near_edge := _edge(inner, side)
	var far_edge := _edge(outer, side)
	var polygon: Array[Vector3] = [near_edge[0], near_edge[1], far_edge[1], far_edge[0]]
	return _prism(polygon, bottom, top, material, collision_kind)

func _build_floor() -> void:
	var polygon: Array[Vector3] = []
	for side: int in SIDES: polygon.append(_edge(apothem, side)[0])
	_prism(polygon, -0.4, 0, "floor", "Floor")

func _build_seating(side: int) -> void:
	for row: int in ROWS:
		var inner := apothem + row * ROW_DEPTH
		var height := retaining_height + row * ROW_RISE
		var body := _ring(side, inner, inner + ROW_DEPTH, 0, height, "stone", "RetainingWall" if row == 0 else "Seating")
		if row == 0: retaining_bodies.append(body)
		var width := 2.0 * (inner + 1.0) * tan(PI / SIDES) - 0.8
		var basis := Basis(Vector3.UP, side * TAU / SIDES)
		var normal := normal_for(side)
		# Box section has an open balcony instead of ordinary benches.
		if side != BOX_SIDE:
			_box(normal * (inner + 1.35) + Vector3.UP * (height + 0.16), Vector3(width,0.30,0.65), "seat", basis)
		# Paired aisle strips make row depth visible without post-process bloom.
		for aisle: float in [-1.0,1.0]:
			_box(normal * (inner + 0.13) + basis.x * aisle * width * 0.32 + Vector3.UP * (height + 0.035), Vector3(width*0.22,0.06,0.13), "light", basis)
		_ring(side, inner, inner + 0.12, height - 0.12, height, "trim")

func _build_outer_wall(side: int) -> void:
	var seating_top := retaining_height + (ROWS-1) * ROW_RISE
	var body := _ring(side, outer_apothem, outer_apothem + 1.2, seating_top, wall_top, "stone", "OuterWall")
	wall_bodies.append(body)
	for height: float in [seating_top + 0.4, seating_top + 8.8, wall_top - 0.25]:
		_ring(side, outer_apothem - 0.25, outer_apothem + 1.45, height - 0.2, height + 0.2, "trim")
	var basis := Basis(Vector3.UP, side * TAU / SIDES)
	var normal := normal_for(side)
	var width := outer_apothem * tan(PI / SIDES) * 2.0
	for index: int in 5:
		var centre := normal * (outer_apothem - 0.035) + basis.x * (index - 2) * width / 5.0
		for height: float in [seating_top + 1.3,seating_top + 7.0]:
			_arch_recess(centre + Vector3.UP*height, basis, 3.8, 2.9)
	var corner := _edge(outer_apothem, side)[0]
	_box(corner + Vector3.UP*(seating_top+wall_top)*0.5, Vector3(0.9,wall_top-seating_top+0.6,0.9), "trim", basis)

func _arch_recess(origin: Vector3, basis: Basis, width: float, straight_height: float) -> void:
	var outline: Array[Vector3] = [Vector3(-width/2,0,0),Vector3(width/2,0,0)]
	for i: int in 9:
		var angle := float(i) * PI / 8.0
		outline.append(Vector3(cos(angle)*width/2,straight_height+sin(angle)*width/2,0))
	for i: int in range(1,outline.size()-1):
		_triangle(origin+basis*outline[0],origin+basis*outline[i+1],origin+basis*outline[i],-basis.z,"recess")

func _build_gate(side: int) -> void:
	var normal := normal_for(side)
	var basis := Basis(Vector3.UP, side * TAU / SIDES)
	var origin := normal * (apothem - 0.04)
	gates.append(origin)
	# A closed, collidable gate reads as an entrance but never opens onto a fall/escape.
	_box(origin+Vector3.UP*2.3,Vector3(4.4,4.6,0.38),"recess",basis)
	# Include projecting bars and the stone frame in the physical silhouette so a
	# shoulder camera cannot slip behind decorative geometry in front of the panel.
	var gate := StaticBody3D.new()
	gate.name = "Gate"
	gate.set_meta(&"coliseum_kind","Gate")
	gate.transform = Transform3D(basis,origin+Vector3.UP*3.1)
	var gate_shape := BoxShape3D.new()
	gate_shape.size = Vector3(5.8,6.2,1.2)
	var gate_collision := CollisionShape3D.new()
	gate_collision.shape = gate_shape
	gate.add_child(gate_collision)
	add_child(gate)
	for x: float in [-2.5,2.5]:
		_box(origin+basis.x*x+Vector3.UP*2.5,Vector3(0.65,5.0,0.8),"trim",basis)
	for bar: int in 9:
		_box(origin+basis.x*(bar-4)*0.44-basis.z*0.25+Vector3.UP*2.2,Vector3(0.075,4.2,0.12),"metal",basis)
	for height: float in [0.45,2.2,4.0]:
		_box(origin-basis.z*0.28+Vector3.UP*height,Vector3(4.2,0.1,0.12),"metal",basis)
	for arch: int in 7:
		var angle := PI*float(arch)/6.0
		var point := origin + basis.x*cos(angle)*2.4 + Vector3.UP*(4.5+sin(angle)*1.1)
		_box(point,Vector3(0.85,0.5,0.85),"trim",basis*Basis(Vector3.FORWARD,angle-PI/2))
	for x: float in [-3.2,3.2]:
		_box(origin+basis.x*x-basis.z*0.15+Vector3.UP*3.8,Vector3(0.16,1.0,0.16),"gate_light",basis)
	_box(origin-basis.z*0.5+Vector3.UP*0.02,Vector3(4.4,0.04,1.0),"trim",basis)

func _build_box() -> void:
	var basis := Basis(Vector3.UP, BOX_SIDE * TAU / SIDES)
	var centre := normal_for(BOX_SIDE) * (apothem + 5.0)
	# Raise the whole box with the seating, preserving its balcony/canopy spacing.
	centre.y = retaining_height - 2.2
	_box(centre+Vector3.UP*6.5,Vector3(17,0.5,6),"trim",basis,"BoxBalcony")
	_box(centre+Vector3.UP*10.55,Vector3(19,0.5,7),"trim",basis,"BoxRoof")
	for x: float in [-8.0,-3.0,3.0,8.0]:
		_box(centre+basis.x*x-basis.z*2.5+Vector3.UP*8.5,Vector3(0.5,3.6,0.5),"trim",basis)
	for x: float in [-7.0,7.0]:
		_box(centre+basis.x*x-basis.z*2.8+Vector3.UP*8.5,Vector3(1.2,2.5,0.08),"banner",basis)
	_box(centre-basis.z*3.0+Vector3.UP*6.9,Vector3(17,0.7,0.25),"metal",basis)
	_box(centre-basis.z*3.05+Vector3.UP*7.3,Vector3(16,0.08,0.08),"light",basis)
	for x: float in [-5.0,0.0,5.0]:
		_box(centre+basis.x*x+Vector3.UP*7.0,Vector3(2.8,0.5,1.0),"banner",basis)

func _build_platform() -> void:
	_box(Vector3(0,PLATFORM_HEIGHT/2,0),Vector3(8,PLATFORM_HEIGHT,8),"stone",Basis.IDENTITY,"CentralPlatform")
	navigation_blockers.append(Rect2(-4,-4,8,8))
	for side: float in [-1.0,1.0]:
		# Low-gradient ramps are walkable without a precision jump or a sprint.
		var near_x := side*4.0
		var far_x := side*10.0
		var points := PackedVector3Array([Vector3(far_x,0,-2),Vector3(far_x,0,2),Vector3(near_x,0,-2),Vector3(near_x,0,2),Vector3(near_x,PLATFORM_HEIGHT,-2),Vector3(near_x,PLATFORM_HEIGHT,2)])
		_polyhedron(points,[[0,1,3,2],[0,2,4],[1,5,3],[0,4,5,1],[2,3,5,4]],"stone","PlatformRamp")
		navigation_blockers.append(Rect2(minf(near_x,far_x),-2,6,4))

func _box(centre: Vector3, dimensions: Vector3, material: String, basis := Basis.IDENTITY, kind := "") -> StaticBody3D:
	var vertices := PackedVector3Array()
	for y: float in [-0.5,0.5]:
		for point: Vector2 in [Vector2(-0.5,-0.5),Vector2(0.5,-0.5),Vector2(0.5,0.5),Vector2(-0.5,0.5)]:
			vertices.append(centre+basis*Vector3(point.x*dimensions.x,y*dimensions.y,point.y*dimensions.z))
	return _polyhedron(vertices,[[0,1,2,3],[4,5,6,7],[0,4,5,1],[1,5,6,2],[2,6,7,3],[3,7,4,0]],material,kind)

func _prism(polygon: Array[Vector3], bottom: float, top: float, material: String, kind := "") -> StaticBody3D:
	var vertices := PackedVector3Array()
	for height: float in [bottom,top]:
		for point: Vector3 in polygon: vertices.append(Vector3(point.x,height,point.z))
	var count := polygon.size()
	var faces: Array = []
	var lower: Array[int] = []; var upper: Array[int] = []
	for i: int in count: lower.append(i); upper.append(i+count)
	faces.append(lower); faces.append(upper)
	for i: int in count: faces.append([i,(i+1)%count,(i+1)%count+count,i+count])
	return _polyhedron(vertices,faces,material,kind)

func _polyhedron(vertices: PackedVector3Array, faces: Array, material: String, kind: String) -> StaticBody3D:
	var centre := Vector3.ZERO
	for point: Vector3 in vertices: centre += point
	centre /= vertices.size()
	for face: Array in faces:
		var a: Vector3 = vertices[face[0]]
		var normal := (vertices[face[1]]-a).cross(vertices[face[2]]-a).normalized()
		var reverse := normal.dot(a-centre)<0
		if reverse: normal = -normal
		for i: int in range(1,face.size()-1):
			var b: Vector3 = vertices[face[i]]
			var c: Vector3 = vertices[face[i+1]]
			if reverse: _triangle(a,c,b,normal,material)
			else: _triangle(a,b,c,normal,material)
	if kind.is_empty(): return null
	var body := StaticBody3D.new()
	body.name = kind
	body.set_meta(&"coliseum_kind",kind)
	var shape := ConvexPolygonShape3D.new()
	shape.points = vertices
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	add_child(body)
	return body

func _triangle(a: Vector3, b: Vector3, c: Vector3, normal: Vector3, material: String) -> void:
	if not _batches.has(material):
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		_batches[material] = surface
	var surface: SurfaceTool = _batches[material]
	# Godot's front faces wind clockwise; supplied normals point out of the closed solid.
	for point: Vector3 in [a,c,b]:
		surface.set_normal(normal)
		surface.set_uv(Vector2(point.x,point.z) if absf(normal.y)>0.5 else (Vector2(point.z,point.y) if absf(normal.x)>0.5 else Vector2(point.x,point.y)))
		surface.add_vertex(point)
