## EIShipDef — authored definition for an Empire Icon water unit summoned from a Dock.
##
## Ships are EIUnits (Role.SHIP) rather than buildings: they move on the water, garrison other
## units, fire ranged projectiles (one base shot per fire_window plus one extra per garrisoned
## unit), and — for the light boat — fish the sea for food. Code-defined in EILibrary for this
## bootstrap; promote to .tres later (mirrors the EIBuildingDef migration note).
class_name EIShipDef
extends Resource

@export var id: StringName
@export var display_name: String
## Resource cost keyed by EILibrary.ResourceKind enum int → amount.
@export var cost: Dictionary = {}
## Seconds the Dock takes to produce this ship.
@export var build_time: float = 12.0
## Population this ship consumes while alive.
@export var pop_cost: int = 2

@export_group("Combat")
## Max HP.
@export var hp: int = 200
## How many units may garrison inside (light 3, transport 10, war 16).
@export var garrison_capacity: int = 3
## Ranged-attack range (world units).
@export var attack_range: float = 11.0
## Damage of one projectile.
@export var projectile_damage: int = 8
## Seconds for the volley of (1 base + garrison_count) shots. Default 2 s ⇒ one shot/2 s with no
## garrison, scaling to (1 + capacity) shots/2 s when full.
@export var fire_window: float = 2.0

@export_group("Fishing")
## True for the light boat: it can enter a fishing mode that slowly fills with food.
@export var can_fish: bool = false
## Maximum food a fishing trip holds before the boat returns to a dock to deposit.
@export var fish_capacity: int = 0
## Food gained per second while fishing.
@export var fish_rate: float = 1.0

@export_group("Movement & model")
## Move speed (world units/sec).
@export var move_speed: float = 5.0
## UnitModelFactory.Shape for the hull primitive.
@export var model_shape: int = 2  # BOX
## Hull height (world units).
@export var model_height: float = 0.7
## Hull half-width (world units).
@export var model_radius: float = 0.9
## Z-stretch applied to the hull so ships read as long boats rather than cubes.
@export var length_scale: float = 1.7

# --- Editor overrides (Faction Editor) --------------------------------------
## Explicit 3D model path (res:// .glb). "" = use the convention in EILibrary.ship_model_path.
@export var model_path: String = ""
## Explicit 2D profile-image path (res:// .png). "" = use the rendered pictograph.
@export var thumbnail_path: String = ""
