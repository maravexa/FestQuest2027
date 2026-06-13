## BiomeProfile — the moddable per-biome generation parameters.
##
## One profile per biome (keyed by `territory` = a ZoneData.Territory id). This is the .tres
## form of what used to be a hardcoded entry in BiomeData.BIOMES; BiomeData flattens a set of
## these into its param-dict snapshot at load, so every existing BiomeData accessor keeps
## reading the same shape and no call site changes. Every field has a default, so a partially
## authored profile (or a mod that only tweaks one biome) is always valid.
##
## "What spawns" (species/weights/densities) is NOT here — it stays in ZoneProfiles' layer
## tables. This resource only shapes the LAND (height/colour/blend) and the WATER (level/tint/
## aquatic depth budget) for one biome.
class_name BiomeProfile
extends Resource

@export_group("Identity")
## The ZoneData.Territory id this profile configures.
@export var territory: int = 0
## Human-readable note (editor only).
@export var note: String = ""

@export_group("Terrain shape")
## 0 = melts gently into neighbours, 1 = abrupt border.
@export var blend_hardness: float = 0.5
## The biome's baseline elevation — what makes one biome sit higher than another.
@export var base_height: float = 5.0
## How hilly the biome is (the amplitude of its hill noise about base_height).
@export var slope: float = 10.0
## Noise scale multiplier on the shared hill frequency (broad rolling vs. tight crags).
@export var hill_frequency: float = 1.0

@export_group("Smoothing (per-biome overrides)")
## Attenuate hill noise where its local gradient is steep (0 = off) — rounds crags, keeps slopes.
@export var slope_rolloff: float = 0.0
## Treat this biome's hill noise as ridged (1 - abs(n)) for smooth ridgelines instead of spikes.
@export var ridged: bool = false
## How sharply the ridge peaks (higher = pointier; lower = rounder). Only used when `ridged`.
@export var ridged_sharpness: float = 1.0
## Per-biome cap on rise/run (0 = inherit the global slope_clamp). Steep biomes set this small.
@export var max_slope_clamp: float = 0.0

@export_group("Appearance & roster")
@export var ground_color: Color = Color(0.4, 0.5, 0.3)
## How much of the infinite world the biome claims (roster copies ∝ this).
@export var roster_weight: float = 1.0
## City-style biomes scatter sparse urban props instead of woodland.
@export var urban: bool = false
## Chance a scattered tall tree spawns fully grown (level 10).
@export var tree_mature_chance: float = 0.0
## Which grape variety this biome's vines bear.
@export var grape_item: StringName = &"wild_grapes"

@export_group("Water")
## Whether this biome has surface water at all.
@export var has_water: bool = false
## Flat surface-water height (in base-height units; scaled by the height preset at read time).
@export var water_level: float = 0.0
## Water tint (alpha = opacity). Near-opaque swamp vs. clear sea.
@export var water_color: Color = Color(0.2, 0.45, 0.6, 0.75)
## How strongly this biome's water level participates in cross-border blending (dry biomes = 0).
@export var water_blend_weight: float = 1.0
## Finite festival-map water line (absolute Y in the festival HEIGHT_SCALE space; <= NO_WATER
## means none). Calibrated separately from `water_level`.
@export var festival_water_level: float = -1.0e9

@export_group("Aquatic vegetation")
## Deepest water (water_level − ground) an aquatic plant may root in and still poke above.
@export var aquatic_max_depth: float = 3.0
## How far an aquatic plant's top clears the surface when fully emergent.
@export var aquatic_emergent_height: float = 0.8


## Flattens this profile into the param-dict shape BiomeData.BIOMES used, so BiomeData's static
## accessors read it unchanged. Only writes `water_level`/`water_color` when `has_water` so
## `BiomeData.has_water()` (a `.has("water_level")` test) stays correct.
func to_params() -> Dictionary:
	var p: Dictionary = {
		"blend_hardness": blend_hardness,
		"base_height": base_height,
		"slope": slope,
		"hill_frequency": hill_frequency,
		"slope_rolloff": slope_rolloff,
		"ridged": ridged,
		"ridged_sharpness": ridged_sharpness,
		"max_slope_clamp": max_slope_clamp,
		"ground_color": ground_color,
		"roster_weight": roster_weight,
		"urban": urban,
		"tree_mature_chance": tree_mature_chance,
		"grape_item": grape_item,
		"water_blend_weight": water_blend_weight,
		"aquatic_max_depth": aquatic_max_depth,
		"aquatic_emergent_height": aquatic_emergent_height,
	}
	if has_water:
		p["water_level"] = water_level
		p["water_color"] = water_color
	return p
