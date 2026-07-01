## IslandGenConfig — the authorable generation parameters for an island map.
##
## The Map Maker (title screen → Map Maker) builds one of these; like MapGenConfig (its infinite-map
## sibling) it is encoded into the map id so EVERYTHING re-derives from the id string — a save records
## only the map_id and reconstructs the same island after a process restart, with no runtime
## registration to forget.
##
## Id grammar (the slice after `island_<seed>_`):
##   island_<seed>                          — the DEFAULT Circle Island (no suffix); byte-identical to
##                                            the original ids and saves.
##   island_<seed>_<template>               — a non-default template at default knobs (e.g. "crimson").
##   island_<seed>_<template>.<p>.<o>.<i>.<n> — a fully-tuned config: template token, then the dotted
##                                            numeric fields (peak / ocean / islands / portal-count).
##                                            Dots never collide with the "_" id separator.
##
## IslandOceanProvider reads the ACTIVE config (installed by IslandMap when the map loads) to shape the
## world: the peak preset scales the central land relief, the ocean preset scales the surrounding sea
## depth, the islands preset sets how dense the scattered ocean-island field is, and the portal count
## overrides how many islet dungeon portals spawn. Every default leaves the field untouched (×1 / the
## seed's own count), so a default config generates exactly the original island.
class_name IslandGenConfig

# ── Templates (the swappable central layout — see IslandOceanProvider) ──────────────
## "tutorial" is appended (index 2) so existing template indices stay stable. Shape-wise it is a
## deliberately FLAT castaway isle — a low grass interior fringed by a beach rim, with none of the Circle
## island's volcano / crater / hills / fort / lagoon relief (IslandOceanProvider.is_tutorial() drives its
## own flat beach+grass height/biome field); the tutorial-specific CONTENT (no boats, sharks, the central
## fern cluster + trapdoor, clustered ground cover) is handled by IslandMap branching on this template token.
const TEMPLATE_NAMES: Array[String] = ["Circle Island", "Crimson Cove", "Crimson Cove Tutorial"]
const TEMPLATE_TOKENS: Array[StringName] = [&"circle", &"crimson", &"tutorial"]

# ── Peak preset: how tall the central island relief is (scales land height) ─────────
const PEAK_GENTLE: int = 0
const PEAK_NORMAL: int = 1
const PEAK_TOWERING: int = 2
const PEAK_DEFAULT: int = PEAK_NORMAL
const PEAK_NAMES: Array[String] = ["Gentle", "Normal", "Towering"]
const _PEAK_SCALE: Array[float] = [0.6, 1.0, 1.5]

# ── Ocean preset: how deep / steep the surrounding sea is (scales ocean depth) ──────
const OCEAN_CALM: int = 0
const OCEAN_NORMAL: int = 1
const OCEAN_ABYSSAL: int = 2
const OCEAN_DEFAULT: int = OCEAN_NORMAL
const OCEAN_NAMES: Array[String] = ["Calm shallows", "Normal", "Abyssal"]
const _DEPTH_SCALE: Array[float] = [0.55, 1.0, 1.6]

# ── Islands preset: density of the scattered ocean-island field ─────────────────────
const ISLANDS_NONE: int = 0
const ISLANDS_SPARSE: int = 1
const ISLANDS_NORMAL: int = 2
const ISLANDS_DENSE: int = 3
const ISLANDS_DEFAULT: int = ISLANDS_NORMAL
const ISLANDS_NAMES: Array[String] = ["None", "Sparse", "Normal", "Dense"]
## Absolute RISE_DENSITY value (fraction of grid cells that carry a rise). 0 disables the field.
const _RISE_DENSITY: Array[float] = [0.0, 0.3, 0.6, 0.85]

## Portal count: 0 = the seed's own default (ISLE_MIN + a seeded jitter); 1..MAX_PORTALS = exact.
const MAX_PORTALS: int = 12

# ── Size preset: the island's horizontal FOOTPRINT (ISLAND_SCALE) ────────────────────
const SIZE_DEFAULT: int = 1
const SIZE_NAMES: Array[String] = ["Small", "Medium", "Large"]
## Tripled from the first pass ([0.35, 0.5, 0.7]) for a realistic character-relative size, then HALVED
## (was [1.05, 1.5, 2.1]) so the main island is half as wide — Medium (default) mirrors ISLAND_SCALE=0.75.
const _SIZE_SCALE: Array[float] = [0.525, 0.75, 1.05]

# ── Erosion preset: how rugged the ridged-valley erosion carves the flanks ───────────
const EROSION_DEFAULT: int = 1
const EROSION_NAMES: Array[String] = ["Smooth", "Eroded", "Rugged"]
const _EROSION_MULT: Array[float] = [0.25, 1.0, 2.0]

# ── Climate preset: a moisture bias (drier ↔ wetter) shifting the windward/leeward biomes ──
const CLIMATE_DEFAULT: int = 1
const CLIMATE_NAMES: Array[String] = ["Arid", "Balanced", "Lush"]
const _CLIMATE_OFFSET: Array[float] = [-0.18, 0.0, 0.18]

var seed_value: int = 0
var template_index: int = 0
var peak_preset: int = PEAK_DEFAULT
var ocean_preset: int = OCEAN_DEFAULT
var islands_preset: int = ISLANDS_DEFAULT
var portal_count: int = 0
var size_preset: int = SIZE_DEFAULT
var erosion_preset: int = EROSION_DEFAULT
var climate_preset: int = CLIMATE_DEFAULT


func _init(seed_val: int = 0) -> void:
	seed_value = seed_val


# ── Derived shaping scalars (read by IslandOceanProvider) ───────────────────────────

func template_token() -> StringName:
	return TEMPLATE_TOKENS[clampi(template_index, 0, TEMPLATE_TOKENS.size() - 1)]


func peak_scale() -> float:
	return _PEAK_SCALE[clampi(peak_preset, 0, _PEAK_SCALE.size() - 1)]


func depth_scale() -> float:
	return _DEPTH_SCALE[clampi(ocean_preset, 0, _DEPTH_SCALE.size() - 1)]


func rise_density() -> float:
	return _RISE_DENSITY[clampi(islands_preset, 0, _RISE_DENSITY.size() - 1)]


func size_scale() -> float:
	return _SIZE_SCALE[clampi(size_preset, 0, _SIZE_SCALE.size() - 1)]


func erosion_mult() -> float:
	return _EROSION_MULT[clampi(erosion_preset, 0, _EROSION_MULT.size() - 1)]


func climate_offset() -> float:
	return _CLIMATE_OFFSET[clampi(climate_preset, 0, _CLIMATE_OFFSET.size() - 1)]


## True when every TUNABLE knob is at its default — the config whose id carries no dotted token (the
## template token alone still appears, so a default-knob Crimson is `island_<seed>_crimson`).
func knobs_are_default() -> bool:
	return peak_preset == PEAK_DEFAULT and ocean_preset == OCEAN_DEFAULT \
			and islands_preset == ISLANDS_DEFAULT and portal_count == 0 \
			and size_preset == SIZE_DEFAULT and erosion_preset == EROSION_DEFAULT \
			and climate_preset == CLIMATE_DEFAULT


# ── Id encoding ──────────────────────────────────────────────────────────────────────

## The id suffix after `island_<seed>` (WITHOUT the leading "_"): "" for the plain default Circle, the
## template token alone at default knobs, or the dotted form
## "<template>.<peak>.<ocean>.<islands>.<portal>.<size>.<erosion>.<climate>".
func id_suffix() -> String:
	var tmpl: String = String(template_token())
	if knobs_are_default():
		# Circle at default knobs needs no suffix at all (keeps the original `island_<seed>` id).
		return "" if template_index == 0 else tmpl
	return "%s.%d.%d.%d.%d.%d.%d.%d" % [tmpl, peak_preset, ocean_preset, islands_preset, portal_count,
			size_preset, erosion_preset, climate_preset]


## The template token in an island id's suffix slice (the part before the first dot), or "circle".
static func template_of_suffix(suffix: String) -> StringName:
	var head: String = suffix.split(".")[0] if not suffix.is_empty() else ""
	return StringName(head) if head != "" else &"circle"


## Rebuilds a config from a seed and the island id's suffix slice (slice 2 of the id). An empty suffix
## yields the default Circle; "<template>" yields that template at default knobs; the dotted form
## restores every knob. Unknown / malformed fields fall back to their defaults (forward-compatible).
static func from_suffix(seed_val: int, suffix: String) -> IslandGenConfig:
	var cfg := IslandGenConfig.new(seed_val)
	if suffix.is_empty():
		return cfg
	var parts: PackedStringArray = suffix.split(".")
	cfg.template_index = _index_of_token(parts[0])
	if parts.size() >= 2 and parts[1].is_valid_int():
		cfg.peak_preset = clampi(int(parts[1]), 0, PEAK_NAMES.size() - 1)
	if parts.size() >= 3 and parts[2].is_valid_int():
		cfg.ocean_preset = clampi(int(parts[2]), 0, OCEAN_NAMES.size() - 1)
	if parts.size() >= 4 and parts[3].is_valid_int():
		cfg.islands_preset = clampi(int(parts[3]), 0, ISLANDS_NAMES.size() - 1)
	if parts.size() >= 5 and parts[4].is_valid_int():
		cfg.portal_count = clampi(int(parts[4]), 0, MAX_PORTALS)
	if parts.size() >= 6 and parts[5].is_valid_int():
		cfg.size_preset = clampi(int(parts[5]), 0, SIZE_NAMES.size() - 1)
	if parts.size() >= 7 and parts[6].is_valid_int():
		cfg.erosion_preset = clampi(int(parts[6]), 0, EROSION_NAMES.size() - 1)
	if parts.size() >= 8 and parts[7].is_valid_int():
		cfg.climate_preset = clampi(int(parts[7]), 0, CLIMATE_NAMES.size() - 1)
	return cfg


static func _index_of_token(token: String) -> int:
	var i: int = TEMPLATE_TOKENS.find(StringName(token))
	return i if i >= 0 else 0


func duplicate_config() -> IslandGenConfig:
	var cfg := IslandGenConfig.new(seed_value)
	cfg.template_index = template_index
	cfg.peak_preset = peak_preset
	cfg.ocean_preset = ocean_preset
	cfg.islands_preset = islands_preset
	cfg.portal_count = portal_count
	cfg.size_preset = size_preset
	cfg.erosion_preset = erosion_preset
	cfg.climate_preset = climate_preset
	return cfg
