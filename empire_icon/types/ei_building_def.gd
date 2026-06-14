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
## Seconds to construct.
@export var build_time: float = 5.0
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
## True for the command center (research / recruit / level-up host).
@export var is_command_center: bool = false
## If this is a resource drop-off camp, which EILibrary.ResourceKind ids it accepts (else empty).
@export var accepts_resources: Array[int] = []
## Whether the display name is faction-specific (camps/outposts resolve via EILibrary name maps).
@export var faction_named: bool = false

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
## Farm: food produced per second per garrisoned villager.
@export var food_per_villager: float = 0.0
