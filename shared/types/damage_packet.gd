## DamagePacket — the per-hit damage envelope passed to a Damageable's apply_damage_packet().
##
## The four physical portions (slash / pierce / chop / blunt) are the equipped weapon's `combat_damage`
## already split across the blade's damage profile percentages by the attacker (see OverworldMelee). The
## per-portion split is what lets hybrid component builds resolve as hybrids — the layered resolution in
## Phase 1I reads each portion independently against shield / armor / flesh (COMBAT_DAMAGE_MATRIX.md §8).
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


## The total physical damage across all four portions — the naive flesh damage this phase.
func total() -> float:
	return slash + pierce + chop + blunt
