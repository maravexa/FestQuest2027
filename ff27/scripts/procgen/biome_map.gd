## BiomeMap — the painted biome field behind the infinite overworld.
##
## Proper biome generation: the world starts as a FLAT plane with no zones; biomes are
## painted onto it in freeform organic shapes (domain-warped cellular noise — each
## warped cell is one biome blob); and only THEN is height derived, with each biome's
## own height variables driving how much the plane deforms under it. Painting strictly
## precedes deformation.
##
## Every function here is PURE on (seed, world position): no per-chunk state feeds the
## terrain shape, so adjacent chunks sampling the same world position always agree and
## chunk borders are seamless by construction.
##
##   biome_at()         — the single biome owning a position (organic blob borders).
##   biome_weights_at() — the blended biome influences around a position. Each biome's
##                        blend_hardness (BiomeData) sharpens its falloff: soft biomes
##                        (Meadow, Bog) melt into neighbours over the whole kernel
##                        radius, hard ones (City, Badlands) snap over a few units.
##   height_at()        — Σ weight × (biome base_height + fbm × biome slope), with each
##                        biome's hill_frequency scaling the noise — flats stay flat,
##                        mountains get mountains, and the base-height gap between two
##                        biomes ramps smoothly across their wide blended border.
##   ground_color_at()  — the weight-blended biome ground colour (pre slope/snow
##                        treatment, which the chunk mesh builder applies).
class_name BiomeMap

## Average biome blob size in world units (cellular cell size = 1 / frequency). Sized so each biome
## is large enough that the player spends a long time crossing a single one — doubled again to
## ~3800u (was 1900u) in the "biomes 2× larger" pass. WARP_AMPLITUDE and BLEND_SAMPLE_SPACING scale
## up with it so the organic coastlines and border feathering stay proportional at the new scale.
const REGION_FREQUENCY: float = 1.0 / 3800.0
## Domain warp bends the cell borders into organic coastlines instead of straight
## Voronoi walls. Scaled with the cell size (≈0.29 × cell) to keep borders equally wavy.
const WARP_AMPLITUDE: float = 1100.0
## Radius of the 3×3 blend kernel — the widest a soft biome border can feather. Widened ~5× (was
## 60u) in the "much wider blending" pass so neighbouring biomes melt — colour AND elevation — over
## a broad band rather than a narrow seam: standing at a border, the paint gradients and the
## height ramp between the two biomes now span hundreds of units instead of tens.
const BLEND_SAMPLE_SPACING: float = 300.0
## Base frequency of the shared hill noise (each biome scales it by hill_frequency). Lowered
## from 0.004 so hill features are broader and the slopes between them are gentler — keeps the
## per-biome `slope` (hilliness) readable without aliasing into single-vertex spikes (paired with
## the softer fractal_gain below).
const HILL_FREQUENCY: float = 0.003
## How strongly blend_hardness sharpens a biome's border falloff (weight exponent).
const HARDNESS_EXPONENT_SPAN: float = 5.0

## Path auto-leveling: where a road runs (RoadNetwork.path_mask_at > 0) the terrain is eased
## toward a locally smoothed grade so the road sits on gentler, less jagged ground — but NOT made
## flat: a fraction of the organic unevenness is always kept so a path still feels natural. Applied
## by surface_height_at(), which every ground-surface consumer (mesh, collision, placement) reads.
## PATH_LEVEL_STRENGTH — how strongly full road coverage pulls toward the smoothed grade (0 = off,
##   1 = fully smoothed). 0.72 keeps ~28% of the surrounding bumpiness on the road.
## PATH_SMOOTH — within that pull, how far the height eases toward the 4-neighbour average (the
##   "smoothing" — removes small bumps while preserving the macro hillside slope).
## PATH_SMOOTH_RADIUS — world-unit offset of those neighbour samples (the smoothing kernel size).
const PATH_LEVEL_STRENGTH: float = 0.72
const PATH_SMOOTH: float = 0.85
const PATH_SMOOTH_RADIUS: float = 16.0

## Blend kernel: centre weighted 4, edges 2, corners 1 (sums to 16).
const _KERNEL: Array = [
	[Vector2(0, 0), 4.0],
	[Vector2(1, 0), 2.0], [Vector2(-1, 0), 2.0], [Vector2(0, 1), 2.0], [Vector2(0, -1), 2.0],
	[Vector2(1, 1), 1.0], [Vector2(1, -1), 1.0], [Vector2(-1, 1), 1.0], [Vector2(-1, -1), 1.0],
]
const _KERNEL_TOTAL: float = 16.0

## Cached noise instances + weighted roster, rebuilt when the seed changes.
static var _seed_cached: int = 0
static var _ready_for_seed: bool = false
static var _cell_noise: FastNoiseLite = null
static var _hill_noise: FastNoiseLite = null
static var _roster: Array = []
## Guards the one-time cache rebuild in _ensure(). The cache is warmed on the main thread
## (prewarm) before any background chunk worker runs, but multiple STREAMING workers now read these
## statics concurrently, so the rebuild itself must be single-flighted to stay safe.
static var _ensure_mutex: Mutex = Mutex.new()

## The active map's generation config (biome roster + height/size presets), set by InfiniteMap
## from its map id when it loads. Null = the default config (every biome, normal shape) — so
## the plain `infinite_<seed>` maps generate exactly as before.
static var _active_config: MapGenConfig = null


## Installs the active generation config (and forces the cached noise/roster to rebuild for
## it). Called by InfiniteMap before its chunk children read the seed.
static func set_active_config(config: MapGenConfig) -> void:
	_active_config = config
	_ready_for_seed = false


## The active config, or a fresh default when none is set.
static func _cfg() -> MapGenConfig:
	return _active_config if _active_config != null else MapGenConfig.new(_seed_cached)


## The active height preset's base-height multiplier (1.0 by default). Water levels scale by
## this so the surface water tracks the (preset-scaled) terrain — superflat worlds drain dry,
## exaggerated ones flood their deeper valleys.
static func active_base_scale() -> float:
	return _cfg().base_scale()


## Warms the seed's noise/roster caches on the calling thread. ChunkManager calls this on the main
## thread before starting the streaming workers, so the workers only ever READ the warm caches.
static func prewarm(seed_value: int) -> void:
	_ensure(seed_value)


static func _ensure(seed_value: int) -> void:
	if _ready_for_seed and _seed_cached == seed_value:
		return
	# Double-checked: only one thread rebuilds; concurrent readers wait, then see the warm cache.
	_ensure_mutex.lock()
	if _ready_for_seed and _seed_cached == seed_value:
		_ensure_mutex.unlock()
		return
	# Publish NOT-ready until the caches are fully (re)built, so a concurrent fast-path reader blocks
	# on the mutex instead of seeing a half-built cache. _seed_cached is set now because _cfg() reads
	# it during the build below; _ready_for_seed flips true only at the very end.
	_ready_for_seed = false
	_seed_cached = seed_value

	# Biome size preset scales the cell frequency (bigger cells = lower frequency); the warp
	# scales with the cell size so the coastlines stay equally organic at any biome size.
	var size_mult: float = _cfg().size_freq_mult()

	_cell_noise = FastNoiseLite.new()
	_cell_noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	_cell_noise.seed = seed_value
	_cell_noise.frequency = REGION_FREQUENCY * size_mult
	_cell_noise.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
	_cell_noise.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE
	_cell_noise.domain_warp_enabled = true
	_cell_noise.domain_warp_type = FastNoiseLite.DOMAIN_WARP_SIMPLEX
	_cell_noise.domain_warp_amplitude = WARP_AMPLITUDE / size_mult
	_cell_noise.domain_warp_frequency = REGION_FREQUENCY * size_mult * 1.6

	_hill_noise = FastNoiseLite.new()
	_hill_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_hill_noise.seed = seed_value + 7
	_hill_noise.frequency = HILL_FREQUENCY
	_hill_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	# 3 octaves (was 4) with a softer gain: the finest 4th octave's wavelength was close to
	# the chunk vertex spacing (~8u), so it aliased into single-vertex spikes. Dropping it and
	# easing the high-octave gain rolls the terrain into smoother, less jagged slopes.
	_hill_noise.fractal_octaves = 3
	# Softer gain (was 0.45) so the higher octaves contribute less, rounding the terrain into
	# smoother slopes — the "even smoother terrain" half of the slope-reduction pass.
	_hill_noise.fractal_gain = 0.4

	# Weighted roster: each ENABLED biome appears roster_weight×10 times, so the cellular cell
	# value indexes biomes proportionally to their claim on the world. The config's biome mask
	# selects which biomes may appear (the map-maker's add/remove-biomes control).
	var cfg: MapGenConfig = _cfg()
	_roster = []
	for territory: int in BiomeData.all_biomes():
		if not cfg.biome_enabled(territory):
			continue
		var copies: int = maxi(1, int(round(float(BiomeData.params(territory).get("roster_weight", 1.0)) * 10.0)))
		for _i in range(copies):
			_roster.append(territory)
	# A roster can never be empty (a world with no biomes paints nothing) — fall back to all.
	if _roster.is_empty():
		for territory: int in BiomeData.all_biomes():
			_roster.append(territory)
	# Caches fully built — publish ready last, then release the lock.
	_ready_for_seed = true
	_ensure_mutex.unlock()


## The biome (ZoneData.Territory id) owning world position (x, z).
static func biome_at(seed_value: int, x: float, z: float) -> int:
	_ensure(seed_value)
	# The cellular cell value is a constant pseudo-random in [-1, 1] per warped cell —
	# one stable pick per biome blob.
	var v: float = _cell_noise.get_noise_2d(x, z)
	var idx: int = clampi(int((v * 0.5 + 0.5) * float(_roster.size())), 0, _roster.size() - 1)
	return _roster[idx]


## Blended biome influences around (x, z): Territory id -> weight (weights sum to 1).
## Sampled on a 3×3 kernel, then each biome's share is raised by an exponent driven by
## its blend_hardness and renormalised — hard biomes' influence collapses quickly off
## their home turf, so their borders read abrupt; soft biomes feather out.
static func biome_weights_at(seed_value: int, x: float, z: float) -> Dictionary:
	var raw: Dictionary = {}
	for sample: Array in _KERNEL:
		var off: Vector2 = (sample[0] as Vector2) * BLEND_SAMPLE_SPACING
		var b: int = biome_at(seed_value, x + off.x, z + off.y)
		raw[b] = float(raw.get(b, 0.0)) + float(sample[1])
	var sharpened: Dictionary = {}
	var total: float = 0.0
	for b: int in raw:
		var w: float = float(raw[b]) / _KERNEL_TOTAL
		var exponent: float = 1.0 + BiomeData.blend_hardness(b) * HARDNESS_EXPONENT_SPAN
		var sw: float = pow(w, exponent)
		sharpened[b] = sw
		total += sw
	for b: int in sharpened:
		sharpened[b] = float(sharpened[b]) / total
	return sharpened


## Terrain height at (x, z): the flat plane deformed per biome — each contributing
## biome adds (base_height + fbm × slope) at its own hill_frequency, mixed by the blend
## weights. Mostly-flat biomes stay flat, and the base-height gap to a neighbour ramps
## smoothly across the wide blended border.
static func height_at(seed_value: int, x: float, z: float) -> float:
	var weights: Dictionary = biome_weights_at(seed_value, x, z)
	return _height_for_weights(seed_value, x, z, weights)


## The GROUND-SURFACE height: the raw biome height, then auto-leveled where a road runs over it.
## This is what every consumer that places something ON the ground should call (mesh build,
## collision, object placement, the player's ground sampler) so they all agree with the leveled
## road. height_at() stays the raw primitive the leveling samples (no recursion).
static func surface_height_at(seed_value: int, x: float, z: float) -> float:
	var h: float = height_at(seed_value, x, z)
	var m: float = RoadNetwork.path_mask_at(seed_value, x, z)
	if m <= 0.0:
		return h
	return level_height(seed_value, x, z, h, m)


## Applies the path leveling to a precomputed raw height `h` and road coverage `m` (0–1) at (x, z).
## Eases the height toward the 4-neighbour average (smoothing that preserves the macro hillside
## slope), gated by road coverage and PATH_LEVEL_STRENGTH so a fraction of the unevenness is kept.
## Split out so the chunk mesh builder can reuse the raw height it already sampled.
static func level_height(seed_value: int, x: float, z: float, h: float, m: float) -> float:
	if m <= 0.0:
		return h
	var r: float = PATH_SMOOTH_RADIUS
	var avg: float = 0.25 * (
		height_at(seed_value, x + r, z) + height_at(seed_value, x - r, z)
		+ height_at(seed_value, x, z + r) + height_at(seed_value, x, z - r))
	var smoothed: float = lerpf(h, avg, PATH_SMOOTH)
	return lerpf(h, smoothed, clampf(m, 0.0, 1.0) * PATH_LEVEL_STRENGTH)


## height_at for a precomputed weight set — lets the chunk mesh builder reuse one
## biome_weights_at call for height AND colour.
static func _height_for_weights(seed_value: int, x: float, z: float, weights: Dictionary) -> float:
	_ensure(seed_value)
	# Height preset scales every biome's base height and noise amplitude (superflat → extreme).
	var cfg: MapGenConfig = _cfg()
	var base_scale: float = cfg.base_scale()
	var amp_scale: float = cfg.amp_scale()
	var h: float = 0.0
	for b: int in weights:
		var p: Dictionary = BiomeData.params(b)
		var hf: float = float(p.get("hill_frequency", 1.0))
		var n: float = _hill_noise.get_noise_2d(x * hf, z * hf)
		# base_height (the biome's "height") sets where it sits; slope is its hilliness about that
		# baseline. Blending both by the wide kernel weights turns a base-height difference between
		# two biomes into a smooth elevation ramp across their (now broad) shared border.
		h += float(weights[b]) * (float(p.get("base_height", 5.0)) * base_scale + n * float(p.get("slope", 10.0)) * amp_scale)
	return h


## The blended biome ground colour at (x, z) (before slope/snow/path treatment).
static func ground_color_at(seed_value: int, x: float, z: float) -> Color:
	return _color_for_weights(biome_weights_at(seed_value, x, z))


## ground_color_at for a precomputed weight set.
static func _color_for_weights(weights: Dictionary) -> Color:
	var c: Color = Color(0.0, 0.0, 0.0)
	for b: int in weights:
		var ground: Color = BiomeData.params(b).get("ground_color", Color(0.4, 0.5, 0.3))
		c += ground * float(weights[b])
	return c
