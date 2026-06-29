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
##   biome_weights_at() — the blended biome influences around a position (a CONTINUOUS bilinear
##                        blend of the discrete biome field, so height/colour ramp smoothly across
##                        borders instead of stair-stepping). Each biome's blend_hardness (BiomeData)
##                        sharpens its falloff: soft biomes (Meadow, Bog) melt into neighbours over
##                        the whole lattice cell, hard ones (City, Badlands) snap over a few units.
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
## Cell size (world units) of the world-fixed lattice the biome blend interpolates over — i.e. the
## width of the band a soft biome border feathers across (colour AND elevation). At 300u neighbouring
## biomes melt over a broad band rather than a narrow seam; biome_weights_at bilinearly blends the
## four lattice corners around a position, so the blend is smooth and CONTINUOUS (no stair-stepping).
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

## The biome height/colour blend is a CONTINUOUS bilinear interpolation of the discrete biome field
## over a world-fixed lattice of cell size BLEND_SAMPLE_SPACING (see biome_weights_at) — there is no
## fixed-coefficient kernel any more: a fixed kernel made the blend weights piecewise-CONSTANT, which
## stair-stepped the blended base-height into single-vertex spikes/cliffs at every biome border (the
## big base-height gaps between biomes made each step several units tall). That is what made the
## streamed map read low-poly and jagged next to the bilinear finite map.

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

## When true, the field is the radial ISLAND map (a finite island at the origin ringed by infinite
## ocean) rather than the cellular biome map: every public field function below delegates to
## IslandOceanProvider. Set by IslandMap; cleared by set_active_config (so loading any infinite map
## resets it). RoadNetwork also reads this to switch its roads/portals/structures off on the island.
static var _island_mode: bool = false


## Switches the field to (or from) the radial island provider. Called by IslandMap before its chunk
## children read the seed.
static func set_island_mode(on: bool) -> void:
	_island_mode = on


## True while the island map's radial field is active (read by RoadNetwork to disable its network).
static func is_island_mode() -> bool:
	return _island_mode

## The active global generation profile (the moddable tuning knobs). Eagerly constructed so its
## defaults — which equal the historical consts in this file — are live on the main thread before
## any worker reads it. A mod's BiomeProfileSet may replace it via apply_profile_set().
static var _gen: TerrainGenProfile = TerrainGenProfile.new()
## The active render quality tier (TerrainGenProfile.QUALITY_*), resolved ONCE on the main thread
## (set_quality) and read lock-free by workers. HIGH = full-detail generation; lower tiers swap in
## the cheap "artsy fallbacks". The tier is a render setting only — never encoded in the map id.
static var _quality: int = TerrainGenProfile.QUALITY_DEFAULT


## Installs a mod's biome + global generation overrides. Call on the MAIN THREAD before pre-warm
## (a null/empty set leaves the built-in defaults). Forces the noise/roster cache to rebuild.
static func apply_profile_set(profile_set: BiomeProfileSet) -> void:
	if profile_set == null:
		return
	BiomeData.set_overrides(profile_set.to_param_overrides())
	if profile_set.gen != null:
		_gen = profile_set.gen
	_ready_for_seed = false


## The active global generation profile (never null).
static func gen_profile() -> TerrainGenProfile:
	return _gen


## Sets the render quality tier (artsy fallback). Rebuilds the noise cache if it changes. Call on
## the main thread before pre-warm; workers then read the fixed tier lock-free.
static func set_quality(tier: int) -> void:
	var t: int = clampi(tier, 0, TerrainGenProfile.QUALITY_HIGH)
	if t == _quality:
		return
	_quality = t
	_ready_for_seed = false


## The active render quality tier (read lock-free by workers — fixed before pre-warm).
static func quality() -> int:
	return _quality


## Installs the active generation config (and forces the cached noise/roster to rebuild for
## it). Called by InfiniteMap before its chunk children read the seed.
static func set_active_config(config: MapGenConfig) -> void:
	_active_config = config
	_island_mode = false  # an infinite map is being installed — leave island mode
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
	_hill_noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	# Frequency / octaves / gain come from the moddable global profile; the defaults equal the
	# historical consts (3 octaves, gain 0.4, freq 0.003 — already de-spiked from 4/0.45/0.004).
	# The octave count drops a step at lower quality tiers (the artsy fallback): fewer noise
	# samples per height for a smoother, cheaper field when we run up on compute limits.
	_hill_noise.frequency = _gen.hill_frequency
	_hill_noise.fractal_octaves = _gen.fbm_octaves_for(_quality)
	_hill_noise.fractal_gain = _gen.fbm_gain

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
	if _island_mode:
		return IslandOceanProvider.biome_at(seed_value, x, z)
	_ensure(seed_value)
	# The cellular cell value is a constant pseudo-random in [-1, 1] per warped cell —
	# one stable pick per biome blob.
	var v: float = _cell_noise.get_noise_2d(x, z)
	var idx: int = clampi(int((v * 0.5 + 0.5) * float(_roster.size())), 0, _roster.size() - 1)
	return _roster[idx]


## Blended biome influences around (x, z): Territory id -> weight (weights sum to 1).
##
## A CONTINUOUS bilinear blend of the discrete biome field over a world-fixed lattice (cell size
## BLEND_SAMPLE_SPACING): the four lattice corners around (x, z) each vote their biome, weighted by
## the smootherstep'd fractional position within the cell. A corner's weight eases to zero — with
## ZERO slope — exactly as (x, z) crosses its lattice line, so the weight of every biome is a smooth
## (C1) function of position. The height and colour that blend through these weights therefore ramp
## smoothly across biome borders. (The old fixed-coefficient 3×3 kernel voted in binary — each sample
## fully one biome — so its weights were piecewise-constant and the blended base-height stair-stepped
## into spikes; see the lattice note above.) Each biome's blend_hardness still sharpens its falloff
## (weight exponent) — hard biomes collapse off their turf so borders read abrupt — and the weights
## are renormalised to sum 1.
static func biome_weights_at(seed_value: int, x: float, z: float) -> Dictionary:
	if _island_mode:
		return IslandOceanProvider.biome_weights_at(seed_value, x, z)
	var s: float = BLEND_SAMPLE_SPACING
	var gx: float = x / s
	var gz: float = z / s
	var i0: int = int(floor(gx))
	var j0: int = int(floor(gz))
	# Smootherstep the in-cell fractions so the corner weights are C1 (zero slope at the lattice
	# lines) — no kink in the blended surface as (x, z) crosses from one lattice cell to the next.
	var fx: float = gx - float(i0)
	var fz: float = gz - float(j0)
	fx = fx * fx * (3.0 - 2.0 * fx)
	fz = fz * fz * (3.0 - 2.0 * fz)
	var raw: Dictionary = {}
	_accumulate_corner(seed_value, i0, j0, s, (1.0 - fx) * (1.0 - fz), raw)
	_accumulate_corner(seed_value, i0 + 1, j0, s, fx * (1.0 - fz), raw)
	_accumulate_corner(seed_value, i0, j0 + 1, s, (1.0 - fx) * fz, raw)
	_accumulate_corner(seed_value, i0 + 1, j0 + 1, s, fx * fz, raw)
	var sharpened: Dictionary = {}
	var total: float = 0.0
	for b: int in raw:
		var w: float = float(raw[b])
		var exponent: float = 1.0 + BiomeData.blend_hardness(b) * HARDNESS_EXPONENT_SPAN
		var sw: float = pow(w, exponent)
		sharpened[b] = sw
		total += sw
	if total <= 0.0:
		# Defensive: the bilinear weights always sum to 1 so this can't normally happen, but never
		# return an empty blend — fall back to the single owning biome at full weight.
		var only: Dictionary = {}
		only[biome_at(seed_value, x, z)] = 1.0
		return only
	for b: int in sharpened:
		sharpened[b] = float(sharpened[b]) / total
	return sharpened


## Adds the biome owning lattice corner (ci, cj) — world position (ci·s, cj·s) — to `raw` with
## `weight`. Helper for biome_weights_at's bilinear blend; pure on (seed, corner) so the matching
## border vertex of a neighbouring chunk samples the identical corners and seams stay seamless.
static func _accumulate_corner(seed_value: int, ci: int, cj: int, s: float, weight: float, raw: Dictionary) -> void:
	if weight <= 0.0:
		return
	var b: int = biome_at(seed_value, float(ci) * s, float(cj) * s)
	raw[b] = float(raw.get(b, 0.0)) + weight


## Terrain height at (x, z): the flat plane deformed per biome — each contributing
## biome adds (base_height + fbm × slope) at its own hill_frequency, mixed by the blend
## weights. Mostly-flat biomes stay flat, and the base-height gap to a neighbour ramps
## smoothly across the wide blended border.
static func height_at(seed_value: int, x: float, z: float) -> float:
	if _island_mode:
		return IslandOceanProvider.height_at(seed_value, x, z)
	var weights: Dictionary = biome_weights_at(seed_value, x, z)
	return _height_for_weights(seed_value, x, z, weights)


## The GROUND-SURFACE height: the raw biome height, then auto-leveled where a road runs over it.
## This is what every consumer that places something ON the ground should call (mesh build,
## collision, object placement, the player's ground sampler) so they all agree with the leveled
## road. height_at() stays the raw primitive the leveling samples (no recursion).
static func surface_height_at(seed_value: int, x: float, z: float) -> float:
	if _island_mode:
		return IslandOceanProvider.height_at(seed_value, x, z)  # the island has no road network to level for
	var h: float = height_at(seed_value, x, z)
	var m: float = RoadNetwork.path_mask_at(seed_value, x, z)
	if m <= 0.0:
		return h
	return level_height(seed_value, x, z, h, m)


## Applies the path leveling to a precomputed raw height `h` and road coverage `m` (0–1) at (x, z).
## Eases the height toward a neighbour-averaged grade (smoothing that preserves the macro hillside
## slope). The PRIMARY road core (high coverage) is pulled almost fully flat — a level bench the
## player can't snag on — while the feathered SECONDARY rim keeps more of the grade so the road
## eases into its banks instead of trenching. 8-neighbour (incl. diagonal) sampling makes the
## bench smoother than the old 4-cardinal pass. All knobs come from the moddable global profile.
## Split out so the chunk mesh builder can reuse the raw height it already sampled.
static func level_height(seed_value: int, x: float, z: float, h: float, m: float) -> float:
	if m <= 0.0:
		return h
	var g: TerrainGenProfile = _gen
	var r: float = g.path_smooth_radius
	var avg: float
	if g.path_use_diagonals:
		var d: float = r * 0.70710678  # diagonal offset so all 8 samples sit ~r from the centre
		avg = (
			height_at(seed_value, x + r, z) + height_at(seed_value, x - r, z)
			+ height_at(seed_value, x, z + r) + height_at(seed_value, x, z - r)
			+ height_at(seed_value, x + d, z + d) + height_at(seed_value, x - d, z + d)
			+ height_at(seed_value, x + d, z - d) + height_at(seed_value, x - d, z - d)
		) / 8.0
	else:
		avg = 0.25 * (
			height_at(seed_value, x + r, z) + height_at(seed_value, x - r, z)
			+ height_at(seed_value, x, z + r) + height_at(seed_value, x, z - r))
	var smoothed: float = lerpf(h, avg, g.path_smooth)
	# Coverage selects the flatten strength: primary core → ~flat bench, secondary rim → gentle.
	var core: float = smoothstep(g.secondary_path_threshold, g.primary_path_threshold, m)
	var strength: float = lerpf(g.path_level_strength, g.primary_path_strength, core)
	return lerpf(h, smoothed, clampf(m, 0.0, 1.0) * strength)


## The blended surface-water height at (x, z), or BiomeData.NO_WATER when this position has too
## little watered-biome influence to carry water. Pure on (seed, x, z): reuses biome_weights_at so
## the water surface feathers across borders over the SAME wide band the terrain does (no more
## per-biome snap), fading out toward dry land. The player's swim query (WaterSurface.level_at) and
## both water-mesh builders all call this one function, so the swimmable surface always matches what
## is drawn. Scaled by the height preset exactly like the terrain it floods.
static func water_level_at(seed_value: int, x: float, z: float) -> float:
	if _island_mode:
		return IslandOceanProvider.water_level_at(seed_value, x, z)
	var weights: Dictionary = biome_weights_at(seed_value, x, z)
	var wsum: float = 0.0
	var lvl: float = 0.0
	for b: int in weights:
		if not BiomeData.has_water(b):
			continue
		var bw: float = float(weights[b]) * BiomeData.water_blend_weight(b)
		wsum += bw
		lvl += bw * BiomeData.water_level(b)
	if wsum < _gen.water_blend_floor:
		return BiomeData.NO_WATER
	return (lvl / wsum) * active_base_scale()


## Shapes a raw hill-noise sample: ridged (1-abs → clean ridgelines, peaks where n≈0) when
## `ridged`, otherwise the identity. Kept tiny so the gradient samples can reuse it cheaply.
static func _shape_noise(n: float, ridged: bool, sharpness: float) -> float:
	if ridged:
		return pow(1.0 - absf(n), maxf(0.05, sharpness)) * 2.0 - 1.0
	return n


## height_at for a precomputed weight set — lets the chunk mesh builder reuse one
## biome_weights_at call for height AND colour. Per-biome smoothing (ridged shaping + slope
## rolloff) is applied HERE rather than in height_at, so the chunk mesh (which calls this
## directly) and every placement query agree exactly; it samples only the hill noise (never
## height_at), so there is no recursion through the path leveler.
static func _height_for_weights(seed_value: int, x: float, z: float, weights: Dictionary) -> float:
	if _island_mode:
		return IslandOceanProvider.height_at(seed_value, x, z)
	_ensure(seed_value)
	# Height preset scales every biome's base height and noise amplitude (superflat → extreme).
	var cfg: MapGenConfig = _cfg()
	var base_scale: float = cfg.base_scale()
	var amp_scale: float = cfg.amp_scale()
	var smoothing: bool = _gen.smoothing_enabled
	var h: float = 0.0
	for b: int in weights:
		var p: Dictionary = BiomeData.params(b)
		var hf: float = float(p.get("hill_frequency", 1.0))
		var slope: float = float(p.get("slope", 10.0))
		var is_ridged: bool = smoothing and bool(p.get("ridged", false))
		var sharpness: float = float(p.get("ridged_sharpness", 1.0))
		var n: float = _shape_noise(_hill_noise.get_noise_2d(x * hf, z * hf), is_ridged, sharpness)
		# Slope rolloff: where the local height gradient is steep, attenuate the noise contribution
		# so crags round into navigable slopes while broad slopes stay readable. Two extra noise
		# reads, only when the biome opts in — the highlands/mountains de-spike.
		var rolloff: float = float(p.get("slope_rolloff", 0.0))
		if smoothing and rolloff > 0.0 and amp_scale > 0.0:
			var e: float = 4.0
			var nx: float = _shape_noise(_hill_noise.get_noise_2d((x + e) * hf, z * hf), is_ridged, sharpness)
			var nz: float = _shape_noise(_hill_noise.get_noise_2d(x * hf, (z + e) * hf), is_ridged, sharpness)
			var grad: float = (absf(nx - n) + absf(nz - n)) * slope * amp_scale / e
			n /= (1.0 + rolloff * grad)
		# base_height (the biome's "height") sets where it sits; slope is its hilliness about that
		# baseline. Blending both by the wide kernel weights turns a base-height difference between
		# two biomes into a smooth elevation ramp across their (now broad) shared border.
		h += float(weights[b]) * (float(p.get("base_height", 5.0)) * base_scale + n * slope * amp_scale)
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
