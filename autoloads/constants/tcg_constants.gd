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
## Raised 3 -> 4 when Gear/Specials began spending from this pool. At 3 the tier lost roughly a
## third of its per-turn capacity (mean deck cost rose 44 -> 63) and the guild band blew open —
## see docs/S25_EXOTIC_BALANCE_AUDIT.md §22.
const SPAWN_POINTS_PER_TURN: int = 4
## The hand is a REFILL, not a per-turn draw allowance: every DRAW phase tops the active side back
## up to MAX_HAND_SIZE, so a hand is only ever short when the deck cannot supply the difference.
## There is deliberately no CARDS_DRAWN_PER_TURN — emptying your hand is never rewarded with extra
## cards later, and hoarding it is never punished with dead draws.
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

## DESPAWN — spawn points knocked OFF THE OPPONENT's refresh, per live enemy carrier holding the
## keyword in its active stance. The mirror image of RECRUIT below: RECRUIT discounts one card on
## your own side, DESPAWN shrinks the other side's whole pool.
const DESPAWN_SP_PENALTY: int = 1

## RECRUIT — spawn points knocked off ONE Common-or-Odd Minion per turn, per side, while a friendly
## carrier is alive. Deliberately capped at a flat 1 rather than waiving the whole cost: at 2 it
## would be worth double on an Odd minion and turn a 4-point turn into a 6-point one.
const RECRUIT_DISCOUNT: int = 1

## Spawn points to raise a dead creature from the graveyard. Minions cost what they cost to spawn;
## an Icon costs RESURRECT_COST_ICON — one point ABOVE its own spawn cost, because raising one
## skips both the summoning sickness it would have paid and the card draw it would have cost.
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
## DUELIST — fraction of a MELEE hit that lands on a parrying duelist (needs PARRY too).
const RESIST_MULT_DUELIST: float = 0.5
## COLORSHIFT — fraction of damage that lands from the LAST element that struck this creature
## (50% resist). Strong vs mono-element boards; countered by alternating attack elements.
const RESIST_MULT_COLORSHIFT: float = 0.5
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
## DODGE — the hard ceiling on a creature's TOTAL dodge chance (percentage 0–100), after every
## printed ability, every DODGE-granting gear and every temporary buff have been summed.
## DODGE is fully additive (see TCGCardInstance.get_dodge_chance) and the pool now carries enough
## sources — Ring of Shadows, Shadow Cloak, Vanish, Fog of War — that a stacked creature could
## reach 100% and become literally unhittable. 80 keeps the archetype's ceiling short of that:
## an all-in dodge build still eats roughly one swing in five.
const MAX_DODGE_CHANCE_PCT: int = 80
## SPELLWEAVE — per-turn chance that the carrier's active-stance ability numbers double (0–100).
const SPELLWEAVE_DOUBLE_CHANCE_PCT: int = 50
## STEAL_GEAR specials — steal chance for the 1st/2nd/3rd equipped gear.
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
## were then dropped to half a point because they ALSO carry a pool affinity and so compounded twice.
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
## STORM — per-stack tick, always applied THROUGH the shield at STORM_SHIELD_POOL_MULT. Storm is the
## shield depleter; flame is the health burner. It used to flip a coin each tick between TRUE damage
## (bypassing shields, poison-style) and normal damage, which left it a hybrid of FIRE and POISON
## with no job of its own — and meant half its ticks skipped the very pool it is meant to be good
## against. (FROST is a passive -1 speed/stack debuff with no tick — see get_effective_speed.)
const STORM_TICK_DAMAGE: float = 1.0
## FIRE — burn tick damage per stack per END phase (HIGH_HEAT halves it again, floored — see EffectElements).
const BURN_TICK_DAMAGE: float = 1.0
## POISON — true-damage tick per stack per END phase (ROTBORN transmutes the tick into healing).
const POISON_TICK_DAMAGE: float = 1.0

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

## ---------------------------------------------------------------------------
## Element affinity — which POOL an element is good against
##
## Damage is split against shield and HP at face value first, then each portion is multiplied by the
## element's affinity for that pool. The two damage-over-time elements have distinct jobs because of
## WHERE they are routed, not because of a bonus on top:
##
##   FLAME eats HEALTH      — burn is routed at HP first.
##   STORM eats SHIELDS     — storm is routed at the shield first.
##
## BOTH ARE 1.0: routing alone is the identity. They were 1.5 while a pip was worth half a point, so
## a pip landing in its preferred pool paid 0.5 x 1.5 = 0.75. Once a pip became a full point that
## same 1.5 made ONE pip deal ceil(1 x 1.5) = 2 — which contradicted the rule the pip price exists to
## state. Poison never had an affinity to compound with, so the multipliers were also the whole
## reason Fire and Storm had to be priced differently from it. At 1.0 the rule is literally true for
## all three: one pip is one damage, and the elements differ only in which pool it eats.
##
## Rounded UP, matching the rest of the damage math (DamagePipeline._reduce), so an affinity never
## silently rounds a small tick away to nothing.
## ---------------------------------------------------------------------------
const FLAME_HP_POOL_MULT: float = 1.0
const STORM_SHIELD_POOL_MULT: float = 1.0
## Opening hand size dealt at match start. Tied to MAX_HAND_SIZE so the "hand is always full"
## rule holds from turn 1 rather than starting short and catching up on the first refill.
const TCG_OPENING_HAND_SIZE: int = MAX_HAND_SIZE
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
	# MESMERIZE — TAUNT's per-victim twin: instead of screening the whole board, the carrier locks
	# the ONE creature it last landed a hit on into attacking it back. Split out of TAUNT because
	# the two designs shipped on the same keyword, so the Flowdancers' "target is taunted on
	# successful attacks" resolved as "every enemy must attack this Flowdancer, hit or not".
	{"id": &"MESMERIZE", "group": &"SPEC"},
	{"id": &"MOMENTUM", "group": &"SPEC"},
	{"id": &"UNTARGETABLE", "group": &"SPEC"},
	# RECRUIT — while a friendly carrier is alive, ONE Common-or-Odd Minion spawned this turn costs
	# RECRUIT_DISCOUNT less (a Common becomes free, an Odd drops to 1). Once per turn per side, not
	# per carrier: two RECRUIT bodies do not stack, so the keyword is a flat +1 SP of tempo rather
	# than a scaling engine. Filed under SPEC rather than a guild because both carriers
	# (Empress Rachel / Imperial Legion, Bonehunter Squatch / Shadow Legion) sit in different guilds.
	{"id": &"RECRUIT", "group": &"SPEC"},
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
	# SPELLWEAVE (Spellweaver Jess) — once per turn, at the start of her controller's DRAW phase,
	# the carrier rolls SPELLWEAVE_DOUBLE_CHANCE_PCT. On a hit, her ACTIVE-STANCE ability's numbers
	# all double for that round: attack damage_modifier, defense shield_modifier, the element stacks
	# her proc applies, and a CLEANSE ability's token count. Rolled once per turn rather than per
	# cast so every stat getter stays a pure read of stored state — see TCGCardInstance.spellweave_active.
	{"id": &"SPELLWEAVE", "group": &"MAGES_GUILD"},
	# Single-target Mass Dispel, carried on an attack ability (Enchanter Luke's "Dispel"): the hit
	# lands normally, then strips the target's temporary stat buffs and dodge buff. Aura/keyword
	# bonuses and equipped gear are untouched, exactly as the Mass Dispel special leaves them.
	{"id": &"DISPEL", "group": &"MAGES_GUILD"},
	# Trashfighters
	{"id": &"TRANSMUTATION_WARD", "group": &"TRASHFIGHTERS"},
	{"id": &"AURA_FARM", "group": &"TRASHFIGHTERS"},
	{"id": &"BLOODLUST", "group": &"TRASHFIGHTERS"},
	{"id": &"HERDSTRIKE", "group": &"TRASHFIGHTERS"},
	{"id": &"SCAVENGER", "group": &"TRASHFIGHTERS"},
	{"id": &"FORAGE", "group": &"TRASHFIGHTERS"},
	{"id": &"ROTBORN", "group": &"TRASHFIGHTERS"},
	{"id": &"MAX_HEAL", "group": &"TRASHFIGHTERS"},
	{"id": &"ELEMENTAL_WARD", "group": &"TRASHFIGHTERS"},
	{"id": &"VITALITY", "group": &"TRASHFIGHTERS"},
	{"id": &"BURROW", "group": &"TRASHFIGHTERS"},
	{"id": &"RESIST_ALL", "group": &"TRASHFIGHTERS"},
	# Gourmet Guild
	# VITAL_GLUTEN — the Bakers' HP→damage conversion: printed attack is REPLACED by current HP / 2
	# rounded down, in ATTACK stance only (TCGCardInstance._bodyweight_base). Half the rate of the
	# Trashfighters' BODYWEIGHT, on bodies with roughly double the HP, so a full-health 9 HP Baker
	# opens at 4 base. Gear and buffs still add on top; VITALITY does not stack with it.
	{"id": &"VITAL_GLUTEN", "group": &"GOURMET_GUILD"},
	{"id": &"HIGH_HEAT", "group": &"GOURMET_GUILD"},
	{"id": &"REGENERATE", "group": &"GOURMET_GUILD"},
	{"id": &"CHEF_MASTERY", "group": &"GOURMET_GUILD"},
	{"id": &"FIRE_IMMUNE", "group": &"GOURMET_GUILD"},
	# Bards College
	{"id": &"GRACEFUL_TRANSITIONS", "group": &"BARDS_COLLEGE"},
	{"id": &"MENDING", "group": &"BARDS_COLLEGE"},
	# Shadow Legion
	{"id": &"POISON_BLADES", "group": &"SHADOW_LEGION"},
	# SOUL_REAPER — on killing a creature, the attacker restores half its own MAX HP (rounded up).
	# Scoped to the attacker's own attack kill, exactly like BLOODLUST and BONEHUNTER beside it, and
	# like LIFESTEAL it bypasses the undead heal restriction: this is the reaper taking the soul, not
	# a heal being cast on it.
	{"id": &"SOUL_REAPER", "group": &"SHADOW_LEGION"},
	{"id": &"STEALTH_100", "group": &"SHADOW_LEGION"},
	# BONEHUNTER — +1 permanent shield to the carrier every time ANY creature on the board dies,
	# friendly or foe, whatever killed it. Resolved in TCGMatchManager._handle_creature_death, the
	# single chokepoint every death routes through, so splash / momentum / specials / ticks all feed
	# it. Deliberately NOT an attack-kill trigger like BLOODLUST beside it.
	{"id": &"BONEHUNTER", "group": &"SHADOW_LEGION"},
	{"id": &"LIFESTEAL", "group": &"SHADOW_LEGION"},
	{"id": &"PICKPOCKET", "group": &"SHADOW_LEGION"},
	# DESPAWN (Mushroom Spirit Taylor's "Spore Blight") — a spawn-point tax on the OTHER side. While a
	# carrier's DESPAWN is live, the enemy's next DRAW phase refreshes to DESPAWN_SP_PENALTY fewer
	# spawn points. Counted per live carrier, so two carriers take two points.
	#
	# It is read with the stance-aware keyword check, which is the whole point of the card: Taylor
	# only taxes while she is holding ATTACK stance, so ending a turn braced in DEFENSE gives the
	# spawn points back. That makes it a real stance decision rather than a passive drain.
	{"id": &"DESPAWN", "group": &"SHADOW_LEGION"},
	# Special effect keywords. Specials are dispatched by card id (SpecialResolver.resolve_special),
	# never by keyword, so a keyword that only labels a SPECIAL card does nothing at runtime. The
	# inert SPECIAL_EFFECT labels (CHAIN_DAMAGE / AOE_MAX_HP / AOE_CLEANSE_HEAL / STUN_AND_HEAL /
	# EXECUTE / SACRIFICE_DAMAGE / MASS_DISPEL) were removed in the keyword audit cleanup. GRAVE_ROB
	# is a real creature-action keyword (read via has_keyword).
	{"id": &"GRAVE_ROB", "group": &"SPECIAL_EFFECT"},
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
	# Deprecated — LOOT! retired (Pirates migrated to RECYCLE, Luna Starpaw to PICKPOCKET);
	# combat still treats it as a LOOT alias, kept for mod validation only.
	{"id": &"LOOT!", "status": &"DEPRECATED", "group": &"DEPRECATED"},
	# S26 — Redfang Armada. HASTE is the only implemented keyword (read in TCGCardInstance and used
	# by live cards); the BLOODLUST_*/RAID_* siblings were never wired into the engine and were
	# removed in the keyword audit cleanup.
	{"id": &"HASTE", "group": &"REDFANG_ARMADA"},
	# S26 — Crescent Academy
	{"id": &"RESEARCH", "group": &"CRESCENT_ACADEMY"},
	# TENURE — a Professor's passive ability. Broadcasts the Professor's ACTIVE-STANCE ability's stat
	# modifiers + keyword to every friendly creature as an aura (AuraCalculator); the stat portion
	# doubles once the Professor has held the board TENURE_DOUBLE_TURNS (10) turns. Engine-implemented.
	{"id": &"TENURE", "group": &"CRESCENT_ACADEMY"},
	# STUDY — a Scholar's defense ability. While the Scholar is in DEFENSE stance (studying), it
	# DOUBLES that Scholar's RESEARCH contribution to friendly Professor TENURE auras (AuraCalculator).
	{"id": &"STUDY", "group": &"CRESCENT_ACADEMY"},
	# MAGNUM_OPUS — Headmistress Mara's passive ability. Like RESEARCH it amplifies friendly Professor
	# TENURE auras, but by +10% PER TURN on the board (stacking with turns_on_board). It also marks
	# Mara as a keyword broadcaster: her active-stance ability keyword is granted to allies
	# (AuraCalculator.get_aura_keywords) — MOMENTUM in ATTACK, TWILIGHT_WARD in DEFENSE.
	{"id": &"MAGNUM_OPUS", "group": &"CRESCENT_ACADEMY"},
	# TWILIGHT_WARD — granted to friendly Undead by Mara's Twilight Elixir defense ability. An Undead
	# with it takes NO damage from healing effects (it still cannot be healed). Read in the heal-vs-
	# undead branch of TCGMatchManager (live + preview).
	{"id": &"TWILIGHT_WARD", "group": &"CRESCENT_ACADEMY"},
	# S26 — Painted Sirens: COLORSHIFT (passive ability) grants 50% resistance to the last element
	# that struck this creature; LURE (defense ability) copies the target's active-stance element
	# onto BOTH of this creature's stance elements on a successful hit. Both are engine-implemented
	# (TCGCardInstance + DamagePipeline + TCGMatchManager._resolve_attack).
	{"id": &"COLORSHIFT", "group": &"PAINTED_SIRENS"},
	{"id": &"LURE", "group": &"PAINTED_SIRENS"},
	# S26 — Painted Sirens (NOTE_A..NOTE_I + CHARM), Motley Flotilla (VANISH, PERFORMER, STAGEHAND),
	# ScrapHaulers (SALVAGE, RETROFIT, ELEMENTAL_SCRAPPER), Gilded Galley (DEVOUR) and Black Banner
	# (STEAL_GEAR, STEAL_STATS, STEAL_ABILITY) were keyword stubs for unfinished S26-guild mechanics.
	# No engine path ever read them; they were stripped from their cards and removed in the keyword
	# audit cleanup.
	# Deprecated alias — INSPIRATION is still honored as an INSPIRE alias (read by AuraCalculator),
	# so it stays. The dead HEAL / FORAGER aliases (no engine path read them; healing is driven by
	# the HEAL element, not a keyword) were removed in the keyword audit cleanup.
	{"id": &"INSPIRATION", "status": &"DEPRECATED", "group": &"DEPRECATED"},
	# S25 — Imperial Legion's Duelist subclass (Blademaster Rio / Mercenary Charlie). A duelist
	# takes 50% less damage from the melee attack it parries; engine-implemented in
	# DamagePipeline.defense_modifiers, which requires PARRY alongside it. Appended last because
	# the editor dropdowns are index-parallel over the derived arrays (see the header note).
	{"id": &"DUELIST", "group": &"IMPERIAL_LEGION"},
	# S25 — the Trashfighter Sliders (Slippin Cyd / Sliding Christian). BODYWEIGHT replaces the
	# carrier's PRINTED attack with its current HP while in ATTACK stance (gear and buff deltas still
	# apply on top); DEFENSE stance is unaffected. Distinct from VITALITY, which adds current HP to
	# the base instead of displacing it — TCGCardInstance skips VITALITY when both are present.
	{"id": &"BODYWEIGHT", "group": &"TRASHFIGHTERS"},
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
