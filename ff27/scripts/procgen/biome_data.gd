## BiomeData — the per-biome generation parameters behind the painted biome map.
## "Biome" and "zone"/"territory" are the same thing: entries are keyed by
## ZoneData.Territory, so the biome map, fog, zone profiles (vegetation + minerals
## spawn tables) and the zone HUD all speak one vocabulary.
##
## Each biome shapes the terrain with TWO independent variables:
##   • base_height — the biome's baseline elevation (its "height"). This is what makes one biome
##     sit higher than its neighbours: the mountains tower over the highlands, which sit over the
##     forest, the meadows, and finally the bog (the lowest). Standing on a mountain and looking
##     out, the elevation drop to an adjacent biome IS the difference in their base heights.
##   • slope — how hilly the biome is (the amplitude of its hill noise). High slope = dramatic
##     crags; low slope = a near-flat plain at the biome's base height. (This is the variable the
##     old `height_amplitude` controlled; it was renamed to `slope` to name the two axes clearly.)
## `hill_frequency` still tunes the noise scale (broad rolling vs. tight crags).
##
## BiomeMap blends both across biome borders, so the base-height difference becomes a smooth
## elevation ramp between biomes (widened in the wider-blending pass) rather than a cliff.
##
## What lives here (and what doesn't):
##   • Terrain painting/shaping for the infinite biome map — base_height (baseline elevation),
##     slope (how strongly this biome's hill noise deforms the plane), hill_frequency (broad
##     rolling vs. tight crags), ground_color, and blend_hardness (0 = melts gently into
##     neighbours, 1 = abrupt border) used by BiomeMap for both colour and height blending.
##   • roster_weight — how much of the infinite world the biome claims.
##   • grape_item — which grape variety this biome's vines bear (VineSystem reads it).
##   • urban — City-style biomes scatter sparse urban props instead of woodland.
##   • tree_mature_chance — chance a scattered tall tree spawns fully grown (level 10);
##     the Ancient Forest's "over half its trees are fully grown" rule.
## WHAT spawns (species, weights, densities — including each biome's ore and gem
## tables) stays in ZoneProfiles' layer tables; this file never duplicates them.
class_name BiomeData

## Fallback grape for vines growing outside any mapped biome.
const DEFAULT_GRAPE: StringName = &"wild_grapes"

const BIOMES: Dictionary = {
	# Badlands (was the Parking Lot): cracked flats, low-lying, hard border against neighbours.
	ZoneData.Territory.PARKING_LOT: {
		"blend_hardness": 0.8,
		"base_height": 8.0, "slope": 6.0, "hill_frequency": 1.2,
		"ground_color": Color(0.42, 0.38, 0.33),
		"grape_item": &"wild_grapes",
		"roster_weight": 0.8, "urban": false, "tree_mature_chance": 0.0,
	},
	# City (was The Capitol): flat-ish paved patches on raised ground, with an abrupt edge.
	ZoneData.Territory.THE_CAPITOL: {
		"blend_hardness": 0.9,
		"base_height": 14.0, "slope": 4.0, "hill_frequency": 0.6,
		"ground_color": Color(0.5, 0.45, 0.4),
		"grape_item": &"imperial_grapes",
		"roster_weight": 0.7, "urban": true, "tree_mature_chance": 0.0,
	},
	# Bog (was Murkwater Marsh): the LOWEST biome — a sunken, near-flat basin that oozes gently
	# into its neighbours. Dark, near-opaque swamp water sits high over its terrain, drowning most
	# of the biome.
	ZoneData.Territory.MURKWATER_MARSH: {
		"blend_hardness": 0.25,
		"base_height": -4.0, "slope": 4.0, "hill_frequency": 0.7,
		"ground_color": Color(0.25, 0.3, 0.22),
		"grape_item": &"bog_grapes",
		"roster_weight": 1.0, "urban": false, "tree_mature_chance": 0.0,
		"water_level": 1.0, "water_color": Color(0.1, 0.16, 0.12, 0.96),
	},
	# Highlands (was Trashfighter Highlands): high, properly hilly, soft borders; random ponds and
	# lakes fill the valleys. Sits well above the lowland biomes, below the mountains. `slope` was
	# trimmed (18 → 14) and `slope_rolloff` added so the hills read as rolling highland rather than
	# spiky crags that catch the player — the navigability pass.
	ZoneData.Territory.TRASHFIGHTER_HIGHLANDS: {
		"blend_hardness": 0.35,
		"base_height": 36.0, "slope": 14.0, "hill_frequency": 0.9, "slope_rolloff": 0.5,
		"ground_color": Color(0.3, 0.45, 0.22),
		"grape_item": &"highland_grapes",
		"roster_weight": 1.0, "urban": false, "tree_mature_chance": 0.0,
		"water_level": 26.0, "water_color": Color(0.2, 0.42, 0.6, 0.75),
	},
	# Frost Mountains (was Pinefrost Mountain): the HIGHEST biome — tall, towering over everything
	# around it. `slope` was trimmed (34 → 26) and `slope_rolloff` added so the peaks round into
	# climbable ridgelines instead of single-vertex spikes (still the most dramatic biome).
	ZoneData.Territory.PINEFROST_MOUNTAIN: {
		"blend_hardness": 0.7,
		"base_height": 60.0, "slope": 26.0, "hill_frequency": 1.1, "slope_rolloff": 0.5,
		"ground_color": Color(0.55, 0.6, 0.65),
		"grape_item": &"frost_grapes",
		"roster_weight": 0.9, "urban": false, "tree_mature_chance": 0.0,
	},
	# Ancient Forest: medium-high and medium hilly; over half its tall trees spawn fully grown.
	ZoneData.Territory.ANCIENT_FOREST: {
		"blend_hardness": 0.5,
		"base_height": 24.0, "slope": 12.0, "hill_frequency": 0.9, "slope_rolloff": 0.3,
		"ground_color": Color(0.18, 0.32, 0.16),
		"grape_item": &"wild_grapes",
		"roster_weight": 1.0, "urban": false, "tree_mature_chance": 0.6,
	},
	# Desert: a low, almost-flat (lightly hilly) basin of cactus and thorn scrub, gold underfoot.
	# Only the deepest pockets hold water — sparse oases.
	ZoneData.Territory.DESERT: {
		"blend_hardness": 0.5,
		"base_height": 10.0, "slope": 5.0, "hill_frequency": 0.9,
		"ground_color": Color(0.8, 0.7, 0.45),
		"grape_item": &"wild_grapes",
		"roster_weight": 0.9, "urban": false, "tree_mature_chance": 0.0,
		"water_level": 6.0, "water_color": Color(0.25, 0.6, 0.72, 0.72),
	},
	# Tundra: a raised, mostly flat plateau, nothing taller than a bush, gem-rich ground.
	ZoneData.Territory.TUNDRA: {
		"blend_hardness": 0.3,
		"base_height": 16.0, "slope": 4.0, "hill_frequency": 0.8,
		"ground_color": Color(0.6, 0.66, 0.6),
		"grape_item": &"frost_grapes",
		"roster_weight": 0.9, "urban": false, "tree_mature_chance": 0.0,
	},
	# Meadow: low-lying and mostly flat, few sparse trees, berries and flowers everywhere; the low
	# spots pool into occasional ponds and small lakes.
	ZoneData.Territory.MEADOW: {
		"blend_hardness": 0.2,
		"base_height": 12.0, "slope": 4.0, "hill_frequency": 0.8,
		"ground_color": Color(0.4, 0.6, 0.28),
		"grape_item": &"wild_grapes",
		"roster_weight": 1.1, "urban": false, "tree_mature_chance": 0.0,
		"water_level": 9.0, "water_color": Color(0.24, 0.5, 0.66, 0.75),
	},
	# Ocean: an all-water biome. A deep, near-flat seabed sits far below sea level, so the
	# whole biome floods — there is no dry ground to stand on, only open water to swim. Soft
	# borders melt its shore into neighbours. Shares ISLAND's water_level so an island ringed
	# by ocean has one continuous, seamless sea surface.
	ZoneData.Territory.OCEAN: {
		"blend_hardness": 0.12,
		"base_height": -8.0, "slope": 1.5, "hill_frequency": 0.6,
		"ground_color": Color(0.42, 0.52, 0.5),
		"grape_item": &"wild_grapes",
		"roster_weight": 1.0, "urban": false, "tree_mature_chance": 0.0,
		# Tropical cyan — pulled toward the bright shallows (but still deeper/darker than them) so the
		# island's "blue" middle-depth ocean reads turquoise rather than a flat grey-blue.
		"water_level": 6.0, "water_color": Color(0.13, 0.5, 0.62, 0.78),
	},
	# Island: a low sandy rise that sits just above the shared sea level, so its interior is
	# dry sand (palms with coconuts grow here) and its margins shelve gently into shallow
	# water — a beach. Over half its palms spawn fully grown. Pairs with OCEAN (same
	# water_level) so islands read as land surrounded by sea.
	ZoneData.Territory.ISLAND: {
		"blend_hardness": 0.2,
		"base_height": 9.0, "slope": 2.5, "hill_frequency": 0.7,
		"ground_color": Color(0.86, 0.78, 0.52),
		"grape_item": &"wild_grapes",
		"roster_weight": 0.5, "urban": false, "tree_mature_chance": 0.5,
		"water_level": 6.0, "water_color": Color(0.2, 0.55, 0.66, 0.7),
	},
}

## The island map's biomes (VOLCANO / HILLS / LAGOON / FORT / BEACH / DOCKS and the SHALLOW/DEEP
## ocean rings). Kept SEPARATE from BIOMES — and excluded from all_biomes() — so the infinite biome
## roster never selects them; they appear only on the chunk-streamed island, where IslandOceanProvider
## drives the SHAPE (height) radially and these supply the colour + water tint the chunk pipeline
## reads (params() falls back here). base_height/slope are unused on the island (the provider overrides
## height) but kept sane. Water biomes share the island's flat sea (the provider returns SEA_LEVEL);
## only their water_color/tint is read here. OCEAN (the "blue" middle ring) reuses its BIOMES entry.
const ISLAND_BIOMES: Dictionary = {
	ZoneData.Territory.VOLCANO: {
		"blend_hardness": 0.6, "base_height": 90.0, "slope": 8.0, "hill_frequency": 1.0,
		"ground_color": Color(0.26, 0.16, 0.14),  # dark basalt
		"roster_weight": 0.0,
	},
	ZoneData.Territory.HILLS: {
		"blend_hardness": 0.3, "base_height": 30.0, "slope": 6.0, "hill_frequency": 0.9,
		"ground_color": Color(0.34, 0.56, 0.24),  # lush green
		"roster_weight": 0.0,
	},
	# GRASS — identical to HILLS (the proc-gen ocean islands' interior); see IslandOceanProvider.
	ZoneData.Territory.GRASS: {
		"blend_hardness": 0.3, "base_height": 30.0, "slope": 6.0, "hill_frequency": 0.9,
		"ground_color": Color(0.34, 0.56, 0.24),  # lush green
		"roster_weight": 0.0,
	},
	ZoneData.Territory.LAGOON: {
		"blend_hardness": 0.2, "base_height": -6.0, "slope": 1.5, "hill_frequency": 0.7,
		"ground_color": Color(0.36, 0.78, 0.72),  # bright sand under turquoise
		"water_level": 0.0, "water_color": Color(0.2, 0.7, 0.72, 0.62),  # clear turquoise
		"roster_weight": 0.0,
	},
	ZoneData.Territory.FORT: {
		"blend_hardness": 0.5, "base_height": 28.0, "slope": 2.0, "hill_frequency": 0.8,
		"ground_color": Color(0.5, 0.52, 0.36),   # dry grass over stone
		"roster_weight": 0.0,
	},
	ZoneData.Territory.BEACH: {
		"blend_hardness": 0.2, "base_height": 6.0, "slope": 2.0, "hill_frequency": 0.7,
		"ground_color": Color(0.9, 0.83, 0.62),   # pale sand
		"roster_weight": 0.0,
	},
	ZoneData.Territory.DOCKS: {
		"blend_hardness": 0.4, "base_height": 4.0, "slope": 1.5, "hill_frequency": 0.7,
		"ground_color": Color(0.6, 0.52, 0.4),    # wet sand / boards
		"roster_weight": 0.0,
	},
	ZoneData.Territory.SHALLOW_OCEAN: {
		"blend_hardness": 0.12, "base_height": -10.0, "slope": 2.0, "hill_frequency": 0.7,
		"ground_color": Color(0.5, 0.6, 0.5),
		"water_level": 0.0, "water_color": Color(0.2, 0.62, 0.66, 0.6),  # clear bright shallows
		"roster_weight": 0.0,
	},
	ZoneData.Territory.DEEP_OCEAN: {
		"blend_hardness": 0.12, "base_height": -70.0, "slope": 4.0, "hill_frequency": 0.6,
		"ground_color": Color(0.16, 0.22, 0.26),
		"water_level": 0.0, "water_color": Color(0.06, 0.2, 0.4, 0.9),   # dark, near-opaque depths
		"roster_weight": 0.0,
	},
}

## Finite festival-map water lines (absolute world Y in the festival map's HEIGHT_SCALE'd
## vertical space — a DIFFERENT space than the infinite map's base_height units above, which
## is why these are calibrated separately). Only the Bog basin floods on the festival map;
## its lowest cell sits near y=0 while its neighbours rise to y≥80, so a water line at y=16
## drowns the deep swamp and leaves a wadeable shore. Tune against the festival terrain.
const FESTIVAL_WATER: Dictionary = {
	ZoneData.Territory.MURKWATER_MARSH: 16.0,
	# The island map's sea. The surrounding ocean and the inland lagoon share one flat
	# surface at y = 0; IslandMapGenerator builds every dry biome above this line and the
	# seabeds below it, so the ocean floods the rim, the lagoon fills its basin, and the
	# beaches stay dry. Both biomes are finite-map only (never in the procedural territory
	# pool or on the festival map), so these lines are inert anywhere but the island map.
	ZoneData.Territory.OCEAN: 0.0,
	ZoneData.Territory.LAGOON: 0.0,
}

## Sentinel water level meaning "this biome has no surface water".
const NO_WATER: float = -1.0e9


## True when `territory` has surface water (a water_level was authored for it).
static func has_water(territory: int) -> bool:
	return params(territory).has("water_level")


## The flat surface-water height for `territory` (NO_WATER when it has none). Terrain that
## dips below this level is flooded by the chunk water mesh.
static func water_level(territory: int) -> float:
	return float(params(territory).get("water_level", NO_WATER))


## The (RGBA, alpha = opacity) water tint for `territory`. Bog water is near-opaque; the
## clearer biomes let the bottom show through.
static func water_color(territory: int) -> Color:
	return params(territory).get("water_color", Color(0.2, 0.45, 0.6, 0.75))


## True when `territory` carries a festival-map water line (only the Bog does today).
static func has_festival_water(territory: int) -> bool:
	return FESTIVAL_WATER.has(territory)


## The festival-map water-surface Y for `territory` (NO_WATER when it has none). Calibrated
## in the festival terrain's HEIGHT_SCALE'd vertical space, separate from water_level().
static func festival_water_level(territory: int) -> float:
	return float(FESTIVAL_WATER.get(territory, NO_WATER))


## Per-biome param overrides installed by a mod's BiomeProfileSet (empty = use the built-in
## BIOMES const). A plain Dictionary of primitives after load — read-only on the hot path, so
## concurrent worker reads stay safe exactly like the const it shadows. Set once on the main
## thread (BiomeMap.apply_profile_set) before any streaming worker runs.
static var _override: Dictionary = {}


## Installs per-biome overrides (territory -> param dict, BIOMES shape). Pass {} to clear.
static func set_overrides(overrides: Dictionary) -> void:
	_override = overrides if overrides != null else {}


## The parameter block for `territory` (a mod override if present, else the built-in default),
## or an empty Dictionary for an unknown one.
static func params(territory: int) -> Dictionary:
	if _override.has(territory):
		return _override[territory]
	if BIOMES.has(territory):
		return BIOMES[territory]
	# Island-only biomes live in their own table so the infinite roster (all_biomes) never sees them.
	return ISLAND_BIOMES.get(territory, {})


## How abruptly `territory` borders its neighbours (0 gentle … 1 hard).
static func blend_hardness(territory: int) -> float:
	return float(params(territory).get("blend_hardness", 0.5))


## The biome's baseline elevation — what makes one biome sit higher than another.
static func base_height(territory: int) -> float:
	return float(params(territory).get("base_height", 5.0))


## How hilly the biome is (the amplitude of its hill noise about base_height).
static func slope(territory: int) -> float:
	return float(params(territory).get("slope", 10.0))


## The grape item id a vine bears in `territory` (DEFAULT_GRAPE when unmapped).
static func grape_item(territory: int) -> StringName:
	return StringName(params(territory).get("grape_item", DEFAULT_GRAPE))


## Chance a scattered tall tree in `territory` spawns fully grown (level 10).
static func tree_mature_chance(territory: int) -> float:
	return float(params(territory).get("tree_mature_chance", 0.0))


## Hill-noise gradient attenuation for `territory` (0 = off). Rounds steep local crags into
## navigable slopes — the highlands/mountains de-spike knob, read by BiomeMap._height_for_weights.
static func slope_rolloff(territory: int) -> float:
	return float(params(territory).get("slope_rolloff", 0.0))


## Whether `territory` shapes its hill noise as ridged (smooth ridgelines vs. chaotic spikes).
static func ridged(territory: int) -> bool:
	return bool(params(territory).get("ridged", false))


## Ridge peak sharpness for `territory` (only used when ridged()).
static func ridged_sharpness(territory: int) -> float:
	return float(params(territory).get("ridged_sharpness", 1.0))


## Per-biome rise/run cap for `territory` (0 = inherit the global slope clamp).
static func max_slope_clamp(territory: int) -> float:
	return float(params(territory).get("max_slope_clamp", 0.0))


## How strongly `territory`'s water level participates in cross-border water blending
## (dry biomes never reach here; watered biomes default to a full share).
static func water_blend_weight(territory: int) -> float:
	return float(params(territory).get("water_blend_weight", 1.0))


## Deepest water (water_level − ground) an aquatic plant may root in for `territory`. Kept below
## a full-grown reed's height so a rooted aquatic plant always pokes above the surface.
static func aquatic_max_depth(territory: int) -> float:
	return float(params(territory).get("aquatic_max_depth", 1.6))


## How far an aquatic plant's top clears the surface when fully emergent in `territory`.
static func aquatic_emergent_height(territory: int) -> float:
	return float(params(territory).get("aquatic_emergent_height", 0.8))


## All biome territory ids, in stable (sorted) order.
static func all_biomes() -> Array:
	var ids: Array = BIOMES.keys()
	ids.sort()
	return ids
