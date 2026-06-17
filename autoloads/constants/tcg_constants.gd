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
# Combat tuning — single source of truth for the TCG combat pipeline's damage
# and heal multipliers, proc chances, and element tick values. Consumed by
# TCGMatchManager, TCGCardInstance.resolve_incoming_damage, EffectElements,
# and SpecialResolver. Balance here, never inline.
# Damage reductions keep step-wise int-truncation semantics: int(x * MULT).
# ---------------------------------------------------------------------------
## UNDEAD_BANE — damage multiplier vs undead targets (applied with ceil).
const DMG_MULT_UNDEAD_BANE: float = 1.5
## BEAST_WHISPERER — damage multiplier vs Beast-subclass targets (applied with ceil).
const DMG_MULT_BEAST_WHISPERER: float = 1.5
## BOUNTY_HUNTER — flat bonus damage vs Icons.
const DMG_BONUS_BOUNTY_HUNTER: int = 1
## HEAL element vs undead — reversed-heal damage multiplier (applied with ceil).
const HEAL_VS_UNDEAD_MULT: float = 1.5
## CHEF_MASTERY — heal amount multiplier (also doubles the reversed-heal base vs undead).
const CHEF_MASTERY_HEAL_MULT: int = 2
## HIGH_HEAT — fraction of fire damage that still lands (50% resist, floored).
const RESIST_MULT_HIGH_HEAT: float = 0.5
## Undead innate physical resistance — fraction of physical damage that lands.
const RESIST_MULT_UNDEAD_PHYSICAL: float = 0.5
## ANTIDOTE — fraction of Fire/Poison/Frost damage that lands.
const RESIST_MULT_ANTIDOTE: float = 0.5
## SPLASH — fraction of the primary hit dealt/healed to each adjacent target (floored).
const SPLASH_FRACTION: float = 0.5
## SPLASH — chance to apply 1 element stack to each adjacent target.
const SPLASH_STACK_CHANCE: float = 0.5
## PICKPOCKET — chance to steal one random equipped gear from the attacker.
const PICKPOCKET_STEAL_CHANCE: float = 0.5
## LOOT — per-gear chance to steal each equipped gear on kill.
const LOOT_STEAL_CHANCE: float = 0.5
## Stun chance for PHYSICAL element hits (percentage 0–100).
const PHYSICAL_STUN_CHANCE_PCT: int = 10
## STEAL_GEAR specials — steal chance for the 1st/2nd/3rd equipped gear.
const GEAR_STEAL_CHANCES: Array[float] = [1.0, 0.5, 0.1]
## STORM — damage-over-time tick: 1 damage per upkeep while stacked, split 50/50 each tick between
## TRUE damage (bypasses shields, poison-style) and NORMAL damage (shields first, fire-style).
## A hybrid of FIRE and POISON. (FROST is a passive -1 speed/stack debuff with no tick — see
## TCGCardInstance.get_effective_speed.)
const STORM_TICK_DAMAGE: int = 1
const STORM_TRUE_DAMAGE_CHANCE_PCT: int = 50
## FIRE — burn tick damage per END phase (HIGH_HEAT halves it, floored).
const BURN_TICK_DAMAGE: int = 1
## POISON — true-damage tick per END phase (ROTBORN transmutes the tick into healing).
const POISON_TICK_DAMAGE: int = 1
## Opening hand size dealt at match start.
const TCG_OPENING_HAND_SIZE: int = 5
## Maximum turns before the match is force-ended.
const TCG_MAX_TURNS: int = 50

# ---------------------------------------------------------------------------
# Keyword Registry — the single source of truth for every keyword the game knows.
#
# Each entry is { id, status, group } (status/group optional, defaulting below).
# The two public arrays the rest of the game consumes are DERIVED from this list
# so they can never drift out of sync again:
#   KEYWORDS      — authorable keywords (status AUTHORABLE). Card/sandbox editors.
#   ALL_KEYWORDS  — every registered id (superset). Mod validation / card editor.
# Use the helpers (is_keyword_known / is_keyword_authorable / keyword_status)
# rather than testing membership directly — they also accept the parametric
# REFLECT_MELEE_<N> family the combat engine parses at runtime.
#
# status:
#   AUTHORABLE — shipped on cards and offered in the authoring dropdowns (default).
#   CODE_ONLY  — honoured by the engine but not hand-authored (e.g. RANGED, the
#                REFLECT_MELEE / ARMOR_BREAK / AOE_HEAL combat hooks). Valid for mods.
#   DEPRECATED — alias kept for back-compat / mod validation; do not author new cards with it.
# group is a free-form tag (guild / season / category) for future editor grouping.
#
# ORDER MATTERS: the editor dropdowns are index-parallel over these derived arrays,
# so append new entries; do not reorder existing ones.
# ---------------------------------------------------------------------------
const KEYWORD_REGISTRY: Array[Dictionary] = [
	# Spec keywords
	{"id": &"FURY", "group": &"SPEC"},
	{"id": &"ACROBAT", "group": &"SPEC"},
	{"id": &"RALLY", "group": &"SPEC"},
	{"id": &"LOOT", "group": &"SPEC"},
	{"id": &"BODY_DOUBLE", "group": &"SPEC"},
	{"id": &"DIRECT", "group": &"SPEC"},
	{"id": &"BURN_ON_HIT", "group": &"SPEC"},
	{"id": &"DODGE", "group": &"SPEC"},
	{"id": &"TAUNT", "group": &"SPEC"},
	{"id": &"MOMENTUM", "group": &"SPEC"},
	{"id": &"UNTARGETABLE", "group": &"SPEC"},
	# Imperial Legion
	{"id": &"COMPANION", "group": &"IMPERIAL_LEGION"},
	{"id": &"PACK_LEADER", "group": &"IMPERIAL_LEGION"},
	{"id": &"FORMATION", "group": &"IMPERIAL_LEGION"},
	{"id": &"BOUNTY_HUNTER", "group": &"IMPERIAL_LEGION"},
	{"id": &"LAUNCHER", "group": &"IMPERIAL_LEGION"},
	{"id": &"LAUNCHABLE", "group": &"IMPERIAL_LEGION"},
	{"id": &"UNDEAD_BANE", "group": &"IMPERIAL_LEGION"},
	{"id": &"BEAST_WHISPERER", "group": &"IMPERIAL_LEGION"},
	{"id": &"COMMAND", "group": &"IMPERIAL_LEGION"},
	{"id": &"INSPIRE", "group": &"IMPERIAL_LEGION"},
	{"id": &"VALOR", "group": &"IMPERIAL_LEGION"},
	{"id": &"PARRY", "group": &"IMPERIAL_LEGION"},
	# Mages Guild
	{"id": &"ENERGY_SIPHON", "group": &"MAGES_GUILD"},
	{"id": &"MAGIC_CIRCLE", "group": &"MAGES_GUILD"},
	{"id": &"STUN", "group": &"MAGES_GUILD"},
	{"id": &"RESIST", "group": &"MAGES_GUILD"},
	{"id": &"RESIST_MELEE", "group": &"MAGES_GUILD"},
	{"id": &"SPLASH", "group": &"MAGES_GUILD"},
	{"id": &"ANTIDOTE", "group": &"MAGES_GUILD"},
	{"id": &"CLEANSE", "group": &"MAGES_GUILD"},
	# Trashfighters
	{"id": &"TRANSMUTATION_WARD", "group": &"TRASHFIGHTERS"},
	{"id": &"AURA_FARM", "group": &"TRASHFIGHTERS"},
	{"id": &"BLOODLUST", "group": &"TRASHFIGHTERS"},
	{"id": &"HERDSTRIKE", "group": &"TRASHFIGHTERS"},
	{"id": &"SCAVENGER", "group": &"TRASHFIGHTERS"},
	{"id": &"FORAGE", "group": &"TRASHFIGHTERS"},
	{"id": &"ROTBORN", "group": &"TRASHFIGHTERS"},
	{"id": &"MAX_HEAL", "group": &"TRASHFIGHTERS"},
	{"id": &"ELEMENTAL_PARRY", "group": &"TRASHFIGHTERS"},
	{"id": &"VITALITY", "group": &"TRASHFIGHTERS"},
	{"id": &"BURROW", "group": &"TRASHFIGHTERS"},
	{"id": &"RESIST_ALL", "group": &"TRASHFIGHTERS"},
	# Gourmet Guild
	{"id": &"HIGH_HEAT", "group": &"GOURMET_GUILD"},
	{"id": &"REGENERATE", "group": &"GOURMET_GUILD"},
	{"id": &"CHEF_MASTERY", "group": &"GOURMET_GUILD"},
	{"id": &"FIRE_IMMUNE", "group": &"GOURMET_GUILD"},
	# Bards College
	{"id": &"GRACEFUL_TRANSITIONS", "group": &"BARDS_COLLEGE"},
	{"id": &"MENDING", "group": &"BARDS_COLLEGE"},
	# Shadow Legion
	{"id": &"POISON_BLADES", "group": &"SHADOW_LEGION"},
	{"id": &"STEALTH_100", "group": &"SHADOW_LEGION"},
	{"id": &"BONEHUNTER", "group": &"SHADOW_LEGION"},
	{"id": &"LIFESTEAL", "group": &"SHADOW_LEGION"},
	{"id": &"PICKPOCKET", "group": &"SHADOW_LEGION"},
	# Special effect keywords
	{"id": &"MASS_DISPEL", "group": &"SPECIAL_EFFECT"},
	{"id": &"CHAIN_DAMAGE", "group": &"SPECIAL_EFFECT"},
	{"id": &"AOE_MAX_HP", "group": &"SPECIAL_EFFECT"},
	{"id": &"AOE_CLEANSE_HEAL", "group": &"SPECIAL_EFFECT"},
	{"id": &"STUN_AND_HEAL", "group": &"SPECIAL_EFFECT"},
	{"id": &"EXECUTE", "group": &"SPECIAL_EFFECT"},
	{"id": &"GRAVE_ROB", "group": &"SPECIAL_EFFECT"},
	{"id": &"SACRIFICE_DAMAGE", "group": &"SPECIAL_EFFECT"},
	# Graveyard recycle — like GRAVE_ROB but returns a card from a graveyard to hand instead of
	# raising a creature. RECYCLE pulls GEAR only; REUSE is the stronger variant (GEAR + SPECIAL).
	{"id": &"RECYCLE", "group": &"SPECIAL_EFFECT"},
	{"id": &"REUSE", "group": &"SPECIAL_EFFECT"},
	# Code-only keywords — honoured by combat logic, not offered in authoring dropdowns.
	# RANGED / REFLECT_MELEE are the original pair; ARMOR_BREAK / AOE_HEAL were honoured by the
	# engine yet missing from the old lists (so mod cards using them failed validation). The
	# parametric REFLECT_MELEE_<N> family is accepted by is_keyword_known() at runtime.
	{"id": &"RANGED", "status": &"CODE_ONLY", "group": &"CODE_ONLY"},
	{"id": &"REFLECT_MELEE", "status": &"CODE_ONLY", "group": &"CODE_ONLY"},
	{"id": &"REFLECT_MELEE_2", "status": &"CODE_ONLY", "group": &"CODE_ONLY"},
	{"id": &"ARMOR_BREAK", "status": &"CODE_ONLY", "group": &"CODE_ONLY"},
	{"id": &"AOE_HEAL", "status": &"CODE_ONLY", "group": &"CODE_ONLY"},
	# Deprecated aliases — migrated to parameterized DODGE (dodge_chance), kept for mod validation.
	{"id": &"DODGE_50", "status": &"DEPRECATED", "group": &"DEPRECATED"},
	{"id": &"DODGE_25", "status": &"DEPRECATED", "group": &"DEPRECATED"},
	# Deprecated — LOOT! retired (Pirates migrated to RECYCLE, Luna Starpaw to PICKPOCKET);
	# combat still treats it as a LOOT alias, kept for mod validation only.
	{"id": &"LOOT!", "status": &"DEPRECATED", "group": &"DEPRECATED"},
	# S26 — Crimson Armada (legacy keywords — defined but not used by current cards)
	{"id": &"BLOODLUST_FURY", "group": &"CRIMSON_ARMADA"},
	{"id": &"BLOODLUST_FRENZY", "group": &"CRIMSON_ARMADA"},
	{"id": &"BLOODLUST_ARMOR", "group": &"CRIMSON_ARMADA"},
	{"id": &"BLOODLUST_RESILIENCE", "group": &"CRIMSON_ARMADA"},
	{"id": &"BLOODLUST_HUNGER", "group": &"CRIMSON_ARMADA"},
	{"id": &"HASTE", "group": &"CRIMSON_ARMADA"},
	{"id": &"RAID_PLUNDER", "group": &"CRIMSON_ARMADA"},
	{"id": &"RAID_BURN", "group": &"CRIMSON_ARMADA"},
	{"id": &"RAID_CRIMSON_TIDE", "group": &"CRIMSON_ARMADA"},
	{"id": &"RAID_TERROR", "group": &"CRIMSON_ARMADA"},
	# S26 — Crescent Academy
	{"id": &"RESEARCH", "group": &"CRESCENT_ACADEMY"},
	# S26 — Painted Sirens
	{"id": &"NOTE_A", "group": &"PAINTED_SIRENS"},
	{"id": &"NOTE_B", "group": &"PAINTED_SIRENS"},
	{"id": &"NOTE_C", "group": &"PAINTED_SIRENS"},
	{"id": &"NOTE_D", "group": &"PAINTED_SIRENS"},
	{"id": &"NOTE_E", "group": &"PAINTED_SIRENS"},
	{"id": &"NOTE_F", "group": &"PAINTED_SIRENS"},
	{"id": &"NOTE_G", "group": &"PAINTED_SIRENS"},
	{"id": &"NOTE_H", "group": &"PAINTED_SIRENS"},
	{"id": &"NOTE_I", "group": &"PAINTED_SIRENS"},
	{"id": &"CHARM", "group": &"PAINTED_SIRENS"},
	# S26 — Motley Flotilla
	{"id": &"VANISH", "group": &"MOTLEY_FLOTILLA"},
	{"id": &"PERFORMER", "group": &"MOTLEY_FLOTILLA"},
	{"id": &"STAGEHAND", "group": &"MOTLEY_FLOTILLA"},
	# S26 — ScrapHaulers
	{"id": &"SALVAGE", "group": &"SCRAPHAULERS"},
	{"id": &"RETROFIT", "group": &"SCRAPHAULERS"},
	{"id": &"ELEMENTAL_SCRAPPER", "group": &"SCRAPHAULERS"},
	# S26 — Gilded Galley
	{"id": &"DEVOUR", "group": &"GILDED_GALLEY"},
	# S26 — Black Banner
	{"id": &"STEAL_GEAR", "group": &"BLACK_BANNER"},
	{"id": &"STEAL_STATS", "group": &"BLACK_BANNER"},
	{"id": &"STEAL_ABILITY", "group": &"BLACK_BANNER"},
	# Deprecated aliases — kept for mod compatibility, will be removed next release.
	{"id": &"HEAL", "status": &"DEPRECATED", "group": &"DEPRECATED"},
	{"id": &"FORAGER", "status": &"DEPRECATED", "group": &"DEPRECATED"},
	{"id": &"INSPIRATION", "status": &"DEPRECATED", "group": &"DEPRECATED"},
]

## Authorable keywords (status AUTHORABLE) — offered in the card / sandbox editor dropdowns.
## Derived from KEYWORD_REGISTRY; never hand-edit. Order matches the registry.
static var KEYWORDS: Array[StringName] = _derive_keyword_ids(false)

## Every registered keyword id (superset) — used by mod validation and the full card editor.
## Derived from KEYWORD_REGISTRY; never hand-edit. Order matches the registry.
static var ALL_KEYWORDS: Array[StringName] = _derive_keyword_ids(true)

## Builds a keyword-id array from the registry. include_all=false keeps only AUTHORABLE entries
## (the KEYWORDS list); include_all=true returns every id (the ALL_KEYWORDS superset).
static func _derive_keyword_ids(include_all: bool) -> Array[StringName]:
	var out: Array[StringName] = []
	for entry: Dictionary in KEYWORD_REGISTRY:
		var status: StringName = entry.get("status", &"AUTHORABLE")
		if include_all or status == &"AUTHORABLE":
			out.append(entry["id"])
	return out

## True if the engine recognises this keyword: any registered id, OR a member of the parametric
## REFLECT_MELEE_<N> family (e.g. REFLECT_MELEE_3) the combat code parses at runtime. Mod validation
## should call this rather than testing `kw in ALL_KEYWORDS` directly.
static func is_keyword_known(kw: StringName) -> bool:
	if kw in ALL_KEYWORDS:
		return true
	var s: String = String(kw)
	if s.begins_with("REFLECT_MELEE_") and s.substr(14).is_valid_int():
		return true
	return false

## True if this keyword is meant to be hand-authored on cards (status AUTHORABLE).
static func is_keyword_authorable(kw: StringName) -> bool:
	return kw in KEYWORDS

## Returns the registry status of a keyword (AUTHORABLE / CODE_ONLY / DEPRECATED), or &"" if unknown.
static func keyword_status(kw: StringName) -> StringName:
	for entry: Dictionary in KEYWORD_REGISTRY:
		if entry["id"] == kw:
			return entry.get("status", &"AUTHORABLE")
	return &""
