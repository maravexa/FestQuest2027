## core_enums.gd — shared enums and constants used across all game layers.
## Imported by the Constants facade autoload. Never import this directly;
## access everything through the Constants autoload.
extends RefCounted

# ---------------------------------------------------------------------------
# Core Enums (shared across all layers)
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

enum GuildFaction {
	# S25 guilds
	IMPERIAL_LEGION  = 0,
	MAGES_GUILD      = 1,
	TRASHFIGHTERS    = 2,
	BARDS_COLLEGE    = 3,
	GOURMET_GUILD    = 4,
	SHADOW_LEGION    = 5,
	# S26 guilds
	REDFANG_ARMADA   = 6,
	CRESCENT_ACADEMY = 7,
	PAINTED_SIRENS   = 8,
	MOTLEY_FLOTILLA  = 9,
	SCRAPHAULERS     = 10,
	GILDED_GALLEY    = 11,
	BLACK_BANNER     = 12,
	# S27 guilds
	CAMPBELLCORP     = 13,
	MARATECH         = 14,
	REGENSYS         = 15,
	NOURISHCO        = 16,
	LYREWIRE         = 17,
	PRISMACARTA      = 18,
	MERCNET          = 19,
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
	SHRED     = 9,
	## Deliberately no damage/healing affinity. Utility GEAR and SPECIAL abilities use this so their
	## description cells inherit the card's faction colour instead of pretending to be PHYSICAL.
	NONE      = 10,
}

enum AttackType {
	MELEE  = 0,
	RANGED = 1,
	SPELL  = 2,
}

# ---------------------------------------------------------------------------
# Attack type → icon texture path (shown on attack/defense cells so players can
# tell melee from ranged from spell abilities at a glance)
# ---------------------------------------------------------------------------
const ATTACK_TYPE_ICON: Dictionary = {
	AttackType.MELEE:  "res://assets/icons/icon_swords_melee.png",
	AttackType.RANGED: "res://assets/icons/icon_bow_ranged.png",
	AttackType.SPELL:  "res://assets/icons/icon_pentagram_spell.png",
}

# ---------------------------------------------------------------------------
# Living type → icon texture path (shown on the card detail name line so players
# can tell a creature's Living/Undead state at a glance). Mech has no glyph.
# ---------------------------------------------------------------------------
const LIVING_TYPE_ICON: Dictionary = {
	LivingType.LIVING: "res://assets/icons/icon_heart_living.png",
	LivingType.UNDEAD: "res://assets/icons/icon_skull_undead.png",
}

# ---------------------------------------------------------------------------
# GEAR subclass → icon texture path (shown on the card detail name line in place
# of the Living/Undead glyph, so players can tell a weapon from a potion at a
# glance). Keyed by the lowercased gear subclass string.
# ---------------------------------------------------------------------------
const GEAR_SUBCLASS_ICON: Dictionary = {
	"weapon": "res://assets/icons/icon_sword_weapon.png",
	"sword":  "res://assets/icons/icon_sword_weapon.png",
	"amulet": "res://assets/icons/icon_necklace_amulet.png",
	"shield": "res://assets/icons/icon_outline_shield.png",
	"armor":  "res://assets/icons/icon_outline_armor.png",
	"potion": "res://assets/icons/icon_bottle_potion.png",
}

# SPECIAL cards with the "Scroll" subclass show a scroll glyph instead of a
# Living/Undead badge on the card detail name line.
const SPECIAL_SCROLL_ICON: String = "res://assets/icons/icon_outline_scroll.png"

enum LoreType {
	RESEARCH_JOURNAL = 0,
	CONCEPT_ART      = 1,
	AUDIO_LOG        = 2,
	BLUEPRINT        = 3,
	CORRESPONDENCE   = 4,
	MAP_FRAGMENT     = 5,
}

enum WikiArticleType {
	OVERVIEW   = 0,   # top-level game/world overview pages
	FACTION    = 1,   # guild or faction detail pages
	CHARACTER  = 2,   # NPC or player character pages
	LOCATION   = 3,   # zones, landmarks
	ITEM       = 4,   # crafting specs, notable items
	STUB       = 5,   # short reference articles linked from others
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
# Currency (stored as copper int)
# ---------------------------------------------------------------------------
const COPPER: int = 1
const SILVER: int = 10
const GOLD:   int = 100

# ---------------------------------------------------------------------------
# Max copies per rarity
# ---------------------------------------------------------------------------
## Copy caps for GEAR and SPECIAL cards, and the fallback for anything unclassified.
##
## Rarity is the copy cap, which makes this table a deck-building constraint rather than a
## rarity flavour note — see docs/GUILD_IDENTITY.md §4b, where the 4 ODD / 3 RARE / 1 EXOTIC
## Special standard is built on exactly these numbers.
const MAX_COPIES: Dictionary = {
	Rarity.COMMON: 5,
	Rarity.ODD:    3,
	Rarity.RARE:   1,
	Rarity.EXOTIC: 1,
}

## Copy caps for MINIONS, which are deliberately far looser than for support cards.
##
## A deck's twenty minion slots are its CHASSIS — the repeated bodies that define what the deck
## does turn to turn — while gear and specials are the tools it reaches for. Capping both on the
## same table forced every deck to spread its chassis across five or six different bodies, which
## blurred exactly the identity the tier ladder is supposed to teach. At 10 / 10 a deck can commit
## all twenty slots to one COMMON/ODD pillar and read as one clear identity.
##
## RARE and EXOTIC stay at 1: there are no RARE or EXOTIC minions in S25, and if any are ever
## authored they should behave like the singleton cards they are.
const MAX_COPIES_MINION: Dictionary = {
	Rarity.COMMON: 10,
	Rarity.ODD:    10,
	Rarity.RARE:   1,
	Rarity.EXOTIC: 1,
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

const DATASHARD_EXOTIC_MAX_ITEMS: int = 2

## Wiki debug flag — when true, all wiki articles appear as unlocked regardless of save state.
## Set to false before release build.
const WIKI_FULL_UNLOCK_DEBUG := true

## Lore debug flag — when true, all compiled LoreShards appear in the Lore Archive
## regardless of decrypted_lore save state. Set to false before release build.
const LORE_FULL_UNLOCK_DEBUG := true

## Debug encrypted inventory — shard_ids pre-seeded into encrypted_inventory on startup
## when LORE_FULL_UNLOCK_DEBUG is true. Remove or empty before release build.
const DEBUG_ENCRYPTED_INVENTORY: Array[String] = [
	"enc_shorewalkers_1",
	"enc_shorewalkers_2",
	"enc_shorewalkers_3",
	"enc_shorewalkers_4",
]

# ---------------------------------------------------------------------------
# Elements that use stack-based mechanics
# ---------------------------------------------------------------------------
const STACKING_ELEMENTS: Array[ElementType] = [
	ElementType.FIRE, ElementType.STORM, ElementType.FROST,
	ElementType.POISON, ElementType.HEX, ElementType.SHRED,
	ElementType.SANGUINE,
]

# ---------------------------------------------------------------------------
# What one stack of each element is CALLED in player-facing text.
#
# "pip" is the name of the coloured dot the board paints (ElementPip, the preview's ELEMENTAL PIPS
# row) — it is the widget, not the effect. Rules text that said "50% to apply 1 pip" was naming the
# UI element instead of the thing being applied, and read the same for a burn as for a shred. Every
# string that describes applying, doubling or blocking a stack pulls its noun from here instead, so
# the card says "50% to apply 1 burn" and the wording follows the element automatically.
#
# Nouns, lower-case, safe to drop mid-sentence, and pluralised by ELEMENT_PIP_PLURAL below.
# ---------------------------------------------------------------------------
const ELEMENT_PIP_NAMES: Dictionary = {
	ElementType.FIRE:     "burn",
	ElementType.STORM:    "shock",
	ElementType.FROST:    "freeze",
	ElementType.POISON:   "poison",
	ElementType.SANGUINE: "bleed",
	ElementType.HEX:      "hex",
	ElementType.SHRED:    "shred",
}

## `count` stacks of `element`, named and pluralised: "1 burn", "3 freezes". Falls back to the raw
## enum name for a non-stacking element so a caller can never print an empty noun.
static func element_pip_label(element: ElementType, count: int) -> String:
	var noun: String = str(ELEMENT_PIP_NAMES.get(element, ElementType.keys()[element].to_lower()))
	return "%d %s%s" % [count, noun, "" if count == 1 else "s"]

## Just the noun for `element`, unpluralised — for the sentences that talk about the condition
## rather than counting it ("blocks burn entirely").
static func element_pip_noun(element: ElementType) -> String:
	return str(ELEMENT_PIP_NAMES.get(element, ElementType.keys()[element].to_lower()))

# ---------------------------------------------------------------------------
# Elements ANTIDOTE covers by default: Poison damage is fully immune; other covered elements get
# 50% direct-damage reduction. Corresponding stacks are always blocked (no DoT / freeze accrues).
# ---------------------------------------------------------------------------
const ANTIDOTE_ELEMENTS: Array[ElementType] = [
	ElementType.FIRE, ElementType.POISON, ElementType.FROST,
]

# ---------------------------------------------------------------------------
# Element effect descriptions (reference data for UI tooltips)
# ---------------------------------------------------------------------------
const ELEMENT_EFFECTS: Dictionary = {
	ElementType.FIRE:     "Damage per stack each turn, +50% against HP",
	ElementType.STORM:    "Damage per stack each turn, +50% against shields (50% bypasses them)",
	ElementType.FROST:    "Reduces speed by 1 per stack (frozen at 0 speed)",
	ElementType.POISON:   "True damage per stack each turn (bypasses shields)",
	ElementType.MAGIC:    "No stacks, no procs",
	ElementType.PHYSICAL: "Flat damage; no stacks or innate procs",
	ElementType.HEAL:     "Restores creature HP",
	ElementType.SANGUINE: "Drains max HP",
	ElementType.HEX:      "Reduces effective attack per stack",
	ElementType.SHRED:    "Reduces effective shield per stack",
}

# ---------------------------------------------------------------------------
# Rarity color map
# ---------------------------------------------------------------------------
const RARITY_COLORS: Dictionary = {
	Rarity.COMMON: Color("#835220"),
	Rarity.ODD:    Color("#7A7A7A"),
	Rarity.RARE:   Color("#A38A00"),
	Rarity.EXOTIC: Color("#631EA3"),
}

# ---------------------------------------------------------------------------
# Stat color map — the canonical per-stat colors (HP green, DMG red, SHD blue,
# SPD purple, SP gold) used by the board/preview stat readouts and the deck builder's
# stat-sort buttons so every surface that names a stat tints it identically.
# ---------------------------------------------------------------------------
const STAT_COLORS: Dictionary = {
	"hp":  Color("#22CC22"),
	"dmg": Color("#CC2222"),
	"shd": Color("#4488FF"),
	"spd": Color("#AA44FF"),
	"sp":  Color("#FFC23B"),
}

# ---------------------------------------------------------------------------
# Minion pillars — the three chassis lines every S25 guild is built from
# ---------------------------------------------------------------------------

## Each guild prints exactly three COMMON and three ODD minions, and they pair into three PILLARS:
## one COMMON body and its ODD counterpart. A deck's identity is which pillar it leans on, and the
## tier ladder teaches them in order. The shipped EXOTIC and TOURNAMENT archetypes each commit to
## one pure pillar at 10 COMMON + 10 ODD copies. Lower Campaign tiers normally introduce it as 10
## signature COMMON + 10 secondary COMMON (with measured early-ODD exceptions in the deck sync),
## then 10 signature COMMON + 5 secondary COMMON + 5 signature ODD, then the same pure 10/10
## signature pillar at Rare with a lower-power Icon/support package.
##
## Format: GuildFaction -> { pillar_name: [COMMON id, ODD id] }.
##
## Imperial, Mages and Shadow pair by subclass or element with no ambiguity. Bards and Trashfighters
## do not — every Trashfighter minion is subclass "Beast" — so their pairings are DESIGNER-SET
## (2026-08-22) rather than derived, and must not be "corrected" from the card data.
const MINION_PILLARS: Dictionary = {
	GuildFaction.IMPERIAL_LEGION: {
		"Merc":      [&"il_huntress", &"il_sellsword"],
		"Soldier":   [&"il_legion_recruit", &"il_royal_guard"],
		"Slayer":    [&"il_vampire_hunter", &"il_vampire_slayer"],
	},
	GuildFaction.MAGES_GUILD: {
		"Flame":     [&"mg_novice_flame_mage", &"mg_flame_elemental"],
		"Frost":     [&"mg_novice_frost_mage", &"mg_frost_elemental"],
		"Storm":     [&"mg_novice_storm_mage", &"mg_storm_elemental"],
	},
	GuildFaction.TRASHFIGHTERS: {
		"Herd":      [&"tf_deer_herd", &"tf_trashcat_litter"],
		"Vengeance": [&"tf_rotborn_possum", &"tf_mama_trash_cat"],
		"Bruiser":   [&"tf_scraphopper", &"tf_armored_wolf"],
	},
	GuildFaction.BARDS_COLLEGE: {
		"Fire":      [&"bc_firebreather", &"bc_firedancer"],
		"Acrobat":   [&"bc_jester", &"bc_flowdancer"],
		"Minstrel":  [&"bc_common_bard", &"bc_skydancer"],
	},
	GuildFaction.GOURMET_GUILD: {
		"Griller":   [&"gg_griller_apprentice", &"gg_pit_boss"],
		"Chef":      [&"gg_line_cook", &"gg_sous_chef"],
		"Forager":   [&"gg_gourmet_forager", &"gg_barkeep"],
	},
	GuildFaction.SHADOW_LEGION: {
		"Assassin":  [&"sl_minor_vampire", &"sl_shadow_assassin"],
		"Pirate":    [&"sl_pirate_grunt", &"sl_pirate_corsair"],
		"Undead":    [&"sl_skeleton_warrior", &"sl_giant_skeleton"],
	},
	# ── S26 (Vampirates) ────────────────────────────────────────────────────────────────────────
	# Same three-pillar shape as S25, with one deliberate difference: a pillar here may hold MORE
	# than one COMMON/ODD pair. The S26 wave authors exactly one pair per pillar, but Redfang,
	# Crescent and the Sirens already shipped fuller minion benches, and squeezing those into two
	# ids each would have meant deleting playable bodies to fit a table. Both readouts
	# (MinionPillarBars, DeckPillarStrip) iterate these arrays at any length, so the wider pillars
	# cost nothing — and the ORDER inside a pillar is rarity-descending-agnostic, since both widgets
	# sort by rarity themselves.
	GuildFaction.REDFANG_ARMADA: {
		"Bleeder":   [&"s26_ra_bloodletter", &"s26_ra_veinseeker"],
		"Blitzer":   [&"s26_ra_corsair_initiate", &"s26_ra_boarding_lancer",
			&"s26_ra_storm_raider", &"s26_ra_venom_blade"],
		"Parasite":  [&"s26_ra_night_raider", &"s26_ra_ironhull_sentinel",
			&"s26_ra_crimson_fang", &"s26_ra_war_priestess"],
	},
	GuildFaction.CRESCENT_ACADEMY: {
		"Offense":   [&"s26_ca_fire_scholar", &"s26_ca_frost_scholar", &"s26_ca_storm_scholar"],
		"Defense":   [&"s26_ca_heal_scholar", &"s26_ca_magic_scholar", &"s26_ca_physical_scholar"],
		"Control":   [&"s26_ca_poison_scholar", &"s26_ca_hex_scholar",
			&"s26_ca_sanguine_scholar", &"s26_ca_shred_scholar"],
	},
	GuildFaction.SCRAPHAULERS: {
		"Salvager":   [&"s26_sh_reef_comber", &"s26_sh_iron_dredger"],
		"Rustcutter": [&"s26_sh_bilge_rat", &"s26_sh_torch_cutter"],
		"Scrapper":   [&"s26_sh_barnacle_brawler", &"s26_sh_hull_stripper"],
	},
	GuildFaction.MOTLEY_FLOTILLA: {
		"Flamesurf":   [&"s26_mf_flame_dancer", &"s26_mf_cannon_loader"],
		"Entertainer": [&"s26_mf_blade_juggler", &"s26_mf_contortionist"],
		"Musician":    [&"s26_mf_fog_machinist", &"s26_mf_prop_master"],
	},
	GuildFaction.GILDED_GALLEY: {
		"Chef":       [&"s26_gg_sous_chef_carver", &"s26_gg_head_chef_render"],
		"Rum Runner": [&"s26_gg_rum_runner", &"s26_gg_brewmaster_cork"],
		"Baker":      [&"s26_gg_hardtack_baker", &"s26_gg_proofing_master"],
	},
	GuildFaction.PAINTED_SIRENS: {
		"Tidecaller":   [&"s26_ps_coralline_striker", &"s26_ps_tidecaller_lancer",
			&"s26_ps_luminous_medic", &"s26_ps_riptide_duelist"],
		"Colorshifter": [&"s26_ps_pearlshield_warden", &"s26_ps_abyssal_hexvoice",
			&"s26_ps_reefwall_guardian"],
		"Bloodfin":     [&"s26_ps_gloomreef_whisperer", &"s26_ps_venomtide_bloodfin"],
	},
	GuildFaction.BLACK_BANNER: {
		"Merc":      [&"s26_bb_sellsword", &"s26_bb_deserter"],
		"Sea Witch": [&"s26_bb_shadow_broker", &"s26_bb_hexblade"],
		"Pirate":    [&"s26_bb_cutpurse", &"s26_bb_contraband_runner"],
	},
}

# ---------------------------------------------------------------------------
# Guild color maps
# ---------------------------------------------------------------------------
const GUILD_COLORS: Dictionary = {
	GuildFaction.IMPERIAL_LEGION:  Color(0.184, 0.078, 0.086),
	GuildFaction.MAGES_GUILD:      Color(0.075, 0.098, 0.192),
	GuildFaction.TRASHFIGHTERS:    Color(0.075, 0.161, 0.086),
	GuildFaction.BARDS_COLLEGE:    Color(0.141, 0.078, 0.192),
	GuildFaction.GOURMET_GUILD:    Color(0.192, 0.141, 0.063),
	GuildFaction.SHADOW_LEGION:    Color(0.075, 0.078, 0.086),
	GuildFaction.REDFANG_ARMADA:     Color(0.137, 0.020, 0.020),
	GuildFaction.CRESCENT_ACADEMY: Color(0.039, 0.039, 0.141),
	GuildFaction.PAINTED_SIRENS:   Color(0.192, 0.078, 0.094),
	GuildFaction.MOTLEY_FLOTILLA:  Color(0.094, 0.020, 0.160),
	GuildFaction.SCRAPHAULERS:     Color(0.047, 0.141, 0.133),
	GuildFaction.GILDED_GALLEY:    Color(0.192, 0.165, 0.039),
	GuildFaction.BLACK_BANNER:     Color(0.055, 0.055, 0.055),
	# S27 guilds
	GuildFaction.CAMPBELLCORP:     Color(0.080, 0.000, 0.000),  # Very dark red (darker than Redfang Armada)
	GuildFaction.MARATECH:         Color(0.020, 0.060, 0.070),  # Very dark cyan
	GuildFaction.REGENSYS:         Color(0.030, 0.065, 0.020),  # Very dark forest green
	GuildFaction.NOURISHCO:        Color(0.140, 0.110, 0.000),  # Very dark sunflower
	GuildFaction.LYREWIRE:         Color(0.110, 0.000, 0.090),  # Very dark magenta
	GuildFaction.PRISMACARTA:      Color(0.060, 0.000, 0.090),  # Very dark purple
	GuildFaction.MERCNET:          Color(0.055, 0.055, 0.065),  # Very dark gunmetal
}

const GUILD_ALT_COLORS: Dictionary = {
	GuildFaction.IMPERIAL_LEGION:  Color(1.000, 0.400, 0.400),
	GuildFaction.MAGES_GUILD:      Color(0.400, 0.533, 1.000),
	GuildFaction.TRASHFIGHTERS:    Color(0.400, 0.867, 0.400),
	GuildFaction.BARDS_COLLEGE:    Color(0.733, 0.400, 1.000),
	GuildFaction.GOURMET_GUILD:    Color(1.000, 0.733, 0.267),
	GuildFaction.SHADOW_LEGION:    Color(0.733, 0.733, 0.733),
	# S26 accent colors — used as card border color for contrast against fill backgrounds
	GuildFaction.REDFANG_ARMADA:     Color(0.000, 0.000, 0.000),  # Black
	GuildFaction.CRESCENT_ACADEMY: Color(0.710, 0.651, 0.259),  # Brass
	GuildFaction.SCRAPHAULERS:     Color(0.439, 0.259, 0.078),  # Coffee Brown
	GuildFaction.GILDED_GALLEY:    Color(0.400, 1.000, 0.000),  # Lime Green
	GuildFaction.MOTLEY_FLOTILLA:  Color(1.000, 0.843, 0.000),  # Gold
	GuildFaction.PAINTED_SIRENS:   Color(0.961, 0.941, 0.910),  # Pearl White
	GuildFaction.BLACK_BANNER:     Color(0.910, 0.863, 0.784),  # Bone White
	# S27 accent colors
	GuildFaction.CAMPBELLCORP:     Color(0.420, 0.420, 0.420),  # Dark Grey
	GuildFaction.MARATECH:         Color(0.000, 1.000, 1.000),  # Neon Cyan
	GuildFaction.REGENSYS:         Color(0.439, 0.259, 0.078),  # Coffee Brown
	GuildFaction.NOURISHCO:        Color(0.529, 0.808, 0.980),  # Sky Blue
	GuildFaction.LYREWIRE:         Color(0.100, 0.500, 1.000),  # Neon Blue
	GuildFaction.PRISMACARTA:      Color(0.900, 0.100, 0.100),  # Red
	GuildFaction.MERCNET:          Color(0.050, 0.050, 0.050),  # Black
}

const GUILD_FILL_COLORS: Dictionary = {
	GuildFaction.IMPERIAL_LEGION:  Color(0.800, 0.133, 0.133),
	GuildFaction.MAGES_GUILD:      Color(0.133, 0.267, 0.800),
	GuildFaction.TRASHFIGHTERS:    Color(0.133, 0.667, 0.133),
	GuildFaction.BARDS_COLLEGE:    Color(0.533, 0.133, 0.800),
	GuildFaction.GOURMET_GUILD:    Color(0.867, 0.533, 0.000),
	GuildFaction.SHADOW_LEGION:    Color(0.133, 0.133, 0.133),
	GuildFaction.REDFANG_ARMADA:     Color(0.545, 0.000, 0.000),
	GuildFaction.CRESCENT_ACADEMY: Color(0.098, 0.098, 0.439),
	GuildFaction.PAINTED_SIRENS:   Color(1.000, 0.294, 0.490),  # Bright pink (was coral)
	GuildFaction.MOTLEY_FLOTILLA:  Color(0.267, 0.020, 0.533),
	GuildFaction.SCRAPHAULERS:     Color(0.067, 0.600, 0.580),
	GuildFaction.GILDED_GALLEY:    Color(0.800, 0.667, 0.000),
	GuildFaction.BLACK_BANNER:     Color(0.200, 0.200, 0.200),
	# S27 fill colors
	GuildFaction.CAMPBELLCORP:     Color(0.380, 0.000, 0.000),  # Darker red than Redfang Armada
	GuildFaction.MARATECH:         Color(0.000, 0.500, 0.520),  # Darker cyan
	GuildFaction.REGENSYS:         Color(0.100, 0.270, 0.060),  # Dark forest green
	GuildFaction.NOURISHCO:        Color(1.000, 0.780, 0.000),  # Sunflower yellow
	GuildFaction.LYREWIRE:         Color(0.900, 0.000, 0.650),  # Neon magenta
	GuildFaction.PRISMACARTA:      Color(0.502, 0.000, 0.502),  # Royal purple
	GuildFaction.MERCNET:          Color(0.267, 0.306, 0.325),  # Gunmetal gray
}

const GUILD_DISPLAY_NAMES: Dictionary = {
	GuildFaction.IMPERIAL_LEGION:  "Imperial Legion",
	GuildFaction.MAGES_GUILD:      "Mages Guild",
	GuildFaction.TRASHFIGHTERS:    "Trashfighters",
	GuildFaction.BARDS_COLLEGE:    "Bards College",
	GuildFaction.GOURMET_GUILD:    "Gourmet Guild",
	GuildFaction.SHADOW_LEGION:    "Shadow Legion",
	GuildFaction.REDFANG_ARMADA:     "Redfang Armada",
	GuildFaction.CRESCENT_ACADEMY: "Crescent Academy",
	GuildFaction.PAINTED_SIRENS:   "Painted Sirens",
	GuildFaction.MOTLEY_FLOTILLA:  "Motley Flotilla",
	GuildFaction.SCRAPHAULERS:     "ScrapHaulers",
	GuildFaction.GILDED_GALLEY:    "Gilded Galley",
	GuildFaction.BLACK_BANNER:     "Black Banner",
	# S27 guilds
	GuildFaction.CAMPBELLCORP:     "CampbellCorp",
	GuildFaction.MARATECH:         "MaraTech",
	GuildFaction.REGENSYS:         "RegenSys",
	GuildFaction.NOURISHCO:        "NourishCo",
	GuildFaction.LYREWIRE:         "LyreWire Media",
	GuildFaction.PRISMACARTA:      "PrismaCarta",
	GuildFaction.MERCNET:          "MercNet",
}

# ---------------------------------------------------------------------------
# Guild → Season mapping (used by card editor for auto-season detection)
# ---------------------------------------------------------------------------
const GUILD_SEASON_MAP: Dictionary = {
	GuildFaction.IMPERIAL_LEGION:  Season.S25,
	GuildFaction.MAGES_GUILD:      Season.S25,
	GuildFaction.TRASHFIGHTERS:    Season.S25,
	GuildFaction.BARDS_COLLEGE:    Season.S25,
	GuildFaction.GOURMET_GUILD:    Season.S25,
	GuildFaction.SHADOW_LEGION:    Season.S25,
	GuildFaction.REDFANG_ARMADA:     Season.S26,
	GuildFaction.CRESCENT_ACADEMY: Season.S26,
	GuildFaction.PAINTED_SIRENS:   Season.S26,
	GuildFaction.MOTLEY_FLOTILLA:  Season.S26,
	GuildFaction.SCRAPHAULERS:     Season.S26,
	GuildFaction.GILDED_GALLEY:    Season.S26,
	GuildFaction.BLACK_BANNER:     Season.S26,
	# S27 guilds
	GuildFaction.CAMPBELLCORP:     Season.S27,
	GuildFaction.MARATECH:         Season.S27,
	GuildFaction.REGENSYS:         Season.S27,
	GuildFaction.NOURISHCO:        Season.S27,
	GuildFaction.LYREWIRE:         Season.S27,
	GuildFaction.PRISMACARTA:      Season.S27,
	GuildFaction.MERCNET:          Season.S27,
}

# ---------------------------------------------------------------------------
# Guild load / display order — the canonical order guilds appear in the deck
# builder. Grouped by season (S25 → S26 → S27) and hand-ordered within each
# season (NOT the same as enum order for S26/S27). Drives two things so they
# can never drift apart:
#   1. The order cards stream into the card-browser grid during lazy loading.
#   2. The order of the per-season guild filter buttons.
# Factions absent here (e.g. mods) sort last.
# ---------------------------------------------------------------------------
const GUILD_LOAD_ORDER: Array[GuildFaction] = [
	# S25
	GuildFaction.IMPERIAL_LEGION,
	GuildFaction.MAGES_GUILD,
	GuildFaction.TRASHFIGHTERS,
	GuildFaction.BARDS_COLLEGE,
	GuildFaction.GOURMET_GUILD,
	GuildFaction.SHADOW_LEGION,
	# S26
	GuildFaction.REDFANG_ARMADA,
	GuildFaction.CRESCENT_ACADEMY,
	GuildFaction.SCRAPHAULERS,
	GuildFaction.MOTLEY_FLOTILLA,
	GuildFaction.GILDED_GALLEY,
	GuildFaction.PAINTED_SIRENS,
	GuildFaction.BLACK_BANNER,
	# S27
	GuildFaction.CAMPBELLCORP,
	GuildFaction.MARATECH,
	GuildFaction.REGENSYS,
	GuildFaction.LYREWIRE,
	GuildFaction.NOURISHCO,
	GuildFaction.PRISMACARTA,
	GuildFaction.MERCNET,
]

# ---------------------------------------------------------------------------
# Element color map
# ---------------------------------------------------------------------------
const ELEMENT_COLORS: Dictionary = {
	ElementType.FIRE:     Color(1.0, 0.3, 0.0),
	ElementType.STORM:    Color(1.0, 0.9, 0.2),
	ElementType.FROST:    Color(0.5, 0.9, 1.0),
	ElementType.POISON:   Color(0.0, 0.0, 0.0),
	ElementType.MAGIC:    Color(0.533, 0.133, 0.800),
	ElementType.PHYSICAL: Color(0.58, 0.48, 0.40),
	ElementType.HEAL:     Color(0.3, 0.9, 0.3),
	ElementType.SANGUINE: Color(0.5, 0.0, 0.1),
	ElementType.HEX:      Color(0.2, 0.1, 0.9),
	ElementType.SHRED:    Color("#555555"),
}
