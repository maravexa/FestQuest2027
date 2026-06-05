## TerrainGenerator — generates the FF27 overworld terrain mesh at runtime.
## Replaces the old flat plane with a 3×3 zone grid featuring elevation and vertex colors.
## Uses bilinear interpolation between cell-center elevations for smooth slopes.
## Also creates invisible boundary walls at all four world edges.
class_name TerrainGenerator
extends Node3D

## Number of quad subdivisions per axis. 48×48 = 2304 quads, smooth enough for gentle slopes.
## The underlying surface is a bilinear blend of the 3×3 cell elevations, so it stays smooth
## even when the world is scaled up — keeping the vert count fixed also keeps it cheap on the
## target integrated-graphics hardware.
const RESOLUTION: int = 48
## Full ground-plane extent on each axis, derived from ZoneData so a single WORLD_SCALE
## controls both the terrain mesh and the cell layout placed on it.
const WORLD_SIZE: float = ZoneData.BASE_WORLD_SIZE * ZoneData.WORLD_SCALE

## Elevation and color grids indexed [t_idx][s_idx], populated from ZoneData at startup.
## t_idx 0 = north (row 3), t_idx 1 = mid (row 2), t_idx 2 = south (row 1).
## s_idx 0 = west (col 3, small x), s_idx 1 = center (col 2), s_idx 2 = east (col 1, large x).
var _elev_grid: Array = []
var _color_grid: Array = []
## World-space distance between adjacent cell centers, derived from ZoneData.
var _cell_spacing: float = 0.0

func _ready() -> void:
	_build_zone_grids()
	_generate_terrain()
	_add_boundary_walls()

## Populates _elev_grid, _color_grid, and _cell_spacing from ZoneData cell definitions.
## Mapping: t_idx = 3 - grid_row, s_idx = 3 - grid_col.
func _build_zone_grids() -> void:
	_elev_grid = [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]
	_color_grid = [[Color(), Color(), Color()], [Color(), Color(), Color()], [Color(), Color(), Color()]]

	for cell_id: int in ZoneData.CELLS.keys():
		var center: Vector3 = ZoneData.get_cell_center(cell_id)
		var cell: Dictionary = ZoneData.CELLS[cell_id]
		# t_idx: grid_row 3 (north) → 0, grid_row 2 (mid) → 1, grid_row 1 (south) → 2.
		var t_idx: int = 3 - cell.grid_row
		# s_idx: grid_col 3 (west, small x) → 0, col 2 → 1, grid_col 1 (east, large x) → 2.
		var s_idx: int = 3 - cell.grid_col
		_elev_grid[t_idx][s_idx] = center.y
		_color_grid[t_idx][s_idx] = cell.color

	# Derive spacing from adjacent cell centers in the same row.
	# Cell 9 (col 3, west) and cell 8 (col 2, center) share row 3; one column step apart.
	_cell_spacing = ZoneData.get_cell_center(8).x - ZoneData.get_cell_center(9).x

func _generate_terrain() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var verts_per_side: int = RESOLUTION + 1

	# Build vertices: z_idx=0 → north edge (z=0), z_idx=RESOLUTION → south edge (z=-120).
	for z_idx in range(verts_per_side):
		for x_idx in range(verts_per_side):
			var x: float = float(x_idx) * WORLD_SIZE / float(RESOLUTION)
			var z: float = -float(z_idx) * WORLD_SIZE / float(RESOLUTION)
			var y: float = _sample_elevation(x, z)
			var color: Color = _sample_color(x, z)
			st.set_color(color)
			st.add_vertex(Vector3(x, y, z))

	# Build triangle indices (two triangles per quad, consistent winding).
	for z_idx in range(RESOLUTION):
		for x_idx in range(RESOLUTION):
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
	var array_mesh: ArrayMesh = st.commit()

	var mat: ShaderMaterial = preload("res://ff27/materials/toon_terrain.tres")
	array_mesh.surface_set_material(0, mat)

	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = "TerrainMesh"
	mesh_instance.mesh = array_mesh
	add_child(mesh_instance)

	# Collision must be built from array_mesh AFTER st.commit() so all vertex positions are final.
	# create_trimesh_shape() mirrors the visual mesh exactly — no sync drift possible.
	var static_body := StaticBody3D.new()
	static_body.name = "TerrainBody"
	add_child(static_body)

	var col_shape := CollisionShape3D.new()
	col_shape.shape = array_mesh.create_trimesh_shape()
	static_body.add_child(col_shape)

## Returns bilinearly interpolated elevation for world position (x, z).
func _sample_elevation(x: float, z: float) -> float:
	var st: Vector2 = _grid_coords(x, z)
	var si: int = clampi(int(st.x), 0, 1)
	var ti: int = clampi(int(st.y), 0, 1)
	var sf: float = st.x - float(si)
	var tf: float = st.y - float(ti)

	var e00: float = _elev_grid[ti][si]
	var e10: float = _elev_grid[ti][si + 1]
	var e01: float = _elev_grid[ti + 1][si]
	var e11: float = _elev_grid[ti + 1][si + 1]

	return lerpf(lerpf(e00, e10, sf), lerpf(e01, e11, sf), tf)

## Returns bilinearly interpolated vertex color for world position (x, z).
## Smooth transitions across cell boundaries are a side-effect of bilinear blending.
func _sample_color(x: float, z: float) -> Color:
	var st: Vector2 = _grid_coords(x, z)
	var si: int = clampi(int(st.x), 0, 1)
	var ti: int = clampi(int(st.y), 0, 1)
	var sf: float = st.x - float(si)
	var tf: float = st.y - float(ti)

	var c00: Color = _color_grid[ti][si]
	var c10: Color = _color_grid[ti][si + 1]
	var c01: Color = _color_grid[ti + 1][si]
	var c11: Color = _color_grid[ti + 1][si + 1]

	return c00.lerp(c10, sf).lerp(c01.lerp(c11, sf), tf)

## Maps world (x, z) to continuous grid coords (s, t) for bilinear interpolation.
## Uses ZoneData.get_cell_from_position() to identify the owning cell and
## ZoneData.get_cell_center() to compute the fractional offset within it.
## s ∈ [0, 2]: 0 = west cell centers (col 3), 2 = east cell centers (col 1).
## t ∈ [0, 2]: 0 = north cell centers (row 3), 2 = south cell centers (row 1).
func _grid_coords(x: float, z: float) -> Vector2:
	# Clamp into valid world bounds so get_cell_from_position always returns a valid cell.
	var pos := Vector3(clampf(x, 0.5, WORLD_SIZE - 0.5), 0.0, clampf(z, -WORLD_SIZE + 0.5, -0.5))
	var cell_id: int = ZoneData.get_cell_from_position(pos)
	if cell_id == -1:
		return Vector2(1.0, 1.0)
	var cell: Dictionary = ZoneData.CELLS[cell_id]
	var center: Vector3 = ZoneData.get_cell_center(cell_id)
	# s_idx for this cell, offset by fractional position relative to its center.
	var s: float = float(3 - cell.grid_col) + (x - center.x) / _cell_spacing
	# t_idx for this cell; (-z) used so t increases southward, matching _elev_grid layout.
	var t: float = float(3 - cell.grid_row) + ((-z) - (-center.z)) / _cell_spacing
	return Vector2(clampf(s, 0.0, 2.0), clampf(t, 0.0, 2.0))

## Adds four invisible StaticBody3D walls at the world perimeter.
## Each wall spans from below the lowest cell to above the tallest peak (plus
## player headroom), so the now HEIGHT_SCALE-exaggerated terrain stays enclosed.
func _add_boundary_walls() -> void:
	var bottom: float = -5.0
	var top: float = ZoneData.get_max_elevation() + 30.0  # tallest peak + headroom
	var h: float = top - bottom    # wall height spanning the full elevation range
	var half_h: float = h * 0.5
	var cy: float = bottom + half_h  # center y of the wall span
	var d: float = 5.0        # wall thickness
	var w: float = WORLD_SIZE  # 120

	# [center_position, box_size]
	var wall_defs: Array = [
		[Vector3(w * 0.5, cy,  d * 0.5),        Vector3(w + d * 2.0, h, d)],  # north (z ≈ +2.5)
		[Vector3(w * 0.5, cy, -w - d * 0.5),    Vector3(w + d * 2.0, h, d)],  # south (z ≈ -122.5)
		[Vector3(-d * 0.5, cy, -w * 0.5),        Vector3(d, h, w)],             # west  (x ≈ -2.5)
		[Vector3(w + d * 0.5, cy, -w * 0.5),     Vector3(d, h, w)],             # east  (x ≈ 122.5)
	]

	for entry: Array in wall_defs:
		var body := StaticBody3D.new()
		body.position = entry[0]
		add_child(body)

		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = entry[1]
		col.shape = box
		body.add_child(col)
