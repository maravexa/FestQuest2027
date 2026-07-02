## TerrainComputeJob — the pure, off-main-thread half of TerrainGenerator's build.
##
## An immutable snapshot of everything the terrain build READS (the 3×3 elevation/colour
## grids, the per-cell layout data behind ZoneData's active-map accessors, the live
## WORLD_SIZE), plus the per-vertex arrays a surface cook needs. Snapshots are taken on the
## main thread (TerrainGenerator._make_compute_job / _submit_surface_job); compute_full() /
## compute_surface() then run on a JobSystem STREAMING worker touching nothing but this
## object — no scene tree, no signals, no MapContext-backed accessors — per the JobSystem
## purity contract. ZoneData.get_cell_from_position is the one ZoneData call made
## off-thread: it is pure math over class constants.
##
## The sampling functions here are the single implementation — TerrainGenerator delegates
## its main-thread _sample_elevation/_sample_color to a resident snapshot of this class, so
## the async build and the live resamples can never drift apart.
class_name TerrainComputeJob
extends RefCounted

## Grid snapshot: elevation/colour indexed [t_idx][s_idx] exactly like TerrainGenerator's
## _elev_grid/_color_grid, plus the world extent and cell spacing the interpolation uses.
var resolution: int = 0
var world_size: float = 0.0
var elev_grid: Array = []
var color_grid: Array = []
var cell_spacing: float = 0.0

## Per-cell layout snapshot, keyed by cell_id: grid column/row, world-space centre, and the
## zone-inherited vegetation default (1.0 when the cell's territory has a non-empty
## vegetation table, matching ZoneData.default_vegetation_at).
var cell_cols: Dictionary = {}
var cell_rows: Dictionary = {}
var cell_centers: Dictionary = {}
var veg_defaults: Dictionary = {}

## Per-vertex inputs for compute_surface(); compute_full() fills them from its own base pass.
## Callers submitting a surface-only job must set DUPLICATED arrays — the worker reads these
## while the main thread keeps mutating the live originals (sculpt strokes, paints).
var positions: PackedVector3Array = PackedVector3Array()
var colors: PackedColorArray = PackedColorArray()
var offsets: PackedFloat32Array = PackedFloat32Array()


## The full initial build: base arrays plus a surface cook at zero sculpt offsets.
## Returns {positions, colors, veg, mesh_arrays, shape}.
func compute_full() -> Dictionary:
	var base: Dictionary = compute_base()
	positions = base.positions
	colors = base.colors
	offsets = PackedFloat32Array()
	offsets.resize(positions.size())
	offsets.fill(0.0)
	var surface: Dictionary = compute_surface()
	base[&"mesh_arrays"] = surface[&"mesh_arrays"]
	base[&"shape"] = surface[&"shape"]
	return base


## The (resolution+1)² base pass: undeformed positions, procedural colours, and the
## zone-inherited vegetation default per vertex. Returns {positions, colors, veg}.
## Index order is row-major (index = z_idx * (resolution+1) + x_idx) — every consumer of
## these arrays assumes it.
func compute_base() -> Dictionary:
	var verts_per_side: int = resolution + 1
	var out_positions: PackedVector3Array = PackedVector3Array()
	var out_colors: PackedColorArray = PackedColorArray()
	var out_veg: PackedFloat32Array = PackedFloat32Array()
	for z_idx in range(verts_per_side):
		for x_idx in range(verts_per_side):
			var x: float = float(x_idx) * world_size / float(resolution)
			var z: float = -float(z_idx) * world_size / float(resolution)
			out_positions.append(Vector3(x, sample_elevation(x, z), z))
			out_colors.append(sample_color(x, z))
			out_veg.append(default_vegetation(x, z))
	return {&"positions": out_positions, &"colors": out_colors, &"veg": out_veg}


## Cooks the drawn surface and its trimesh collision from positions + colors + offsets.
## Returns {mesh_arrays, shape}. The trimesh cook (the BVH build inside set_faces) is the
## single most expensive step of the old synchronous build — running it here, off the main
## thread, is most of the point of this class.
func compute_surface() -> Dictionary:
	var verts_per_side: int = resolution + 1
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for i in range(positions.size()):
		var base: Vector3 = positions[i]
		st.set_color(colors[i])
		st.add_vertex(Vector3(base.x, base.y + offsets[i], base.z))

	# Triangle indices (two triangles per quad, consistent winding) — identical to the old
	# TerrainGenerator._rebuild_surface loop.
	for z_idx in range(resolution):
		for x_idx in range(resolution):
			var tl: int = z_idx * verts_per_side + x_idx
			var tr: int = tl + 1
			var bl: int = (z_idx + 1) * verts_per_side + x_idx
			var br: int = bl + 1
			st.add_index(tl)
			st.add_index(bl)
			st.add_index(tr)
			st.add_index(tr)
			st.add_index(bl)
			st.add_index(br)

	st.generate_normals()
	# commit_to_arrays, not commit(): no ArrayMesh — and so no RenderingServer resource — is
	# created on the worker. The main thread assembles the mesh from these arrays.
	var arrays: Array = st.commit_to_arrays()

	# De-index into the triangle soup ConcavePolygonShape3D wants — the same faces
	# ArrayMesh.create_trimesh_shape() would produce from the committed mesh.
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var faces: PackedVector3Array = PackedVector3Array()
	faces.resize(indices.size())
	for i in range(indices.size()):
		faces[i] = verts[indices[i]]
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)

	return {&"mesh_arrays": arrays, &"shape": shape}


## Bilinearly interpolated elevation for world position (x, z).
func sample_elevation(x: float, z: float) -> float:
	var st: Vector2 = grid_coords(x, z)
	var si: int = clampi(int(st.x), 0, 1)
	var ti: int = clampi(int(st.y), 0, 1)
	var sf: float = st.x - float(si)
	var tf: float = st.y - float(ti)

	var e00: float = elev_grid[ti][si]
	var e10: float = elev_grid[ti][si + 1]
	var e01: float = elev_grid[ti + 1][si]
	var e11: float = elev_grid[ti + 1][si + 1]

	return lerpf(lerpf(e00, e10, sf), lerpf(e01, e11, sf), tf)


## Bilinearly interpolated vertex colour for world position (x, z).
func sample_color(x: float, z: float) -> Color:
	var st: Vector2 = grid_coords(x, z)
	var si: int = clampi(int(st.x), 0, 1)
	var ti: int = clampi(int(st.y), 0, 1)
	var sf: float = st.x - float(si)
	var tf: float = st.y - float(ti)

	var c00: Color = color_grid[ti][si]
	var c10: Color = color_grid[ti][si + 1]
	var c01: Color = color_grid[ti + 1][si]
	var c11: Color = color_grid[ti + 1][si + 1]

	return c00.lerp(c10, sf).lerp(c01.lerp(c11, sf), tf)


## The zone-inherited vegetation default at (x, z) — the snapshot counterpart of
## ZoneData.default_vegetation_at (out-of-bounds positions resolve to 0.0).
func default_vegetation(x: float, z: float) -> float:
	var cell_id: int = ZoneData.get_cell_from_position(Vector3(x, 0.0, z))
	return float(veg_defaults.get(cell_id, 0.0))


## Maps world (x, z) to continuous grid coords (s, t) for bilinear interpolation — the
## snapshot counterpart of the old TerrainGenerator._grid_coords.
## s ∈ [0, 2]: 0 = west cell centers, 2 = east. t ∈ [0, 2]: 0 = north, 2 = south.
func grid_coords(x: float, z: float) -> Vector2:
	# Clamp into valid world bounds so get_cell_from_position always returns a valid cell.
	var pos := Vector3(clampf(x, 0.5, world_size - 0.5), 0.0, clampf(z, -world_size + 0.5, -0.5))
	var cell_id: int = ZoneData.get_cell_from_position(pos)
	if cell_id == -1 or not cell_centers.has(cell_id):
		return Vector2(1.0, 1.0)
	var center: Vector3 = cell_centers[cell_id]
	# s_idx for this cell, offset by fractional position relative to its center.
	var s: float = float(3 - int(cell_cols[cell_id])) + (x - center.x) / cell_spacing
	# t_idx for this cell; (-z) used so t increases southward, matching elev_grid layout.
	var t: float = float(3 - int(cell_rows[cell_id])) + ((-z) - (-center.z)) / cell_spacing
	return Vector2(clampf(s, 0.0, 2.0), clampf(t, 0.0, 2.0))
