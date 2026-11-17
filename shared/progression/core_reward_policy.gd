extends RefCounted
## Version-one standard doubloon campaign policy. Elements owns a separate economy.
const VERSION := 1
## Per-spin chance that the three reels match and award SOMETHING, by campaign tier. Tournament
## pays out twice as often as the graded tiers — it costs a whole bracket to reach, and its ten
## spins are the run's payoff. Keys match TIER_SPINS (Rarity 0-3, plus TOURNAMENT_TIER = 4).
const TIER_WIN_CHANCE: Dictionary = {
	0: 0.25,  # COMMON
	1: 0.25,  # ODD
	2: 0.25,  # RARE
	3: 0.25,  # EXOTIC
	4: 0.50,  # TOURNAMENT
}
## Fallback for a caller with no recognised tier (non-campaign entry points).
const DEFAULT_WIN_CHANCE: float = 0.25

# ---------------------------------------------------------------------------
# Winning-spin outcome table
# ---------------------------------------------------------------------------
# A spin that wins pays out ONE of three things. On the four graded tiers the split is:
#   80%  a card of the tier's OWN rarity
#   10%  a collectable (a gallery art unlock — see StatsMgr.unlock_collectable)
#   10%  the "adjacent" slot, which is what differs per tier (ADJACENT_OUTCOMES below)
# TOURNAMENT is the exception: it pays no collectables at all (TIER_COLLECTABLE), so its whole
# 20% remainder is jackpot — 80% Exotic / 20% jackpot. Gallery art is a consolation prize for the
# graded ladder; the run that costs a full bracket pays only cards and coin.
## Chance a winning spin pays the tier's own rarity.
const OUTCOME_SAME_TIER: float = 0.80
## Chance a winning spin pays a collectable, on any tier not listed in TIER_COLLECTABLE.
const OUTCOME_COLLECTABLE: float = 0.10

## Per-tier override of OUTCOME_COLLECTABLE. Only Tournament appears here, at zero.
const TIER_COLLECTABLE: Dictionary = {4: 0.0}

## Chance a winning spin at `tier` pays a collectable. Whatever this does NOT claim falls through
## to that tier's ADJACENT_OUTCOMES rows, which is why the two tables have to be read together —
## the campaign poster advertises both through this same accessor.
static func collectable_chance(tier: int) -> float:
	return float(TIER_COLLECTABLE.get(tier, OUTCOME_COLLECTABLE))

## What the remainder past the own-rarity and collectable bands pays, per tier, as
## [weight, kind, value] rows whose weights are percentage points out of the whole 100.
##   kind "rarity"  → a card of Rarity `value`
##   kind "jackpot" → JACKPOT_DOUBLOONS
## Each row must sum to exactly the remainder its tier leaves — 10 for the graded tiers, 20 for
## Tournament, which spends no points on a collectable.
## COMMON has only one neighbour so it spends the whole 10 there; the graded middle tiers split
## 5/5 between their two neighbours; EXOTIC's upward neighbour is the jackpot rather than a rarity
## that does not exist; TOURNAMENT sits above the ladder entirely and is all jackpot.
const ADJACENT_OUTCOMES: Dictionary = {
	0: [[10, "rarity", 1]],                          # COMMON  → 10% ODD
	1: [[5, "rarity", 0], [5, "rarity", 2]],         # ODD     → 5% COMMON, 5% RARE
	2: [[5, "rarity", 1], [5, "rarity", 3]],         # RARE    → 5% ODD, 5% EXOTIC
	3: [[5, "rarity", 2], [5, "jackpot", 0]],        # EXOTIC  → 5% RARE, 5% JACKPOT
	4: [[20, "jackpot", 0]],                         # TOURNAMENT → 20% JACKPOT (no collectable)
}

## Doubloons paid by a jackpot outcome.
const JACKPOT_DOUBLOONS: int = 1000

## Chance the Tournament bounty's Exotic Icon is still guaranteed to a champion who came up
## through the LOSERS bracket. An undefeated Winners-bracket run is guaranteed it outright.
const LOSERS_BRACKET_GUARANTEE: float = 0.5

## The rarity a tier's "own rarity" card reward draws from. Identity for the graded tiers;
## Tournament is not a rarity, so it pays Exotic — the tier it sits above.
const TIER_OWN_RARITY: Dictionary = {0: 0, 1: 1, 2: 2, 3: 3, 4: 3}

## Number of spins granted per campaign tier. Keys are Rarity enum values
## (COMMON=0, ODD=1, RARE=2, EXOTIC=3) written as literals so this stays a valid
## compile-time constant (autoload member access isn't allowed in const exprs).
## TOURNAMENT_TIER (4) sits past the Rarity enum as the Campaign's top tier.
const TIER_SPINS: Dictionary = {
	0: 1,   # COMMON
	1: 2,   # ODD
	2: 3,   # RARE
	3: 5,   # EXOTIC
	4: 10,  # TOURNAMENT
}

## Campaign tier id for the Tournament — one past the Rarity enum (COMMON..EXOTIC = 0..3).
## Used as the key into TIER_SPINS / TIER_WIN_CHANCE / ADJACENT_OUTCOMES for Tournament matches.
const TOURNAMENT_TIER: int = 4

