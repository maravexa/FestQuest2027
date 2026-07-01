## ProjectileShape — the shape half of the unified "palette × shape" projectile vocabulary.
##
## A projectile's LOOK is (element palette) × (shape). The element supplies the colour/particle
## flavour (ElementPalette); this supplies the silhouette and travel behaviour. So "fireball" is
## BALL + FIRE, "firebolt" is BOLT + FIRE, "flames" is CONE + FIRE — no per-card art needed.
##
## Authored on CardAbility.projectile_shape as an int (see the @export_enum there); AUTO (0) means
## "derive from the ability's attack_type", which is what most cards use. The @export_enum option
## order on CardAbility MUST match the Kind values below.
class_name ProjectileShape
extends RefCounted

enum Kind {
	AUTO  = 0,  ## Derive from attack_type (SPELL→BALL, RANGED→BOLT, MELEE→BURST)
	BALL  = 1,  ## A glowing sphere core that flies to the target (fireball, frostball)
	BOLT  = 2,  ## A stretched streak/dart core that flies to the target (firebolt, arrow)
	CONE  = 3,  ## A short-range spray from the caster, no travel core (flames, frost breath)
	BEAM  = 4,  ## An instant full-length streak (hitscan look), fades in place
	BURST = 5,  ## Impact-only, no travel — the on-contact flash for melee/point-blank hits
	NONE  = 6,  ## No projectile visual
}

## Resolves AUTO against an attack type; any non-AUTO shape passes through unchanged. Returns a
## concrete Kind value (never AUTO).
static func resolve(shape: int, attack_type: int) -> int:
	if shape != Kind.AUTO:
		return shape
	match attack_type:
		Constants.AttackType.SPELL:
			return Kind.BALL
		Constants.AttackType.RANGED:
			return Kind.BOLT
		_:
			return Kind.BURST
