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

const SCHEMA_VERSION: int = 5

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
## Damage profile percentages (blades only — slash+pierce+chop+blunt must sum to 100). Guards/handles leave all 0.
@export var slash_pct: int = 0
@export var pierce_pct: int = 0
@export var chop_pct: int = 0
@export var blunt_pct: int = 0

@export_group("Composition")
## The blade's material composition: wood / iron / gold / obsidian / silver / steel (blades only; empty
## for guards/handles). Same geometry, different metal — it modifies the stat output via the fields below.
@export var composition: StringName = &""
## Global damage multiplier applied to the blade's offense (wood 0.2 = a -80% nerf; steel 1.2 = +20%).
@export var dmg_mult: float = 1.0
## Flat critical-hit bonus from the composition (gold's luck), added on top of the base `crit`.
@export var crit_bonus: int = 0
## Bonus damage multiplier vs the Living creature type (obsidian 1.4 = +40% vs Living).
@export var vs_living_mult: float = 1.0
## Bonus damage multiplier vs the Undead creature type (silver 1.5 = +50% vs Undead).
@export var vs_undead_mult: float = 1.0

@export_group("Ranged")
## Ranged-weapon stat contributions (firearms / bows only; melee parts leave all 0). Summed by
## WeaponBlueprint.get_stats() and consumed by OverworldRanged (Phase 2). range_bonus → effective range;
## reload_mod → reload-time modifier (light handle / short barrel negative = faster; heavy / extended
## positive = slower); accuracy → aim steadiness; spread → pellet / shot scatter (short barrel +, extended −).
@export var range_bonus: int = 0
@export var reload_mod: int = 0
@export var accuracy: int = 0
@export var spread: int = 0

@export_group("Placement")
## Local offset of this component within the assembled weapon root. IDENTITY = "reassembles in place"
## (the split kept source coords); future cross-family mixing overrides this to seat a foreign part.
@export var socket: Transform3D = Transform3D.IDENTITY
## Uniform scale nudge applied to this component only (e.g. short vs hunting bow). 1.0 = as authored.
@export var fit_scale: float = 1.0


## True when this component can be used on `family` (empty `weapon_families` = universal, e.g. grips).
func fits_family(family: StringName) -> bool:
	return weapon_families.is_empty() or weapon_families.has(family)


## Effective offense after the composition's damage multiplier (wood nerf / steel buff). Float so the
## editor can show the nerf precisely; round at the display/consumption site.
func effective_offense() -> float:
	return float(offense) * dmg_mult


## Effective crit after the composition's flat bonus (gold's luck).
func effective_crit() -> int:
	return crit + crit_bonus


## Human-readable one-liner describing the composition's special effect (empty for the plain types and
## non-blades). Drives the editor's per-component stat panel.
func composition_note() -> String:
	if dmg_mult < 1.0:
		return "-%d%% damage (last-resort blade)" % int(round((1.0 - dmg_mult) * 100.0))
	if vs_living_mult > 1.0:
		return "+%d%% damage vs Living" % int(round((vs_living_mult - 1.0) * 100.0))
	if vs_undead_mult > 1.0:
		return "+%d%% damage vs Undead" % int(round((vs_undead_mult - 1.0) * 100.0))
	if crit_bonus > 0:
		return "+%d crit (luck)" % crit_bonus
	if dmg_mult > 1.0:
		return "+%d%% damage vs all" % int(round((dmg_mult - 1.0) * 100.0))
	return ""


## Migrates a saved dict to the current schema. v1→v2: adds 11 stat fields (default 0). v2→v3: adds the
## Composition block (composition "", dmg_mult/vs_*_mult 1.0, crit_bonus 0). v3→v4: adds blunt_pct
## (default 0, making the damage profile 4-wide). v4→v5: adds the Ranged stat group (range_bonus /
## reload_mod / accuracy / spread, default 0) — existing parts unchanged.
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
	if from_version < 3:
		out["composition"] = out.get("composition", &"")
		out["dmg_mult"] = out.get("dmg_mult", 1.0)
		out["crit_bonus"] = out.get("crit_bonus", 0)
		out["vs_living_mult"] = out.get("vs_living_mult", 1.0)
		out["vs_undead_mult"] = out.get("vs_undead_mult", 1.0)
	if from_version < 4:
		out["blunt_pct"] = out.get("blunt_pct", 0)
	if from_version < 5:
		out["range_bonus"] = out.get("range_bonus", 0)
		out["reload_mod"] = out.get("reload_mod", 0)
		out["accuracy"] = out.get("accuracy", 0)
		out["spread"] = out.get("spread", 0)
	out["schema_version"] = SCHEMA_VERSION
	return out
