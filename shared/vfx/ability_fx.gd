## AbilityFx — the binding layer between a CardAbility and the unified projectile VFX shape.
##
## One place to translate an ability into its projectile shape, keeping the "3D resolves AUTO against
## attack_type, 2D passes AUTO through as the classic arrow" rule in a single spot instead of each
## layer re-deriving it. The element comes straight from the ability (or CardStatProfile.element()).
class_name AbilityFx
extends RefCounted

## Concrete ProjectileShape.Kind for a 3D projectile (AUTO resolved against the ability's attack_type:
## SPELL→BALL, RANGED→BOLT, MELEE→BURST). A null ability (no weapon) reads as a point-blank BURST.
static func shape_for_ability(ability: CardAbility) -> int:
	if ability == null:
		return ProjectileShape.Kind.BURST
	return ProjectileShape.resolve(ability.projectile_shape, ability.attack_type)

## The shape for a 2D tracer — the RAW authored value (AUTO passes through; the AttackArrowsOverlay
## renders AUTO as the classic arrow). Deliberately does NOT resolve AUTO against attack_type: a 2D
## tracer always wants a travelling line for melee, not a point-blank burst. Used by IconsTD + TCG.
static func shape_2d_for_ability(ability: CardAbility) -> int:
	return ability.projectile_shape if ability != null else ProjectileShape.Kind.BOLT
