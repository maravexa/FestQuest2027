## WeaponComponent — one interchangeable piece of a weapon (handle / guard / blade / head / grip /
## bow / string), the Blacksmith's permutation unit. A weapon is assembled from one component per
## class by WeaponAssembler.
##
## A component is GEOMETRY + a DYE preset: `mesh_path` points at a split component GLB (produced by
## tools/blender/split_weapons.py, which keeps the source weapon's local coords so the parts
## reassemble in place), and `material_maps` recolours that mesh by material name via ClothingDyer —
## so ONE handle mesh ships a `wood` and an `iron` variety, ONE blade mesh an `iron` and a `gold`
## variety, etc., with no extra geometry. A `procedural` component (the grip) has no mesh and is built
## in code by the assembler instead. Varieties of the same geometry are separate WeaponComponents that
## share `mesh_path` but differ in `material_maps` / `fit_scale`.
##
## Authored as .tres under res://shared/data/weapons/components/ and served by WeaponComponentRegistry
## (mirrors the OutfitItem / OutfitItemRegistry pattern). Versioned like the other data resources.
class_name WeaponComponent
extends Resource

const SCHEMA_VERSION: int = 2

@export var schema_version: int = SCHEMA_VERSION

@export_group("Identity")
@export var id: StringName = &""
@export var display_name: String = ""
## The slot this fills in a weapon: handle / guard / blade / head / grip / bow / string.
@export var component_class: StringName = &""
## Which weapon families this part fits (sword / axe / spear / hammer / bow). Empty = any.
@export var weapon_families: Array[StringName] = []

@export_group("Assets")
## res:// path to the split component GLB. Empty when `procedural` is set (the grip sleeve).
@export var mesh_path: String = ""
## Non-empty selects a code-built mesh instead of a GLB. Currently only &"grip_sleeve".
@export var procedural: StringName = &""
## Per-surface dye / finish (ClothingDyer material_maps), keyed by imported material name. Empty =
## render the component's authored materials untouched (the natural wood / steel look).
@export var material_maps: Dictionary = {}

@export_group("Stats")
## Offensive / defensive power contribution from this component. Dormant until Phase 2.
@export var offense: int = 0
@export var defense: int = 0
## Speed modifier (negative = penalty for heavier parts). Pure-additive: pre-baked per component.
@export var speed: int = 0
## Reach added by this component (blades only, typically).
@export var reach: int = 0
## Durability contribution.
@export var durability: int = 0
## Critical-hit modifier.
@export var crit: int = 0
## Weight (used for display / future balance formula; no runtime cross-slot effect this phase).
@export var weight: int = 0
## Balance (authored but unconsumed this phase).
@export var balance: int = 0
## Damage profile percentages (blades only — slash+pierce+chop must sum to 100). Guards/handles leave all 0.
@export var slash_pct: int = 0
@export var pierce_pct: int = 0
@export var chop_pct: int = 0

@export_group("Placement")
## Local offset of this component within the assembled weapon root. IDENTITY = "reassembles in place"
## (the split kept source coords); future cross-family mixing overrides this to seat a foreign part.
@export var socket: Transform3D = Transform3D.IDENTITY
## Uniform scale nudge applied to this component only (e.g. short vs hunting bow). 1.0 = as authored.
@export var fit_scale: float = 1.0


## True when this component can be used on `family` (empty `weapon_families` = universal, e.g. grips).
func fits_family(family: StringName) -> bool:
	return weapon_families.is_empty() or weapon_families.has(family)


## Migrates a saved dict to the current schema. v1→v2: adds 11 stat fields defaulted to 0.
## Existing v1 .tres load with all new Stats fields = 0; no existing behaviour changes.
static func migrate(data: Dictionary, from_version: int) -> Dictionary:
	var out: Dictionary = data.duplicate(true)
	if from_version < 2:
		out["offense"] = out.get("offense", 0)
		out["defense"] = out.get("defense", 0)
		out["speed"] = out.get("speed", 0)
		out["reach"] = out.get("reach", 0)
		out["durability"] = out.get("durability", 0)
		out["crit"] = out.get("crit", 0)
		out["weight"] = out.get("weight", 0)
		out["balance"] = out.get("balance", 0)
		out["slash_pct"] = out.get("slash_pct", 0)
		out["pierce_pct"] = out.get("pierce_pct", 0)
		out["chop_pct"] = out.get("chop_pct", 0)
	out["schema_version"] = SCHEMA_VERSION
	return out
