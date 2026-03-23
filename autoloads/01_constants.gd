## Constants — global enums, matrices, and lookup tables.
## This is the single source of truth for all shared game constants.
## Never duplicate HealEffMatrix elsewhere.
extends Node

# ---------------------------------------------------------------------------
# Project build version — update this on each release or milestone tag.
# This is the single source of truth for the build number.
# ---------------------------------------------------------------------------
const BUILD_VERSION: String = "0.1.0"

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
	MOD = 3,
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
	STORM     = 1,
	FROST     = 2,
	POISON    = 3,
	MAGIC     = 4,
	PHYSICAL  = 5,
	HEAL      = 6,
	SANGUINE  = 7,
	HEX       = 8,
	SKEWER    = 9,
}

enum GuildFaction {
	IMPERIAL_LEGION = 0,
	MAGES_GUILD     = 1,
	TRASHFIGHTERS   = 2,
	BARDS_COLLEGE   = 3,
	GOURMET_GUILD   = 4,
	SHADOW_LEGION   = 5,
}

enum CardClass {
	ICON    = 0,
	MINION  = 1,
	GEAR    = 2,
	SPECIAL = 3,
}

enum TurnPhase {
	DRAW   = 0,
	PLAY   = 1,
	COMBAT = 2,
	END    = 3,
}

enum BoardRow {
	FRONT = 0,
	BACK  = 1,
}

enum CreatureState {
	SLEEPING   = 0,
	AWAKENING  = 1,
	ACTIVE     = 2,
}

enum Stance {
	ATTACK  = 0,
	DEFENSE = 1,
}

enum GearSubtype {
	WEAPON     = 0,
	SHIELD     = 1,
	ARMOR      = 2,
	AMULET     = 3,
	CONSUMABLE = 4,
	SPECIAL    = 5,
}

enum DeckMode {
	STANDARD = 0,
	XL       = 1,
	RAINBOW  = 2,
	TEST     = 3,
}

enum AttackType {
	MELEE  = 0,
	RANGED = 1,
	SPELL  = 2,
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

enum SpecialTarget {
	SINGLE_ENEMY  = 0,  ## Player picks one enemy creature
	SINGLE_ALLY   = 1,  ## Player picks one friendly creature
	ALL_ENEMIES   = 2,  ## Hits every enemy creature automatically
	ALL_ALLIES    = 3,  ## Affects every friendly creature automatically
	SPLASH_ENEMY  = 4,  ## Hits a target + adjacent enemies based on radius
	SPLASH_ALLY   = 5,  ## Heals/buffs a target + adjacent allies based on radius
	SELF_PLAYER   = 6,  ## Affects the player (HP heal, shield, etc.)
	ENEMY_PLAYER  = 7,  ## Direct damage to opponent HP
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
	Rarity.COMMON: Color("#835220"),  # bronze darkened 40%
	Rarity.ODD:    Color("#7A7A7A"),  # silver darkened 40%
	Rarity.RARE:   Color("#A38A00"),  # gold darkened 40%
	Rarity.EXOTIC: Color("#631EA3"),  # purple darkened 40%
}

# ---------------------------------------------------------------------------
# Max copies per rarity
# ---------------------------------------------------------------------------
const MAX_COPIES: Dictionary = {
	Rarity.COMMON: 5,
	Rarity.ODD: 3,
	Rarity.RARE: 1,
	Rarity.EXOTIC: 1,
}

# ---------------------------------------------------------------------------
# Combat constants
# ---------------------------------------------------------------------------
const FRONT_ROW_SIZE: int = 9
const BACK_ROW_SIZE: int = 4

const PLAYER_MAX_HP: int = 40
const SPAWN_POINTS_PER_TURN: int = 3
const CARDS_DRAWN_PER_TURN: int = 3
const MAX_HAND_SIZE: int = 7
const DECKOUT_DAMAGE: int = 4

# ---------------------------------------------------------------------------
# Spawn costs — Icons always cost 3, minions by rarity
# ---------------------------------------------------------------------------
const SPAWN_COST_ICON: int = 3
const SPAWN_COST_MINION_ODD: int = 2
const SPAWN_COST_MINION_COMMON: int = 1

# ---------------------------------------------------------------------------
# Summoning sickness duration (turns until ACTIVE)
# ---------------------------------------------------------------------------
const SUMMON_SICKNESS := {
	CardClass.ICON: 2,    # Sleeping → Awakening → Active (2 draw phases)
	CardClass.MINION: 1,  # Awakening → Active (1 draw phase)
}

# ---------------------------------------------------------------------------
# Deck building rules
# ---------------------------------------------------------------------------
const DECK_RULES := {
	DeckMode.STANDARD: { "size": 40, "max_guilds": 1 },
	DeckMode.XL: { "size": 80, "max_guilds": 2 },
	DeckMode.RAINBOW: { "size_options": [40, 80], "max_guilds": 6 },
	DeckMode.TEST: { "size": 10, "max_guilds": 6 },
}

# ---------------------------------------------------------------------------
# Elements that use stack-based mechanics
# ---------------------------------------------------------------------------
const STACKING_ELEMENTS: Array[ElementType] = [
	ElementType.FIRE, ElementType.STORM, ElementType.FROST,
	ElementType.POISON, ElementType.HEX, ElementType.SKEWER,
]

# ---------------------------------------------------------------------------
# Element effect descriptions (reference data for UI tooltips)
# ---------------------------------------------------------------------------
const ELEMENT_EFFECTS := {
	ElementType.FIRE: "Burn stacks deal damage over time",
	ElementType.STORM: "Shock chance scales with stack count",
	ElementType.FROST: "Freeze removes combat turns",
	ElementType.POISON: "True damage per stack (bypasses shields)",
	ElementType.MAGIC: "No stacks, no procs",
	ElementType.PHYSICAL: "No stacks, on-hit stun chance",
	ElementType.HEAL: "Restores creature HP",
	ElementType.SANGUINE: "Drains max HP",
	ElementType.HEX: "Reduces effective attack per stack",
	ElementType.SKEWER: "Reduces effective shield per stack",
}

# ---------------------------------------------------------------------------
# Guild color maps
# ---------------------------------------------------------------------------
const GUILD_COLORS := {
	GuildFaction.IMPERIAL_LEGION: Color(0.184, 0.078, 0.086),
	GuildFaction.MAGES_GUILD:     Color(0.075, 0.098, 0.192),
	GuildFaction.TRASHFIGHTERS:   Color(0.075, 0.161, 0.086),
	GuildFaction.BARDS_COLLEGE:   Color(0.141, 0.078, 0.192),
	GuildFaction.GOURMET_GUILD:   Color(0.192, 0.141, 0.063),
	GuildFaction.SHADOW_LEGION:   Color(0.075, 0.078, 0.086),
}

const GUILD_ALT_COLORS := {
	GuildFaction.IMPERIAL_LEGION: Color(1.000, 0.400, 0.400),
	GuildFaction.MAGES_GUILD:     Color(0.400, 0.533, 1.000),
	GuildFaction.TRASHFIGHTERS:   Color(0.400, 0.867, 0.400),
	GuildFaction.BARDS_COLLEGE:   Color(0.733, 0.400, 1.000),
	GuildFaction.GOURMET_GUILD:   Color(1.000, 0.733, 0.267),
	GuildFaction.SHADOW_LEGION:   Color(0.733, 0.733, 0.733),
}

const GUILD_FILL_COLORS := {
	GuildFaction.IMPERIAL_LEGION: Color(0.800, 0.133, 0.133),
	GuildFaction.MAGES_GUILD:     Color(0.133, 0.267, 0.800),
	GuildFaction.TRASHFIGHTERS:   Color(0.133, 0.667, 0.133),
	GuildFaction.BARDS_COLLEGE:   Color(0.533, 0.133, 0.800),
	GuildFaction.GOURMET_GUILD:   Color(0.867, 0.533, 0.000),
	GuildFaction.SHADOW_LEGION:   Color(0.333, 0.333, 0.333),
}

const GUILD_DISPLAY_NAMES := {
	GuildFaction.IMPERIAL_LEGION: "Imperial Legion",
	GuildFaction.MAGES_GUILD:     "Mages Guild",
	GuildFaction.TRASHFIGHTERS:   "Trashfighters",
	GuildFaction.BARDS_COLLEGE:   "Bards College",
	GuildFaction.GOURMET_GUILD:   "Gourmet Guild",
	GuildFaction.SHADOW_LEGION:   "Shadow Legion",
}

# ---------------------------------------------------------------------------
# Element color map
# ---------------------------------------------------------------------------
const ELEMENT_COLORS := {
	ElementType.FIRE:     Color(1.0, 0.3, 0.0),
	ElementType.STORM:    Color(1.0, 0.9, 0.2),
	ElementType.FROST:    Color(0.5, 0.9, 1.0),
	ElementType.POISON:   Color(0.0, 0.0, 0.0),
	ElementType.MAGIC:    Color(0.533, 0.133, 0.800),  # Bards College purple
	ElementType.PHYSICAL: Color(0.58, 0.48, 0.40),
	ElementType.HEAL:     Color(0.3, 0.9, 0.3),
	ElementType.SANGUINE: Color(0.5, 0.0, 0.1),
	ElementType.HEX:      Color(0.2, 0.1, 0.9),
	ElementType.SKEWER:   Color("#555555"),
}

# ---------------------------------------------------------------------------
# Keywords (StringName array — not an enum, these will grow)
# ---------------------------------------------------------------------------
const KEYWORDS: Array[StringName] = [
	# Spec keywords
	&"FURY", &"ACROBAT", &"RALLY", &"LOOT", &"BODY_DOUBLE", &"DIRECT",
	&"BURN_ON_HIT", &"REFLECT_MELEE_2", &"DODGE_50", &"TAUNT", &"HEAL",
	&"MOMENTUM",
	# Imperial Legion
	&"COMPANION", &"INSPIRATION", &"FORMATION", &"TIGHT_FORMATIONS", &"BOUNTY_HUNTER",
	&"LAUNCHER", &"LAUNCHABLE", &"UNDEAD_BANE", &"COMMAND", &"INSPIRE", &"VALOR", &"PARRY",
	# Mages Guild
	&"ENERGY_SIPHON", &"BIND", &"ANTIDOTE", &"MAGIC_CIRCLE",
	&"ELEMENTAL_ATTUNEMENT", &"MAGE_ROBES",
	# Trashfighters
	&"TRANSMUTATION_WARD", &"BERSERK", &"AURA100", &"AURA_FARM", &"FORAGER", &"BLOODLUST",
	&"HERDSTRIKE", &"SCAVENGER", &"FORAGE", &"MEADOWMIST", &"ROTBORN", &"MAX_HEAL",
	&"ELEMENTAL_PARRY",
	# Gourmet Guild
	&"HIGH_HEAT", &"HEARTY_CONSTITUTION", &"REGENERATE", &"CHEF_MASTERY",
	# Bards College
	&"GRACEFUL_TRANSITIONS", &"DJ_BOOTH", &"TALL_STAGE", &"FIREBREATHER", &"MESMERIZE",
	# Shadow Legion
	&"POISON_BLADES", &"STEALTH_100", &"LOOT!", &"BONE_COLLECTOR", &"BONEY", &"LIFESTEAL",
	# Special effect keywords
	&"MASS_DISPEL", &"CHAIN_DAMAGE", &"AOE_MAX_HP", &"AOE_CLEANSE_HEAL",
	&"STUN_AND_HEAL", &"EXECUTE", &"GRAVE_ROB", &"SACRIFICE_DAMAGE",
]

# ---------------------------------------------------------------------------
# Master keyword list — canonical superset used by mod validation
# ---------------------------------------------------------------------------
const ALL_KEYWORDS: Array[StringName] = [
	&"DIRECT", &"RANGED", &"MOMENTUM", &"BURN_ON_HIT",
	&"DODGE_50", &"REFLECT_MELEE", &"PARRY", &"ELEMENTAL_PARRY", &"TAUNT",
	&"FURY", &"ACROBAT", &"GRACEFUL_TRANSITIONS",
	&"RALLY", &"LOOT", &"BODY_DOUBLE", &"COMPANION",
	&"INSPIRATION", &"INSPIRE", &"VALOR", &"FORMATION",
	&"BOUNTY_HUNTER", &"UNDEAD_BANE", &"LIFESTEAL",
	&"TRANSMUTATION_WARD", &"CHEF_MASTERY",
	&"REGENERATE", &"FORAGE", &"HIGH_HEAT",
	&"STEALTH_100", &"ROTBORN",
	&"BONE_COLLECTOR", &"BONEY", &"POISON_BLADES", &"LAUNCHER",
]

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
func resolve_heal_multiplier(effect_type: String, target_living_type: LivingType) -> float:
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
