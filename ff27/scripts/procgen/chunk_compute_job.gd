## ChunkComputeJob — the pure, worker-thread compute unit for a streamed terrain chunk.
##
## Extracted verbatim from ChunkManager so the thread boundary is explicit: this object holds ONLY
## immutable-during-streaming config (seed, island flag, per-chunk resolution, chunk size) and the
## pure BiomeMap/RoadNetwork/BiomeData/WaterSurface/ChunkScatter reads, with NO scene-tree / node
## access whatsoever. ChunkManager constructs one of these once (after the seed + providers are set
## up) and submits `compute.bind(coords)` to JobSystem's STREAMING lane; the returned Dictionary is
## finalized into nodes on the MAIN thread by ChunkManager._on_chunk_ready → _finalize_chunk.
##
## Determinism is byte-identical to the old in-manager path: the seed hashing, biome/road/noise
## sampling and SurfaceTool array math are unchanged — only the instance-member reads were renamed
## to this job's captured config fields.
##
## Thread safety: `_res` is the only field that can change while the map is live (Terrain Density /
## Render Distance). ChunkManager updates it via set_resolution() ONLY after JobSystem.cancel_streaming()
## has blocked until every in-flight worker finished, so a worker never reads it mid-write.
class_name ChunkComputeJob
extends RefCounted

## Ground colour treatment constants (moved here with _treated_color — this is their only consumer).
## Mirrors the finite map's paint pass.
const SNOW_COLOR: Color = Color(0.86, 0.89, 0.94)
## Snow line, raised to track the re-tiered base heights: the Frost Mountains now sit at base 60
## (towering over the highlands' 36), so the line sits above the highlands' reach and caps only the
## true mountains.
const SNOW_START: float = 58.0
const SNOW_SPAN: float = 22.0
const ROCK_COLOR: Color = Color(0.45, 0.43, 0.4)
## Roads paint the terrain a clear dirt brown (the "paint the terrain brown where the path is"
## road treatment); strong blend so the road reads plainly against any biome's ground colour.
const PATH_COLOR: Color = Color(0.42, 0.3, 0.18)
const PATH_PAINT_STRENGTH: float = 0.9

## Captured config (immutable during streaming, except _res — see set_resolution).
var _seed: int = 0
var _island_mode: bool = false
var _res: int = 48
var _chunk_size: float = 192.0


func _init(seed_value: int, island_mode: bool, res: int, chunk_size: float) -> void:
	_seed = seed_value
	_island_mode = island_mode
	_res = res
	_chunk_size = chunk_size


## Update the per-chunk subdivision count. ChunkManager calls this ONLY after cancel_streaming() has
## drained every in-flight worker, so it never races a worker reading _res inside a compute.
func set_resolution(res: int) -> void:
	_res = res


## Pure terrain + scatter computation for a chunk — NO scene-tree access, safe on the worker thread.
## Returns the ground mesh arrays, the heightmap-collision data, the (optional) water mesh arrays and
## the deterministic scatter rows. All the heavy lifting lives here so the main thread only pays cheap
## node creation in ChunkManager._finalize_chunk.
func compute(coords: Vector2i) -> Dictionary:
	var data: Dictionary = _compute_terrain_arrays(coords)
	data["coords"] = coords
	data["scatter_rows"] = ChunkScatter.generate(_seed, coords.x, coords.y, _chunk_size)
	return data


## Samples the chunk's heights on a one-vertex-margin grid (so border normals match the neighbour),
## then builds the ground mesh arrays + per-vertex heightmap-collision data + the water mesh arrays.
## Pure: only reads the (warm, immutable-after-warm) procgen functions, so it runs on the worker.
func _compute_terrain_arrays(coords: Vector2i) -> Dictionary:
	# Snapshot the density-driven resolution once so this chunk's whole mesh is internally consistent
	# even if the player toggles Terrain Density mid-stream (the toggle rebuilds chunks anyway).
	var res: int = _res
	var origin_x: float = float(coords.x) * _chunk_size
	var origin_z: float = float(coords.y) * _chunk_size
	var spacing: float = _chunk_size / float(res)
	var grid_side: int = res + 3  # vertices + 1 margin on each side
	var verts_per_side: int = res + 1

	# Heights over the margin grid (index [gz * grid_side + gx], grid index 1 = chunk
	# vertex 0), and colours for the interior vertices.
	var heights: PackedFloat32Array = PackedFloat32Array()
	heights.resize(grid_side * grid_side)
	var colors: PackedColorArray = PackedColorArray()
	colors.resize(verts_per_side * verts_per_side)
	for gz in range(grid_side):
		for gx in range(grid_side):
			var x: float = origin_x + float(gx - 1) * spacing
			var z: float = origin_z + float(gz - 1) * spacing
			var weights: Dictionary = BiomeMap.biome_weights_at(_seed, x, z)
			var h: float = BiomeMap._height_for_weights(_seed, x, z, weights)
			# Auto-level the terrain where a road runs over it — the same leveled surface every
			# consumer reads (collision mirrors this grid; placements use surface_height_at). Pure on
			# (x, z), so the matching border vertex of the neighbour chunk computes the same value and
			# seams stay seamless. Off-road (mask 0) this is a no-op beyond the cheap mask lookup.
			var path_m: float = RoadNetwork.path_mask_at(_seed, x, z)
			if path_m > 0.0:
				h = BiomeMap.level_height(_seed, x, z, h, path_m)
			heights[gz * grid_side + gx] = h
			if gx >= 1 and gx <= res + 1 and gz >= 1 and gz <= res + 1:
				colors[(gz - 1) * verts_per_side + (gx - 1)] = BiomeMap._color_for_weights(weights)

	# Per-vertex heightmap for the HeightMapShape3D collision (interior grid, z-major like the mesh).
	var hm: PackedFloat32Array = PackedFloat32Array()
	hm.resize(verts_per_side * verts_per_side)

	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in range(verts_per_side):
		for ix in range(verts_per_side):
			var gx: int = ix + 1
			var gz: int = iz + 1
			var x: float = origin_x + float(ix) * spacing
			var z: float = origin_z + float(iz) * spacing
			var h: float = heights[gz * grid_side + gx]
			hm[iz * verts_per_side + ix] = h
			# Central-difference normal from the margin grid — identical for the
			# matching border vertex of the neighbouring chunk.
			var dhdx: float = (heights[gz * grid_side + gx + 1] - heights[gz * grid_side + gx - 1]) / (2.0 * spacing)
			var dhdz: float = (heights[(gz + 1) * grid_side + gx] - heights[(gz - 1) * grid_side + gx]) / (2.0 * spacing)
			var normal: Vector3 = Vector3(-dhdx, 1.0, -dhdz).normalized()
			st.set_color(_treated_color(colors[iz * verts_per_side + ix], h, normal, x, z))
			st.set_normal(normal)
			st.add_vertex(Vector3(x, h, z))
	# Two clockwise-wound triangles per quad (Godot front face = clockwise).
	for iz in range(res):
		for ix in range(res):
			var a: int = iz * verts_per_side + ix
			var b: int = a + 1
			var c: int = (iz + 1) * verts_per_side + ix
			var d: int = c + 1
			st.add_index(a)
			st.add_index(b)
			st.add_index(d)
			st.add_index(a)
			st.add_index(d)
			st.add_index(c)

	return {
		"ground_arrays": st.commit_to_arrays(),
		"heightmap": hm,
		"hm_side": verts_per_side,
		"spacing": spacing,
		"origin_x": origin_x,
		"origin_z": origin_z,
		"water": _compute_water_arrays(heights, grid_side, spacing, origin_x, origin_z, res),
	}


## Computes the chunk's water mesh arrays (empty Array when no ground is flooded): for every ground
## quad whose biome carries surface water and whose terrain dips below that biome's flat water level,
## a translucent quad is laid at the water level (terrain pokes through at the shoreline). Reuses the
## SAME margin height grid the ground mesh was built from (grid index 1 = chunk vertex 0), and only
## pure per-position biome lookups, so it is worker-safe and water heights match across chunk seams.
func _compute_water_arrays(heights: PackedFloat32Array, grid_side: int, spacing: float,
		origin_x: float, origin_z: float, res: int) -> Dictionary:
	# The island's ocean is drawn by a single OceanRenderer plane (camera-following, terrain-occluded —
	# no per-cell stair-step / air-pocket artefacts), so chunks build NO water mesh there. The infinite
	# biome map keeps the per-chunk mesh below for its varied inland lakes/ponds/bog (P5 smooth shore).
	if _island_mode:
		return {"arrays": [], "falls": []}
	var g: TerrainGenProfile = BiomeMap.gen_profile()
	var fall_density: float = g.waterfall_density_for(BiomeMap.quality())
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any: bool = false
	var falls: Array = []
	for iz in range(res):
		for ix in range(res):
			var cx: float = origin_x + (float(ix) + 0.5) * spacing
			var cz: float = origin_z + (float(iz) + 0.5) * spacing
			# Blended water surface: feathers across biome borders (no per-biome snap) and reads
			# NO_WATER away from water. The SAME pure function the swim query reads, so swimming
			# lines up with the drawn mesh. Already height-preset scaled.
			var wl: float = BiomeMap.water_level_at(_seed, cx, cz)
			if not WaterSurface.has_water(wl):
				continue
			var gx: int = ix + 1
			var gz: int = iz + 1
			var h00: float = heights[gz * grid_side + gx]
			var h10: float = heights[gz * grid_side + gx + 1]
			var h01: float = heights[(gz + 1) * grid_side + gx]
			var h11: float = heights[(gz + 1) * grid_side + gx + 1]
			var lo: float = minf(minf(h00, h10), minf(h01, h11))
			var hi: float = maxf(maxf(h00, h10), maxf(h01, h11))
			# Per-corner submersion → a per-vertex alpha that fades the surface out AT the waterline.
			# This feathers the shoreline so the water boundary follows the terrain crossing within the
			# cell (no hard cell-edge step, no shore gap) instead of the old all-or-nothing min-depth skip.
			var fade: float = maxf(g.shore_fade_depth, 0.01)
			var a00: float = clampf((wl - h00) / fade, 0.0, 1.0)
			var a10: float = clampf((wl - h10) / fade, 0.0, 1.0)
			var a01: float = clampf((wl - h01) / fade, 0.0, 1.0)
			var a11: float = clampf((wl - h11) / fade, 0.0, 1.0)
			# A fully dry cell (every corner at/above the water line) carries no water.
			if a00 <= 0.0 and a10 <= 0.0 and a01 <= 0.0 and a11 <= 0.0:
				continue
			var span: float = hi - lo
			# A steep flooded quad is a vertical drop, not a flat pond: emit a waterfall feature
			# (deterministic, density-gated) and DON'T lay flat water on the cliff face (the guard).
			if span > g.waterfall_min_drop and span > g.waterfall_slope * spacing:
				if fall_density > 0.0 and _hash01(int(floor(cx)), int(floor(cz)), 90111) < fall_density:
					falls.append({
						"x": cx, "z": cz, "top": wl, "bottom": lo, "width": spacing,
						"color": BiomeData.water_color(BiomeMap.biome_at(_seed, cx, cz)),
					})
				continue
			any = true
			var color: Color = BiomeData.water_color(BiomeMap.biome_at(_seed, cx, cz))
			var x0: float = origin_x + float(ix) * spacing
			var z0: float = origin_z + float(iz) * spacing
			var x1: float = x0 + spacing
			var z1: float = z0 + spacing
			var a: Vector3 = Vector3(x0, wl, z0)
			var b: Vector3 = Vector3(x1, wl, z0)
			var c: Vector3 = Vector3(x0, wl, z1)
			var d: Vector3 = Vector3(x1, wl, z1)
			# Per-vertex colour: the biome water tint, its opacity scaled by that corner's shore fade.
			var ca: Color = Color(color.r, color.g, color.b, color.a * a00)   # corner (x0, z0)
			var cb: Color = Color(color.r, color.g, color.b, color.a * a10)   # corner (x1, z0)
			var cc: Color = Color(color.r, color.g, color.b, color.a * a01)   # corner (x0, z1)
			var cd: Color = Color(color.r, color.g, color.b, color.a * a11)   # corner (x1, z1)
			# Two clockwise-wound triangles per quad (matches the ground winding). set_color /
			# set_normal apply to the NEXT vertex, so they're set before each add_vertex.
			var verts: Array = [[a, ca], [b, cb], [d, cd], [a, ca], [d, cd], [c, cc]]
			for vc: Array in verts:
				st.set_color(vc[1])
				st.set_normal(Vector3.UP)
				st.add_vertex(vc[0])
	return {
		"arrays": st.commit_to_arrays() if any else [],
		"falls": falls,
	}


## Slope rock + altitude snow + road dirt over the blended biome colour — the same
## treatment the finite map paints, driven by pure world-position inputs.
func _treated_color(base: Color, height: float, normal: Vector3, x: float, z: float) -> Color:
	var c: Color = base
	var slope: float = 1.0 - normal.y
	if slope > 0.18:
		c = c.lerp(ROCK_COLOR, clampf((slope - 0.18) / 0.2, 0.0, 1.0) * 0.8)
	# No alpine snow on the tropical island — its volcano summit would otherwise read as a snowcap.
	if not _island_mode and height > SNOW_START:
		c = c.lerp(SNOW_COLOR, clampf((height - SNOW_START) / SNOW_SPAN, 0.0, 1.0))
	var path: float = RoadNetwork.path_mask_at(_seed, x, z)
	if path > 0.0:
		c = c.lerp(PATH_COLOR, path * PATH_PAINT_STRENGTH)
	return c


## Deterministic [0,1) hash of a quantised world cell + salt — used to thin waterfall spawns.
static func _hash01(ix: int, iz: int, salt: int) -> float:
	var h: int = (ix * 73856093) ^ (iz * 19349663) ^ (salt * 83492791)
	return float(h & 0x3fffffff) / float(0x40000000)
