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

## Island size knobs. The whole field is authored in fixed DESIGN units (every R_*/H_* constant below);
## public height_at samples the design field at world/ISLAND_SCALE and returns height × ISLAND_VSCALE.
## Two decoupled knobs:
##   • ISLAND_SCALE  — horizontal FOOTPRINT (0.5 = half as wide). Also scales the coastline-noise look.
##   • ISLAND_VSCALE — vertical RELIEF (height + water depth). LOWERED to flatten the terrain toward the
##     character scale we actually play at (the realism pass left peaks/flanks far too tall+steep for it)
##     while keeping water deep enough to stay ship-navigable. Because biomes classify in pure DESIGN
##     space (height vs thresholds), dropping VSCALE flattens the rendered relief WITHOUT shifting any
##     biome border — the cheapest "keep the geometry, just flatten it" knob.
## Structures/ships/player are world-sized and deliberately do NOT scale with either knob.
## ISLAND_SCALE was 1.5 (tripled from the first pass for a realistic character-relative size); it is now
## HALVED to 0.75 so the main island is half as wide. VSCALE (0.75) keeps a real volcano peak + rolling
## relief; structures/ships/player stay world-sized (placement flows through _seated, so they re-seat on
## the smaller island). The Map Maker Size presets (IslandGenConfig._SIZE_SCALE) were halved to match.
const ISLAND_SCALE: float = 0.75
const ISLAND_VSCALE: float = 0.75

# ── Ring radii (world units from origin). The island is ~2× the first pass; the ocean is infinite. ─
const R_VOLCANO: float = 140.0
const R_MIDDLE: float = 320.0
const R_COAST: float = 500.0
## The radial OCEAN depth gradient (the smooth backdrop the scattered rises poke up through). STEEP —
## the deep floor is reached quickly so the player crosses from shore to deep water (and on to the next
## island) fast, then it radiates outward forever at the deep depth.
const R_SHALLOW: float = 600.0
const R_BLUE: float = 760.0
const DEEP_BAND: float = 240.0       # band beyond R_BLUE easing the blue depth to the deep floor

# ── Fringing reef: a shallow, near-awash crest ringing the island just offshore, with a calm lagoon
# between it and the shore (the classic tropical barrier reef). Shared by both templates. ──────────
const R_REEF: float = 560.0          # design radius of the reef crest (just beyond the R_COAST shore)
const REEF_WIDTH: float = 70.0       # half-width of the reef ring (it dives below the seabed past this)
const REEF_CREST: float = -1.5       # reef-crest depth below sea — awash, where the surf breaks
const REEF_DROP: float = 90.0        # how steeply the crest plunges to its rim (so it reads as a thin ring)

# ── Heights (above sea) and depths (below) ──────────────────────────────────────────────────────
const H_PEAK: float = 220.0          # volcano summit — the tallest point
const H_MIDDLE: float = 72.0         # ~⅓ of the peak, the middle ring's grade
const H_MIDDLE_OUTER: float = 30.0   # middle ring's outer edge, before the gentle beach slope
const CRATER_R: float = 44.0
const CRATER_DEPTH: float = 68.0
const DEPTH_SHALLOW: float = -11.0   # comfortable dive-and-surface
const DEPTH_BLUE: float = -32.0
const DEPTH_DEEP: float = -74.0      # too deep to reach the bottom on one breath (needs gear)

# ── Coastline + per-biome relief ────────────────────────────────────────────────────────────────
const COAST_WARP: float = 145.0      # multi-octave wobble on every ring radius → an organic, blobby headland-and-cove coastline (strong, so the circular base reads free-form, not round)
## The three middle-ring features sit on a circle this far out, at their arc's mid-angle.
const FEATURE_RING: float = 230.0
const FEATURE_R: float = 124.0       # falloff radius of each middle-ring feature
const HILLS_AMP: float = 16.0        # rolling-hill noise amplitude (smoothed down for the play scale)
const FORT_RISE: float = 16.0        # the fort sits on a low raised platform
const LAGOON_DEPTH: float = 68.0     # carves the middle-ring lagoon basin below sea level so it floods

# ── North-half lowland (CIRCLE template): the northern half (design z > 0) is flattened into a gentle
# beach + grass coastal plain, so the volcano/hills/fort relief leans into the SOUTH half. The height
# blend is smooth across the equator (z = 0) so there is no seam; the biome border is sharp at z = 0. ─
const NORTH_BLEND_Z: float = 90.0    # half-width (design units) of the smooth equator transition band
const NORTH_GRASS_H: float = 30.0    # the inland grass-plain height (well below the BIO_FOREST_TOP hills line)
const NORTH_INNER_R: float = 150.0   # radius (design) by which the inland grass plain reaches full height
const NORTH_HILLS_AMP: float = 7.0   # gentle rolling on the grass plain (smooth; faded out on the beach rim)

# ── Seafloor: a SMOOTH, gently-sloping bed (the radial depth gradient) with only minor broad
# distortion — the dramatic variation comes from the scattered rises below, not a noisy sandy floor. ─
const FLOOR_DISTORT_AMP: float = 9.0   # was 6.0 — broader, gentler seabed swells (paired with the lower floor-noise frequency) read as rolling seafloor, not a flat sheet with pointy specks

# ── Scattered ocean rises: an INFINITE field of deterministic high points dotted across the open
# ocean, ranging from shallow sandbars up to full islands (beach + hills, no fort/dock). Each is a
# smooth dome blending to the deep floor at its rim, so the deep blue eases back up to shallow / land
# over it (variable depth). Big islands are rare (the magnitude is cubed). ────────────────────────
const RISE_CELL: float = 700.0       # one candidate rise per grid cell — closer together = quicker to reach
const RISE_DENSITY: float = 0.6      # fraction of cells that actually carry a rise
const RISE_PEAK_MIN: float = -10.0   # a barely-submerged sandbar (a shallow patch)
const RISE_PEAK_MAX: float = 60.0    # an island with hills, on the scale of the main island
const RISE_RADIUS_MIN: float = 55.0
const RISE_RADIUS_MAX: float = 500.0
const RISE_HILLS_AMP: float = 14.0   # rolling hills on the larger (above-water) rises (smoothed)
const RISE_COAST_FRAC: float = 0.3   # how far the coastline noise warps a rise's outline (× its radius) → natural, non-circular islands
## Ocean biome is read from the resulting DEPTH (so a rise becomes a real shallow/beach/hills island).
const LVL_HILLS: float = 14.0        # height above sea at which an ocean rise grows rolling hills noise
const LVL_GRASS: float = 4.0         # height above sea → GRASS (the ocean islands' grassy interior)
const LVL_BEACH: float = 0.6         # height above sea → BEACH (the thin shore rim)
const LVL_SHALLOW: float = -18.0     # seabed shallower than this → SHALLOW_OCEAN
const LVL_BLUE: float = -50.0        # seabed between SHALLOW and this → OCEAN (blue); below → DEEP

# ── Physical land-biome model (Whittaker-style: elevation + slope + moisture) — DESIGN units ──────
const BIO_BEACH_TOP: float = 14.0    # below this elevation, gentle land is BEACH (a real coastal sand band)
const BIO_FOREST_TOP: float = 50.0   # GRASS below this elevation, HILLS above (lowered so the hills band RINGS the volcano on all sides before the summit rock)
const BIO_ROCK_TOP: float = 150.0    # above this elevation → bare volcanic rock (VOLCANO), past the tree line
const BIO_STEEP_SLOPE: float = 1.9   # design rise/run above which ground reads as bare rock / cliff. RAISED so the (naturally steep) volcano flanks read as grassy HILLS that ring the peak, not rock — only the near-vertical summit / eroded cliffs stay bare.
const BIO_DRY_THRESH: float = 0.42   # moisture below this → leeward dry scrub (FORT)
const BIO_SLOPE_D: float = 8.0       # design sample distance for the slope finite-difference
const BIO_WIND_FROM: Vector2 = Vector2(1.0, 0.0)  # trade winds arrive from here (East) → windward (wet) vs leeward (dry)

# ── Islets (flat-topped plateaus near the main island — the dungeon-portal spots) ───────────────
const ISLE_MIN: int = 4
const ISLE_VAR: int = 3
const ISLE_TOP: float = 8.0          # plateau top height above sea
const ISLE_FLAT_FRAC: float = 0.55   # inner fraction that is flat tabletop; outer fraction is the wall
const ISLE_R_MIN: float = 50.0
const ISLE_R_MAX: float = 80.0
const ISLE_SPACING: float = 140.0

const _SALT_ISLES: int = 31

# ── Templates ────────────────────────────────────────────────────────────────────────────────────
# The CENTRAL island layout (everything inside R_COAST) is a swappable TEMPLATE; the ocean rings,
# scattered rises, beach rim and biome-by-depth logic are SHARED across templates. The active template
# is selected per-map by IslandMap (from the map id) before any chunk reads the seed.
#   • CIRCLE_ISLAND — the original radial island: volcano at the centre, a seed-rotated middle ring of
#     hills/fort/lagoon, a beach perimeter.
#   • CRIMSON_COVE  — a central COVE (water) with one EAST waterway out to the sea, ringed by a land
#     crescent: Hills N, Volcano W, Fort S (Waterway E); docks inside the cove on the N and S shores.
const TEMPLATE_CIRCLE: StringName = &"circle"
const TEMPLATE_CRIMSON: StringName = &"crimson"
## The Crimson Cove Tutorial: a SOLO, TINY castaway island. It is deliberately FLAT — a low grass
## interior fringed by a beach rim, with NONE of the Circle isle's volcano / crater / hills / fort /
## lagoon relief (is_crimson() is false for it; see _tutorial_land_height / _tutorial_land_biome). The
## generator also treats it specially — the horizontal footprint is shrunk to TUTORIAL_ISLAND_SCALE (a
## 6×-smaller island than the Map Maker default), and BOTH the scattered ocean-rise field and the portal
## islets are suppressed, so the player sees one lone island ringed by open ocean rather than the usual
## archipelago. The id stays the plain `island_<seed>_tutorial` (template token only), so this behaviour
## is fully template-driven and survives the dungeon round-trip.
const TEMPLATE_TUTORIAL: StringName = &"tutorial"
## The tutorial island's horizontal footprint — the Map Maker "Medium" default (0.75) shrunk 5× so the
## castaway isle reads as small and swimmable-around. Expanded 20% over the original ISLAND_SCALE/6.0
## footprint (a roomier tutorial beach + interior). Vertical relief/water depth are unchanged (those
## scale by ISLAND_VSCALE, not this), so the sea stays deep enough to dive + hide sharks.
const TUTORIAL_ISLAND_SCALE: float = ISLAND_SCALE / 5.0
## Flat-isle shaping (see _tutorial_land_height / _tutorial_land_biome): a low grass plateau over a beach
## rim, with no volcano / crater / middle-ring relief, so the tutorial reads relatively flat.
const TUTORIAL_PLATEAU_H: float = 22.0   # design height of the low grass interior — just clears BIO_BEACH_TOP so inland reads GRASS while the shore rim reads BEACH
const TUTORIAL_INNER_R: float = 100.0    # design radius by which the plateau reaches full height; the outer ramp IS the gentle beach (widened for a longer, gentler dome slope)
const TUTORIAL_HILLS_AMP: float = 2.5    # a barely-there roll confined to the grass crown so the isle reads smooth (lowered + faded off the whole beach — no tiny detail on the sand)
static var _template: StringName = TEMPLATE_CIRCLE
## The active authored config (Map Maker output). Null = the original defaults (every scalar ×1, the
## seed's own islet count). Installed by IslandMap before any chunk reads the seed.
static var _config: IslandGenConfig = null

## Installs the full generation config (called by IslandMap before its chunk children read the seed).
## Also fixes the template and invalidates the seed cache so a re-installed config (e.g. the Map Maker
## re-rendering the same seed with a new portal count) rebuilds. Main thread only, before streaming.
static func set_config(config: IslandGenConfig) -> void:
	_config = config
	_template = config.template_token() if config != null else TEMPLATE_CIRCLE
	_ready = false

## Installs only the central-layout template at default knobs (the direct/test entry point).
static func set_template(template: StringName) -> void:
	_template = template if template != &"" else TEMPLATE_CIRCLE
	_config = null
	_ready = false

static func is_crimson() -> bool:
	return _template == TEMPLATE_CRIMSON

## The Crimson Cove Tutorial template — a solo, tiny castaway island (see TEMPLATE_TUTORIAL).
static func is_tutorial() -> bool:
	return _template == TEMPLATE_TUTORIAL

# Authored-scalar accessors (default when no config is installed) — applied at one site each below.
static func _peak_scale() -> float:
	return _config.peak_scale() if _config != null else 1.0

static func _depth_scale() -> float:
	return _config.depth_scale() if _config != null else 1.0

static func _rise_density() -> float:
	# The tutorial is a SOLO island — no scattered ocean-rise islands at all, whatever the config says.
	if is_tutorial():
		return 0.0
	return _config.rise_density() if _config != null else RISE_DENSITY

static func _portal_override() -> int:
	return _config.portal_count if _config != null else 0

## Horizontal footprint scale (config Size preset, or the ISLAND_SCALE default). Public for the preview.
static func island_scale() -> float:
	# The tutorial castaway island is a fixed, ~6×-smaller footprint regardless of any Size preset.
	if is_tutorial():
		return TUTORIAL_ISLAND_SCALE
	return _config.size_scale() if _config != null else ISLAND_SCALE

static func _erosion_mult() -> float:
	return _config.erosion_mult() if _config != null else 1.0

static func _climate_offset() -> float:
	return _config.climate_offset() if _config != null else 0.0

# ── Crimson Cove: a FLOODED-CALDERA SHIELD VOLCANO (the Bora Bora model) ─────────────────────────
# The island is the eroded rim of a volcano whose caldera has flooded into a central lagoon (the cove).
# A rim CREST encircles the cove — high in the West (the surviving volcano remnant), lower in the North
# (hills) and South (fort), and breached low in the East (the waterway out to the sea). From the crest,
# a long, concave SHIELD flank slopes gently down to the coast, flattening into a wide beach apron.
const R_COVE: float = 185.0          # central lagoon (flooded caldera) radius
const COVE_DEPTH: float = 26.0       # lagoon floor below sea level
const WATERWAY_HALF: float = 80.0    # half-width of the East channel joining the cove to the open sea — HALVED now the island is 3× bigger, so it reads as a narrow entry channel
const CHANNEL_DEPTH: float = 18.0    # the waterway floor below sea — kept deep enough to clear ship drafts end to end
# A NATURAL erosion channel rather than a dead-straight cut: the centreline wanders with low-frequency
# noise and the width wobbles along its length, and a wide band of land flanking it is pulled DOWN so the
# channel has low, gently-eroded grass/beach banks (shorter than the rest of the island) instead of a
# steep-walled trench. Tune in-engine.
const WATERWAY_MEANDER: float = 70.0    # how far (design units) the channel centreline wanders side to side
const WATERWAY_WIDEN: float = 28.0      # half-width wobble along the channel's length
const CHANNEL_BANK_WIDTH: float = 130.0 # how far the lowered eroded banks reach past the open water
const CHANNEL_BANK_LOW: float = 0.35    # land-height scale right at the banks (1.0 = unchanged, lower = shorter)
const CC_RIM_FRAC: float = 0.38      # rim-crest radius as a fraction from the cove shore (0) to the coast (1)
const CC_SHIELD_EXP: float = 2.6     # outer-flank concavity (>1 → gentle, wide coastal apron / beach; raised for a flatter, wider outer beach)
## Inner cove wall easing exponent (cove shore → rim crest). HIGHER = the slope starts gentler, so a
## THICK beach band rings the cove before the land climbs; LOWER = a quick, steep transition. Modulated
## by bearing so it is thick everywhere EXCEPT in front of the volcano (West), where the fort sits on a
## quick, steep hillside down to the cove. (See _cove_inner_exp.)
const CC_INNER_EXP_BEACH: float = 3.2   # most of the cove: long gentle apron → thick beach (raised for an even flatter, wider cove beach)
const CC_INNER_EXP_FORT: float = 1.0    # in front of the volcano (West): linear = steepest = a CLIFF rising straight from the docks, the embedded-fortress face
## Rolling-hills complexity (design units) added in the mid (hills) elevation band, so the hills ringing
## the volcano read as broken, rolling terrain rather than a smooth ramp. Smooth noise, not jagged.
const CC_HILLS_COMPLEXITY: float = 9.0
## The volcano MOUTH: a crater bowl carved into the West summit (raised lip rim + deep central bowl) so
## the peak reads as a real volcano caldera, not just a high point.
const CC_CRATER_R: float = 70.0      # design radius of the mouth
const CC_CRATER_DEPTH: float = 42.0  # how far the bowl centre dips below the summit
const CC_CRATER_LIP: float = 14.0    # raised rim lip around the mouth
const CC_RIM_SHARP: float = 2.0      # how tightly each compass rim height localises around its bearing
# Rim-crest heights by compass bearing (design units; the West remnant is the island's tallest point).
const CC_RIM_VOLC: float = 200.0     # West — the surviving volcano remnant
const CC_RIM_HILLS: float = 38.0     # North — eroded hills (LOWERED from 72 so the north reads noticeably shorter than the south fort headland at 56)
const CC_RIM_FORT: float = 56.0      # South — the fort headland
const CC_RIM_BREACH: float = 12.0    # East — the breached rim the waterway runs out through
const EROSION_AMP: float = 5.0       # ridged-noise erosion: drainage ridges/valleys corrugate the flanks (scaled by elevation; kept very subtle so flanks read as smooth, not jagged)
## Lowland flattening: how much of the fine relief (erosion ridges + rolling-hills bumps) survives down in
## the BEACH + GRASS bands. The factor ramps from this floor at/below the beach up to 1.0 by the time the
## land climbs into the hills, so the low ground reads as smoothly graded sand/turf while the macro caldera
## shape and the rough hills/volcano above are untouched. Lower = flatter beaches & meadows.
const LOWLAND_SMOOTH_FLOOR: float = 0.22
## Compass mid-angles (atan2(z, x)): East = waterway, North = hills, West = volcano, South = fort.
const CC_ANG_EAST: float = 0.0
const CC_ANG_NORTH: float = PI * 0.5
const CC_ANG_WEST: float = PI
const CC_ANG_SOUTH: float = -PI * 0.5
## Island base shape: 1.0 = a CIRCLE (the de-stretched "unit" space). The organic coastline warp
## (_warped_radius / _coast_noise, strengthened below) is what then morphs the round base into an
## irregular BLOB with stretched-and-morphed beaches/biomes — rather than a fixed oval aspect ratio.
## (Set > 1.0 to reintroduce a deliberate N–S elongation; 1.0 keeps the layout circular-but-blobby.)
const CC_STRETCH: float = 1.0

# ── Seed-cached noise (built once per seed under the mutex, then read lock-free by workers) ──────
static var _seed_cached: int = -0x7fffffff
static var _ready: bool = false
static var _coast_noise: FastNoiseLite = null
static var _hill_noise: FastNoiseLite = null
static var _floor_noise: FastNoiseLite = null
static var _ridge_noise: FastNoiseLite = null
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
	# Lower-frequency coastline field → BIG organic lobes (a blob outline) as well as finer headlands and
	# coves — both the main island and the scattered rises use it.
	_coast_noise = _make_noise(seed_value + 11, 0.0050, 4)
	# SMALL-SCALE SMOOTHING PASS: the island footprint is ~half the "realistic" size, so the erosion/relief
	# noise that looked natural at the big scale reads as choppy, pointy detail here. The hill + ridge fields
	# are broadened (lower frequency = bigger features) and dropped to 2 octaves (removing the finest, most
	# jagged layer) so the land rolls in gentle, stylized swells instead of noisy crags.
	_hill_noise = _make_noise(seed_value + 23, 0.007, 2)   # was 0.012 / 3 octaves
	# The seabed: a broader, gentler undulation. Lower frequency spreads the swells wider and a slightly
	# larger amplitude (FLOOR_DISTORT_AMP) makes them read as rolling seafloor rather than a flat sheet with
	# pointy specks — the "bigger, smoother curves" the procedural map test has.
	_floor_noise = _make_noise(seed_value + 41, 0.0016, 2)   # was 0.0025
	# Broader, fewer-octave ridged-erosion field → smoother, more averaged drainage corrugation on the
	# flanks (the realism pass's fine ridges read as jagged cliffs at the play scale).
	_ridge_noise = _make_noise(seed_value + 53, 0.006, 2)   # was 0.010 / 3 octaves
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

## The island/ocean height at WORLD (x, z). Samples the unscaled DESIGN field at the de-scaled position
## and scales the height back, so the whole island renders at ISLAND_SCALE with its look preserved.
static func height_at(seed_value: int, x: float, z: float) -> float:
	var s: float = island_scale()
	return _height_design(seed_value, x / s, z / s) * ISLAND_VSCALE


## The island/ocean height in DESIGN space (unscaled): the radial ring profile + volcano crater +
## middle-ring relief on land; a smooth gently-sloping bed + scattered rises + portal islets in the ocean.
static func _height_design(seed_value: int, x: float, z: float) -> float:
	_ensure(seed_value)
	var r: float = _warped_radius(x, z)
	var h: float
	if r < R_COAST:
		h = _land_height(seed_value, x, z, r)   # the central island — per the active template
	else:
		# SHARED open ocean: the radial depth gradient + gentle broad distortion (faded in from the
		# coast so the waterline stays clean). The dramatic variation is the scattered rises.
		var ocean_t: float = clampf((r - R_COAST) / 160.0, 0.0, 1.0)
		# The ocean depth gradient (always ≤ 0 out here) scaled by the ocean preset — calm shallows ↔ abyss.
		h = _radial_height(r) * _depth_scale() + _floor_noise.get_noise_2d(x, z) * FLOOR_DISTORT_AMP * ocean_t
	# Scattered ocean rises (sandbars → islands) and the near-island portal islets poke up through the
	# bed — these are the high points where the deep ocean eases back toward shallow / land. SHARED.
	h = maxf(h, _ocean_rises(x, z))
	h = maxf(h, _islet_height(x, z, r))
	h = maxf(h, _reef_height(r))   # the fringing reef crest, ringing the island just offshore
	# Crimson Cove: carve the East waterway LAST — a continuous deep trench from the cove, across the
	# perimeter, out to sea. Done here (after the rises/islets/coast) and DEEPEN-ONLY (minf) so nothing —
	# the perimeter shelf, a stray sandbar, the beach ring — can bar the channel, while already-deep
	# water is left untouched. This is what makes the whole waterway ship-traversable end to end.
	if _template == TEMPLATE_CRIMSON:
		var way: float = _waterway_amount(x, z)
		if way > 0.0:
			h = lerpf(h, minf(h, -CHANNEL_DEPTH), way)
	return h


## The central island height (inside the coast), per the active TEMPLATE, scaled by the peak preset
## (taller / gentler relief — and proportionally deeper basins, which floods them the same).
static func _land_height(seed_value: int, x: float, z: float, r: float) -> float:
	if _template == TEMPLATE_CRIMSON:
		return _crimson_land_height(x, z, r) * _peak_scale()
	if is_tutorial():
		# The tutorial castaway isle is deliberately flat: a low grass plateau over a beach rim, with no
		# volcano / crater / middle-ring relief. Peak-preset independent so it always reads flat.
		return _tutorial_land_height(x, z, r)
	# CIRCLE_ISLAND: the radial volcano profile + caldera + the seed-rotated middle-ring features.
	var h: float = _radial_height(r)
	if r < CRATER_R:
		var u: float = r / CRATER_R
		h -= CRATER_DEPTH * (1.0 - u * u)
	h += _feature_relief(seed_value, x, z)
	h *= _peak_scale()
	# North half (design z > 0): blend the volcano/hills/fort relief down into a gentle beach + grass
	# coastal plain, so the island's high ground leans into the SOUTH half. The lowland is peak-preset
	# independent (added AFTER peak scaling) so even a "Towering" island stays beach/grass up north.
	var nf: float = _north_factor(z)
	if nf > 0.0:
		h = lerpf(h, _north_lowland_height(x, z, r), nf)
	return h


## The biome at WORLD (x, z). Samples the unscaled DESIGN field at the de-scaled position (biomes carry
## no height, so there is nothing to scale back).
static func biome_at(seed_value: int, x: float, z: float) -> int:
	var s: float = island_scale()
	return _biome_design(seed_value, x / s, z / s)


## The biome (ZoneData.Territory) in DESIGN space: radial ring + seed-rotated arc on the main island;
## out in the open ocean the biome follows the DEPTH, so the scattered rises become shallows/beaches/islands.
static func _biome_design(seed_value: int, x: float, z: float) -> int:
	_ensure(seed_value)
	var r: float = _warped_radius(x, z)
	if r < R_COAST:
		return _land_biome(seed_value, x, z, r)   # the central island — per the active template
	# Open ocean (SHARED): the biome follows the actual DEPTH, so a scattered rise reads as a sandbar
	# shallow, a beach, or a hilly island, and the deep blue transitions back to shallow over every rise.
	var h: float = _height_design(seed_value, x, z)
	# Ocean islands are GRASS above a thin beach rim — NOT the main island's HILLS. GRASS takes over
	# just above the shore (LVL_GRASS) so the islands read grassy, not mostly-beach.
	if h >= SEA_LEVEL + LVL_GRASS:
		return ZoneData.Territory.GRASS
	if h >= SEA_LEVEL + LVL_BEACH:
		return ZoneData.Territory.BEACH
	if h >= LVL_SHALLOW:
		return ZoneData.Territory.SHALLOW_OCEAN
	if h >= LVL_BLUE:
		return ZoneData.Territory.OCEAN
	return ZoneData.Territory.DEEP_OCEAN


## The central island biome (inside the coast), per the active TEMPLATE.
static func _land_biome(seed_value: int, x: float, z: float, r: float) -> int:
	if _template == TEMPLATE_CRIMSON:
		return _crimson_land_biome(seed_value, x, z, r)
	if is_tutorial():
		# The tutorial isle is beach + grass only — no volcano / hills / fort / lagoon.
		return _tutorial_land_biome(seed_value, x, z)
	# North half (design z > 0): the flattened lowland reads as BEACH on the shore rim and GRASS inland —
	# no volcano/hills/fort/lagoon up north. Sharp border at the equator (z = 0); the height field is still
	# seamless across it (see _land_height), matching the engine's single-owner ring/arc colour borders.
	if _north_factor(z) >= 0.5:
		return _north_lowland_biome(seed_value, x, z)
	# CIRCLE_ISLAND: volcano centre, seed-rotated middle ring (hills/fort/lagoon), beach perimeter.
	if r <= R_VOLCANO:
		return ZoneData.Territory.VOLCANO
	if r <= R_MIDDLE:
		match _middle_sector(seed_value, x, z):
			0: return ZoneData.Territory.HILLS
			1: return ZoneData.Territory.FORT
			_: return ZoneData.Territory.LAGOON
	if _in_docks_arc(seed_value, x, z):
		return ZoneData.Territory.DOCKS
	return ZoneData.Territory.BEACH


# ── North-half lowland (CIRCLE template) ──────────────────────────────────────────────────────────

## The north-half blend factor at design z: 0 in the south (full template relief) → 1 in the north
## (full lowland), smooth across a band centred on the equator (z = 0) so the terrain has no seam.
static func _north_factor(z: float) -> float:
	return smoothstep(-NORTH_BLEND_Z, NORTH_BLEND_Z, z)


## The northern lowland height at (x, z): 0 at the coast easing up to a low grass plateau inland (the
## outer ramp IS the beach rim), plus gentle rolling. Peak-preset independent — a fixed gentle north.
static func _north_lowland_height(x: float, z: float, r: float) -> float:
	var t: float = clampf((R_COAST - r) / (R_COAST - NORTH_INNER_R), 0.0, 1.0)
	var base: float = NORTH_GRASS_H * smoothstep(0.0, 1.0, t)
	base += (_hill_noise.get_noise_2d(x, z) * 0.5 + 0.5) * NORTH_HILLS_AMP * t
	return base


## The northern lowland biome: BEACH on the low shore rim, GRASS on the plain inland — classified by the
## (already-flattened) design height so it tracks _north_lowland_height. Beach and grass only, no relief.
static func _north_lowland_biome(seed_value: int, x: float, z: float) -> int:
	if _height_design(seed_value, x, z) >= SEA_LEVEL + BIO_BEACH_TOP:
		return ZoneData.Territory.GRASS
	return ZoneData.Territory.BEACH


# ── Crimson Cove Tutorial (a deliberately FLAT castaway isle: a beach rim + a low grass interior) ──

## The tutorial island height: a low grass plateau easing up from the beach rim with a barely-there
## roll — no volcano, crater, or middle-ring relief, so the whole isle reads flat. Mirrors the north
## lowland's shape (radial ramp + faded rolling) but applied across the WHOLE island and kept low.
static func _tutorial_land_height(x: float, z: float, r: float) -> float:
	var t: float = clampf((R_COAST - r) / (R_COAST - TUTORIAL_INNER_R), 0.0, 1.0)
	# An EASE-IN shelf (a biased smoothstep): the land stays low and near-flat over a WIDE apron off the
	# waterline — a broad, smooth, gently-sloping beach — then rises into the grass crown and eases flat
	# across it. Both ends are flat (zero-slope at the shore AND the crown), so there are no hard edges.
	# Beach-dominant: the beach/grass line (BIO_BEACH_TOP) isn't crossed until well inland, so sand takes
	# up far more area than grass, and the sand melts smoothly into the shallows at the waterline.
	var dome: float = smoothstep(0.0, 1.0, pow(t, 1.6))
	var base: float = TUTORIAL_PLATEAU_H * dome
	# A broad, gentle interior swell — a LOW-FREQUENCY roll confined to the grass crown (faded to zero
	# across the whole beach), so the sand reads perfectly smooth and the isle carries no tiny detail.
	var roll: float = _hill_noise.get_noise_2d(x * 0.5, z * 0.5) * 0.5 + 0.5
	base += roll * TUTORIAL_HILLS_AMP * smoothstep(0.45, 1.0, dome)
	return base


## The tutorial island biome: BEACH on the low shore rim, GRASS on the flat interior — classified by the
## (deliberately low) design height so it tracks _tutorial_land_height. Beach and grass only; there is no
## volcano, hills, fort, or lagoon on the tutorial isle.
static func _tutorial_land_biome(seed_value: int, x: float, z: float) -> int:
	if _height_design(seed_value, x, z) >= SEA_LEVEL + BIO_BEACH_TOP:
		return ZoneData.Territory.GRASS
	return ZoneData.Territory.BEACH


# ── Crimson Cove: a flooded-caldera shield volcano (Bora Bora model) ──────────────────────────────

## The island height: a flooded caldera (the cove lagoon) ringed by a rim CREST whose height varies by
## compass bearing (volcano W / hills N / fort S / breach E), then a long concave SHIELD flank easing
## down to the coast and flattening into a wide beach apron. `r` is the (oval) design radius. The East
## waterway is carved globally in _height_design so the breach stays deep across the perimeter.
static func _crimson_land_height(x: float, z: float, r: float) -> float:
	if r < R_COVE:
		# Flooded caldera lagoon: a flat-ish floor below sea level, easing up to the shore at R_COVE.
		return lerpf(-COVE_DEPTH, 0.0, smoothstep(0.35, 1.0, r / R_COVE))
	var ang: float = atan2(z, x)
	var rim_h: float = _rim_crest(ang)                       # the caldera-rim crest height at this bearing
	var rim_r: float = lerpf(R_COVE, R_COAST, CC_RIM_FRAC)   # radius of the rim crest
	var h: float
	if r < rim_r:
		# Inner cove wall as a POWER curve, cove shore (0) → crest. The exponent (per bearing) makes the
		# low part spread out into a THICK beach apron everywhere except in front of the volcano (West),
		# where it goes near-linear/steep for the embedded hillside fort & dock — a continuous slope (no
		# stacked apron + cliff).
		var u: float = clampf((r - R_COVE) / (rim_r - R_COVE), 0.0, 1.0)
		h = rim_h * pow(u, _cove_inner_exp(ang))
	else:
		# Outer shield flank: crest down to ~0 at the coast, concave so it flattens into a wide apron / beach.
		var t: float = clampf((r - rim_r) / (R_COAST - rim_r), 0.0, 1.0)
		h = rim_h * pow(1.0 - t, CC_SHIELD_EXP)
	# Pull the land DOWN where it flanks the channel (low eroded grass/beach banks) before adding the fine
	# relief, so the cove channel sits in a gentle valley rather than a steep-walled trench.
	h *= _channel_bank_scale(x, z)
	# Damp the fine relief (erosion + rolling bumps) hard in the beach + grass bands so they smooth and
	# flatten, easing back to full relief up in the hills. The macro wall/flank height `h` and the volcano
	# crater are left at full strength, so the overall rough elevation shape survives.
	var fine: float = (_erosion(x, z, h) + _hills_complexity(x, z, h)) * _lowland_smooth(h)
	return h + fine + _volcano_crater(x, z)


## Lowland flattening factor (LOWLAND_SMOOTH_FLOOR … 1.0): tiny across the beach + low grass, ramping to
## full by the hills band, so only the fine bumpiness of the low ground is calmed.
static func _lowland_smooth(h: float) -> float:
	return lerpf(LOWLAND_SMOOTH_FLOOR, 1.0, smoothstep(BIO_BEACH_TOP, BIO_FOREST_TOP, h))


## The volcano-mouth height delta at (x, z): a raised lip rim + a deep central bowl, localised to the
## West summit. 0 away from the mouth. Added to the height so the West peak wears a pronounced caldera.
static func _volcano_crater(x: float, z: float) -> float:
	var summit: Vector2 = _crimson_world(Vector2(cos(CC_ANG_WEST), sin(CC_ANG_WEST)) * lerpf(R_COVE, R_COAST, CC_RIM_FRAC))
	var d: float = Vector2(x, z).distance_to(summit)
	if d >= CC_CRATER_R * 1.2:
		return 0.0
	var t: float = clampf(d / CC_CRATER_R, 0.0, 1.0)
	var bowl: float = -CC_CRATER_DEPTH * (1.0 - t * t)                 # depression, deepest at the centre
	var lip: float = CC_CRATER_LIP * exp(-pow((t - 1.0) / 0.18, 2.0))  # a raised lip ring around the rim
	return bowl + lip


## How strongly (0 … 1) bearing `ang` faces the volcano (West) — a cosine lobe used to localise the
## fort's quick, steep cove transition (and elsewhere keep the thick beach apron).
static func _west_lobe(ang: float) -> float:
	return pow(maxf(0.0, cos(ang - CC_ANG_WEST)), 2.0)


## The inner cove-wall exponent at bearing `ang`: thick-beach by default, easing to the steep/quick
## fort transition as the bearing faces the volcano (West).
static func _cove_inner_exp(ang: float) -> float:
	return lerpf(CC_INNER_EXP_BEACH, CC_INNER_EXP_FORT, _west_lobe(ang))


## Rolling-hills complexity in the mid (hills) elevation band — adds broken, rolling relief to the hills
## ringing the volcano, fading out on the low beaches and the bare summit so it doesn't roughen those.
static func _hills_complexity(x: float, z: float, h: float) -> float:
	var rise: float = smoothstep(BIO_BEACH_TOP, BIO_FOREST_TOP, h)
	var fall: float = 1.0 - smoothstep(BIO_ROCK_TOP, BIO_ROCK_TOP + 40.0, h)
	return _hill_noise.get_noise_2d(x, z) * CC_HILLS_COMPLEXITY * rise * fall


## Ridged-noise EROSION: corrugates the flanks into drainage ridges and valleys, deepening with
## elevation and leaving the low coastal apron / beach smooth. (1 − |noise|) peaks on the ridgelines.
static func _erosion(x: float, z: float, h: float) -> float:
	if h <= BIO_BEACH_TOP:
		return 0.0
	var elev: float = clampf((h - BIO_BEACH_TOP) / (CC_RIM_VOLC - BIO_BEACH_TOP), 0.0, 1.0)
	var ridge: float = 1.0 - absf(_ridge_noise.get_noise_2d(x, z))
	return (ridge - 0.5) * EROSION_AMP * _erosion_mult() * elev


## The caldera-rim crest height at compass bearing `ang` (atan2(z, x)): a smooth angular blend of the
## four cardinal rim heights (W volcano high, N hills, S fort, E breach low), each localised by a
## cosine lobe so the rim flows continuously from the tall western remnant round to the eastern breach.
static func _rim_crest(ang: float) -> float:
	var we: float = pow(maxf(0.0, cos(ang - CC_ANG_EAST)), CC_RIM_SHARP)
	var wn: float = pow(maxf(0.0, cos(ang - CC_ANG_NORTH)), CC_RIM_SHARP)
	var ww: float = pow(maxf(0.0, cos(ang - CC_ANG_WEST)), CC_RIM_SHARP)
	var ws: float = pow(maxf(0.0, cos(ang - CC_ANG_SOUTH)), CC_RIM_SHARP)
	var sum: float = we + wn + ww + ws
	return (we * CC_RIM_BREACH + wn * CC_RIM_HILLS + ww * CC_RIM_VOLC + ws * CC_RIM_FORT) / maxf(sum, 0.001)


## A rim feature's DESIGN centroid (used to seat structures): its compass bearing, out at the rim-crest
## radius (the high point of that rim segment), with z stretched onto the oval. _seated() scales it to world.
static func _cc_centroid(angle: float) -> Vector2:
	var unit: Vector2 = Vector2(cos(angle), sin(angle)) * lerpf(R_COVE, R_COAST, CC_RIM_FRAC)
	return _crimson_world(unit)


## The meandering channel centreline offset (design z) at distance `x` out the East breach — low-frequency
## noise so the channel WINDS like a natural erosion cove instead of running dead-straight along z = 0.
static func _channel_center(x: float) -> float:
	return _coast_noise.get_noise_2d(x * 0.6, 113.0) * WATERWAY_MEANDER


## How strongly the East waterway carves a point (0 none … 1 full channel): the +X (East) side, within a
## (wobbling) half-width of the MEANDERING centreline, feathered smoothly at its banks.
static func _waterway_amount(x: float, z: float) -> float:
	if x <= 0.0:
		return 0.0
	var half: float = WATERWAY_HALF + _coast_noise.get_noise_2d(x * 0.9, 41.0) * WATERWAY_WIDEN
	return smoothstep(half, half - 38.0, absf(z - _channel_center(x)))


## Land-height scale flanking the channel (1.0 away from it, easing down to CHANNEL_BANK_LOW at the banks)
## so the grass/beach beside the East channel sits LOW and eroded — a gentle cove, not a steep-walled cut.
static func _channel_bank_scale(x: float, z: float) -> float:
	if x <= 0.0:
		return 1.0
	var d: float = absf(z - _channel_center(x))
	return lerpf(CHANNEL_BANK_LOW, 1.0, smoothstep(WATERWAY_HALF, WATERWAY_HALF + CHANNEL_BANK_WIDTH, d))


## The Crimson central biome: cove/waterway water → LAGOON, the dock landings → DOCKS, and everything
## else classified PHYSICALLY by elevation + slope + moisture (the realistic tropical-island model), so
## sand sits only where the land is genuinely low and gentle and the volcano wears rock, not beach.
static func _crimson_land_biome(seed_value: int, x: float, z: float, r: float) -> int:
	var h: float = _height_design(seed_value, x, z)
	if h < SEA_LEVEL + LVL_BEACH:
		return ZoneData.Territory.LAGOON   # the flooded caldera + waterway (a sheltered turquoise harbour)
	if _crimson_in_dock(x, z, r):
		return ZoneData.Territory.DOCKS
	return _physical_land_biome(seed_value, x, z, h)


## The shared PHYSICAL land classifier (Whittaker-style: elevation + slope + moisture). Sand only on low
## gentle ground; bare volcanic rock on steep ground and above the tree line; lush forest on the wet
## (windward) side, dry scrub on the leeward side; lowland green below the forest line. This is what
## makes the beach a real coastal band and keeps it OFF the volcano flanks.
static func _physical_land_biome(seed_value: int, x: float, z: float, h: float) -> int:
	if _slope_design(seed_value, x, z) > BIO_STEEP_SLOPE and h > BIO_BEACH_TOP:
		return ZoneData.Territory.VOLCANO     # bare rock / cliff on steep ground
	if h < BIO_BEACH_TOP:
		return ZoneData.Territory.BEACH        # low, gentle coastal sand
	if h > BIO_ROCK_TOP:
		return ZoneData.Territory.VOLCANO      # bare basalt above the tree line, near the summit
	if h >= BIO_FOREST_TOP:
		return ZoneData.Territory.HILLS        # the hills band RINGS the volcano on every side (windward AND leeward)
	# Below the hills line: lush lowland, or dry scrub on the rain-shadowed leeward side (FORT palette).
	if _moisture(seed_value, x, z) < BIO_DRY_THRESH:
		return ZoneData.Territory.FORT
	return ZoneData.Territory.GRASS


## Design-space terrain slope (rise/run) at (x, z) via a central finite difference of the height field.
static func _slope_design(seed_value: int, x: float, z: float) -> float:
	var d: float = BIO_SLOPE_D
	var hx: float = _height_design(seed_value, x + d, z) - _height_design(seed_value, x - d, z)
	var hz: float = _height_design(seed_value, x, z + d) - _height_design(seed_value, x, z - d)
	return sqrt(hx * hx + hz * hz) / (2.0 * d)


## Moisture at (x, z), 0 (arid) … 1 (soaked): a windward/leeward gradient (the trade winds arrive from
## BIO_WIND_FROM, so that side is wet and the rain-shadowed far side is dry) plus local noise variation.
static func _moisture(_seed_value: int, x: float, z: float) -> float:
	var pos: Vector2 = Vector2(x, z)
	var windward: float = 0.0
	if pos.length() > 1.0:
		windward = pos.normalized().dot(BIO_WIND_FROM)
	return clampf(0.5 + 0.35 * windward + 0.18 * _hill_noise.get_noise_2d(x, z) + _climate_offset(), 0.0, 1.0)


## True on the cove-shore band (just outside R_COVE) in front of the West fort — where the single
## consolidated dock sits (paints the DOCKS landing ground there).
static func _crimson_in_dock(x: float, z: float, r: float) -> bool:
	if r < R_COVE - 12.0 or r > R_COVE + 58.0:
		return false
	var ang: float = atan2(z, x)
	return absf(wrapf(ang - CC_ANG_WEST, -PI, PI)) < 0.34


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


## The fort's keep centre, seated. Crimson: directly in FRONT OF the volcano (West), partway up the
## inner cove wall (the "hills base" elevation) — a hillside fort embedded in the volcano's slope, right
## above its dock. Circle: the middle-ring fort arc.
static func fort_point(seed_value: int) -> Vector3:
	if is_crimson():
		var rad: Vector2 = Vector2(cos(CC_ANG_WEST), sin(CC_ANG_WEST))
		return _seated(seed_value, _crimson_world(rad * (R_COVE + 44.0)))
	return _seated(seed_value, _feature_centroid(seed_value, 1))


## The hills centre, seated (Circle: middle-ring hills arc; Crimson: the North crescent feature).
static func hills_point(seed_value: int) -> Vector3:
	if is_crimson():
		return _seated(seed_value, _cc_centroid(CC_ANG_NORTH))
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


## Every dock the map should build, each {pos: Vector3 (seated landing), outward: Vector3 (unit XZ the
## pier extends over the water)}. Circle: one shore dock facing the open sea. Crimson: two docks inside
## the cove — one on the North (hills) shore, one on the South (fort) shore — their piers jutting into
## the cove (ships sail out the East waterway to the sea).
static func dock_anchors(seed_value: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if is_crimson():
		# A single dock directly in front of the West fort, its pier jutting into the cove (the structure
		# builder makes it a T). Consolidates the old two N/S cove docks.
		out.append(_cc_dock(seed_value, CC_ANG_WEST))
	else:
		out.append({"pos": docks_point(seed_value), "outward": docks_outward(seed_value)})
	return out


## A cove dock on the shore at `angle`: landing on the low cove-shore beach (kept near the waterline so
## the pier sits just over the cove water, not atop the elevated crescent), pier jutting into the cove.
static func _cc_dock(seed_value: int, angle: float) -> Dictionary:
	var radial: Vector2 = Vector2(cos(angle), sin(angle))
	return {
		"pos": _seated(seed_value, _crimson_world(radial * (R_COVE + 8.0))),   # on the oval cove shore
		"outward": Vector3(-radial.x, 0.0, -radial.y),   # the pier juts INTO the cove (toward the water)
	}


## The player spawn — on dry land by the (primary) dock. Circle: the shore dock; Crimson: the North
## cove dock.
static func spawn_point(seed_value: int) -> Vector3:
	if is_crimson():
		# Spawn at the FOOT of the West dock — on the DOCKS-painted cove-shore beach (walkable regardless of
		# the pier deck's deferred collider build), so the player starts on the dock facing into the cove.
		return _cc_dock(seed_value, CC_ANG_WEST)["pos"]
	var a: float = _docks_angle(seed_value)
	var c: Vector2 = Vector2(cos(a), sin(a)) * (R_MIDDLE + (R_COAST - R_MIDDLE) * 0.55)
	return _seated(seed_value, c)


## The centre of the cove (world XZ at the water line) — where big ships ride at anchor. Crimson's cove is
## the flooded caldera centred on the world origin; deep flat water, so any hull floats here.
static func cove_center(_seed_value: int) -> Vector3:
	return Vector3(0.0, SEA_LEVEL, 0.0)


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
	var base: float = _extent_radius(x, z)
	# Scale the warp UP toward the coast so the PERIMETER reads as irregular headlands and coves, while
	# the small inner rings (cove shore, volcano core) stay stable — a uniform 105u warp would shred them.
	var w: float = clampf(base / R_COAST, 0.35, 1.25)
	return maxf(0.0, base - _coast_noise.get_noise_2d(x, z) * COAST_WARP * w)


## The island-extent radius at (x, z): plain circular distance for most templates, but an N–S-stretched
## OVAL for Crimson Cove (z compressed by CC_STRETCH), so its rings elongate 1.8× along z while the
## west/east extent (the volcano + waterway axis) is unchanged. The whole radial field — cove, crescent,
## coast and the surrounding ocean rings — follows this, so the island reads as one coherent oval.
static func _extent_radius(x: float, z: float) -> float:
	if _template == TEMPLATE_CRIMSON:
		var zc: float = z / CC_STRETCH
		return sqrt(x * x + zc * zc)
	return sqrt(x * x + z * z)


## Maps a de-stretched ("unit", round) Crimson point to world space (stretches z by CC_STRETCH). The
## inverse of the z-compression _extent_radius applies, so a unit point at radius R lands on the oval.
static func _crimson_world(unit: Vector2) -> Vector2:
	return Vector2(unit.x, unit.y * CC_STRETCH)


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


## The fringing-reef crest height at radius `r`: a near-awash crest at R_REEF that plunges below the
## seabed at its rim, so max()ing it with the ocean leaves a thin shallow reef ring with a calm lagoon
## between it and the shore. Returns a deep sentinel outside the ring (max() ignores it there).
static func _reef_height(r: float) -> float:
	var d: float = absf(r - R_REEF)
	if d >= REEF_WIDTH:
		return -1.0e30
	return REEF_CREST - REEF_DROP * smoothstep(0.0, 1.0, d / REEF_WIDTH)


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


## The tallest scattered ocean-rise dome under (x, z) — an infinite field of deterministic high
## points (sandbars → islands) dotted across the open ocean. Each rise is a smooth dome that blends
## DOWN to the deep floor at its rim, so max()ing it with the bed eases the deep blue back up to
## shallow / land seamlessly. Big islands are rare (magnitude cubed) and carry rolling hills.
static func _ocean_rises(x: float, z: float) -> float:
	var best: float = -1.0e30
	var ci0: int = int(floor(x / RISE_CELL))
	var cj0: int = int(floor(z / RISE_CELL))
	for dj in range(-1, 2):
		for di in range(-1, 2):
			var ci: int = ci0 + di
			var cj: int = cj0 + dj
			if _hash01(ci, cj, 1) > _rise_density():
				continue
			var cxp: float = (float(ci) + 0.5 + (_hash01(ci, cj, 2) - 0.5) * 0.7) * RISE_CELL
			var czp: float = (float(cj) + 0.5 + (_hash01(ci, cj, 3) - 0.5) * 0.7) * RISE_CELL
			var m: float = _hash01(ci, cj, 4)
			m = m * m * m   # bias strongly toward small features; full islands are rare
			var radius: float = lerpf(RISE_RADIUS_MIN, RISE_RADIUS_MAX, m)
			# Keep every rise in open water: its INNER edge — including the warped outline, which can
			# reach ~RISE_COAST_FRAC × radius further in — must stay beyond the main island's shallows
			# (measured on the template's extent, so it hugs Crimson's oval coast too), so a big island
			# never bleeds its dome onto the home beach (small sandbars may sit nearer).
			if _extent_radius(cxp, czp) - radius * (1.0 + RISE_COAST_FRAC) < R_COAST + 90.0:
				continue
			var dd: float = sqrt((x - cxp) * (x - cxp) + (z - czp) * (z - czp))
			# Warp the island's outline with the coastline noise so its shore reads as natural headlands
			# and bays, not a perfect circle. Scaled by the rise's radius, so big islands get big lobes.
			dd = maxf(0.0, dd - _coast_noise.get_noise_2d(x, z) * radius * RISE_COAST_FRAC)
			if dd >= radius:
				continue
			var peak: float = lerpf(RISE_PEAK_MIN, RISE_PEAK_MAX, m)
			var t: float = smoothstep(0.0, 1.0, 1.0 - dd / radius)
			# rim sits at the (depth-scaled) deep floor so it blends into the surrounding sea; centre at the peak
			var dome: float = lerpf(DEPTH_DEEP * _depth_scale(), peak, t)
			# Above-water rises get rolling hills like the main island's hills ring.
			if peak > SEA_LEVEL + LVL_HILLS:
				dome += (_hill_noise.get_noise_2d(x, z) * 0.5 + 0.5) * RISE_HILLS_AMP * t
			best = maxf(best, dome)
	return best


## A deterministic pseudo-random value in [0, 1) for grid cell (ix, iz) + attribute `salt`, folded
## with the active seed. Wrapping 64-bit integer hash — no visible grid pattern at the rise spacing.
static func _hash01(ix: int, iz: int, salt: int) -> float:
	var h: int = _seed_cached * 374761393 + ix * 668265263 + iz * 2246822519 + salt * 3266489917
	h = (h ^ (h >> 15)) * -2048144777
	h = (h ^ (h >> 13)) * -1028477387
	h = h ^ (h >> 16)
	return float(h & 0xFFFFFF) / float(0x1000000)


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
	# The tutorial is a SOLO island — no portal islets rising from the shallows around it.
	if is_tutorial():
		return []
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value * 1000003 + _SALT_ISLES
	# The seed's own count, unless the config pins an exact number of islet dungeon portals.
	var count: int = ISLE_MIN + rng.randi() % ISLE_VAR
	var pinned: int = _portal_override()
	if pinned > 0:
		count = pinned
	# Kept well clear of the (now strongly warped, blobby) coast so an island lobe can't swallow an islet.
	var lo: float = R_COAST + 120.0
	var hi: float = R_COAST + 300.0
	var out: Array = []
	var attempts: int = 0
	while out.size() < count and attempts < 80:
		attempts += 1
		var ang: float = rng.randf() * TAU
		var rad: float = rng.randf_range(lo, hi)
		var c: Vector2 = Vector2(cos(ang), sin(ang)) * rad
		if _template == TEMPLATE_CRIMSON:
			c = _crimson_world(c)   # hug the oval coast (matches the stretched extent the islet gate uses)
			# Keep islets out of the East waterway corridor — the channel carve would otherwise submerge
			# their dungeon portal. (c is world space here; the channel is x>0 within WATERWAY_HALF of z=0.)
			if c.x > 0.0 and absf(c.y) < WATERWAY_HALF + 90.0:
				continue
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
	if r < R_COAST - 40.0 or r > R_COAST + 400.0:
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


## Seats a DESIGN-space 2D point on the generated surface as a WORLD Vector3: scales the XZ to world by
## ISLAND_SCALE, then samples the (scaled) surface height there. Every landmark point flows through here,
## so structures land on the right spot at any island scale.
static func _seated(seed_value: int, c: Vector2) -> Vector3:
	var w: Vector2 = c * island_scale()
	return Vector3(w.x, height_at(seed_value, w.x, w.y), w.y)
