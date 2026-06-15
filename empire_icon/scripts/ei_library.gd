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
## Base harvesting speed is a deliberate 1 unit/sec (villagers AND fighters, all four resources) —
## gathering used to be ~4×/sec, which filled stockpiles far too quickly.
const CARRY_CAPACITY: int = 10
const GATHER_RATE: float = 1.0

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

## Farm harvest cycle: a slow timer (a circular bar fills over the farm), then a bulk harvest.
const FARM_HARVEST_INTERVAL: float = 60.0
const FARM_FOOD_PER_HARVEST: int = 25

## Seconds for a single gear (tech) node to finish researching (no longer instant).
const RESEARCH_SECONDS: float = 20.0

## Per-faction barracks names (summons the guild's three Odd minions, level-gated).
const BARRACKS_NAMES: Dictionary = {
	Constants.GuildFaction.IMPERIAL_LEGION: "Legion Barracks",
	Constants.GuildFaction.MAGES_GUILD:     "Arcane Sanctum",
	Constants.GuildFaction.TRASHFIGHTERS:   "Scrap Pit",
	Constants.GuildFaction.BARDS_COLLEGE:   "Performers' Hall",
	Constants.GuildFaction.GOURMET_GUILD:   "Cook's Galley",
	Constants.GuildFaction.SHADOW_LEGION:   "Smugglers' Den",
}

## Resource cost to upgrade a barracks INTO the given level (keyed by target level 2 / 3).
const BARRACKS_UPGRADE_COST: Dictionary = {
	2: {ResourceKind.WOOD: 120, ResourceKind.METAL: 60},
	3: {ResourceKind.WOOD: 200, ResourceKind.METAL: 120, ResourceKind.STONE: 80},
}

## Seconds a building level-up takes (the button shows a translucent progress bar over this time).
const BUILDING_LEVEL_SECONDS: float = 20.0

## HP a single unit repairs per second when told to repair a damaged friendly building. Stacks per
## builder exactly like construction labour, so N units repairing heal the structure at 3·N HP/sec.
const REPAIR_RATE: float = 3.0

## Cost to upgrade a building from its current level to the next ({} if not upgradeable / maxed). The
## barracks keeps its hand-tuned table; every other building scales its own base cost by the target
## level so all buildings can be levelled up (capped at the civ level — see EIBuilding).
static func upgrade_cost(building_id: StringName, current_level: int) -> Dictionary:
	if building_id == &"barracks":
		return BARRACKS_UPGRADE_COST.get(current_level + 1, {})
	var def: EIBuildingDef = building_def(building_id)
	if def == null or def.is_command_center:
		return {}  # the command center advances via the civilization level-up, not a building upgrade
	var target: int = current_level + 1
	var mult: float = 0.6 * float(target - 1)
	var out: Dictionary = {}
	for res: int in def.cost.keys():
		out[res] = int(ceil(float(def.cost[res]) * mult))
	return out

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
	cc.build_cost = 100.0
	cc.footprint = 5.25  # 50% larger (was 3.5); auto model_height tracks it (footprint * 1.2)
	cc.hp = 1500
	cc.model_shape = 2
	cc.pop_provided = 5
	cc.is_command_center = true
	out.append(cc)

	# Barracks — summons fighters. Starts at level 1 (one unit unlocked); each upgrade unlocks the
	# next of the faction's three Odd minions, up to level 3 (all three). Faction-themed name.
	var barracks := EIBuildingDef.new()
	barracks.id = &"barracks"
	barracks.display_name = "Barracks"
	barracks.cost = {ResourceKind.WOOD: 120, ResourceKind.STONE: 60}
	barracks.build_cost = 30.0
	barracks.footprint = 2.4
	barracks.hp = 600
	barracks.model_shape = 2
	barracks.faction_named = true
	barracks.is_barracks = true
	barracks.max_level = 3
	out.append(barracks)

	# One consolidated camp per faction (replaces the old food/logging/mining trio). Accepts ALL
	# resources, exactly like the command center; its display name is themed per guild.
	var camp := EIBuildingDef.new()
	camp.id = &"camp"
	camp.display_name = "Camp"
	camp.cost = {ResourceKind.WOOD: 100}
	camp.build_cost = 20.0
	camp.footprint = 2.0
	camp.hp = 400
	camp.model_shape = 2
	camp.faction_named = true
	camp.max_level = 4
	camp.accepts_resources = [ResourceKind.FOOD, ResourceKind.WOOD, ResourceKind.STONE, ResourceKind.METAL]
	out.append(camp)

	# Outpost — garrison up to five fighters; fires one ranged projectile/sec per garrisoned fighter.
	var outpost := EIBuildingDef.new()
	outpost.id = &"outpost"
	outpost.display_name = "Outpost"
	outpost.cost = {ResourceKind.WOOD: 120, ResourceKind.STONE: 100}
	outpost.build_cost = 25.0
	outpost.footprint = 1.8
	outpost.hp = 700
	outpost.model_shape = 1  # CYLINDER (tower)
	outpost.model_height = 1.8 * 2.6
	outpost.faction_named = true
	outpost.max_level = 4
	outpost.garrison_kind = EIBuildingDef.Garrison.FIGHTER
	outpost.garrison_capacity = 5
	outpost.attack_range = 12.0
	outpost.projectile_damage = 9
	outpost.fire_interval = 1.0
	out.append(outpost)

	# Farm — garrison up to five villagers; harvests on a slow 60 s cycle (a circular timer fills
	# over the building), yielding FARM_FOOD_PER_HARVEST food per garrisoned villager each cycle.
	var farm := EIBuildingDef.new()
	farm.id = &"farm"
	farm.display_name = "Farm"
	farm.cost = {ResourceKind.WOOD: 100, ResourceKind.STONE: 40}
	farm.build_cost = 18.0
	farm.footprint = 6.6  # 3× larger (was 2.2)
	farm.hp = 350
	farm.model_shape = 2
	farm.model_height = 6.6 * 0.6  # keep the low/flat ratio at the new 3× footprint (was 2.2 * 0.6)
	farm.max_level = 4
	farm.garrison_kind = EIBuildingDef.Garrison.VILLAGER
	farm.garrison_capacity = 5
	farm.harvest_interval = FARM_HARVEST_INTERVAL
	farm.food_per_harvest = FARM_FOOD_PER_HARVEST
	out.append(farm)

	# House (formerly "Tent") — raises the population cap. Its data id stays &"tent" (the model paths
	# and save data key off it); only the player-facing display name changed to "House".
	var tent := EIBuildingDef.new()
	tent.id = &"tent"
	tent.display_name = "House"
	tent.cost = {ResourceKind.WOOD: 50}
	tent.build_cost = 15.0
	tent.footprint = 2.4  # houses are twice as large (was 1.2); auto model_height tracks it
	tent.hp = 150
	tent.model_shape = 3  # CAPSULE-ish tent
	tent.pop_provided = 5
	tent.max_level = 4
	out.append(tent)

	# Dock — the ship yard. Buildable ONLY on a shoreline (straddling land + water); it produces the
	# three water units (light boat / transport / war ship) and accepts FOOD so fishing boats can
	# deposit their catch. Sits half in the water (see EIWorld.place_building dock handling).
	var dock := EIBuildingDef.new()
	dock.id = &"dock"
	dock.display_name = "Dock"
	dock.cost = {ResourceKind.WOOD: 150, ResourceKind.STONE: 60}
	dock.build_cost = 30.0
	dock.footprint = 2.4  # match the barracks footprint (was 2.6) — docks were tiny
	dock.hp = 600
	dock.model_shape = 2  # BOX
	dock.model_height = 0.0  # auto = footprint * 1.2, so the dock renders the same size as the barracks
	dock.is_dock = true
	dock.requires_shoreline = true
	dock.spawns_ships = true
	dock.max_level = 4
	dock.accepts_resources = [ResourceKind.FOOD]
	out.append(dock)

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
		&"barracks":
			return String(BARRACKS_NAMES.get(faction, def.display_name))
		_:
			return def.display_name

# ---------------------------------------------------------------------------
# Building / ship art models (real GLB assets under empire_icon/assets/)
# ---------------------------------------------------------------------------
# Buildings and ships render from authored GLB models that REPLACE the primitive placeholders
# (EIBuilding / EIUnit keep the primitive when a model can't be loaded — e.g. empire_icon/assets
# stripped — so the layer always renders). Building art is LEVEL-TIERED: a filename's trailing number
# is the building level. Three level art sets ship (1–3); higher building levels reuse the level-3
# model. Faction-prefixed art (command center / barracks / outpost / house→tent) comes in two guild
# sets — IL (Imperial Legion / Mages Guild / Gourmet Guild) and TF (Trashfighters / Bards College /
# Shadow Legion); the camp / dock / farm art is shared across factions (no prefix).

const ASSET_BASE: String = "res://empire_icon/assets/"

## The building-art set ("IL" or "TF") a guild faction draws from. IL = Imperial Legion / Mages Guild /
## Gourmet Guild; TF = Trashfighters / Bards College / Shadow Legion.
static func faction_art_code(faction: int) -> String:
	match faction:
		Constants.GuildFaction.IMPERIAL_LEGION, Constants.GuildFaction.MAGES_GUILD, Constants.GuildFaction.GOURMET_GUILD:
			return "IL"
		_:  # TRASHFIGHTERS, BARDS_COLLEGE, SHADOW_LEGION
			return "TF"

## GLB model path for a building at the given faction + level, or "" when the building has no art set.
## The level clamps to the 1–3 art sets that ship (higher building levels reuse the level-3 model);
## camp / dock / farm models are shared across factions, the rest pick the faction's IL/TF set. A
## missing file is handled by the loader (EIBuilding keeps its primitive), so this never probes disk.
static func building_model_path(building_id: StringName, faction: int, level: int) -> String:
	var lv: int = clampi(level, 1, 3)
	var code: String = faction_art_code(faction)
	match building_id:
		&"command_center":
			return "%s%s_CommandCenter%d.glb" % [ASSET_BASE, code, lv]
		&"barracks":
			return "%s%s_Barracks%d.glb" % [ASSET_BASE, code, lv]
		&"outpost":
			return "%s%s_Outpost%d.glb" % [ASSET_BASE, code, lv]
		&"tent":
			# House art: the IL set ships "<code>_House<n>_House.glb", the TF set "<code>_House<n>_Hut.glb".
			var suffix: String = "House" if code == "IL" else "Hut"
			return "%s%s_House%d_%s.glb" % [ASSET_BASE, code, lv, suffix]
		&"camp":
			return "%sCamp%d.glb" % [ASSET_BASE, lv]
		&"dock":
			return "%sDocks%d.glb" % [ASSET_BASE, lv]
		&"farm":
			return "%sFarm%d.glb" % [ASSET_BASE, lv]
		_:
			return ""

## GLB model path for a ship (light boat / transport / war ship), or "" when it has no art. Ships are
## not level-tiered — one hull model each.
static func ship_model_path(ship_id: StringName) -> String:
	match ship_id:
		&"light_boat":
			return ASSET_BASE + "Light Boat.glb"
		&"transport_ship":
			return ASSET_BASE + "Transport Ship.glb"
		&"war_ship":
			return ASSET_BASE + "War Ship.glb"
		_:
			return ""

# ---------------------------------------------------------------------------
# Ships (water units summoned at the Dock)
# ---------------------------------------------------------------------------
# Every ship fires one base projectile per fire_window (2 s) plus one extra shot per garrisoned
# unit, so a full garrison reaches (1 + capacity) shots / 2 s: light boat 4, transport 11, war
# ship 17. The light boat alone can fish (fill to 15 food at 0.5/sec, then deposit at a dock). The
# dock gates these three by level (see ship_unlock_level): a level-1 dock builds only the light boat.

static func ship_defs() -> Array[EIShipDef]:
	var out: Array[EIShipDef] = []

	var light := EIShipDef.new()
	light.id = &"light_boat"
	light.display_name = "Light Boat"
	light.cost = {ResourceKind.WOOD: 80}
	light.build_time = 10.0
	light.pop_cost = 2
	light.hp = 160
	light.garrison_capacity = 3
	light.attack_range = 11.0
	light.projectile_damage = 7
	light.fire_window = 2.0
	light.can_fish = true
	# Fishing nerf: a light boat now hauls only 15 food and catches at half rate (0.5 food/sec, i.e.
	# twice as long per fish), so the sea is no longer an early food faucet.
	light.fish_capacity = 15
	light.fish_rate = 0.5
	light.move_speed = 6.0
	light.model_height = 0.6
	light.model_radius = 0.8
	light.length_scale = 1.7
	out.append(light)

	var transport := EIShipDef.new()
	transport.id = &"transport_ship"
	transport.display_name = "Transport Ship"
	transport.cost = {ResourceKind.WOOD: 140, ResourceKind.METAL: 30}
	transport.build_time = 16.0
	transport.pop_cost = 3
	transport.hp = 320
	transport.garrison_capacity = 10
	transport.attack_range = 12.0
	transport.projectile_damage = 8
	transport.fire_window = 2.0
	transport.move_speed = 5.0
	transport.model_height = 0.8
	transport.model_radius = 1.1
	transport.length_scale = 2.0
	out.append(transport)

	var war := EIShipDef.new()
	war.id = &"war_ship"
	war.display_name = "War Ship"
	war.cost = {ResourceKind.WOOD: 220, ResourceKind.METAL: 120, ResourceKind.STONE: 60}
	war.build_time = 24.0
	war.pop_cost = 4
	war.hp = 520
	war.garrison_capacity = 16
	war.attack_range = 14.0
	war.projectile_damage = 12
	war.fire_window = 2.0
	war.move_speed = 4.0
	war.model_height = 1.0
	war.model_radius = 1.4
	war.length_scale = 2.2
	out.append(war)

	return out

static func ship_def(id: StringName) -> EIShipDef:
	for d: EIShipDef in ship_defs():
		if d.id == id:
			return d
	return null


## Dock level at which a ship unlocks: light boat at Lv1, transport at Lv2, war ship at Lv3 (the dock
## gates its three water units by level, exactly like the barracks gates its three Odd minions). So a
## fresh level-1 dock can build ONLY the light boat — transport/war need the dock levelled up.
static func ship_unlock_level(ship_id: StringName) -> int:
	var defs: Array[EIShipDef] = ship_defs()
	for i in range(defs.size()):
		if defs[i].id == ship_id:
			return i + 1
	return 1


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

## Per-node yield ranges. Trees are small (many of them); rocks/ore are richer but clustered.
const WOOD_PER_TREE_MIN: int = 30
const WOOD_PER_TREE_MAX: int = 50
const ROCK_AMOUNT_MIN: int = 60   # stone AND metal: 60–80 per rock
const ROCK_AMOUNT_MAX: int = 80
const FOOD_PER_BUSH: int = 120
## Rocks/ore spawn in clusters of this many nodes (random size per cluster).
const CLUSTER_MIN: int = 1
const CLUSTER_MAX: int = 20

## Roll a single node's starting yield for a resource kind.
static func roll_node_amount(res: int, rng: RandomNumberGenerator) -> int:
	match res:
		ResourceKind.WOOD:
			return rng.randi_range(WOOD_PER_TREE_MIN, WOOD_PER_TREE_MAX)
		ResourceKind.STONE, ResourceKind.METAL:
			return rng.randi_range(ROCK_AMOUNT_MIN, ROCK_AMOUNT_MAX)
		_:  # FOOD
			return FOOD_PER_BUSH

# ---------------------------------------------------------------------------
# Biome props (real FF27 overworld assets) + metal-ore variants
# ---------------------------------------------------------------------------
# Food = real bush props; stone/metal = the rock props (metal dressed with a per-ore tint via
# RockMeshBuilder). Wood (trees) is now a lightweight built model (trunk + foliage, shared meshes)
# so the map can carry the 100×-denser forests cheaply — see EIResourceNode.

const PROP_BASE: String = "res://ff27/scenes/props/"

## The metal ore family — all deposit Metal, but each reads as a distinct ore (name + blob tint).
const METAL_ORES: Array[Dictionary] = [
	{"name": "Iron",   "color": Color("#A8AEB8")},
	{"name": "Copper", "color": Color("#C9743A")},
	{"name": "Tin",    "color": Color("#CFC9B0")},
	{"name": "Silver", "color": Color("#DDE3E8")},
	{"name": "Gold",   "color": Color("#E0B23A")},
	{"name": "Cobalt", "color": Color("#3C6FB0")},
]

## Directory of the real Quaternius tree/terrain models (shared with the FF27 overworld). Trees now
## render from these GLBs instead of the old built trunk+sphere; EIResourceNode falls back to the
## built tree if a model can't be loaded (e.g. ff27/ removed).
const TERRAIN_BASE: String = "res://ff27/assets/terrain/"

## Tree model filenames per biome (a small set per map type; one is picked at random per tree).
static func _biome_tree_scenes(map_type: int) -> Array:
	match map_type:
		EITerrain.MapType.HIGHLANDS:
			return ["Pine.glb", "Pine Trees.glb", "Pine-79gmlLnweB.glb", "Twisted Tree.glb"]
		EITerrain.MapType.ARCHIPELAGO:
			return ["Palm Trees.glb", "Tree-t9KbsfYdXz.glb", "Tree.glb"]
		EITerrain.MapType.MEADOWS:
			return ["Birch Trees.glb", "Maple Trees.glb", "Tree-qZtx0AHhcy.glb"]
		_:  # ISLAND (verdant)
			return ["Tree.glb", "Tree-QVOop92WmG.glb", "Tree-aVOxaHRPWe.glb"]

## Biome foliage palette for the fallback built trees (trunk stays brown; foliage varies by biome).
static func _biome_foliage(map_type: int) -> Array:
	match map_type:
		EITerrain.MapType.HIGHLANDS:
			return [Color("#3F6B3A"), Color("#4C7A42"), Color("#5E6B30")]
		EITerrain.MapType.ARCHIPELAGO:
			return [Color("#4FA35A"), Color("#3E8F6E"), Color("#5FB070")]
		EITerrain.MapType.MEADOWS:
			return [Color("#5AA336"), Color("#6FB04A"), Color("#86A93C")]
		_:  # ISLAND (verdant)
			return [Color("#3E8F45"), Color("#4FA35A"), Color("#2F7E3D")]

## Bush (food) prop filenames per map type — the biome's edible flora.
static func _biome_bushes(map_type: int) -> Array:
	match map_type:
		EITerrain.MapType.HIGHLANDS:
			return ["bush_plain_amber.tscn", "bush_plain_shade.tscn"]
		EITerrain.MapType.ARCHIPELAGO, EITerrain.MapType.MEADOWS:
			return ["bush_plain.tscn", "bush_plain_verdant.tscn"]
		_:  # ISLAND
			return ["bush_plain.tscn", "bush_plain_verdant.tscn"]

## Visual config for a resource node: a lightweight tree (wood), a real bush/rock prop (food/stone),
## or a per-ore-tinted mineral rock (metal). rng picks species/ore variants.
static func resource_visual(map_type: int, res: int, rng: RandomNumberGenerator) -> Dictionary:
	match res:
		ResourceKind.WOOD:
			# A real Quaternius tree model (random per biome); EIResourceNode scales it by the node's
			# wood amount and falls back to a built trunk+foliage (foliage_color) if the GLB won't load.
			return {
				"tree": true,
				"tree_scene": TERRAIN_BASE + _pick(_biome_tree_scenes(map_type), rng),
				"foliage_color": _pick_color(_biome_foliage(map_type), rng),
			}
		ResourceKind.FOOD:
			return {"scene": PROP_BASE + _pick(_biome_bushes(map_type), rng), "scale": 1.3}
		ResourceKind.STONE:
			return {"scene": PROP_BASE + "rock.tscn", "rock": true, "scale": rng.randf_range(1.2, 2.0)}
		_:  # METAL → a random ore variant, all depositing Metal
			var ore: Dictionary = METAL_ORES[rng.randi() % METAL_ORES.size()]
			return {"scene": PROP_BASE + "rock_mineral.tscn", "rock": true,
				"mineral_color": ore["color"], "ore_name": ore["name"], "scale": rng.randf_range(1.1, 1.8)}

static func _pick(options: Array, rng: RandomNumberGenerator) -> String:
	if options.is_empty():
		return ""
	return options[rng.randi() % options.size()]

static func _pick_color(options: Array, rng: RandomNumberGenerator) -> Color:
	if options.is_empty():
		return Color("#3E8F45")
	return options[rng.randi() % options.size()]

# ---------------------------------------------------------------------------
# Skirmish maps
# ---------------------------------------------------------------------------

## Code-defined skirmish maps, one per terrain type. half_size is the playable half-extent
## (world units from center); map_type is an EITerrain.MapType.
static func maps() -> Array[Dictionary]:
	return [
		# Maps are HALF the previous linear size (half_size halved) and trees are scattered in groves at
		# roughly HALF the previous density (so they read as forests with clearings, not a solid wall),
		# rendered from the real ff27/assets/terrain tree models and distance-culled so only nearby trees
		# draw. Stone/metal/food spawn as clusters (CLUSTER_MIN..MAX each) with open ground between them.
		{
			"id": &"ei_island_verdant",
			"display_name": "Verdant Isle (Island)",
			"map_type": EITerrain.MapType.ISLAND,
			"seed": 13705,
			"half_size": 160.0,
			"tree_count": 1500,
			"food_count": 260,
			"stone_clusters": 14,
			"metal_clusters": 10,
		},
		{
			"id": &"ei_meadows_open",
			"display_name": "Open Meadows (Meadows)",
			"map_type": EITerrain.MapType.MEADOWS,
			"seed": 28891,
			"half_size": 180.0,
			"tree_count": 1750,
			"food_count": 340,
			"stone_clusters": 15,
			"metal_clusters": 10,
		},
		{
			"id": &"ei_archipelago_shattered",
			"display_name": "Shattered Reach (Archipelago)",
			"map_type": EITerrain.MapType.ARCHIPELAGO,
			"seed": 41023,
			"half_size": 200.0,
			"tree_count": 1600,
			"food_count": 320,
			"stone_clusters": 14,
			"metal_clusters": 10,
		},
		{
			"id": &"ei_highlands_stormcrag",
			"display_name": "Stormcrag (Highlands)",
			"map_type": EITerrain.MapType.HIGHLANDS,
			"seed": 56118,
			"half_size": 190.0,
			"tree_count": 1750,
			"food_count": 300,
			"stone_clusters": 16,
			"metal_clusters": 11,
		},
	]

static func get_map(map_id: StringName) -> Dictionary:
	for m: Dictionary in maps():
		if m.get("id", &"") == map_id:
			return m
	return {}
