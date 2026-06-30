## AmmoDefinition — a consumable projectile/charge profile: the DAMAGE side of a ranged shot. The launcher
## (a WeaponBlueprint firearm/bow) supplies raw power/range/reload/accuracy; the loaded AmmoDefinition
## supplies the four-type damage profile + riders + economy. Total shot = base_magnitude × launcher power,
## split across slash/pierce/chop/blunt, then resolved by the EXISTING Damageable matrix (ranged spec
## §1.4/§2). Riders (silver / fire / explode) ride on the DamagePacket (§5).
##
## Authored as .tres under res://shared/data/weapons/ammo/, served by AmmoRegistry (mirrors WeaponComponent
## / WeaponComponentRegistry). The inventory COUNT of each ammo type lives in InventoryManager under
## ItemDatabase.Category.AMMO — THIS resource is the static profile/rider/economy DATA, never the stack.
class_name AmmoDefinition
extends Resource

const SCHEMA_VERSION: int = 1

@export var schema_version: int = SCHEMA_VERSION

@export_group("Identity")
@export var id: StringName = &""
@export var display_name: String = ""
## Which launcher ammo-family this belongs to (ball / cannonball / arrow / rum / junk). A launcher accepts
## this ammo when its archetype's `accepted_ammo` (RangedConstants.ARCHETYPES) contains this family.
@export var ammo_family: StringName = &""
## The inventory item id (Category.AMMO) whose count is consumed on reload / refunded on recovery. Usually
## equals `id`; kept separate so several profiles could share one stack if ever needed.
@export var item_id: StringName = &""
## True for low-quality rounds (rusty scrap) that foul a rifled barrel — the Spy Musket refuses these.
@export var fouls_rifling: bool = false

@export_group("Damage")
## Base magnitude BEFORE the launcher power multiplier (ranged spec §9: rusty 14 / steel 24 / silver 20 /
## cannonball 40). The four percentages split (base_magnitude × launcher_power) across the packet — same
## vocabulary as WeaponComponent so the packet-build code is shared with melee.
@export var base_magnitude: int = 0
@export var slash_pct: int = 0
@export var pierce_pct: int = 0
@export var chop_pct: int = 0
@export var blunt_pct: int = 0

@export_group("Riders")
## Silver rider — vs-creature-type flesh multipliers (1.0 = no effect). Silver ≈ vs_undead 1.6 / vs_living 0.7.
@export var silver: bool = false
@export var vs_undead_mult: float = 1.0
@export var vs_living_mult: float = 1.0
## Fire rider — applies a burn DoT stack of `burn_per_tick` hp (separate accumulator from bleed). 0 = none.
@export var burn_per_tick: float = 0.0
## Explode/splash rider — area resolve on impact. radius 0 = no splash; edge_falloff = damage scale at the rim.
@export var explode_radius: float = 0.0
@export var explode_edge_falloff: float = 0.3

@export_group("Economy")
## Credits spent per shot for firearms (powder + ball sink; ranged spec §2 — Credits, per design call). 0 = free.
@export var credit_cost: int = 0
## Probability [0,1] a fired round is recovered into inventory on resolve (bows: arrows; 0 for firearms).
@export var recovery_chance: float = 0.0


## True when this ammo carries any rider.
func has_riders() -> bool:
	return silver or burn_per_tick > 0.0 or explode_radius > 0.0


## Builds the rider list (ranged spec §5) this ammo contributes to a DamagePacket. The firing controller
## appends any launcher-supplied riders. Empty when the ammo carries none. Dict shapes match the resolver
## (TargetDummy._riders_flesh_mult / _apply_burn_riders) and the projectile (explode).
func build_riders() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if silver:
		out.append({&"kind": &"silver", &"vs_undead": vs_undead_mult, &"vs_living": vs_living_mult})
	if burn_per_tick > 0.0:
		out.append({&"kind": &"burn", &"per_tick": burn_per_tick})
	if explode_radius > 0.0:
		out.append({&"kind": &"explode", &"radius": explode_radius, &"edge_falloff": explode_edge_falloff})
	return out


## Migration stub (mirrors the other data resources). No shape changes yet; every field defaults safely.
static func migrate(data: Dictionary, _from_version: int) -> Dictionary:
	var out: Dictionary = data.duplicate(true)
	out["schema_version"] = SCHEMA_VERSION
	return out
