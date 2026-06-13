## AquaticMeshBuilder — builds the cheap low-poly aquatic plants (reeds, cattails) that grow up
## out of shallow water, and "dresses" an instantiated scene with them. Mirrors RockMeshBuilder:
## the spawn seams (WorldBuilder._spawn_vegetation, ChunkManager._spawn_row, build-mode paths)
## call dress() on every asset; it is a no-op unless the catalogue entry carries the
## "aquatic_mesh" flag, so it is safe to call indiscriminately.
##
## A plant is a small fan of thin vertical blades (vertex-coloured green), optionally topped with
## a brown cattail spindle. Modelled ~1.0–1.1 units tall; the spawner scales it to full growth so
## a rooted plant in shallow water always pokes its head above the surface. One shared two-sided
## vertex-colour material, a handful of triangles each, well inside the prop budget.
class_name AquaticMeshBuilder
extends RefCounted

## Registry-entry flag marking an asset as a dressable aquatic plant ("aquatic_mesh": true).
## Entries may also carry "aquatic_kind": &"reed" (default) or &"cattail".
const AQUATIC_MESH_FLAG: StringName = &"aquatic_mesh"
const AQUATIC_KIND_META: StringName = &"aquatic_kind"

const BLADE_COLOR: Color = Color(0.32, 0.55, 0.26)   # reed green
const HEAD_COLOR: Color = Color(0.42, 0.26, 0.12)    # cattail brown
const REED_HEIGHT: float = 1.0                        # modelled height (scaled up at spawn)
const REED_WIDTH: float = 0.12

## Cached meshes by kind + the shared material.
static var _mesh_cache: Dictionary = {}
static var _material: StandardMaterial3D = null


## Dresses one instantiated aquatic scene: assigns the built blade mesh to its "Body"
## MeshInstance3D and the shared two-sided green material. A no-op without the aquatic_mesh flag,
## or when the Body already carries an ArrayMesh (idempotent, like RockMeshBuilder).
static func dress(inst: Node3D, entry: Dictionary) -> void:
	if inst == null or not bool(entry.get(AQUATIC_MESH_FLAG, false)):
		return
	var body: MeshInstance3D = inst.get_node_or_null("Body") as MeshInstance3D
	if body == null or body.mesh is ArrayMesh:
		return
	var kind: StringName = StringName(entry.get("aquatic_kind", &"reed"))
	body.mesh = mesh_for(kind)
	body.material_override = _shared_material()


## The cached blade mesh for an aquatic kind.
static func mesh_for(kind: StringName) -> ArrayMesh:
	if not _mesh_cache.has(kind):
		_mesh_cache[kind] = _build(kind == &"cattail")
	return _mesh_cache[kind]


## Builds a fan of thin vertical blades (green), with a brown spindle near the top for cattails.
static func _build(with_head: bool) -> ArrayMesh:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5551 if with_head else 4441
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var blades: int = 4 if with_head else 5
	for i in range(blades):
		var ang: float = TAU * float(i) / float(blades) + rng.randf_range(-0.3, 0.3)
		var dirx: float = cos(ang)
		var dirz: float = sin(ang)
		var h: float = REED_HEIGHT * rng.randf_range(0.8, 1.1)
		var lean: float = rng.randf_range(0.05, 0.22)
		var base: Vector3 = Vector3(dirx * 0.05, 0.0, dirz * 0.05)
		var tip: Vector3 = Vector3(dirx * lean * h, h, dirz * lean * h)
		var perp: Vector3 = Vector3(-dirz, 0.0, dirx) * (REED_WIDTH * 0.5)
		_add_blade(st, base - perp, base + perp, tip + perp * 0.3, tip - perp * 0.3, BLADE_COLOR)
	if with_head:
		_add_spindle(st, REED_HEIGHT * 0.62, REED_HEIGHT * 0.30, 0.07)
	return st.commit()


## A tapered blade quad (b0,b1 at the base, t1,t0 at the tip), two clockwise triangles.
static func _add_blade(st: SurfaceTool, b0: Vector3, b1: Vector3, t1: Vector3, t0: Vector3, color: Color) -> void:
	for v: Vector3 in [b0, b1, t1, b0, t1, t0]:
		st.set_color(color)
		st.set_normal(Vector3.UP)
		st.add_vertex(v)


## A short 4-sided brown prism (the cattail's seed head) centred on the stem at height `y`.
static func _add_spindle(st: SurfaceTool, y: float, height: float, radius: float) -> void:
	var y0: float = y - height * 0.5
	var y1: float = y + height * 0.5
	for s in range(4):
		var a0: float = TAU * float(s) / 4.0
		var a1: float = TAU * float(s + 1) / 4.0
		var p0: Vector3 = Vector3(cos(a0) * radius, 0.0, sin(a0) * radius)
		var p1: Vector3 = Vector3(cos(a1) * radius, 0.0, sin(a1) * radius)
		var b0: Vector3 = Vector3(p0.x, y0, p0.z)
		var b1: Vector3 = Vector3(p1.x, y0, p1.z)
		var u0: Vector3 = Vector3(p0.x, y1, p0.z)
		var u1: Vector3 = Vector3(p1.x, y1, p1.z)
		for v: Vector3 in [b0, b1, u1, b0, u1, u0]:
			st.set_color(HEAD_COLOR)
			st.set_normal(Vector3.UP)
			st.add_vertex(v)


## The shared two-sided, vertex-coloured material (built once). Two-sided so the flat blades read
## from every angle without doubling the geometry.
static func _shared_material() -> StandardMaterial3D:
	if _material == null:
		_material = StandardMaterial3D.new()
		_material.vertex_color_use_as_albedo = true
		_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_material.roughness = 0.9
	return _material
