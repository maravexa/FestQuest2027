# XL Sweep 0.5.9 — DeckXL under the volley-aware AI

**Status: measurement record. Run 2026-08-29/30 on the round-53 AI (`AIFeatures` all on — see
`docs/0.5_BALANCE_AUDIT.md` round 53 and `docs/AI_LOGIC.md` → "Feature switchboard").**

Same pools, ruleset and method as `docs/XL_SWEEP_0.5.0.md` (183 decks, every ordered pair both
seats, 50 games/pair — 1.67M games, seed 20250, tier 2, timeouts 0.31%, mean 19.3 turns), so the
two documents differ in exactly one variable that matters: **the AI**. They are deliberately kept
as separate records rather than one updated table, because the comparison IS the finding.

## 1. The headline: the XL meta was partly an AI artifact

The 0.5.0 record concluded the top brokenness class was **speed-multiplied flat effects**
(auras/poison × Trashfighter sub-turns), with `aura_stampede` #1 and tf_bruiser in eight of the
top ten. Under an AI that plays the AoE volley game in both directions — kill-counting sweeper
volleys, and bracing/not-overextending against them — that meta inverts:

| | 0.5.0 (old AI) | 0.5.9 (round-53 AI) |
|---|---|---|
| #1 deck | aura_stampede 66.2 | **pillarmax mg_frost 68.5** |
| Top-10 flavour | 8 of 10 contain tf_bruiser | 8 of 10 are Mages-cored; best bruiser deck is #13, *as a Mages partner* |
| permafrost_lock | **#85** (41.4) | **#4** (67.9) |
| aura_stampede | #1 | #21 (59.2) |
| Guild aggregate | il 53.1 > mg 52.2 > … | **mg 57.6** > gg 50.2 > tf 49.7 > il 49.5 > sl 48.4 > bc 47.9 |
| Variant means | DUO 51.8 > RAINBOW 51.0 > … > PILLARMAX 41.0 | **RAINBOW 54.3** > DUO 51.5 > MONO-DUO 47.0 > MONO-TRIO 46.5 > PILLARMAX 41.7 |
| Spread | 37.3 | 41.0 |

The 0.5.0 §3 finding that the rainbow ranking is *tier*-robust still stands — but it is **not
AI-skill-robust**. This is the audit's "conclusions are a function of the pool" rule with a new
axis: **conclusions are a function of the AI**, and any future meta claim should say which AI
measured it.

Why it moved: the wide, ATTACK-stance swarm boards the speed/aura decks build are exactly what a
volley-aware opponent now punishes (and refuses to present); meanwhile the Mages elemental engine
— 20-copy Common walls feeding banded splash and the sweep trio — is the biggest beneficiary of
an AI that assembles volleys for kills and braces against them, and **FROST's sub-turn tax
compounds against braced, patient boards**. Venom Cavalry (#9, 64.0, up from 62.6) held: poison
is true damage and ignores the entire brace layer.

## 2. Unified ranking (all 183, 50 games/pair)

Top: mg_frost 68.5 > mg_frost_storm 68.0 > mg_flame_frost 68.0 > **permafrost_lock 67.9** >
mg_trio 66.6 > mg_flame_storm 66.4 > mg_storm 65.9 > mg_flame 65.6 > **venom_cavalry 64.0** >
mg_frost×sl_undead 62.1.
Bottom: tf_vengeance pillarmax 27.5 < bc_acrobat 28.8 < sl_pirate 31.5 < gg_forager 33.6 <
il_merc 33.9.

Rainbow standings: permafrost_lock #4, venom_cavalry #9, aura_stampede #21 (59.2),
infinite_encore #79 (51.8), mead_engine #151 (43.1), phantom_court #166 (39.6). The brokenness
order is now **turn denial ≈ speed-multiplied true damage > aura×speed > loop recursion > heal
engines > dodge stacking**.

Pillarmax bracket: mg_frost 68.5, mg_storm 65.9, mg_flame 65.6 — then a **17-point cliff** to
sl_undead 48.2, il_soldier 44.4, …, tf_bruiser 38.1 (was 57.9!), …, tf_vengeance 27.5.
Mono-trio: mg 66.6 ≫ sl 45.9 > il 44.1 > gg 43.9 > bc 41.1 > tf 37.4 (the 0.5.0 gap of 15
points is now **21+**). Best duos are all "X + a Mages pillar", led by mg_frost×sl_undead 62.1.

## 3. XL A/B — the new AI's edge is LARGER in XL

Rainbow + mono-trio pools, new AI (P1) vs old AI (P2), 100 games/pair:
**candidate 55.81%** [54.99, 56.63]; mirror-deck head-to-head **58.57%** (standard-pool
equivalents: 54.11% / 56.24%). Doubled copy caps mean more sweepers per deck, so the volley game
matters more. Every deck improved — Mages trio **+21.2**, Infinite Encore +20.0, Permafrost
+17.4, min +4.7 (Imperial Stampede). Behavior: ATTACK-stance occupancy 36.2% → **21.7%** (the
threat model finds sweeper copies nearly always in XL, so the brace is nearly always on);
volley turns unchanged; wipe conversions up.

## 4. Flow texture (1.67M games)

Decisive point 30.1% of match length; comebacks 33.3%; first blood → winner 68.3%; **wipe turns
61.1 per 100 games** (standard pool: 51.8 — XL is a wipe format), with victims only 12% in
ATTACK stance at the wipe (both AIs brace). Stompiest cells: frost/undead duos crushing
pirate/assassin pillarmax, decided at 19–21% of match length. Grindiest: venom_cavalry vs
mg_frost×tf_bruiser (7.1 lead changes, decided at 50%).

## 5. Follow-ups for tuning

1. **Mages XL dominance is now the mode's defining fault** (57.6 guild, three brackets' #1, an
   in-bracket cliff of 17+ points). 0.5.0's lever candidate — the elemental commons'
   `stack_count` in XL pools — is now urgent if XL ships ranked; and the same guild sits at 58.1
   in the STANDARD r53 baseline, so a shared-chassis lever (audit §5 #1) likely pays both pools.
2. **Permafrost/frost turn-denial** is the new top brokenness class alongside poison-per-hit.
   Watch additive stun sources and FROST's per-pip sub-turn tax; they now compound with smart
   play instead of being squandered by it.
3. The speed/aura family (aura_stampede, tf_bruiser cores) no longer needs a nerf on this
   evidence — the AI counterplay did the work. Re-measure before touching 0.5.0 §9-2's watch
   list.
4. **Method rule going forward: XL meta claims must name the AI they were measured under.**
   Re-run this sweep after any AI round (it is ~2.7 h on 16 shards with flow on).

## Appendix — data locations

`tools/tcg_sim/out/xl_0_5_2/full/` (16 shards + `summary.json` + `flow.json`),
`tools/tcg_sim/out/xl_0_5_2/ab_small/` (the A/B). Seed 20250; per-pair determinism per
`tools/tcg_sim/README.md` applies. Generated with `--deck-mode=rainbow` over the five
`shared/data/decks/xl/` folders, `--features-p1/p2` as noted.
