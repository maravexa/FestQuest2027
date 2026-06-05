## tcg_constants.gd — TCG-specific enums and gameplay constants.
## Imported by the Constants facade autoload. Never import this directly;
## access everything through the Constants autoload.
extends RefCounted

# ---------------------------------------------------------------------------
# TCG Enums
# ---------------------------------------------------------------------------

enum CardClass {
	ICON    = 0,
	MINION  = 1,
	GEAR    = 2,
	SPECIAL = 3,
}

enum Stance {
	ATTACK  = 0,
	DEFENSE = 1,
}

enum CreatureState {
	PORTAL   = 0,  # Untargetable; card face-down. Creature hasn't stepped through yet (Icons only).
	SLEEPING = 1,  # Summoning sickness; face-up, cannot target. Minions are targetable; sleeping Icons are NOT (untargetable until AWAKE — see TCGCardInstance.is_untargetable()).
	AWAKE    = 2,  # Fully active; can target and be targeted.
}

enum BoardRow {
	FRONT = 0,
	BACK  = 1,
}

enum TurnPhase {
	DRAW   = 0,
	PLAY   = 1,
	COMBAT = 2,
	END    = 3,
}

enum DeckMode {
	STANDARD = 0,
	XL       = 1,
	RAINBOW  = 2,
	TEST     = 3,
}

enum BracketType {
	WINNERS = 0,
	LOSERS  = 1,
}

enum AIPersonalityMode {
	ALL_IN       = 0,
	DEFENSIVE    = 1,
	CONTROL      = 2,
	ATTRITION    = 3,
	COUNTERSTEAL = 4,
}

# ---------------------------------------------------------------------------
# Board dimensions
# ---------------------------------------------------------------------------
const FRONT_ROW_SIZE: int = 9
const BACK_ROW_SIZE: int  = 4

# ---------------------------------------------------------------------------
# Player HP and hand limits
# ---------------------------------------------------------------------------
const PLAYER_MAX_HP: int        = 100
const SPAWN_POINTS_PER_TURN: int = 3
const CARDS_DRAWN_PER_TURN: int  = 3
const MAX_HAND_SIZE: int         = 7
const DECKOUT_DAMAGE: int        = 4

# ---------------------------------------------------------------------------
# Spawn costs
# ---------------------------------------------------------------------------
const SPAWN_COST_ICON: int         = 3
const SPAWN_COST_MINION_ODD: int   = 2
const SPAWN_COST_MINION_COMMON: int = 1

# ---------------------------------------------------------------------------
# Summoning sickness duration (turns until AWAKE)
# ---------------------------------------------------------------------------
const SUMMON_SICKNESS: Dictionary = {
	CardClass.ICON:   2,  # Portal → Sleeping → Awake (2 draw phases)
	CardClass.MINION: 1,  # Sleeping → Awake (1 draw phase)
}

# ---------------------------------------------------------------------------
# Deck building rules
# ---------------------------------------------------------------------------
const DECK_RULES: Dictionary = {
	DeckMode.STANDARD: { "size": 40, "max_guilds": 1 },
	DeckMode.XL:       { "size": 80, "max_guilds": 2 },
	DeckMode.RAINBOW:  { "size_options": [40, 80], "max_guilds": 6 },
	DeckMode.TEST:     { "size": 10, "max_guilds": 6 },
}

# ---------------------------------------------------------------------------
# Keywords (StringName array — not an enum, these will grow)
# ---------------------------------------------------------------------------
const KEYWORDS: Array[StringName] = [
	# Spec keywords
	&"FURY", &"ACROBAT", &"RALLY", &"LOOT", &"BODY_DOUBLE", &"DIRECT",
	&"BURN_ON_HIT", &"DODGE", &"TAUNT", &"MOMENTUM", &"UNTARGETABLE",
	# Imperial Legion
	&"COMPANION", &"PACK_LEADER", &"FORMATION", &"BOUNTY_HUNTER",
	&"LAUNCHER", &"LAUNCHABLE", &"UNDEAD_BANE", &"BEAST_WHISPERER", &"COMMAND", &"INSPIRE", &"VALOR", &"PARRY",
	# Mages Guild
	&"ENERGY_SIPHON", &"MAGIC_CIRCLE", &"STUN", &"RESIST", &"RESIST_MELEE", &"SPLASH",
	&"ANTIDOTE", &"CLEANSE",
	# Trashfighters
	&"TRANSMUTATION_WARD", &"AURA_FARM", &"BLOODLUST",
	&"HERDSTRIKE", &"SCAVENGER", &"FORAGE", &"ROTBORN", &"MAX_HEAL",
	&"ELEMENTAL_PARRY", &"VITALITY", &"BURROW", &"RESIST_ALL",
	# Gourmet Guild
	&"HIGH_HEAT", &"REGENERATE", &"CHEF_MASTERY", &"FIRE_IMMUNE",
	# Bards College
	&"GRACEFUL_TRANSITIONS", &"MENDING",
	# Shadow Legion
	&"POISON_BLADES", &"STEALTH_100", &"BONEHUNTER", &"LIFESTEAL", &"PICKPOCKET",
	# Special effect keywords
	&"MASS_DISPEL", &"CHAIN_DAMAGE", &"AOE_MAX_HP", &"AOE_CLEANSE_HEAL",
	&"STUN_AND_HEAL", &"EXECUTE", &"GRAVE_ROB", &"SACRIFICE_DAMAGE",
	# Graveyard recycle — like GRAVE_ROB but returns a card from a graveyard to hand instead of
	# raising a creature. RECYCLE pulls GEAR only; REUSE is the stronger variant (GEAR + SPECIAL).
	&"RECYCLE", &"REUSE",
	# S26 — Crimson Cove
	&"BLOODLUST_FURY", &"BLOODLUST_FRENZY", &"BLOODLUST_ARMOR",
	&"BLOODLUST_RESILIENCE", &"BLOODLUST_HUNGER", &"HASTE",
	&"RAID_PLUNDER", &"RAID_BURN", &"RAID_CRIMSON_TIDE", &"RAID_TERROR",
	# S26 — Crescent Academy
	&"RESEARCH",
	# S26 — Painted Sirens
	&"NOTE_A", &"NOTE_B", &"NOTE_C", &"NOTE_D", &"NOTE_E",
	&"NOTE_F", &"NOTE_G", &"NOTE_H", &"NOTE_I", &"CHARM",
	# S26 — Motley Flotilla
	&"VANISH", &"PERFORMER", &"STAGEHAND",
	# S26 — ScrapHaulers
	&"SALVAGE", &"RETROFIT", &"ELEMENTAL_SCRAPPER",
	# S26 — Gilded Galley
	&"DEVOUR",
	# S26 — Black Banner
	&"STEAL_GEAR", &"STEAL_STATS", &"STEAL_ABILITY",
]

# ---------------------------------------------------------------------------
# Master keyword list — canonical superset used by mod validation.
# Includes all active KEYWORDS plus deprecated aliases kept for one release cycle.
# ---------------------------------------------------------------------------
const ALL_KEYWORDS: Array[StringName] = [
	# Spec keywords
	&"FURY", &"ACROBAT", &"RALLY", &"LOOT", &"BODY_DOUBLE", &"DIRECT",
	&"BURN_ON_HIT", &"DODGE", &"TAUNT", &"MOMENTUM", &"UNTARGETABLE",
	# Imperial Legion
	&"COMPANION", &"PACK_LEADER", &"FORMATION", &"BOUNTY_HUNTER",
	&"LAUNCHER", &"LAUNCHABLE", &"UNDEAD_BANE", &"BEAST_WHISPERER", &"COMMAND", &"INSPIRE", &"VALOR", &"PARRY",
	# Mages Guild
	&"ENERGY_SIPHON", &"MAGIC_CIRCLE", &"STUN", &"RESIST", &"RESIST_MELEE", &"SPLASH",
	&"ANTIDOTE", &"CLEANSE",
	# Trashfighters
	&"TRANSMUTATION_WARD", &"AURA_FARM", &"BLOODLUST",
	&"HERDSTRIKE", &"SCAVENGER", &"FORAGE", &"ROTBORN", &"MAX_HEAL",
	&"ELEMENTAL_PARRY", &"VITALITY", &"BURROW", &"RESIST_ALL",
	# Gourmet Guild
	&"HIGH_HEAT", &"REGENERATE", &"CHEF_MASTERY", &"FIRE_IMMUNE",
	# Bards College
	&"GRACEFUL_TRANSITIONS", &"MENDING",
	# Shadow Legion
	&"POISON_BLADES", &"STEALTH_100", &"BONEHUNTER", &"LIFESTEAL", &"PICKPOCKET",
	# Special effect keywords
	&"MASS_DISPEL", &"CHAIN_DAMAGE", &"AOE_MAX_HP", &"AOE_CLEANSE_HEAL",
	&"STUN_AND_HEAL", &"EXECUTE", &"GRAVE_ROB", &"SACRIFICE_DAMAGE",
	# Graveyard recycle (GEAR-only RECYCLE; GEAR + SPECIAL REUSE)
	&"RECYCLE", &"REUSE",
	# Code-only keywords (not in KEYWORDS but checked in combat logic)
	&"RANGED", &"REFLECT_MELEE",
	# Deprecated aliases — migrated to parameterized DODGE (dodge_chance), kept for mod validation
	&"DODGE_50", &"DODGE_25",
	# Deprecated — LOOT! retired (Pirates migrated to RECYCLE, Luna Starpaw to PICKPOCKET);
	# combat still treats it as a LOOT alias, kept here for mod validation only
	&"LOOT!",
	# S26 — Crimson Cove
	&"BLOODLUST_FURY", &"BLOODLUST_FRENZY", &"BLOODLUST_ARMOR",
	&"BLOODLUST_RESILIENCE", &"BLOODLUST_HUNGER", &"HASTE",
	&"RAID_PLUNDER", &"RAID_BURN", &"RAID_CRIMSON_TIDE", &"RAID_TERROR",
	# S26 — Crescent Academy
	&"RESEARCH",
	# S26 — Painted Sirens
	&"NOTE_A", &"NOTE_B", &"NOTE_C", &"NOTE_D", &"NOTE_E",
	&"NOTE_F", &"NOTE_G", &"NOTE_H", &"NOTE_I", &"CHARM",
	# S26 — Motley Flotilla
	&"VANISH", &"PERFORMER", &"STAGEHAND",
	# S26 — ScrapHaulers
	&"SALVAGE", &"RETROFIT", &"ELEMENTAL_SCRAPPER",
	# S26 — Gilded Galley
	&"DEVOUR",
	# S26 — Black Banner
	&"STEAL_GEAR", &"STEAL_STATS", &"STEAL_ABILITY",
	# Deprecated aliases — kept for mod compatibility, will be removed next release
	&"HEAL", &"FORAGER", &"INSPIRATION",
]
