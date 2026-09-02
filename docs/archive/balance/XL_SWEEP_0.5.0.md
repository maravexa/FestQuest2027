# XL Sweep 0.5.0 — DeckXL balance baseline

**Status: measurement record for the DeckXL mode's launch pools. Run 2026-08-22 on 0.5.1-Alpha —
with the PRE-round-53 AI. The meta ranking below (aura_stampede #1, tf_bruiser in 8 of the top
10, permafrost_lock #85) did NOT survive the volley-aware AI: see `docs/XL_SWEEP_0.5.9.md` for
the current picture and the inversion analysis. This file stays as the old-AI reference point.**

DeckXL doubles every deck limit (80 cards, COMMON/ODD copy caps ×2) while RARE/EXOTIC stay at
1 copy per unique card. This document is the first empirical pass over the five emergent XL
build styles — PILLARMAX, MONO-DUO, MONO-TRIO, DUO, RAINBOW — and the cross-guild synergy audit
that seeded the rainbow pool. It plays the same measurement role for XL that
`docs/0.5_BALANCE_AUDIT.md` plays for standard decks; read that file for the method rules this
run inherits (determinism, seat-combined cells, Wilson intervals) and `docs/GUILD_IDENTITY.md`
for the identity constraints any lever must respect.

## 1. Ruleset measured

| Rule | Value |
|---|---|
| Deck size | 80 (`Constants.DECK_RULES[DeckMode.XL]`; RAINBOW at 80 uses the same caps) |
| Copy caps | COMMON minion 20, ODD minion 10, COMMON gear/special 10, ODD gear/special 6 |
| RARE / EXOTIC | 1 copy per unique card (unchanged), Icons 1 copy each |
| Engine | shipped `TCGMatchManager` via `tools/tcg_sim/sim_matches.gd`, seed 20250 |
| AI | random personality per seat, tier 2 (Campaign parity); rainbow re-swept at tier 4 |
| Cells | every ordered pair both seats, seat-combined; win rates over decided games only |

Deck pools: 183 generated decks under `shared/data/decks/xl/` (18 pillarmax, 18 mono-duo,
6 mono-trio, 135 duo — every guild-pair × pillar-pair permutation — and 6 rainbow). Generation
is deterministic (`tools/tcg_sim/xl/gen_decks.py`; support packages are derived from
the tuned Exotic archetype decks' usage): mono decks share their guild's support package, so
mono-variant differences measure PILLAR effects, not support choices.

Timeout rates were 0.2–3% per sweep (reported separately, never folded into win rates).
Mean match length ~19–22 turns — XL decks do not stall the 50-turn clock.

## 2. Cross-guild synergy audit → the rainbow pool

Auditted before deck construction (full evidence trail: `docs/XL_RAINBOW_SYNERGY_AUDIT.md`; engine cites below).
The load-bearing engine facts:

- **Auras are side-scoped, never faction-scoped** (`aura_calculator.gd` broadcasts to
  `get_all_creatures(is_player)`) — any guild's bodies ride any guild's auras.
- **Gear equip has no faction test** (`tcg_card_instance.gd` `can_equip_gear`) — Shadow poison
  knives fit Trashfighter chassis, Bards stun potions fit Mages frost bodies.
- **DODGE is fully additive to the 80% cap**, and **STUN chance additive to 100%**, across
  printed abilities + every gear + buffs.
- **Specials have no faction cast restriction** in all of S25 except `sl_special_eclipse`.
- **RECYCLE/REUSE return graveyard gear/specials to hand** (`tcg_match_manager.gd`) — 1-copy
  RARE/EXOTIC nukes can loop.
- Dead-ends ruled out: DESPAWN stacking (one 1-copy carrier), cross-guild undead army (S25 has
  3 undead, all Shadow), MAGIC_CIRCLE (subclass-gated), ENERGY_SIPHON (counts both sides),
  RALLY/PACK_LEADER (no S25 carriers), TENURE/RESEARCH (S26 machinery).

Six exploit decks were built, one per synergy (`shared/data/decks/xl/rainbow/`):

| Deck | Exploit |
|---|---|
| **Imperial Stampede** (`aura_stampede`) | every side-wide damage/shield aura stacked over a 30-body Trash HASTE/BODYWEIGHT/HERDSTRIKE swarm — flat aura damage multiplies through speed sub-turns |
| **Venom Cavalry** (`venom_cavalry`) | Poison Knives (true damage per hit) on multi-swing Trash chassis + ALL-allies speed buffs + DIRECT back-row assassins |
| **Infinite Encore** (`infinite_encore`) | RECYCLE/REUSE looping the game's best 1-copy nukes (Bombard, Assassinate, Ball Lightning, Pyrotechnics) past their copy limits |
| **Permafrost Lockdown** (`permafrost_lock`) | additive stun (free Murkwater Wine +50%) + Mages FROST speed tax + MESMERIZE — whole-board combat-turn denial |
| **Phantom Court** (`phantom_court`) | additive dodge to the 80% cap on out-of-guild premium dodge bodies + gear theft |
| **The Mead Engine** (`mead_engine`) | free Hearty Mead MAX_HEAL potions + permanent Overgrowth feeding BODYWEIGHT/VITALITY HP→damage scalers, doubled by CHEF_MASTERY |

## 3. rainbowXL — the brokenness weighting

6×6, 400 games/pair, both seats; run twice (tier 2 and tier 4). **The ranking is tier-robust**,
so it is not an artifact of the tier-2 scorer blindness documented in the 0.5 audit.

| Rainbow deck | WR tier 2 | WR tier 4 |
|---|---|---|
| aura_stampede | **67.4** | **69.3** |
| venom_cavalry | **67.2** | **67.3** |
| infinite_encore | 58.1 | 59.7 |
| permafrost_lock | 41.4 | 41.5 |
| phantom_court | 37.6 | 35.3 |
| mead_engine | 27.5 | 26.2 |

Brokenness weighting for balance tuning, most→least: **speed-multiplied flat buffs
(aura×sub-turns) ≈ speed-multiplied true damage (poison×sub-turns) > resource-loop recursion >
turn denial > dodge stacking > heal-conversion engines.** The two winners share one root:
**anything flat that multiplies through Trashfighter combat sub-turns.** Notable cells
(tier 4): infinite_encore 93.2% over phantom_court (dodge never blocks recycled specials);
venom_cavalry 83.5% over permafrost_lock (poison ticks ignore stun); aura_stampede vs
venom_cavalry is a 50.4% mirror — the two expressions of the same speed exploit.

Sub-turn multiplication is also the standing amplitude problem in the standard cycle
(Mages > Shadow > Trashfighters > Mages), so DeckXL does not create this fault line — it
doubles down on it. **Any future lever on speed/aura interaction should be priced against
BOTH pools.**

## 4. pillarmaxXL — pure-pillar power ranking

18 decks (guild × pillar), 400 games/pair. Spread 27.6 pts.

| Rank | Deck | WR | | Rank | Deck | WR |
|---|---|---|---|---|---|---|
| 1 | mg_flame | 63.5 | | 10 | gg_griller | 48.0 |
| 2 | mg_storm | 62.1 | | 11 | bc_minstrel | 46.6 |
| 3 | mg_frost | 62.1 | | 12 | sl_assassin | 46.4 |
| 4 | tf_bruiser | 57.9 | | 13 | gg_forager | 44.2 |
| 5 | sl_undead | 57.7 | | 14 | gg_chef | 44.0 |
| 6 | il_soldier | 57.7 | | 15 | bc_acrobat | 41.3 |
| 7 | bc_fire | 53.7 | | 16 | tf_vengeance | 41.1 |
| 8 | il_slayer | 49.9 | | 17 | tf_herd | 38.6 |
| 9 | il_merc | 49.6 | | 18 | sl_pirate | 35.9 |

- **All three Mages pillars own the podium** (guild aggregate 62.5%): a 20-copy Common elemental
  wall at 100% element proc (ODD+) with banded splash behind it scales brutally with deck size.
- **Guild HP identity inverts under hyperfocus**: Gourmet (tankiest, 45.4%) and Bards (46.4→47.2%)
  sink, because a mono-pillar XL deck rewards per-copy output density over body quality.
- sl_pirate (35.9) and tf_herd (38.6) are the weakest hyperfocus chassis — both are support
  pillars that need their guild's other tools.

## 5. MonoDuoXL — two-pillar blends

18 decks (guild × pillar pair), 400 games/pair. Spread 24.4 pts. Full ranking:
mg_flame_storm 61.5 > mg_flame_frost 58.7 > mg_frost_storm 58.2 > il_soldier_slayer 56.2 >
il_merc_soldier 54.6 > sl_assassin_undead 53.5 > tf_vengeance_bruiser 51.4 > sl_pirate_undead
51.0 > il_merc_slayer 50.0 > tf_herd_bruiser 49.9 > gg_griller_chef 48.9 > gg_griller_forager
48.0 > bc_fire_acrobat 47.3 > gg_chef_forager 47.3 > bc_fire_minstrel 46.9 >
bc_acrobat_minstrel 40.9 > sl_assassin_pirate 38.5 > tf_herd_vengeance 37.0.

- Guild order matches pillarmax (mg 59.5 > il 53.6 > sl 47.7 > tf 46.1 > gg 48.1 > bc 45.0):
  blending narrows the spread ~3 pts but flips no guild.
- **A strong pillar carries a weak one**: sl_pirate_undead posts 51.0 while sl_pirate alone is
  35.9; tf_herd_bruiser 49.9 vs tf_herd 38.6. The two worst blends (tf_herd_vengeance,
  sl_assassin_pirate) are exactly the ones without their guild's carry pillar.

## 6. MonoTrioXL — the XL guild-band sweep

6 decks, 400 games/pair. Spread 15.0 pts — the tightest XL bracket, and the cleanest read of
raw guild power under XL rules:

**mg_trio 59.6 > il_trio 53.7 > sl_trio 49.2 > gg_trio 47.5 > tf_trio 45.4 > bc_trio 44.7.**

The standard-pool guild band (0.5 audit) does not have Mages 15 points clear of Bards; the XL
band does. Doubling copy caps is worth the most to the guild whose commons carry the game's
only AoE-backed element engine — a per-copy-value effect, not a composition accident (all three
mono variants agree).

## 7. DuoSplitXL — cross-pillar synergy strength

135 decks (15 guild pairs × 9 pillar pairs), 100 games/pair — 1.82M games. Spread 27.7 pts.

Strongest cross-guild pairs: il_soldier×tf_bruiser **64.0**, tf_bruiser×gg_griller 60.4,
tf_bruiser×sl_undead 60.3, il_merc×tf_bruiser 60.0, tf_bruiser×bc_fire 59.5.
Weakest: bc_acrobat×sl_pirate 36.2, bc_minstrel×sl_pirate 36.4, tf_herd×sl_pirate 37.3,
tf_vengeance×sl_pirate 37.4, bc_minstrel×sl_assassin 38.9.

Pillar value as a cross-guild PARTNER (mean WR over its 27 duo decks):

| Pillar | WR | Pillar | WR | Pillar | WR |
|---|---|---|---|---|---|
| tf_bruiser | **57.3** | gg_chef | 51.2 | tf_vengeance | 48.3 |
| il_soldier | 55.5 | mg_storm | 50.7 | tf_herd | 47.7 |
| sl_undead | 54.1 | mg_flame | 50.7 | bc_minstrel | 47.4 |
| gg_griller | 53.5 | gg_forager | 50.6 | bc_acrobat | 46.5 |
| bc_fire | 51.4 | il_merc | 50.5 | sl_assassin | 43.8 |
| — | — | il_slayer | 50.4 | sl_pirate | **41.0** |
| — | — | mg_frost | 49.4 | — | — |

Guild-pair aggregate (9 decks each): il+tf **54.6** > gg+il 54.4 > gg+tf 53.5 > il+mg 52.9 >
… > bc+sl **43.3** (weakest).

- **The best splash pillar is NOT the best mono pillar.** Mages rule every mono bracket but
  their pillars are merely average partners (50-51): their engine needs its own critical mass.
  tf_bruiser (Scraphopper/Armored Wolf) and il_soldier are the premium cross-guild chassis.
- **il+tf as the top guild pairing replicates the rainbow finding** (aura_stampede = Imperial
  auras over Trash speed) with legal DUO decks at lower amplitude (54.6 vs 67) — the exploit is
  a continuum, not a rainbow-only cliff.
- Shadow is the worst partner guild (sl in the three weakest pairings; sl_pirate worst pillar)
  while being mid-pack mono — Shadow's kit is self-referential (theft/denial feeds its own
  tempo plan), which is on-identity but makes it the mode's clearest loser.

## 8. FullSweepXL — the unified ranking

All 183 XL decks, every ordered pair both seats, 50 games/pair — 1.67M games. Spread 37.3 pts,
mean 19.7 turns, 0.3% timeouts.

**Build-style hierarchy (variant mean WR):**

| Variant | Mean WR |
|---|---|
| DUO (cross-guild) | **51.8** |
| RAINBOW | 51.0 |
| MONO-TRIO | 46.3 |
| MONO-DUO | 46.2 |
| PILLARMAX | **41.0** |

Cross-guild construction wins the mode: DUO tops the field on average, and rainbow's mean is
dragged to second only by its two failed exploits (mead_engine, phantom_court) — its three
working decks all sit in the top 22.

**Top of the field:** aura_stampede 66.2 (#1), il_soldier×tf_bruiser 65.7 (#2),
tf_bruiser×gg_griller 62.8, venom_cavalry 62.6, tf_bruiser×sl_undead 62.3.
**Eight of the top ten decks contain tf_bruiser.**
**Bottom:** sl_pirate pillarmax 28.9, tf_herd pillarmax 29.9, tf_vengeance pillarmax 32.6,
mead_engine 32.7, bc_acrobat pillarmax 34.1.

Rainbow standings in the open field: aura_stampede #1, venom_cavalry #4, infinite_encore #22,
permafrost_lock #85, phantom_court #177, mead_engine #180 — the brokenness ranking from §3
holds its ORDER against every legal deck, and its top two out-place every one of the 177
constructed decks except il_soldier×tf_bruiser.

**The Mages paradox:** Mages pillarmax decks — #1/#2/#3 inside their own bracket (§4) — place
only #48/#53/#91 here (guild aggregate 52.2, from 62.5 in-bracket). Their engine dominates
mirrors of its own kind but is merely good against the wider field, while the sub-turn
chassis (tf_bruiser, il_soldier + partners) dominates EVERYTHING. Bracket-local sweeps
overstate Mages and understate Trash/Imperial — a concrete instance of the audit rule that
conclusions are a function of the pool.

Guild aggregates over the full field: il 53.1 > mg 52.2 > gg 51.9 > tf 51.2 > bc 48.9 >
sl 47.3.

## 9. Follow-ups for tuning

1. **Mages XL dominance** is structural (element-proc × copy-count). If XL ships ranked play,
   the first lever candidate is the elemental commons' stack_count in XL pools only — but per
   the element-proc standard, `elemental_chance` itself is not a dial.
2. **The sub-turn multiplier family** (auras, poison-per-hit, flat damage adds on speed bodies)
   is the top brokenness class in both the rainbow and duo sweeps. Watch il+tf and any future
   speed-granting card.
3. **sl_pirate / tf_herd / bc_acrobat** are the weakest XL chassis everywhere they appear;
   they are also support pillars by design. No action recommended before guild-aggregate reads
   of the S25 XL campaign's actual per-tier pools.
4. Campaign difficulty note: the XL board's Common tier (pillarmax pool) spans a 27.6-pt
   internal spread — a player's early XL bounties will swing harder than the standard board's.

## Appendix — data locations

Raw shard outputs and per-sweep `summary.json` files: `tools/tcg_sim/out/xl/<sweep>/`
(git-ignored). Sweeps: `pillarmax`, `mono_duo`, `mono_trio`, `duo_split`, `rainbow_t2`,
`rainbow_t4`, `full`. Seed 20250 throughout; pair-index determinism per
`tools/tcg_sim/README.md` applies, so any cell can be re-run and diffed bit-identically.
