## EILibrary — code-defined configuration for Empire Icon: the four RTS resources, building
## definitions, civilization-tier progression, population/unit tuning, and skirmish maps.
##
## Self-contained bootstrap data (matches td_level_library.gd's "code now, .tres later" approach).
## All gameplay tuning lives here so balancing is one-file.
class_name EILibrary
extends RefCounted

# ---------------------------------------------------------------------------
# Resources
# ---------------------------------------------------------------------------

enum ResourceKind { FOOD = 0, WOOD = 1, STONE = 2, METAL = 3 }

const RESOURCE_NAMES: Dictionary = {
	ResourceKind.FOOD: "Food",
	ResourceKind.WOOD: "Wood",
	ResourceKind.STONE: "Stone",
	ResourceKind.METAL: "Metal",
}

const RESOURCE_COLORS: Dictionary = {
	ResourceKind.FOOD: Color("#E0524A"),   # berry red
	ResourceKind.WOOD: Color("#5AA336"),   # forest green
	ResourceKind.STONE: Color("#9AA0A6"),  # grey
	ResourceKind.METAL: Color("#B5793A"),  # ore brown
}

## Starting stockpile for every faction.
const START_RESOURCES: Dictionary = {
	ResourceKind.FOOD: 200, ResourceKind.WOOD: 200, ResourceKind.STONE: 100, ResourceKind.METAL: 50,
}

## Each villager carries this much per trip; gather rate is amount/sec while harvesting.
const CARRY_CAPACITY: int = 10
const GATHER_RATE: float = 4.0

# ---------------------------------------------------------------------------
# Population
# ---------------------------------------------------------------------------

const BASE_POP_CAP: int = 10
const POP_COST_BY_RARITY: Dictionary = {
	Constants.Rarity.COMMON: 1,  # villager
	Constants.Rarity.ODD: 2,     # fighter
	Constants.Rarity.RARE: 3,    # hero
	Constants.Rarity.EXOTIC: 4,  # hero
}

static func pop_cost_for(rarity: int) -> int:
	return int(POP_COST_BY_RARITY.get(rarity, 1))

# ---------------------------------------------------------------------------
# Civilization tiers
# ---------------------------------------------------------------------------

## Order of advancement. You START at COMMON; you can advance up to EXOTIC (3 level-ups).
const CIV_TIERS: Array[int] = [
	Constants.Rarity.COMMON, Constants.Rarity.ODD, Constants.Rarity.RARE, Constants.Rarity.EXOTIC,
]

## Seconds to complete a purchased level-up.
const LEVEL_UP_SECONDS: float = 30.0

## Resource cost to PURCHASE the advance INTO the given tier (keyed by target tier).
const LEVEL_UP_COST: Dictionary = {
	Constants.Rarity.ODD:    {ResourceKind.FOOD: 200, ResourceKind.WOOD: 100},
	Constants.Rarity.RARE:   {ResourceKind.FOOD: 400, ResourceKind.WOOD: 200, ResourceKind.METAL: 100},
	Constants.Rarity.EXOTIC: {ResourceKind.FOOD: 700, ResourceKind.STONE: 300, ResourceKind.METAL: 250},
}

static func next_tier(current: int) -> int:
	var idx: int = CIV_TIERS.find(current)
	if idx < 0 or idx >= CIV_TIERS.size() - 1:
		return -1
	return CIV_TIERS[idx + 1]

## Resource cost to research a single gear (tech) node, scaling with its rarity.
static func gear_research_cost(rarity: int) -> Dictionary:
	match rarity:
		Constants.Rarity.COMMON:
			return {ResourceKind.WOOD: 40, ResourceKind.STONE: 20}
		Constants.Rarity.ODD:
			return {ResourceKind.WOOD: 80, ResourceKind.STONE: 60, ResourceKind.METAL: 30}
		Constants.Rarity.RARE:
			return {ResourceKind.STONE: 120, ResourceKind.METAL: 90}
		_:  # EXOTIC
			return {ResourceKind.STONE: 200, ResourceKind.METAL: 180, ResourceKind.FOOD: 150}

# ---------------------------------------------------------------------------
# Units (villager spawn / fighter recruit costs)
# ---------------------------------------------------------------------------

const VILLAGER_COST: Dictionary = {ResourceKind.FOOD: 50}
const VILLAGER_BUILD_TIME: float = 8.0
const FIGHTER_COST: Dictionary = {ResourceKind.FOOD: 60, ResourceKind.METAL: 20}
const FIGHTER_BUILD_TIME: float = 12.0

## Base move speed (world units/sec) per speed point on the card.
const MOVE_SPEED_PER_SPEED: float = 1.1
const MOVE_SPEED_BASE: float = 2.6

# Attack ranges (world units) by AttackType.
const RANGE_MELEE: float = 1.6
const RANGE_RANGED: float = 7.0
const RANGE_SPELL: float = 9.0

static func range_for_attack_type(attack_type: int) -> float:
	match attack_type:
		Constants.AttackType.MELEE:
			return RANGE_MELEE
		Constants.AttackType.SPELL:
			return RANGE_SPELL
		_:
			return RANGE_RANGED

# ---------------------------------------------------------------------------
# Buildings
# ---------------------------------------------------------------------------

## All four RTS resources — the single faction camp accepts every one of them.
const ALL_RESOURCES: Array[int] = [ResourceKind.FOOD, ResourceKind.WOOD, ResourceKind.STONE, ResourceKind.METAL]

## Per-faction camp names (one consolidated drop-off camp, themed per guild).
const CAMP_NAMES: Dictionary = {
	Constants.GuildFaction.IMPERIAL_LEGION: "Imperial Camp",
	Constants.GuildFaction.MAGES_GUILD:     "Mage Camp",
	Constants.GuildFaction.TRASHFIGHTERS:   "Recycler Camp",
	Constants.GuildFaction.BARDS_COLLEGE:   "Bard Camp",
	Constants.GuildFaction.GOURMET_GUILD:   "Gourmet Camp",
	Constants.GuildFaction.SHADOW_LEGION:   "Bandit Camp",
}

## Per-faction outpost names (garrisons fighters; fires one projectile/sec per garrisoned fighter).
const OUTPOST_NAMES: Dictionary = {
	Constants.GuildFaction.IMPERIAL_LEGION: "Imperial Outpost",
	Constants.GuildFaction.MAGES_GUILD:     "Mage Tower",
	Constants.GuildFaction.TRASHFIGHTERS:   "Recycler Outpost",
	Constants.GuildFaction.BARDS_COLLEGE:   "Firedancer Outpost",
	Constants.GuildFaction.GOURMET_GUILD:   "Griller Outpost",
	Constants.GuildFaction.SHADOW_LEGION:   "Pirate Outpost",
}

static func building_defs() -> Array[EIBuildingDef]:
	var out: Array[EIBuildingDef] = []

	var cc := EIBuildingDef.new()
	cc.id = &"command_center"
	cc.display_name = "Command Center"
	cc.cost = {ResourceKind.WOOD: 250, ResourceKind.STONE: 150}
	cc.build_time = 20.0
	cc.footprint = 3.5
	cc.hp = 1500
	cc.model_shape = 2
	cc.pop_provided = 5
	cc.is_command_center = true
	out.append(cc)

	# One consolidated camp per faction (replaces the old food/logging/mining trio). Accepts ALL
	# resources, exactly like the command center; its display name is themed per guild.
	var camp := EIBuildingDef.new()
	camp.id = &"camp"
	camp.display_name = "Camp"
	camp.cost = {ResourceKind.WOOD: 100}
	camp.build_time = 10.0
	camp.footprint = 2.0
	camp.hp = 400
	camp.model_shape = 2
	camp.faction_named = true
	camp.accepts_resources = [ResourceKind.FOOD, ResourceKind.WOOD, ResourceKind.STONE, ResourceKind.METAL]
	out.append(camp)

	# Outpost — garrison up to five fighters; fires one ranged projectile/sec per garrisoned fighter.
	var outpost := EIBuildingDef.new()
	outpost.id = &"outpost"
	outpost.display_name = "Outpost"
	outpost.cost = {ResourceKind.WOOD: 120, ResourceKind.STONE: 100}
	outpost.build_time = 14.0
	outpost.footprint = 1.8
	outpost.hp = 700
	outpost.model_shape = 1  # CYLINDER (tower)
	outpost.model_height = 1.8 * 2.6
	outpost.faction_named = true
	outpost.garrison_kind = EIBuildingDef.Garrison.FIGHTER
	outpost.garrison_capacity = 5
	outpost.attack_range = 12.0
	outpost.projectile_damage = 9
	outpost.fire_interval = 1.0
	out.append(outpost)

	# Farm — garrison up to five villagers; food/sec scales with the garrisoned villager count.
	var farm := EIBuildingDef.new()
	farm.id = &"farm"
	farm.display_name = "Farm"
	farm.cost = {ResourceKind.WOOD: 100, ResourceKind.STONE: 40}
	farm.build_time = 10.0
	farm.footprint = 2.2
	farm.hp = 350
	farm.model_shape = 2
	farm.model_height = 2.2 * 0.6
	farm.garrison_kind = EIBuildingDef.Garrison.VILLAGER
	farm.garrison_capacity = 5
	farm.food_per_villager = 3.0
	out.append(farm)

	var tent := EIBuildingDef.new()
	tent.id = &"tent"
	tent.display_name = "Tent"
	tent.cost = {ResourceKind.WOOD: 50}
	tent.build_time = 6.0
	tent.footprint = 1.2
	tent.hp = 150
	tent.model_shape = 3  # CAPSULE-ish tent
	tent.pop_provided = 5
	out.append(tent)

	return out

static func building_def(id: StringName) -> EIBuildingDef:
	for d: EIBuildingDef in building_defs():
		if d.id == id:
			return d
	return null

## Faction-resolved display name for a building def (camps/outposts are themed per guild; everything
## else uses the def's own display_name).
static func display_name_for(def: EIBuildingDef, faction: int) -> String:
	if def == null:
		return ""
	match def.id:
		&"camp":
			return String(CAMP_NAMES.get(faction, def.display_name))
		&"outpost":
			return String(OUTPOST_NAMES.get(faction, def.display_name))
		_:
			return def.display_name

## Human-readable resource cost, e.g. "60 Food, 20 Metal" (stable FOOD→WOOD→STONE→METAL order).
static func format_cost(cost: Dictionary) -> String:
	if cost == null or cost.is_empty():
		return "Free"
	var parts: PackedStringArray = PackedStringArray()
	for res: int in ALL_RESOURCES:
		if cost.has(res):
			parts.append("%d %s" % [int(cost[res]), RESOURCE_NAMES.get(res, "?")])
	return ", ".join(parts)

# ---------------------------------------------------------------------------
# Resource node scatter (per map)
# ---------------------------------------------------------------------------

## How much each resource node holds before depletion.
const NODE_AMOUNT: Dictionary = {
	ResourceKind.FOOD: 150, ResourceKind.WOOD: 250, ResourceKind.STONE: 400, ResourceKind.METAL: 300,
}

# ---------------------------------------------------------------------------
# Biome props (real FF27 overworld assets)
# ---------------------------------------------------------------------------
# Resource nodes render as real overworld props chosen from the map's biome, instead of tinted
# primitives. Only script-free decorative scenes are used (the berry/thorn bushes carry FF27 harvest
# scripts that assume the overworld interaction system). Stone uses the plain rock; metal uses the
# mineral rock dressed with a gold-ore tint via RockMeshBuilder.

const PROP_BASE: String = "res://ff27/scenes/props/"
## Gold-ore blob tint for metal veins (the "gold ore" prop).
const GOLD_ORE_COLOR: Color = Color("#E0B23A")

## Tree (wood) + bush (food) prop filenames per map type — the biome's flora.
static func _biome_assets(map_type: int) -> Dictionary:
	match map_type:
		EITerrain.MapType.HIGHLANDS:
			return {
				"wood": ["tree_pine.tscn", "tree_pine_shade.tscn", "tree_pine_amber.tscn"],
				"food": ["bush_plain_amber.tscn", "bush_plain_shade.tscn"],
			}
		EITerrain.MapType.ARCHIPELAGO:
			return {
				"wood": ["tree_willow.tscn", "tree_oak.tscn", "tree_willow_verdant.tscn"],
				"food": ["bush_plain.tscn", "bush_plain_verdant.tscn"],
			}
		EITerrain.MapType.MEADOWS:
			return {
				"wood": ["tree_oak.tscn", "tree_willow.tscn", "tree_oak_amber.tscn"],
				"food": ["bush_plain.tscn", "bush_plain_amber.tscn"],
			}
		_:  # ISLAND (verdant)
			return {
				"wood": ["tree_oak.tscn", "tree_oak_verdant.tscn", "tree_oak_shade.tscn"],
				"food": ["bush_plain.tscn", "bush_plain_verdant.tscn"],
			}

## Visual config for a resource node on this map: {scene, rock?, mineral_color?, scale}. Drawn from
## the biome's real overworld props; rng picks a species variant for wood/food.
static func resource_visual(map_type: int, res: int, rng: RandomNumberGenerator) -> Dictionary:
	match res:
		ResourceKind.WOOD:
			return {"scene": PROP_BASE + _pick(_biome_assets(map_type)["wood"], rng), "scale": 1.2}
		ResourceKind.FOOD:
			return {"scene": PROP_BASE + _pick(_biome_assets(map_type)["food"], rng), "scale": 1.3}
		ResourceKind.STONE:
			return {"scene": PROP_BASE + "rock.tscn", "rock": true, "scale": 1.7}
		_:  # METAL → gold ore
			return {"scene": PROP_BASE + "rock_mineral.tscn", "rock": true, "mineral_color": GOLD_ORE_COLOR, "scale": 1.5}

static func _pick(options: Array, rng: RandomNumberGenerator) -> String:
	if options.is_empty():
		return ""
	return options[rng.randi() % options.size()]

# ---------------------------------------------------------------------------
# Skirmish maps
# ---------------------------------------------------------------------------

## Code-defined skirmish maps, one per terrain type. half_size is the playable half-extent
## (world units from center); map_type is an EITerrain.MapType.
static func maps() -> Array[Dictionary]:
	return [
		# Maps are 5× the original size (half_size ×5); node counts scale ~3.5× and rely on the
		# resource nodes' distance culling to stay inside the draw-call budget on the bigger field.
		{
			"id": &"ei_island_verdant",
			"display_name": "Verdant Isle (Island)",
			"map_type": EITerrain.MapType.ISLAND,
			"seed": 13705,
			"half_size": 320.0,
			"resource_nodes": 250,
		},
		{
			"id": &"ei_meadows_open",
			"display_name": "Open Meadows (Meadows)",
			"map_type": EITerrain.MapType.MEADOWS,
			"seed": 28891,
			"half_size": 360.0,
			"resource_nodes": 300,
		},
		{
			"id": &"ei_archipelago_shattered",
			"display_name": "Shattered Reach (Archipelago)",
			"map_type": EITerrain.MapType.ARCHIPELAGO,
			"seed": 41023,
			"half_size": 400.0,
			"resource_nodes": 340,
		},
		{
			"id": &"ei_highlands_stormcrag",
			"display_name": "Stormcrag (Highlands)",
			"map_type": EITerrain.MapType.HIGHLANDS,
			"seed": 56118,
			"half_size": 380.0,
			"resource_nodes": 300,
		},
	]

static func get_map(map_id: StringName) -> Dictionary:
	for m: Dictionary in maps():
		if m.get("id", &"") == map_id:
			return m
	return {}
