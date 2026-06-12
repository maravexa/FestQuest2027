## MapGenConfig — the authorable generation parameters for an infinite biome map.
##
## The map-maker (Dev Menu → Maps → Map Maker) builds one of these; it is encoded into the
## map id so EVERYTHING re-derives from the id string, exactly like the rest of the
## procedural pipeline (a save file records only the map_id and reconstructs the same world
## after a process restart — no runtime registration to forget).
##
## Id grammar:  infinite_<seed>             — the DEFAULT config (every biome, normal height
##                                            and biome size); byte-identical to the old maps.
##              infinite_<seed>_<token>     — a custom config, where <token> is
##                                            "<height>.<size>.<biome-mask-hex>" (dot-separated
##                                            so it never collides with the "_" id separator).
##
## BiomeMap reads the ACTIVE config (set by InfiniteMap when it loads) to shape the world:
## height presets scale every biome's deformation (superflat → extreme), size presets scale
## the biome-cell frequency (small → XXL biomes), and the biome mask selects which biomes the
## roster may paint.
class_name MapGenConfig

# ── Height presets: how strongly biomes deform the flat plane ──────────────────────
const HEIGHT_SUPERFLAT: int = 0
const HEIGHT_FLAT: int = 1
const HEIGHT_NORMAL: int = 2
const HEIGHT_HILLY: int = 3
const HEIGHT_EXTREME: int = 4
const HEIGHT_DEFAULT: int = HEIGHT_NORMAL
const HEIGHT_NAMES: Array[String] = ["Superflat", "Flat", "Normal", "Hilly", "Extreme"]
## Per-preset amplitude (noise) and base-height multipliers. Superflat zeroes both, so the
## world is a single flat plane; Extreme exaggerates both into dramatic terrain.
const _AMP_SCALE: Array[float] = [0.0, 0.3, 1.0, 1.7, 2.6]
const _BASE_SCALE: Array[float] = [0.0, 0.5, 1.0, 1.2, 1.5]

# ── Size presets: how large the biome cells are (lower frequency = bigger biomes) ──
const SIZE_SMALL: int = 0
const SIZE_NORMAL: int = 1
const SIZE_LARGE: int = 2
const SIZE_XL: int = 3
const SIZE_XXL: int = 4
const SIZE_DEFAULT: int = SIZE_NORMAL
const SIZE_NAMES: Array[String] = ["Small", "Normal", "Large", "XL", "XXL"]
## Frequency multiplier on BiomeMap.REGION_FREQUENCY. >1 shrinks biomes, <1 grows them.
const _SIZE_FREQ: Array[float] = [2.2, 1.0, 0.6, 0.42, 0.28]

var seed_value: int = 0
var height_preset: int = HEIGHT_DEFAULT
var size_preset: int = SIZE_DEFAULT
## Enabled biome territory ids (untyped Array to interop cleanly with BiomeData.all_biomes(),
## which returns an untyped Array). Empty is never valid (decode/normalise fills it with all).
var enabled_biomes: Array = []


func _init(seed_val: int = 0) -> void:
	seed_value = seed_val
	enabled_biomes = BiomeData.all_biomes().duplicate()


# ── Derived shaping scalars (read by BiomeMap) ─────────────────────────────────────

func amp_scale() -> float:
	return _AMP_SCALE[clampi(height_preset, 0, _AMP_SCALE.size() - 1)]


func base_scale() -> float:
	return _BASE_SCALE[clampi(height_preset, 0, _BASE_SCALE.size() - 1)]


func size_freq_mult() -> float:
	return _SIZE_FREQ[clampi(size_preset, 0, _SIZE_FREQ.size() - 1)]


## True when this biome is allowed in the roster. An empty set (shouldn't happen) admits all.
func biome_enabled(territory: int) -> bool:
	return enabled_biomes.is_empty() or enabled_biomes.has(territory)


## True when every field is at its default — the config that produces a plain `infinite_<seed>`
## id (no token), so existing maps stay byte-identical.
func is_default() -> bool:
	return height_preset == HEIGHT_DEFAULT and size_preset == SIZE_DEFAULT \
			and enabled_biomes.size() == BiomeData.all_biomes().size()


# ── Biome bitmask (over the canonical sorted biome list) ───────────────────────────

func biome_mask() -> int:
	var all: Array = BiomeData.all_biomes()
	var mask: int = 0
	for i in range(all.size()):
		if enabled_biomes.has(int(all[i])):
			mask |= (1 << i)
	return mask


func set_biome_mask(mask: int) -> void:
	var all: Array = BiomeData.all_biomes()
	enabled_biomes = []
	for i in range(all.size()):
		if mask & (1 << i):
			enabled_biomes.append(int(all[i]))
	# Never leave the roster empty — a world with no biomes can't paint anything.
	if enabled_biomes.is_empty():
		enabled_biomes = BiomeData.all_biomes().duplicate()


## Flips a biome on/off, keeping at least one enabled.
func toggle_biome(territory: int) -> void:
	if enabled_biomes.has(territory):
		if enabled_biomes.size() > 1:
			enabled_biomes.erase(territory)
	else:
		enabled_biomes.append(territory)


# ── Id encoding ────────────────────────────────────────────────────────────────────

## The dot-separated config token, or "" for the default config (so the id stays
## `infinite_<seed>`). Form: "<height>.<size>.<mask-hex>".
func to_token() -> String:
	if is_default():
		return ""
	return "%d.%d.%s" % [height_preset, size_preset, String.num_int64(biome_mask(), 16)]


## Rebuilds a config from a seed and an id token (the empty token yields the default config).
static func from_token(seed_val: int, token: String) -> MapGenConfig:
	var cfg := MapGenConfig.new(seed_val)
	if token.is_empty():
		return cfg
	var parts: PackedStringArray = token.split(".")
	if parts.size() >= 1 and parts[0].is_valid_int():
		cfg.height_preset = clampi(int(parts[0]), 0, HEIGHT_NAMES.size() - 1)
	if parts.size() >= 2 and parts[1].is_valid_int():
		cfg.size_preset = clampi(int(parts[1]), 0, SIZE_NAMES.size() - 1)
	if parts.size() >= 3:
		cfg.set_biome_mask(String(parts[2]).hex_to_int())
	return cfg


func duplicate_config() -> MapGenConfig:
	var cfg := MapGenConfig.new(seed_value)
	cfg.height_preset = height_preset
	cfg.size_preset = size_preset
	cfg.enabled_biomes = enabled_biomes.duplicate()
	return cfg
