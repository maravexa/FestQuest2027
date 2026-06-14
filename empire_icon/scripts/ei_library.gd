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

enum Resource { FOOD = 0, WOOD = 1, STONE = 2, METAL = 3 }

const RESOURCE_NAMES: Dictionary = {
	Resource.FOOD: "Food",
	Resource.WOOD: "Wood",
	Resource.STONE: "Stone",
	Resource.METAL: "Metal",
}

const RESOURCE_COLORS: Dictionary = {
	Resource.FOOD: Color("#E0524A"),   # berry red
	Resource.WOOD: Color("#5AA336"),   # forest green
	Resource.STONE: Color("#9AA0A6"),  # grey
	Resource.METAL: Color("#B5793A"),  # ore brown
}

## Starting stockpile for every faction.
const START_RESOURCES: Dictionary = {
	Resource.FOOD: 200, Resource.WOOD: 200, Resource.STONE: 100, Resource.METAL: 50,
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
	Constants.Rarity.ODD:    {Resource.FOOD: 200, Resource.WOOD: 100},
	Constants.Rarity.RARE:   {Resource.FOOD: 400, Resource.WOOD: 200, Resource.METAL: 100},
	Constants.Rarity.EXOTIC: {Resource.FOOD: 700, Resource.STONE: 300, Resource.METAL: 250},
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
			return {Resource.WOOD: 40, Resource.STONE: 20}
		Constants.Rarity.ODD:
			return {Resource.WOOD: 80, Resource.STONE: 60, Resource.METAL: 30}
		Constants.Rarity.RARE:
			return {Resource.STONE: 120, Resource.METAL: 90}
		_:  # EXOTIC
			return {Resource.STONE: 200, Resource.METAL: 180, Resource.FOOD: 150}

# ---------------------------------------------------------------------------
# Units (villager spawn / fighter recruit costs)
# ---------------------------------------------------------------------------

const VILLAGER_COST: Dictionary = {Resource.FOOD: 50}
const VILLAGER_BUILD_TIME: float = 8.0
const FIGHTER_COST: Dictionary = {Resource.FOOD: 60, Resource.METAL: 20}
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

static func building_defs() -> Array[EIBuildingDef]:
	var out: Array[EIBuildingDef] = []

	var cc := EIBuildingDef.new()
	cc.id = &"command_center"
	cc.display_name = "Command Center"
	cc.cost = {Resource.WOOD: 250, Resource.STONE: 150}
	cc.build_time = 20.0
	cc.footprint = 3.5
	cc.hp = 1500
	cc.model_shape = 2
	cc.pop_provided = 5
	cc.is_command_center = true
	out.append(cc)

	var food := EIBuildingDef.new()
	food.id = &"food_camp"
	food.display_name = "Food Camp"
	food.cost = {Resource.WOOD: 100}
	food.build_time = 10.0
	food.footprint = 2.0
	food.hp = 400
	food.model_shape = 2
	food.accepts_resources = [Resource.FOOD]
	out.append(food)

	var log := EIBuildingDef.new()
	log.id = &"logging_camp"
	log.display_name = "Logging Camp"
	log.cost = {Resource.WOOD: 100}
	log.build_time = 10.0
	log.footprint = 2.0
	log.hp = 400
	log.model_shape = 2
	log.accepts_resources = [Resource.WOOD]
	out.append(log)

	# Stone and ore share one camp.
	var mine := EIBuildingDef.new()
	mine.id = &"mining_camp"
	mine.display_name = "Mining Camp"
	mine.cost = {Resource.WOOD: 120}
	mine.build_time = 12.0
	mine.footprint = 2.0
	mine.hp = 400
	mine.model_shape = 2
	mine.accepts_resources = [Resource.STONE, Resource.METAL]
	out.append(mine)

	var tent := EIBuildingDef.new()
	tent.id = &"tent"
	tent.display_name = "Tent"
	tent.cost = {Resource.WOOD: 50}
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

## The drop-off camp building id that accepts a given resource.
static func camp_for_resource(res: int) -> StringName:
	match res:
		Resource.FOOD:
			return &"food_camp"
		Resource.WOOD:
			return &"logging_camp"
		_:
			return &"mining_camp"  # stone + metal

# ---------------------------------------------------------------------------
# Resource node scatter (per map)
# ---------------------------------------------------------------------------

## How much each resource node holds before depletion.
const NODE_AMOUNT: Dictionary = {
	Resource.FOOD: 150, Resource.WOOD: 250, Resource.STONE: 400, Resource.METAL: 300,
}

# ---------------------------------------------------------------------------
# Skirmish maps
# ---------------------------------------------------------------------------

## Code-defined skirmish maps, one per terrain type. half_size is the playable half-extent
## (world units from center); map_type is an EITerrain.MapType.
static func maps() -> Array[Dictionary]:
	return [
		{
			"id": &"ei_island_verdant",
			"display_name": "Verdant Isle (Island)",
			"map_type": EITerrain.MapType.ISLAND,
			"seed": 13705,
			"half_size": 64.0,
			"resource_nodes": 70,
		},
		{
			"id": &"ei_meadows_open",
			"display_name": "Open Meadows (Meadows)",
			"map_type": EITerrain.MapType.MEADOWS,
			"seed": 28891,
			"half_size": 72.0,
			"resource_nodes": 90,
		},
		{
			"id": &"ei_archipelago_shattered",
			"display_name": "Shattered Reach (Archipelago)",
			"map_type": EITerrain.MapType.ARCHIPELAGO,
			"seed": 41023,
			"half_size": 80.0,
			"resource_nodes": 120,
		},
		{
			"id": &"ei_highlands_stormcrag",
			"display_name": "Stormcrag (Highlands)",
			"map_type": EITerrain.MapType.HIGHLANDS,
			"seed": 56118,
			"half_size": 76.0,
			"resource_nodes": 95,
		},
	]

static func get_map(map_id: StringName) -> Dictionary:
	for m: Dictionary in maps():
		if m.get("id", &"") == map_id:
			return m
	return {}
