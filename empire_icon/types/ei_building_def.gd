## EIBuildingDef — authored definition for a placeable Empire Icon building.
## Code-defined in EILibrary for this bootstrap; promote to .tres later (mirrors the
## td_level_library → .tres migration note).
class_name EIBuildingDef
extends Resource

## What a building can garrison: nothing, combat units (outpost), or villagers (farm).
enum Garrison { NONE = 0, FIGHTER = 1, VILLAGER = 2 }

@export var id: StringName
@export var display_name: String
## Resource cost keyed by EILibrary.ResourceKind enum int → amount.
@export var cost: Dictionary = {}
## Construction labour required to finish, in build "units". Units add 1 unit/sec each while
## building it (no autobuild, no builder cap), so this is the seconds a single builder would take.
@export var build_cost: float = 20.0
## Footprint radius (world units) used for placement spacing + collision.
@export var footprint: float = 2.0
## Max HP of the finished building.
@export var hp: int = 400
## UnitModelFactory.Shape for the placeholder model.
@export var model_shape: int = 2  # BOX
## Explicit model height (world units). 0 = auto (footprint * 1.2). Lets towers read tall, farms low.
@export var model_height: float = 0.0
## Population capacity this building contributes (tents/HQ).
@export var pop_provided: int = 0
## True for the command center (summons villagers / research / level-up host).
@export var is_command_center: bool = false
## True for a barracks (summons fighters; level-gated unit roster, see max_level).
@export var is_barracks: bool = false
## Highest level this building can be upgraded to (barracks = 3; everything else = 1).
@export var max_level: int = 1
## If this is a resource drop-off camp, which EILibrary.ResourceKind ids it accepts (else empty).
@export var accepts_resources: Array[int] = []
## Whether the display name is faction-specific (camps/outposts resolve via EILibrary name maps).
@export var faction_named: bool = false

# --- Editor overrides (Faction Editor) --------------------------------------
## Explicit 3D model path (res:// .glb). "" = use the per-faction override or the level-tiered
## convention in EILibrary.building_model_path. A per-faction override (EIFactionDef) wins over this.
@export var model_path: String = ""
## Explicit 2D profile-image path (res:// .png). "" = use the per-faction override or the rendered
## 3D thumbnail. A per-faction override (EIFactionDef) wins over this.
@export var thumbnail_path: String = ""

# --- Dock (shoreline ship yard) ---------------------------------------------
## True for the dock: must be placed on a shoreline (straddling land + water) and produces ships.
@export var is_dock: bool = false
## If true, placement requires a shoreline cell (some land AND some water under the footprint)
## instead of solid land — used by the dock so it sits half in the water.
@export var requires_shoreline: bool = false
## True if this building produces water units (ships) from EILibrary.ship_defs().
@export var spawns_ships: bool = false

# --- Garrison (outpost = FIGHTER, farm = VILLAGER) -------------------------------
## What kind of unit may garrison here (Garrison enum). NONE = not garrisonable.
@export var garrison_kind: int = Garrison.NONE
## Maximum units that may garrison at once.
@export var garrison_capacity: int = 0
## Outpost ranged-attack range (world units). Per-garrisoned-fighter projectile fire.
@export var attack_range: float = 0.0
## Damage of one outpost projectile.
@export var projectile_damage: int = 0
## Seconds for one garrisoned fighter to fire one projectile (DPS scales with garrison count).
@export var fire_interval: float = 1.0

# --- Farm harvest cycle -----------------------------------------------------
## Seconds between farm harvests. The farm fills a circular timer over this long, then harvests.
@export var harvest_interval: float = 0.0
## Food yielded at each harvest PER garrisoned villager at farm LEVEL 1 (0 = not a farm). The farm adds
## EILibrary.FARM_FOOD_PER_UNIT_PER_LEVEL per level above 1 (see EIBuilding._tick_farm_production).
@export var food_per_harvest: int = 0
