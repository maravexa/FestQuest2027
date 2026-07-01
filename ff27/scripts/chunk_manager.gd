## ChunkManager — streams the infinite biome map as square terrain chunks around the
## player: build ahead, free behind, never hold more than a small window.
##
## Each chunk is fully deterministic from (seed, chunk coords): a terrain mesh built
## from the pure BiomeMap height/colour functions (heights are sampled on a grid with
## a one-vertex margin, so border vertices AND their finite-difference normals match
## the neighbouring chunk exactly — seamless by construction), a trimesh collision
## mirroring it, the ChunkScatter rows (vegetation + minerals + urban props), chunk-
## local vine links, and any region dungeon portals that land inside the chunk.
##
## Budget: ≤ (2·render_distance+1)² live chunks × ChunkScatter.CHUNK_CAP scattered
## instances, every one distance-culled (cull range scales with render distance so the fog
## hides the pop), and one terrain mesh + one collision body per chunk. Render distance and
## the preload-ring radius are read live from VideoSettings. One terrain chunk is built per
## frame; the much larger scatter is spread across frames (time-boxed by SCATTER_BUDGET_MS) so
## streaming a chunk in no longer hitches. The ENTIRE preload ring — the spawn chunk included —
## streams on the STREAMING lane behind the loading veil (the spawn chunk is ordered first, distance
## 0). MapRouter.await_map_ready() holds the veil AND the player's frozen input until is_preload_ready()
## (which requires the spawn chunk), so nothing builds on the main thread at load and the spinner
## animates throughout, instead of the old per-chunk synchronous main-thread freeze.
##
## v1 limitations (by design, documented in docs/FESTQUEST_2027.md): chunks regenerate
## on revisit — harvested objects, build placements and runtime growth are not
## persisted here, and there is no live VegetationGrowth ticking (the scatter spawns
## age-varied instead).
class_name ChunkManager
extends Node3D

const CHUNK_SIZE: float = 192.0
## Per-chunk quad subdivisions, derived from a TARGET VERTEX SPACING (world units per vertex) for each
## Terrain Density tier rather than a fixed count. The streamed map's heights come from fractal biome
## NOISE (BiomeMap), which carries far more high-frequency detail than the finite map's smooth bilinear
## zone blend — so a spacing that looks perfectly smooth on the finite map (its [8,6,4] tiers) still
## reads as low-poly / "single-vertex spikes" here, where each hill is built from too few vertices to
## round off. The streamed terrain therefore targets roughly DOUBLE the finite map's density
## ([4,3,2] u/vertex), then the result is held under TERRAIN_TRI_BUDGET below so a wide Render Distance
## (which multiplies the live chunk count) eases the spacing back out instead of blowing the triangle
## budget. _chunk_res is the live value, snapshotted per chunk inside the worker build so a mid-stream
## density/render-distance toggle never tears a single chunk's mesh. (CHUNK_RES is only the
## pre-VideoSettings fallback for the field initializer below.)
const CHUNK_TARGET_SPACING: Array[float] = [4.0, 3.0, 2.0]  # Conservative, Balanced, High (u/vertex)
const CHUNK_RES_MIN: int = 16
const CHUNK_RES_MAX: int = 128
## Triangle budget for the WHOLE streamed terrain ring (ground mesh only; the distance-culled scatter
## is bounded separately). (2·render_distance+1)² chunks stay live, each 2·res² tris, so the per-chunk
## resolution is capped at √(budget / live_chunks / 2). ~600k keeps the ground comfortably under the
## 1.5M-tri frame cap (CLAUDE.md) with headroom for the scatter, props and water. At every tier and
## render distance this still resolves to ≥ the old fixed [24,32,48], so it never regresses.
const TERRAIN_TRI_BUDGET: int = 600000
const CHUNK_RES: int = 48
## Chunks are loaded within a ring around the player's chunk and freed beyond an unload ring (the
## extra ring stops thrashing at borders). The load ring radius is the player's Render Distance
## (VideoSettings) — default 2 ⇒ ≤ 25 live chunks — and the object cull range scales with it so the
## pop hides in the fog. These are read live from VideoSettings (see _load_radius / _unload_radius)
## so changing render distance in the Video panel takes effect immediately. The constants below are
## only fallbacks used before VideoSettings exists.
const LOAD_RADIUS_FALLBACK: int = 2
## Terrain generation (height sampling, mesh arrays, heightmap-collision data and the chunk's
## deterministic scatter rows) runs off the main thread on JobSystem's STREAMING lane (2 workers on
## the 4-core target); the main thread only *finalizes* a completed chunk — creates the nodes,
## assigns the prebuilt mesh + a cheap HeightMapShape3D collision, and queues the scatter (see
## _compute_chunk_data → _on_chunk_ready). This removes the per-chunk synchronous spike that caused
## the streaming hitch: the old path sampled heights, committed the mesh, AND baked a trimesh
## collision shape on the main thread, one chunk per frame.
## JobSystem.pump() delivers completed results within its own per-frame budget (nearest-first via
## the submitted sort_key), so a fast traveller (e.g. a galloping horse) finalizes several cheap
## chunks per frame while a heavy frame still yields. MAX_INFLIGHT bounds how many chunks may be in
## flight on the lane at once.
const MAX_INFLIGHT: int = 8
## Wall-clock budget (ms) spent spawning scatter instances per physics frame, drained from a queue
## across however many frames a chunk needs. Time-boxed rather than a fixed COUNT because per-row
## cost varies wildly — a row that instantiates a real GLB prop model is far heavier than a
## primitive — so a fixed count per frame stuttered the loading veil ("lags and buffers"); a time
## budget keeps each frame bounded regardless. Amortising this is part of the chunk-load smoothing.
const SCATTER_BUDGET_MS: float = 5.0
## Predictive prefetch: missing chunks are prioritised by distance to a point this far (world units)
## ahead of the player along their current heading, so ground in the direction of travel is generated
## first and is ready before arrival — important now that a sprinting horse crosses chunks quickly.
const PREFETCH_LOOKAHEAD: float = 220.0

const GROUND_CLEARANCE: float = 2.5
## Vine STRANDS per chunk (each a whole creeping, multi-segment span — see VineLink), and how far
## a strand reaches from host to host. The per-host start chance scales with the nearest partner's
## proximity and the host's growth height, so the closer + taller the trees, the more vine.
const MAX_VINES_PER_CHUNK: int = 4
const VINE_HOST_REACH: float = 18.0
const VINE_BASE_CHANCE: float = 0.6

## Ground colour treatment (mirrors the finite map's paint pass).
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

const TERRAIN_MATERIAL: Material = preload("res://ff27/materials/toon_terrain.tres")
const PORTAL_SCENE: PackedScene = preload("res://ff27/scenes/portal.tscn")
const VINE_LINK_SCENE: PackedScene = preload("res://ff27/scenes/props/vine_link.tscn")
const NPC_SCENE: PackedScene = preload("res://ff27/scenes/npc/npc.tscn")
# Horses + wildlife are instantiated by catalogue id through _instantiate_creature (dressed GLBs),
# not preloaded here.

## Ambient creatures (wandering NPCs, horses + biome wildlife) are scattered into every chunk, so
## the endless map is populated in all biomes. Kept sparse and bounded per chunk (few instances,
## distance-culled).
## Biome structures (landmark buildings) — at most one spawns at each road waypoint that rolls one
## (RoadNetwork.structure_in_region), so they land in their own biome and the road web that links
## waypoints runs between them as roads. Scaled up to read as a landmark and culled at a longer
## range than scatter so they stay visible across the open terrain. Built inline like portals (a
## handful per chunk at most), regenerated deterministically on revisit (not persisted, like portals).
const STRUCTURE_SCALE: float = 4.0
const STRUCTURE_SINK: float = 0.3            # seat the base slightly into the ground
const STRUCTURE_CULL_MULT: float = 2.2       # landmarks stay visible further out than scatter

const CREATURE_MARGIN: float = 16.0           # keep creatures clear of the chunk edge
const MAX_NPCS_PER_CHUNK: int = 2
const HORSE_CHANCE: float = 0.3               # at most one horse per chunk, this often
## Wildlife (deer/fox/stag/wolf) only spawns where the chunk's biome carries a creature spawn table
## (Highlands / Meadow). Bounded per chunk and distance-culled, like the other ambient creatures.
const MAX_WILDLIFE_PER_CHUNK: int = 2
const WILDLIFE_CHANCE: float = 0.5
const CREATURE_ATTEMPTS: int = 8
## A candidate spot is "flat enough to traverse" when the ground over this sample step rises/falls
## by less than FLAT_MAX_RISE — so creatures spawn on walkable plains, not cliffs.
const FLAT_SAMPLE_STEP: float = 3.0
const FLAT_MAX_RISE: float = 0.5
## Aquatic life (island ocean only): a few swimming creatures per ocean chunk, in deep-enough water.
const MAX_AQUATIC_PER_CHUNK: int = 3
const AQUATIC_ATTEMPTS: int = 6
const AQUATIC_MARGIN: float = 16.0
const AQUATIC_MIN_DEPTH: float = 4.0   # need at least this much water column to spawn a swimmer

## The infinite map's generation seed. Set by InfiniteMap before children ready.
var seed_value: int = 0
## The owning infinite map's id (infinite_<seed>...). Set by InfiniteMap alongside seed_value, used
## to key per-chunk interaction persistence (ChunkStateStore) so removals belong to this world.
var map_id: String = ""

## True when streaming the radial ISLAND map (BiomeMap delegates to IslandOceanProvider). The island
## supplies its OWN unique landmarks (fort, dock, NPCs, islet portals) as one-time map-parented nodes,
## so the region-deterministic infinite-map content (road-network portals/structures, biome wildlife)
## and the altitude snow cap are switched off here. Vegetation scatter stays on (biome-table driven).
var island_mode: bool = false

## When false, the per-chunk creeping-vine pass (_build_vines) is skipped entirely — the scatter still
## spawns its trees/bushes, just no vines strung between them. Maps that read wrong with vines (the
## Crimson Cove island) clear this before streaming starts. Defaults on for every other map.
var vines_enabled: bool = true

## When true, streamed HarvestableFlowers (grass tufts / ferns / wildflowers) are spawned DECORATIVE — no
## [E] pick, no cut. Set by the Crimson Cove Tutorial island so its dense ground cover is pure scenery
## rather than a field of wheat/marshroot resource nodes. Defaults off for every other map.
var flowers_decorative: bool = false

## The chunk the player spawns in — the synchronous spawn chunk and the preload ring centre on it.
## The infinite map leaves it (0,0) (its spawn IS the origin); the island sets it to the dock's chunk
## (the player spawns at the dock, which is offset from the island's origin volcano).
var spawn_chunk: Vector2i = Vector2i(0, 0)

var _chunks: Dictionary = {}          # Vector2i -> chunk root Node3D
var _scene_cache: Dictionary = {}     # res path -> PackedScene
## Live per-chunk subdivision count, driven by the Terrain Density setting and (through the triangle
## budget) the Render Distance. Set in _ready before the first chunk builds and on every change to
## either; the worker snapshots it per chunk.
var _chunk_res: int = CHUNK_RES

## Chunks submitted to JobSystem's STREAMING lane but not yet finalized into nodes (main thread only;
## bounds the lane backlog to MAX_INFLIGHT). The lane's worker threads and result queues live in
## JobSystem now — this manager only submits compute jobs and finalizes their results.
var _inflight: Dictionary = {}            # Vector2i -> true
## Scatter jobs awaiting incremental spawning, FIFO. Each entry:
##   { coords: Vector2i, chunk: Node3D, rows: Array, removed: Dictionary, index: int,
##     rng: RandomNumberGenerator, hosts: Array[Node3D] }
## Terrain is built immediately when a chunk loads; its scatter is enqueued here and drained under a
## per-frame time budget (SCATTER_BUDGET_MS) so no single frame pays for a whole chunk's props.
var _pending_scatter: Array[Dictionary] = []

## The chunk coords of the initial spawn preload ring (set in _ready), keyed Vector2i -> true. The
## loading veil (MapRouter.await_map_ready → is_preload_ready) holds until every one of these has
## finalized and its scatter has drained, so the spawn surroundings are complete before the reveal —
## but they stream on the STREAMING lane while the veil's spinner animates, instead of the old
## ~25-chunk synchronous main-thread freeze.
var _preload_ring: Dictionary = {}


func _ready() -> void:
	# Resolvable by the loading veil (MapRouter.await_map_ready) so it can poll is_preload_ready().
	add_to_group("chunk_manager")
	# Lock in the per-chunk resolution for the current Terrain Density before any chunk is built, and
	# react to live changes from the Video panel.
	_chunk_res = _density_chunk_res()
	VideoSettings.changed.connect(_on_video_setting_changed)
	# Warm the BiomeMap noise/roster cache on the main thread BEFORE any streaming worker reads it —
	# from here the workers only ever read the warm cache. (ChunkScatter's lazy patch-noise cache is
	# Mutex-guarded, so the concurrent workers warm it safely without a synchronous prewarm here.)
	BiomeMap.prewarm(seed_value)
	# Radius is the player's Chunk Preload setting, capped to the render distance.
	var radius: int = mini(_preload_radius(), _load_radius())
	# Queue the WHOLE preload ring — the spawn chunk included — onto JobSystem's STREAMING lane,
	# nearest-first from the spawn chunk (its own centre distance is 0, so it finalizes first). The
	# ring builds over the coming frames via _on_chunk_ready while the loading veil's spinner keeps
	# animating, instead of the old per-chunk synchronous main-thread freeze. The player is held frozen
	# at the spawn until MapRouter.await_map_ready() sees is_preload_ready() (which requires the spawn
	# chunk too), so streaming the spawn chunk can't let the player fall through on arrival. The spawn
	# chunk is the origin on the infinite map; on the island it is the dock chunk (the spawn is offset).
	var spawn_coords: Vector2i = spawn_chunk
	var spawn_center: Vector2 = (Vector2(spawn_coords) + Vector2(0.5, 0.5)) * CHUNK_SIZE
	_preload_ring.clear()
	for cz in range(spawn_coords.y - radius, spawn_coords.y + radius + 1):
		for cx in range(spawn_coords.x - radius, spawn_coords.x + radius + 1):
			var coords: Vector2i = Vector2i(cx, cz)
			_preload_ring[coords] = true
			_inflight[coords] = true
			JobSystem.submit_streaming(_compute_chunk_data.bind(coords), _on_chunk_ready,
				_chunk_center_dist_sq(coords, spawn_center))


## Cancel our in-flight streaming jobs when the map (and this manager) is freed — e.g. on a map swap
## — and wait for any currently-executing chunk compute to finish, so no shared worker is left mid-
## call against this half-torn-down node (JobSystem's threads outlive the map).
func _exit_tree() -> void:
	JobSystem.cancel_streaming()


func _physics_process(_delta: float) -> void:
	var player: CharacterBody3D = MapContext.instance.player if MapContext.instance else null
	if player == null:
		_process_scatter_queue()
		return
	var center: Vector2i = _chunk_of(player.global_position)
	_request_missing_chunks(center, player)
	_process_scatter_queue()
	_unload_far_chunks(center)


## The live load-ring radius (player's Render Distance), with a safe fallback before VideoSettings.
func _load_radius() -> int:
	return VideoSettings.render_distance() if VideoSettings else LOAD_RADIUS_FALLBACK


## The unload ring sits one chunk beyond the load ring so border crossings don't thrash.
func _unload_radius() -> int:
	return _load_radius() + 1


## The preload-ring radius (player's Chunk Preload setting), 1 as a pre-VideoSettings fallback.
func _preload_radius() -> int:
	return VideoSettings.preload_radius() if VideoSettings else 1


## The per-chunk subdivision count for the player's current Terrain Density + Render Distance: the
## tier's target spacing (CHUNK_TARGET_SPACING) gives a desired resolution, then it is capped so the
## whole live chunk ring stays under TERRAIN_TRI_BUDGET — a wide Render Distance eases the spacing
## back out rather than over-spending triangles. A single uniform res keeps every chunk seam-
## compatible with its neighbours. CHUNK_RES is the pre-VideoSettings fallback.
func _density_chunk_res() -> int:
	if VideoSettings == null:
		return CHUNK_RES
	var tier: int = clampi(VideoSettings.terrain_density(), 0, CHUNK_TARGET_SPACING.size() - 1)
	var target: int = int(round(CHUNK_SIZE / CHUNK_TARGET_SPACING[tier]))
	# Hold the whole ring under the triangle budget: it keeps (2·load_radius+1)² chunks live, each
	# 2·res² tris, so cap res at √(budget / live_chunks / 2).
	var ring: int = 2 * _load_radius() + 1
	var max_for_budget: int = int(floor(sqrt(float(TERRAIN_TRI_BUDGET) / float(maxi(1, ring * ring)) / 2.0)))
	return clampi(mini(target, max_for_budget), CHUNK_RES_MIN, CHUNK_RES_MAX)


## Re-tessellates the streamed map when the resolution it would build changes — either the Terrain
## Density tier or (because the triangle-budget cap reads it) the Render Distance. Locks in the new
## per-chunk resolution and rebuilds every loaded chunk at it so the whole ring stays one uniform
## resolution (mixed resolutions would crack the seams). The chunk under the player is rebuilt
## synchronously so they never lose collision underfoot during the toggle; the rest re-stream via
## _physics_process. When the resolution is unchanged (e.g. a render-distance step both sides of the
## budget cap) this no-ops and _physics_process just grows/shrinks the ring at the same resolution.
## Unlike the finite map there is nothing to resample — chunks are purely procedural, so they
## regenerate cleanly from the seed at the new resolution.
func _on_video_setting_changed(key: StringName) -> void:
	if key != &"terrain_density" and key != &"render_distance" and key != &"":
		return
	var new_res: int = _density_chunk_res()
	if new_res == _chunk_res:
		return
	_chunk_res = new_res
	# Drop in-flight work and every built chunk, then rebuild from scratch at the new resolution.
	JobSystem.cancel_streaming()
	_inflight.clear()
	_pending_scatter.clear()
	for coords: Vector2i in _chunks:
		(_chunks[coords] as Node3D).queue_free()
	_chunks.clear()
	# Keep ground under the player immediately; _physics_process streams the surrounding ring back in.
	var player: CharacterBody3D = MapContext.instance.player if MapContext.instance else null
	if player != null:
		var center: Vector2i = _chunk_of(player.global_position)
		_finalize_chunk(center, _compute_chunk_data(center))


## True once every chunk of the initial spawn preload ring has finalized AND none of those chunks
## still has scatter pending — i.e. the spawn surroundings (terrain, collision, props) are all in
## place, so the loading veil can lift onto a complete scene with no pop-in. Polled by
## MapRouter.await_map_ready() for the infinite map; chunks beyond the preload ring keep streaming
## in after the reveal as normal. (The player is held frozen at the origin for the duration, so the
## preload ring can't unload out from under this check.)
func is_preload_ready() -> bool:
	for coords: Vector2i in _preload_ring:
		if not _chunks.has(coords):
			return false
	for job: Dictionary in _pending_scatter:
		if _preload_ring.has(job.coords):
			return false
	return true


static func _chunk_of(pos: Vector3) -> Vector2i:
	return Vector2i(int(floor(pos.x / CHUNK_SIZE)), int(floor(pos.z / CHUNK_SIZE)))


## Squared world-space distance from a chunk's centre to a world XZ point (for prefetch ordering).
static func _chunk_center_dist_sq(coords: Vector2i, p: Vector2) -> float:
	var cx: float = (float(coords.x) + 0.5) * CHUNK_SIZE
	var cz: float = (float(coords.y) + 0.5) * CHUNK_SIZE
	return Vector2(cx, cz).distance_squared_to(p)


## Queues every missing chunk inside the load ring onto the worker, prioritised by distance to a
## look-ahead point in front of the player (predictive prefetch), and bounded by MAX_INFLIGHT so a
## fast traveller can't pile up an unbounded backlog. Chunks already built or already in flight skip.
func _request_missing_chunks(center: Vector2i, player: CharacterBody3D) -> void:
	var slots: int = MAX_INFLIGHT - _inflight.size()
	if slots <= 0:
		return
	var radius: int = _load_radius()
	var missing: Array[Vector2i] = []
	for dz in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var coords: Vector2i = center + Vector2i(dx, dz)
			if not _chunks.has(coords) and not _inflight.has(coords):
				missing.append(coords)
	if missing.is_empty():
		return
	# Sort by distance to a point ahead of the player along their heading, so ground in the
	# direction of travel is generated first. Falls back to the player position when near-still.
	var focus: Vector3 = player.global_position
	var flat: Vector2 = Vector2(player.velocity.x, player.velocity.z)
	if flat.length() > 0.5:
		var ahead: Vector2 = flat.normalized() * PREFETCH_LOOKAHEAD
		focus += Vector3(ahead.x, 0.0, ahead.y)
	var fc: Vector2 = Vector2(focus.x, focus.z)
	missing.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return _chunk_center_dist_sq(a, fc) < _chunk_center_dist_sq(b, fc))
	var n: int = mini(slots, missing.size())
	for i in range(n):
		var coords: Vector2i = missing[i]
		_inflight[coords] = true
		# Submit the pure terrain compute to the STREAMING lane, ordered by distance to the
		# look-ahead point so ground in the direction of travel is generated (and finalized) first.
		JobSystem.submit_streaming(_compute_chunk_data.bind(coords), _on_chunk_ready,
			_chunk_center_dist_sq(coords, fc))


func _unload_far_chunks(center: Vector2i) -> void:
	var unload: int = _unload_radius()
	var stale: Array = []
	for coords: Vector2i in _chunks:
		var d: Vector2i = coords - center
		if absi(d.x) > unload or absi(d.y) > unload:
			stale.append(coords)
	for coords: Vector2i in stale:
		_chunks[coords].queue_free()
		_chunks.erase(coords)
	# Drop any not-yet-spawned scatter jobs for chunks we just freed, so the queue never spawns
	# into a freed chunk (and the freed terrain doesn't linger as a stranded job).
	if not stale.is_empty():
		var kept: Array[Dictionary] = []
		for job: Dictionary in _pending_scatter:
			if is_instance_valid(job.chunk as Node3D):
				kept.append(job)
		_pending_scatter = kept
	# Completed terrain results that fell outside the keep ring before finalizing are dropped at
	# delivery time in _on_chunk_ready (which re-checks the ring and frees the inflight slot), so
	# there's no result queue to prune here any more.


# ── Chunk construction ───────────────────────────────────────────────────────────

## Delivered on the main thread by JobSystem.pump() when a chunk's terrain data is ready (the lane's
## per-frame budget paces how many are delivered, nearest-first). Builds the chunk node if it is
## still wanted — not already built, still inside the keep ring — and frees its inflight slot.
## Duplicate or now-far results are dropped: the player moved on before they finalized.
func _on_chunk_ready(data: Dictionary) -> void:
	var coords: Vector2i = data.coords
	_inflight.erase(coords)
	if _chunks.has(coords):
		return
	var player: CharacterBody3D = MapContext.instance.player if MapContext.instance else null
	if player != null:
		var center: Vector2i = _chunk_of(player.global_position)
		var unload: int = _unload_radius()
		if absi(coords.x - center.x) > unload or absi(coords.y - center.y) > unload:
			return
	_finalize_chunk(coords, data)


## Pure terrain + scatter computation for a chunk — NO scene-tree access, safe on the worker thread.
## Returns the ground mesh arrays, the heightmap-collision data, the (optional) water mesh arrays and
## the deterministic scatter rows. All the heavy lifting lives here so the main thread only pays cheap
## node creation in _finalize_chunk. Also called synchronously during the _ready preload (which warms
## the procgen caches on the main thread before the worker starts).
func _compute_chunk_data(coords: Vector2i) -> Dictionary:
	var data: Dictionary = _compute_terrain_arrays(coords)
	data["coords"] = coords
	data["scatter_rows"] = ChunkScatter.generate(seed_value, coords.x, coords.y, CHUNK_SIZE)
	return data


## Samples the chunk's heights on a one-vertex-margin grid (so border normals match the neighbour),
## then builds the ground mesh arrays + per-vertex heightmap-collision data + the water mesh arrays.
## Pure: only reads the (warm, immutable-after-warm) procgen functions, so it runs on the worker.
func _compute_terrain_arrays(coords: Vector2i) -> Dictionary:
	# Snapshot the density-driven resolution once so this chunk's whole mesh is internally consistent
	# even if the player toggles Terrain Density mid-stream (the toggle rebuilds chunks anyway).
	var res: int = _chunk_res
	var origin_x: float = float(coords.x) * CHUNK_SIZE
	var origin_z: float = float(coords.y) * CHUNK_SIZE
	var spacing: float = CHUNK_SIZE / float(res)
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
			var weights: Dictionary = BiomeMap.biome_weights_at(seed_value, x, z)
			var h: float = BiomeMap._height_for_weights(seed_value, x, z, weights)
			# Auto-level the terrain where a road runs over it — the same leveled surface every
			# consumer reads (collision mirrors this grid; placements use surface_height_at). Pure on
			# (x, z), so the matching border vertex of the neighbour chunk computes the same value and
			# seams stay seamless. Off-road (mask 0) this is a no-op beyond the cheap mask lookup.
			var path_m: float = RoadNetwork.path_mask_at(seed_value, x, z)
			if path_m > 0.0:
				h = BiomeMap.level_height(seed_value, x, z, h, path_m)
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


## The shared translucent water material (vertex colour carries each biome's water tint +
## opacity), built once in WaterSurface and reused by every water mesh on both maps.
static func _get_water_material() -> StandardMaterial3D:
	return WaterSurface.material()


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
	if island_mode:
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
			var wl: float = BiomeMap.water_level_at(seed_value, cx, cz)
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
						"color": BiomeData.water_color(BiomeMap.biome_at(seed_value, cx, cz)),
					})
				continue
			any = true
			var color: Color = BiomeData.water_color(BiomeMap.biome_at(seed_value, cx, cz))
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
	if not island_mode and height > SNOW_START:
		c = c.lerp(SNOW_COLOR, clampf((height - SNOW_START) / SNOW_SPAN, 0.0, 1.0))
	var path: float = RoadNetwork.path_mask_at(seed_value, x, z)
	if path > 0.0:
		c = c.lerp(PATH_COLOR, path * PATH_PAINT_STRENGTH)
	return c


# ── Chunk finalize (main thread) ───────────────────────────────────────────────────

## Builds a chunk's nodes from precomputed terrain data: ground mesh + HeightMapShape3D collision,
## water, then the scene-instancing passes (portals, structures, creatures — these instance scenes,
## so they must run on the main thread) and the scatter queue. Cheap relative to generation.
func _finalize_chunk(coords: Vector2i, data: Dictionary) -> void:
	if _chunks.has(coords):
		return
	var chunk: Node3D = Node3D.new()
	chunk.name = "Chunk_%d_%d" % [coords.x, coords.y]
	add_child(chunk)
	_chunks[coords] = chunk
	_apply_terrain(chunk, data)
	# The island map places its own unique landmarks/portals (see IslandMap); skip the infinite map's
	# region-deterministic portals, structures and biome wildlife there.
	if not island_mode:
		_build_portals(chunk, coords)
		_build_structures(chunk, coords)
		_build_creatures(chunk, coords)
	else:
		# The island's ocean chunks get swimming marine life instead of land wildlife.
		_build_aquatic_creatures(chunk, coords)
	_enqueue_scatter(chunk, coords, data["scatter_rows"])


## Turns the worker's ground arrays + heightmap data into the chunk's visible mesh and its
## HeightMapShape3D collision. The heightmap shape IS the regular vertex grid: one height per cell,
## the cell size set by scaling the collision node by `spacing` on X/Z (Y stays 1 — heights are
## already world-space), and the grid is centred on its node so the body sits at the chunk centre.
## This is far cheaper to build than the old per-mesh trimesh cook and lines up 1:1 with the verts.
func _apply_terrain(chunk: Node3D, data: Dictionary) -> void:
	var origin_x: float = data["origin_x"]
	var origin_z: float = data["origin_z"]
	var spacing: float = data["spacing"]
	var hm_side: int = data["hm_side"]

	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data["ground_arrays"])
	mesh.surface_set_material(0, TERRAIN_MATERIAL)
	var mesh_instance: MeshInstance3D = MeshInstance3D.new()
	mesh_instance.name = "Ground"
	mesh_instance.mesh = mesh
	mesh_instance.add_to_group(ProfilerGroups.TERRAIN)
	chunk.add_child(mesh_instance)

	var shape: HeightMapShape3D = HeightMapShape3D.new()
	shape.map_width = hm_side
	shape.map_depth = hm_side
	shape.map_data = data["heightmap"]
	var col: CollisionShape3D = CollisionShape3D.new()
	col.shape = shape
	col.scale = Vector3(spacing, 1.0, spacing)
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "GroundBody"
	body.position = Vector3(origin_x + CHUNK_SIZE * 0.5, 0.0, origin_z + CHUNK_SIZE * 0.5)
	body.add_child(col)
	chunk.add_child(body)

	_apply_water(chunk, data["water"])


## Builds the chunk's water MeshInstance3D from precomputed arrays + any waterfall ribbons
## (no-op when the chunk has neither). Scene nodes, so this runs on the main thread.
func _apply_water(chunk: Node3D, water: Dictionary) -> void:
	var water_arrays: Array = water.get("arrays", [])
	if not water_arrays.is_empty():
		var water_mesh: ArrayMesh = ArrayMesh.new()
		water_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, water_arrays)
		water_mesh.surface_set_material(0, _get_water_material())
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.name = "Water"
		mi.mesh = water_mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.add_to_group(ProfilerGroups.TERRAIN)
		chunk.add_child(mi)
	for fall: Dictionary in water.get("falls", []):
		_build_waterfall(chunk, fall)


## A cheap translucent waterfall ribbon (a 2-quad cross, readable from any angle) from the
## spilling water surface down to the lower ground/pool — the visual cue that water drops here.
## Uses the shared water material; shadow-off and distance-culled like the rest of the water.
func _build_waterfall(chunk: Node3D, fall: Dictionary) -> void:
	var fx: float = fall["x"]
	var fz: float = fall["z"]
	var top: float = fall["top"]
	var bottom: float = fall["bottom"]
	var w: float = float(fall.get("width", 6.0)) * 0.5
	var color: Color = fall["color"]
	color.a = minf(1.0, color.a * 1.25)
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_fall_quad(st, Vector3(fx, top, fz - w), Vector3(fx, top, fz + w), bottom, color)
	_add_fall_quad(st, Vector3(fx - w, top, fz), Vector3(fx + w, top, fz), bottom, color)
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, st.commit_to_arrays())
	mesh.surface_set_material(0, _get_water_material())
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "Waterfall"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.add_to_group(ProfilerGroups.TERRAIN)
	WorldBuilder.apply_distance_culling(mi, 320.0, 24.0)
	chunk.add_child(mi)


## A vertical quad from the two top points straight down to bottom_y (two-sided via the water
## material's disabled culling). set_color / set_normal apply to the NEXT vertex.
static func _add_fall_quad(st: SurfaceTool, top_a: Vector3, top_b: Vector3, bottom_y: float, color: Color) -> void:
	var bot_a: Vector3 = Vector3(top_a.x, bottom_y, top_a.z)
	var bot_b: Vector3 = Vector3(top_b.x, bottom_y, top_b.z)
	for v: Vector3 in [top_a, top_b, bot_b, top_a, bot_b, bot_a]:
		st.set_color(color)
		st.set_normal(Vector3.UP)
		st.add_vertex(v)


## Deterministic [0,1) hash of a quantised world cell + salt — used to thin waterfall spawns.
static func _hash01(ix: int, iz: int, salt: int) -> float:
	var h: int = (ix * 73856093) ^ (iz * 19349663) ^ (salt * 83492791)
	return float(h & 0x3fffffff) / float(0x40000000)


# ── Scatter ──────────────────────────────────────────────────────────────────────

## Appends a per-chunk scatter job to the incremental spawn queue. The scatter rows were generated
## on the worker thread (deterministically) and are passed in here; the row set the player has removed
## on this chunk (ChunkStateStore) is resolved once and skipped as the queue drains, so
## harvested/destroyed scatter stays gone across revisits and reloads.
func _enqueue_scatter(chunk: Node3D, coords: Vector2i, rows: Array) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = (seed_value * 16777619) ^ (coords.x * 19349663) ^ (coords.y * 83492791)
	var hosts: Array[Node3D] = []
	_pending_scatter.append({
		"coords": coords,
		"chunk": chunk,
		"rows": rows,
		"removed": ChunkStateStore.removed_rows(map_id, coords.x, coords.y),
		"index": 0,
		"rng": rng,
		"hosts": hosts,
	})


## Drains scatter instances from the pending jobs (FIFO), spawning each row that the player hasn't
## removed, until this frame's SCATTER_BUDGET_MS wall-clock budget is spent. When a job's rows are
## exhausted its vines are strung and the job is dropped. Time-boxed (not a fixed count) so chunk
## streaming never hitches regardless of how heavy each row is to spawn — a row that instantiates a
## real GLB prop model costs far more than a primitive, so a fixed per-frame count stuttered.
func _process_scatter_queue() -> void:
	var start: int = Time.get_ticks_usec()
	while not _pending_scatter.is_empty():
		var job: Dictionary = _pending_scatter[0]
		var chunk: Node3D = job.chunk as Node3D
		if not is_instance_valid(chunk):
			_pending_scatter.pop_front()
			continue
		var rows: Array = job.rows
		var removed: Dictionary = job.removed
		var rng: RandomNumberGenerator = job.rng
		var hosts: Array[Node3D] = job.hosts
		while int(job.index) < rows.size():
			var i: int = int(job.index)
			job.index = i + 1
			if not removed.has(i):  # skip rows the player harvested / destroyed — they stay gone
				var row: Dictionary = rows[i]
				var inst: Node3D = _spawn_row(chunk, row, rng, job.coords, i)
				if inst != null:
					var layer: int = int(row.layer)
					if layer >= ZoneProfiles.LAYER_TALL_TREES and layer <= ZoneProfiles.LAYER_BUSHES \
							and int(row.units) >= VineSystem.HOST_MIN_UNITS:
						hosts.append(inst)
			# Time-box: stop once this frame's budget is spent; the partly-drained job stays at the
			# front of the queue and resumes next frame (its vines are strung only once it finishes).
			if float(Time.get_ticks_usec() - start) / 1000.0 >= SCATTER_BUDGET_MS:
				return
		if vines_enabled:
			_build_vines(chunk, hosts, rng)
		_pending_scatter.pop_front()


## Spawns one scatter row, mirroring WorldBuilder._spawn_vegetation: registry scene,
## growth scale + metas, harvest/yield stamping, rock dressing, culling, profiler tag. The chunk
## coords + row index are stamped so a build-mode removal can be persisted per chunk; object
## shadows are applied per the current Video setting.
func _spawn_row(chunk: Node3D, row: Dictionary, rng: RandomNumberGenerator, coords: Vector2i, row_index: int) -> Node3D:
	var asset_id: StringName = StringName(row.asset_id)
	var entry: Dictionary = SceneAssetRegistry.get_entry(asset_id)
	if entry.is_empty() or not entry.has("scene"):
		push_warning("ChunkManager: scatter asset '%s' has no scene" % String(asset_id))
		return null
	var scene: PackedScene = _load_scene(String(entry.scene))
	if scene == null:
		return null
	var inst: Node3D = scene.instantiate() as Node3D
	if inst == null:
		return null
	var pos: Vector3 = row.pos
	inst.rotation.y = rng.randf() * TAU
	var layer: int = int(row.layer)
	var base_scale: float = float(entry.get("scale", 1.0))
	var is_palm: bool = bool(entry.get(PalmMeshBuilder.PALM_MESH_FLAG, false))
	if layer >= 0:
		var growth_mult: float = SceneAssetRegistry.growth_mult_for(int(row.units))
		if is_palm:
			# Palms own their height via the trunk; the constant-size canopy must not inherit a uniform
			# root scale (see WorldBuilder._spawn_vegetation). Sized below by apply_growth.
			inst.scale = Vector3.ONE
			inst.set_meta(PalmMeshBuilder.PALM_MESH_META, true)
		else:
			var s: float = base_scale * growth_mult
			inst.scale = Vector3(s, s, s)
		inst.set_meta(SceneAssetRegistry.GROWTH_MULT_META, growth_mult)
		inst.set_meta(SceneAssetRegistry.VEG_ASSET_META, asset_id)
		inst.set_meta(SceneAssetRegistry.VEG_LAYER_META, layer)
	else:
		inst.scale = Vector3.ONE * base_scale
	var harvest: StringName = StringName(entry.get("harvest", &""))
	if harvest != &"":
		inst.set_meta(SceneAssetRegistry.HARVEST_KIND_META, harvest)
		# Join the damageable layer so a sword swing / spell can chop it (WorldHarvest drives the damage
		# from the attacker — these scattered plants have no apply_damage seam of their own).
		if inst is CollisionObject3D:
			(inst as CollisionObject3D).set_collision_layer_value(WorldHarvest.DAMAGEABLE_LAYER, true)
	var yield_override: String = String(entry.get("yield_item", ""))
	if yield_override != "":
		inst.set_meta(SceneAssetRegistry.YIELD_ITEM_META, yield_override)
	# Stamp the chunk + row so a build-mode delete/harvest can record this exact row in
	# ChunkStateStore and the rebuild skips it.
	inst.set_meta(SceneAssetRegistry.CHUNK_COORDS_META, coords)
	inst.set_meta(SceneAssetRegistry.CHUNK_ROW_META, row_index)
	# Dress the GLB model + aquatic blade BEFORE seating, so the anchor below measures the REAL visible
	# bounds (a GLB whose origin isn't at its base would otherwise float or sink).
	AquaticMeshBuilder.dress(inst, entry)
	ModelMeshBuilder.dress(inst, entry)
	# Palms build their curved trunk + frond head BEFORE seating so the AABB below measures the real
	# grown-trunk bounds; the position seed keys the curve variant (no-op without the palm_mesh flag).
	if is_palm:
		PalmMeshBuilder.dress(inst, entry, PalmMeshBuilder.pos_seed(pos))
		PalmMeshBuilder.apply_growth(inst, int(row.units))
		PalmMeshBuilder.add_extra_trunks(inst, int(row.units), PalmMeshBuilder.pos_seed(pos))
	# Anchor: drop the instance so its LOWEST visible point rests on the ground (the same height the
	# chunk mesh is built from), accounting for the model's base offset × the growth scale — exactly the
	# finite map's _anchor_to_ground. This is the systemic fix for the recurring scatter-float bug: both
	# scatter paths now seat by visual bounds instead of assuming the origin is at the base.
	var ground: float = BiomeMap.height_at(seed_value, pos.x, pos.z)
	var bottom: float = GlbLibrary.merged_aabb(inst).position.y * inst.scale.y
	inst.position = Vector3(pos.x, ground - bottom, pos.z)
	# Rocks dress AFTER seating (their faceted variant derives from the seated position).
	RockMeshBuilder.dress(inst, entry)
	# Cull range tracks the player's Render Distance so the scatter pop always hides in the fog at
	# whatever distance is being streamed.
	WorldBuilder.apply_distance_culling(inst, VideoSettings.cull_range(), WorldBuilder.VEG_VISIBILITY_MARGIN)
	VideoSettings.apply_object_shadows_to(inst)
	inst.add_to_group(ProfilerGroups.VEGETATION if layer >= 0 else ProfilerGroups.PROPS)
	# Tutorial island: grass/ferns/wildflowers are pure scenery (set before add_child so _ready reads it).
	if flowers_decorative and inst is HarvestableFlower:
		(inst as HarvestableFlower).decorative = true
	chunk.add_child(inst)
	return inst


## Pre-grown creeping vine STRANDS inside the chunk (no live VineSystem here — the scatter ships
## established vines instead). Each strand starts on a host and walks a nearest-neighbour CHAIN of
## nearby hosts, drawn as many short drooping segments with grapes on only a fraction of them
## (VineBuilder shapes it, VineLink renders it). The per-host start chance scales with the nearest
## partner's proximity and the host's growth height — the closer + taller the trees, the more vine.
## The biome at the strand midpoint decides the grape variety, exactly like the finite map.
func _build_vines(chunk: Node3D, hosts: Array[Node3D], rng: RandomNumberGenerator) -> void:
	var created: int = 0
	var used: Dictionary = {}
	for i in range(hosts.size()):
		if created >= MAX_VINES_PER_CHUNK:
			return
		var host: Node3D = hosts[i]
		if used.has(host):
			continue
		var partner: Node3D = _nearest_unused_host(host, hosts, used)
		if partner == null:
			continue
		var dist: float = host.position.distance_to(partner.position)
		var prox: float = clampf(1.0 - dist / VINE_HOST_REACH, 0.0, 1.0)
		var units: int = SceneAssetRegistry.growth_units_for(float(host.get_meta(SceneAssetRegistry.GROWTH_MULT_META, 0.0)))
		var height: float = clampf(float(units) / float(SceneAssetRegistry.GROWTH_UNITS_MAX), 0.0, 1.0)
		if rng.randf() > VINE_BASE_CHANCE * (0.45 + 0.55 * prox) * (0.45 + 0.55 * height):
			continue
		var chain: Array[Node3D] = _walk_vine_chain(host, hosts, used)
		if chain.size() < 2:
			continue
		for h: Node3D in chain:
			used[h] = true
		_spawn_strand(chunk, chain, rng)
		created += 1


## Walks a creeping chain of hosts from `start`: hop to the nearest not-yet-used host within reach,
## up to VineBuilder.MAX_CHAIN_HOSTS (a denser, closer thicket yields a longer chain). `used` is
## left untouched — the caller commits the chain only if it builds a strand.
func _walk_vine_chain(start: Node3D, hosts: Array[Node3D], used: Dictionary) -> Array[Node3D]:
	var chain: Array[Node3D] = [start]
	var local_used: Dictionary = used.duplicate()
	local_used[start] = true
	var current: Node3D = start
	while chain.size() < VineBuilder.MAX_CHAIN_HOSTS:
		var next: Node3D = _nearest_unused_host(current, hosts, local_used)
		if next == null:
			break
		local_used[next] = true
		chain.append(next)
		current = next
	return chain


## The nearest host to `from` within VINE_HOST_REACH that isn't in `used` (or null). Positions are
## chunk-local, which equals world here (chunks sit at the map origin).
func _nearest_unused_host(from: Node3D, hosts: Array[Node3D], used: Dictionary) -> Node3D:
	var best: Node3D = null
	var best_sq: float = VINE_HOST_REACH * VINE_HOST_REACH
	for other: Node3D in hosts:
		if other == from or used.has(other):
			continue
		var d_sq: float = from.position.distance_squared_to(other.position)
		if d_sq < best_sq:
			best_sq = d_sq
			best = other
	return best


## Instantiates one creeping VineLink strand over `chain`, shaped deterministically from `rng`.
func _spawn_strand(chunk: Node3D, chain: Array[Node3D], rng: RandomNumberGenerator) -> void:
	var link: VineLink = VINE_LINK_SCENE.instantiate() as VineLink
	if link == null:
		return
	var anchors: PackedVector3Array = PackedVector3Array()
	for h: Node3D in chain:
		anchors.push_back(_vine_anchor(h))
	var mid_host: Node3D = chain[chain.size() / 2]
	link.grape_item = BiomeData.grape_item(BiomeMap.biome_at(seed_value, mid_host.position.x, mid_host.position.z))
	chunk.add_child(link)
	var seeded: RandomNumberGenerator = RandomNumberGenerator.new()
	seeded.seed = int(rng.randi())
	var path: PackedVector3Array = VineBuilder.build_path(anchors, seeded)
	link.set_strand(path, VineBuilder.bearing_flags(path.size() - 1))
	link.set_level(rng.randi_range(1, SceneAssetRegistry.GROWTH_UNITS_MAX))
	WorldBuilder.apply_distance_culling(link, VideoSettings.cull_range(), WorldBuilder.VEG_VISIBILITY_MARGIN)
	link.add_to_group(ProfilerGroups.VEGETATION)


## A host's vine anchor: a little over half way up its visual bounds, like VineSystem.
func _vine_anchor(host: Node3D) -> Vector3:
	var top: float = 0.0
	for mi: Node in host.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance: MeshInstance3D = mi as MeshInstance3D
		if mesh_instance and mesh_instance.mesh:
			top = maxf(top, mesh_instance.position.y + mesh_instance.mesh.get_aabb().end.y)
	return host.position + Vector3(0.0, maxf(0.6, top * host.scale.y * 0.55), 0.0)


# ── Dungeon portals ──────────────────────────────────────────────────────────────

## Drops any region portals whose position lands inside this chunk. Regions are far
## larger than chunks, so checking the chunk's region and its neighbours covers every
## portal that could fall here; the inside-bounds test keeps each portal owned by
## exactly one chunk.
func _build_portals(chunk: Node3D, coords: Vector2i) -> void:
	var origin_x: float = float(coords.x) * CHUNK_SIZE
	var origin_z: float = float(coords.y) * CHUNK_SIZE
	var center_region: Vector2i = RoadNetwork.region_of(origin_x + CHUNK_SIZE * 0.5, origin_z + CHUNK_SIZE * 0.5)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var rx: int = center_region.x + dx
			var rz: int = center_region.y + dz
			var pos: Vector2 = RoadNetwork.portal_in_region(seed_value, rx, rz)
			if pos == Vector2.INF:
				continue
			if pos.x < origin_x or pos.x >= origin_x + CHUNK_SIZE \
					or pos.y < origin_z or pos.y >= origin_z + CHUNK_SIZE:
				continue
			var portal: Portal = PORTAL_SCENE.instantiate() as Portal
			if portal == null:
				continue
			portal.target_map_id = ProceduralMapRegistry.make_infinite_dungeon_id(
				seed_value, RoadNetwork.portal_dungeon_index(rx, rz))
			portal.target_spawn = &"DefaultSpawn"
			chunk.add_child(portal)
			portal.position = Vector3(pos.x,
				BiomeMap.surface_height_at(seed_value, pos.x, pos.y) + GROUND_CLEARANCE, pos.y)


# ── Biome structures (landmark buildings, linked by the road web) ──────────────────

## Drops a biome's landmark structure at any road waypoint that rolls one and lands inside this
## chunk. Mirrors _build_portals' region-neighbourhood scan + inside-bounds ownership test so each
## structure belongs to exactly one chunk. The structure type is drawn (weighted) from the
## structures table of the biome AT the waypoint, so it always suits its surroundings; the road
## network already connects waypoint to waypoint, so the roads run between the structures.
func _build_structures(chunk: Node3D, coords: Vector2i) -> void:
	var origin_x: float = float(coords.x) * CHUNK_SIZE
	var origin_z: float = float(coords.y) * CHUNK_SIZE
	var center_region: Vector2i = RoadNetwork.region_of(origin_x + CHUNK_SIZE * 0.5, origin_z + CHUNK_SIZE * 0.5)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var rx: int = center_region.x + dx
			var rz: int = center_region.y + dz
			var pos: Vector2 = RoadNetwork.structure_in_region(seed_value, rx, rz)
			if pos == Vector2.INF:
				continue
			if pos.x < origin_x or pos.x >= origin_x + CHUNK_SIZE \
					or pos.y < origin_z or pos.y >= origin_z + CHUNK_SIZE:
				continue
			var biome: int = BiomeMap.biome_at(seed_value, pos.x, pos.y)
			var table: Array = ZoneProfiles.structures(biome)
			if table.is_empty():
				continue
			var h: float = BiomeMap.surface_height_at(seed_value, pos.x, pos.y)
			# Never drop a building into a biome's surface water.
			if BiomeData.has_water(biome) and h < BiomeData.water_level(biome) * BiomeMap.active_base_scale():
				continue
			var structure_id: StringName = ZoneProfiles.pick_structure(table, RoadNetwork.structure_pick01(seed_value, rx, rz))
			# Player-built structure: spawn the merged single-mesh build (no extra STRUCTURE_SCALE — it is
			# authored at real scale; its own seat_sink / cull_mult apply). Else fall through to a preset scene.
			var building: BuildingDefinition = BuildingRegistry.get_building(structure_id)
			if building != null:
				var binst: Node3D = BuildingMeshMerger.instance(building)
				if binst == null:
					continue
				binst.position = Vector3(pos.x, h - building.seat_sink, pos.y)
				binst.rotation.y = RoadNetwork.structure_angle(seed_value, rx, rz)
				binst.add_to_group(ProfilerGroups.BUILDINGS)
				WorldBuilder.apply_distance_culling(binst, VideoSettings.cull_range() * building.cull_mult, WorldBuilder.VEG_VISIBILITY_MARGIN)
				VideoSettings.apply_object_shadows_to(binst)
				chunk.add_child(binst)
				continue
			var scene_path: String = ZoneProfiles.structure_scene(structure_id)
			if scene_path == "":
				continue
			var scene: PackedScene = _load_scene(scene_path)
			if scene == null:
				continue
			var inst: Node3D = scene.instantiate() as Node3D
			if inst == null:
				continue
			inst.position = Vector3(pos.x, h - STRUCTURE_SINK, pos.y)
			inst.rotation.y = RoadNetwork.structure_angle(seed_value, rx, rz)
			inst.scale = Vector3.ONE * STRUCTURE_SCALE
			inst.add_to_group(ProfilerGroups.BUILDINGS)
			WorldBuilder.apply_distance_culling(inst, VideoSettings.cull_range() * STRUCTURE_CULL_MULT, WorldBuilder.VEG_VISIBILITY_MARGIN)
			VideoSettings.apply_object_shadows_to(inst)
			chunk.add_child(inst)


# ── Ambient creatures (wandering NPCs, horses + biome wildlife) ────────────────────

## Scatters a few wandering creatures into the chunk on flat, traversable, dry ground (off roads),
## so the endless world is populated across every biome. Deterministic per chunk; bounded to a
## couple of NPCs, at most one horse, and a little biome-gated wildlife (deer/fox/stag/wolf in
## Highlands / Meadow). Creatures are children of the chunk, so they're freed when it unloads (a
## ridden horse reparents itself onto the shell first, so a ride out of the chunk is safe). Done
## inline (not amortised) since it's only a handful of instances per chunk.
func _build_creatures(chunk: Node3D, coords: Vector2i) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = (seed_value * 2654435761) ^ (coords.x * 40503) ^ (coords.y * 1073676287)
	var origin_x: float = float(coords.x) * CHUNK_SIZE
	var origin_z: float = float(coords.y) * CHUNK_SIZE
	var table: Array = NPCData.path_table()
	var creature_tables: Dictionary = ZoneData.creature_spawn_tables()
	var npcs: int = 0
	var horse_placed: bool = false
	var wildlife: int = 0
	for _i in range(CREATURE_ATTEMPTS):
		if npcs >= MAX_NPCS_PER_CHUNK and horse_placed and wildlife >= MAX_WILDLIFE_PER_CHUNK:
			break
		var x: float = origin_x + rng.randf_range(CREATURE_MARGIN, CHUNK_SIZE - CREATURE_MARGIN)
		var z: float = origin_z + rng.randf_range(CREATURE_MARGIN, CHUNK_SIZE - CREATURE_MARGIN)
		if not _is_flat_traversable(x, z):
			continue
		var pos: Vector3 = Vector3(x, BiomeMap.height_at(seed_value, x, z), z)
		# Wildlife belongs to specific biomes (Highlands / Meadow): roll it first where the biome
		# under the spot carries a creature table, so those biomes read as alive with animals.
		var biome_table: Array = creature_tables.get(BiomeMap.biome_at(seed_value, x, z), [])
		if wildlife < MAX_WILDLIFE_PER_CHUNK and not biome_table.is_empty() and rng.randf() < WILDLIFE_CHANCE:
			_spawn_creature(chunk, pos, rng, biome_table[rng.randi() % biome_table.size()])
			wildlife += 1
		elif not horse_placed and rng.randf() < HORSE_CHANCE:
			_spawn_horse(chunk, pos, rng)
			horse_placed = true
		elif npcs < MAX_NPCS_PER_CHUNK and not table.is_empty():
			_spawn_chunk_npc(chunk, pos, table[rng.randi() % table.size()])
			npcs += 1


## True when (x, z) is off-road, above any biome water line, and flat enough in all four directions
## to be walkable ground (so creatures don't spawn on cliffs, roads, or in lakes).
func _is_flat_traversable(x: float, z: float) -> bool:
	if RoadNetwork.path_mask_at(seed_value, x, z) > 0.05:
		return false
	var biome: int = BiomeMap.biome_at(seed_value, x, z)
	var h: float = BiomeMap.height_at(seed_value, x, z)
	if BiomeData.has_water(biome) and h < BiomeData.water_level(biome) * BiomeMap.active_base_scale():
		return false
	for off: Vector2 in [Vector2(FLAT_SAMPLE_STEP, 0.0), Vector2(-FLAT_SAMPLE_STEP, 0.0),
			Vector2(0.0, FLAT_SAMPLE_STEP), Vector2(0.0, -FLAT_SAMPLE_STEP)]:
		var hn: float = BiomeMap.height_at(seed_value, x + off.x, z + off.y)
		if absf(hn - h) / FLAT_SAMPLE_STEP > FLAT_MAX_RISE:
			return false
	return true


func _spawn_horse(chunk: Node3D, pos: Vector3, rng: RandomNumberGenerator) -> void:
	# 50/50 white / brown — the two new horse GLB models, dressed via the shared "model" seam.
	var horse_id: StringName = &"creature_horse_white" if rng.randf() < 0.5 else &"creature_horse_brown"
	var horse: Node3D = _instantiate_creature(horse_id)
	if horse == null:
		return
	horse.position = pos
	horse.rotation.y = rng.randf() * TAU
	chunk.add_child(horse)
	WorldBuilder.apply_distance_culling(horse, WorldBuilder.NPC_VISIBILITY_RANGE, WorldBuilder.VEG_VISIBILITY_MARGIN)
	VideoSettings.apply_object_shadows_to(horse)


## Spawns one wandering, animated wildlife creature (deer/fox/stag/wolf) of the given catalogue id,
## dressed + animated like the dev-menu placements. Child of the chunk (freed on unload), like the
## NPCs and horses.
func _spawn_creature(chunk: Node3D, pos: Vector3, rng: RandomNumberGenerator, asset_id: StringName) -> void:
	var creature: Node3D = _instantiate_creature(asset_id)
	if creature == null:
		return
	creature.position = pos
	creature.rotation.y = rng.randf() * TAU
	chunk.add_child(creature)
	WorldBuilder.apply_distance_culling(creature, WorldBuilder.NPC_VISIBILITY_RANGE, WorldBuilder.VEG_VISIBILITY_MARGIN)
	VideoSettings.apply_object_shadows_to(creature)


## Instantiates a creature/horse catalogue asset and dresses its GLB through the shared "model" seam
## (ModelMeshBuilder), so the streamed animal shows + animates the same art as the dev-menu
## placements. Returns null on a bad id / unloadable scene. The Creature / Horse script is kept, so
## _ready finds the dressed "Model" and animates it.
func _instantiate_creature(asset_id: StringName) -> Node3D:
	var entry: Dictionary = SceneAssetRegistry.get_entry(asset_id)
	if entry.is_empty() or not entry.has("scene"):
		return null
	var scene: PackedScene = _load_scene(String(entry.scene))
	if scene == null:
		return null
	var inst: Node3D = scene.instantiate() as Node3D
	if inst == null:
		return null
	inst.scale = Vector3.ONE * float(entry.get("scale", 1.0))
	ModelMeshBuilder.dress(inst, entry)
	return inst


## Seeds a few swimming marine creatures into an island OCEAN chunk: at deterministic spots with enough
## water column, picks a depth-appropriate species and drops it mid-water with a SwimMover. Mirrors
## _build_creatures' bounded, deterministic, per-chunk pattern (so the sea is alive but cheap).
func _build_aquatic_creatures(chunk: Node3D, coords: Vector2i) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = (seed_value * 2246822519) ^ (coords.x * 3266489917) ^ (coords.y * 668265263)
	var origin_x: float = float(coords.x) * CHUNK_SIZE
	var origin_z: float = float(coords.y) * CHUNK_SIZE
	var placed: int = 0
	for _i in range(AQUATIC_ATTEMPTS):
		if placed >= MAX_AQUATIC_PER_CHUNK:
			break
		var x: float = origin_x + rng.randf_range(AQUATIC_MARGIN, CHUNK_SIZE - AQUATIC_MARGIN)
		var z: float = origin_z + rng.randf_range(AQUATIC_MARGIN, CHUNK_SIZE - AQUATIC_MARGIN)
		var surf: float = WaterSurface.base_level_at(x, z)
		if not WaterSurface.has_water(surf):
			continue
		var seabed: float = BiomeMap.height_at(seed_value, x, z)
		if surf - seabed < AQUATIC_MIN_DEPTH:
			continue
		var asset_id: StringName = _aquatic_pick(BiomeMap.biome_at(seed_value, x, z), rng)
		if asset_id == &"":
			continue
		_spawn_aquatic(chunk, x, z, surf, seabed, rng, asset_id)
		placed += 1


## The aquatic species table for an ocean biome (fish/manta in the shallows + cove, dolphin/shark in the
## blue, whale/shark in the deep), or &"" for a non-ocean biome.
func _aquatic_pick(biome: int, rng: RandomNumberGenerator) -> StringName:
	var table: Array = []
	match biome:
		ZoneData.Territory.SHALLOW_OCEAN, ZoneData.Territory.LAGOON:
			table = [&"creature_fish", &"creature_fish_b", &"creature_manta"]
		ZoneData.Territory.OCEAN:
			table = [&"creature_dolphin", &"creature_fish", &"creature_shark", &"creature_manta"]
		ZoneData.Territory.DEEP_OCEAN:
			table = [&"creature_shark", &"creature_whale", &"creature_dolphin"]
		_:
			return &""
	return table[rng.randi() % table.size()]


## The small fish that shoal into schools rather than swimming solo.
const _SCHOOLING_FISH: Array[StringName] = [&"creature_fish", &"creature_fish_b"]
## A fish school is this many fish, packed within SCHOOL_RADIUS of the spot so they read as one shoal.
const SCHOOL_MIN: int = 4
const SCHOOL_MAX: int = 7
const SCHOOL_RADIUS: float = 4.0


## Drops one swimmer mid-water at (x, z) and attaches a SwimMover (bigger animals roam wider + faster).
## The little fish instead spawn as a tight SCHOOL (a small cluster milling together).
func _spawn_aquatic(chunk: Node3D, x: float, z: float, surf: float, seabed: float,
		rng: RandomNumberGenerator, asset_id: StringName) -> void:
	if asset_id in _SCHOOLING_FISH:
		_spawn_fish_school(chunk, x, z, surf, seabed, rng, asset_id)
		return
	var creature: Node3D = _instantiate_creature(asset_id)
	if creature == null:
		return
	var lo: float = seabed + 1.5
	var hi: float = surf - 1.5
	creature.position = Vector3(x, lerpf(lo, hi, rng.randf_range(0.3, 0.85)), z)
	creature.rotation.y = rng.randf() * TAU
	chunk.add_child(creature)
	WorldBuilder.apply_distance_culling(creature, WorldBuilder.NPC_VISIBILITY_RANGE, WorldBuilder.VEG_VISIBILITY_MARGIN)
	VideoSettings.apply_object_shadows_to(creature)
	var big: bool = asset_id == &"creature_whale" or asset_id == &"creature_shark"
	SwimMover.attach(creature, 90.0 if big else 55.0, 1.6 if big else 1.0)


## Spawns a shoal of `asset_id` fish packed around (x, z): each fish sits within SCHOOL_RADIUS of the
## centre with a tight SwimMover home, so they mill together as one school instead of scattering.
func _spawn_fish_school(chunk: Node3D, x: float, z: float, surf: float, seabed: float,
		rng: RandomNumberGenerator, asset_id: StringName) -> void:
	var count: int = rng.randi_range(SCHOOL_MIN, SCHOOL_MAX)
	var lo: float = seabed + 1.5
	var hi: float = surf - 1.5
	var band_y: float = lerpf(lo, hi, rng.randf_range(0.3, 0.8))   # the school shares a depth band
	for _f in range(count):
		var fish: Node3D = _instantiate_creature(asset_id)
		if fish == null:
			continue
		var off: Vector2 = Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * SCHOOL_RADIUS
		var fy: float = clampf(band_y + rng.randf_range(-1.0, 1.0), lo, hi)
		fish.position = Vector3(x + off.x, fy, z + off.y)
		fish.rotation.y = rng.randf() * TAU
		chunk.add_child(fish)
		WorldBuilder.apply_distance_culling(fish, WorldBuilder.NPC_VISIBILITY_RANGE, WorldBuilder.VEG_VISIBILITY_MARGIN)
		VideoSettings.apply_object_shadows_to(fish)
		SwimMover.attach(fish, 14.0, 1.0)   # tight home radius keeps the shoal together


## Spawns and configures one wandering villager from a path-table entry (id/name/guild/barks). Props
## are set before add_child so NPCInteractable._ready tints it to its guild; a WanderMover is added
## after it enters the tree so it strolls.
func _spawn_chunk_npc(chunk: Node3D, pos: Vector3, def: Dictionary) -> void:
	var npc: Node3D = NPC_SCENE.instantiate() as Node3D
	if npc == null:
		return
	npc.npc_id = String(def.get("id", ""))
	npc.npc_name = String(def.get("name", ""))
	npc.guild = def.get("guild", ZoneData.Guild.SHADOW_LEGION)
	npc.barks = PackedStringArray(def.get("barks", []))
	npc.position = pos
	npc.add_to_group(ProfilerGroups.NPCS)
	chunk.add_child(npc)
	WorldBuilder.apply_distance_culling(npc, WorldBuilder.NPC_VISIBILITY_RANGE, WorldBuilder.VEG_VISIBILITY_MARGIN)
	VideoSettings.apply_object_shadows_to(npc)
	var mesh_root: Node3D = npc.get_node_or_null("MeshRoot") as Node3D
	WanderMover.attach(npc, mesh_root, 14.0, 1.1)


func _load_scene(path: String) -> PackedScene:
	if _scene_cache.has(path):
		return _scene_cache[path]
	var scene: PackedScene = load(path) as PackedScene
	if scene == null:
		push_warning("ChunkManager: could not load scene " + path)
		return null
	_scene_cache[path] = scene
	return scene
