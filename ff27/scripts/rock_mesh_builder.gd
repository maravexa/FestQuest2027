## RockMeshBuilder — builds the low-poly faceted rock meshes shared by the base rock
## prop and the ore / gem mineral rocks, and "dresses" an instantiated rock scene with
## them (assigning the rock body its faceted mesh and tinting the mineral blobs).
##
## Geometry: a 12-vertex icosahedron whose vertices are radially jittered by a seeded
## RNG and squashed vertically, committed with flat (per-face) normals so the toon
## shader reads each facet as one plane — a rock, not a brick. 20 triangles per rock,
## one surface, well inside the prop budget. A small set of variants is cached so every
## rock in a map shares VARIANT_COUNT meshes total.
##
## Dressing is called by every standard spawn seam (WorldBuilder._spawn_vegetation,
## BuildModeController's instantiate / thumbnail paths, the chunk scatter) so it works
## even after build mode strips a placed prop's scripts. The .tscn files keep simple
## placeholder primitives, so an undressed instance still renders and harvests — it
## just falls back to the old look.
class_name RockMeshBuilder
extends RefCounted

## Registry-entry flag marking an asset as a dressable rock ("rock_mesh": true).
## Entries may also carry "mineral_color" (blob tint) and "gem_cut" (crystal blobs).
const ROCK_MESH_FLAG: StringName = &"rock_mesh"

const VARIANT_COUNT: int = 3
## Base radius before jitter; vertical squash flattens the boulder silhouette.
const ROCK_RADIUS: float = 0.7
const ROCK_SQUASH: float = 0.65
const JITTER_MIN: float = 0.75
const JITTER_MAX: float = 1.25

## Cached rock ArrayMeshes by variant, blob meshes, and blob materials by tint+cut.
static var _rock_cache: Dictionary = {}
static var _ore_blob_mesh: SphereMesh = null
static var _gem_blob_mesh: SphereMesh = null
static var _blob_materials: Dictionary = {}


## Dresses one instantiated rock scene from its catalogue `entry`: assigns the faceted
## rock mesh to the "Body" MeshInstance3D and, when the entry carries a mineral_color,
## tints the blobs under "Minerals" (crystal-cut blob meshes when gem_cut). A no-op for
## entries without the rock_mesh flag, so spawners can call this on every asset.
## Idempotent: a Body already carrying an ArrayMesh is left alone.
static func dress(inst: Node3D, entry: Dictionary, variant: int = -1) -> void:
	if inst == null or not bool(entry.get(ROCK_MESH_FLAG, false)):
		return
	var body: MeshInstance3D = inst.get_node_or_null("Body") as MeshInstance3D
	if body != null and not (body.mesh is ArrayMesh):
		if variant < 0:
			variant = absi(int(round(inst.position.x * 31.0 + inst.position.z * 17.0)))
		body.mesh = rock_mesh(variant)
	if not entry.has("mineral_color"):
		return
	var blobs: Node = inst.get_node_or_null("Minerals")
	if blobs == null:
		return
	var color: Color = entry.mineral_color
	var gem_cut: bool = bool(entry.get("gem_cut", false))
	for child: Node in blobs.get_children():
		var blob: MeshInstance3D = child as MeshInstance3D
		if blob == null:
			continue
		blob.mesh = _gem_blob() if gem_cut else _ore_blob()
		blob.material_override = _blob_material(color, gem_cut)


## The faceted rock ArrayMesh for `variant` (wrapped into the cached variant set).
static func rock_mesh(variant: int) -> ArrayMesh:
	var key: int = posmod(variant, VARIANT_COUNT)
	if not _rock_cache.has(key):
		_rock_cache[key] = _build_rock(key)
	return _rock_cache[key]


## One jittered, squashed icosahedron with flat facet normals.
static func _build_rock(variant: int) -> ArrayMesh:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 920_731 + variant
	var t: float = (1.0 + sqrt(5.0)) * 0.5
	var base: Array[Vector3] = [
		Vector3(-1.0, t, 0.0), Vector3(1.0, t, 0.0), Vector3(-1.0, -t, 0.0), Vector3(1.0, -t, 0.0),
		Vector3(0.0, -1.0, t), Vector3(0.0, 1.0, t), Vector3(0.0, -1.0, -t), Vector3(0.0, 1.0, -t),
		Vector3(t, 0.0, -1.0), Vector3(t, 0.0, 1.0), Vector3(-t, 0.0, -1.0), Vector3(-t, 0.0, 1.0),
	]
	var verts: Array[Vector3] = []
	for v: Vector3 in base:
		var dir: Vector3 = v.normalized()
		var r: float = ROCK_RADIUS * rng.randf_range(JITTER_MIN, JITTER_MAX)
		verts.append(Vector3(dir.x * r, dir.y * r * ROCK_SQUASH, dir.z * r))
	var faces: Array = [
		[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11],
		[1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8],
		[3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9],
		[4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1],
	]
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for face: Array in faces:
		var a: Vector3 = verts[face[0]]
		var b: Vector3 = verts[face[1]]
		var c: Vector3 = verts[face[2]]
		# Outward facet normal: flip the geometric normal if it points back at the
		# centroid, so the source list's winding convention can't break the lighting.
		var n: Vector3 = (b - a).cross(c - a)
		var outward: Vector3 = n if n.dot(a + b + c) > 0.0 else -n
		outward = outward.normalized()
		# Godot renders the CLOCKWISE-wound side as the front face; if this triangle
		# is counter-clockwise w.r.t. its outward normal, swap two vertices.
		if n.dot(outward) > 0.0:
			var tmp: Vector3 = b
			b = c
			c = tmp
		st.set_normal(outward)
		st.add_vertex(a)
		st.set_normal(outward)
		st.add_vertex(b)
		st.set_normal(outward)
		st.add_vertex(c)
	return st.commit()


## Rounded ore-nugget blob (low-tess sphere).
static func _ore_blob() -> SphereMesh:
	if _ore_blob_mesh == null:
		_ore_blob_mesh = SphereMesh.new()
		_ore_blob_mesh.radial_segments = 6
		_ore_blob_mesh.rings = 3
		_ore_blob_mesh.radius = 0.16
		_ore_blob_mesh.height = 0.32
	return _ore_blob_mesh


## Crystal-cut gem blob: a 4×2 sphere is literally an octahedron — a tiny cut stone.
static func _gem_blob() -> SphereMesh:
	if _gem_blob_mesh == null:
		_gem_blob_mesh = SphereMesh.new()
		_gem_blob_mesh.radial_segments = 4
		_gem_blob_mesh.rings = 2
		_gem_blob_mesh.radius = 0.16
		_gem_blob_mesh.height = 0.4
	return _gem_blob_mesh


## One shared toon material per (tint, cut) so every iron rock on the map reuses the
## same material instance — colours don't multiply the material count.
static func _blob_material(color: Color, gem_cut: bool) -> ShaderMaterial:
	var key: String = "%s_%s" % [color.to_html(false), "gem" if gem_cut else "ore"]
	if _blob_materials.has(key):
		return _blob_materials[key]
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = load("res://ff27/shaders/toon.gdshader")
	mat.set_shader_parameter("albedo_color", color)
	mat.set_shader_parameter("shadow_threshold", 0.4)
	mat.set_shader_parameter("shadow_softness", 0.02)
	mat.set_shader_parameter("shadow_color", Color(0.6, 0.5, 0.7, 1.0))
	mat.set_shader_parameter("rim_power", 3.0)
	# Gems catch more rim light than dull ore nuggets — a cheap sparkle.
	mat.set_shader_parameter("rim_intensity", 0.7 if gem_cut else 0.3)
	mat.set_shader_parameter("rim_color", Color(1.0, 1.0, 1.0, 1.0))
	mat.set_shader_parameter("use_vertex_color", false)
	_blob_materials[key] = mat
	return mat
