## BiomeProfileSet — a bundle of BiomeProfiles + the global TerrainGenProfile, the one file a
## modder ships to reshape a world. BiomeData.load_profiles() reads a set and overlays it onto
## the built-in defaults; an empty/partial set just leaves the defaults in place.
##
## The SHIPPED default world is NOT a .tres — it is the hardcoded BiomeData.BIOMES const + the
## TerrainGenProfile defaults (so a malformed or missing mod file can never break terrain). This
## resource exists for modding: author a .tres in the editor (or call build_default() to get an
## editable copy of the current world to tweak), drop it in, and point load_profiles() at it.
class_name BiomeProfileSet
extends Resource

## Per-biome overrides. Each profile's `territory` selects which biome it replaces; biomes with
## no profile here keep their built-in BiomeData defaults.
@export var profiles: Array[BiomeProfile] = []
## Global generation knobs override. Null = keep the built-in TerrainGenProfile defaults.
@export var gen: TerrainGenProfile = null


## territory id -> param dict (BiomeData.BIOMES shape), for the biomes this set overrides.
func to_param_overrides() -> Dictionary:
	var out: Dictionary = {}
	for p: BiomeProfile in profiles:
		if p != null:
			out[p.territory] = p.to_params()
	return out


## Builds an editable set that reproduces the current built-in world — a starting point a modder
## can tweak and re-save. Reads BiomeData's live params so it always matches the shipped defaults.
static func build_default() -> BiomeProfileSet:
	var ps := BiomeProfileSet.new()
	ps.gen = TerrainGenProfile.new()
	for territory: int in BiomeData.all_biomes():
		var p: Dictionary = BiomeData.params(territory)
		var bp := BiomeProfile.new()
		bp.territory = territory
		bp.blend_hardness = float(p.get("blend_hardness", 0.5))
		bp.base_height = float(p.get("base_height", 5.0))
		bp.slope = float(p.get("slope", 10.0))
		bp.hill_frequency = float(p.get("hill_frequency", 1.0))
		bp.slope_rolloff = float(p.get("slope_rolloff", 0.0))
		bp.ridged = bool(p.get("ridged", false))
		bp.ridged_sharpness = float(p.get("ridged_sharpness", 1.0))
		bp.max_slope_clamp = float(p.get("max_slope_clamp", 0.0))
		bp.ground_color = p.get("ground_color", Color(0.4, 0.5, 0.3))
		bp.roster_weight = float(p.get("roster_weight", 1.0))
		bp.urban = bool(p.get("urban", false))
		bp.tree_mature_chance = float(p.get("tree_mature_chance", 0.0))
		bp.grape_item = StringName(p.get("grape_item", &"wild_grapes"))
		bp.has_water = BiomeData.has_water(territory)
		bp.water_level = BiomeData.water_level(territory) if bp.has_water else 0.0
		bp.water_color = BiomeData.water_color(territory)
		bp.water_blend_weight = float(p.get("water_blend_weight", 1.0))
		bp.festival_water_level = BiomeData.festival_water_level(territory)
		bp.aquatic_max_depth = float(p.get("aquatic_max_depth", 3.0))
		bp.aquatic_emergent_height = float(p.get("aquatic_emergent_height", 0.8))
		ps.profiles.append(bp)
	return ps
