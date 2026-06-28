## TerrainGenProfile — the single global, moddable tuning resource for map generation.
##
## Everything that used to live as scattered `const`s in BiomeMap / ChunkManager (noise
## frequencies, blend kernel size, path-leveling, snow line, the new smoothing and water-blend
## knobs, and the waterfall thresholds) lives here so it is tuneable in one place and moddable
## as a .tres. BiomeMap reads the ACTIVE profile through BiomeData; when none is loaded every
## getter returns the historical default, so the world is byte-identical to the pre-framework
## build until a profile overrides a value.
##
## SCALEABLE / "artsy fallback": a quality tier (0 = LOW, 1 = MED, 2 = HIGH; from
## VideoSettings.terrain_quality()) is passed to the tier-aware getters, which cheapen the
## generation under compute limits — fewer fbm octaves, the cheap slope CLAMP instead of the
## multi-sample low-pass, thinner/no waterfalls, fewer water-blend samples. The tier is a render
## setting only — it is NEVER encoded into the map id, so the same seed is the same world shape
## at any quality (only the artsy approximations differ).
class_name TerrainGenProfile
extends Resource

## Quality tiers (index into the *_by_tier arrays; also VideoSettings.terrain_quality()).
const QUALITY_LOW: int = 0
const QUALITY_MED: int = 1
const QUALITY_HIGH: int = 2
const QUALITY_DEFAULT: int = QUALITY_HIGH

@export_group("Biome field")
## Average biome blob size: cellular cell size = 1 / frequency (BiomeMap.REGION_FREQUENCY).
@export var region_frequency: float = 1.0 / 3800.0
## Domain-warp amplitude that bends cell borders into organic coastlines.
@export var warp_amplitude: float = 1100.0
## Radius of the 3×3 blend kernel — the widest a soft biome border can feather.
@export var blend_sample_spacing: float = 300.0
## How strongly blend_hardness sharpens a biome's border falloff (weight exponent span).
@export var hardness_exponent_span: float = 5.0

@export_group("Hill noise")
## Base frequency of the shared hill noise (each biome scales it by its hill_frequency).
@export var hill_frequency: float = 0.003
## FBM octaves at HIGH quality. Dropped a step at lower tiers (see fbm_octaves()).
@export var fbm_octaves: int = 3
## FBM gain (higher octaves' contribution). Softer = smoother slopes.
@export var fbm_gain: float = 0.4

@export_group("Smoothing (highlands/mountains)")
## Master switch: when false every smoothing knob is ignored (exact pre-framework shape).
@export var smoothing_enabled: bool = true
## Extra height low-pass strength applied biome-wide (0 = off). Eases the surface toward the
## average of `lowpass_radius` neighbour samples — the realistic, HIGH-tier rounding pass.
@export var lowpass_strength: float = 0.35
## World-unit offset of the low-pass neighbour samples.
@export var lowpass_radius: float = 12.0
## Low-pass iterations at HIGH tier (MED uses 1, LOW uses 0 + the slope clamp instead).
@export var lowpass_iterations_high: int = 2
## The cheap artsy fallback: cap the rise to a neighbour at this fraction (rise/run). 0 = off.
## Used at LOW tier (and anywhere a biome sets max_slope_clamp). Keeps terrain always navigable.
@export var slope_clamp: float = 0.85
## World-unit run over which slope_clamp is measured (≈ a couple of vertex spacings).
@export var slope_clamp_run: float = 12.0

@export_group("Path leveling")
## How strongly full SECONDARY road coverage pulls toward the smoothed grade (0..1).
@export var path_level_strength: float = 0.72
## How strongly the PRIMARY (road-core) coverage pulls toward flat — near 1.0 = a flat bench.
@export var primary_path_strength: float = 0.97
## Road coverage at/above which a vertex is treated as the primary (flat) path core.
@export var primary_path_threshold: float = 0.6
## Road coverage below which a vertex is barely a path (the feathered rim).
@export var secondary_path_threshold: float = 0.1
## Within the pull, how far the height eases toward the neighbour average (the smoothing).
@export var path_smooth: float = 0.85
## World-unit offset of the path smoothing neighbour samples.
@export var path_smooth_radius: float = 16.0
## Sample the 8 (incl. diagonal) neighbours rather than 4 cardinal — a smoother bench.
@export var path_use_diagonals: bool = true
## Smoothing iterations along paths at HIGH tier (LOW uses 1).
@export var path_iterations_high: int = 2

@export_group("Snow line")
## Elevation where snow tint begins (was ChunkManager.SNOW_START). Track any lowered mountains.
@export var snow_start: float = 58.0
## Elevation span over which snow ramps in (was ChunkManager.SNOW_SPAN).
@export var snow_span: float = 22.0

@export_group("Water blend & guard")
## Minimum summed weight of WATERED biomes for a position to carry surface water at all (below
## this the blended lake fades to dry land — no thin film on a dry shore).
@export var water_blend_floor: float = 0.18
## Suppress water where the local ground slope (1 - normal.y) exceeds this — keeps water off cliffs.
@export var water_max_slope: float = 0.45
## Require the ground to sit at least this far below the water line before flooding a spot (the swim
## query's still-water guard — keeps "you are in water" off a dry shore / cliff).
@export var water_min_depth: float = 0.25
## Depth band over which an inland water mesh's surface fades from transparent (at the waterline) to
## fully opaque — feathers the shoreline per-vertex so it follows the terrain crossing smoothly instead
## of stepping cell-by-cell (kills the old gridded edge / shore gap on the infinite map's lakes & ponds).
@export var shore_fade_depth: float = 1.2

@export_group("Waterfalls")
## A water-surface drop larger than this across a steep edge spawns a waterfall feature.
@export var waterfall_min_drop: float = 4.0
## Ground slope (1 - normal.y) above which a water-edge drop reads as a vertical fall.
@export var waterfall_slope: float = 0.5
## Per-eligible-edge spawn probability (hash-gated) at HIGH tier. Thinned/zeroed at low tiers.
@export var waterfall_density: float = 0.5


# ── Tier-aware getters (the "artsy fallback" scaling) ───────────────────────────────────────

## FBM octaves for a quality tier: HIGH = authored, MED = -1, LOW = -1 again (min 1).
func fbm_octaves_for(tier: int) -> int:
	match tier:
		QUALITY_LOW:
			return maxi(1, fbm_octaves - 1)
		QUALITY_MED:
			return maxi(1, fbm_octaves - 1)
		_:
			return fbm_octaves


## Height low-pass iterations for a tier (0 at LOW → the slope clamp is used instead).
func lowpass_iterations_for(tier: int) -> int:
	if not smoothing_enabled:
		return 0
	match tier:
		QUALITY_LOW:
			return 0
		QUALITY_MED:
			return 1
		_:
			return lowpass_iterations_high


## True when the cheap slope clamp should stand in for the low-pass (LOW tier, if a clamp is set).
func use_slope_clamp_for(tier: int) -> bool:
	return smoothing_enabled and slope_clamp > 0.0 and tier == QUALITY_LOW


## Path smoothing iterations for a tier (LOW collapses to a single pass).
func path_iterations_for(tier: int) -> int:
	return path_iterations_high if tier >= QUALITY_HIGH else 1


## Waterfall spawn probability for a tier (off at LOW, half at MED, full at HIGH).
func waterfall_density_for(tier: int) -> float:
	match tier:
		QUALITY_LOW:
			return 0.0
		QUALITY_MED:
			return waterfall_density * 0.5
		_:
			return waterfall_density


## Water-blend corner samples for a tier: 1 (flat quad) at LOW, 4 (sloping sheet) otherwise.
func water_blend_samples_for(tier: int) -> int:
	return 1 if tier == QUALITY_LOW else 4
