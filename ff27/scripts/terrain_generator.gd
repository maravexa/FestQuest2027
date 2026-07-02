## TerrainGenerator — generates the FF27 overworld terrain mesh at runtime.
## Replaces the old flat plane with a 3×3 zone grid featuring elevation and vertex colors.
## Uses bilinear interpolation between cell-center elevations for smooth slopes.
## Also creates invisible boundary walls at all four world edges.
class_name TerrainGenerator
extends Node3D

## Full ground-plane extent on each axis for the festival default, derived from ZoneData so a
## single WORLD_SCALE controls both the terrain mesh and the cell layout placed on it.
const DEFAULT_WORLD_SIZE: float = ZoneData.BASE_WORLD_SIZE * ZoneData.WORLD_SCALE

## The LIVE world extent of the map currently loaded. Defaults to DEFAULT_WORLD_SIZE; MapRouter
## overrides it per-map before the map's scene enters the tree (the generated island map renders
## into a world several times larger so it reads as a genuinely big island rather than a tall
## spike — see IslandMapGenerator.ISLAND_WORLD_MULT). A static var, not a const, so a single
## value follows the one active overworld map; every consumer reads TerrainGenerator.WORLD_SIZE
## exactly as before and now picks up the active map's size.
static var WORLD_SIZE: float = DEFAULT_WORLD_SIZE

## Number of quad subdivisions per axis. This is no longer a fixed constant: it is derived from
## WORLD_SIZE and the player's Terrain Density video setting so the mesh actually scales with the
## world (a fixed 48 over a WORLD_SCALE-stretched 1200-unit world left 25 units between vertices,
## which read as obviously low-poly under the flat toon shading). TERRAIN_SPACING is the target
## world-units between vertices for each density tier (Conservative / Balanced / High); the result
## is clamped to [MIN_RES, MAX_RES] to keep the single ground mesh inside the integrated-GPU
## triangle budget (MAX_RES 320 → ~205k tris worst case). The underlying surface is still a
## bilinear blend of the 3×3 cell elevations, so it stays smooth at any tier.
const TERRAIN_SPACING: Array[float] = [8.0, 6.0, 4.0]  # indexed by VideoSettings.terrain_density()
const MIN_RES: int = 48
const MAX_RES: int = 320
## Live subdivision count, set from the density tier at (re)generation time. Index math throughout
## this file uses (verts_per_side = _resolution + 1); never assume a fixed value.
var _resolution: int = MIN_RES

## Quad subdivisions for `tier` (0 = Conservative, 1 = Balanced, 2 = High), derived from WORLD_SIZE
## and TERRAIN_SPACING. Static so map_generator can size the BuildLayout arrays it bakes without a
## live TerrainGenerator instance — it must agree with the value an instance computes for the same
## tier, so both go through here.
static func resolution_for_density(tier: int) -> int:
	var spacing: float = TERRAIN_SPACING[clampi(tier, 0, TERRAIN_SPACING.size() - 1)]
	return clampi(int(round(WORLD_SIZE / spacing)), MIN_RES, MAX_RES)

## The subdivision count for the player's current Terrain Density setting.
static func current_resolution() -> int:
	return resolution_for_density(VideoSettings.terrain_density())

## Elevation and color grids indexed [t_idx][s_idx], populated from ZoneData at startup.
## t_idx 0 = north (row 3), t_idx 1 = mid (row 2), t_idx 2 = south (row 1).
## s_idx 0 = west (col 3, small x), s_idx 1 = center (col 2), s_idx 2 = east (col 1, large x).
var _elev_grid: Array = []
var _color_grid: Array = []
## World-space distance between adjacent cell centers, derived from ZoneData.
var _cell_spacing: float = 0.0

## Runtime sculpting state. _base_positions / _base_colors hold the undeformed
## surface (vertices in row-major order: index = z_idx * (_resolution+1) + x_idx);
## _height_offsets stores the per-vertex Y delta applied by the build-mode sculpt
## tool. The visual mesh and its trimesh collision are both rebuilt from
## base + offsets on every edit, so collision never drifts from what is drawn.
const SCULPT_OFFSET_LIMIT: float = 300.0  # clamp on per-vertex deformation (world units)
var _mesh_instance: MeshInstance3D = null
var _col_shape: CollisionShape3D = null
var _base_positions: PackedVector3Array = PackedVector3Array()
var _base_colors: PackedColorArray = PackedColorArray()
var _height_offsets: PackedFloat32Array = PackedFloat32Array()
## Live per-vertex colours drawn by the mesh. Starts as a copy of _base_colors (the
## procedural zone blend) and is mutated by the build-mode ground-paint tool. Persisted
## independently of the sculpt height offsets through the build-layout pipeline.
var _vertex_colors: PackedColorArray = PackedColorArray()

## Per-vertex vegetation mask (0 = no vegetation, 1 = full coverage). _base_veg_mask is the
## zone-inherited default (1 where the owning territory has a vegetation table, 0 in the
## built-up zones); _veg_mask is the live mask the build-mode Vegetation painter edits.
## WorldBuilder reads this (sample_vegetation) to decide where to scatter trees/bushes/rocks,
## so the mask is the single definition of where vegetation may grow. Persisted independently
## of the colour/height edits through the build-layout pipeline.
var _base_veg_mask: PackedFloat32Array = PackedFloat32Array()
var _veg_mask: PackedFloat32Array = PackedFloat32Array()
## Translucent green overlay visualising the vegetation mask while the painter is active.
## Mirrors the terrain surface with per-vertex alpha = mask; hidden unless the build-mode
## Vegetation tool toggles it on. Rebuilt whenever the mask changes.
var _veg_overlay: MeshInstance3D = null
var _veg_overlay_material: StandardMaterial3D = null

## Per-vertex path mask (0 = no path NPCs, 1 = full coverage), mirroring the vegetation mask but
## driving the build-mode Path painter. WorldBuilder reads this (sample_path) to decide where to
## scatter "path table" NPCs — villagers that may appear on ANY painted path, regardless of which
## zone the path runs through. Unlike the vegetation mask there is no zone-inherited default: paths
## are wholly painter-driven, so _base_path_mask is all zero and nothing spawns until the player
## paints a path. Persisted independently of the colour/height/vegetation edits through the
## build-layout pipeline.
var _base_path_mask: PackedFloat32Array = PackedFloat32Array()
var _path_mask: PackedFloat32Array = PackedFloat32Array()
## Translucent tan overlay visualising the path mask while the Path painter is active. Mirrors the
## vegetation overlay but tinted to read as a dirt path; hidden unless the painter toggles it on.
var _path_overlay: MeshInstance3D = null
var _path_overlay_material: StandardMaterial3D = null

## Per-vertex territory override mask painted by the build-mode Zone painter: a
## ZoneData.Territory id where painted, -1 where the vertex inherits its territory from
## the 3×3 cell grid. Categorical (ids don't blend), so the brush hard-sets values with
## no falloff and sampling reads the NEAREST vertex. ZoneData.territory_at consults this
## first — fog and the vegetation scatter follow painted borders, while cell identity
## (gates, connections, progression) stays grid-based. Persisted through the
## build-layout pipeline like the other masks.
var _territory_mask: PackedInt32Array = PackedInt32Array()
## Overlay visualising the painted territories (each in its territory colour) while the
## Zone painter is active. Mirrors the vegetation overlay's lifecycle.
var _territory_overlay: MeshInstance3D = null
var _territory_overlay_material: StandardMaterial3D = null

## When false the perimeter boundary walls are skipped. The island map sets this (in its scene) so
## it opens onto the endless ocean instead of being boxed in — the player can swim or sail off the
## mesh edge and the water surface still holds them afloat (it extends past the mesh, clamped to the
## deep edge). Every other finite map leaves this true and stays enclosed.
@export var enclose_world: bool = true

## Async build state. The heavy build — the (res+1)² base arrays, the surface mesh, and the
## trimesh collision cook — runs on JobSystem's STREAMING lane as a pure TerrainComputeJob
## snapshot, so a map load never freezes the loading veil's spinner. terrain_built fires (and
## _terrain_built flips) once the initial build lands and every height/mask query is valid;
## WorldBuilder and the build-layout restore await it. Post-build surface cooks (sculpt,
## paint, restored layouts) also run off-thread and COALESCE: edits during an in-flight cook
## set _surface_dirty and one follow-up cook picks them all up. get_height_at reads the
## arrays directly, so gameplay stays exact while the drawn mesh trails an edit by one job.
signal terrain_built
var _terrain_built: bool = false
var _surface_dirty: bool = false
var _surface_job_inflight: bool = false
## Resident main-thread snapshot the _sample_elevation/_sample_color delegates read — the
## same class the off-thread build runs, so the two can never drift apart.
var _sampler: TerrainComputeJob = null

## Strong references to the compute jobs currently submitted to JobSystem. A Godot Callable
## created from `object.method` stores the object by ID only — it does NOT keep a RefCounted
## alive — so a compute job whose sole referent is its submitted Callable is freed the moment
## the submitting frame returns. The worker then finds compute.is_valid() == false, hands back
## null, and _on_terrain_computed(null) trips a Nil→Dictionary error. Holding the job here
## keeps it alive until its finalizer runs. At most one of each is in flight (the initial build
## fires once; surface cooks coalesce behind _surface_job_inflight).
var _build_job: TerrainComputeJob = null
var _surface_job: TerrainComputeJob = null

func _ready() -> void:
	# Joined so MapContext can resolve the active map's terrain regardless of nesting.
	add_to_group("terrain")
	_build_zone_grids()
	_resolution = TerrainGenerator.current_resolution()
	_sampler = _make_compute_job()
	_create_terrain_nodes()
	_add_boundary_walls()
	# Live re-tessellation when the player changes the Terrain Density video setting.
	VideoSettings.changed.connect(_on_video_setting_changed)
	# The expensive build runs off the main thread so the loading veil's spinner keeps
	# animating. MapRouter holds the veil on is_surface_current(); WorldBuilder and the
	# build-layout restore await terrain_built before reading heights or masks. The compute
	# is a self-contained snapshot, so no _exit_tree cancel is needed — JobSystem skips the
	# callback if a map swap frees this node mid-compute. Held in _build_job so the Callable's
	# target survives until the worker runs it (see the field's note).
	_build_job = _make_compute_job()
	JobSystem.submit_streaming(_build_job.compute_full, _on_terrain_computed, -1.0)

## True once the initial async build has landed — heights, masks, and the editable layers are
## all valid from this point on. Consumers that need the real ground (WorldBuilder's content
## seating, the build-layout restore) gate on this or await terrain_built.
func is_terrain_built() -> bool:
	return _terrain_built

## True when the drawn mesh + collision match the current edit state — built, no cook in
## flight, nothing dirty. MapRouter holds the loading veil on this so a map never reveals
## with its terrain mid-cook (e.g. a saved sculpt restored right after the initial build).
func is_surface_current() -> bool:
	return _terrain_built and not _surface_job_inflight and not _surface_dirty

## Snapshots everything the pure compute reads — the interpolation grids and the per-cell
## layout data behind ZoneData's MapContext-backed accessors — on the main thread. The
## snapshot is what makes the job thread-safe: the worker never touches this node, ZoneData's
## active-map accessors, or any autoload.
func _make_compute_job() -> TerrainComputeJob:
	var job := TerrainComputeJob.new()
	job.resolution = _resolution
	job.world_size = WORLD_SIZE
	job.elev_grid = _elev_grid.duplicate(true)
	job.color_grid = _color_grid.duplicate(true)
	job.cell_spacing = _cell_spacing
	var cell_table: Dictionary = ZoneData.cells()
	var veg_tables: Dictionary = ZoneData.vegetation_tables()
	for cell_id: int in cell_table.keys():
		var cell: Dictionary = cell_table[cell_id]
		job.cell_cols[cell_id] = int(cell.grid_col)
		job.cell_rows[cell_id] = int(cell.grid_row)
		job.cell_centers[cell_id] = ZoneData.get_cell_center(cell_id)
		var table: Array = veg_tables.get(cell.territory, [])
		job.veg_defaults[cell_id] = 1.0 if not table.is_empty() else 0.0
	return job

## Main-thread finalizer for the initial off-thread build: adopts the computed base arrays,
## derives the editable layers, applies the cooked surface, and announces readiness. Runs
## from JobSystem.pump(); JobSystem skips it if a map swap freed this node mid-compute.
func _on_terrain_computed(result: Dictionary) -> void:
	# The initial build has landed (or the node is being torn down); either way the compute job
	# is done, so drop our strong reference to it.
	_build_job = null
	if not is_inside_tree():
		return
	_adopt_base_arrays(result[&"positions"], result[&"colors"], result[&"veg"])
	_apply_surface(result)
	_terrain_built = true
	terrain_built.emit()
	# An edit that slipped in pre-build (it could only mark the surface dirty) cooks now.
	if _surface_dirty:
		_submit_surface_job()

## Populates _elev_grid, _color_grid, and _cell_spacing from ZoneData cell definitions.
## Mapping: t_idx = 3 - grid_row, s_idx = 3 - grid_col.
func _build_zone_grids() -> void:
	_elev_grid = [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]
	_color_grid = [[Color(), Color(), Color()], [Color(), Color(), Color()], [Color(), Color(), Color()]]

	for cell_id: int in ZoneData.cells().keys():
		var center: Vector3 = ZoneData.get_cell_center(cell_id)
		var cell: Dictionary = ZoneData.cells()[cell_id]
		# t_idx: grid_row 3 (north) → 0, grid_row 2 (mid) → 1, grid_row 1 (south) → 2.
		var t_idx: int = 3 - cell.grid_row
		# s_idx: grid_col 3 (west, small x) → 0, col 2 → 1, grid_col 1 (east, large x) → 2.
		var s_idx: int = 3 - cell.grid_col
		_elev_grid[t_idx][s_idx] = center.y
		_color_grid[t_idx][s_idx] = cell.color

	# Derive spacing from adjacent cell centers in the same row.
	# Cell 9 (col 3, west) and cell 8 (col 2, center) share row 3; one column step apart.
	_cell_spacing = ZoneData.get_cell_center(8).x - ZoneData.get_cell_center(9).x

## Creates the node shells the async build fills in — the mesh instance, the static body +
## collision shape, and the (hidden, geometry-less) overlays. Cheap by design: everything
## expensive happens in the TerrainComputeJob.
func _create_terrain_nodes() -> void:
	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "TerrainMesh"
	_mesh_instance.add_to_group(ProfilerGroups.TERRAIN)
	add_child(_mesh_instance)

	var static_body := StaticBody3D.new()
	static_body.name = "TerrainBody"
	add_child(static_body)

	_col_shape = CollisionShape3D.new()
	static_body.add_child(_col_shape)

	_build_veg_overlay()
	_build_path_overlay()
	_build_territory_overlay()

## (Re)builds the per-vertex base arrays (undeformed positions, procedural colours, the
## zone-inherited vegetation default) and resets the editable masks to their baselines, all sized
## (_resolution + 1)². Synchronous — this is the live density-change path, where the player is
## mid-game and expects the retessellation now; the initial build computes the same arrays
## off-thread via TerrainComputeJob.compute_full and adopts them in _on_terrain_computed.
func _rebuild_base_arrays() -> void:
	var base: Dictionary = _make_compute_job().compute_base()
	_adopt_base_arrays(base[&"positions"], base[&"colors"], base[&"veg"])

## Adopts freshly computed base arrays (from the initial async build or a synchronous
## re-tessellation) and resets the editable layers to their baselines.
func _adopt_base_arrays(positions: PackedVector3Array, colors: PackedColorArray, veg: PackedFloat32Array) -> void:
	# The undeformed surface, cached so the sculpt tool can rebuild from a stable base.
	# Row-major order: index = z_idx * (_resolution+1) + x_idx; z_idx=0 → north edge (z=0).
	_base_positions = positions
	_base_colors = colors
	# The zone-inherited default: natural biomes vegetated out of the box, built-up zones bare.
	_base_veg_mask = veg

	_height_offsets = PackedFloat32Array()
	_height_offsets.resize(_base_positions.size())
	_height_offsets.fill(0.0)

	# Painting starts from the procedural colours; the paint tool mutates this copy.
	_vertex_colors = _base_colors.duplicate()
	# The vegetation painter starts from the zone-inherited default mask.
	_veg_mask = _base_veg_mask.duplicate()
	# The path painter starts from an empty mask — paths are entirely painter-driven, so (unlike
	# vegetation) nothing is path-marked until the player paints it.
	_base_path_mask = PackedFloat32Array()
	_base_path_mask.resize(_base_positions.size())
	_base_path_mask.fill(0.0)
	_path_mask = _base_path_mask.duplicate()
	# The zone painter starts with every vertex inheriting its territory from the cell grid.
	_territory_mask = PackedInt32Array()
	_territory_mask.resize(_base_positions.size())
	_territory_mask.fill(-1)

## Re-tessellates the terrain when the Terrain Density video setting changes. The editable layers
## (sculpt offsets, painted colours, vegetation/path/territory masks) are resampled from the old
## grid onto the new one so a density change keeps the hand-edited world rather than wiping it.
func _on_video_setting_changed(key: StringName) -> void:
	if key != &"terrain_density" and key != &"":
		return
	var new_res: int = TerrainGenerator.current_resolution()
	if new_res == _resolution or _base_positions.is_empty():
		return
	var old_res: int = _resolution
	# Snapshot the editable layers, and whether each was actually edited, before _rebuild_base_arrays
	# resets them. Only edited layers are resampled across; untouched layers keep the freshly computed
	# new-resolution baseline (which is the exact procedural value, not a resample of a resample).
	var old_offsets: PackedFloat32Array = _height_offsets
	var old_colors: PackedColorArray = _vertex_colors
	var old_veg: PackedFloat32Array = _veg_mask
	var old_path: PackedFloat32Array = _path_mask
	var old_terr: PackedInt32Array = _territory_mask
	var had_sculpt: bool = has_sculpt_edits()
	var had_paint: bool = has_paint_edits()
	var had_veg: bool = has_vegetation_edits()
	var had_path: bool = has_path_edits()
	var had_terr: bool = has_territory_edits()

	_resolution = new_res
	_rebuild_base_arrays()

	# Carry edited layers across onto the new grid (bilinear for continuous data, nearest for the
	# categorical territory ids).
	if had_sculpt:
		_height_offsets = _resample_floats(old_offsets, old_res, new_res)
	if had_paint:
		_vertex_colors = _resample_colors(old_colors, old_res, new_res)
	if had_veg:
		_veg_mask = _resample_floats(old_veg, old_res, new_res)
	if had_path:
		_path_mask = _resample_floats(old_path, old_res, new_res)
	if had_terr:
		_territory_mask = _resample_ints(old_terr, old_res, new_res)

	_rebuild_surface()
	_rebuild_veg_overlay()
	_rebuild_path_overlay()
	_rebuild_territory_overlay()

## Requests a rebuild of the visual mesh + trimesh collision from _base_positions plus the
## current _height_offsets/_vertex_colors. The cook runs on JobSystem's STREAMING lane and
## COALESCES: edits landing while a cook is in flight mark the surface dirty and a single
## follow-up cook picks them all up when the current one lands. Height queries
## (get_height_at) read the arrays directly, so gameplay, anchoring, and collision-relevant
## logic stay exact while the drawn mesh trails an edit by one job's latency. Before the
## initial build lands this only marks the surface dirty — _on_terrain_computed folds the
## pending edit into a follow-up cook.
func _rebuild_surface() -> void:
	if not _terrain_built or _surface_job_inflight:
		_surface_dirty = true
		return
	_submit_surface_job()

## Submits one off-thread surface cook from the CURRENT edit state. The arrays are
## duplicated at submit time — the worker reads its private copies while the main thread
## keeps mutating the live ones (brush strokes between submit and completion).
func _submit_surface_job() -> void:
	_surface_dirty = false
	_surface_job_inflight = true
	# Held in _surface_job so the Callable's target isn't freed before the worker runs it (see
	# the field's note). Only one cook is ever in flight — coalesced behind _surface_job_inflight.
	_surface_job = TerrainComputeJob.new()
	_surface_job.resolution = _resolution
	_surface_job.positions = _base_positions.duplicate()
	_surface_job.colors = _vertex_colors.duplicate()
	_surface_job.offsets = _height_offsets.duplicate()
	JobSystem.submit_streaming(_surface_job.compute_surface, _on_surface_cooked, -1.0)

## Main-thread finalizer for a post-build surface cook. Applies the cooked surface, then
## immediately re-cooks if edits arrived while this one was in flight.
func _on_surface_cooked(result: Dictionary) -> void:
	_surface_job_inflight = false
	# The cook is done; drop our strong reference (a re-cook below allocates a fresh job).
	_surface_job = null
	if not is_inside_tree():
		return
	_apply_surface(result)
	if _surface_dirty:
		_submit_surface_job()

## Assembles the rendered mesh + collision from a cook result — the cheap main-thread half
## of a surface rebuild (one mesh upload + one shape assignment). Both come from the same
## vertex data inside the compute, so drawn mesh and collision can never drift apart.
func _apply_surface(result: Dictionary) -> void:
	var array_mesh := ArrayMesh.new()
	array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, result[&"mesh_arrays"])
	array_mesh.surface_set_material(0, preload("res://ff27/materials/toon_terrain.tres"))
	_mesh_instance.mesh = array_mesh
	_col_shape.shape = result[&"shape"]

## Returns bilinearly interpolated elevation for world position (x, z). Delegates to the
## resident TerrainComputeJob snapshot — the same implementation the off-thread build runs.
func _sample_elevation(x: float, z: float) -> float:
	return _sampler.sample_elevation(x, z)

## Returns bilinearly interpolated vertex color for world position (x, z).
## Smooth transitions across cell boundaries are a side-effect of bilinear blending.
func _sample_color(x: float, z: float) -> Color:
	return _sampler.sample_color(x, z)

## Adds four invisible StaticBody3D walls at the world perimeter.
## Each wall spans from below the lowest cell to above the tallest peak (plus
## player headroom), so the now HEIGHT_SCALE-exaggerated terrain stays enclosed.
func _add_boundary_walls() -> void:
	if not enclose_world:
		return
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

# ── Runtime sculpting ──────────────────────────────────────────────────────────

## Deforms the terrain around world position `center` within `radius` (world units),
## adding `delta_height` at the brush centre and easing smoothly to zero at the rim.
## Positive raises the ground, negative carves it down. Rebuilds mesh + collision.
func sculpt(center: Vector3, radius: float, delta_height: float) -> void:
	if radius <= 0.0 or _base_positions.is_empty():
		return
	var changed: bool = false
	for i in range(_base_positions.size()):
		var base: Vector3 = _base_positions[i]
		var dx: float = base.x - center.x
		var dz: float = base.z - center.z
		var dist: float = sqrt(dx * dx + dz * dz)
		if dist > radius:
			continue
		# Smoothstep falloff: full strength at the centre, easing to nothing at the rim.
		var t: float = 1.0 - dist / radius
		var falloff: float = t * t * (3.0 - 2.0 * t)
		var updated: float = clampf(
			_height_offsets[i] + delta_height * falloff,
			-SCULPT_OFFSET_LIMIT, SCULPT_OFFSET_LIMIT
		)
		if updated != _height_offsets[i]:
			_height_offsets[i] = updated
			changed = true
	if changed:
		_rebuild_surface()

## Flattens (normalizes) the terrain toward `target_y` inside a square footprint of
## half-width `half_extent` (world units) centred on `center`. Every vertex inside the
## square eases toward the target height by `strength` (0–1, a per-call lerp factor),
## so repeated calls converge the patch to a flat plane at `target_y`. Rebuilds mesh +
## collision. Unlike sculpt() this uses a hard square (not a round falloff) so the
## levelled area reads as a clean flat pad.
func flatten(center: Vector3, half_extent: float, target_y: float, strength: float) -> void:
	if half_extent <= 0.0 or _base_positions.is_empty():
		return
	var s: float = clampf(strength, 0.0, 1.0)
	if s <= 0.0:
		return
	var changed: bool = false
	for i in range(_base_positions.size()):
		var base: Vector3 = _base_positions[i]
		if absf(base.x - center.x) > half_extent or absf(base.z - center.z) > half_extent:
			continue
		# Work in offset space: the offset that lands this vertex exactly on target_y.
		var desired: float = clampf(target_y - base.y, -SCULPT_OFFSET_LIMIT, SCULPT_OFFSET_LIMIT)
		var updated: float = lerpf(_height_offsets[i], desired, s)
		if updated != _height_offsets[i]:
			_height_offsets[i] = updated
			changed = true
	if changed:
		_rebuild_surface()

## Smooths the terrain around world position `center` within `radius` (world units): each
## in-range vertex's deformed height eases toward the average of its 4 grid neighbours'
## deformed heights by `strength` (0–1, a per-call lerp factor), scaled by the brush's
## smoothstep falloff — so a held brush melts sharp sculpt edges into rounded slopes.
## Works in offset space (clamped like sculpt) and rebuilds mesh + collision.
func smooth(center: Vector3, radius: float, strength: float) -> void:
	if radius <= 0.0 or _base_positions.is_empty():
		return
	var s: float = clampf(strength, 0.0, 1.0)
	if s <= 0.0:
		return
	var verts_per_side: int = _resolution + 1
	# Snapshot the current deformed heights so every vertex reads stable neighbours.
	var deformed: PackedFloat32Array = PackedFloat32Array()
	deformed.resize(_base_positions.size())
	for i in range(_base_positions.size()):
		deformed[i] = _base_positions[i].y + _height_offsets[i]
	var changed: bool = false
	for z_idx in range(verts_per_side):
		for x_idx in range(verts_per_side):
			var i: int = z_idx * verts_per_side + x_idx
			var base: Vector3 = _base_positions[i]
			var dx: float = base.x - center.x
			var dz: float = base.z - center.z
			var dist: float = sqrt(dx * dx + dz * dz)
			if dist > radius:
				continue
			var sum: float = 0.0
			var count: int = 0
			if x_idx > 0:
				sum += deformed[i - 1]
				count += 1
			if x_idx < verts_per_side - 1:
				sum += deformed[i + 1]
				count += 1
			if z_idx > 0:
				sum += deformed[i - verts_per_side]
				count += 1
			if z_idx < verts_per_side - 1:
				sum += deformed[i + verts_per_side]
				count += 1
			if count == 0:
				continue
			var t: float = 1.0 - dist / radius
			var falloff: float = t * t * (3.0 - 2.0 * t)
			var desired: float = clampf(sum / float(count) - base.y, -SCULPT_OFFSET_LIMIT, SCULPT_OFFSET_LIMIT)
			var updated: float = lerpf(_height_offsets[i], desired, s * falloff)
			if updated != _height_offsets[i]:
				_height_offsets[i] = updated
				changed = true
	if changed:
		_rebuild_surface()

## The live painted colour at the vertex nearest world (x, z) — what the build-mode
## eyedropper samples into its custom swatch.
func sample_color_at(x: float, z: float) -> Color:
	if _vertex_colors.is_empty():
		return Color.WHITE
	var verts_per_side: int = _resolution + 1
	var cell: float = WORLD_SIZE / float(_resolution)
	var xi: int = clampi(int(round(x / cell)), 0, _resolution)
	var zi: int = clampi(int(round(-z / cell)), 0, _resolution)
	return _vertex_colors[zi * verts_per_side + xi]

## Brushes `color` onto the terrain's vertex colours around world position `center`
## within `radius` (world units). `strength` is a 0–1 per-call blend weight; combined
## with a smoothstep falloff (full at the centre, easing to nothing at the rim) each
## in-range vertex eases toward `color`, so a held brush converges the patch to the
## swatch colour. Only mutates colour — height is untouched — and rebuilds the surface.
func paint(center: Vector3, radius: float, color: Color, strength: float) -> void:
	if radius <= 0.0 or _base_positions.is_empty():
		return
	var s: float = clampf(strength, 0.0, 1.0)
	if s <= 0.0:
		return
	var changed: bool = false
	for i in range(_base_positions.size()):
		var base: Vector3 = _base_positions[i]
		var dx: float = base.x - center.x
		var dz: float = base.z - center.z
		var dist: float = sqrt(dx * dx + dz * dz)
		if dist > radius:
			continue
		var t: float = 1.0 - dist / radius
		var falloff: float = t * t * (3.0 - 2.0 * t)
		var blended: Color = _vertex_colors[i].lerp(color, s * falloff)
		if not blended.is_equal_approx(_vertex_colors[i]):
			_vertex_colors[i] = blended
			changed = true
	if changed:
		_rebuild_surface()

# ── Vegetation mask ──────────────────────────────────────────────────────────────

## Brushes the vegetation coverage `value` (0 = clear, 1 = plant) onto the mask around world
## position `center` within `radius` (world units). `strength` is a 0–1 per-call blend weight;
## combined with a smoothstep falloff (full at the centre, easing to nothing at the rim) each
## in-range vertex eases toward `value`, so a held brush converges the patch. Rebuilds the
## overlay (the live visual feedback) but not the terrain surface — the mask is metadata for
## WorldBuilder, not part of the drawn ground.
func paint_vegetation(center: Vector3, radius: float, value: float, strength: float) -> void:
	if radius <= 0.0 or _base_positions.is_empty():
		return
	var s: float = clampf(strength, 0.0, 1.0)
	if s <= 0.0:
		return
	var target: float = clampf(value, 0.0, 1.0)
	var changed: bool = false
	for i in range(_base_positions.size()):
		var base: Vector3 = _base_positions[i]
		var dx: float = base.x - center.x
		var dz: float = base.z - center.z
		var dist: float = sqrt(dx * dx + dz * dz)
		if dist > radius:
			continue
		var t: float = 1.0 - dist / radius
		var falloff: float = t * t * (3.0 - 2.0 * t)
		var blended: float = lerpf(_veg_mask[i], target, s * falloff)
		if not is_equal_approx(blended, _veg_mask[i]):
			_veg_mask[i] = blended
			changed = true
	if changed:
		_rebuild_veg_overlay()

## Bilinearly samples the vegetation mask (0–1) at world position (x, z), mirroring
## get_height_at's grid lookup. WorldBuilder uses this to decide where to scatter vegetation.
func sample_vegetation(x: float, z: float) -> float:
	if _veg_mask.is_empty():
		return 0.0
	var verts_per_side: int = _resolution + 1
	var cell: float = WORLD_SIZE / float(_resolution)
	var fx: float = clampf(x / cell, 0.0, float(_resolution))
	var fz: float = clampf(-z / cell, 0.0, float(_resolution))
	var x0: int = int(floor(fx))
	var z0: int = int(floor(fz))
	var x1: int = mini(x0 + 1, _resolution)
	var z1: int = mini(z0 + 1, _resolution)
	var tx: float = fx - float(x0)
	var tz: float = fz - float(z0)
	var m00: float = _veg_mask[z0 * verts_per_side + x0]
	var m10: float = _veg_mask[z0 * verts_per_side + x1]
	var m01: float = _veg_mask[z1 * verts_per_side + x0]
	var m11: float = _veg_mask[z1 * verts_per_side + x1]
	return lerpf(lerpf(m00, m10, tx), lerpf(m01, m11, tx), tz)

## True when the vegetation mask has been edited away from its zone-inherited default.
## Lets the save pipeline skip writing an unchanged mask.
func has_vegetation_edits() -> bool:
	for i in range(_veg_mask.size()):
		if not is_equal_approx(_veg_mask[i], _base_veg_mask[i]):
			return true
	return false

## Returns a copy of the live vegetation mask for persistence.
func get_vegetation_mask() -> PackedFloat32Array:
	return _veg_mask.duplicate()

## Restores a previously saved vegetation mask and rebuilds the overlay. Data authored at a
## different resolution (e.g. a layout saved under another density tier) is resampled onto the
## current grid; only malformed data is dropped with a warning.
func apply_vegetation_mask(mask: PackedFloat32Array, resolution: int) -> void:
	if _base_positions.is_empty():
		return
	var adapted: PackedFloat32Array = _adapt_floats(mask, resolution, "vegetation mask")
	if adapted.is_empty():
		return
	_veg_mask = adapted
	_rebuild_veg_overlay()

## Shows or hides the vegetation mask overlay (the build-mode Vegetation painter toggles it).
## Rebuilds it on show so it hugs the current (possibly sculpted) terrain surface — the overlay
## mesh is built lazily, so this on-show rebuild is where a fresh overlay first gets geometry.
func set_vegetation_overlay_visible(visible_state: bool) -> void:
	if _veg_overlay == null:
		return
	_veg_overlay.visible = visible_state
	if visible_state:
		_rebuild_veg_overlay()

## Builds the (initially hidden) vegetation overlay mesh instance and its translucent material.
## The mesh itself is NOT built here: a full-resolution overlay pass is expensive and only matters
## once the painter shows the overlay, so geometry waits for the on-show rebuild.
func _build_veg_overlay() -> void:
	_veg_overlay_material = StandardMaterial3D.new()
	_veg_overlay_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_veg_overlay_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_veg_overlay_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_veg_overlay_material.vertex_color_use_as_albedo = true
	_veg_overlay_material.albedo_color = Color.WHITE
	_veg_overlay = MeshInstance3D.new()
	_veg_overlay.name = "VegetationOverlay"
	_veg_overlay.material_override = _veg_overlay_material
	_veg_overlay.visible = false
	add_child(_veg_overlay)

## Rebuilds the overlay mesh from the current mask: it mirrors the deformed terrain surface a
## little above it, tinting each vertex green with alpha = mask so the painted vegetation zone
## reads clearly (and fully transparent where the mask is zero). A hidden overlay skips the
## rebuild outright — the on-show rebuild in set_vegetation_overlay_visible covers any edits
## (mask paints, density changes) made while it was hidden.
func _rebuild_veg_overlay() -> void:
	if _veg_overlay == null or not _veg_overlay.visible or _base_positions.is_empty():
		return
	var verts_per_side: int = _resolution + 1
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(_base_positions.size()):
		var base: Vector3 = _base_positions[i]
		st.set_color(Color(0.2, 0.95, 0.4, _veg_mask[i] * 0.55))
		st.add_vertex(Vector3(base.x, base.y + _height_offsets[i] + 0.3, base.z))
	for z_idx in range(_resolution):
		for x_idx in range(_resolution):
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
	_veg_overlay.mesh = st.commit()

# ── Path mask ──────────────────────────────────────────────────────────────────────
#
# Mirrors the vegetation mask above, but feeds WorldBuilder's "path table" NPC scatter rather than
# its vegetation scatter. The Path painter brushes coverage onto this mask; WorldBuilder samples it
# (sample_path) and drops villagers from a single global table — so painting defines WHERE path
# NPCs may appear and the table (NPCData.path_table) defines WHO, independent of the zone.

## Brushes the path coverage `value` (0 = clear, 1 = path) onto the path mask around world position
## `center` within `radius` (world units). `strength` is a 0–1 per-call blend weight; combined with
## a smoothstep falloff (full at the centre, easing to nothing at the rim) each in-range vertex eases
## toward `value`, so a held brush converges the patch. Rebuilds the overlay (the live visual
## feedback) but not the terrain surface — the mask is metadata for WorldBuilder, not drawn ground.
func paint_path(center: Vector3, radius: float, value: float, strength: float) -> void:
	if radius <= 0.0 or _base_positions.is_empty():
		return
	var s: float = clampf(strength, 0.0, 1.0)
	if s <= 0.0:
		return
	var target: float = clampf(value, 0.0, 1.0)
	var changed: bool = false
	for i in range(_base_positions.size()):
		var base: Vector3 = _base_positions[i]
		var dx: float = base.x - center.x
		var dz: float = base.z - center.z
		var dist: float = sqrt(dx * dx + dz * dz)
		if dist > radius:
			continue
		var t: float = 1.0 - dist / radius
		var falloff: float = t * t * (3.0 - 2.0 * t)
		var blended: float = lerpf(_path_mask[i], target, s * falloff)
		if not is_equal_approx(blended, _path_mask[i]):
			_path_mask[i] = blended
			changed = true
	if changed:
		_rebuild_path_overlay()

## Bilinearly samples the path mask (0–1) at world position (x, z), mirroring sample_vegetation.
## WorldBuilder uses this to decide where to scatter path-table NPCs.
func sample_path(x: float, z: float) -> float:
	if _path_mask.is_empty():
		return 0.0
	var verts_per_side: int = _resolution + 1
	var cell: float = WORLD_SIZE / float(_resolution)
	var fx: float = clampf(x / cell, 0.0, float(_resolution))
	var fz: float = clampf(-z / cell, 0.0, float(_resolution))
	var x0: int = int(floor(fx))
	var z0: int = int(floor(fz))
	var x1: int = mini(x0 + 1, _resolution)
	var z1: int = mini(z0 + 1, _resolution)
	var tx: float = fx - float(x0)
	var tz: float = fz - float(z0)
	var m00: float = _path_mask[z0 * verts_per_side + x0]
	var m10: float = _path_mask[z0 * verts_per_side + x1]
	var m01: float = _path_mask[z1 * verts_per_side + x0]
	var m11: float = _path_mask[z1 * verts_per_side + x1]
	return lerpf(lerpf(m00, m10, tx), lerpf(m01, m11, tx), tz)

## True when the path mask has been painted away from its (empty) baseline. Lets the save pipeline
## skip writing an unedited mask.
func has_path_edits() -> bool:
	for i in range(_path_mask.size()):
		if not is_equal_approx(_path_mask[i], _base_path_mask[i]):
			return true
	return false

## Returns a copy of the live path mask for persistence.
func get_path_mask() -> PackedFloat32Array:
	return _path_mask.duplicate()

## Restores a previously saved path mask and rebuilds the overlay. Data authored at a different
## resolution is resampled onto the current grid; only malformed data is dropped with a warning.
func apply_path_mask(mask: PackedFloat32Array, resolution: int) -> void:
	if _base_positions.is_empty():
		return
	var adapted: PackedFloat32Array = _adapt_floats(mask, resolution, "path mask")
	if adapted.is_empty():
		return
	_path_mask = adapted
	_rebuild_path_overlay()

## Shows or hides the path mask overlay (the build-mode Path painter toggles it). Rebuilds it on
## show so it hugs the current (possibly sculpted) terrain surface — the overlay mesh is built
## lazily, so this on-show rebuild is where a fresh overlay first gets geometry.
func set_path_overlay_visible(visible_state: bool) -> void:
	if _path_overlay == null:
		return
	_path_overlay.visible = visible_state
	if visible_state:
		_rebuild_path_overlay()

## Builds the (initially hidden) path overlay mesh instance and its translucent material.
## Geometry waits for the on-show rebuild, mirroring the vegetation overlay.
func _build_path_overlay() -> void:
	_path_overlay_material = StandardMaterial3D.new()
	_path_overlay_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_path_overlay_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_path_overlay_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_path_overlay_material.vertex_color_use_as_albedo = true
	_path_overlay_material.albedo_color = Color.WHITE
	_path_overlay = MeshInstance3D.new()
	_path_overlay.name = "PathOverlay"
	_path_overlay.material_override = _path_overlay_material
	_path_overlay.visible = false
	add_child(_path_overlay)

## Rebuilds the overlay mesh from the current mask: it mirrors the deformed terrain surface a little
## above it, tinting each vertex tan with alpha = mask so the painted path zone reads clearly (and
## fully transparent where the mask is zero). Sits a touch higher than the vegetation overlay so the
## two don't z-fight when both happen to be visible. A hidden overlay skips the rebuild — the
## on-show rebuild covers any edits made while it was hidden.
func _rebuild_path_overlay() -> void:
	if _path_overlay == null or not _path_overlay.visible or _base_positions.is_empty():
		return
	var verts_per_side: int = _resolution + 1
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(_base_positions.size()):
		var base: Vector3 = _base_positions[i]
		st.set_color(Color(0.85, 0.7, 0.4, _path_mask[i] * 0.6))
		st.add_vertex(Vector3(base.x, base.y + _height_offsets[i] + 0.35, base.z))
	for z_idx in range(_resolution):
		for x_idx in range(_resolution):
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
	_path_overlay.mesh = st.commit()

# ── Territory mask (zone painter) ──────────────────────────────────────────────────
#
# Mirrors the vegetation / path masks above but stores a CATEGORICAL value: the
# ZoneData.Territory id each painted vertex belongs to, or -1 to inherit the 3×3 cell
# grid. Territory ids don't blend, so the brush hard-sets every in-radius vertex (no
# smoothstep falloff) and sampling reads the nearest vertex (no bilinear interpolation).
# ZoneData.territory_at consults this mask first, so painting redraws the biome borders
# that fog and the vegetation scatter follow — without touching cell-based progression.

## Paints `territory` (a ZoneData.Territory id, or -1 to clear back to the grid) onto
## every vertex within `radius` of `center`. Rebuilds the overlay, not the surface.
func paint_territory(center: Vector3, radius: float, territory: int) -> void:
	if radius <= 0.0 or _base_positions.is_empty():
		return
	var changed: bool = false
	for i in range(_base_positions.size()):
		var base: Vector3 = _base_positions[i]
		var dx: float = base.x - center.x
		var dz: float = base.z - center.z
		if dx * dx + dz * dz > radius * radius:
			continue
		if _territory_mask[i] != territory:
			_territory_mask[i] = territory
			changed = true
	if changed:
		_rebuild_territory_overlay()

## The painted territory id at world position (x, z), from the NEAREST vertex — or -1
## where the position inherits its territory from the cell grid. ZoneData.territory_at
## wraps this with the grid fallback.
func sample_territory(x: float, z: float) -> int:
	if _territory_mask.is_empty():
		return -1
	var verts_per_side: int = _resolution + 1
	var cell: float = WORLD_SIZE / float(_resolution)
	var xi: int = clampi(int(round(x / cell)), 0, _resolution)
	var zi: int = clampi(int(round(-z / cell)), 0, _resolution)
	return _territory_mask[zi * verts_per_side + xi]

## True when any vertex carries a painted territory override. Lets the save pipeline
## skip writing an untouched mask.
func has_territory_edits() -> bool:
	for v: int in _territory_mask:
		if v != -1:
			return true
	return false

## Returns a copy of the live territory mask for persistence.
func get_territory_mask() -> PackedInt32Array:
	return _territory_mask.duplicate()

## Restores a previously saved territory mask and rebuilds the overlay. Data authored at a
## different resolution is resampled (nearest-neighbour, since territory ids are categorical) onto
## the current grid; only malformed data is dropped with a warning.
func apply_territory_mask(mask: PackedInt32Array, resolution: int) -> void:
	if _base_positions.is_empty():
		return
	var adapted: PackedInt32Array = _adapt_ints(mask, resolution, "territory mask")
	if adapted.is_empty():
		return
	_territory_mask = adapted
	_rebuild_territory_overlay()

## Shows or hides the territory overlay (the build-mode Zone painter toggles it).
## Rebuilds it on show so it hugs the current (possibly sculpted) terrain surface — the overlay
## mesh is built lazily, so this on-show rebuild is where a fresh overlay first gets geometry.
func set_territory_overlay_visible(visible_state: bool) -> void:
	if _territory_overlay == null:
		return
	_territory_overlay.visible = visible_state
	if visible_state:
		_rebuild_territory_overlay()

## Builds the (initially hidden) territory overlay mesh instance and its material.
## Geometry waits for the on-show rebuild, mirroring the vegetation overlay.
func _build_territory_overlay() -> void:
	_territory_overlay_material = StandardMaterial3D.new()
	_territory_overlay_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_territory_overlay_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_territory_overlay_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_territory_overlay_material.vertex_color_use_as_albedo = true
	_territory_overlay_material.albedo_color = Color.WHITE
	_territory_overlay = MeshInstance3D.new()
	_territory_overlay.name = "TerritoryOverlay"
	_territory_overlay.material_override = _territory_overlay_material
	_territory_overlay.visible = false
	add_child(_territory_overlay)

## Rebuilds the overlay mesh from the current mask: painted vertices wear their
## territory's colour, inherited (-1) vertices are fully transparent. Sits a touch above
## the path overlay (+0.4 vs +0.35) so the three overlays never z-fight. A hidden overlay
## skips the rebuild — the on-show rebuild covers any edits made while it was hidden.
func _rebuild_territory_overlay() -> void:
	if _territory_overlay == null or not _territory_overlay.visible or _base_positions.is_empty():
		return
	var verts_per_side: int = _resolution + 1
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(_base_positions.size()):
		var base: Vector3 = _base_positions[i]
		var territory: int = _territory_mask[i]
		var tint: Color = ZoneData.TERRITORY_COLORS.get(territory, Color.WHITE)
		st.set_color(Color(tint.r, tint.g, tint.b, 0.5 if territory >= 0 else 0.0))
		st.add_vertex(Vector3(base.x, base.y + _height_offsets[i] + 0.4, base.z))
	for z_idx in range(_resolution):
		for x_idx in range(_resolution):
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
	_territory_overlay.mesh = st.commit()

## True when the terrain's vertex colours have been painted away from the procedural
## baseline. Lets the save pipeline skip writing an unchanged colour array.
func has_paint_edits() -> bool:
	for i in range(_vertex_colors.size()):
		if not _vertex_colors[i].is_equal_approx(_base_colors[i]):
			return true
	return false

## Returns a copy of the live per-vertex colours for persistence.
func get_vertex_colors() -> PackedColorArray:
	return _vertex_colors.duplicate()

## Restores previously saved vertex colours and rebuilds the surface. Data authored at a different
## resolution is resampled onto the current grid; only malformed data is dropped with a warning.
func apply_vertex_colors(colors: PackedColorArray, resolution: int) -> void:
	if _base_positions.is_empty():
		return
	var adapted: PackedColorArray = _adapt_colors(colors, resolution, "paint")
	if adapted.is_empty():
		return
	_vertex_colors = adapted
	_rebuild_surface()

## Grid subdivisions per axis — stamped alongside saved offsets/masks so a load knows the
## resolution the data was authored at (and can resample it onto the live grid if they differ).
func get_sculpt_resolution() -> int:
	return _resolution

## True when the terrain has been deformed from its generated baseline. Lets the
## save pipeline skip writing an all-zero offset array when nothing was sculpted.
func has_sculpt_edits() -> bool:
	for v: float in _height_offsets:
		if v != 0.0:
			return true
	return false

## Returns a copy of the per-vertex height offsets for persistence.
func get_height_offsets() -> PackedFloat32Array:
	return _height_offsets.duplicate()

## Restores previously saved height offsets and rebuilds the surface. Data authored at a different
## resolution is resampled onto the current grid; only malformed data is dropped with a warning.
func apply_height_offsets(offsets: PackedFloat32Array, resolution: int) -> void:
	if _base_positions.is_empty():
		return
	var adapted: PackedFloat32Array = _adapt_floats(offsets, resolution, "sculpt")
	if adapted.is_empty():
		return
	_height_offsets = adapted
	_rebuild_surface()

## Returns the current terrain surface height (base elevation PLUS any sculpt/flatten
## edits) at world position (x, z), bilinearly sampled from the deformed vertex grid —
## the same data the rendered mesh is built from, so the value matches what is drawn.
## Build mode uses this to keep hand-placed objects pinned to the ground as the terrain
## is reshaped. Falls back to the undeformed bilinear elevation before generation.
func get_height_at(x: float, z: float) -> float:
	if _base_positions.is_empty():
		return _sample_elevation(x, z)
	var verts_per_side: int = _resolution + 1
	var cell: float = WORLD_SIZE / float(_resolution)
	# Vertex grid coords: x runs +east from 0, z runs -south, so z_idx uses -z.
	var fx: float = clampf(x / cell, 0.0, float(_resolution))
	var fz: float = clampf(-z / cell, 0.0, float(_resolution))
	var x0: int = int(floor(fx))
	var z0: int = int(floor(fz))
	var x1: int = mini(x0 + 1, _resolution)
	var z1: int = mini(z0 + 1, _resolution)
	var tx: float = fx - float(x0)
	var tz: float = fz - float(z0)
	var h00: float = _deformed_vertex_y(x0, z0, verts_per_side)
	var h10: float = _deformed_vertex_y(x1, z0, verts_per_side)
	var h01: float = _deformed_vertex_y(x0, z1, verts_per_side)
	var h11: float = _deformed_vertex_y(x1, z1, verts_per_side)
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)

## Height of one deformed grid vertex (base + sculpt offset), by grid indices.
func _deformed_vertex_y(x_idx: int, z_idx: int, verts_per_side: int) -> float:
	var i: int = z_idx * verts_per_side + x_idx
	return _base_positions[i].y + _height_offsets[i]

# ── Resolution adaptation (density toggle / save-load across tiers) ──────────────────
#
# The editable layers are flat (res+1)² grids keyed only by linear index, so loading data authored
# at one resolution onto a grid at another requires resampling rather than a 1:1 copy. The _adapt_*
# helpers validate the source against its declared resolution and either pass it through (matching
# grid) or resample it onto the live _resolution; _resample_* do the grid-to-grid interpolation.

## Validates a saved float layer against `src_res` and returns it sized to the live grid (a straight
## copy when the resolutions match, a bilinear resample otherwise). Returns an empty array — the
## "ignore this layer" signal callers check — only when the data is malformed.
func _adapt_floats(src: PackedFloat32Array, src_res: int, label: String) -> PackedFloat32Array:
	if src_res <= 0 or src.size() != (src_res + 1) * (src_res + 1):
		push_warning("TerrainGenerator: saved %s data is malformed — ignoring." % label)
		return PackedFloat32Array()
	if src_res == _resolution:
		return src.duplicate()
	return _resample_floats(src, src_res, _resolution)

## Colour-array counterpart of _adapt_floats.
func _adapt_colors(src: PackedColorArray, src_res: int, label: String) -> PackedColorArray:
	if src_res <= 0 or src.size() != (src_res + 1) * (src_res + 1):
		push_warning("TerrainGenerator: saved %s data is malformed — ignoring." % label)
		return PackedColorArray()
	if src_res == _resolution:
		return src.duplicate()
	return _resample_colors(src, src_res, _resolution)

## Int-array counterpart of _adapt_floats (territory ids; nearest-neighbour, never blended).
func _adapt_ints(src: PackedInt32Array, src_res: int, label: String) -> PackedInt32Array:
	if src_res <= 0 or src.size() != (src_res + 1) * (src_res + 1):
		push_warning("TerrainGenerator: saved %s data is malformed — ignoring." % label)
		return PackedInt32Array()
	if src_res == _resolution:
		return src.duplicate()
	return _resample_ints(src, src_res, _resolution)

## Bilinearly resamples a (src_res+1)² float grid onto a (dst_res+1)² grid. dst_res is always
## ≥ MIN_RES, so the normalising divisions are safe.
static func _resample_floats(src: PackedFloat32Array, src_res: int, dst_res: int) -> PackedFloat32Array:
	var src_side: int = src_res + 1
	var dst_side: int = dst_res + 1
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(dst_side * dst_side)
	if src.size() != src_side * src_side:
		out.fill(0.0)
		return out
	for zi in range(dst_side):
		var fz: float = float(zi) / float(dst_res) * float(src_res)
		var z0: int = int(floor(fz))
		var z1: int = mini(z0 + 1, src_res)
		var tz: float = fz - float(z0)
		for xi in range(dst_side):
			var fx: float = float(xi) / float(dst_res) * float(src_res)
			var x0: int = int(floor(fx))
			var x1: int = mini(x0 + 1, src_res)
			var tx: float = fx - float(x0)
			var v00: float = src[z0 * src_side + x0]
			var v10: float = src[z0 * src_side + x1]
			var v01: float = src[z1 * src_side + x0]
			var v11: float = src[z1 * src_side + x1]
			out[zi * dst_side + xi] = lerpf(lerpf(v00, v10, tx), lerpf(v01, v11, tx), tz)
	return out

## Bilinear colour counterpart of _resample_floats.
static func _resample_colors(src: PackedColorArray, src_res: int, dst_res: int) -> PackedColorArray:
	var src_side: int = src_res + 1
	var dst_side: int = dst_res + 1
	var out: PackedColorArray = PackedColorArray()
	out.resize(dst_side * dst_side)
	if src.size() != src_side * src_side:
		out.fill(Color.WHITE)
		return out
	for zi in range(dst_side):
		var fz: float = float(zi) / float(dst_res) * float(src_res)
		var z0: int = int(floor(fz))
		var z1: int = mini(z0 + 1, src_res)
		var tz: float = fz - float(z0)
		for xi in range(dst_side):
			var fx: float = float(xi) / float(dst_res) * float(src_res)
			var x0: int = int(floor(fx))
			var x1: int = mini(x0 + 1, src_res)
			var tx: float = fx - float(x0)
			var c00: Color = src[z0 * src_side + x0]
			var c10: Color = src[z0 * src_side + x1]
			var c01: Color = src[z1 * src_side + x0]
			var c11: Color = src[z1 * src_side + x1]
			out[zi * dst_side + xi] = c00.lerp(c10, tx).lerp(c01.lerp(c11, tx), tz)
	return out

## Nearest-neighbour resamples a (src_res+1)² int grid onto a (dst_res+1)² grid. Used for the
## categorical territory mask, where blending ids would be meaningless. Empty cells default to -1.
static func _resample_ints(src: PackedInt32Array, src_res: int, dst_res: int) -> PackedInt32Array:
	var src_side: int = src_res + 1
	var dst_side: int = dst_res + 1
	var out: PackedInt32Array = PackedInt32Array()
	out.resize(dst_side * dst_side)
	if src.size() != src_side * src_side:
		out.fill(-1)
		return out
	for zi in range(dst_side):
		var sz: int = clampi(int(round(float(zi) / float(dst_res) * float(src_res))), 0, src_res)
		for xi in range(dst_side):
			var sx: int = clampi(int(round(float(xi) / float(dst_res) * float(src_res))), 0, src_res)
			out[zi * dst_side + xi] = src[sz * src_side + sx]
	return out
