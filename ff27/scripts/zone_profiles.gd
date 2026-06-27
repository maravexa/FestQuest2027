## ZoneProfiles — the editable per-territory "zone profile" store behind the Dev Menu's
## Zone tab. One profile per ZoneData.Territory, holding everything the zone editor can
## tune:
##
##   • fog_tint / fog_density_scale — the zone's fog flavour (DayNightCycle reads these;
##     the old ZONE_FOG_TINTS / ZONE_FOG_DENSITY_SCALE constants moved here so the
##     defaults and the edited values live in one place), and
##   • layers — the 8-layer vegetation table the succession scatter feeds from. Each
##     layer is an Array of species entries:
##         {asset_id: StringName, weight: float, density: float, cluster: float}
##     weight   — relative pick chance among the layer's species (normalised at use).
##     density  — 0–1 spawn-probability scale for this species' pioneers; also scales
##                how saturated the layer may get before competition blocks spawns.
##     cluster  — 0–1 clustering: 1.0 = offspring land tightly around the parent
##                (berry thickets, mushroom rings), 0.0 = they spread far apart
##                (big lone trees). Drives the seed-spread radius.
##
## The DEFAULTS below reproduce today's biomes (species sets from the old
## ZoneData.VEGETATION_TABLES, fog from the old DayNightCycle constants). An untouched
## profile therefore behaves exactly like the pre-editor world.
##
## Runtime edits live in a per-map static store: the Zone tab mutates active() in place
## and calls mark_edited(); BuildModeController persists the store through the existing
## build-layout pipeline ("Save to Core") and clears it on a map swap, exactly like the
## painted terrain masks.
class_name ZoneProfiles

## The 9 scatter layers, in canonical order. Multiple species may share a layer
## (bush + berry bush); they compete for the layer's local capacity, so whichever
## saturates an area first locks the other out of it.
const LAYER_TALL_TREES: int = 0    # canopy trees; drop nut pickups when fully grown
const LAYER_FRUIT_TREES: int = 1   # short fruit trees, harvested like bushes
const LAYER_BUSHES: int = 2        # bushes + berry bushes
const LAYER_HERBS: int = 3         # small harvestable herbs
const LAYER_FLOWERS: int = 4       # flowers
const LAYER_VINES: int = 5         # vines — grow ON layer 0–2 plants, not from the ground
const LAYER_GRASS: int = 6         # grass tufts, harvested for grain
const LAYER_FUNGUS: int = 7        # mushrooms
const LAYER_MINERALS: int = 8      # rocks + ore / gem rocks — mined, and they "grow" too
const LAYER_AQUATIC: int = 9       # reeds / cattails — root in the shallow water bed, poke above
const LAYER_COUNT: int = 10

const LAYER_NAMES: Array[String] = [
	"Tall Trees", "Fruit Trees", "Bushes", "Herbs", "Flowers", "Vines", "Grass", "Fungus",
	"Minerals", "Aquatic",
]

## The pseudo-species id used by LAYER_VINES entries. Vines have no ground-scattered
## scene — VineSystem grows them ON layer 0–2 plants and builds their link geometry in
## code — so a vine entry's density/cluster tune the sprout chance and link reach, and
## its asset id is this marker rather than a SceneAssetRegistry entry.
const VINE_SPECIES: StringName = &"vine"

## ── Structures ────────────────────────────────────────────────────────────────────
##
## Each biome carries a STRUCTURES table (alongside its vegetation layers) listing which landmark
## buildings may spawn in it and their relative weights. The infinite map (ChunkManager) drops one
## of a biome's structures at each road waypoint that rolls one — so structures land in their own
## biome, and the road web that links waypoints already runs between them as roads. The buildings
## are the festival map's existing guild-HQ scenes, reused here as wilderness landmarks.
const STRUCTURE_CATALOG: Array[Dictionary] = [
	{"id": &"guild_office", "name": "Guild Office", "scene": "res://ff27/scenes/buildings/guild_office.tscn"},
	{"id": &"imperial_palace", "name": "Imperial Palace", "scene": "res://ff27/scenes/buildings/imperial_palace.tscn"},
	{"id": &"mages_spire", "name": "Mage's Spire", "scene": "res://ff27/scenes/buildings/mages_spire.tscn"},
	{"id": &"gourmet_hall", "name": "Gourmet Hall", "scene": "res://ff27/scenes/buildings/gourmet_hall.tscn"},
	{"id": &"bards_amphitheater", "name": "Bard's Amphitheater", "scene": "res://ff27/scenes/buildings/bards_amphitheater.tscn"},
	{"id": &"trashfighter_outpost", "name": "Trashfighter Outpost", "scene": "res://ff27/scenes/buildings/trashfighter_outpost.tscn"},
]


## One structure entry for a biome's structures table.
static func _structure(structure_id: StringName, weight: float) -> Dictionary:
	return {"structure_id": structure_id, "weight": weight}


## The default structures table per biome — which landmarks belong in each biome by theme.
static func _default_structures() -> Dictionary:
	return {
		ZoneData.Territory.PINEFROST_MOUNTAIN: [_structure(&"mages_spire", 1.0), _structure(&"guild_office", 0.6)],
		ZoneData.Territory.TRASHFIGHTER_HIGHLANDS: [_structure(&"trashfighter_outpost", 1.0), _structure(&"guild_office", 0.6)],
		ZoneData.Territory.MURKWATER_MARSH: [_structure(&"guild_office", 1.0)],
		ZoneData.Territory.THE_CAPITOL: [_structure(&"imperial_palace", 1.0), _structure(&"guild_office", 0.8)],
		ZoneData.Territory.PARKING_LOT: [_structure(&"trashfighter_outpost", 1.0)],
		ZoneData.Territory.ANCIENT_FOREST: [_structure(&"mages_spire", 1.0), _structure(&"bards_amphitheater", 0.7)],
		ZoneData.Territory.DESERT: [_structure(&"guild_office", 1.0)],
		ZoneData.Territory.TUNDRA: [_structure(&"guild_office", 1.0)],
		ZoneData.Territory.MEADOW: [_structure(&"gourmet_hall", 1.0), _structure(&"bards_amphitheater", 0.7), _structure(&"guild_office", 0.6)],
	}

## The per-map runtime store (territory int -> profile Dictionary) and whether the Zone
## tab has actually edited it. Static so the data survives the editor UI being rebuilt;
## cleared by BuildModeController on a map swap.
static var _runtime: Dictionary = {}
static var _edited: bool = false


## One species entry for a layer table.
static func _entry(asset_id: StringName, weight: float, density: float, cluster: float) -> Dictionary:
	return {"asset_id": asset_id, "weight": weight, "density": density, "cluster": cluster}


## LAYER_COUNT empty layer arrays.
static func _empty_layers() -> Array:
	var layers: Array = []
	for _i in range(LAYER_COUNT):
		layers.append([])
	return layers


## One territory profile. `layer_map` is layer index -> Array of entries.
static func _profile(fog_tint_color: Color, fog_density: float, layer_map: Dictionary) -> Dictionary:
	var layers: Array = _empty_layers()
	for layer: int in layer_map:
		layers[layer] = layer_map[layer]
	return {"fog_tint": fog_tint_color, "fog_density_scale": fog_density, "layers": layers}


## A fresh deep copy of the built-in default profiles — today's biomes. The species sets
## reproduce the old ZoneData.VEGETATION_TABLES (trees -> tall trees, bushes + rock ->
## bushes, flowers -> flowers, the territory's signature mushroom -> fungus); fog values
## reproduce the old DayNightCycle ZONE_FOG_TINTS / ZONE_FOG_DENSITY_SCALE constants
## (unlisted territories had a baseline 1.0 density scale).
static func defaults() -> Dictionary:
	var profiles: Dictionary = _build_default_profiles()
	# Attach each biome's structures table to its profile (kept beside the vegetation layers).
	var structures_by_biome: Dictionary = _default_structures()
	for territory: int in profiles:
		profiles[territory]["structures"] = structures_by_biome.get(territory, [])
	return profiles


static func _build_default_profiles() -> Dictionary:
	return {
		ZoneData.Territory.PINEFROST_MOUNTAIN: _profile(Color(0.6, 0.7, 0.9), 0.5, {
			LAYER_TALL_TREES: [
				_entry(&"tree_pine", 1.0, 0.75, 0.3),
				_entry(&"tree_pine_shade", 0.8, 0.75, 0.3),
				_entry(&"tree_pine_verdant", 0.5, 0.75, 0.3),
			],
			LAYER_FRUIT_TREES: [_entry(&"fruit_tree_frostplum", 1.0, 0.45, 0.6)],
			LAYER_BUSHES: [
				_entry(&"bush_redberry", 1.0, 0.75, 0.75),
				_entry(&"bush_plain", 1.0, 0.75, 0.55),
				_entry(&"bush_plain_shade", 0.7, 0.75, 0.55),
			],
			LAYER_HERBS: [_entry(&"herb_wintermint", 1.0, 0.5, 0.7)],
			LAYER_FLOWERS: [_entry(&"flower_frostbloom", 1.0, 0.6, 0.8)],
			LAYER_VINES: [_entry(VINE_SPECIES, 1.0, 0.45, 0.7)],
			LAYER_GRASS: [_entry(&"grass_tuft_meadow", 1.0, 0.65, 0.65)],
			LAYER_FUNGUS: [_entry(&"mushroom_frostcap", 1.0, 0.25, 0.9)],
			LAYER_MINERALS: [
				_entry(&"rock", 1.0, 0.5, 0.5),
				_entry(&"rock_ore_silver", 0.7, 0.25, 0.6),
				_entry(&"rock_gem_sapphire", 0.3, 0.12, 0.7),
				_entry(&"rock_gem_diamond", 0.15, 0.08, 0.7),
			],
		}),
		ZoneData.Territory.TRASHFIGHTER_HIGHLANDS: _profile(Color(0.5, 0.7, 0.4), 0.5, {
			LAYER_TALL_TREES: [
				_entry(&"tree_oak", 1.0, 0.75, 0.3),
				_entry(&"tree_oak_verdant", 0.8, 0.75, 0.3),
				_entry(&"tree_oak_amber", 0.7, 0.75, 0.3),
				_entry(&"tree_oak_shade", 0.6, 0.75, 0.3),
			],
			LAYER_FRUIT_TREES: [
				_entry(&"fruit_tree_apple", 1.0, 0.45, 0.6),
				_entry(&"fruit_tree_pear", 0.8, 0.4, 0.6),
				_entry(&"fruit_tree_plum", 0.7, 0.38, 0.6),
			],
			LAYER_BUSHES: [
				_entry(&"bush_blackberry", 1.0, 0.75, 0.75),
				_entry(&"bush_plain", 1.0, 0.75, 0.55),
				_entry(&"bush_plain_verdant", 0.8, 0.75, 0.55),
				_entry(&"bush_plain_amber", 0.7, 0.75, 0.55),
				_entry(&"bush_thorn", 1.0, 0.75, 0.55),
				_entry(&"bush_thorn_amber", 0.7, 0.75, 0.55),
			],
			LAYER_HERBS: [
				_entry(&"herb_sagebrush", 1.0, 0.5, 0.7),
				_entry(&"herb_rosemary", 0.9, 0.5, 0.7),
				_entry(&"herb_thyme", 0.8, 0.5, 0.7),
			],
			LAYER_FLOWERS: [
				_entry(&"flower_highland_marigold", 1.0, 0.6, 0.8),
				_entry(&"flower_goldcup", 0.8, 0.55, 0.8),
			],
			LAYER_VINES: [_entry(VINE_SPECIES, 1.0, 0.45, 0.7)],
			LAYER_GRASS: [_entry(&"grass_tuft_meadow", 1.0, 0.65, 0.65)],
			LAYER_FUNGUS: [_entry(&"mushroom_scrapcap", 1.0, 0.25, 0.9)],
			LAYER_MINERALS: [
				_entry(&"rock", 1.0, 0.5, 0.5),
				_entry(&"rock_ore_copper", 0.7, 0.25, 0.6),
				_entry(&"rock_gem_emerald", 0.3, 0.12, 0.7),
			],
			LAYER_AQUATIC: [
				_entry(&"reed", 1.0, 0.55, 0.8),
				_entry(&"cattail", 0.6, 0.45, 0.8),
			],
		}),
		ZoneData.Territory.MURKWATER_MARSH: _profile(Color(0.4, 0.5, 0.6), 3.0, {
			LAYER_TALL_TREES: [
				_entry(&"tree_willow", 1.0, 0.75, 0.3),
				_entry(&"tree_willow_shade", 0.8, 0.75, 0.3),
				_entry(&"tree_willow_amber", 0.5, 0.75, 0.3),
			],
			LAYER_FRUIT_TREES: [_entry(&"fruit_tree_bogfig", 1.0, 0.45, 0.6)],
			LAYER_BUSHES: [
				_entry(&"bush_thorn", 1.0, 0.75, 0.55),
				_entry(&"bush_thorn_shade", 0.7, 0.75, 0.55),
				_entry(&"bush_plain", 1.0, 0.75, 0.55),
				_entry(&"bush_plain_shade", 0.7, 0.75, 0.55),
				_entry(&"bush_purpleberry", 1.0, 0.75, 0.75),
			],
			LAYER_HERBS: [
				_entry(&"herb_marshroot", 1.0, 0.5, 0.7),
				_entry(&"herb_leeks", 0.8, 0.5, 0.7),
				_entry(&"herb_onion", 0.7, 0.45, 0.7),
			],
			LAYER_FLOWERS: [
				_entry(&"flower_marsh_orchid", 1.0, 0.6, 0.8),
				_entry(&"flower_violet_bell", 0.7, 0.45, 0.8),
			],
			LAYER_VINES: [_entry(VINE_SPECIES, 1.0, 0.6, 0.7)],
			LAYER_GRASS: [_entry(&"grass_tuft_marsh", 1.0, 0.65, 0.65)],
			LAYER_FUNGUS: [_entry(&"mushroom_bog_glowshroom", 1.0, 0.25, 0.9)],
			LAYER_MINERALS: [
				_entry(&"rock", 1.0, 0.5, 0.5),
				_entry(&"rock_ore_tin", 0.7, 0.25, 0.6),
				_entry(&"rock_gem_opal", 0.3, 0.12, 0.7),
				_entry(&"rock_gem_onyx", 0.25, 0.1, 0.7),
			],
			LAYER_AQUATIC: [
				_entry(&"reed", 1.0, 0.85, 0.85),
				_entry(&"cattail", 0.8, 0.7, 0.85),
			],
		}),
		# The built-up zones grow only their signature flower (no trees / bushes) plus
		# the mineral rocks every biome carries.
		ZoneData.Territory.THE_CAPITOL: _profile(Color(0.8, 0.6, 0.4), 1.0, {
			LAYER_FLOWERS: [
				_entry(&"flower_imperial_poppy", 1.0, 0.6, 0.8),
				_entry(&"flower_crimson_rose", 0.7, 0.45, 0.8),
			],
			LAYER_MINERALS: [
				_entry(&"rock", 1.0, 0.4, 0.5),
				_entry(&"rock_ore_copper", 0.6, 0.2, 0.6),
				_entry(&"rock_gem_amethyst", 0.3, 0.12, 0.7),
			],
		}),
		ZoneData.Territory.PARKING_LOT: _profile(Color(0.7, 0.7, 0.65), 1.0, {
			LAYER_FLOWERS: [_entry(&"flower_crackweed_bloom", 1.0, 0.6, 0.8)],
			LAYER_MINERALS: [
				_entry(&"rock", 1.0, 0.5, 0.5),
				_entry(&"rock_ore_iron", 0.7, 0.25, 0.6),
				_entry(&"rock_gem_quartz", 0.3, 0.12, 0.7),
				_entry(&"rock_gem_onyx", 0.25, 0.1, 0.7),
			],
		}),
		# ── The new biomes ────────────────────────────────────────────────────────
		# Ancient Forest: dense old-growth canopy (BiomeData.tree_mature_chance makes
		# over half its tall trees spawn fully grown) with DOUBLED ore and gem density.
		ZoneData.Territory.ANCIENT_FOREST: _profile(Color(0.4, 0.55, 0.35), 1.6, {
			LAYER_TALL_TREES: [
				_entry(&"tree_oak", 1.0, 0.9, 0.35),
				_entry(&"tree_oak_verdant", 0.8, 0.9, 0.35),
				_entry(&"tree_oak_shade", 0.7, 0.9, 0.35),
				_entry(&"tree_oak_amber", 0.6, 0.9, 0.35),
				_entry(&"tree_willow", 0.7, 0.85, 0.35),
				_entry(&"tree_willow_verdant", 0.6, 0.85, 0.35),
				_entry(&"tree_willow_shade", 0.5, 0.85, 0.35),
				_entry(&"tree_pine", 0.5, 0.8, 0.35),
				_entry(&"tree_pine_shade", 0.4, 0.8, 0.35),
				_entry(&"tree_pine_amber", 0.4, 0.8, 0.35),
				# Extra GLB tree variety + occasional deadfall (same density/cluster, so the tree
				# count is unchanged — only the species mix diversifies).
				_entry(&"deco_tree_birch", 0.5, 0.85, 0.35),
				_entry(&"deco_tree_maple", 0.5, 0.85, 0.35),
				_entry(&"deco_tree_dead", 0.2, 0.8, 0.35),
			],
			LAYER_FRUIT_TREES: [
				_entry(&"fruit_tree_apple", 1.0, 0.45, 0.6),
				_entry(&"fruit_tree_cherry", 0.8, 0.4, 0.6),
				_entry(&"fruit_tree_plum", 0.7, 0.38, 0.6),
			],
			LAYER_BUSHES: [
				_entry(&"bush_plain", 1.0, 0.75, 0.55),
				_entry(&"bush_plain_verdant", 0.8, 0.75, 0.55),
				_entry(&"bush_plain_shade", 0.7, 0.75, 0.55),
				_entry(&"bush_blackberry", 0.7, 0.6, 0.75),
				_entry(&"bush_thorn", 0.5, 0.6, 0.55),
				_entry(&"bush_thorn_shade", 0.4, 0.6, 0.55),
				_entry(&"bush_thorn_verdant", 0.4, 0.6, 0.55),
			],
			LAYER_HERBS: [
				_entry(&"herb_sagebrush", 1.0, 0.5, 0.7),
				_entry(&"herb_mint", 0.8, 0.5, 0.7),
				_entry(&"herb_basil", 0.7, 0.45, 0.7),
			],
			LAYER_FLOWERS: [
				_entry(&"flower_marsh_orchid", 1.0, 0.45, 0.8),
				_entry(&"flower_violet_bell", 0.7, 0.4, 0.8),
				_entry(&"flower_azure_star", 0.6, 0.4, 0.8),
			],
			LAYER_VINES: [_entry(VINE_SPECIES, 1.0, 0.6, 0.7)],
			LAYER_GRASS: [_entry(&"grass_tuft_meadow", 1.0, 0.5, 0.65)],
			LAYER_FUNGUS: [_entry(&"mushroom_bog_glowshroom", 1.0, 0.3, 0.9)],
			LAYER_MINERALS: [
				_entry(&"rock", 1.0, 0.5, 0.5),
				_entry(&"rock_ore_iron", 0.7, 0.5, 0.6),
				_entry(&"rock_ore_copper", 0.7, 0.5, 0.6),
				_entry(&"rock_gem_emerald", 0.3, 0.25, 0.7),
				_entry(&"rock_gem_amethyst", 0.3, 0.25, 0.7),
			],
		}),
		# Desert: saguaro cactus (fruit-tree layer), thorn bushes, plus aloe/bromeliad succulents and
		# marigold/lily blooms — and gold.
		ZoneData.Territory.DESERT: _profile(Color(0.9, 0.8, 0.6), 0.6, {
			LAYER_FRUIT_TREES: [
				_entry(&"fruit_tree_cactus", 1.0, 0.5, 0.4),
				_entry(&"fruit_tree_orange", 0.5, 0.3, 0.5),
				_entry(&"fruit_tree_mango", 0.3, 0.2, 0.5),
			],
			LAYER_BUSHES: [
				_entry(&"bush_thorn", 1.0, 0.6, 0.5),
				_entry(&"bush_thorn_amber", 0.5, 0.5, 0.5),
			],
			LAYER_HERBS: [
				_entry(&"herb_rosemary", 1.0, 0.4, 0.6),
				_entry(&"desert_aloe", 0.8, 0.4, 0.5),
				_entry(&"desert_bromeliad", 0.6, 0.35, 0.5),
			],
			LAYER_FLOWERS: [
				_entry(&"desert_marigold", 1.0, 0.4, 0.7),
				_entry(&"desert_lily", 0.6, 0.3, 0.6),
			],
			LAYER_MINERALS: [
				_entry(&"rock", 1.0, 0.5, 0.5),
				_entry(&"rock_ore_gold", 0.6, 0.25, 0.6),
				_entry(&"rock_gem_ruby", 0.3, 0.12, 0.7),
				_entry(&"rock_gem_quartz", 0.3, 0.12, 0.7),
			],
			LAYER_AQUATIC: [
				_entry(&"reed", 1.0, 0.4, 0.8),
			],
		}),
		# Tundra: nothing taller than a bush — bushes onward only — with DOUBLED gems.
		ZoneData.Territory.TUNDRA: _profile(Color(0.8, 0.88, 0.95), 0.8, {
			LAYER_BUSHES: [
				_entry(&"bush_plain", 1.0, 0.6, 0.55),
				_entry(&"bush_plain_shade", 0.6, 0.6, 0.55),
				_entry(&"bush_redberry", 0.8, 0.6, 0.75),
			],
			LAYER_HERBS: [
				_entry(&"herb_wintermint", 1.0, 0.5, 0.7),
				_entry(&"herb_mint", 0.7, 0.45, 0.7),
			],
			LAYER_FLOWERS: [
				_entry(&"flower_frostbloom", 1.0, 0.5, 0.8),
				_entry(&"flower_azure_star", 0.7, 0.45, 0.8),
			],
			LAYER_VINES: [_entry(VINE_SPECIES, 1.0, 0.3, 0.7)],
			LAYER_GRASS: [_entry(&"grass_tuft_meadow", 1.0, 0.6, 0.65)],
			LAYER_FUNGUS: [_entry(&"mushroom_frostcap", 1.0, 0.25, 0.9)],
			LAYER_MINERALS: [
				_entry(&"rock", 1.0, 0.5, 0.5),
				_entry(&"rock_ore_silver", 0.7, 0.25, 0.6),
				_entry(&"rock_gem_diamond", 0.3, 0.16, 0.7),
				_entry(&"rock_gem_quartz", 0.3, 0.25, 0.7),
			],
		}),
		# Meadow: a few far-flung trees and very sparse tree growth; mostly bushes,
		# vines and small stuff — with DOUBLED berries and DOUBLED flowers.
		ZoneData.Territory.MEADOW: _profile(Color(0.7, 0.85, 0.6), 0.6, {
			LAYER_TALL_TREES: [
				_entry(&"tree_oak", 1.0, 0.15, 0.2),
				_entry(&"tree_oak_verdant", 0.8, 0.13, 0.2),
				_entry(&"tree_oak_amber", 0.6, 0.12, 0.2),
				# Extra GLB tree variety (same low meadow density — count unchanged, mix diversified).
				_entry(&"deco_tree_maple", 0.7, 0.14, 0.2),
				_entry(&"deco_tree_birch", 0.5, 0.13, 0.2),
			],
			LAYER_FRUIT_TREES: [
				_entry(&"fruit_tree_apple", 1.0, 0.3, 0.6),
				_entry(&"fruit_tree_cherry", 0.9, 0.3, 0.6),
				_entry(&"fruit_tree_pear", 0.8, 0.28, 0.6),
				_entry(&"fruit_tree_plum", 0.8, 0.28, 0.6),
				_entry(&"fruit_tree_peach", 0.6, 0.25, 0.6),
				_entry(&"fruit_tree_orange", 0.5, 0.22, 0.6),
				_entry(&"fruit_tree_mango", 0.25, 0.15, 0.6),
			],
			LAYER_BUSHES: [
				_entry(&"bush_blackberry", 1.0, 1.0, 0.75),
				_entry(&"bush_redberry", 1.0, 1.0, 0.75),
				_entry(&"bush_plain", 0.8, 0.75, 0.55),
				_entry(&"bush_plain_verdant", 0.7, 0.75, 0.55),
				_entry(&"bush_plain_amber", 0.5, 0.7, 0.55),
			],
			LAYER_HERBS: [
				_entry(&"herb_sagebrush", 1.0, 0.6, 0.7),
				_entry(&"herb_basil", 0.9, 0.55, 0.7),
				_entry(&"herb_mint", 0.8, 0.55, 0.7),
				_entry(&"herb_thyme", 0.8, 0.55, 0.7),
				_entry(&"herb_onion", 0.7, 0.5, 0.7),
				_entry(&"herb_leeks", 0.6, 0.5, 0.7),
			],
			LAYER_FLOWERS: [
				_entry(&"flower_highland_marigold", 1.0, 1.0, 0.8),
				_entry(&"flower_marsh_orchid", 0.4, 0.5, 0.8),
				_entry(&"flower_goldcup", 1.0, 0.9, 0.8),
				_entry(&"flower_coral_aster", 0.8, 0.7, 0.8),
				_entry(&"flower_azure_star", 0.6, 0.6, 0.8),
			],
			LAYER_VINES: [_entry(VINE_SPECIES, 1.0, 0.6, 0.7)],
			LAYER_GRASS: [_entry(&"grass_tuft_meadow", 1.0, 0.75, 0.65)],
			LAYER_FUNGUS: [_entry(&"mushroom_scrapcap", 1.0, 0.25, 0.9)],
			LAYER_MINERALS: [
				_entry(&"rock", 1.0, 0.5, 0.5),
				_entry(&"rock_ore_tin", 0.6, 0.2, 0.6),
				_entry(&"rock_gem_opal", 0.25, 0.1, 0.7),
			],
			LAYER_AQUATIC: [
				_entry(&"reed", 1.0, 0.6, 0.8),
				_entry(&"cattail", 0.8, 0.5, 0.85),
			],
		}),
		# Ocean: open water — nothing scatters. A cool, faintly hazy sea fog.
		ZoneData.Territory.OCEAN: _profile(Color(0.55, 0.72, 0.85), 0.7, {}),
		# Island: palms (with coconuts) are the canopy; a little beach grass, a shore
		# bloom and a few rocks. Sparse and sandy — no other trees or bushes.
		ZoneData.Territory.ISLAND: _profile(Color(0.85, 0.85, 0.7), 0.5, {
			LAYER_TALL_TREES: [_entry(&"palm_tree", 1.0, 0.6, 0.45)],
			LAYER_GRASS: [_entry(&"grass_tuft_meadow", 1.0, 0.4, 0.6)],
			LAYER_FLOWERS: [_entry(&"flower_coral_aster", 1.0, 0.3, 0.8)],
			LAYER_MINERALS: [
				_entry(&"rock", 1.0, 0.35, 0.5),
				_entry(&"rock_gem_opal", 0.25, 0.1, 0.7),
			],
			LAYER_AQUATIC: [
				_entry(&"reed", 1.0, 0.35, 0.75),
			],
		}),
		# ── Island-map biomes (the "Island Map" test) ──────────────────────────────
		# Strictly palm trees (tall layer) + plain / thorn shrubs (bush layer) — nothing
		# else scatters on the island, per the map's "only palm trees and shrubs" rule.
		# Densities vary the look per biome; the per-vertex vegetation mask the island
		# generator bakes decides WHERE within each biome they actually grow.
		ZoneData.Territory.VOLCANO: _profile(Color(1.0, 0.72, 0.6), 1.3, {
			# Plenty of palms (full density) but a LOW cluster so they stand evenly apart instead of
			# knotting into impassable thickets — abundant yet walkable.
			LAYER_TALL_TREES: [_entry(&"palm_tree", 1.0, 0.18, 0.22)],
			# Bush densities are halved vs the palms (the island reads cleaner with fewer shrubs).
			LAYER_BUSHES: [
				_entry(&"bush_thorn", 1.0, 0.15, 0.5),
				_entry(&"bush_plain", 0.6, 0.125, 0.5),
			],
		}),
		# Lagoon is open water — nothing scatters; a bright tropical-teal haze.
		ZoneData.Territory.LAGOON: _profile(Color(0.7, 0.95, 1.0), 0.6, {}),
		ZoneData.Territory.BEACH: _profile(Color(1.0, 0.96, 0.85), 0.6, {
			# A proper palm-lined beach — full density, but low cluster spreads them along the sand so
			# you can stroll between them rather than pushing through a grove.
			LAYER_TALL_TREES: [_entry(&"palm_tree", 1.0, 0.35, 0.25)],
			# Bush densities halved (palms unchanged).
			LAYER_BUSHES: [
				_entry(&"bush_plain", 1.0, 0.15, 0.55),
				_entry(&"bush_plain_verdant", 0.6, 0.125, 0.55),
			],
		}),
		ZoneData.Territory.HILLS: _profile(Color(0.8, 1.0, 0.8), 0.7, {
			# The lushest biome carries the most palms; the low cluster keeps the canopy dense but
			# passable rather than the near-solid wall it was at cluster 0.4.
			LAYER_TALL_TREES: [_entry(&"palm_tree", 1.0, 0.6, 0.25)],
			# Bush densities halved (palms unchanged).
			LAYER_BUSHES: [
				_entry(&"bush_plain", 1.0, 0.35, 0.55),
				_entry(&"bush_plain_verdant", 0.8, 0.3, 0.55),
				_entry(&"bush_plain_shade", 0.6, 0.25, 0.55),
			],
		}),
		ZoneData.Territory.DOCKS: _profile(Color(0.9, 0.95, 1.0), 0.7, {
			LAYER_TALL_TREES: [_entry(&"palm_tree", 1.0, 0.2, 0.2)],
			# Bush density halved (palms unchanged).
			LAYER_BUSHES: [_entry(&"bush_plain", 1.0, 0.075, 0.5)],
		}),
		ZoneData.Territory.FORT: _profile(Color(0.85, 0.88, 0.95), 0.8, {
			LAYER_TALL_TREES: [_entry(&"palm_tree", 1.0, 0.3, 0.25)],
			# Bush densities halved (palms unchanged).
			LAYER_BUSHES: [
				_entry(&"bush_plain", 1.0, 0.15, 0.5),
				_entry(&"bush_thorn", 0.5, 0.1, 0.5),
			],
		}),
	}


## The live (editable) profile store for the current map, lazily seeded from defaults().
## The Zone tab mutates this in place; consumers (fog, scatter) read through the typed
## accessors below.
static func active() -> Dictionary:
	if _runtime.is_empty():
		_runtime = defaults()
	return _runtime


## The profile for `territory`, or an empty Dictionary for an unknown one.
static func profile_for(territory: int) -> Dictionary:
	return active().get(territory, {})


## The fog tint multiplied into the base fog colour while the player stands in `territory`.
static func fog_tint(territory: int) -> Color:
	return profile_for(territory).get("fog_tint", Color(1, 1, 1))


## The fog density multiplier applied while the player stands in `territory`. Keep it at
## or above 0.5: thinner and the vegetation cull boundary sits in clear air, so distant
## plants visibly pop instead of fading behind haze.
static func fog_density_scale(territory: int) -> float:
	return float(profile_for(territory).get("fog_density_scale", 1.0))


## The species entries for one layer of `territory`'s table (an empty Array when the
## territory or layer has none).
static func layer_entries(territory: int, layer: int) -> Array:
	var layers: Array = profile_for(territory).get("layers", [])
	if layer < 0 or layer >= layers.size():
		return []
	return layers[layer]


## The structures table for `territory` (an empty Array when it has none) — a list of
## {structure_id, weight} entries the infinite map draws its biome landmarks from.
static func structures(territory: int) -> Array:
	return profile_for(territory).get("structures", [])


## The scene path for a structure id (or "" when unknown).
static func structure_scene(structure_id: StringName) -> String:
	for entry: Dictionary in STRUCTURE_CATALOG:
		if StringName(entry.get("id", &"")) == structure_id:
			return String(entry.get("scene", ""))
	return ""


## The display name for a structure id (falls back to the id itself).
static func structure_name(structure_id: StringName) -> String:
	for entry: Dictionary in STRUCTURE_CATALOG:
		if StringName(entry.get("id", &"")) == structure_id:
			return String(entry.get("name", structure_id))
	return String(structure_id)


## Picks one structure id from `entries` ({structure_id, weight}) given a 0–1 roll, weighted by
## each entry's weight. Returns &"" for an empty table.
static func pick_structure(entries: Array, roll01: float) -> StringName:
	var total: float = 0.0
	for entry: Dictionary in entries:
		total += maxf(0.0, float(entry.get("weight", 1.0)))
	if total <= 0.0:
		return &""
	var target: float = clampf(roll01, 0.0, 0.9999) * total
	var acc: float = 0.0
	for entry: Dictionary in entries:
		acc += maxf(0.0, float(entry.get("weight", 1.0)))
		if target < acc:
			return StringName(entry.get("structure_id", &""))
	return StringName(entries[entries.size() - 1].get("structure_id", &""))


## Flags the store as edited so it persists with the next "Save to Core". Called by the
## Zone tab after any mutation of active().
static func mark_edited() -> void:
	_edited = true


## The runtime store when the Zone tab has edited it, else an empty Dictionary — the
## save path writes nothing for untouched profiles, keeping old layouts byte-identical.
static func get_runtime_if_edited() -> Dictionary:
	return _runtime if _edited and not _runtime.is_empty() else {}


## Installs restored profiles (from a saved layout). Missing territories keep defaults.
static func set_runtime(profiles: Dictionary) -> void:
	if profiles.is_empty():
		return
	_runtime = defaults()
	for territory: int in profiles:
		_runtime[territory] = profiles[territory]
	_edited = true


## Drops the per-map store (and its edited flag) — called on a map swap, mirroring how
## BuildModeController drops its other per-map state.
static func clear_runtime() -> void:
	_runtime = {}
	_edited = false


## Converts a profile store into pure-JSON types: territory keys to Strings, Colors to
## [r, g, b] arrays. Layer entries are already JSON-safe (StringNames stringify).
static func serialize_json(profiles: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for territory: int in profiles:
		var profile: Dictionary = profiles[territory]
		var tint: Color = profile.get("fog_tint", Color(1, 1, 1))
		var layers_out: Array = []
		for layer_entries_arr: Array in profile.get("layers", []):
			var entries_out: Array = []
			for entry: Dictionary in layer_entries_arr:
				entries_out.append({
					"asset_id": String(entry.get("asset_id", "")),
					"weight": float(entry.get("weight", 1.0)),
					"density": float(entry.get("density", 0.5)),
					"cluster": float(entry.get("cluster", 0.5)),
				})
			layers_out.append(entries_out)
		var structures_out: Array = []
		for structure_entry: Dictionary in profile.get("structures", []):
			structures_out.append({
				"structure_id": String(structure_entry.get("structure_id", "")),
				"weight": float(structure_entry.get("weight", 1.0)),
			})
		out[str(territory)] = {
			"fog_tint": [tint.r, tint.g, tint.b],
			"fog_density_scale": float(profile.get("fog_density_scale", 1.0)),
			"layers": layers_out,
			"structures": structures_out,
		}
	return out


## Rebuilds a profile store from serialize_json output: keys back to ints, colours back
## to Colors, asset ids back to StringNames. Tolerates missing fields (defaults applied).
static func deserialize_json(data: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: Variant in data:
		var profile_data: Variant = data[key]
		if not (profile_data is Dictionary):
			continue
		var tint_arr: Array = profile_data.get("fog_tint", [1.0, 1.0, 1.0])
		var layers: Array = _empty_layers()
		var layers_data: Array = profile_data.get("layers", [])
		for i: int in range(mini(layers_data.size(), LAYER_COUNT)):
			var entries: Array = []
			for entry_data: Variant in layers_data[i]:
				if not (entry_data is Dictionary):
					continue
				entries.append(_entry(
					StringName(str(entry_data.get("asset_id", ""))),
					float(entry_data.get("weight", 1.0)),
					float(entry_data.get("density", 0.5)),
					float(entry_data.get("cluster", 0.5))))
			layers[i] = entries
		var structures_in: Array = []
		for structure_data: Variant in profile_data.get("structures", []):
			if not (structure_data is Dictionary):
				continue
			structures_in.append(_structure(
				StringName(str(structure_data.get("structure_id", ""))),
				float(structure_data.get("weight", 1.0))))
		out[int(str(key))] = {
			"fog_tint": Color(float(tint_arr[0]), float(tint_arr[1]), float(tint_arr[2])) if tint_arr.size() >= 3 else Color(1, 1, 1),
			"fog_density_scale": float(profile_data.get("fog_density_scale", 1.0)),
			"layers": layers,
			"structures": structures_in,
		}
	return out
