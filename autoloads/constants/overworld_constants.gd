## overworld_constants.gd — FF27 3D overworld enums and constants.
## Imported by the Constants facade autoload. Never import this directly;
## access everything through the Constants autoload.
extends RefCounted

# ---------------------------------------------------------------------------
# Overworld Enums
# ---------------------------------------------------------------------------

enum GearSubtype {
	WEAPON     = 0,
	SHIELD     = 1,
	ARMOR      = 2,
	AMULET     = 3,
	CONSUMABLE = 4,
	SPECIAL    = 5,
}

enum DamageType {
	PHYSICAL = 0,
	MAGICAL  = 1,
	HEAL     = 2,
	REPAIR   = 3,
	BUFF     = 4,
	DEBUFF   = 5,
}

enum TargetType {
	SINGLE_ALLY   = 0,
	ALL_ALLIES    = 1,
	SINGLE_ENEMY  = 2,
	ALL_ENEMIES   = 3,
	SELF          = 4,
}

enum SpecialTarget {
	SINGLE_ENEMY  = 0,  ## Player picks one enemy creature
	SINGLE_ALLY   = 1,  ## Player picks one friendly creature
	ALL_ENEMIES   = 2,  ## Hits every enemy creature automatically
	ALL_ALLIES    = 3,  ## Affects every friendly creature automatically
	SPLASH_ENEMY  = 4,  ## Hits a target + adjacent enemies based on radius
	SPLASH_ALLY   = 5,  ## Heals/buffs a target + adjacent allies based on radius
	SELF_PLAYER   = 6,  ## Affects the player (HP heal, shield, etc.)
	ENEMY_PLAYER  = 7,  ## Direct damage to opponent HP
	SINGLE_ANY    = 8,  ## Player picks one creature on either side
	## Player picks a SIDE by clicking any creature on it; the special hits that creature's WHOLE
	## side. Reuses SINGLE_ANY's interaction (both boards highlight, either accepts a click) — the
	## click chooses a team, not a creature. Mass Dispel is the shipped case: defensively it wipes a
	## poisoned friendly board clean, offensively it resets enemy overhealers and overshielders.
	## Appended last; the enum is index-parallel with authored .tres values, so never reorder.
	ALL_EITHER_SIDE = 9,
}
