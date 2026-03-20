## Constants — global enums, matrices, and lookup tables.
## This is the single source of truth for all shared game constants.
## Never duplicate HealEffMatrix elsewhere.
extends Node

# ---------------------------------------------------------------------------
# Enums
# ---------------------------------------------------------------------------

enum LivingType {
	LIVING = 0,
	UNDEAD = 1,
	MECH   = 2,
}

enum Season {
	S25 = 0,
	S26 = 1,
	S27 = 2,
}

enum Rarity {
	COMMON = 0,
	ODD    = 1,
	RARE   = 2,
	EXOTIC = 3,
}

enum AIPersonalityMode {
	ALL_IN      = 0,
	DEFENSIVE   = 1,
	CONTROL     = 2,
	ATTRITION   = 3,
	COUNTERSTEAL = 4,
}

enum ElementType {
	FIRE      = 0,
	WATER     = 1,
	EARTH     = 2,
	AIR       = 3,
	LIGHT     = 4,
	DARK      = 5,
	NATURE    = 6,
	LIGHTNING = 7,
	ICE       = 8,
	VOID      = 9,
}

enum GuildFaction {
	LEGATE      = 0,
	MAGE        = 1,
	TRASHFIGHTER = 2,
	BARD        = 3,
	GOURMET     = 4,
	NEUTRAL     = 5,
}

enum BracketType {
	WINNERS = 0,
	LOSERS  = 1,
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

# ---------------------------------------------------------------------------
# Heal Effect Matrix
# Indexed by effect type ("heal" / "repair") → Vector3(Living, Undead, Mech)
#
#              Living   Undead   Mech
# Heal    [  +1.0,   -1.0,    0.0  ]
# Repair  [   0.0,    0.0,   +1.0  ]
# ---------------------------------------------------------------------------
const HealEffMatrix: Dictionary = {
	"heal":   Vector3( 1.0, -1.0,  0.0),
	"repair": Vector3( 0.0,  0.0,  1.0),
}

# ---------------------------------------------------------------------------
# Rarity color map (hex Color values)
# ---------------------------------------------------------------------------
const RARITY_COLORS: Dictionary = {
	Rarity.COMMON: Color("#639922"),
	Rarity.ODD:    Color("#378ADD"),
	Rarity.RARE:   Color("#D85A30"),
	Rarity.EXOTIC: Color("#7F77DD"),
}

# ---------------------------------------------------------------------------
# Datashard content count ranges [min, max] per rarity tier
# ---------------------------------------------------------------------------
const DATASHARD_CONTENT_RANGES: Dictionary = {
	Rarity.COMMON: [1, 2],
	Rarity.ODD:    [1, 3],
	Rarity.RARE:   [2, 4],
	Rarity.EXOTIC: [3, 5],
}

# Maximum exotic items that can appear in an exotic datashard
const DATASHARD_EXOTIC_MAX_ITEMS: int = 2

# ---------------------------------------------------------------------------
# Doubloon conversion constants (stored as copper int)
# ---------------------------------------------------------------------------
const COPPER: int = 1
const SILVER: int = 10
const GOLD:   int = 100

# ---------------------------------------------------------------------------
# Static helper: resolve_heal_multiplier
# Returns the effect multiplier for (effect_type, target_living_type).
# Positive = healing, negative = damage, zero = no effect.
# ---------------------------------------------------------------------------
static func resolve_heal_multiplier(effect_type: String, target_living_type: LivingType) -> float:
	if not HealEffMatrix.has(effect_type):
		push_warning("Constants.resolve_heal_multiplier: unknown effect_type '%s'" % effect_type)
		return 0.0
	var row: Vector3 = HealEffMatrix[effect_type]
	match target_living_type:
		LivingType.LIVING:
			return row.x
		LivingType.UNDEAD:
			return row.y
		LivingType.MECH:
			return row.z
		_:
			push_warning("Constants.resolve_heal_multiplier: unknown LivingType %d" % target_living_type)
			return 0.0
