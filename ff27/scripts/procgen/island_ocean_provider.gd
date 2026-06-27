## IslandOceanProvider — the radial height/biome/water field for the chunk-streamed island map.
##
## Replaces the finite IslandMapGenerator + baked BuildLayout: where BiomeMap paints the endless
## overworld from cellular noise, this paints the ISLAND map — a finite island at the world origin
## ringed by an INFINITE ocean — as a pure function of distance from origin. BiomeMap delegates to
## it whenever island mode is active (BiomeMap.set_island_mode), so the same ChunkManager pipeline
## that streams the biome map streams the island + ocean, and the chunk mesh is built from the SAME
## height function objects are seated on (so vegetation never floats and never spawns over water).
##
## Concentric rings (origin = the volcano summit):
##   • r < R_VOLCANO            — VOLCANO (a cratered cone, the island's tallest point),
##   • R_VOLCANO … R_MIDDLE     — the middle ring: HILLS / FORT / LAGOON in seed-rotated 120° arcs,
##                                sitting around a third of the peak height,
##   • R_MIDDLE … R_COAST       — the outer ring: BEACH, with a DOCKS arc, easing to sea level,
##   • R_COAST … R_SHALLOW      — SHALLOW_OCEAN (low depth; the only ring islets rise from),
##   • R_SHALLOW … R_BLUE       — OCEAN (the middle "blue" depth),
##   • r > R_BLUE               — DEEP_OCEAN, easing to its floor and continuing forever.
##
## Every function is PURE on (seed, world x, z) — adjacent chunks agree at shared positions, so the
## streamed seams are seamless. Cached noise (coastline warp, hills, seafloor) is built once per seed
## under a mutex and then read lock-free by the concurrent chunk workers, mirroring BiomeMap.
class_name IslandOceanProvider

## The island's flat sea surface (world Y). The whole ocean and the lagoon basin flood to this line.
const SEA_LEVEL: float = 0.0

# ── Ring radii (world units from origin). Kept small so the compact island + its dock sit well
# inside ChunkManager's spawn preload ring; the ocean is infinite regardless. ───────────────────
const R_VOLCANO: float = 70.0
const R_MIDDLE: float = 160.0
const R_COAST: float = 250.0
const R_SHALLOW: float = 360.0
const R_BLUE: float = 520.0
## Band beyond R_BLUE over which the blue depth eases to the deep-ocean floor (then it stays flat).
const DEEP_BAND: float = 340.0

# ── Heights (above sea) and depths (below) ──────────────────────────────────────────────────────
const H_PEAK: float = 110.0          # volcano summit — the tallest point
const H_MIDDLE: float = 36.0         # ~⅓ of the peak, the middle ring's grade
const H_MIDDLE_OUTER: float = 15.0   # middle ring's outer edge, before the gentle beach slope
const CRATER_R: float = 22.0
const CRATER_DEPTH: float = 34.0
const DEPTH_SHALLOW: float = -11.0   # comfortable dive-and-surface
const DEPTH_BLUE: float = -32.0
const DEPTH_DEEP: float = -74.0      # too deep to reach the bottom on one breath (needs gear)

# ── Coastline + per-biome relief ────────────────────────────────────────────────────────────────
const COAST_WARP: float = 26.0       # low-frequency wobble on every ring radius → organic coastline
## The three middle-ring features sit on a circle this far out, at their arc's mid-angle.
const FEATURE_RING: float = 115.0
const FEATURE_R: float = 62.0        # falloff radius of each middle-ring feature
const HILLS_AMP: float = 12.0        # rolling-hill noise amplitude
const FORT_RISE: float = 8.0         # the fort sits on a low raised platform
const LAGOON_DEPTH: float = 34.0     # carves the middle-ring lagoon basin below sea level so it floods

# ── Seafloor (diving interest) ──────────────────────────────────────────────────────────────────
## Seafloor relief amplitude, scaled up with depth (shallows stay gentle so islets don't tower; the
## deep gets dramatic trenches and ridges to dive among).
const SEAFLOOR_AMP_SHALLOW: float = 3.0
const SEAFLOOR_AMP_DEEP: float = 16.0

# ── Islets (flat-topped plateaus, only in the shallow ring) ─────────────────────────────────────
const ISLE_MIN: int = 4
const ISLE_VAR: int = 3
const ISLE_TOP: float = 5.0          # plateau top height above sea
const ISLE_FLAT_FRAC: float = 0.55   # inner fraction that is flat tabletop; outer fraction is the wall
const ISLE_R_MIN: float = 26.0
const ISLE_R_MAX: float = 40.0
const ISLE_SPACING: float = 70.0

const _SALT_ISLES: int = 31

# ── Seed-cached noise (built once per seed under the mutex, then read lock-free by workers) ──────
static var _seed_cached: int = -0x7fffffff
static var _ready: bool = false
static var _coast_noise: FastNoiseLite = null
static var _hill_noise: FastNoiseLite = null
static var _floor_noise: FastNoiseLite = null
static var _islets_cache: Array = []
static var _mutex: Mutex = Mutex.new()


static func _ensure(seed_value: int) -> void:
	if _ready and _seed_cached == seed_value:
		return
	_mutex.lock()
	if _ready and _seed_cached == seed_value:
		_mutex.unlock()
		return
	_ready = false
	_seed_cached = seed_value
	_coast_noise = _make_noise(seed_value + 11, 0.006, 2)
	_hill_noise = _make_noise(seed_value + 23, 0.02, 3)
	_floor_noise = _make_noise(seed_value + 41, 0.012, 3)
	_islets_cache = _compute_islets(seed_value)
	_ready = true
	_mutex.unlock()


static func _make_noise(noise_seed: int, frequency: float, octaves: int) -> FastNoiseLite:
	var n: FastNoiseLite = FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = octaves
	n.frequency = frequency
	n.seed = noise_seed
	return n


# ── Public: the fields BiomeMap delegates to (pure on seed, x, z) ───────────────────────────────

## The island/ocean height at (x, z): the radial ring profile + volcano crater + middle-ring relief
## (hills/fort/lagoon) + seafloor relief + islet plateaus.
static func height_at(seed_value: int, x: float, z: float) -> float:
	_ensure(seed_value)
	var r: float = _warped_radius(x, z)
	var h: float = _radial_height(r)
	# Volcano caldera: carve a bowl into the summit — deepest at the centre, easing to no carve at the
	# crater rim so it joins the cone continuously (no rim cliff).
	if r < CRATER_R:
		var u: float = r / CRATER_R
		h -= CRATER_DEPTH * (1.0 - u * u)
	# Middle-ring features (faded out by the coast so the beach stays clean).
	if r < R_COAST:
		h += _feature_relief(seed_value, x, z)
	# Seafloor relief for diving — deeper water gets bolder terrain.
	if r > R_COAST:
		h += _seafloor_relief(x, z, r)
	# Islet plateaus rise from the shallow ring.
	h = maxf(h, _islet_height(x, z, r))
	return h


## The biome (ZoneData.Territory) at (x, z): radial ring + seed-rotated arc, with dry islet rises in
## the shallows reading as BEACH.
static func biome_at(seed_value: int, x: float, z: float) -> int:
	_ensure(seed_value)
	var r: float = _warped_radius(x, z)
	if r <= R_VOLCANO:
		return ZoneData.Territory.VOLCANO
	if r <= R_MIDDLE:
		match _middle_sector(seed_value, x, z):
			0: return ZoneData.Territory.HILLS
			1: return ZoneData.Territory.FORT
			_: return ZoneData.Territory.LAGOON
	if r <= R_COAST:
		if _in_docks_arc(seed_value, x, z):
			return ZoneData.Territory.DOCKS
		return ZoneData.Territory.BEACH
	# Ocean rings. A dry islet plateau in the shallows is a sandy BEACH.
	if r <= R_SHALLOW:
		if height_at(seed_value, x, z) >= SEA_LEVEL + 0.6:
			return ZoneData.Territory.BEACH
		return ZoneData.Territory.SHALLOW_OCEAN
	if r <= R_BLUE:
		return ZoneData.Territory.OCEAN
	return ZoneData.Territory.DEEP_OCEAN


## Blended biome influences. v1 returns the single owning biome (sharp ring/arc colour borders); the
## continuous height field already makes the terrain itself seamless. Shape matches BiomeMap's.
static func biome_weights_at(seed_value: int, x: float, z: float) -> Dictionary:
	return {biome_at(seed_value, x, z): 1.0}


## The flat sea surface: one global line at SEA_LEVEL. The chunk water builder (and the swim query)
## only actually flood where the ground dips below it, so this floods the whole ocean + the lagoon
## basin and leaves every dry ring untouched — the island reads as land surrounded by an endless sea.
static func water_level_at(_seed_value: int, _x: float, _z: float) -> float:
	return SEA_LEVEL


# ── Public: placement points for the map's one-time landmarks (seated on the surface) ────────────

## The deformed surface height at (x, z) — what map_island / IslandStructures seat structures on.
static func surface_height(seed_value: int, x: float, z: float) -> float:
	return height_at(seed_value, x, z)


## The fort's keep centre (middle-ring FORT arc), seated.
static func fort_point(seed_value: int) -> Vector3:
	return _seated(seed_value, _feature_centroid(seed_value, 1))


## The hills quadrant centre (middle-ring HILLS arc), seated.
static func hills_point(seed_value: int) -> Vector3:
	return _seated(seed_value, _feature_centroid(seed_value, 0))


## The lagoon centre (middle-ring LAGOON arc), seated (sits below sea level — its basin).
static func lagoon_point(seed_value: int) -> Vector3:
	return _seated(seed_value, _feature_centroid(seed_value, 2))


## The dock landing on the outer-ring DOCKS arc (just inside the waterline), seated.
static func docks_point(seed_value: int) -> Vector3:
	var a: float = _docks_angle(seed_value)
	var c: Vector2 = Vector2(cos(a), sin(a)) * (R_COAST - 14.0)
	return _seated(seed_value, c)


## Unit XZ direction from the island centre out through the dock port toward open water.
static func docks_outward(seed_value: int) -> Vector3:
	var a: float = _docks_angle(seed_value)
	return Vector3(cos(a), 0.0, sin(a))


## The player spawn — on the dock landing, a little inland of the waterline so they start on dry sand.
static func spawn_point(seed_value: int) -> Vector3:
	var a: float = _docks_angle(seed_value)
	var c: Vector2 = Vector2(cos(a), sin(a)) * (R_MIDDLE + (R_COAST - R_MIDDLE) * 0.55)
	return _seated(seed_value, c)


## One point per islet plateau (seated on its tabletop), in islet order — the dungeon-portal spots.
static func islet_points(seed_value: int) -> Array[Vector3]:
	_ensure(seed_value)
	var out: Array[Vector3] = []
	for isl: Dictionary in _islets_cache:
		var c: Vector2 = isl["center"]
		out.append(_seated(seed_value, c))
	return out


# ── Internal: radial profile ────────────────────────────────────────────────────────────────────

## Distance from origin, nudged by the coastline noise so the rings are organic, not perfect circles.
static func _warped_radius(x: float, z: float) -> float:
	var r: float = sqrt(x * x + z * z)
	return maxf(0.0, r - _coast_noise.get_noise_2d(x, z) * COAST_WARP)


## The base ring height/depth as a continuous function of (warped) radius — peak at the centre,
## ~⅓ across the middle ring, 0 at the coast, then the three ocean depths, deepening forever.
static func _radial_height(r: float) -> float:
	if r <= R_VOLCANO:
		return lerpf(H_PEAK, H_MIDDLE, smoothstep(0.0, 1.0, r / R_VOLCANO))
	if r <= R_MIDDLE:
		return lerpf(H_MIDDLE, H_MIDDLE_OUTER, smoothstep(0.0, 1.0, (r - R_VOLCANO) / (R_MIDDLE - R_VOLCANO)))
	if r <= R_COAST:
		return lerpf(H_MIDDLE_OUTER, 0.0, smoothstep(0.0, 1.0, (r - R_MIDDLE) / (R_COAST - R_MIDDLE)))
	if r <= R_SHALLOW:
		return lerpf(0.0, DEPTH_SHALLOW, smoothstep(0.0, 1.0, (r - R_COAST) / (R_SHALLOW - R_COAST)))
	if r <= R_BLUE:
		return lerpf(DEPTH_SHALLOW, DEPTH_BLUE, smoothstep(0.0, 1.0, (r - R_SHALLOW) / (R_BLUE - R_SHALLOW)))
	return lerpf(DEPTH_BLUE, DEPTH_DEEP, smoothstep(0.0, 1.0, clampf((r - R_BLUE) / DEEP_BAND, 0.0, 1.0)))


## Summed relief of the three middle-ring features, each localised to its arc centroid so they blend
## smoothly and leave the rest of the ring at the base grade.
static func _feature_relief(seed_value: int, x: float, z: float) -> float:
	var p: Vector2 = Vector2(x, z)
	var hills_c: Vector2 = _feature_centroid(seed_value, 0)
	var fort_c: Vector2 = _feature_centroid(seed_value, 1)
	var lagoon_c: Vector2 = _feature_centroid(seed_value, 2)
	var rel: float = 0.0
	# Hills — rolling noise.
	var fh: float = _feature_fall(p.distance_to(hills_c))
	if fh > 0.0:
		rel += (_hill_noise.get_noise_2d(x, z) * 0.5 + 0.5) * HILLS_AMP * fh
	# Fort — a low raised platform.
	rel += FORT_RISE * _feature_fall(p.distance_to(fort_c))
	# Lagoon — a carved basin (below sea level near its centre).
	rel -= LAGOON_DEPTH * _feature_fall(p.distance_to(lagoon_c))
	return rel


static func _feature_fall(dd: float) -> float:
	return smoothstep(0.0, 1.0, clampf(1.0 - dd / FEATURE_R, 0.0, 1.0))


## Seafloor bumpiness, growing with depth so the shallows stay gentle (islets read clean) and the
## deep gets diving-worthy ridges and trenches.
static func _seafloor_relief(x: float, z: float, r: float) -> float:
	var t: float = clampf((r - R_COAST) / (R_BLUE - R_COAST), 0.0, 1.0)
	var amp: float = lerpf(SEAFLOOR_AMP_SHALLOW, SEAFLOOR_AMP_DEEP, t)
	return _floor_noise.get_noise_2d(x, z) * amp


# ── Internal: middle-ring arcs ──────────────────────────────────────────────────────────────────

## Seed rotation of the arc layout (which compass direction the first arc faces).
static func _arc_base(seed_value: int) -> float:
	return float(((seed_value % 6) + 6) % 6) / 6.0 * TAU


## Which 120° middle-ring arc (0 HILLS, 1 FORT, 2 LAGOON) (x, z) falls in.
static func _middle_sector(seed_value: int, x: float, z: float) -> int:
	var ang: float = wrapf(atan2(z, x) - _arc_base(seed_value), 0.0, TAU)
	return int(ang / (TAU / 3.0)) % 3


## The world-space centroid of middle-ring arc `sector` (its mid-angle, FEATURE_RING out).
static func _feature_centroid(seed_value: int, sector: int) -> Vector2:
	var a: float = _arc_base(seed_value) + (float(sector) + 0.5) * (TAU / 3.0)
	return Vector2(cos(a), sin(a)) * FEATURE_RING


## The dock port faces out through the FORT arc (so the dock road leads up to the keep). Mid-angle of
## arc 1.
static func _docks_angle(seed_value: int) -> float:
	return _arc_base(seed_value) + 1.5 * (TAU / 3.0)


## True for the outer-ring DOCKS arc — a wedge of the shoreline centred on the dock angle.
static func _in_docks_arc(seed_value: int, x: float, z: float) -> bool:
	var d: float = absf(wrapf(atan2(z, x) - _docks_angle(seed_value), -PI, PI))
	return d < 0.42


# ── Internal: islets ────────────────────────────────────────────────────────────────────────────

## Seeded flat-topped islets scattered in the SHALLOW ocean ring only (so each rises from a gentle
## shallow seabed, not a deep drop). Deterministic per seed; spaced apart and kept in the shallow band.
static func _compute_islets(seed_value: int) -> Array:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value * 1000003 + _SALT_ISLES
	var count: int = ISLE_MIN + rng.randi() % ISLE_VAR
	var lo: float = R_COAST + 34.0
	var hi: float = R_SHALLOW - 30.0
	var out: Array = []
	var attempts: int = 0
	while out.size() < count and attempts < 80:
		attempts += 1
		var ang: float = rng.randf() * TAU
		var rad: float = rng.randf_range(lo, hi)
		var c: Vector2 = Vector2(cos(ang), sin(ang)) * rad
		var clash: bool = false
		for o: Dictionary in out:
			if c.distance_to(o["center"]) < ISLE_SPACING:
				clash = true
				break
		if clash:
			continue
		out.append({"center": c, "radius": rng.randf_range(ISLE_R_MIN, ISLE_R_MAX)})
	return out


## The tallest islet plateau under (x, z): a flat tabletop with a smooth wall down to the seabed, or a
## deep sentinel where none covers the point (so height_at's max() ignores it).
static func _islet_height(x: float, z: float, r: float) -> float:
	if r < R_COAST or r > R_SHALLOW:
		return -1.0e9
	var p: Vector2 = Vector2(x, z)
	var best: float = -1.0e9
	for isl: Dictionary in _islets_cache:
		var dd: float = p.distance_to(isl["center"])
		var rad: float = float(isl["radius"])
		if dd >= rad:
			continue
		# Flat tabletop within the inner fraction, easing down its wall to the seabed at the rim.
		var t: float = clampf((rad - dd) / (rad * (1.0 - ISLE_FLAT_FRAC)), 0.0, 1.0)
		best = maxf(best, SEA_LEVEL + ISLE_TOP * smoothstep(0.0, 1.0, t))
	return best


## Seats a 2D point on the generated surface as a Vector3.
static func _seated(seed_value: int, c: Vector2) -> Vector3:
	return Vector3(c.x, height_at(seed_value, c.x, c.y), c.y)
