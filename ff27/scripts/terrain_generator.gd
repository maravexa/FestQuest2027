## TerrainGenerator — generates the FF27 overworld terrain mesh at runtime.
## Replaces the old flat plane with a 3×3 zone grid featuring elevation and vertex colors.
## Uses bilinear interpolation between cell-center elevations for smooth slopes.
## Also creates invisible boundary walls at all four world edges.
class_name TerrainGenerator
extends Node3D

## Number of quad subdivisions per axis. 48×48 = 2304 quads, smooth enough for gentle slopes.
const RESOLUTION: int = 48
const WORLD_SIZE: float = 120.0

## Elevation grid [row_idx][col_idx].
## row_idx 0 = north row (cells 7,8,9, z center at -20)
## row_idx 1 = mid row   (cells 4,5,6, z center at -60)
## row_idx 2 = south row (cells 1,2,3, z center at -100)
## col_idx 0 = west (x=20), col_idx 1 = center (x=60), col_idx 2 = east (x=100)
const ELEVATION_GRID: Array = [
	[12.0,  4.0,  0.0],  # cells 7, 8, 9
	[16.0, 10.0,  8.0],  # cells 4, 5, 6
	[20.0, 14.0,  8.0],  # cells 1, 2, 3
]

## Color grid mirrors ELEVATION_GRID layout.
const COLOR_GRID: Array = [
	[Color(0.15, 0.45, 0.10), Color(0.30, 0.15, 0.50), Color(0.30, 0.15, 0.50)],  # 7, 8, 9
	[Color(0.15, 0.45, 0.10), Color(0.70, 0.30, 0.10), Color(0.35, 0.35, 0.32)],  # 4, 5, 6
	[Color(0.10, 0.20, 0.60), Color(0.60, 0.15, 0.15), Color(0.35, 0.35, 0.32)],  # 1, 2, 3
]

func _ready() -> void:
	_generate_terrain()
	_add_boundary_walls()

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

	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.85
	array_mesh.surface_set_material(0, mat)

	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = "TerrainMesh"
	mesh_instance.mesh = array_mesh
	add_child(mesh_instance)

	# ConcavePolygonShape3D so the player walks on the actual sloped surface.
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

	var e00: float = ELEVATION_GRID[ti][si]
	var e10: float = ELEVATION_GRID[ti][si + 1]
	var e01: float = ELEVATION_GRID[ti + 1][si]
	var e11: float = ELEVATION_GRID[ti + 1][si + 1]

	return lerpf(lerpf(e00, e10, sf), lerpf(e01, e11, sf), tf)

## Returns bilinearly interpolated vertex color for world position (x, z).
## Smooth transitions across cell boundaries are a side-effect of bilinear blending.
func _sample_color(x: float, z: float) -> Color:
	var st: Vector2 = _grid_coords(x, z)
	var si: int = clampi(int(st.x), 0, 1)
	var ti: int = clampi(int(st.y), 0, 1)
	var sf: float = st.x - float(si)
	var tf: float = st.y - float(ti)

	var c00: Color = COLOR_GRID[ti][si]
	var c10: Color = COLOR_GRID[ti][si + 1]
	var c01: Color = COLOR_GRID[ti + 1][si]
	var c11: Color = COLOR_GRID[ti + 1][si + 1]

	return c00.lerp(c10, sf).lerp(c01.lerp(c11, sf), tf)

## Converts world (x, z) to normalized grid coords (s, t) as a Vector2.
## s: 0.0 = col-1 center (x=20), 1.0 = col-2 center (x=60), 2.0 = col-3 center (x=100).
## t: 0.0 = row-3 center (z=-20), 1.0 = row-2 center (z=-60), 2.0 = row-1 center (z=-100).
## Clamped so boundary cells extend cleanly to world edges.
func _grid_coords(x: float, z: float) -> Vector2:
	return Vector2(
		clampf((x - 20.0) / 40.0, 0.0, 2.0),
		clampf((-z - 20.0) / 40.0, 0.0, 2.0)
	)

## Adds four invisible StaticBody3D walls at the world perimeter.
## Each wall spans y=-5 to y=25, covering all terrain elevations plus player height.
func _add_boundary_walls() -> void:
	var h: float = 30.0       # wall height
	var half_h: float = h * 0.5
	var cy: float = -5.0 + half_h  # center y = 10.0 (wall from y=-5 to y=25)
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
