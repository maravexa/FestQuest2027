## tcg_constants.gd — TCG-specific enums and gameplay constants.
## Imported by the Constants facade autoload. Never import this directly;
## access everything through the Constants autoload.
extends RefCounted

## Element ids only — the ELEMENT PROC STANDARD below needs them and this file predates any
## dependency on core_enums. core_enums imports nothing, so this cannot cycle.
const _Core = preload("res://autoloads/constants/core_enums.gd")

# ---------------------------------------------------------------------------
# ELEMENT PROC STANDARD (0.5)
#
# How often an attack that carries a status element also APPLIES that element's stack. Before 0.5
# every card authored its own `elemental_chance` by hand, and the result was noise: across the
# shipped corpus the same tier held 0%, 33%, 50% and 100% cards with no rule behind the split, and
# most defense abilities had simply never had a number typed into them at all.
#
# The standard replaces the authored number with one derived from WHAT THE CARD IS:
#
#   | card                  | procs its element        |
#   |-----------------------|--------------------------|
#   | COMMON Minion         | 50%                      |
#   | ODD (or better) Minion| 100%                     |
#   | ICON (any rarity)     | 100%, +50% to DOUBLE it  |
#
# An Icon therefore always lands at least one pip and lands two half the time — the rarity ladder
# reads as "more reliable, then more of it" rather than as an arbitrary percentage per card.
#
# It is resolved in ENGINE, not baked into the .tres files, in TCGCardInstance.get_active_proc().
# That is the whole point: every existing card, every S26 and S27 card still to be authored, and
# every modded card inherits the rule for free, and no card can drift off it. New content sets
# `element` and leaves `elemental_chance` alone.
#
# Two deliberate exemptions, both because the field means something else there:
#   • STUN abilities (PROC_STANDARD_EXEMPT_KEYWORDS) — a stun is not a status pip and is rolled by
#     its own get_stun_pct(); standardizing these would silently re-tune every stunner.
#   • GEAR — a weapon's authored chance is its own (Resonance Grenade's guaranteed storm), and
#     get_active_proc() takes the MAX of creature and weapon, so gear can still only ever help.
# MAGIC, PHYSICAL and HEAL are absent from PROC_STANDARD_ELEMENTS because they apply no stack.
# ---------------------------------------------------------------------------

## The elements whose on-hit stack proc the standard governs.
const PROC_STANDARD_ELEMENTS: Array[int] = [
	_Core.ElementType.FIRE, _Core.ElementType.STORM, _Core.ElementType.FROST,
	_Core.ElementType.POISON, _Core.ElementType.SANGUINE, _Core.ElementType.HEX,
	_Core.ElementType.SHRED,
]

## Ability keywords the standard leaves alone, keeping their authored `elemental_chance`.
const PROC_STANDARD_EXEMPT_KEYWORDS: Array[StringName] = [&"STUN"]

const PROC_CHANCE_MINION_COMMON: int = 50
const PROC_CHANCE_MINION_ODD: int = 100
const PROC_CHANCE_ICON: int = 100
## Chance an ICON's landed proc applies TWICE the pips. Stacks multiplicatively with DOUBLE_ABILITY,
## which doubles pips by its own separate roll.
const PROC_DOUBLE_CHANCE_ICON: int = 50

## True when the standard governs this ability's proc, i.e. it carries a status element and is not
## one of the exempt keywords. Takes raw fields rather than a CardAbility so this file stays free of
## class_name references (an autoload domain file compiles before the global class list is applied).
static func element_proc_is_standardized(element: int, keyword: StringName) -> bool:
	return element in PROC_STANDARD_ELEMENTS and not (keyword in PROC_STANDARD_EXEMPT_KEYWORDS)

## The standardized proc chance (0-100) for a creature of this class and rarity.
## GEAR and SPECIAL are not creatures and return -1, meaning "not governed — use the authored value".
static func element_proc_chance_pct(card_class: int, rarity: int) -> int:
	match card_class:
		CardClass.ICON:
			return PROC_CHANCE_ICON
		CardClass.MINION:
			return PROC_CHANCE_MINION_COMMON if rarity == _Core.Rarity.COMMON else PROC_CHANCE_MINION_ODD
		_:
			return -1

## Chance (0-100) that a landed proc applies double pips. Icons only; 0 for everything else.
static func element_proc_double_pct(card_class: int) -> int:
	return PROC_DOUBLE_CHANCE_ICON if card_class == CardClass.ICON else 0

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
	SLEEPING = 1,  # SPAWNING: played this turn, face-up, cannot act. ICONS are also out of the ENEMY's reach while spawning (their own side can still gear/heal them); MINIONS stay targetable, so a fresh front-rank body is still a shield — see TCGCardInstance.is_spawn_protected().
	AWAKE    = 2,  # Fully active; can target and be targeted.
}

enum BoardRow {
	FRONT = 0,
	BACK  = 1,
}

enum TurnPhase {
	DRAW   = 0,
	PLAY   = 1,
	COMBAT = 2,  # COMPAT ONLY — never entered. The 0.5 one-phase turn is DRAW → PLAY → END, with combat resolved INSIDE the play phase (TCGMatchManager writes only the other three). Kept so saved matches and replays recorded against the old four-phase turn keep their stored value meanings.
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
## Base income added to each side's persistent spawn-point bank at the start of its turn. Unspent
## points never expire. Lowered 4 -> 3 for the banked-economy experiment: a side can no longer flood
## four fresh points every turn, but can deliberately save several turns for a recovery sequence.
const SPAWN_POINTS_PER_TURN: int = 3
## Legacy/default fallback for systems operating without a match. Live limits and draw behavior are
## owned by TCGMatchRules; the core preset currently uses this seven-card cap and a fixed one-card
## draw. Keeping the constant lets deck-analysis and editor surfaces describe the standard format.
const MAX_HAND_SIZE: int         = 7
## Charged ONCE per DRAW phase that could not refill the hand, not once per missing card — the
## penalty is a flat clock on an exhausted deck, so it cannot spike with how empty the hand happens
## to be that turn. At PLAYER_MAX_HP 100 an exhausted deck kills in 10 turns.
const DECKOUT_DAMAGE: int        = 10

# ---------------------------------------------------------------------------
# Spawn costs
# ---------------------------------------------------------------------------
## Every card played in the PLAY phase spends from the same SPAWN_POINTS_PER_TURN pool. Bodies
## (Icons/Minions) are the expensive tier; support cards are cheap but no longer free, so stacking
## premium gear or casting a big Special competes with landing a body that turn.
##
##            Common  Odd  Rare/Exotic
##   Icon        3     3        3        (flat — an Icon is a whole turn regardless of rarity)
##   Minion      1     2        2
##   Gear        0     1        1        (Common gear is the potion tier — see below)
##   Special     1     1        1        (flat — every Special is worth a point)
##
## SUPPORT IS FLAT AT ONE POINT. Gear and Specials used to sit on separate rarity ladders that left
## Common/Odd Specials free; a free Special is a free tempo swing on a class whose whole gameplan is
## the effect, so the ladder is collapsed. The single exception is COMMON GEAR — the potion tier —
## which stays free so topping a creature up never competes with landing a body.
##
## Rare and Exotic always share a rung: Exotic is a rarity of acquisition, not of tempo.
const SPAWN_COST_ICON: int         = 3
const SPAWN_COST_MINION_ODD: int   = 2
const SPAWN_COST_MINION_COMMON: int = 1

## Gear ladder, by CoreEnums.Rarity. Common (the potions) is free; everything above it costs a point.
##
## Note this is a RARITY rule, not a subclass one: the two Common WEAPONS ride the same free rung as
## the eight Common potions, and the five potions printed at Odd/Rare/Exotic pay a point like any
## other gear of their rarity. Rarity is the ladder every other class is priced on, so gear uses it
## too rather than introducing a second, subclass-shaped pricing axis.
const SPAWN_COST_GEAR_COMMON: int = 0
const SPAWN_COST_GEAR_ODD: int    = 1
const SPAWN_COST_GEAR_RARE: int   = 1

## Special ladder, by CoreEnums.Rarity — flat. Every Special costs exactly one point at every rarity;
## the three constants are kept (rather than collapsed to one) so the ladder stays the shape every
## other class is priced on and a future tier split needs no new plumbing.
const SPAWN_COST_SPECIAL_COMMON: int = 1
const SPAWN_COST_SPECIAL_ODD: int    = 1
const SPAWN_COST_SPECIAL_RARE: int   = 1

## SP_DRAIN — spawn points knocked OFF THE OPPONENT's refresh, per live enemy carrier holding the
## keyword in its active stance. The exact mirror of SP_GAIN below: SP_GAIN adds to your own pool,
## SP_DRAIN shrinks the other side's.
const DESPAWN_SP_PENALTY: int = 1

## DEPRECATED — no longer read by anything. Resurrection is priced by TCGDeckMetrics.resurrect_cost,
## which now charges a body's SPAWN COST MINUS ONE (Common free, Odd 1, Icon 2) instead of a flat
## above-spawn price for Icons. Kept only so a save or mod referencing the name still resolves.
const RESURRECT_COST_ICON: int = 4

# ---------------------------------------------------------------------------
# Shop unlocks
# ---------------------------------------------------------------------------
## Doubloons (copper) to buy an Exotic Icon's SHOP UNLOCK — the right to buy that card at its normal
## price, not a copy of it. Deliberately far above the ~777 the card itself then costs: winning one
## in the slot machine is still the cheap route, and this is the guaranteed-but-expensive
## alternative for a player the drops have not favoured. Recorded per card by
## StatsMgr.mark_card_unlock_purchased.
const EXOTIC_ICON_UNLOCK_COST: int = 2000

# ---------------------------------------------------------------------------
# Consumables (potions)
# ---------------------------------------------------------------------------
## Rounds an equipped potion lasts before it expires and is discarded.
## Counted in card-facing turns (rounds), NOT the doubled game-turns that
## TCGCardInstance.apply_buff uses: potions tick once per round at their holder's upkeep,
## alongside element-stack decay, so a potion equipped on turn N is still active on the
## holder's turn N+1 and gone before turn N+2.
const POTION_DURATION_TURNS: int = 2

# ---------------------------------------------------------------------------
# Summoning sickness duration (turns until AWAKE)
# ---------------------------------------------------------------------------
## Icons and Minions share the SAME one-turn sickness: Sleeping → Awake, one draw phase.
## Icons used to sit out two turns (Portal → Sleeping → Awake); at 3 spawn points that made
## them far too slow to ever contest a board the opponent already held. They still pay the
## higher spawn cost and still can't be sniped while asleep (see TCGCardInstance.is_untargetable),
## but they come online on the same schedule as a minion. HASTE skips the sickness entirely.
## A value of 2 or more still resolves to the face-down PORTAL state, so the state remains
## available to effects and the sandbox tools.
const SUMMON_SICKNESS: Dictionary = {
	CardClass.ICON:   1,  # Sleeping → Awake (1 draw phase)
	CardClass.MINION: 1,  # Sleeping → Awake (1 draw phase)
}

# ---------------------------------------------------------------------------
# Deck building rules
#
# "copy_multiplier" scales every per-card and per-Icon cap for the mode. DeckXL
# is therefore a true doubling: any two legal Standard decks can be combined
# without a copy-count violation. "copy_multiplier_by_size" is the RAINBOW
# variant of the same dial: a 40-card rainbow deck plays at Standard caps, an
# 80-card one at XL caps.
#
# XL does NOT cap guilds below RAINBOW's six. A rainbow build is one of DeckXL's five deck styles
# (PILLARMAX / MONO-DUO / MONO-TRIO / DUO / RAINBOW), so an XL deck spanning every guild is legal
# XL — capping XL at two guilds would have made the mode's own top tier unbuildable. RAINBOW stays
# a separate mode because it is the one that also legalises a 40-card cross-guild deck.
# ---------------------------------------------------------------------------
const DECK_RULES: Dictionary = {
	DeckMode.STANDARD: { "size": 40, "max_guilds": 1 },
	DeckMode.XL:       { "size": 80, "max_guilds": 6, "copy_multiplier": 2 },
	DeckMode.RAINBOW:  { "size_options": [40, 80], "max_guilds": 6, "copy_multiplier_by_size": { 40: 1, 80: 2 } },
	DeckMode.TEST:     { "size": 10, "max_guilds": 6 },
}

# ---------------------------------------------------------------------------
# Combat tuning — single source of truth for the TCG combat pipeline's damage
# and heal multipliers, proc chances, and element tick values. Consumed by
# TCGMatchManager, TCGCardInstance.resolve_incoming_damage, EffectElements,
# and SpecialResolver. Balance here, never inline.
# Damage reductions keep step-wise int-truncation semantics: int(x * MULT).
# ---------------------------------------------------------------------------
## HEAL element vs undead — reversed-heal damage multiplier (applied with ceil).
const HEAL_VS_UNDEAD_MULT: float = 1.5
## DOUBLE_HEALING — heal amount multiplier (also doubles the reversed-heal base vs undead).
const CHEF_MASTERY_HEAL_MULT: int = 2
## Shared falloff for radial SPECIAL-card effects outside their full-damage core.
const SPLASH_FRACTION: float = 0.5
## DODGE — the hard ceiling on a creature's TOTAL dodge chance (percentage 0–100), after every
## printed ability, every DODGE-granting gear and every temporary buff have been summed.
## DODGE is fully additive (see TCGCardInstance.get_dodge_chance) and the pool now carries enough
## sources — Ring of Shadows, Shadow Cloak, Vanish, Fog of War — that a stacked creature could
## reach 100% and become literally unhittable. 80 keeps the archetype's ceiling short of that:
## an all-in dodge build still eats roughly one swing in five.
const MAX_DODGE_CHANCE_PCT: int = 80
## STEAL_GEAR specials — steal chance for the 1st/2nd/3rd equipped gear. The DISABLE_GEAR special
## ("Scrap the Rig") rides this same ladder: destroying a piece is priced identically to taking it,
## since the victim loses it either way and only the destination differs.
const GEAR_STEAL_CHANCES: Array[float] = [1.0, 0.5, 0.1]
## ---------------------------------------------------------------------------
## Element ticks
##
## THE TICKING ELEMENTS SCALE WITH THEIR STACK COUNT. A tick deals
## `ceil(stacks * <ELEMENT>_TICK_DAMAGE)`, and then exactly one stack decays.
##
## They used to deal a FLAT 1 per tick regardless of the stack, with the count acting purely as a
## countdown of remaining turns. That made the damage elements the odd ones out: HEX, SHRED and
## FROST have always scaled with the stack (they are read per-stack in the get_effective_* getters),
## so stacking them is worth doing while stacking burn was worth nothing — five burn pips and one
## burn pip dealt the same damage on the turn you applied them, and against any shield at all the
## single point was absorbed and vanished. Scaling puts every element on the same rule.
## ---------------------------------------------------------------------------
## EVERY TICKING ELEMENT IS ONE POINT PER STACK. A pip is a pip: five burn pips deal five.
##
## HISTORY — this was tried before and reverted, so the revert is worth stating plainly rather than
## rediscovering. On the OLD pre-0.5 ruleset (docs/S25_EXOTIC_BALANCE_AUDIT.md §29, rounds 20-22) a
## full point per stack widened the guild band 16.5 -> 25.5 and the deck spread 21.3 -> 33.9: shield
## decks collapsed (Legion Bulwark 36.4) while resistance decks soared (Gourmet +6.0). Fire and Storm
## were then dropped to half a point because they ALSO carried a pool DAMAGE affinity and so
## compounded twice. Those affinities are gone entirely now — each element states its pool by
## SUPPRESSING it (storm blocks shield recharge, fire blocks healing), not by hitting it harder — so
## there is nothing left for the per-stack price to compound with.
##
## That measurement was taken against a ruleset the 0.5 reset has since replaced wholesale — one-phase
## turns, 4 spawn points, flat support costs, refill-to-7 hands. The half-point price is being retired
## on the grounds that "a pip is worth a point" is the readable rule and the old number no longer
## describes this game. It stays retired only if the sweep agrees; see docs/0.5_BALANCE_AUDIT.md.
##
## The float type is KEPT even though all three values are now whole: the per-stack price is a tuning
## lever that has already been fractional once and may be again, and ceil() at the point of use
## depends on it.
##
## They are ceil()ed at the point of use, never floored: floor would make a single pip deal ZERO,
## which would make a lone elemental proc completely wasted.
## ---------------------------------------------------------------------------
## STORM — per-stack tick, absorbed by the shield like any other damage. Storm is the shield
## depleter and flame the health burner, but neither says so with a DAMAGE multiplier any more:
## each says it by SUPPRESSING the pool it owns (TCGCardInstance.projected_shield for storm,
## heal_suppression_remaining for fire). It used to flip a coin each tick between TRUE damage
## (bypassing shields, poison-style) and normal damage, which left it a hybrid of FIRE and POISON
## with no job of its own. (FROST is a passive -1 speed/stack debuff with no tick — see
## get_effective_speed.)
const STORM_TICK_DAMAGE: float = 1.0
## FIRE — burn tick damage per stack per END phase (HIGH_HEAT halves it again, floored — see EffectElements).
const BURN_TICK_DAMAGE: float = 1.0
## POISON — true-damage tick per stack per END phase (ROTBORN transmutes the tick into healing).
const POISON_TICK_DAMAGE: float = 1.0
## FROST — one pip has this chance to freeze its carrier for the upcoming turn. Two or more
## pips freeze unconditionally; the stack then decays normally after the upkeep roll.
const FROST_ONE_PIP_FREEZE_CHANCE: float = 0.5
const FROST_GUARANTEED_FREEZE_PIPS: int = 2

## ---------------------------------------------------------------------------
## Multi-attack proc scaling
##
## A creature takes one combat sub-turn per point of effective SPEED, and EVERY swing rolls its
## elemental proc independently — so a 3-speed body accrues three times the stacks of a 1-speed body
## from the identical printed chance. Once element ticks began SCALING with the stack (see above),
## that stopped being a linear advantage and became a compounding one: more swings means more stacks,
## and each stack now deals more damage every turn it survives.
##
## Measured in docs/S25_EXOTIC_BALANCE_AUDIT.md §30: the decks that gained most from scaled ticks are
## the repeat-attackers (Feral Pack +14.9, Trashfighters Fury +10.0), while the guilds whose damage
## comes from Specials rather than from swinging LOST ground — Mages Guild went down when fire and
## storm got stronger.
##
## So a creature that attacks more than once has its proc chance multiplied by
## MULTI_ATTACK_PROC_MULT. It still procs more often per TURN than a single-attacker; it just no
## longer scales one-for-one with its swing count. Single-attack creatures are untouched, which
## leaves their proc chance relatively higher — the point of the change.
##
## NOTE this does NOT cover BURN_ON_HIT, which applies its stack unconditionally rather than on a
## roll. That keyword is a second, smaller compounding vector; making it probabilistic would change
## what the keyword IS, so it is left alone deliberately rather than by oversight.
##
## Rounded UP, so halving never deletes a small printed chance outright.
const MULTI_ATTACK_PROC_MULT: float = 0.5
## Attacks per turn at or below which a creature keeps its full printed proc chance.
const MULTI_ATTACK_PROC_THRESHOLD: int = 1

## Legacy/default fallbacks. Live match values come from TCGMatchRules.
const TCG_OPENING_HAND_SIZE: int = MAX_HAND_SIZE
## Maximum turns before the match is force-ended.
const TCG_MAX_TURNS: int = 50

# ---------------------------------------------------------------------------
# Keyword Registry — the single source of truth for every keyword the game knows.
#
# Each entry is { id, status?, family, param, grantable, rule }. Everything the rest of the game
# knows about a keyword is DERIVED from this list, so it cannot drift:
#   KEYWORDS / ALL_KEYWORDS          — the authorable ids / every id (editors, mod validation)
#   keywords_in_families()           — the deck-metric buckets (TCGDeckMetrics)
#   keyword_param()                  — which ids take a keyword_value, and in what unit (the card
#                                      editor's parameter row, AbilityText's phrasing)
#   keyword_rule()                   — the one-line rule the AI_LOGIC master list prints
#                                      (tools/print_keyword_registry.gd)
# Use the helpers (is_keyword_known / is_keyword_authorable / keyword_status / canonical_keyword)
# rather than testing membership directly — they also resolve the retired ids in KEYWORD_ALIASES.
#
# status:     AUTHORABLE (default) — shipped on cards and offered in the authoring dropdowns.
#             CODE_ONLY            — honoured by the engine but not hand-authored. Valid for mods.
# family:     the MECHANICAL family (one of KEYWORD_FAMILIES) — mitigation, targeting, support,
#             offense, trigger, sustain, scaling, aura, gear, economy, action, tempo, attack type.
#             This replaced the old guild `group`, which had drifted from the carriers.
# param:      &"pct" (keyword_value is a 0-100 percentage), &"count" (a whole number of turns /
#             HP / tokens / stat points) or &"none" (the keyword takes no argument).
# default:    the value an unset keyword_value resolves to. Omit only when that default is zero.
# param_label: optional concise Card Editor label for counts whose unit is more useful than the id.
# grantable:  true when an aura or a run-time grant can carry the keyword by id alone — every
#             parameterless keyword. A parameterised one travels only with its granting ABILITY
#             (see TCGCardInstance._cached_aura_abilities).
# rule:       the mechanic in one sentence, as the engine actually resolves it.
#
# Naming grammar (docs/ICONS_AND_MINIONS.md → "Keyword Reference"): the id names the ENGINE
# MANIPULATION; flavour lives in ability_name. <EFFECT>_ON_HIT / _ON_KILL / _ON_DMG / _ON_DEATH
# for triggers, <EFFECT>_MELEE for melee-attacker reactions, RESIST_<SCOPE> and <ELEMENT>_IMMUNE
# for mitigation, AURA-style <STAT>_PER_<THING> for board scaling, <VERB>_GEAR for gear economy.
# Add a keyword only WITH the card that carries it: the 2026-06 audit deleted 40 stubs that were
# registered ahead of any card, and the 2026-09 audit removed twelve more with no carrier.
#
# Retired ids are NOT registry entries: they live in KEYWORD_ALIASES and are mapped to their
# replacement at the read boundary (CardDefinition.canonicalize_keywords), so no combat read ever
# tests two spellings of one keyword. The editor dropdowns rebuild from the derived arrays every
# session and store the id, not the index, so entries may be removed or reordered freely.
# ---------------------------------------------------------------------------
const KEYWORD_REGISTRY: Array[Dictionary] = [
	# Spec keywords
	{"id": &"LOOT", "family": &"GEAR", "param": &"pct", "default": 50, "grantable": false,
		"rule": "On a kill, keyword_value% chance (default 50) per equipped piece to take the victim's gear into hand."},
	{"id": &"UNTARGETABLE_UNTIL_LAST", "family": &"MITIGATION", "param": &"none", "grantable": true,
		"rule": "Cannot be targeted or damaged while any other friendly creature is on the board."},
	{"id": &"DIRECT", "family": &"OFFENSE", "param": &"none", "grantable": true,
		"rule": "May attack any enemy creature, bypassing the front rank (TAUNT still binds)."},
	{"id": &"BURN_ON_HIT", "family": &"OFFENSE", "param": &"pct", "default": 100, "grantable": false,
		"rule": "keyword_value% chance (default 100) each hit adds 1 FIRE pip."},
	{"id": &"DODGE", "family": &"MITIGATION", "param": &"pct", "grantable": false,
		"rule": "keyword_value% chance an incoming attack misses entirely."},
	{"id": &"TAUNT", "family": &"TARGETING", "param": &"none", "grantable": true,
		"rule": "Enemies must attack the carrier before any other creature."},
	# TAUNT_ON_HIT — TAUNT's per-victim twin: instead of screening the whole board, the carrier locks
	# the ONE creature it last landed a hit on into attacking it back. Split out of TAUNT because
	# the two designs shipped on the same keyword, so the Flowdancers' "target is taunted on
	# successful attacks" resolved as "every enemy must attack this Flowdancer, hit or not".
	{"id": &"TAUNT_ON_HIT", "family": &"TARGETING", "param": &"none", "grantable": true,
		"rule": "The enemy this creature last hit may only attack this creature back."},
	{"id": &"MOMENTUM", "family": &"OFFENSE", "param": &"none", "grantable": true,
		"rule": "Overkill damage from a kill chains into the next creature along the row."},
	# UNTARGETABLE — while live, nothing may target the carrier AND it cannot attack (the two halves
	# of one contract: nothing untouchable gets to swing from behind its cover). Stance-gated by
	# the slot it is printed on, so Scraphopper's defense-slot Burrow hides it only while braced.
	# BURROW was the Trashfighter spelling of exactly this and was folded in (2026-09 audit).
	{"id": &"UNTARGETABLE", "family": &"TARGETING", "param": &"none", "grantable": true,
		"rule": "While live, nothing may target the carrier and it cannot attack (stance-gated by its slot)."},
	{"id": &"RESIST_BEAST", "family": &"MITIGATION", "param": &"pct", "grantable": false,
		"rule": "Takes keyword_value% less damage from Beast-subclass creature attacks."},
	# SP_GAIN remains registered for legacy saves/mods. Shipped Recruit cards now use the two narrow
	# price-aura entries below instead of paying generic income.
	{"id": &"SP_GAIN", "family": &"ECONOMY", "param": &"count", "default": 1, "grantable": false,
		"rule": "Its side refreshes +keyword_value spawn points (default 1) per turn per carrier."},
	# A turn-start pricing aura. The registry carries its card-class scope so the evaluator stays
	# generic: future class discounts add a carried registry entry instead of another pricing path.
	{"id": &"SP_COST_REDUCTION_GEAR", "family": &"ECONOMY", "param": &"count", "default": 1, "grantable": false,
		"card_class": CardClass.GEAR,
		"rule": "At the start of its side's turn, reduce Gear costs by keyword_value SP for that turn."},
	# Recruit a narrow body type rather than handing its discount to every Minion in hand. The
	# registry carries every scope predicate so the live price path stays card-id agnostic.
	{"id": &"RECRUIT_IMPERIAL", "family": &"ECONOMY", "param": &"count", "default": 1, "grantable": false,
		"card_class": CardClass.MINION, "faction": _Core.GuildFaction.IMPERIAL_LEGION,
		"scope_label": "Imperial Legion Minion",
		"rule": "At the start of its side's turn, reduce Imperial Legion Minion costs by keyword_value SP for that turn."},
	{"id": &"RECRUIT_SKELETON", "family": &"ECONOMY", "param": &"count", "default": 1, "grantable": false,
		"card_class": CardClass.MINION, "subclass": "Skeleton",
		"scope_label": "Skeleton Minion",
		"rule": "At the start of its side's turn, reduce Skeleton Minion costs by keyword_value SP for that turn."},
	# Imperial Legion
	{"id": &"COMPANION", "family": &"AURA", "param": &"count", "default": 3,
		"param_label": "DMG with partner", "grantable": false,
		"rule": "+keyword_value damage (default 3) while a named partner (companion_partner_ids) is on the board."},
	{"id": &"FORMATION", "family": &"AURA", "param": &"count", "default": 1,
		"param_label": "SHD per adjacent ally", "grantable": false,
		"rule": "+keyword_value shield (default 1) per adjacent friendly creature (max two creatures)."},
	{"id": &"BOUNTY_HUNTER", "family": &"OFFENSE", "param": &"count", "default": 1, "grantable": false,
		"rule": "Deals +keyword_value damage (default 1) to Icons."},
	{"id": &"LAUNCHER", "family": &"OFFENSE", "param": &"count", "default": 2,
		"param_label": "Turns lost after launch", "grantable": false,
		"rule": "May fire a friendly creature as a projectile, adding its HP as damage; loses keyword_value turns (default 2), and the projectile dies unless LAUNCHABLE."},
	{"id": &"LAUNCHABLE", "family": &"OFFENSE", "param": &"none", "grantable": true,
		"rule": "Survives being fired by a LAUNCHER."},
	# RECOIL — the carrier stuns ITSELF for one turn after it attacks. A firing cost, not a status
	# inflicted on it, so it is never tallied in the "Stuns" stats rows (see _apply_recoil). Belongs
	# on the ATTACK slot: the whole point is that it is paid only by a creature that chose to swing,
	# and a creature holding DEFENSE has not. The Imperial Trebuchet's Projectile printed this rule
	# in its description for the whole 0.5 line with nothing implementing it.
	{"id": &"RECOIL", "family": &"OFFENSE", "param": &"count", "default": 1, "grantable": false,
		"rule": "The carrier stuns itself for keyword_value turns (default 1) after attacking."},
	# REPAIR — +1 HP per upkeep, resolved through the SHARED HealEffMatrix's `repair` row rather than
	# its `heal` row (Architecture Invariant #1), so it restores a MECH and does nothing at all to a
	# Living or Undead body. This is the first TCG consumer of `HealResolver`'s `is_repair` path,
	# which existed unused since the resolver was written.
	#
	# NOT OVERHEAL_PER_TURN, which is what the Trebuchet's "Repair" ability used to carry. OVERHEAL_PER_TURN grants
	# OVERHEAL — body above the printed maximum that damage erodes and healing cannot put back — so
	# on a damaged Trebuchet it grew a ceiling it had already fallen away from instead of restoring
	# what it lost. Repair restores; growth is a different keyword.
	{"id": &"REPAIR", "family": &"SUSTAIN", "param": &"count", "default": 1, "grantable": false,
		"rule": "Restores keyword_value HP (default 1) at the start of every turn through the repair row (Mech only)."},
	{"id": &"UNDEAD_BANE", "family": &"OFFENSE", "param": &"pct", "default": 50, "grantable": false,
		"rule": "Deals +keyword_value% damage (default 50) to Undead."},
	{"id": &"BEAST_BANE", "family": &"OFFENSE", "param": &"pct", "default": 50, "grantable": false,
		"rule": "Deals +keyword_value% damage (default 50) to the Beast subclass."},
	{"id": &"INSPIRE", "family": &"AURA", "param": &"count", "default": 1,
		"param_label": "SHD per ally", "grantable": false,
		"rule": "Every friendly creature gets +keyword_value shield (default 1) while the carrier is live."},
	{"id": &"VALOR", "family": &"AURA", "param": &"count", "default": 1,
		"param_label": "DMG per ally", "grantable": false,
		"rule": "Every friendly creature gets +keyword_value damage (default 1) while the carrier is live."},
	{"id": &"PARRY", "family": &"MITIGATION", "param": &"pct", "default": 100, "grantable": false,
		"rule": "keyword_value% chance (default 100) a melee attacker that connects takes the carrier's effective attack back."},
	# Mages Guild
	{"id": &"ATTACK_PER_CASTER", "family": &"AURA", "param": &"count", "default": 1,
		"param_label": "DMG per caster", "grantable": false,
		"rule": "+keyword_value damage (default 1) per living creature on either side whose current stance ability is SPELL-typed (including self)."},
	{"id": &"ATTACK_PER_MAGE", "family": &"AURA", "param": &"count", "default": 1,
		"param_label": "DMG per Mage Icon", "grantable": false,
		"rule": "+keyword_value damage (default 1) per other friendly Mage Icon."},
	{"id": &"STUN", "family": &"OFFENSE", "param": &"pct", "grantable": false,
		"rule": "keyword_value% chance the creature it hits loses a turn."},
	# RESIST @ element E halves damage whose ELEMENT is E, regardless of attack type. The dedicated
	# RESIST_MELEE/RANGED/SPELL entries below provide attack-type coverage. A creature may carry more
	# than one RESIST; defense_modifiers applies the first that covers the hit, never two.
	{"id": &"RESIST", "family": &"MITIGATION", "param": &"pct", "grantable": false,
		"rule": "Takes keyword_value% less damage of the ability's element (or the elements in elemental_resistances), including that element's tick damage."},
	{"id": &"RESIST_MELEE", "family": &"MITIGATION", "param": &"pct", "grantable": false,
		"rule": "Takes keyword_value% less damage from melee attacks of any element."},
	{"id": &"RESIST_RANGED", "family": &"MITIGATION", "param": &"pct", "grantable": false,
		"rule": "Takes keyword_value% less damage from ranged attacks of any element."},
	{"id": &"RESIST_UNDEAD", "family": &"MITIGATION", "param": &"pct", "grantable": false,
		"rule": "Takes keyword_value% less damage from Undead creature attacks."},
	# RESIST_SPELL — halves SPELL-type attacks of ANY element, and ONLY spells. The mirror of
	# RESIST_MELEE, and since 0.6.1 the ONLY keyword that reads the
	# attack type as "spell".
	#
	# 0.6.1 THE WARD SPLIT. The three ward functions used to overlap: resist_covers made a MAGIC
	# RESIST the UNION of "element is MAGIC" OR "attack_type is SPELL", and no printed card text named
	# both halves, so every MAGIC ward over-delivered in both directions at once — it halved the 49
	# named MAGIC-element MELEE/RANGED abilities in the data (37 of them S26: most Painted Sirens
	# painters swing RANGED MAGIC and the Crescent Academy professors melee it, which is what let a
	# "ward" blunt a paintbrush), AND it halved the ~45 non-MAGIC spells (Firebolt, Stormbolt,
	# Briarnap, the HEX subs) that no card claimed to stop. The MAGIC arm of resist_covers is gone.
	# The three functions are now separate and each says what it does:
	#   * RESIST @ element E  — the E element, and nothing else.
	#   * RESIST_SPELL        — the SPELL attack type, any element.
	#   * RESIST_ALL          — everything.
	#
	# ADOPTION: carried by mg_arch_mage_mara "Greater Ward" ("+6 SHD. Half SPELL DMG."), retyped from
	# RESIST in the same change. The Novice Wards (mg_novice_frost/flame/storm_mage) deliberately
	# stayed RESIST @ MAGIC — their printed "Half MAGIC DMG" became literally true once the union was
	# split, and each also carries a second element-scoped RESIST ("Elemental Attunement") that the
	# first-COVERING-resist rule in defense_modifiers keeps reachable. The Painted Sirens "Salt Scale"
	# line, s26_mf_acoustic_dampener (STORM) and s26_ra_sunshield_salve (FIRE) are genuine element
	# resists and were left alone.
	{"id": &"RESIST_SPELL", "family": &"MITIGATION", "param": &"pct", "grantable": false,
		"rule": "Takes keyword_value% less damage from spell attacks of any element."},
	{"id": &"SPLASH", "family": &"OFFENSE", "param": &"pct", "default": 50, "grantable": false,
		"rule": "keyword_value% of the damage or heal (default 50) also lands on the target's neighbours; the same percentage is the pip chance."},
	{"id": &"ANTIDOTE", "family": &"MITIGATION", "param": &"pct", "default": 50, "grantable": false,
		"rule": "Immune to poison damage; takes keyword_value% less damage (default 50) from its other covered elements and never accrues covered pips."},
	{"id": &"CLEANSE", "family": &"SUPPORT", "param": &"count", "default": 1, "grantable": false,
		"rule": "Instead of damage, strips keyword_value element pips (default 1) from the target, friend or foe."},
	# DOUBLE_ABILITY (Spellweaver Jess) — once per turn, at the start of her controller's DRAW phase,
	# the carrier rolls its authored keyword percentage. On a hit, her ACTIVE-STANCE ability's numbers
	# all double for that round: attack damage_modifier, defense shield_modifier, the element stacks
	# her proc applies, and a CLEANSE ability's token count. Rolled once per turn rather than per
	# cast so every stat getter stays a pure read of stored state — see TCGCardInstance.spellweave_active.
	{"id": &"DOUBLE_ABILITY", "family": &"OFFENSE", "param": &"pct", "default": 50, "grantable": false,
		"rule": "keyword_value% chance each turn (default 50) that the active ability's numbers are doubled for the round."},
	# Single-target Mass Dispel, carried on an attack ability (Enchanter Luke's "Dispel"): the hit
	# lands normally, then strips the target's temporary stat buffs and dodge buff. Aura/keyword
	# bonuses and equipped gear are untouched, exactly as the Mass Dispel special leaves them.
	{"id": &"DISPEL", "family": &"OFFENSE", "param": &"none", "grantable": true,
		"rule": "A hit resets the target to its spawn conditions: gear destroyed, buffs, pips and overheal cleared."},
	# Trashfighters
	{"id": &"HEAL_ON_DMG", "family": &"SUSTAIN", "param": &"count", "default": 1, "grantable": false,
		"rule": "Up to keyword_value points (default 1) of every damage instance become HP or max HP when already full."},
	{"id": &"OVERHEAL_PER_TURN", "family": &"SUSTAIN", "param": &"count", "default": 1, "grantable": false,
		"rule": "+keyword_value overheal (default 1) at the start of every turn."},
	{"id": &"BLOODLUST", "family": &"TRIGGER", "param": &"count", "default": 1, "grantable": false,
		"rule": "+keyword_value permanent attack (default 1) each time it kills."},
	{"id": &"HERDSTRIKE", "family": &"SCALING", "param": &"count", "default": 1, "grantable": false,
		"rule": "+keyword_value speed (default 1) per point of current HP."},
	{"id": &"REGENERATE_ADJACENT", "family": &"SUSTAIN", "param": &"count", "default": 1, "grantable": false,
		"rule": "Heals keyword_value HP (default 1) at the start of every turn, to itself and each adjacent ally."},
	{"id": &"ROTBORN", "family": &"SUSTAIN", "param": &"none", "grantable": true,
		"rule": "Immune to poison damage; poison pips heal it instead."},
	{"id": &"MAX_HEAL", "family": &"SUSTAIN", "param": &"count", "default": 1,
		"param_label": "HP growth", "grantable": false,
		"rule": "Ordinarily heals to full each turn and grows keyword_value HP (default 1) while full. Deer Herd's Multiply grants that amount after a turn in which it did not attack."},
	{"id": &"PIP_MELEE", "family": &"MITIGATION", "param": &"none", "grantable": true,
		"rule": "A melee attacker that connects takes stack_count pips of the ability's element (default 1)."},
	{"id": &"ATTACK_PLUS_HP", "family": &"SCALING", "param": &"none", "grantable": true,
		"rule": "ATTACK stance: adds its current HP to its attack."},
	# RESIST_ALL — halves damage of every element from every source; the widest of the three ward
	# functions. Carriers: mg_rainbow_corset "Armor" and s26_ps_tattoo_deep "The Deep" (gear/tattoo),
	# plus the two "Arcane Barrier" healers retyped in 0.6.1 — mg_heal_mage_misha and s26_bb_dr_misha,
	# both previously RESIST @ MAGIC named "Barrier".
	{"id": &"RESIST_ALL", "family": &"MITIGATION", "param": &"pct", "grantable": false,
		"rule": "Takes keyword_value% less damage from every source."},
	# Gourmet Guild
	# ATTACK_EQUALS_HALF_HP — the HP→damage conversion: printed attack is REPLACED by current HP / 2 rounded
	# down, in ATTACK stance only (TCGCardInstance._bodyweight_base). Half the rate of ATTACK_EQUALS_HP
	# below. Gear and buffs still add on top; ATTACK_PLUS_HP does not stack with it.
	# `group` is GOURMET_GUILD because that is where it was authored (a full-health 9 HP Baker opens
	# at 4 base), but it is NOT guild-exclusive: the Trashfighter Sliders carry it too since the
	# half-rate pass. `group` is a free-form documentation tag with no engine behaviour — see the
	# registry header — so a shared keyword needs no second entry.
	{"id": &"ATTACK_EQUALS_HALF_HP", "family": &"SCALING", "param": &"none", "grantable": true,
		"rule": "ATTACK stance: its printed attack becomes half its current HP (rounded down)."},
	{"id": &"REGENERATE", "family": &"SUSTAIN", "param": &"count", "default": 1, "grantable": false,
		"rule": "Heals keyword_value HP (default 1) at the start of every turn; overheals if the ability says so."},
	{"id": &"DOUBLE_HEALING", "family": &"SUSTAIN", "param": &"none", "grantable": true,
		"rule": "All healing this creature deals and receives is doubled."},
	{"id": &"FIRE_IMMUNE", "family": &"MITIGATION", "param": &"none", "grantable": true,
		"rule": "Takes no FIRE damage and no burn pips."},
	# Bards College
	{"id": &"AUTO_BRACE", "family": &"TEMPO", "param": &"none", "grantable": true,
		"rule": "Switches to DEFENSE stance at the end of its own turn."},
	{"id": &"MENDING", "family": &"SUSTAIN", "param": &"count", "default": 1, "grantable": false,
		"rule": "Every friendly creature heals keyword_value HP (default 1) at the start of the turn, per carrier."},
	# Shadow Legion
	{"id": &"POISON_BLADES", "family": &"OFFENSE", "param": &"pct", "default": 100, "grantable": false,
		"rule": "keyword_value% chance (default 100) each hit adds 1 POISON pip."},
	{"id": &"SANGUINE_BLADES", "family": &"OFFENSE", "param": &"pct", "default": 100, "grantable": false,
		"rule": "keyword_value% chance (default 100) each hit adds 1 SANGUINE pip."},
	{"id": &"TURN_UNDEAD", "family": &"TRIGGER", "param": &"none", "grantable": true,
		"rule": "A successful attack converts its living enemy target to Undead."},
	# HEAL_ON_KILL — on killing a creature, the attacker restores keyword_value HP (default 3).
	# Scoped to the attacker's own attack kill, exactly like BLOODLUST and OVERSHIELD_ON_DEATH beside it, and
	# like LIFESTEAL it bypasses the undead heal restriction: this is the reaper taking the soul, not
	# a heal being cast on it.
	{"id": &"HEAL_ON_KILL", "family": &"TRIGGER", "param": &"count", "default": 3, "grantable": false,
		"rule": "Restores keyword_value HP (default 3) each time it kills; surplus becomes overheal."},
	# OVERSHIELD_ON_DEATH — +1 permanent shield to the carrier every time ANY creature on the board dies,
	# friendly or foe, whatever killed it. Resolved in TCGMatchManager._handle_creature_death, the
	# single chokepoint every death routes through, so splash / momentum / specials / ticks all feed
	# it. Deliberately NOT an attack-kill trigger like BLOODLUST beside it.
	{"id": &"OVERSHIELD_ON_DEATH", "family": &"TRIGGER", "param": &"count", "default": 1, "grantable": false,
		"rule": "+keyword_value overshield (default 1) whenever any creature dies."},
	{"id": &"LIFESTEAL", "family": &"OFFENSE", "param": &"count", "default": 1, "grantable": false,
		"rule": "Restores keyword_value HP (default 1) whenever it deals HP damage (works on Undead carriers)."},
	# PICKPOCKET — an ATTACK trigger gated on DEFENSE stance. A thief that swings while braced has a
	# authored PICKPOCKET percentage shot at lifting one random equipped gear off the creature it hit,
	# into its controller's hand. Resolved in TCGMatchManager._resolve_pickpocket.
	#
	# It used to be the mirror image — a reaction that robbed whoever struck a braced thief — and
	# that shape never paid: a reaction is worth only what the OPPONENT elects to walk into, so a
	# board of bandits the enemy simply declined to attack did nothing, and the keyword rewarded its
	# carrier most reliably when it was already losing the exchange. Attacking from DEFENSE keeps the
	# cost (the swing lands at the defensive ability's lower numbers) while handing the thief the
	# decision, which is what a thief is.
	{"id": &"PICKPOCKET", "family": &"GEAR", "param": &"pct", "default": 50, "grantable": false,
		"rule": "Attacking while braced: keyword_value% chance (default 50) to steal one gear from the creature it hits into hand."},
	# SP_DRAIN (Mushroom Spirit Taylor's "Spore Blight") — a spawn-point tax on the OTHER side. While a
	# carrier's SP_DRAIN is live, the enemy's next DRAW phase refreshes to DESPAWN_SP_PENALTY fewer
	# spawn points. Counted per live carrier, so two carriers take two points.
	#
	# It is read with the stance-aware keyword check, which is the whole point of the card: Taylor
	# only taxes while she is holding ATTACK stance, so ending a turn braced in DEFENSE gives the
	# spawn points back. That makes it a real stance decision rather than a passive drain.
	{"id": &"SP_DRAIN", "family": &"ECONOMY", "param": &"count", "default": 1, "grantable": false,
		"rule": "The enemy side refreshes keyword_value fewer spawn points (default 1) per turn per carrier."},
	# Special effect keywords. Specials are dispatched by card id (SpecialResolver.resolve_special),
	# never by keyword, so a keyword that only labels a SPECIAL card does nothing at runtime. The
	# inert SPECIAL_EFFECT labels (CHAIN_DAMAGE / AOE_MAX_HP / AOE_CLEANSE_HEAL / STUN_AND_HEAL /
	# EXECUTE / SACRIFICE_DAMAGE / MASS_DISPEL) were removed in the keyword audit cleanup. RAISE_DEAD
	# is a real creature-action keyword (read via has_keyword).
	{"id": &"RAISE_DEAD", "family": &"ACTION", "param": &"none", "grantable": true,
		"rule": "Spend a combat turn to raise the strongest creature from a graveyard under your control, as Undead."},
	# Graveyard recycle — like RAISE_DEAD but returns a GEAR card from either graveyard to hand instead
	# of raising a creature. (REUSE, the GEAR + SPECIAL variant, lost its last carrier when Recycler
	# Julia left that mechanic and was retired in the 2026-09 audit; it aliases to RECYCLE.)
	{"id": &"RECYCLE", "family": &"ACTION", "param": &"none", "grantable": true,
		"rule": "Spend a combat turn to return a GEAR card from either graveyard to hand."},
	{"id": &"RESTLESS_BONES", "family": &"ACTION", "param": &"none", "grantable": false,
		"rule": "Pay the live spawn-point cost to respawn this creature from its own graveyard."},
	{"id": &"CANNIBALIZE", "family": &"ACTION", "param": &"none", "grantable": false,
		"rule": "In DEF, sacrifice a friendly Skeleton instead of attacking and gain its current HP as overhealth."},
	# EMPOWER_ICON — the "Tutelage" attack: attacking a FRIENDLY Icon permanently adds this ability's
	# stat modifiers to it instead of dealing damage (TCGMatchManager._resolve_research_attack). It
	# used to share the RESEARCH id with the Scholars' passive aura amplifier (now AMPLIFY), which
	# meant the attack half was unreachable — every carrier printed it on the passive slot — while
	# the battle UI still routed Scholars as research attackers. Own id, ATTACK slot, no carrier yet.
	{"id": &"EMPOWER_ICON", "family": &"ACTION", "param": &"none", "grantable": true,
		"rule": "Attacking a friendly Icon permanently adds this ability's stat modifiers to it instead of dealing damage."},
	# Gear-borne keywords. These were filed CODE_ONLY ("not hand-authored") long after shipped gear
	# started authoring them — the Salvaged Harpoon (RANGED), the Trick Mirror (REFLECT_MELEE) and
	# the Grill Fork (SHIELD_BREAK) all print one — so the status was wrong and the editor hid them.
	# RANGED makes the wearer's attacks ranged. SHIELD_BREAK is BURN_ON_HIT's shape with the
	# shield-eating element: a successful roll puts one SHRED pip on the target. (It used
	# to double the SHRED penalty on the CARRIER's own shield, the inverse of its printed rule.)
	{"id": &"RANGED", "family": &"ATTACK_TYPE", "param": &"none", "grantable": true,
		"rule": "The wearer's attacks become ranged."},
	{"id": &"SHIELD_BREAK", "family": &"OFFENSE", "param": &"pct", "default": 100, "grantable": false,
		"rule": "keyword_value% chance (default 100) each hit adds 1 SHRED pip to the target."},
	# S26 — Redfang Armada. HASTE is the only implemented keyword (read in TCGCardInstance and used
	# by live cards); the BLOODLUST_*/RAID_* siblings were never wired into the engine and were
	# removed in the keyword audit cleanup.
	{"id": &"HASTE", "family": &"TEMPO", "param": &"none", "grantable": true,
		"rule": "May attack the turn it is spawned."},
	# S26 — Crescent Academy
	{"id": &"AMPLIFY", "family": &"AURA", "param": &"pct", "default": 25, "grantable": false,
		"rule": "Friendly BROADCAST auras are +keyword_value% stronger (default 25) per carrier."},
	# BROADCAST — a Professor's passive ability. Broadcasts the Professor's ACTIVE-STANCE ability's stat
	# modifiers + keyword to every friendly creature as an aura (AuraCalculator); the stat portion
	# doubles once the Professor has held the board for its authored tenure threshold.
	{"id": &"BROADCAST", "family": &"AURA", "param": &"count", "default": 10,
		"param_label": "Turns until doubled", "grantable": false,
		"rule": "Grants the carrier's active-stance stat modifiers and keyword to every friendly creature; the stats double after keyword_value turns (default 10) on the board."},
	# AMPLIFY_X2 — a Scholar's defense ability. While the Scholar is in DEFENSE stance (studying), it
	# DOUBLES that Scholar's AMPLIFY contribution to friendly Professor BROADCAST auras (AuraCalculator).
	{"id": &"AMPLIFY_X2", "family": &"AURA", "param": &"count", "default": 2,
		"param_label": "Amplify multiplier", "grantable": false,
		"rule": "While braced, this creature's AMPLIFY is multiplied by keyword_value (default 2)."},
	# MAGNUM_OPUS — Headmistress Mara's passive ability. Like AMPLIFY it amplifies friendly Professor
	# BROADCAST auras, but by +10% PER TURN on the board (stacking with turns_on_board). It also marks
	# Mara as a keyword broadcaster: her active-stance ability keyword is granted to allies
	# (AuraCalculator.get_aura_keywords) — HIGH_HEAT in ATTACK (Sunwalker's Blend), HEAL_IMMUNE in
	# DEFENSE (Twilight Elixir).
	# AMPLIFY_PER_TURN — friendly BROADCAST auras grow +10% for every turn the carrier has held the
	# board. Headmistress Mara's second passive rule: she carries BROADCAST on her passive slot and
	# this in her keywords array (the array is the second passive slot — see has_keyword). Together
	# they are what MAGNUM_OPUS used to bundle into one id.
	{"id": &"AMPLIFY_PER_TURN", "family": &"AURA", "param": &"pct", "default": 10, "grantable": false,
		"rule": "Friendly BROADCAST auras are +keyword_value% stronger (default 10) for every turn the carrier has held the board."},
	# HEAL_IMMUNE — granted to friendly Undead by Mara's Twilight Elixir defense ability. An Undead
	# with it takes NO damage from healing effects (it still cannot be healed). Read in the heal-vs-
	# undead branch of TCGMatchManager (live + preview).
	{"id": &"HEAL_IMMUNE", "family": &"MITIGATION", "param": &"none", "grantable": true,
		"rule": "An Undead carrier takes no damage from healing (it still cannot be healed)."},
	# S26 — Painted Sirens: RESIST_LAST_ELEMENT (passive ability) grants 50% resistance to the last element
	# that struck this creature; COPY_ELEMENT_ON_HIT (defense ability) copies the target's active-stance element
	# onto BOTH of this creature's stance elements on a successful hit. Both are engine-implemented
	# (TCGCardInstance + DamagePipeline + TCGMatchManager._resolve_attack).
	{"id": &"RESIST_LAST_ELEMENT", "family": &"MITIGATION", "param": &"pct", "default": 50, "grantable": false,
		"rule": "Takes keyword_value% less damage (default 50) from the last element that struck it."},
	{"id": &"COPY_ELEMENT_ON_HIT", "family": &"OFFENSE", "param": &"none", "grantable": true,
		"rule": "A successful DEFENSE-stance hit copies the target's active element onto both of the carrier's stances."},
	# S26 — Painted Sirens (NOTE_A..NOTE_I + CHARM), Motley Flotilla (VANISH, PERFORMER, STAGEHAND),
	# ScrapHaulers (SALVAGE, RETROFIT, ELEMENTAL_SCRAPPER), Gilded Galley (DEVOUR) and Black Banner
	# (STEAL_GEAR, STEAL_STATS, STEAL_ABILITY) were keyword stubs for unfinished S26-guild mechanics.
	# No engine path ever read them; they were stripped from their cards and removed in the keyword
	# audit cleanup.
	# The dead HEAL / FORAGER aliases (no engine path read them; healing is driven by the HEAL
	# element, not a keyword) were removed in the keyword audit cleanup; INSPIRATION followed in the
	# 2026-09 audit (KEYWORD_ALIASES maps it to INSPIRE).
	# S25 — Imperial Legion's Duelist subclass (Blademaster Rio / Mercenary Charlie). A duelist
	# takes 50% less damage from the melee attack it parries; engine-implemented in
	# DamagePipeline.defense_modifiers, which requires PARRY alongside it. Appended last because
	# the editor dropdowns are index-parallel over the derived arrays (see the header note).
	{"id": &"DUELIST", "family": &"MITIGATION", "param": &"pct", "default": 50, "grantable": false,
		"rule": "Takes keyword_value% less damage (default 50) from a melee blow it PARRIES; needs PARRY."},
	# S25 — ATTACK_EQUALS_HP replaces the carrier's PRINTED attack with its current HP while in ATTACK
	# stance (gear and buff deltas still apply on top); DEFENSE stance is unaffected. Distinct from
	# ATTACK_PLUS_HP, which adds current HP to the base instead of displacing it — TCGCardInstance skips
	# ATTACK_PLUS_HP when both are present.
	# CARRIED BY NO SHIPPED CARD: its only two, the Trashfighter Sliders (Slippin Cyd / Sliding
	# Christian), moved to ATTACK_EQUALS_HALF_HP's half rate in the Trashfighter half-rate pass. It stays
	# registered and authorable — this array is index-parallel with the editor dropdowns, so entries
	# are appended and never removed — and _bodyweight_base() still implements it for mods.
	{"id": &"ATTACK_EQUALS_HP", "family": &"SCALING", "param": &"none", "grantable": true,
		"rule": "ATTACK stance: its printed attack becomes its current HP."},
	# S25 — the Trashfighter Sliders' "Power Slide", after the half-rate pass. ATTACK_PLUS_HALF_HP ADDS
	# current HP / 2 (rounded down) to the carrier's attack in ATTACK stance, on top of the printed
	# stat. It completes the HP→damage family, which is a 2x2 over {full, half} x {replace, add}:
	#
	#              | REPLACES printed attack | ADDS to printed attack
	#   full HP    | ATTACK_EQUALS_HP              | ATTACK_PLUS_HP
	#   half HP    | ATTACK_EQUALS_HALF_HP            | ATTACK_PLUS_HALF_HP
	#
	# Additive is what restores the Sliders' "DEFENSE stance does less damage" theme: at printed 3,
	# a replacement put a fresh 5 HP Slider at 2 in ATTACK against 3 in DEFENSE, inverting the
	# stance choice until OVERHEAL_PER_TURN had grown it to 8 HP. Adding puts it at 5 vs 3 from turn one.
	# Like ATTACK_PLUS_HP it is ATTACK-stance only, and TCGCardInstance counts HP exactly once when a card
	# carries more than one member of the family.
	{"id": &"ATTACK_PLUS_HALF_HP", "family": &"SCALING", "param": &"none", "grantable": true,
		"rule": "ATTACK stance: adds half its current HP (rounded down) to its attack."},
	# An ADJACENCY aura: each friendly creature in a neighbouring slot of the SAME ROW gets
	# AuraCalculator.FERAL_GUARDIAN_SHIELD (+2), whatever its subclass or card class — at most two
	# receivers. Stance-aware like every other aura there, so it is live only while its carrier
	# guards. It is the one aura NOT precomputed side-wide (adjacency is pairwise), and it must stay
	# listed in AuraCalculator.wants_adjacent_placement() or the AI spawns its carrier spaced and the
	# aura never finds a neighbour to pay.
	#
	# NO SHIPPED CARD CARRIES THIS TODAY. It was Mama Trash Cat's "Feral Guardian" defense ability
	# until the Trashfighter speed-identity pass (commit 7cd67123) gave her Scavenger/RECYCLE on
	# defense and a FERAL_VENGEANCE passive instead. The keyword and its whole implementation are
	# deliberately kept: they are correct, mod-reachable, and the obvious home for a future carrier.
	# Verify against card data before citing a carrier for it.
	{"id": &"FERAL_GUARDIAN", "family": &"AURA", "param": &"count", "default": 2,
		"param_label": "SHD per adjacent ally", "grantable": false,
		"rule": "Each adjacent friendly creature gets +keyword_value shield (default 2)."},
	# S25 — Ranger Matt's "Beacon" defense ability. The STUN twin of PIP_MELEE: a melee
	# attacker that connects with the carrier is stunned, unconditionally, for the number of turns in
	# the ability's keyword_value (CardAbility.get_keyword_count, default 1). No damage is reflected — the payload is purely the
	# lost turn. Resolved in TCGMatchManager._resolve_attack step 14b, immediately after the ward.
	#
	# It is a real threat now only because stun became a SUB-TURN TAX rather than an on/off lock
	# (TCGCardInstance.get_effective_speed): a beacon costs a 1-speed attacker its whole combat and a
	# 3-speed attacker one swing of three, which is the shape the Trashfighters' speed identity needs
	# — fast decks pay a proportional price, slow ones pay everything.
	{"id": &"STUN_MELEE", "family": &"MITIGATION", "param": &"count", "default": 1, "grantable": false,
		"rule": "A melee attacker that connects is stunned for keyword_value turns (default 1)."},
	# S25 — the Trashfighter Witches' defense ability ("Stoneflesh" / "Oakskin"). At the END of the
	# carrier's turn, while it is in DEFENSE stance, every combat sub-turn it did NOT spend becomes
	# max(1, keyword_value) points of OVERHEAL — body that damage erodes and healing cannot put
	# back (see TCGCardInstance.overheal), exactly like OVERHEAL_PER_TURN's growth.
	#
	# This is the guild's speed identity expressed defensively: turns are the Trashfighters' currency
	# in both directions, so a witch that braces instead of swinging converts its unspent speed into
	# staying power, and anything that taxes its turns (frost, a stun, a beacon) shrinks the payout
	# by exactly the number of turns it took. Resolved in TCGMatchManager END phase step 4b, which
	# runs before lost_turn_count is decremented so the tax is still visible in the count.
	{"id": &"OVERHEAL_PER_UNSPENT_TURN", "family": &"SUSTAIN", "param": &"count", "default": 1, "grantable": false,
		"rule": "At the end of its turn while braced, +keyword_value overheal (default 1) per unspent combat turn."},
	# S25 — Mama Trash Cat's "Feral Vengeance" passive. Each time a friendly creature dies, every
	# living carrier on THAT side banks attack, paid out at the top of its next turn and spent at the
	# end of it. Eight minions swept off the board hand a surviving cat +8 DMG for one turn.
	#
	# Its own side only: the keyword is grief, not opportunism. Banked rather than granted because
	# "for the next turn" is the whole design; banking keeps the payout from changing mid-turn.
	# Two counters, see TCGCardInstance.vengeance_pending. Resolved in
	# TCGMatchManager._handle_creature_death / _execute_play_phase / the END phase.
	#
	# This is the guild's answer to a board wipe, and the reason the Trashfighter damage ceiling is
	# survivable: a control deck that clears the field pays for it in the one body it left standing.
	{"id": &"FERAL_VENGEANCE", "family": &"TRIGGER", "param": &"count", "default": 1, "grantable": false,
		"rule": "+keyword_value damage next turn (default 1) for every friendly creature slain."},
	# S26 ScrapHaulers + S25 Trashfighters (Recycler Julia). DISABLE_GEAR is LOOT's demolition twin: where
	# LOOT moves a victim's gear into the killer's HAND, DISABLE_GEAR moves it into the victim's
	# GRAVEYARD. The scrapper is not a thief — it wrecks the rig.
	#
	# ON HIT, 100%, ONE PIECE, THE ATTACKER'S CHOICE. It is deliberately NOT LOOT's shape: LOOT is a
	# per-piece roll on a KILL, which makes it a bonus on an exchange you already won. DISABLE_GEAR is the
	# whole point of swinging, so it had to be something the attacker can plan a turn around —
	# guaranteed, and aimed. Every carrier in every season resolves through the one path
	# (TCGMatchManager._resolve_disable, picking via _pick_disable_gear when nobody chose); there is
	# no per-card variant.
	#
	# The single-target special form ("Scrap the Rig") is a different card and keeps its own
	# 100/50/10 ladder through SpecialResolver._disable_gear — a Special pays spawn points for
	# reach across a whole rig, where the keyword pays a creature's turn for one piece.
	{"id": &"DISABLE_GEAR", "family": &"GEAR", "param": &"count", "default": 1,
		"param_label": "Gear pieces destroyed", "grantable": false,
		"rule": "Every hit destroys up to keyword_value pieces (default 1) of the target's gear; the attacker's choice is destroyed first."},
	# S26 — ScrapHaulers. OVERSHIELD_ON_DEATH's twin, counting WRECKS instead of corpses: +1 overshield to
	# every living carrier each time a piece of gear is DESTROYED anywhere on the board, whoever
	# owned it and whoever broke it. It is the other half of the guild loop — Scrappers DISABLE_GEAR the
	# rig, Salvagers grow armour off the debris and RECYCLE it back out of the graveyard.
	#
	# Scoped deliberately to DESTRUCTION (TCGMatchManager.destroy_gear), not to every gear that
	# leaves play: gear graveyarded because its holder died would fire this on any board wipe, which
	# is OVERSHIELD_ON_DEATH's job and would pay a Salvager twice for one death.
	{"id": &"OVERSHIELD_ON_GEAR_BREAK", "family": &"TRIGGER", "param": &"count", "default": 1, "grantable": false,
		"rule": "+keyword_value overshield (default 1) whenever any gear on the board is destroyed."},
]

## Retired ids → the canonical id that replaced them. Consulted at the READ boundary only —
## CardDefinition.canonicalize_keywords(), which CardDatabase and ModLoader run on every card they
## register — so the engine never sees an alias and no combat read tests two spellings. Like
## CardDatabase.LEGACY_CARD_IDS: add an entry whenever a shipped id is renamed, never remove one.
## Ids retired WITHOUT a replacement (PACK_LEADER, STEALTH_100 — no card ever carried them) are
## simply unknown now; ModLoader warns and drops them.
const KEYWORD_ALIASES: Dictionary = {
	&"LOOT!": &"LOOT",
	&"INSPIRATION": &"INSPIRE",
	&"ACROBAT": &"AUTO_BRACE",
	&"AOE_HEAL": &"SPLASH",           # the heal path already treated the two identically
	&"REUSE": &"RECYCLE",             # loses the SPECIAL scope; no shipped card had it
	&"REFLECT_MELEE_2": &"PARRY",          # the name-encoded parameter family is gone (REFLECT_MELEE itself folded into PARRY)
	&"RALLY": &"VALOR",               # front-row-Minion-only VALOR; never authored
	# 2026-09 audit merges — the same mechanic under two ids became one.
	&"BURROW": &"UNTARGETABLE",
	&"REFLECT_MELEE": &"PARRY",
	&"FORAGE": &"REGENERATE",
	&"MAGNUM_OPUS": &"BROADCAST",     # its amplify-per-turn half is AMPLIFY_PER_TURN, in the keywords array
	# FURY (+1 speed: author speed_modifier) and HIGH_HEAT (a fixed FIRE resist: author RESIST with
	# keyword_value 50 and elemental_resistances [FIRE]) were retired without an alias — mapping
	# either silently would change what a mod card does. ModLoader warns and drops them.
	# 2026-09 audit renames — the id now names the mechanic; the flavour lives in ability_name.
	&"HALF_VITALITY": &"ATTACK_PLUS_HALF_HP",
	&"VITALITY": &"ATTACK_PLUS_HP",
	&"BODYWEIGHT": &"ATTACK_EQUALS_HP",
	&"VITAL_GLUTEN": &"ATTACK_EQUALS_HALF_HP",
	&"BODY_DOUBLE": &"UNTARGETABLE_UNTIL_LAST",
	&"MESMERIZE": &"TAUNT_ON_HIT",
	&"RECRUIT": &"SP_GAIN",
	&"DESPAWN": &"SP_DRAIN",
	&"BEAST_WHISPERER": &"BEAST_BANE",
	&"UNTARGETABLE_TO_BEASTS": &"RESIST_BEAST",
	&"COMMAND": &"VALOR",
	&"ENERGY_SIPHON": &"ATTACK_PER_CASTER",
	&"MAGIC_CIRCLE": &"ATTACK_PER_MAGE",
	&"SPELLWEAVE": &"DOUBLE_ABILITY",
	&"TRANSMUTATION_WARD": &"HEAL_ON_DMG",
	&"AURA_FARM": &"OVERHEAL_PER_TURN",
	&"TAKE_ROOT": &"OVERHEAL_PER_UNSPENT_TURN",
	&"SCAVENGER": &"REGENERATE_ADJACENT",
	&"ELEMENTAL_WARD": &"PIP_MELEE",
	&"CHEF_MASTERY": &"DOUBLE_HEALING",
	&"GRACEFUL_TRANSITIONS": &"AUTO_BRACE",
	&"SOUL_REAPER": &"HEAL_ON_KILL",
	&"BONEHUNTER": &"OVERSHIELD_ON_DEATH",
	&"GRAVE_ROB": &"RAISE_DEAD",
	&"ARMOR_BREAK": &"SHIELD_BREAK",
	&"RESEARCH": &"AMPLIFY",
	&"TENURE": &"BROADCAST",
	&"STUDY": &"AMPLIFY_X2",
	&"TWILIGHT_WARD": &"HEAL_IMMUNE",
	&"COLORSHIFT": &"RESIST_LAST_ELEMENT",
	&"LURE": &"COPY_ELEMENT_ON_HIT",
	&"DISABLE": &"DISABLE_GEAR",
	&"SCRAPHUNTER": &"OVERSHIELD_ON_GEAR_BREAK",
}

## The canonical form of `kw`: itself, or the id that replaced it.
static func canonical_keyword(kw: StringName) -> StringName:
	return KEYWORD_ALIASES.get(kw, kw)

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

## True if the engine recognises this keyword: any registered id, or a retired alias of one (which
## canonicalize_keywords will map before the engine reads it). Mod validation should call this
## rather than testing `kw in ALL_KEYWORDS` directly.
static func is_keyword_known(kw: StringName) -> bool:
	return canonical_keyword(kw) in ALL_KEYWORDS

## True if this keyword is meant to be hand-authored on cards (status AUTHORABLE).
static func is_keyword_authorable(kw: StringName) -> bool:
	return kw in KEYWORDS

## The mechanical families a registry entry may belong to, in the order the master list prints.
const KEYWORD_FAMILIES: Array[StringName] = [
	&"MITIGATION", &"TARGETING", &"SUPPORT", &"OFFENSE", &"TRIGGER", &"SUSTAIN", &"SCALING",
	&"AURA", &"GEAR", &"ECONOMY", &"ACTION", &"TEMPO", &"ATTACK_TYPE",
]

## The registry entry for `kw`, or an empty Dictionary when it is not a registered id.
static func keyword_entry(kw: StringName) -> Dictionary:
	for entry: Dictionary in KEYWORD_REGISTRY:
		if entry["id"] == kw:
			return entry
	return {}

## The keyword's mechanical family (one of KEYWORD_FAMILIES), or &"" when unknown.
static func keyword_family(kw: StringName) -> StringName:
	return keyword_entry(kw).get("family", &"")

## &"pct", &"count" or &"none" — how keyword_value is read for this keyword (&"" when unknown).
static func keyword_param(kw: StringName) -> StringName:
	return keyword_entry(kw).get("param", &"")

## The value an unset CardAbility.keyword_value resolves to for this keyword.
static func keyword_default(kw: StringName) -> int:
	return int(keyword_entry(kw).get("default", 0))

## Concise authoring label for a keyword parameter; blank means derive one from the keyword id.
static func keyword_param_label(kw: StringName) -> String:
	return str(keyword_entry(kw).get("param_label", ""))

## True when the keyword takes a keyword_value at all.
static func keyword_is_parametric(kw: StringName) -> bool:
	var param: StringName = keyword_param(kw)
	return param == &"pct" or param == &"count"

## True when an aura / run-time grant can carry the keyword by id alone.
static func is_keyword_grantable(kw: StringName) -> bool:
	return bool(keyword_entry(kw).get("grantable", false))

## The one-sentence rule the registry records for the keyword ("" when unknown).
static func keyword_rule(kw: StringName) -> String:
	return str(keyword_entry(kw).get("rule", ""))

## Card class affected by a registered cost-reduction keyword, or -1 for every other keyword.
## This metadata makes the pricing aura extensible without teaching the match manager card ids.
static func keyword_cost_reduction_class(kw: StringName) -> int:
	return int(keyword_entry(kw).get("card_class", -1))

## Registry-authored predicates for a cost-reduction keyword. An empty result means the keyword is
## not a price aura. `card_class` is always present for price auras; optional faction/subclass fields
## narrow that class without teaching the match runtime individual keyword ids.
static func keyword_cost_reduction_scope(kw: StringName) -> Dictionary:
	var entry: Dictionary = keyword_entry(kw)
	if not entry.has("card_class"):
		return {}
	var scope: Dictionary = {"card_class": int(entry["card_class"])}
	for field: String in ["faction", "subclass", "scope_label"]:
		if entry.has(field):
			scope[field] = entry[field]
	return scope

## Every registered id whose family is in `families`, in registry order. The deck-metric buckets
## are built from this so a new keyword lands in a bucket the moment it is registered.
static func keywords_in_families(families: Array[StringName]) -> Array[StringName]:
	var out: Array[StringName] = []
	for entry: Dictionary in KEYWORD_REGISTRY:
		if entry.get("family", &"") in families:
			out.append(entry["id"])
	return out

## The ids that take a keyword_value (the card editor's parameter row).
static func parametric_keywords() -> Array[StringName]:
	var out: Array[StringName] = []
	for entry: Dictionary in KEYWORD_REGISTRY:
		var param: StringName = entry.get("param", &"none")
		if param == &"pct" or param == &"count":
			out.append(entry["id"])
	return out

## Returns the registry status of a keyword (AUTHORABLE / CODE_ONLY), DEPRECATED for a retired
## alias, or &"" if unknown.
static func keyword_status(kw: StringName) -> StringName:
	if KEYWORD_ALIASES.has(kw):
		return &"DEPRECATED"
	for entry: Dictionary in KEYWORD_REGISTRY:
		if entry["id"] == kw:
			return entry.get("status", &"AUTHORABLE")
	return &""
