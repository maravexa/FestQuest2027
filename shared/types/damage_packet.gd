## DamagePacket — the per-hit damage envelope passed to a Damageable's apply_damage_packet().
##
## The four physical portions (slash / pierce / chop / blunt) are the equipped weapon's `combat_damage`
## already split across the blade's damage profile percentages by the attacker (see OverworldMelee). The
## per-portion split is what lets hybrid component builds resolve as hybrids — the layered resolution in
## Phase 1I reads each portion independently against shield / armor / flesh (docs/systems/combat/damage.md §8).
##
## This phase (1H) is plumbing only: the Damageable sums the four portions to flesh with no layers and no
## multipliers, so damage numbers are unchanged. `stagger_power` and `hit_dir` are carried now but unused
## until 1I (stagger/poise + the directional shield arc, §4/§7).
##
## RefCounted (not Resource) — packets are transient per-hit values, never serialized.
class_name DamagePacket
extends RefCounted

var slash: float = 0.0
var pierce: float = 0.0
var chop: float = 0.0
var blunt: float = 0.0
## Stagger contribution toward the target's poise (placeholder = weapon weight; consumed in 1I, §7).
var stagger_power: float = 0.0
## The attacker that produced this hit (knockback / aggro / bleed source).
var source: Node = null
## Attacker → target direction (horizontal, normalized), for the §4 shield arc check in 1I.
var hit_dir: Vector3 = Vector3.ZERO
## Composable rider effects (silver / fire-burn / explode-splash — ranged spec §5), carried by the loaded
## ammo and/or launcher. Each entry is a Dictionary { &"kind": StringName, ...params }. ONE list, read in
## two places: the defender's resolver applies the per-target riders after the core four-type resolution
## (silver = a vs-creature-type flesh multiplier; fire = a burn DoT stack on a SEPARATE accumulator from
## bleed), and the firing projectile applies the area rider (explode = re-resolve the scaled packet against
## every target in the blast radius). EMPTY for melee, so melee packets resolve byte-identically. Riders
## compose (a silvered exploding arrow carries both). Never serialized — the packet is transient per-hit.
var riders: Array[Dictionary] = []


## The total physical damage across all four portions — the naive flesh damage this phase.
func total() -> float:
	return slash + pierce + chop + blunt
