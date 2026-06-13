## HarvestMeshLibrary — the shared, cached mesh + material bank for harvest pieces. Every piece
## node points at one of a handful of statically cached resources here, so an entire map of
## harvestables costs only a few unique meshes/materials regardless of how many pieces exist.
## `mesh_index` is a *selector*, never an allocator — nothing is generated per piece.
##
## Reuse, not duplication: rock/ore chunks delegate to RockMeshBuilder.rock_mesh() (the existing
## faceted-icosahedron rock), and all materials use the shared res://ff27/shaders/toon.gdshader,
## matching the rest of the FF27 low-poly look. Tessellation is kept low per the scene-efficiency
## budget (cylinders ≤ 10 radial, blobs ≤ 8/4).
class_name HarvestMeshLibrary
extends RefCounted

const TOON_SHADER_PATH: String = "res://ff27/shaders/toon.gdshader"

## Per-resource albedo tints for the toon material.
const RESOURCE_COLORS: Dictionary = {
	ResourceType.Type.TWIG: Color(0.42, 0.30, 0.16),
	ResourceType.Type.STICK: Color(0.42, 0.30, 0.16),
	ResourceType.Type.LOG: Color(0.36, 0.25, 0.14),
	ResourceType.Type.STONE: Color(0.50, 0.50, 0.53),
	ResourceType.Type.COPPER_ORE: Color(0.72, 0.45, 0.20),
	ResourceType.Type.IRON_ORE: Color(0.48, 0.36, 0.32),
	ResourceType.Type.GOLD_ORE: Color(0.85, 0.70, 0.25),
	ResourceType.Type.RUBY: Color(0.80, 0.10, 0.22),
	ResourceType.Type.SAPPHIRE: Color(0.15, 0.30, 0.85),
	ResourceType.Type.EMERALD: Color(0.10, 0.75, 0.35),
}

# ── Cached resources (built once, shared forever) ──────────────────────────────
static var _branch_mesh: CylinderMesh = null
static var _log_mesh: CylinderMesh = null
static var _blob_mesh: SphereMesh = null
static var _gem_mesh: SphereMesh = null
static var _materials: Dictionary = {}  # ResourceType.Type -> ShaderMaterial


## The shared mesh a piece renders as, chosen by its Kind (and, for gems, its resource type).
static func mesh_for(piece: HarvestPieceData) -> Mesh:
	match piece.kind:
		HarvestPieceData.Kind.BRANCH:
			return _branch()
		HarvestPieceData.Kind.TRUNK_SEGMENT:
			return _log()
		HarvestPieceData.Kind.BLOB:
			return _blob()
		HarvestPieceData.Kind.CHUNK:
			if _is_gem(piece.resource_type):
				return _gem()
			return RockMeshBuilder.rock_mesh(piece.mesh_index)
		_:
			return _blob()


## The shared toon material for a piece's resource type (one instance per resource).
static func material_for(piece: HarvestPieceData) -> ShaderMaterial:
	return _material(piece.resource_type)


## A representative mesh for a structure's distant MultiMesh LOD silhouette — just the mesh of
## its first piece, which reads correctly (a trunk for trees, a chunk for rocks, a blob for bushes).
static func lod_mesh_for(pieces: Array[HarvestPieceData]) -> Mesh:
	if pieces.is_empty():
		return _blob()
	return mesh_for(pieces[0])


static func _is_gem(t: ResourceType.Type) -> bool:
	return t == ResourceType.Type.RUBY or t == ResourceType.Type.SAPPHIRE or t == ResourceType.Type.EMERALD


static func _branch() -> CylinderMesh:
	if _branch_mesh == null:
		_branch_mesh = CylinderMesh.new()
		_branch_mesh.radial_segments = 6
		_branch_mesh.rings = 0
		_branch_mesh.top_radius = 0.04
		_branch_mesh.bottom_radius = 0.07
		_branch_mesh.height = 1.2
	return _branch_mesh


static func _log() -> CylinderMesh:
	if _log_mesh == null:
		_log_mesh = CylinderMesh.new()
		_log_mesh.radial_segments = 10
		_log_mesh.rings = 0
		_log_mesh.top_radius = 0.22
		_log_mesh.bottom_radius = 0.26
		_log_mesh.height = 0.8
	return _log_mesh


static func _blob() -> SphereMesh:
	if _blob_mesh == null:
		_blob_mesh = SphereMesh.new()
		_blob_mesh.radial_segments = 8
		_blob_mesh.rings = 4
		_blob_mesh.radius = 0.3
		_blob_mesh.height = 0.5
	return _blob_mesh


## A 4×2 sphere is an octahedron — a tiny cut crystal, mirroring RockMeshBuilder's gem blob.
static func _gem() -> SphereMesh:
	if _gem_mesh == null:
		_gem_mesh = SphereMesh.new()
		_gem_mesh.radial_segments = 4
		_gem_mesh.rings = 2
		_gem_mesh.radius = 0.22
		_gem_mesh.height = 0.55
	return _gem_mesh


static func _material(t: ResourceType.Type) -> ShaderMaterial:
	if _materials.has(t):
		return _materials[t]
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = load(TOON_SHADER_PATH)
	mat.set_shader_parameter("albedo_color", RESOURCE_COLORS.get(t, Color(0.6, 0.6, 0.6)))
	mat.set_shader_parameter("shadow_threshold", 0.4)
	mat.set_shader_parameter("shadow_softness", 0.02)
	mat.set_shader_parameter("shadow_color", Color(0.6, 0.5, 0.7, 1.0))
	mat.set_shader_parameter("rim_power", 3.0)
	# Gems sparkle more than dull wood/stone.
	mat.set_shader_parameter("rim_intensity", 0.7 if _is_gem(t) else 0.3)
	mat.set_shader_parameter("rim_color", Color(1.0, 1.0, 1.0, 1.0))
	mat.set_shader_parameter("use_vertex_color", false)
	_materials[t] = mat
	return mat
