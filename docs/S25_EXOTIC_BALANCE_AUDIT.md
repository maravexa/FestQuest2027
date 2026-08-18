# S25 Exotic-tier balance audit — rounds 7–14 **[FROZEN ARCHIVE]**

> **⚠️ THIS DOCUMENT IS A FROZEN HISTORICAL ARCHIVE (frozen 2026-08-16, after round 24).**
> **The working balance document is `docs/0.5_BALANCE_AUDIT.md`. Do not act on anything below.**
> Every deck-level number, standings table, matchup cell and lever recommendation in this file
> predates at least one of three tier-resorting events (support SP costs §22, the stance-gating
> fix §26, scaled element ticks §28) — §26 itself concludes "the balance was propped up by the
> bug". Mechanics described below that NO LONGER EXIST: the one-special-per-turn cap, the
> separate COMBAT phase, per-turn gear allowances, COMMAND-as-minion-count, ELEMENTAL_PARRY
> (renamed ELEMENTAL_WARD in round 11). The durable findings were carried into the new file.

**Every number in rounds 1–6 was measured with auras switched off. Round 7 is the first
that measures the game players actually play.**

> **Reading order.** §1–§11 are the round-7 report as written. §12 is the static lever analysis
> that re-audited it. §13–§21 are rounds 8–14: the changes applied, the sweeps that
> measured them, and what to do next. **Current standings are §21.2, not §5.** The release target is a 46–54% band per deck.

`update_aura_bonuses()` was called from exactly one place — `GameBoardController`, i.e. **UI
code**. The headless simulator never instantiates that controller, so every aura in the game was
inert in every sweep this document has ever reported: PACK_LEADER, COMMAND, FORMATION, INSPIRE,
VALOR, COMPANION, MAGIC_CIRCLE, ENERGY_SIPHON and RALLY all silently did nothing. Six of those
nine are **Imperial Legion** keywords, which is why Imperial Legion spent six rounds looking
mediocre and has now jumped to the top of the table.

Aura recomputation and shield reconciliation now live in `TCGBoardState.refresh_all_auras()`,
driven by `TCGMatchManager` at every board mutation. Rounds 1–6 remain in the tables below as
historical context, but **do not reason from them**: they describe a different game.

- **Sweep:** 18 Exotic decks, 324 ordered pairs, 400 games each = **129,600 matches**, 19.7 min
  across 12 shards. Seed 20250, difficulty tier 2, Godot 4.7.1.
- **Two things changed at once** (see §2). Attributing all movement to auras would be wrong.

---

## 1. Method

Unchanged from round 6 except where noted. `tools/tcg_sim/sim_matches.gd` drives the real
`TCGMatchManager` headlessly — same engine, same cards, same AI as a played match. Both seat
orders are swept so first-player advantage is measured rather than assumed. Timeouts
(`TCG_MAX_TURNS`) are excluded from win-rate numerators and reported separately.

**Cost note.** Auras are recomputed on a dirty flag, not on every read. A naive
refresh-before-every-attack cost 123 ms/match against a 20 ms baseline; the dirty flag brings it
to ~62 ms. The residual 3× over the pre-fix baseline is genuine work the old code skipped.

### Validation

`--selftest --games=400` still false-fails at a rate of roughly 60%, because it applies **18
independent 95% intervals with no multiplicity correction** — P(all pass) ≈ 0.95¹⁸ ≈ 0.40. This
is a defect in the harness, not the game: at seed 777 the current tree fails one deck and the
pre-round-7 tree passed; at seed 1234 the pre-round-7 tree failed **three**. Pooled over 21,600
mirror matches every deck's interval contains 0.5 and the player-seat rate is
**0.4970 [0.4903, 0.5037]** — no seat bias. Fixing the gate (Šidák/Bonferroni, or a pinned seed)
is tracked as audit Batch C.

---

## 2. What changed in round 7

Two behavioural changes landed together. Both are real, and the sweep cannot separate them.

### Auras now function *(the dominant effect)*

Described above. This is not a tuning change — it is a whole mechanic switching on.

### The AI can now decline to play a card *(the confounder)*

`AIPlayScorer` now drops actions scoring below a threshold, so the "don't play this" penalties
that the scorer had always computed finally bind. Empty-graveyard resurrections fell **151 → 0**
per 840 matches; specials cast per match fell 12.68 → 11.3.

**The confound worth naming:** the negative `spawn_flat_adjust` weights (DEFENSIVE −2,
COUNTERSTEAL −3) were previously inert and are now live, so those two personalities genuinely
hold marginal bodies back. Part of the movement below belongs to that, not to auras. The
aura-density correlation in §3 is the evidence that auras dominate, but a clean separation needs
a sweep with the threshold reverted — worth doing before any card is changed in response.

---

## 3. Headline findings

### Imperial Legion was never weak — it was switched off

| Guild | R5 | R6 | **R7** | Δ R6→R7 | 95% CI |
|-------|---:|---:|-------:|--------:|--------|
| Imperial Legion | 49.6% | 48.0% | **56.8%** | **+8.8** | 56.3–57.3 |
| Shadow Legion | 52.2% | 51.5% | **51.5%** | 0.0 | 51.0–52.0 |
| Gourmet Guild | 52.4% | 52.7% | **50.0%** | −2.7 | 49.5–50.5 |
| Mages Guild | 51.3% | 50.6% | **48.9%** | −1.7 | 48.4–49.5 |
| Bards College | 47.6% | 49.0% | **48.1%** | −0.9 | 47.5–48.6 |
| Trashfighters | 46.9% | 48.2% | **44.7%** | −3.5 | 44.2–45.2 |

**+8.8 points is the largest single move in this document's history**, and it is the only guild
that gained. All three Imperial Legion decks are now in the top six.

### The correlation is decisive

Counting cards carrying an aura keyword in each of the 18 Exotic decks and regressing against
the R6→R7 win-rate change gives **Pearson r = 0.901** (n = 18).

| Deck | Aura cards | Δ R6→R7 |
|------|-----------:|--------:|
| Legion Bulwark | 11 | **+12.1** |
| Fury of the Empress | 13 | **+7.9** |
| Blades for Hire | 7 | +3.5 |
| Death & Taxes | 5 | +1.7 |
| *(…)* | | |
| Iron Chef | 0 | −3.8 |
| Wild Growth | 0 | −4.3 |
| Showstoppers | 0 | −4.4 |

A deck's aura density predicts its gain almost perfectly. Nothing else in this audit has ever
explained 81% of the variance in a single round's movement.

### Balance got measurably worse — and that is the correct outcome

The guild band widened from **4.7 points to 12.1** (2.6×). Round 6's "we have converged" reading
was an artefact: the mechanic that most differentiates the guilds was disabled, which flattened
everything toward the middle. **The tuning of rounds 1–6 was fitted to a broken engine**, and
some of it will need undoing rather than extending.

### Legion Bulwark: from problem deck to contender

Round 6 called it "the new problem deck" at 42.7% (16th) and proposed buffing it. It is now
**54.8% (6th)** with no card change whatsoever. That recommendation would have created an
overpowered deck. It is the clearest illustration of why this re-run had to happen before any
further card tuning.

---

## 4. Guild-level results

### Guild vs guild — row guild's win rate vs column guild

| vs → | Bards Colleg | Gourmet Guil | Imperial Leg | Mages Guild | Shadow Legio | Trashfighter |
|---|---:|---:|---:|---:|---:|---:|
| Bards College | – | **43** | **44** | 49 | 51 | **53** |
| Gourmet Guild | **57** | – | **37** | **58** | 50 | **49** |
| Imperial Legion | **56** | **63** | – | **47** | 51 | **67** |
| Mages Guild | 51 | **42** | **53** | – | **57** | **42** |
| Shadow Legion | 49 | 50 | 49 | **43** | – | **66** |
| Trashfighters | **47** | **51** | **33** | **58** | **34** | – |

---

## 5. Deck rankings

### Deck win rates

| Rank | Deck | Guild | Win rate | 95% CI | Mirror | Best matchup | Worst matchup |
|-----:|------|-------|---------:|--------|-------:|--------------|---------------|
| 1 | Elemental Storm | Mages Guild | **60.9%** | 60.1–61.7 | 50% | Arcane Academy (72%) | Scrumptious Sizzle (36%) |
| 2 | Death & Taxes | Shadow Legion | **58.1%** | 57.2–58.9 | 48% | Trashfighters Fury (80%) | Elemental Storm (36%) |
| 3 | Scrumptious Sizzle | Gourmet Guild | **57.8%** | 57.0–58.7 | 53% | Bardic Flames (78%) | Legion Bulwark (43%) |
| 4 | Blades for Hire | Imperial Legion | **57.5%** | 56.6–58.3 | 46% | Trashfighters Fury (81%) | Elemental Storm (33%) |
| 5 | Fury of the Empress | Imperial Legion | **55.8%** | 55.0–56.6 | 49% | Forager's Table (71%) | Elemental Storm (38%) |
| 6 | Legion Bulwark | Imperial Legion | **54.8%** | 54.0–55.7 | 52% | Trashfighters Fury (77%) | Elemental Storm (30%) |
| 7 | Iron Chef | Gourmet Guild | **51.4%** | 50.5–52.2 | 46% | Bardic Flames (66%) | Fury of the Empress (37%) |
| 8 | Black Sails | Shadow Legion | **50.7%** | 49.8–51.5 | 50% | Trashfighters Fury (65%) | Elemental Storm (32%) |
| 9 | Bardic Flames | Bards College | **50.3%** | 49.4–51.1 | 50% | Arcane Academy (64%) | Scrumptious Sizzle (22%) |
| 10 | Feral Pack | Trashfighters | **48.2%** | 47.4–49.1 | 52% | Alchemical Chaos (72%) | Death & Taxes (21%) |
| 11 | Wild Growth | Trashfighters | **47.8%** | 46.9–48.6 | 55% | Arcane Academy (62%) | Death & Taxes (34%) |
| 12 | Magical Music | Bards College | **47.7%** | 46.9–48.6 | 50% | Forager's Table (58%) | Elemental Storm (30%) |
| 13 | Showstoppers | Bards College | **46.8%** | 46.0–47.7 | 49% | Trashfighters Fury (60%) | Elemental Storm (35%) |
| 14 | Dark Shadows | Shadow Legion | **45.3%** | 44.4–46.1 | 48% | Trashfighters Fury (64%) | Death & Taxes (26%) |
| 15 | Arcane Academy | Mages Guild | **44.7%** | 43.9–45.5 | 49% | Black Sails (59%) | Elemental Storm (28%) |
| 16 | Alchemical Chaos | Mages Guild | **41.6%** | 40.8–42.4 | 51% | Magical Music (51%) | Feral Pack (28%) |
| 17 | Forager's Table | Gourmet Guild | **40.8%** | 40.0–41.6 | 54% | Bardic Flames (56%) | Legion Bulwark (26%) |
| 18 | Trashfighters Fury | Trashfighters | **39.9%** | 39.1–40.7 | 49% | Alchemical Chaos (60%) | Blades for Hire (19%) |

**Round 6 ranks for comparison:** Legion Bulwark 16th, Fury of the Empress 11th,
Magical Music 15th — all three now 6th, 5th and 12th. Iron Chef 4th -> 7th,
Showstoppers 8th -> 13th, Wild Growth 7th -> 11th.


## 6. Matchup matrix

### Matchup matrix — row deck's win rate vs column deck

| vs → | Bardic Flam | Magical Mus | Showstopper | Forager's T | Iron Chef | Scrumptious | Blades for  | Fury of the | Legion Bulw | Alchemical  | Arcane Acad | Elemental S | Black Sails | Dark Shadow | Death & Tax | Feral Pack | Trashfighte | Wild Growth |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Bardic Flames | 50 | **57** | **59** | **44** | **34** | **22** | **42** | **42** | **42** | **63** | **64** | **43** | **60** | **59** | 49 | **54** | **64** | **56** |
| Magical Music | **43** | 50 | **46** | **58** | 50 | **38** | **45** | 52 | 51 | 49 | **45** | **30** | **55** | 53 | 48 | **45** | **57** | 48 |
| Showstoppers | **41** | **54** | 49 | **58** | **44** | **40** | **40** | **43** | **43** | **56** | **55** | **35** | 49 | **44** | **42** | **44** | **60** | 48 |
| Forager's Table | **56** | **42** | **42** | 54 | **40** | **43** | **27** | **29** | **26** | **54** | 49 | **41** | **39** | 48 | **37** | **40** | **43** | **39** |
| Iron Chef | **66** | 50 | **56** | **60** | 46 | 52 | **39** | **37** | **39** | **60** | **60** | **54** | 47 | **57** | **46** | 49 | 52 | 47 |
| Scrumptious Sizzle | **78** | **62** | **60** | **57** | 48 | 53 | **44** | **46** | **43** | **71** | **69** | **64** | **55** | **66** | 52 | **57** | **59** | 51 |
| Blades for Hire | **58** | **55** | **60** | **73** | **61** | **56** | 46 | 49 | **44** | **59** | **56** | **33** | **56** | **61** | **45** | **66** | **81** | **63** |
| Fury of the Empress | **57** | 48 | **57** | **71** | **63** | **54** | 51 | 49 | 53 | **55** | **55** | **38** | 50 | **57** | **42** | **62** | **70** | **64** |
| Legion Bulwark | **58** | 49 | **57** | **74** | **61** | **57** | **56** | 47 | 52 | 52 | 48 | **30** | 47 | **54** | **45** | **62** | **77** | **60** |
| Alchemical Chaos | **37** | 51 | **44** | **46** | **40** | **29** | **41** | **45** | 48 | 51 | 48 | **29** | 50 | 48 | **45** | **28** | **40** | **38** |
| Arcane Academy | **36** | **55** | **45** | 51 | **40** | **31** | **44** | **45** | 52 | 52 | 49 | **28** | **59** | **59** | **54** | **31** | **42** | **38** |
| Elemental Storm | **57** | **70** | **65** | **59** | **46** | **36** | **67** | **62** | **70** | **71** | **72** | 50 | **68** | **65** | **64** | 48 | **59** | **56** |
| Black Sails | **40** | **46** | 51 | **61** | 53 | **45** | **44** | 50 | 53 | 50 | **41** | **32** | 50 | **63** | **45** | **65** | **65** | **58** |
| Dark Shadows | **41** | 47 | **56** | 52 | **43** | **34** | **39** | **43** | **46** | 52 | **41** | **35** | **37** | 48 | **26** | **60** | **64** | **54** |
| Death & Taxes | 51 | 52 | **58** | **63** | **54** | 48 | **55** | **58** | **55** | **55** | **46** | **36** | **55** | **74** | 48 | **79** | **80** | **66** |
| Feral Pack | **46** | **55** | **56** | **60** | 51 | **43** | **34** | **38** | **38** | **72** | **69** | 52 | **35** | **40** | **21** | 52 | **60** | 50 |
| Trashfighters Fury | **36** | **43** | **40** | **57** | 48 | **41** | **19** | **30** | **23** | **60** | **58** | **41** | **35** | **36** | **20** | **40** | 49 | 50 |
| Wild Growth | **44** | 52 | 52 | **61** | 53 | 49 | **37** | **36** | **40** | **62** | **62** | **44** | **42** | **46** | **34** | 50 | 50 | **55** |

Bold = the whole 95% interval sits off 50% (a genuinely polarized matchup).

### Most polarized matchups (244 of 306 directed pairs are decided beyond their error bar)

| Winner | Loser | Win rate | 95% CI | Games |
|--------|-------|---------:|--------|------:|
| Blades for Hire | Trashfighters Fury | **80.6%** | 77.7–83.2 | 800 |
| Death & Taxes | Trashfighters Fury | **79.5%** | 76.6–82.2 | 800 |
| Death & Taxes | Feral Pack | **79.2%** | 76.3–81.9 | 800 |
| Scrumptious Sizzle | Bardic Flames | **77.8%** | 74.7–80.5 | 800 |
| Legion Bulwark | Trashfighters Fury | **77.0%** | 74.0–79.8 | 800 |
| Death & Taxes | Dark Shadows | **74.4%** | 71.2–77.3 | 800 |
| Legion Bulwark | Forager's Table | **74.1%** | 71.0–77.0 | 800 |
| Blades for Hire | Forager's Table | **73.2%** | 70.1–76.2 | 800 |
| Elemental Storm | Arcane Academy | **72.5%** | 69.3–75.5 | 800 |
| Feral Pack | Alchemical Chaos | **72.4%** | 69.2–75.4 | 800 |
| Fury of the Empress | Forager's Table | **71.4%** | 68.1–74.4 | 800 |
| Elemental Storm | Alchemical Chaos | **71.2%** | 68.0–74.2 | 799 |
| Scrumptious Sizzle | Alchemical Chaos | **70.9%** | 67.6–73.9 | 800 |
| Elemental Storm | Magical Music | **70.5%** | 67.2–73.6 | 800 |
| Fury of the Empress | Trashfighters Fury | **70.0%** | 66.7–73.1 | 800 |
| Elemental Storm | Legion Bulwark | **69.9%** | 66.6–73.0 | 800 |
| Feral Pack | Arcane Academy | **69.0%** | 65.7–72.1 | 800 |
| Scrumptious Sizzle | Arcane Academy | **68.8%** | 65.5–71.9 | 800 |
| Elemental Storm | Black Sails | **67.8%** | 64.4–70.9 | 800 |
| Elemental Storm | Blades for Hire | **67.1%** | 63.8–70.3 | 800 |

---

## 7. Static attribute breakdown

### Statlines (copy-weighted over all 40 cards)

| Deck | Guild | Creature HP | Atk-stance dmg | Def-stance shield | Dmg/phase | Median hit | Spawn cost | Win% |
|------|-------|------------:|---------------:|------------------:|----------:|-----------:|-----------:|-----:|
| Elemental Storm | Mages Guild | 90 | 122 | 83 | 122 | 4 | 44 | 60.9 |
| Death & Taxes | Shadow Legion | 102 | 108 | 68 | 108 | 4 | 44 | 58.1 |
| Scrumptious Sizzle | Gourmet Guild | 132 | 106 | 76 | 106 | 4 | 44 | 57.8 |
| Blades for Hire | Imperial Legion | 96 | 96 | 53 | 118 | 3 | 44 | 57.5 |
| Fury of the Empress | Imperial Legion | 99 | 91 | 60 | 113 | 3 | 44 | 55.8 |
| Legion Bulwark | Imperial Legion | 96 | 95 | 55 | 113 | 3 | 44 | 54.8 |
| Iron Chef | Gourmet Guild | 131 | 105 | 78 | 105 | 4 | 44 | 51.4 |
| Black Sails | Shadow Legion | 98 | 108 | 66 | 108 | 4 | 44 | 50.7 |
| Bardic Flames | Bards College | 98 | 92 | 61 | 102 | 4 | 44 | 50.3 |
| Feral Pack | Trashfighters | 80 | 75 | 61 | 89 | 3 | 44 | 48.2 |
| Wild Growth | Trashfighters | 78 | 65 | 56 | 75 | 2 | 44 | 47.8 |
| Magical Music | Bards College | 94 | 99 | 68 | 99 | 4 | 44 | 47.7 |
| Showstoppers | Bards College | 96 | 96 | 63 | 102 | 4 | 44 | 46.8 |
| Dark Shadows | Shadow Legion | 96 | 107 | 66 | 107 | 4 | 44 | 45.3 |
| Arcane Academy | Mages Guild | 92 | 121 | 81 | 121 | 4 | 44 | 44.7 |
| Alchemical Chaos | Mages Guild | 92 | 121 | 77 | 121 | 4 | 44 | 41.6 |
| Forager's Table | Gourmet Guild | 128 | 100 | 78 | 100 | 4 | 44 | 40.8 |
| Trashfighters Fury | Trashfighters | 81 | 76 | 58 | 92 | 2 | 44 | 39.9 |

### Keyword tech density (copy-weighted)

| Deck | Guild | Defensive | Offensive | HP-scalers | Sustain | Auras | Win% |
|------|-------|----------:|----------:|-----------:|--------:|------:|-----:|
| Elemental Storm | Mages Guild | 34 | 12 | 0 | 1 | 4 | 60.9 |
| Death & Taxes | Shadow Legion | 11 | 24 | 0 | 0 | 5 | 58.1 |
| Scrumptious Sizzle | Gourmet Guild | 15 | 0 | 0 | 6 | 0 | 57.8 |
| Blades for Hire | Imperial Legion | 12 | 16 | 0 | 0 | 7 | 57.5 |
| Fury of the Empress | Imperial Legion | 11 | 12 | 0 | 0 | 14 | 55.8 |
| Legion Bulwark | Imperial Legion | 11 | 13 | 0 | 0 | 12 | 54.8 |
| Iron Chef | Gourmet Guild | 13 | 0 | 0 | 5 | 0 | 51.4 |
| Black Sails | Shadow Legion | 13 | 23 | 0 | 0 | 2 | 50.7 |
| Bardic Flames | Bards College | 16 | 3 | 0 | 0 | 0 | 50.3 |
| Feral Pack | Trashfighters | 16 | 10 | 4 | 7 | 1 | 48.2 |
| Wild Growth | Trashfighters | 13 | 8 | 7 | 14 | 0 | 47.8 |
| Magical Music | Bards College | 17 | 8 | 0 | 1 | 3 | 47.7 |
| Showstoppers | Bards College | 16 | 9 | 0 | 0 | 0 | 46.8 |
| Dark Shadows | Shadow Legion | 15 | 30 | 0 | 0 | 2 | 45.3 |
| Arcane Academy | Mages Guild | 36 | 10 | 0 | 1 | 3 | 44.7 |
| Alchemical Chaos | Mages Guild | 37 | 12 | 0 | 1 | 1 | 41.6 |
| Forager's Table | Gourmet Guild | 10 | 3 | 0 | 9 | 0 | 40.8 |
| Trashfighters Fury | Trashfighters | 13 | 7 | 3 | 6 | 1 | 39.9 |

### Offensive element mix and defensive coverage

| Deck | Attack elements (share of damage) | Melee% | RESIST covers | RESIST_ALL | Antidote | Mean dodge | Win% |
|------|-----------------------------------|-------:|---------------|-----------:|---------:|-----------:|-----:|
| Elemental Storm | Storm 38%, Fire 34%, Frost 25% | 0% | Fire×3, Storm×3, Frost×3, Magic×12 | 0 | 0 | 0% | 60.9 |
| Death & Taxes | Physical 36%, Shred 27%, Poison 23% | 95% | – | 0 | 0 | 5% | 58.1 |
| Scrumptious Sizzle | Fire 54%, Physical 42%, Poison 5% | 95% | – | 0 | 0 | 5% | 57.8 |
| Blades for Hire | Physical 82%, Magic 9%, Fire 8% | 67% | – | 0 | 0 | 0% | 57.5 |
| Fury of the Empress | Physical 90%, Magic 10% | 76% | – | 0 | 0 | 1% | 55.8 |
| Legion Bulwark | Physical 82%, Magic 9%, Fire 8% | 62% | – | 0 | 0 | 0% | 54.8 |
| Iron Chef | Physical 60%, Fire 40% | 100% | Physical×1 | 0 | 0 | 4% | 51.4 |
| Black Sails | Shred 38%, Physical 31%, Poison 26% | 91% | – | 0 | 0 | 7% | 50.7 |
| Bardic Flames | Fire 45%, Physical 37%, Magic 18% | 53% | – | 0 | 0 | 6% | 50.3 |
| Feral Pack | Physical 47%, Poison 27%, Sanguine 27% | 96% | – | 0 | 0 | 4% | 48.2 |
| Wild Growth | Physical 46%, Sanguine 23%, Poison 18% | 91% | – | 0 | 0 | 4% | 47.8 |
| Magical Music | Physical 45%, Magic 31%, Fire 23% | 45% | – | 0 | 0 | 4% | 47.7 |
| Showstoppers | Physical 52%, Fire 27%, Magic 21% | 58% | – | 0 | 0 | 5% | 46.8 |
| Dark Shadows | Physical 31%, Poison 29%, Shred 29% | 95% | – | 0 | 0 | 8% | 45.3 |
| Arcane Academy | Frost 31%, Fire 28%, Storm 26% | 0% | Fire×3, Storm×3, Frost×3, Magic×13 | 0 | 2 | 2% | 44.7 |
| Alchemical Chaos | Storm 31%, Frost 28%, Fire 21% | 0% | Fire×3, Storm×3, Frost×3, Magic×11 | 0 | 2 | 2% | 41.6 |
| Forager's Table | Physical 56%, Fire 30%, Frost 9% | 95% | Physical×1 | 0 | 0 | 4% | 40.8 |
| Trashfighters Fury | Physical 45%, Poison 22%, Sanguine 20% | 100% | – | 0 | 0 | 4% | 39.9 |

---

## 8. Match telemetry

### Match telemetry, summed over each deck's player-seat games

| Deck | Dmg dealt | Dmg taken | Resisted | Healing | Kills | Losses | Dodges | Stuns |
|------|----------:|----------:|---------:|--------:|------:|-------:|-------:|------:|
| Elemental Storm | 384,900 | 355,927 | 21,877 | 3,616 | 91,058 | 78,537 | 0 | 5,231 |
| Death & Taxes | 500,204 | 535,832 | 109,210 | 11,276 | 86,048 | 81,230 | 10,501 | 7,637 |
| Scrumptious Sizzle | 485,122 | 512,668 | 38,784 | 36,636 | 87,408 | 72,562 | 12,451 | 5,050 |
| Blades for Hire | 367,647 | 368,706 | 20,084 | 4,320 | 94,115 | 80,988 | 0 | 9,786 |
| Fury of the Empress | 371,125 | 361,902 | 19,936 | 4,122 | 76,821 | 67,538 | 2,225 | 8,914 |
| Legion Bulwark | 391,209 | 445,997 | 39,784 | 4,263 | 83,620 | 70,729 | 0 | 10,700 |
| Iron Chef | 528,579 | 661,721 | 62,135 | 41,410 | 79,424 | 74,907 | 9,100 | 9,332 |
| Black Sails | 500,722 | 493,042 | 100,412 | 11,307 | 75,847 | 80,524 | 18,703 | 8,135 |
| Bardic Flames | 500,806 | 424,773 | 32,760 | 0 | 97,760 | 90,428 | 10,274 | 4,565 |
| Feral Pack | 421,561 | 341,018 | 0 | 17,673 | 79,106 | 77,979 | 6,243 | 11,124 |
| Wild Growth | 428,236 | 359,787 | 56,012 | 42,057 | 67,725 | 71,612 | 6,393 | 12,854 |
| Magical Music | 545,323 | 466,773 | 94,906 | 16,124 | 80,899 | 83,734 | 6,322 | 16,531 |
| Showstoppers | 626,469 | 476,684 | 50,891 | 0 | 91,824 | 96,719 | 9,259 | 26,404 |
| Dark Shadows | 446,564 | 510,897 | 98,295 | 9,544 | 88,696 | 95,678 | 30,237 | 8,765 |
| Arcane Academy | 434,946 | 471,612 | 56,310 | 19,542 | 76,431 | 89,399 | 7,637 | 5,797 |
| Alchemical Chaos | 418,245 | 469,386 | 117,522 | 11,522 | 72,133 | 86,546 | 9,361 | 7,214 |
| Forager's Table | 481,269 | 612,808 | 50,861 | 41,308 | 72,021 | 81,508 | 9,817 | 14,812 |
| Trashfighters Fury | 437,451 | 345,169 | 143 | 15,545 | 69,048 | 83,299 | 6,711 | 11,577 |

---

## 9. Reproducing this

```bash
# Static per-deck metrics
godot --headless --script tools/tcg_sim/deck_stats.gd

# Full sweep: 324 ordered pairs x 400 games, sharded 12 ways (~20 min on 16 cores)
rm -f tools/tcg_sim/out/results_*.json tools/tcg_sim/out/merged.json   # stale shards WILL silently merge
for i in $(seq 0 11); do
  godot --headless --script tools/tcg_sim/sim_matches.gd -- \
    --games=400 --seed=20250 --shard=$i --shards=12 \
    --out=res://tools/tcg_sim/out/results_$i.json &
done; wait

python3 tools/tcg_sim/merge_results.py
python3 tools/tcg_sim/report_tables.py
```

**Clear `out/results_*.json` first.** `merge_results.py` globs whatever is present, so a leftover
shard from an earlier round merges in silently and corrupts the totals with numbers from a
different engine. This bit during round 7 setup — eight pre-aura shards were sitting in `out/`.

---

## 10. Engine invariants established by this audit

Carried forward from round 6, plus one new entry.

- **R7-A — Game state must not live in a repaint.** Aura recomputation *and* the shield
  reconciliation that follows it sat in `GameBoardController`, so a UI refresh mutated the match
  and a headless match never got the mechanic at all. Anything that changes `current_shield`,
  cached bonuses or board awareness belongs in `TCGBoardState`/`TCGMatchManager`. The tell was
  available for six rounds and nobody looked: a function named `reconcile_aura_shields()` living
  in a class named `GameBoardController`.
- **Corollary — a simulator that silently omits a mechanic is worse than no simulator.** The sweep
  ran clean, produced tight confidence intervals, and was confidently wrong. Nothing in the output
  indicated auras were absent. Any future engine subsystem needs a positive assertion that the
  headless path exercises it.

---

## 11. Round 8 — ranked balance levers

**Do not act on these until the confound in §2 is separated.** Re-run with the AI threshold
reverted to attribute movement correctly; only then tune cards.

### R8-1 — Re-tune Imperial Legion against working auras *(56.8%, +8.8)*

Six rounds of compensating buffs were applied to a guild whose core mechanic was disabled. Fury of
the Empress (13 aura cards) and Legion Bulwark (11) are now 55.8% and 54.8%. The likely fix is
*removing* past compensation rather than adding a nerf.

> **Superseded by §12.4.** The compensation that exists is far too small to account for +8.8 —
> five cards across three decks, none of which is in the Exotic lists twice. Removing all of it
> is not a fix. §12.4 has the ledger and the levers that are actually load-bearing.

### R8-2 — Trashfighters is now the floor *(44.7%, −3.5)*

Trashfighters Fury sits at **39.9%**, the lowest single figure in the audit's history, and has one
aura card. It gained nothing from the fix while every opponent with auras got stronger.

### R8-3 — Elemental Storm is still first, and now uninteresting *(60.9%)*

Top deck for a seventh round, essentially unmoved (+0.6) because it barely uses auras. It is the
one pre-existing problem the aura fix did *not* touch, and the only round-6 lever still valid
as written.

### R8-4 — Prove the difficulty ladder

Tiers 3 and 4 are no longer bit-identical, but the simulator **cannot** rank them: both seats
share `--tier`. Add `--tier-a`/`--tier-b` to `sim_matches.gd` before claiming the ladder is
ordered. This is a measuring-instrument gap, not a game defect.

---

## 12. Round 8 lever analysis — which of rounds 1–6 has to be undone

Round 7 established that rounds 1–6 were fitted to an engine missing a mechanic. It did not
establish *which* of those tunings are now wrong. This section does, by re-deriving the aura data
from the card files, mapping every tuning pass of rounds 1–6 onto the decks it touched, and
checking that mapping against the R7 result. It is **static analysis only** — no new sweep. The
sweep in §12.6 is still the gate on acting.

### 12.1 The round-7 regression re-verified (and two corrections)

Aura keyword instances re-counted directly from `shared/data/cards/s25/**` against the Exotic deck
lists, copy-weighted. The counts reproduce §7's "Auras" column exactly. **§3's "Aura cards" column
is wrong by one for both large Imperial decks** — Legion Bulwark is 12, not 11; Fury of the Empress
is 14, not 13. Use §7's numbers.

Regressing aura count against Δ R6→R7 over all 18 decks:

| Predictor | Pearson r | r² |
|---|---:|---:|
| Total aura instances | **+0.919** | 0.844 |
| Broadcast auras only (VALOR / INSPIRE / RALLY) | +0.876 | 0.768 |
| Self auras only (FORMATION / COMMAND / COMPANION / MAGIC_CIRCLE / ENERGY_SIPHON) | +0.844 | 0.712 |
| **2×broadcast + 1×self** | **+0.945** | **0.893** |

The audit's r = 0.901 is confirmed and is if anything an understatement. The refinement matters:

**A broadcast aura is worth roughly twice a self aura, per card.** The discriminating deck is
**Magical Music** — 3 aura instances, *all* broadcast (Minstrel Austin VALOR+INSPIRE, Minstrel
Libby VALOR), zero self-auras, and it gained **+4.3**, more than Blades for Hire gained on 7.
Nothing else in the dataset separates the two aura families.

| Deck | R6 | R7 | Δ | broadcast | self |
|---|---:|---:|---:|---:|---:|
| Legion Bulwark | 42.7 | 54.8 | **+12.1** | 3 | 9 |
| Fury of the Empress | 47.9 | 55.8 | **+7.9** | 3 | 11 |
| Magical Music | 43.4 | 47.7 | **+4.3** | 3 | 0 |
| Blades for Hire | 54.0 | 57.5 | +3.5 | 1 | 6 |
| Death & Taxes | 56.4 | 58.1 | +1.7 | 0 | 5 |
| Elemental Storm | 60.3 | 60.9 | +0.6 | 0 | 4 |
| Black Sails | 50.9 | 50.7 | −0.2 | 0 | 2 |
| Arcane Academy | 45.7 | 44.7 | −1.0 | 0 | 3 |
| Dark Shadows | 46.8 | 45.3 | −1.5 | 0 | 2 |
| Forager's Table | 42.4 | 40.8 | −1.6 | 0 | 0 |
| Scrumptious Sizzle | 59.5 | 57.8 | −1.7 | 0 | 0 |
| Trashfighters Fury | 42.3 | 39.9 | −2.4 | 0 | 1 |
| Bardic Flames | 52.7 | 50.3 | −2.4 | 0 | 0 |
| Feral Pack | 50.9 | 48.2 | −2.7 | 0 | 1 |
| Iron Chef | 55.2 | 51.4 | −3.8 | 0 | 0 |
| Alchemical Chaos | 45.5 | 41.6 | −3.9 | 0 | 1 |
| Wild Growth | 52.1 | 47.8 | −4.3 | 0 | 0 |
| Showstoppers | 51.2 | 46.8 | −4.4 | 0 | 0 |

### 12.2 What the aura package is actually worth

Sizing it on Legion Bulwark's cheapest body makes the +12.1 unsurprising. **Recruit** is printed
2 HP / 2 ATK / 0 DEF, ×5 in the deck, with FORMATION on the passive slot:

| Recruit, DEFENSE stance, between two allies, Empress Rachel alive | |
|---|---:|
| printed defense | 0 |
| "Iron Discipline" defense ability | +1 |
| FORMATION (2 adjacent allies) | +2 |
| INSPIRE (Rachel) | +1 |
| **shield, refreshed every DRAW phase** | **4** |
| **effective HP on a 2 HP body** | **6 (3× printed)** |

| Recruit, ATTACK stance, both VALOR Icons alive | |
|---|---:|
| printed attack | 2 |
| "Charge" attack ability | +1 |
| VALOR ×2 (Royal General Daniel + Royal Captain Tony) | +2 |
| **damage** | **5** — against a tier median hit of 3–4 |

And **Empress Rachel** is the uncapped case. COMMAND grants +1 damage per friendly MINION with no
ceiling, on a body BODY_DOUBLE makes untargetable while any ally lives, on a board of
`FRONT_ROW_SIZE 9 + BACK_ROW_SIZE 4 = 13` slots. Eight minions out is attack 2 + 8 + 2 (VALOR) =
**12**, unkillable. This is the single most scalable line in the tier and it has never been
measured before round 7.

Note also that the aura magnitudes are **hardcoded in `AuraCalculator`, not read from the card**.
Rachel's INSPIRE ability carries `shield_modifier = 4` in her `.tres`; the aura broadcasts +1. The
printed number is only her own DEFENSE-stance self-buff. Any tuning of VALOR/INSPIRE/FORMATION is a
code edit in `icons_tcg/scripts/effects/aura_calculator.gd`, not a data edit — and it moves every
deck in every season at once.

### 12.3 The contamination ledger

Four bulk tuning passes ran across rounds 1–6. Copies affected are counted against the Exotic deck
lists as they stand today.

| Pass | Direction | Decks hit (copies) | Aura density of those decks | Verdict |
|---|---|---|---|---|
| Shadow rebuild (r3/r4) | large buff | Death & Taxes (29), Dark Shadows (28), Black Sails (27) | D&T 5, others 2 | **Partly contaminated** — see 12.5.2 |
| Gourmet attack pass (r6) | buff | Iron Chef (12), Forager's Table (11), Scrumptious Sizzle (9) | all 0 | **Contaminated** — sized against a field 9 points softer than the real one |
| Mages nerf pass (r5/r6) | nerf | Elemental Storm (14), Arcane Academy (11), Alchemical Chaos (11) | 4 / 3 / 1 | **Failed at its target, hit two bystanders** — see 12.5.5 |
| Trashfighters HP nerf (r2) | nerf | all three TF decks (8 each) | ≤1 | **Contaminated** — see 12.5.4 |

The general shape: **every pass was calibrated against a field in which Imperial Legion was ~9
points weaker than it truly is, and in which Death & Taxes' five FORMATION bodies were vanilla.**
Buffs handed out to "catch up" to that field are now too large; nerfs handed out for beating it are
now too large in the other direction.

### 12.4 Imperial Legion — R8-1 is prescribing a fix that does not exist

The compensating buffs actually applied to Imperial Legion, in full:

| Change | Where it lands in the Exotic tier |
|---|---|
| Fortify: +3 SHD / 1 turn → **50% damage resist / 2 turns** | 1 copy in Legion Bulwark, 1 in Fury. Not in Blades. |
| Rally the Banner: 1 turn → 2 turns | 1 copy in each of the three decks |
| Conscription: 1 turn → 2 turns | 3 copies in Fury only |
| Appa Goldfang +1 ATK, Beast Tamer Jason +1 ATK | **neither card is in any Exotic Imperial deck** — they belonged to `imperial_managerie`, which Legion Bulwark replaced |

That is **five relevant copies spread over three 40-card decks**. Reverting all of it will not move
Imperial Legion 6.8 points, and Blades for Hire (57.5%) would lose exactly one special's duration.
R8-1's "removing past compensation rather than adding a nerf" is not available as stated.

The load-bearing levers are the aura numbers themselves, in `AuraCalculator`, ordered by how much
they differentiate Imperial from the rest of the tier:

1. **COMMAND is uncapped.** `bonuses["damage"] += 1` per living friendly MINION, no ceiling, on a
   13-slot board. Cap it (+4 is the whole rest of the tier's median-hit range) or make it count
   only front-row minions, as RALLY already does. Affects Empress Rachel — Fury and Bulwark, not
   Blades. This is the most surgical lever available and it targets the two decks that moved most.
2. **VALOR and INSPIRE stack additively per broadcaster with no diminishing return.** Two VALOR
   Icons is a flat +2 damage on every body a deck ever plays. Making the second and subsequent
   broadcasters of the same keyword worth less — or capping the stat at +1 per keyword regardless
   of source count — hits Fury, Bulwark and Magical Music, which are exactly the three decks the
   broadcast/self split in 12.1 identifies.
3. **FORMATION is +1 shield per adjacent ally, capped at +2, on bodies whose printed defense is
   0.** On a 2 HP Recruit that is a tripling. +1 max, or scaling it off printed defense rather
   than granting flat, is the blunt version.

Do these **before** touching the specials. Fortify's rework and the two duration extensions are
real compensation and should come back off, but they are a rounding error next to the above and
reverting them alone will read as "we did nothing."

### 12.5 The outstanding decks, one at a time

Eleven of eighteen decks sit outside 46–55%. Each entry names the mechanism, whether the aura fix
caused it, and the specific lever.

#### 12.5.1 Elemental Storm — 60.9%, 1st for seven rounds *(not aura-related)*

The only top deck the aura fix did not touch (+0.6). Its mechanism is an asymmetry no round has
ever addressed: **Elemental Storm deals 0% of its damage in melee and carries 12 ELEMENTAL_PARRY
instances.** `_resolve_attack` step 14 fires only on melee attacks, so every melee deck in the tier
— Iron Chef 100%, Trashfighters Fury 100%, Feral Pack 96%, Death & Taxes 95%, Scrumptious Sizzle
95%, Dark Shadows 95%, Black Sails 91%, Wild Growth 91% — pays 1 damage **plus an element stack**
per swing, and Elemental Storm never pays it back. It takes the least damage in the tier (355,927)
and posts the best K/L (1.16).

Stat nerfs are proven not to work here: the Mages pass already removed 14 copies' worth from this
deck across rounds 5–6 and it moved −0.8 total, then recovered to 60.9%. **Do not add a fourth stat
nerf.** The levers that address the actual mechanism:

- **(a)** Gate ELEMENTAL_PARRY's *stack* application on the parrier being in DEFENSE stance. The 1
  reflected damage is trivial; the stack is what compounds into burn/frost/storm ticks. Currently
  free in both stances.
- **(b)** Drop the stack entirely, keep the reflect.
- **(c)** Deck-list: 9 of the 12 instances are Flame/Frost/Storm Elemental ×3 each. Trimming the
  Elemental count also trims the deck's defensive floor.

(a) is the recommended first cut — it costs the deck nothing while it is attacking, which is the
half of the game that should be a real choice.

#### 12.5.2 Death & Taxes — 58.1%, 2nd *(double-dipped)*

29 of its 40 cards were touched by the Shadow rebuild that took the guild from 27.4% to 51.5%. That
rebuild is not the problem — the guild average is fine and Black Sails (50.7%) and Dark Shadows
(45.3%) prove the buff was correctly sized for two of the three decks. **The problem is one card.**

`sl_skeleton_warrior` went vanilla 1/1 → **2/2 + PARRY + HEX element**, and it was already carrying
FORMATION. It was buffed on the measured assumption that its FORMATION did nothing. Copy counts:

| Deck | Skeleton Warriors | R7 |
|---|---:|---:|
| Death & Taxes | **5** | 58.1% |
| Black Sails | 2 | 50.7% |
| Dark Shadows | 2 | 45.3% |

The ordering of the three Shadow decks is the ordering of their Skeleton Warrior counts. This is the
cleanest single-card contamination in the audit.

**Lever:** revert Skeleton Warrior's PARRY grant. Keep the 2/2 and the HEX element — those were
sized against a real absence. PARRY on a FORMATION body means a 2 HP minion behind 2–3 aura shield
that also counter-attacks every melee swing, which is Legion Bulwark's Recruit with a reflect
stapled on. Secondary lever: Eclipse (+2 DMG → +2 DMG/+2 DEF, Shadow/Undead only) at 3 copies in
Death & Taxes and Black Sails — note Dark Shadows runs zero, see 12.5.9.

#### 12.5.3 Scrumptious Sizzle — 57.8%, 3rd *(over-buffed against a soft field)*

Zero auras, lost 1.7 to a field that got harder, and still 3rd. It beats Elemental Storm **64-36**
and is the only deck in the tier that does — Elemental Storm's single worst matchup, in every round
since the first. It is a load-bearing check on the #1 deck and must not be nerfed carelessly:
weakening Sizzle is indirectly a buff to Elemental Storm.

The contaminated lever is the Gourmet attack pass: 9 affected copies, of which **Line Cook ×4 at
+2 attack** is the largest per-copy buff handed out in any round of this audit.

**Lever:** Line Cook +2 → +1. **Caution — this is a guild-wide lever, not a deck lever:** Iron Chef
runs 5 and Forager's Table runs 4, so it costs Iron Chef (51.4%) more than it costs Sizzle and it
drives Forager's Table (40.8%) further into the floor. Pull it only bundled with 12.5.6.

#### 12.5.4 Trashfighters Fury — 39.9%, 18th, lowest figure in the audit's history

One aura instance. Gained nothing from the fix and lost 2.4 as everything around it gained. It
carries 8 copies of the round-2 HP nerf, and **that nerf was justified by Trashfighters' 60.9% in
round 1 — a number measured with Imperial Legion's entire mechanic switched off.** Trashfighters'
top-guild status in round 1 was partly an artefact.

Its two worst cells are 19-81 into Blades for Hire and 20-80 into Death & Taxes: the deck the aura
fix promoted, and the deck the Shadow rebuild built. It is losing to the two contaminations at once.

**Levers, in order:**

1. Revert the round-2 −1 HP on the five ICONs this deck runs: Chef Ironhide 7→8, Ranger Matt 7→8,
   Recycler Julia 7→8, Recycler Angie 5→6, Recycler Crow 5→6.
2. Armored Wolf (×3) lost **Frenzy (+1 speed)** for Blood Bite in the same window. Speed is the
   stat a low-printed-damage deck converts into turns; the swap traded its scaling for a flat
   lifesteal. Reconsider it — Feral Pack and Wild Growth run 3 copies each too.

Both are pure reverts of a nerf fitted to a broken measurement, so they carry the least risk of any
lever in this section.

#### 12.5.5 Alchemical Chaos 41.6% and Arcane Academy 44.7% — the standing diagnosis is wrong

Round 1 blamed Arcane Academy's heal staves and Magic-resists. Rounds 5–6 applied a Mages stat
nerf. Neither worked, and the reason is that **the three Mages decks share nine Elemental copies
and six Novice copies — any change to the shared chassis moves all three by the same amount and
cannot separate them.** The pass hit Elemental Storm hardest (14 copies vs 11) and Elemental Storm
is still 1st. It succeeded only on the two decks it was not aimed at.

Reverting the shared half (Elementals back to 3 ATK / 100% proc, Misha's Amulet back to regen 3 /
dmg 3) re-buffs Elemental Storm by the same 9–10 copies, so it does not close the gap either. **The
separation is not in the stats. It is in the non-creature budget:**

| Deck | AoE damage specials | Damage staves | Pure-defence gear/specials | Kills | K/L |
|---|---:|---:|---:|---:|---:|
| Elemental Storm | **6** (Firestorm ×3, Thunderstorm ×2, Chain Lightning) | 6 | 0 | 91,058 | **1.16** |
| Arcane Academy | 3 (Blizzard ×2, Chain Lightning) | 4 (incl. Heal Staff) | 3 (Ring of Warding ×2, Arcane Barrier) | 76,431 | 0.85 |
| Alchemical Chaos | **2** (Chain Lightning, Thunderstorm) | 1 | **6** (Ring of Warding ×2, Rainbow Corset ×2, Arcane Barrier ×2) | 72,133 | **0.83** |

Alchemical Chaos carries the **most** defensive keywords in the tier (37) and still takes more
damage than Elemental Storm (469,386 vs 355,927), because defence it cannot convert just extends
the game. This is the same "pure sustain with no win condition" pathology round 1 identified in
Forager's Table, in a different guild.

**Lever for both: deck-list composition, not card stats.** Swap defensive gear and buff specials
for AoE damage — Alchemical Chaos giving up two of Ring of Warding / Rainbow Corset / Arcane
Barrier for Firestorm copies is the direct test. Six rounds of stat tuning have already
demonstrated that nothing on the shared chassis reaches these two decks.

#### 12.5.6 Forager's Table — 40.8%, 17th *(a slot conflict, not a number)*

Zero auras, and it is 26-74 into Legion Bulwark and 27-73 into Blades for Hire — its two worst
matchups are precisely the two decks the aura fix promoted. On top of that it paid round 6's
"recorded consequence": both Bakers lost **CHEF_MASTERY** (heal doubling) because `VITAL_GLUTEN`
took the one passive-ability slot. It recovered one doubler when Chef Liz gained CHEF_MASTERY in the
same pass, so the net is −1 heal-doubler on the tier's most sustain-dependent deck (9 sustain
keywords, 3 offensive).

**Lever:** this is a slot conflict, and the slot is the fix. `VITAL_GLUTEN` replaces printed attack
in ATTACK stance — it is an attack-ability effect wearing a passive's clothes. Moving it to the
attack-ability slot lets both Bakers keep CHEF_MASTERY and costs nothing else. Do this before
considering any stat change, and bundle it with 12.5.3 if the Line Cook revert goes ahead.

#### 12.5.7 Blades for Hire 57.5% / Fury of the Empress 55.8% / Legion Bulwark 54.8%

All three Imperial decks in the top six. Levers are in §12.4 — they are aura-code levers, not card
levers, and Blades for Hire (1 broadcast / 6 self) will move much less than the other two under the
COMMAND and VALOR/INSPIRE cuts, which is the correct differential: Blades was already 5th in round
6 without working auras.

#### 12.5.8 Iron Chef 51.4%, Wild Growth 47.8%, Showstoppers 46.8% — do not tune these yet

The three largest *losers* of round 7 (−3.8, −4.3, −4.4), all with zero auras. They did not get
worse; the field got better around them. If §12.4's Imperial cuts and 12.5.2's Skeleton Warrior
revert land, all three move back up without being touched. Round 6 made this exact mistake in
reverse with Legion Bulwark. **Leave them alone for one sweep.**

#### 12.5.9 Dark Shadows — 45.3%, 14th *(a matchup lever, not a power lever)*

Shadow's weakest, 26-74 into Death & Taxes — the worst intra-guild cell in the matrix. Two things
are specific to it:

- It is **the only Shadow deck with no Eclipse** (Death & Taxes and Black Sails run 3 each), so it
  missed the one Shadow-rebuild change that scales with board width.
- It sinks **29% of its damage into Poison** (Poison Cloud ×3, Poison Knives ×3) against a guild
  whose defining bodies are Undead, and `EffectElements.apply_element_stack` makes **UNDEAD immune
  to poison stacks outright**. Death & Taxes is 32% Undead (8 poison-immune bodies of 25) — the
  most in the tier. Roughly a third of Dark Shadows' offence is deleted in the matchup it loses
  worst, by rule, every game.

**Lever:** replace Poison Cloud ×3 with a non-poison AoE, or give it the Eclipse package. This is a
composition fix and needs no stat change and no aura change; it is independent of everything else
in this section and can be tested on its own.

### 12.6 Prerequisite before any of this is applied

Unchanged from §11's opening, and now more specific. The confound is
`AIPlayScorer.MIN_ACTION_SCORE = 0.0` (`icons_tcg/scripts/ai/ai_play_scorer.gd:54`, applied at line
113): actions scoring below it are dropped rather than deprioritised, which simultaneously switched
on the previously-inert negative `spawn_flat_adjust` weights for DEFENSIVE (−2) and COUNTERSTEAL
(−3). Setting it to a large negative value reproduces round-6 AI behaviour exactly.

Run the same seed and shard layout as §9 with `MIN_ACTION_SCORE = -999.0`. That sweep separates
"auras switched on" from "the AI stopped playing bad cards", and it is the only way to know how much
of the +12.1 / +7.9 / +4.3 is actually the mechanic. Everything in §12.5 is ranked on the assumption
that auras dominate; §12.1's r = 0.945 is strong evidence for that but it is a correlation across
18 points, not an experiment.

### 12.7 Two engine questions to settle first

Both sit directly on the keywords driving this round's movement, and both would bias the sweep.

1. **VALOR, INSPIRE and RALLY broadcast without an `is_alive()` check.**
   `AuraCalculator.get_aura_bonuses()` gates TENURE, PACK_LEADER, MAGIC_CIRCLE, ENERGY_SIPHON and
   COMMAND on `ally.is_alive()`; the three broadcast auras are checked with no such guard
   (`aura_calculator.gd:23–35`). Dead creatures are removed by `_cleanup_dead_creatures()`, which is
   called from eleven sites, so the window is short — but it is non-zero inside a combat
   resolution, and `refresh_all_auras()` grants **real `current_shield`** when effective shield
   grows. A dead INSPIRE carrier can hand out shield that outlives it. Either add the guard for
   consistency, or document why these three are deliberately exempt.
2. **Aura shield is re-granted on every board mutation, not just at DRAW.**
   `TCGBoardState.refresh_all_auras()` adds the delta to `current_shield` on growth and clamps on
   shrink. Shields already fully reset each DRAW phase via `reset_shields()`, so the intra-turn
   re-grant is additional. Spawning a body adjacent to a FORMATION creature whose shield has
   already been spent refills part of it mid-turn. With 8 FORMATION bodies and constant spawn/death
   churn, Legion Bulwark and Fury of the Empress are the two decks that trigger this most. Confirm
   whether that is intended before reading the sweep.

   *Question 1 is fixed (§13.1). Question 2 is still open.*

---

## 13. Round 8 — changes applied

Three changes, chosen to be **non-overlapping across guilds** so a single sweep can attribute each
one. Everything else in §12.5 was deliberately left alone: applying the whole list at once would
reproduce round 7's own mistake of moving two things and being unable to separate them.

### 13.1 Engine — dead broadcasters no longer broadcast *(bug fix)*

`AuraCalculator.get_aura_bonuses()` guarded TENURE, PACK_LEADER, MAGIC_CIRCLE, ENERGY_SIPHON and
COMMAND on `ally.is_alive()`. VALOR, INSPIRE and RALLY had no such guard. Dead creatures are cleared
by `TCGMatchManager._cleanup_dead_creatures()`, which runs at phase boundaries — so a creature
killed mid-combat still occupies its board slot when `_handle_creature_death()` marks auras dirty
and `refresh_all_auras()` recomputes. For that window the corpse kept broadcasting, and because
`refresh_all_auras()` commits a grown effective shield straight to `current_shield`, **a dead
INSPIRE carrier handed out real armour that outlived it.**

A single `if not ally.is_alive(): continue` at the top of the ally loop covers all three. The same
guard was mirrored into `get_aura_entries()` (the display path) so the hover panel and the combat
maths cannot disagree, and the now-redundant inline `is_alive()` on the TENURE arm was dropped.

Expected direction: a small nerf to Fury of the Empress, Legion Bulwark and Magical Music — the
three decks carrying broadcast auras. Magical Music is the cleanest read, since it carries *only*
broadcast auras and nothing else in this round touches it.

### 13.2 Data — Skeleton Warrior loses PARRY *(§12.5.2)*

`sl_skeleton_warrior`'s defense ability reverts to its pre-rebuild **"Bone Shield"** (+2 SHD, no
keyword) and PARRY comes off its keyword list. The 2/2 statline and the HEX attack element stay —
those were sized against a real absence. PARRY was granted during the Shadow rebuild on the measured
assumption that the card's FORMATION did nothing.

The revert is self-targeting by copy count:

| Deck | PARRY bodies before | after | R7 |
|---|---:|---:|---:|
| Death & Taxes | 7 | **2** | 58.1% |
| Black Sails | 7 | 5 | 50.7% |
| Dark Shadows | 6 | 4 | 45.3% |

It takes five PARRY bodies off the 2nd-place deck and two off each of the others, which is the
ordering the guild needs.

### 13.3 Data — Appa Goldfang + Beast Tamer Jason seeded into Legion Bulwark

§12.4 found that the +1 ATK buff both cards received as Imperial compensation landed in **no Exotic
deck at all** — they belonged to `imperial_managerie`, which Legion Bulwark replaced. Both are RARE
Icons, and every Imperial Exotic deck runs exactly two RARE Icon slots, so seeding the pair means
replacing a deck's whole RARE Icon package. Legion Bulwark takes it as the successor to the deck
they were built for.

| | Out | In |
|---|---|---|
| RARE Icon | Royal Captain Tony — 8hp/3atk, VALOR + PARRY | Appa Goldfang — 8hp/3atk, COMPANION→Jason |
| RARE Icon | Mercenary Charlie — 8hp/3atk, Duelist | Beast Tamer Jason — 6hp/3atk, BEAST_WHISPERER |

**Printed** statline in and out is identical (16 HP / 6 ATK), and the aura package moves
**broadcast 3 → 2** (losing a VALOR carrier) and **self 9 → 10** (Appa's COMPANION activates, since
its `companion_partner_ids` names Jason and both are now in the list), for 12 instances either way.

> **Correction, written after the sweep.** Describing this as "statline-neutral, a net cut of one
> broadcast-unit" was wrong, and it materially understated the change. Printed HP/ATK match, but
> the *attack-ability damage modifiers* do not: Tony +4 and Charlie +3 out, Appa +2 and Jason +2
> in — a drop of **3 effective ATTACK-stance damage**. The swap also removed **both PARRY carriers
> and the deck's only DUELIST** along with the VALOR. This is a bundle of four changes, not a
> targeted aura trim, and §14.2 is why that matters.

Deck legality re-verified via `deck_stats.gd`: 40 cards, 5 Icons / 20 Minions / 7 Gear / 8 Specials,
3 EXOTIC + 2 RARE Icons.

It also activates COMPANION on a pairing that had never been playable in the Exotic tier. Note that
**PACK_LEADER still has no shipped carrier** — Beast Tamer Jason carries BEAST_WHISPERER, not
PACK_LEADER, so `AuraCalculator`'s comment to that effect remains accurate.

### 13.4 Explicitly not changed this round

COMMAND's uncapped scaling, VALOR/INSPIRE additive stacking, FORMATION's magnitude,
ELEMENTAL_PARRY's melee asymmetry, the Line Cook attack revert, the Trashfighters HP reverts, the
`VITAL_GLUTEN` slot move, and the Alchemical Chaos / Arcane Academy / Dark Shadows composition
changes. All remain as specified in §12.5 and are candidates for round 9, ranked by what this
sweep shows.

The §12.6 control sweep (`MIN_ACTION_SCORE = -999.0`, no card changes) has **not** been run either.
It is still the only way to separate round 7's aura effect from its AI-threshold confound.

---

## 14. Round 8 results

Same sweep as §9 — seed 20250, 18 decks, 324 ordered pairs, 400 games each = **129,600 matches**,
12 shards, difficulty tier 2, Godot 4.7.1. Timeout rate **0.0000**; player-seat win rate
**0.5023 [0.500, 0.505]** — no seat bias.

**The mean win rate across all 18 decks moved by −0.01 points.** Field drift is nil, so raw deltas
*are* field-relative deltas and every movement below attributes directly.

### 14.1 The tier is meaningfully flatter

| | R6 (broken engine) | R7 | **R8** |
|---|---:|---:|---:|
| Guild band | 4.7 | 12.1 | **6.2** |
| Deck spread | 18.1 | 21.0 | **19.4** |

The guild band halved. Unlike round 6's 4.7 — which was an artefact of the mechanic that most
differentiates the guilds being switched off — this one is measured on an engine where auras work.

| Guild | R7 | R8 | Δ |
|---|---:|---:|---:|
| Imperial Legion | 56.8% | **53.1%** | −3.7 |
| Gourmet Guild | 50.0% | **51.6%** | +1.6 |
| Shadow Legion | 51.5% | **49.8%** | −1.7 |
| Bards College | 48.1% | **49.3%** | +1.2 |
| Mages Guild | 48.9% | **49.3%** | +0.4 |
| Trashfighters | 44.7% | **46.9%** | +2.2 |

### 14.2 Per-change attribution

| Deck | R7 | R8 | Δ | Changed by |
|---|---:|---:|---:|---|
| Legion Bulwark | 54.8 | **42.4** | **−12.4** | aura fix + Appa/Jason swap |
| Death & Taxes | 58.1 | **54.3** | **−3.8** | Skeleton Warrior PARRY (5 copies) |
| Black Sails | 50.7 | **50.1** | −0.6 | Skeleton Warrior PARRY (2 copies) |
| Dark Shadows | 45.3 | **45.1** | −0.2 | Skeleton Warrior PARRY (2 copies) |
| Fury of the Empress | 55.8 | **56.7** | +0.9 | aura fix only |
| Magical Music | 47.7 | **48.4** | +0.7 | aura fix only |
| *(12 untouched decks)* | | | +0.2 … +2.7 | — |

**13.2 (Skeleton Warrior) landed exactly as designed.** −3.8 / −0.6 / −0.2 against copy counts of
5 / 2 / 2 is close to linear in copies. Death & Taxes drops 2nd → 5th and Shadow Legion returns to
49.8%, without disturbing the guild rebuild that took it from 27.4%.

**13.1 (the aura corpse bug) is a correctness fix, not a balance lever.** The two decks touched by
it and nothing else both went *up* slightly (Fury +0.9, Magical Music +0.7) — the broadcast window
between a death and the next `_cleanup_dead_creatures()` was real but small. Worth having; it is
not a tuning knob. This is the useful negative result of the round.

**13.3 (Appa/Jason) massively overcorrected.** Netting out the ≈+0.8 the aura fix contributes,
the swap alone is worth roughly **−13 points**, and Legion Bulwark falls 6th → 16th. Per the
correction in §13.3, this was never the clean single-variable test it was written up as: the swap
removed a VALOR carrier, **both** PARRY carriers, the only DUELIST, and 3 points of effective
ATTACK-stance damage, all at once. The sweep cannot say how that −13 divides among them.

What it *does* establish is a bound: the Imperial aura package is not load-bearing on statlines.
Legion Bulwark's printed HP/ATK were held constant and it still lost 12.4 points, so its round-7
strength lived in keywords, not bodies — which is the direction §12.4 argued, arrived at by a
route too blunt to quantify.

### 14.3 §12.5.8 predicted correctly

The three decks flagged as "do not tune these yet — they did not get worse, the field got better
around them" all recovered without being touched: **Iron Chef +1.3, Wild Growth +1.3, Showstoppers
+1.4.** So did the two floor decks: **Trashfighters Fury +2.7** (the round's largest gainer, still
untouched since round 2) and **Forager's Table +1.5**. Trashfighters is off the floor at 46.9%
with not one Trashfighters card modified.

### 14.4 Three problems this round created or exposed

1. **Legion Bulwark is over-nerfed at 42.4% (16th).** It loses **25-75 to Elemental Storm**, the
   worst cell in the matrix. This is round 6's Legion Bulwark reading again — but this time it is a
   real card change, not a measurement artefact, so it needs a real answer. See §15.
2. **Blades for Hire is now the Imperial problem deck at 59.0% (3rd), and was never touched.** It
   carries the guild's lightest aura package (1 broadcast / 6 self) and still beats Trashfighters
   Fury 81-19 and Forager's Table 73-27. Imperial remains the top guild at 53.1%.
3. **Alchemical Chaos is now last at 41.8%** and Elemental Storm is **still first at 61.2%, an
   eighth consecutive round**, lead now 1.9. Both are §12.5.5 / §12.5.1 — the two levers this round
   deliberately did not pull, and the two that no round has ever pulled.

---

## 15. Round 9 — ranked levers

1. **Undo the Legion Bulwark overcorrection by moving the Beast pair to Blades for Hire.** Restore
   Royal Captain Tony and Mercenary Charlie to Legion Bulwark, and seed Appa Goldfang + Beast Tamer
   Jason into **Blades for Hire** in place of Blademaster Rio + Mercenary Charlie instead. This
   keeps the pair in the tier, puts the disruption on the 59.0% deck rather than the 42.4% one, and
   is the better thematic fit (Blades already runs Lucy Furr). Expected to be much gentler than
   −13: Blades' single VALOR carrier is Royal General Daniel, who stays, so broadcast auras hold at
   1 and only the DUELIST package moves.
2. **Elemental Storm's ELEMENTAL_PARRY melee asymmetry** (§12.5.1, lever (a): gate the stack on
   DEFENSE stance). Eight rounds at #1, untouched by every lever tried so far, and three stat-nerf
   passes have already failed on it.
3. **Alchemical Chaos / Arcane Academy composition** (§12.5.5) — swap defensive gear and buff
   specials for AoE damage. Now the tier floor.
4. **The §12.6 control sweep** (`MIN_ACTION_SCORE = -999.0`) still has not been run.
5. Remaining §12.5 levers, unchanged: COMMAND's cap, VALOR/INSPIRE stacking, FORMATION magnitude,
   Line Cook, the Trashfighters HP reverts, the `VITAL_GLUTEN` slot move, Dark Shadows' poison.

**Do not tune Legion Bulwark's cards to fix (1).** The deck's numbers were correct two changes ago;
the fix is to reverse the change that broke it, not to compensate on top of it. That is the exact
mistake §12.3 catalogues four times over.

---

## 16. Round 9 — changes and results

Seed 20250, 12 shards, 129,600 matches. Timeout rate **0.0000**, player-seat **0.5009
[0.498, 0.504]**. Mean across 18 decks moved **+0.01**, so raw deltas are again field-relative.

### 16.1 Changes applied

| # | Change | Decks touched |
|---|---|---|
| 1 | Legion Bulwark: Appa + Jason **out**, Royal Captain Tony + Mercenary Charlie **back in** | Legion Bulwark |
| 2 | Blades for Hire: Blademaster Rio + Mercenary Charlie **out**, Appa + Jason **in** | Blades for Hire |
| 3 | Spellweaver Jess: Hexbolt +2→+3, Cleanse +2→+3 SHD, **Bind (STUN) → Spellweave (SPELLWEAVE)** | Alchemical Chaos, Elemental Storm |
| 4 | Alchemist Cadence: attack renamed Hexbolt, +2→+3 DMG, +2→+3 SHD, HP 9→8 | Alchemical Chaos, Arcane Academy |
| 5 | Alchemist Alicia: HP 6→7 | Alchemical Chaos, Arcane Academy |
| 6 | Enchanter Luke: Recharge +2→+3 SHD | Alchemical Chaos |

New keyword **SPELLWEAVE** (`SPELLWEAVE_DOUBLE_CHANCE_PCT = 50`): once per turn, rolled in the DRAW
phase before shields reset, the carrier's **active-stance ability numbers all double for that
round** — attack `damage_modifier`, defense `shield_modifier`, the element pips a landed proc
applies, and a CLEANSE ability's token count. Proc *chance* is untouched: the keyword doubles what
lands, not how often it lands.

Rolled per-turn rather than per-cast on purpose. `get_effective_attack()` and
`get_effective_shield()` are documented as pure reads that "touch no state and cache nothing", and
both the AI scorer and the card preview call them freely; a roll inside either would make the
displayed number disagree with the number the swing actually used. Non-carriers are explicitly
cleared each turn so a stripped keyword cannot leave a stale doubling latched on.

**Recorded consequence:** Spellweave displaced Bind in the one passive slot, so **Jess lost STUN**.
This is the same one-passive-per-card slot conflict that cost the Bakers CHEF_MASTERY in §12.5.6.

### 16.2 Results

| Deck | R8 | R9 | Δ | Changed by |
|---|---:|---:|---:|---|
| Legion Bulwark | 42.4 | **55.3** | **+12.9** | Tony + Charlie restored |
| Alchemical Chaos | 41.8 | **43.5** | +1.7 | Jess + Cadence + Alicia + Luke |
| Arcane Academy | 45.0 | **46.1** | +1.1 | Cadence + Alicia |
| Elemental Storm | 61.2 | **61.5** | +0.3 | Jess |
| *(13 untouched decks)* | | | −0.7 … +0.0 | — |
| Blades for Hire | 59.0 | **46.6** | **−12.4** | Rio + Charlie → Appa + Jason |

### 16.3 The prediction in §15 was wrong, and the way it was wrong is the finding

§15 argued the Beast-pair swap would be "much gentler than −13" on Blades for Hire, on the
reasoning that Legion Bulwark's −12.4 came substantially from losing a VALOR carrier, and Blades'
VALOR carrier (Royal General Daniel) was staying put.

Blades for Hire lost **−12.4** — the same figure, to one decimal place.

That is a near-perfect replication, and it falsifies the VALOR explanation outright:

| Deck | Icons removed | Broadcast auras lost | Δ |
|---|---|---:|---:|
| Legion Bulwark (R8) | Royal Captain Tony *(VALOR, PARRY)* + Mercenary Charlie *(PARRY, DUELIST)* | 1 | −12.4 |
| Blades for Hire (R9) | Blademaster Rio *(PARRY, DUELIST)* + Mercenary Charlie *(PARRY, DUELIST)* | **0** | −12.4 |

If VALOR carried the R8 loss, Legion Bulwark's drop would have exceeded Blades'. It did not. **The
constant across both is losing two PARRY/DUELIST Icon bodies and receiving Appa Goldfang + Beast
Tamer Jason in their place.**

The correct conclusion is therefore not about auras at all:

> **Appa Goldfang and Beast Tamer Jason are under-costed for the Exotic tier by roughly 6 win-rate
> points each, and the deficit travels with them.** Seeding them costs ~12.5 points wherever they
> go. There is no "right home" for them at their current numbers.

Against Rio and Charlie they give up both PARRY carriers and a DUELIST, and their attack modifiers
are +2/+2 against +3 and Rio's flurry. Appa's COMPANION only pays out while Jason is simultaneously
alive, which is a demanding condition for a +2.

This also supersedes §14.2's cautious reading. That section said the sweep "cannot say how that −13
divides among" VALOR, PARRY, DUELIST and the damage modifiers. Round 9 is the second data point
that separates them, and VALOR's share is ~0.

### 16.4 The Mages tuning moved the right decks, and moved them far too little

Alchemical Chaos **+1.7** (41.8 → 43.5, still 16th of 18). Arcane Academy **+1.1**. Elemental Storm
**+0.3** — the Spellweaver Jess leak into the tier's top deck was real but negligible, so the
shared-chassis concern raised before the sweep did not bite here.

Six card changes across four Icons, including a brand-new keyword, bought the target deck **1.7
points**. That is a direct confirmation of §12.5.5: *stat tuning on Mages Icons does not reach these
decks.* Alchemical Chaos still runs 2 AoE damage specials against Elemental Storm's 6, and still
spends six non-creature slots on Ring of Warding ×2, Rainbow Corset ×2 and Arcane Barrier ×2. Its
problem is that it cannot convert defence into kills, and no amount of +1 SHD addresses that.

### 16.5 Where the tier stands

| | R7 | R8 | **R9** |
|---|---:|---:|---:|
| Guild band | 12.1 | 6.2 | **6.8** |
| Deck spread | 21.0 | 19.4 | **19.8** |

Both metrics moved slightly the wrong way, because round 9 relocated a −12.4 problem rather than
solving it. Legion Bulwark is healthy again at 55.3%; Blades for Hire has taken its place at 46.6%
(13th).

**Elemental Storm is #1 for a ninth consecutive round at 61.5%**, and its lead over #2 has grown to
2.4. It is now the longest-standing unaddressed problem in the audit, and §12.5.1's
ELEMENTAL_PARRY lever has still never been pulled.

### 16.6 Round 10 levers

1. **Revert the Blades for Hire swap** — Rio + Charlie back in, Appa + Jason out. Per §16.3 there
   is no deck that can absorb the pair at their current numbers, so the only choices are to leave
   them out of the Exotic tier or to **buff the cards themselves** first (PARRY or comparable
   defensive tech, and attack modifiers at +3, would put them within reach of the RARE Icons they
   replace). Seeding them somewhere else a third time will cost ~12 points a third time.
2. **Elemental Storm's ELEMENTAL_PARRY** (§12.5.1 lever (a): gate the stack on DEFENSE stance).
   Nine rounds at #1. Every stat lever tried has failed; this mechanism has never been touched.
3. **Alchemical Chaos composition** (§12.5.5, now reinforced by §16.4) — swap defensive gear and
   buff specials for AoE damage. Stat tuning has now been empirically shown not to reach it.
4. Unchanged and still unrun: the §12.6 control sweep, COMMAND's cap, FORMATION magnitude, Line
   Cook, the Trashfighters HP reverts, the `VITAL_GLUTEN` slot move, Dark Shadows' poison.

---

## 17. Round 10 — the composition lever overshot by a factor of two

Seed 20250, 129,600 matches, timeout **0.0000**, player-seat **0.5015 [0.499, 0.504]**. Mean
across 18 decks moved **+0.00**, so raw deltas are field-relative.

### 17.1 Changes applied

| # | Change | Decks touched |
|---|---|---|
| 1 | Blades for Hire: Appa + Jason **out**, Blademaster Rio + Mercenary Charlie **back in** | Blades for Hire |
| 2 | Appa Goldfang: Gold Bite +2→+3, Thick Hide +2→+3 SHD | **none** (in no Exotic deck) |
| 3 | Beast Tamer Jason: Beast Whip → **Imperial Whip** +3; Trained Stance → **Heavy Armor** +3 SHD, 50% physical RESIST | **none** (in no Exotic deck) |
| 4 | Beast Tamer Sky: Beast Whip → **Cursed Whip** +3 SHRED @100%; Trained Stance → **Nightmist** +2 SHD, 30% dodge | Death & Taxes |
| 5 | Luna Bloodhound: Blood Bite +2→+3, Night Mist +1→+2 SHD | Death & Taxes |
| 6 | **COMPANION +2 → +3 DMG** (engine + 7 card descriptions) | Fury of the Empress, Blades for Hire, Legion Bulwark, Alchemical Chaos, Arcane Academy, Elemental Storm, Feral Pack, Trashfighters Fury |
| 7 | **Alchemical Chaos gear/specials rebalance** | Alchemical Chaos |

Changes 2 and 3 land in **no Exotic deck** — Appa and Jason were reverted out of Blades for Hire in
the same round they were buffed, so the sweep says nothing about whether the buffs closed the
~6-points-per-card deficit §16.3 measured. That question is still open and needs them seeded again
to answer.

### 17.2 Results

| Deck | R9 | R10 | Δ | Changed by |
|---|---:|---:|---:|---|
| **Alchemical Chaos** | 43.5 | **67.1** | **+23.6** | gear/specials rebalance |
| Blades for Hire | 46.6 | **56.0** | +9.4 | Rio + Charlie restored |
| Death & Taxes | 54.1 | 53.2 | −0.9 | Sky + Luna Bloodhound |
| Fury of the Empress | 56.5 | 55.0 | −1.5 | COMPANION +3 |
| Elemental Storm | 61.5 | 59.5 | −2.0 | COMPANION +3 (Stormy Darkcloud) |
| *(untouched field)* | | | −1.5 … −3.0 | — |

### 17.3 Alchemical Chaos is now broken

67.1%, **#1 by 7.6 points**, and its **worst matchup in the entire tier is 54%**. It beats all
seventeen other decks, including Elemental Storm 59-41 — the deck that had been #1 for nine
consecutive rounds. This is the largest single-round movement ever recorded in this document,
larger than round 7's aura fix.

| | R8 | R9 | **R10** |
|---|---:|---:|---:|
| Guild band | 6.2 | 6.8 | **13.6** |
| Deck spread | 19.4 | 19.8 | **27.5** |

Both metrics are now worse than round 7's, which was the round that discovered the engine had been
measuring the wrong game.

**The diagnosis in §12.5.5 was right; the dose was wrong.** The deck's problem genuinely was that it
could not convert defence into kills. But the fix left every one of its **37 defensive keywords —
the most in the tier — untouched** and bolted Elemental-Storm-grade offence on top: damage gear
2→4, AoE damage specials 2→5. The result is strictly better than Elemental Storm, which pays for
its damage with the tier's thinnest bodies. Alchemical Chaos now pays for nothing.

**One confound to name:** COMPANION +3 also lands in this deck (Luna Starpaw partners Spellweaver
Jess, and both are in the list). Since COMPANION +3 moved Fury of the Empress, Feral Pack and
Trashfighters Fury by roughly nothing (see 17.4), the gear/specials change is clearly dominant —
but the +23.6 is not a pure single-variable measurement.

### 17.4 COMPANION +2 → +3 did nothing measurable

Every deck carrying COMPANION moved within ±1 point of the field. Fury of the Empress −1.5 against
a −2.1 field mean is +0.6 relative for **two** COMPANION Icons; Feral Pack and Trashfighters Fury
(Chef Ironhide) came in at −2.3 and −2.2, i.e. dead on the field.

That is consistent with the keyword's structural problem rather than its number: COMPANION needs
**both named bodies alive simultaneously**, and in a 20–25 turn format that window is rare enough
that the marginal point of damage almost never gets paid. Raising +2 to +3 does not change how
often the condition fires. If COMPANION is meant to matter, the lever is the *condition* — e.g.
paying out while the partner is in the deck or graveyard, or a partial bonus for any friendly
Beast — not the magnitude.

Beast Tamer Sky + Luna Bloodhound (Death & Taxes, −0.9 against a −2.1 field) is the round's one
clean small positive: about **+1.2 relative**, from a SHRED converter and a dodge body.

### 17.5 Round 11 — required

1. **Walk Alchemical Chaos back to roughly a third of the round-10 change.** Halving it would still
   land near 55%. A build that keeps one extra damage stave and one extra AoE special over the
   43.5% version, rather than two and three:

   | Slot | R9 (43.5%) | R10 (67.1%) | **Proposed** |
   |---|---|---|---|
   | Damage gear | Storm Staff, Mara's Amulet | Storm ×2, Frost, Mara's | Storm, **Frost**, Mara's |
   | Defensive gear | Ring ×2, Corset ×2 | Ring, Corset | Ring **×2**, Corset |
   | AoE specials | Thunderstorm, Chain Lightning | Thunder ×2, Blizzard ×2, Chain | Thunderstorm, **Blizzard**, Chain |
   | Buff/defence specials | Mana Surge ×2, Barrier ×2 | Barrier | **Mana Surge, Barrier ×2** |

   Do not fix this by nerfing Mages creature stats — the Novices and Elementals are shared with
   Elemental Storm and Arcane Academy, and §16.4 already showed that chassis cannot separate the
   three decks.
2. **Elemental Storm is no longer #1 — but only because something worse replaced it.** At 59.5% it
   is unchanged in absolute terms. §12.5.1's ELEMENTAL_PARRY lever remains unpulled after ten
   rounds.
3. **Re-seed Appa + Jason to test their buffs.** Their round-10 buffs are currently unmeasured.
   Blades for Hire at 56.0% is again the natural host.
4. Unchanged: the §12.6 control sweep, COMMAND's cap, FORMATION magnitude, Line Cook, the
   Trashfighters HP reverts, the `VITAL_GLUTEN` slot move, Dark Shadows' poison.

> **Levers closed by design decision, not by measurement.** COMPANION, COMMAND and FORMATION are
> confirmed working as intended and are **not** open levers. §12.4's COMMAND cap, its
> VALOR/INSPIRE stacking cut and its FORMATION magnitude cut are withdrawn; §17.4's COMPANION
> condition rework is withdrawn.

---

## 18. Round 11 — the best state the tier has been in

Seed 20250, 129,600 matches, timeout **0.0000**, player-seat **0.5000 [0.497, 0.503]**. Mean across
18 decks moved **−0.01**; raw deltas are field-relative.

### 18.1 ELEMENTAL_PARRY → ELEMENTAL_WARD

The keyword no longer reflects damage. It applies **1 element stack to a melee attacker at a flat
100%**; `elemental_chance` is no longer consulted on this path. Renamed across the keyword registry,
`TCGMatchManager`, `deck_stats.gd` and all 19 carrier cards, with the seven ability descriptions
that promised reflected damage rewritten.

This is a two-sided change, not a pure nerf: the three Mages Elementals had 10% parry-proc chances
and now apply their pip **every single time**. What the keyword lost in chip damage it partly
regained in reliability of the status effect.

### 18.2 Results

| Deck | R10 | R11 | Δ | Changed by |
|---|---:|---:|---:|---|
| Wild Growth | 47.5 | **51.4** | +3.9 | TF HP revert, WARD ×3 |
| Feral Pack | 47.4 | **50.9** | +3.5 | TF HP revert, WARD ×8 |
| Trashfighters Fury | 39.7 | **42.5** | +2.8 | TF HP revert, WARD ×5 |
| *(untouched field)* | | | +0.6 … +1.9 | — |
| Arcane Academy | 44.0 | **44.4** | +0.4 | WARD ×10 |
| Elemental Storm | 59.5 | **59.3** | −0.2 | WARD ×12 |
| Blades for Hire | 56.0 | **47.1** | −8.9 | Appa + Jason re-seeded (buffed) |
| Alchemical Chaos | 67.1 | **51.1** | −16.0 | walk-back + WARD ×10 |

| | R7 | R8 | R9 | R10 | **R11** |
|---|---:|---:|---:|---:|---:|
| Guild band | 12.1 | 6.2 | 6.8 | 13.6 | **5.2** |
| Deck spread | 21.0 | 19.4 | 19.8 | 27.5 | **18.1** |

**Both are the best figures ever recorded on a working engine.** Round 6's 4.7 / 18.1 were measured
with auras switched off and are not comparable. Every guild now sits inside 47.6–52.8.

### 18.3 ELEMENTAL_WARD did what it was designed to, at about a third the expected size

Regressing WARD copy count against Δ R10→R11 across the 13 decks not touched by any other change
gives **r = −0.760**: more carriers, smaller gain. The keyword is a real, proportional nerf.

But the magnitude is modest. Elemental Storm (12 carriers) came in at −0.2 against a field mean of
about +1.5, so roughly **−1.7 relative** — not the decisive lever §12.5.1 predicted after nine
rounds of pointing at it. The reflect was worth less than the static analysis implied, and removing
it is partly offset by the pip now landing at 100%.

**Elemental Storm is still #1 at 59.3%, a tenth consecutive round** — but its lead over Scrumptious
Sizzle has collapsed to **0.9 points**, the closest the top of this tier has ever been. It is no
longer clearly the best deck; it is the top of a cluster.

### 18.4 The Alchemical Chaos walk-back landed

67.1% → **51.1%**, against a target of ~50%. The proposed build (one extra damage stave and one
extra AoE special over the 43.5% version, rather than two and three) was the right dose. Caveat:
WARD ×10 hit the same deck in the same round, so the walk-back's own contribution is somewhat less
than −16.0.

### 18.5 The Trashfighters reverts are the round's clearest win

Guild **44.2% → 48.0% (+3.8)**, the largest guild gain, from nine HP reverts and nothing else.
Wild Growth +3.9 and Feral Pack +3.5 both cleared 50% for the first time in the audit's history.
Feral Pack carries WARD ×8, so its HP revert is worth *more* than +3.5 gross.

Trashfighters Fury remains the guild's floor at 42.5%. §12.5.4's second lever — Armored Wolf's
Frenzy (+1 speed) → Blood Bite swap, 3 copies in each Trashfighters deck — is still unpulled.

### 18.6 Appa + Jason: the buffs recovered ~3.5 of ~12.4 points

The identical swap into Blades for Hire cost **−12.4** at the old numbers (§16.3) and **−8.9** at
the buffed ones. So the round-10 buffs — Gold Bite/Imperial Whip to +3, Thick Hide/Heavy Armor to
+3 SHD, 50% physical RESIST on Jason — are worth about **+3.5 points across the pair**, and the
pair is still roughly **9 points weaker than Blademaster Rio + Mercenary Charlie**.

Blades for Hire at 47.1% (12th) is now below average. Either another buff pass of similar size
(×2–3) is needed, or the pair belongs somewhere other than a deck whose RARE Icons are two of the
strongest in the guild.

### 18.7 Round 12 levers

1. **Forager's Table, 41.2%, 18th** — the tier's floor and the longest-standing untouched problem.
   §12.5.6's `VITAL_GLUTEN` slot move (off the passive slot so both Bakers keep CHEF_MASTERY) has
   never been tried.
2. **Blades for Hire at 47.1%** — decide between another Appa/Jason buff pass and moving them.
3. **Trashfighters Fury, 42.5%, 17th** — §12.5.4 lever 2 (Armored Wolf's speed).
4. **Dark Shadows, 44.6%** — §12.5.9's poison-into-Undead problem, still untouched and still
   independent of everything else.
5. **Scrumptious Sizzle vs Bardic Flames at 78-22** is now the single most polarized pair in the
   tier and has been in the top three since round 1.
6. Still unrun: the §12.6 control sweep.

---

## 19. Round 12 — the target is a band, not a point

**Balance target set for first release: every deck between 46% and 54%.** Perfectly even 50s are
explicitly not the goal. Every round from here is scored against that band, not against spread.

Seed 20250, 129,600 matches, timeout **0.0000**, player-seat **0.4999 [0.497, 0.503]**. Mean moved
**−0.01**; raw deltas are field-relative.

### 19.1 Standing against the band

**11 of 18 decks in band, up from 9.** Legion Bulwark and Death & Taxes came inside; nothing left.

| | Decks |
|---|---|
| **Above 54** | Elemental Storm 59.0, Scrumptious Sizzle 58.1, Fury of the Empress 55.9 |
| **In band (11)** | Legion Bulwark 53.8 · Death & Taxes 53.6 · Wild Growth 52.6 · Feral Pack 52.0 · Iron Chef 51.7 · Alchemical Chaos 50.9 · Bardic Flames 49.6 · Black Sails 48.7 · Blades for Hire 46.9 · Showstoppers 46.8 · Magical Music 46.6 |
| **Below 46** | Arcane Academy 44.2, Dark Shadows 44.1, Trashfighters Fury 44.1, Forager's Table 41.3 |

Guild band **5.1** and deck spread **17.7** — both again the best recorded on a working engine.

### 19.2 Armored Wolf +2 landed, and left headroom

Blood Bite `damage_modifier` 2 → 4 (ATTACK stance only). Trashfighters Fury **+1.6**, Wild Growth
**+1.2**, Feral Pack **+1.1**; guild 48.0 → **49.5**.

The pre-sweep worry that this would push Wild Growth out the top of the band did not materialise —
+2 damage on 3 copies was worth ~**+1.3 per deck**, not the ~+2.5 estimated. Wild Growth sits at
52.6 with **1.4 points of headroom** and Feral Pack at 52.0 with 2.0, so one more increment of the
same size is affordable and would put Trashfighters Fury at roughly 45.7 — still a hair under band,
but close enough that a second small Fury-specific lever would finish it.

As predicted, the keyword cannot fix Fury's *relative* position: it is ×3 in all three decks and
lifts them together.

### 19.3 The `VITAL_GLUTEN` slot move is a null result — and CHEF_MASTERY is the reason

Both Bakers now carry `VITAL_GLUTEN` on the attack ability and **CHEF_MASTERY restored to the
passive slot**, with both in the keywords array. Forager's Table moved **+0.1** (41.2 → 41.3).

Restoring two heal-doublers to the most sustain-dependent deck in the tier bought **nothing**, and
tracing the keyword explains why. CHEF_MASTERY doubles healing on exactly one path — a HEAL-element
*attack* (`DamagePipeline.heal_amount`, and the reversed heal-vs-undead). It is **deliberately
excluded** everywhere else, each with a standing comment:

- `EffectHeal` (the generic effect path): *"does not apply CHEF_MASTERY — it is intentionally
  distinct from the attack path's"*
- `TCGUpkeepResolver` (per-turn healing keywords): *"CHEF_MASTERY is deliberately NOT applied here
  — the keyword has never doubled"*
- `SpecialResolver` heals are not routed through `heal_amount` at all

Forager's Table heals almost entirely from **specials** — Soothing Broth ×3, Royal Feast, Feast of
Champions — none of which CHEF_MASTERY touches. And the Bakers' own heal element sits on their
*defense* abilities (Comfort Food, Sugar Glaze), so the doubler only pays out when a Baker is in
DEFENSE stance swinging a heal.

**§12.5.6's diagnosis was wrong.** The Bakers losing CHEF_MASTERY in round 6 was never what sank
Forager's Table, because CHEF_MASTERY does almost nothing in that deck. The slot move is still
correct on its own terms — `VITAL_GLUTEN` is an attack effect and now lives on the attack ability,
and the deck is strictly no worse — but it is not the lever.

### 19.4 Forager's Table has Alchemical Chaos's disease

Its non-creature budget:

| | Cards |
|---|---|
| Heal / sustain specials | Soothing Broth ×3, Royal Feast, Feast of Champions |
| Control specials | Food Coma ×2 |
| **Damage specials** | **Kitchen Fire ×1** |
| Damage gear | Garden Shovel ×3 (+1 atk) |
| Other gear | Chef Hat ×2, Seth's Amulet, Vitality Amulet |

**One damage special in forty cards.** This is precisely the pathology §12.5.5 identified in
Alchemical Chaos — defence and sustain with nothing to convert it — and the composition fix there
moved that deck from 43.5% to a stable 50.9%. The same lever is available here and has never been
tried. It is now the highest-confidence remaining change in the audit.

### 19.5 Scrumptious Sizzle vs Bardic Flames — assessed, not changed

The 78-22 is intended: Sizzle is designed to hard-counter fire. Two findings:

**HIGH_HEAT is not a Sizzle-only lever.** It is carried Gourmet-wide — Scrumptious Sizzle 10 bodies,
Iron Chef 8, Forager's Table 5 — so weakening it would hit the tier's *floor* deck hardest. The burn
deletion is also deliberate and load-bearing (`int(1 × 0.5) = 0`, with a standing code comment
warning against "fixing" it to `ceil()`). Ruled out.

**A Bardic-Flames-exclusive lever does exist.** Nine of its fire sources appear in no other deck:

| Card | Copies | In Showstoppers / Magical Music? |
|---|---:|---|
| Flame Baton (gear) | 3 | no |
| Fire Dance (special) | 3 | no |
| Flaming Knives (gear) | 2 | no |
| Firedancer Angie (Icon) | 1 | no |

Re-elementing Flame Baton ×3 — a gear card whose whole function is granting the element — would give
Bardic Flames a damage axis HIGH_HEAT cannot blank, closing the matchup without touching Sizzle,
Iron Chef, Forager's Table, or the other two Bards decks. The cost is some of the deck's fire
identity. Note the pair is a *matchup* problem only: Bardic Flames is at 49.6%, comfortably in band.

### 19.6 Round 13 levers, ranked by confidence

1. **Forager's Table composition** (§19.4) — one damage special in forty cards. Highest confidence.
2. **The three above-band decks.** Elemental Storm 59.0 (eleventh round at #1, though its lead over
   Sizzle is now 0.9), Scrumptious Sizzle 58.1, Fury of the Empress 55.9. All three need ~2–5 down.
3. **Another Armored Wolf increment** (§19.2) — affordable, gets Trashfighters Fury to ~45.7.
4. **Arcane Academy 44.2 and Dark Shadows 44.1** — each needs ~+2. Dark Shadows' poison-into-Undead
   problem (§12.5.9) is still untouched and still independent of everything else.
5. Still unrun: the §12.6 control sweep.
6. **Closed by decision:** COMPANION, COMMAND, FORMATION, Armored Wolf's *speed*, Blades for Hire.

---

## 20. Round 13 — two fixes landed, one deck fell out

Seed 20250, 129,600 matches, timeout **0.0000**, player-seat **0.5011 [0.498, 0.504]**.

Changes: Armored Wolf HP 4→5 (hand-tuned, on top of round 12's Blood Bite +2→+4); Bardic Flames
Flame Baton ×3 → ×2 + Enchanted Poi ×1; Forager's Table specials rebuilt (damage specials **1 → 4**
— Kitchen Fire + Spice Bomb ×3, dropping Food Coma ×2 and one Soothing Broth).

### 20.1 Standing

**Deck spread 17.7 → 14.8, the tightest ever recorded.** Guild band widened slightly, 5.1 → 5.9.
Still **11 of 18 in band**, but the membership changed: Forager's Table and Trashfighters Fury came
in, Wild Growth and Legion Bulwark went out.

| | Decks |
|---|---|
| **Above 54** | Elemental Storm 58.5, Scrumptious Sizzle 58.1, Fury of the Empress 56.0, Legion Bulwark 54.2 |
| **In band (11)** | Death & Taxes 53.7 · Iron Chef 51.6 · Bardic Flames 51.0 · Alchemical Chaos 51.0 · Feral Pack 50.0 · Black Sails 48.2 · **Forager's Table 48.0** · Blades for Hire 46.9 · **Trashfighters Fury 46.8** · Showstoppers 46.6 · Magical Music 46.6 |
| **Below 46** | Wild Growth 45.2, Arcane Academy 43.9, Dark Shadows 43.7 |

### 20.2 Forager's Table: the composition lever, confirmed twice

**41.3% → 48.0% (+6.7)**, the round's biggest move, from changing four special slots and nothing
else. Its mean matchup shift is **+6.3**, i.e. it improved against essentially the whole field —
including +12.0 vs Elemental Storm and +9.8 vs Dark Shadows.

This is the second deck the same lever has rescued, after Alchemical Chaos. **"One damage special in
forty cards" is now a confirmed, repeatable diagnosis**, and it beats every stat-tuning pass tried
on either deck across twelve rounds. §19.3's null result on `VITAL_GLUTEN`/CHEF_MASTERY is the
control that proves it: a keyword restoration moved the same deck +0.1, a composition change moved
it +6.7.

Note the new damage is all FIRE (Spice Bomb, Kitchen Fire are the only Gourmet damage specials), so
it is blunted by HIGH_HEAT inside its own guild — Forager's gained only +3.9 vs Iron Chef and +1.3
vs Scrumptious Sizzle against +6.3 on average. It still cleared band comfortably.

### 20.3 Bardic Flames: the Sizzle gap closed by 2 points

Flame Baton ×3 → ×2 + Enchanted Poi. Bardic Flames **49.6 → 51.0 (+1.4)**, and the matchup went
**78-22 → 76-24**. Directionally right and cheap, but small: two more of its nine exclusive fire
sources (Fire Dance ×3, Flaming Knives ×2) would be needed to move it meaningfully. Scrumptious
Sizzle did not move at all (58.1 → 58.1), confirming the lever is Bardic-Flames-only as designed.

### 20.4 Wild Growth fell 7.4 points off the same buff that helped its guild-mates

All three Trashfighters decks run Armored Wolf ×3 and all three received the identical buff. Yet:

| Deck | Δ |
|---|---:|
| Trashfighters Fury | **+2.7** |
| Feral Pack | −2.0 |
| Wild Growth | **−7.4** |

Wild Growth's mean matchup shift is **−7.0** — it got worse against nearly everything — while its
**mirror moved only −0.2**. The card did not get worse; the deck did. The losses concentrate on
shield and armour decks:

| Wild Growth vs | R12 | R13 | Δ |
|---|---:|---:|---:|
| Legion Bulwark | 45.2 | 32.4 | **−12.9** |
| Forager's Table | 64.0 | 52.8 | −11.3 |
| Blades for Hire | 47.0 | 36.9 | **−10.1** |
| Fury of the Empress | 38.9 | 30.1 | −8.7 |

(The Forager's Table cell is explained by 20.2 — that deck got stronger. The three Imperial cells
are not.)

**Hypothesis, not a measurement:** Wild Growth has the lowest printed damage in the tier (65) and
wins by outlasting on 7 HP-scalers and 14 sustain keywords. Armored Wolf at 3 + 4 = **7 ATTACK-stance
damage** is now by a wide margin its biggest hitter, which plausibly pulls `AIController._choose_stance`
into ATTACK where it previously held DEFENSE — surrendering Jagged Armor's ELEMENTAL_WARD poison
ward. Swinging into FORMATION shield walls instead of warding them is a bad trade for a deck whose
win condition is attrition. The flat mirror and the Imperial-clustered losses both fit; confirming
it needs stance telemetry the simulator does not currently emit.

**Do not fix this by reverting Armored Wolf** — that would undo Trashfighters Fury's +2.7 and put it
back below band. Wild Growth has five cards no other Trashfighters deck runs, which is where a
targeted fix belongs:

| Card | Copies |
|---|---:|
| Enchanted Earth Corset | 3 |
| Overgrowth (special) | 3 |
| Oak Witch Hannah | 1 |
| Sliding Christian | 1 |
| Slippin Cyd | 1 |

### 20.5 Round 14 — what stands between here and release

Not ready. Seven decks out of band, three of them newly or persistently so.

1. **Wild Growth 45.2** — regression caused this round. Fix via its five exclusive cards (§20.4),
   not by touching Armored Wolf.
2. **The four above-band decks.** Elemental Storm 58.5 and Scrumptious Sizzle 58.1 both need ~−5
   and have never been directly nerfed; Fury of the Empress 56.0 needs ~−2; Legion Bulwark 54.2 is
   0.2 out and can be left alone.
3. **Arcane Academy 43.9 and Dark Shadows 43.7** — each needs ~+2.5. Arcane Academy is the third
   deck with the §20.2 profile and should get the same composition treatment; Dark Shadows'
   poison-into-Undead problem (§12.5.9) remains untouched after eight rounds of being flagged.
4. Still unrun: the §12.6 control sweep.

---

## 21. Round 14 — ENERGY_SIPHON pays half rate for Minions

Seed 20250, 129,600 matches, timeout **0.0000**, player-seat **0.5009 [0.498, 0.504]**.

**One change, and it is engine-side:** `ENERGY_SIPHON` (Arch Mage Mara's passive, and the only card
in the game that carries it) counted every casting creature on the field at **+1 DMG**. It now pays
**+1 per casting ICON and +0.5 per casting MINION, floored over the whole board.**

```gdscript
# AuraCalculator._siphon_half_points() -> 2 (Icon) / 1 (Minion) / 0 (not a caster)
bonuses["damage"] += siphon_halves / 2   # integer division = round down
```

The rounding is deliberately applied to the **total**, not per creature — flooring each Minion
individually rounds every one of them to zero and deletes the half-rate rule. Half-points keep the
rule in integers so there is exactly one place the rounding happens. Mara's ability text now reads
*"+1 DMG per Icon, +0.5 per Minion, on the field with a spell or magic ability"*, and the hover
panel's aura line suppresses itself when the total floors to 0 rather than printing "+0 DMG".

### 21.1 The baseline is not §20.1

Two commits after round 13 (`9c1ab762`, `42eeb31f`) changed card data without a write-up, so the
field this round was measured against is **not** the §20.1 standing. The pre-change sweep was
re-run at the same seed and archived to `tools/tcg_sim/out/baseline_pre_siphon/`; every "before"
number below comes from it. For scale: Elemental Storm was 58.5 in §20.1 and 55.3 in this baseline,
Arcane Academy 43.9 → 51.4, Dark Shadows 43.7 → 54.1. **Those moves belong to the undocumented
commits, not to this round.**

### 21.2 Standing

| | Decks |
|---|---|
| **Above 54** | Elemental Storm 54.8, Dark Shadows 54.1 |
| **In band (15)** | Fury of the Empress 53.9 · Feral Pack 53.5 · Scrumptious Sizzle 53.5 · Legion Bulwark 51.2 · Bardic Flames 51.1 · Arcane Academy 50.9 · Death & Taxes 50.9 · Showstoppers 49.8 · Iron Chef 49.5 · Wild Growth 49.2 · Alchemical Chaos 47.6 · Trashfighters Fury 47.1 · Black Sails 46.3 · Blades for Hire 46.1 · Forager's Table 46.0 |
| **Below 46** | Magical Music 44.5 |

Deck spread **10.8 → 10.2**, guild band **3.4 → 2.9** — both the tightest recorded. In-band count
went 14 → 15, but that flip is **not** a result: Forager's Table was at 45.99 and is now at 46.04.
It crossed the line by four hundredths of a point on games it played against the two Mages decks.
Only the Elemental Storm and Arcane Academy rows moved by more than noise.

| Deck | Guild | before | after | Δ | 95% CI |
|---|---|---:|---:|---:|---|
| Elemental Storm | Mages Guild | 55.3 | **54.8** | **−0.5** | 53.9–55.6 |
| Arcane Academy | Mages Guild | 51.4 | **50.9** | **−0.5** | 50.0–51.7 |
| Mages Guild (rollup) | — | 51.6 | **51.2** | −0.4 | 50.7–51.8 |
| every other deck | — | — | — | +0.0 … +0.1 | — |

### 21.3 The change is provably confined to the two decks that run Mara

Because the sweep is seeded and the engine is deterministic, an inert change reproduces its baseline
bit for bit. It does:

- **258 of 324 ordered matchups came back with identical win counts.** The 66 that moved all involve
  Elemental Storm or Arcane Academy — the only two exotic decks containing `mg_arch_mage_mara`, and
  no other card or gear grants the keyword.
- **Alchemical Chaos is the control.** It is the third Mages Guild deck and runs no Mara: all fifteen
  of its non-Mages matchups are unchanged to the game, and only its Elemental Storm (+0.4) and
  Arcane Academy (+0.4) cells moved.

This also disposes of a pre-existing self-test result. `--selftest --games=400` flagged two mirrors
outside their interval (Fury of the Empress 0.560, Feral Pack 0.550). Neither deck runs Mara and
neither mirror's matches touch the changed path; in the full sweep at seed 20250 both sit at 0.485
and 0.510. It is the 18-way multiple-comparison problem the README warns about, not a seat bias.

### 21.4 What it was worth, and why the nerf is only half a point

Both Mara decks are **pure caster decks: 5 casting Icons and 20 casting Minions each**, all 25
creatures qualifying. The deck-wide ceiling therefore falls from +25 to +15 DMG (−40%), and on a
realistic field — one friendly Icon and four Minions alongside Mara — the siphon pays **+3 instead
of +5**. On the enemy side of the table it drops just as much, since the aura reads both fields.

A 40% cut to the aura bought **−0.5 win rate**. Two things explain the gap:

- **Mara is one body in forty.** The siphon only pays while she is alive and in ATTACK stance, and
  the decks' damage comes overwhelmingly from Novice mages and elementals swinging on their own
  statlines. Deck-wide magic damage fell only ~1.3% (Elemental Storm 20,871 → 20,594) and damage per
  turn is flat at 2.47.
- **Elemental Storm's lead was never the siphon.** §12.5.1 diagnosed it years of rounds ago: the
  deck deals 0% of its damage in melee, takes the least damage in the tier, and wins on its ward
  package. This round is consistent with that — the deck is still first at 54.8, still 0.8 out of
  band, and still has never been directly nerfed on the axis that actually carries it.

The change is correct on its own terms — the flat +1 rewarded going wide with Novice-tier bodies at
the same rate as fielding named casters, which is what MAGIC_CIRCLE was already re-weighted to stop
doing (§ the Icon-over-Minion split there) — but it is a **precision lever, not a power lever.**

### 21.5 Round 15 levers

1. **Elemental Storm 54.8** — 0.8 out of band, first for twelve rounds, and the ward package
   (§12.5.1) remains the untouched cause. This round confirms the siphon is not the lever.
2. **Dark Shadows 54.1** — 0.1 out; leave alone unless it moves.
3. **Magical Music 44.5** — the only deck below band, needs ~+1.5. It has the §20.2 profile.
4. **Arcane Academy 50.9** — now mid-band and no longer a problem deck; the §20.5 recommendation to
   give it composition treatment is withdrawn.
5. Still unrun: the §12.6 control sweep.

## 22. Round 15 — Gear and Specials cost spawn points

Seed 20250, 129,600 matches. Baseline re-run at the same seed on `11e7dfc3` and archived to
`tools/tcg_sim/out/merged_baseline.json`; the post-change merge is `merged_sp.json`.

**The change is a rules change, not a card change.** Every class now spends from the one
`SPAWN_POINTS_PER_TURN` pool. Gear and Specials run the body ladder one point cheaper — **Common 0,
Odd 1, Rare/Exotic 2** — on top of the existing one-Special-per-turn cap. Icons stay flat 3 and
Minions stay 1/2. See `docs/ICONS_AND_MINIONS.md` → "Spawn Timing".

### 22.1 It is not a neutral tempo brake — it is a guild-identity tax

The static picture said this would be even-handed. It is not:

| | before | after |
|---|---:|---:|
| Deck spread | 10.6 pts | **18.0 pts** |
| Guild band | 3.1 pts | **14.9 pts** |
| Timeout rate | 0.0000 | 0.0098 |
| Player-seat | 0.5008 | 0.4993 |

The guild band nearly **five-xed**, undoing every round from 8 to 14 — round 14 had just recorded
the tightest band on file at 2.9.

| Guild | before | after | Δ |
|---|---:|---:|---:|
| Shadow Legion | 50.5 | **56.6** | **+6.1** |
| Gourmet Guild | 49.7 | **53.7** | **+4.0** |
| Imperial Legion | 50.4 | **53.7** | **+3.3** |
| Trashfighters | 50.0 | 49.6 | −0.4 |
| Mages Guild | 51.3 | **44.7** | **−6.6** |
| Bards College | 48.1 | **41.7** | **−6.4** |

### 22.2 The static support cost does not predict the outcome

This is the load-bearing finding. **All 18 exotic decks have identical composition** — 5 Icons, 20
Minions, 7 Gear, 8 Specials — and their support tax lands in a 3.3-point band (17–20 points, 27.9%
–31.2% of deck cost). Yet the win-rate response runs from **−8.1 to +6.7**.

```
corr(Δ win rate, #specials)          = +0.000   (identical across all decks)
corr(Δ win rate, #gear)              = +0.000   (identical)
corr(Δ win rate, support cost share) = −0.341   (weak)
corr(Δ win rate, #cost-2 support)    = −0.375   (weak)
```

So the tax is not being paid in cards — every deck pays the same number of points for the same
number of cards. It is being paid in **what those cards do**. A guild whose identity is a body on
the field barely notices a point; a guild whose identity is the effect it casts loses a turn of its
gameplan every time it wants both. Mages Guild and Bards College are the two guilds built on
card-effect identity, and they are the two that collapsed.

| Deck | Guild | before | after | Δ |
|---|---|---:|---:|---:|
| Showstoppers | Bards College | 49.8 | **41.6** | **−8.1** |
| Elemental Storm | Mages Guild | 54.9 | **47.0** | **−7.9** |
| Bardic Flames | Bards College | 51.1 | 45.2 | −5.8 |
| Alchemical Chaos | Mages Guild | 47.6 | 42.0 | −5.6 |
| Trashfighters Fury | Trashfighters | 47.2 | 43.0 | −4.2 |
| Arcane Academy | Mages Guild | 50.9 | 47.0 | −3.9 |
| Magical Music | Bards College | 44.2 | 41.2 | −3.0 |
| Wild Growth | Trashfighters | 49.3 | 50.2 | +1.0 |
| Feral Pack | Trashfighters | 53.5 | 55.7 | +2.1 |
| Blades for Hire | Imperial Legion | 46.2 | 48.6 | +2.4 |
| Iron Chef | Gourmet Guild | 49.5 | 52.4 | +2.8 |
| Legion Bulwark | Imperial Legion | 51.1 | 54.0 | +2.9 |
| Scrumptious Sizzle | Gourmet Guild | 53.5 | 56.5 | +2.9 |
| Fury of the Empress | Imperial Legion | 53.8 | 57.3 | +3.5 |
| Black Sails | Shadow Legion | 46.4 | 50.8 | +4.4 |
| Forager's Table | Gourmet Guild | 46.1 | 51.0 | +4.9 |
| Dark Shadows | Shadow Legion | 54.1 | **59.2** | **+5.1** |
| Death & Taxes | Shadow Legion | 50.8 | **57.5** | **+6.7** |

Note that the effect is **not** simply "the strong got stronger": Elemental Storm, first in the tier
for twelve rounds, is now 12th. The reshuffle is along the guild-identity axis, not the power axis.

### 22.3 Side effects

- **Timeouts appeared.** 0.0000 → 0.0098 in the sweep (0.017 in the self-test), well inside the 10%
  gate but no longer zero: a ~30% higher total deck cost makes matches longer.
- **The self-test got *cleaner*.** All 18 mirrors now pass; the §21.3 pre-existing Fury of the
  Empress / Feral Pack flags cleared. That is the multiple-comparison noise resolving, not a fix.
- **Seat symmetry held** (0.4993), so nothing about the change is seat-dependent.

### 22.4 Round 16 levers, if the mechanic is kept

The implementation is correct and the mechanic does what it says — it is the **tuning** that is
wrong for this tier. Ranked:

1. **Raise `SPAWN_POINTS_PER_TURN` 3 → 4.** The cheapest test and the most likely fix. Mean deck
   cost went 44 → 63 (+43%) against an unchanged 3-point turn, so the tier lost roughly a third of
   its per-turn capacity; a 4-point turn restores the headroom while keeping support genuinely
   competitive with bodies. One constant, one re-sweep.
2. **Flatten the support ladder to Common 0 / everything else 1.** Halves the tax at its top end,
   which is where the two collapsed guilds pay it.
3. **Exempt Specials, price only Gear.** Specials already have the one-per-turn cap as their brake;
   this change taxes them twice. Would leave Bards/Mages largely whole.
4. **Keep the tuning and buy the two guilds back on card power.** The most work and the most risk —
   it re-opens every card that rounds 8–14 settled.

**Recommendation: do not ship the current numbers.** Lever 1 first; it is a one-constant change and
the diagnosis in §22.2 points at capacity, not at the ladder's shape.

## 23. Round 16 — 4 spawn points and cheaper support ladders

Seed 20250, 129,600 matches. Compared against **both** prior states: `merged_baseline.json`
(round 14, pre-SP) and `merged_sp.json` (round 15, 3 points with a shared 0/1/2 support ladder).

Three changes, all rules-side:

| | Common | Odd | Rare / Exotic |
|---|---|---|---|
| **Gear** | 0 | 1 | **1** (was 2) |
| **Special** | 0 | **0** (was 1) | **1** (was 2) |

plus `SPAWN_POINTS_PER_TURN` **3 → 4**. Gear and Specials now sit on separate ladders, Specials
being the cheaper because they already pay a one-per-turn cap. The support tax roughly halved:
19 → 10 points per deck, 30.2% → 18.5% of deck cost, and whole-deck turns-to-deploy fell 21.0 → 13.5
(below even the pre-SP tier's 14.7 body-only figure).

### 23.1 It recovered a third of the damage, and the deck spread got slightly worse

| | R14 pre-SP | R15 (3pt) | **R16 (4pt)** |
|---|---:|---:|---:|
| Deck spread | 10.6 | 18.0 | **18.6** |
| Guild band | 3.1 | 14.9 | **10.7** |
| In band (46–54) | 15/18 | 8/18 | **10/18** |
| Timeout rate | 0.0000 | 0.0098 | **0.0001** |
| Player seat | 0.5008 | 0.4993 | **0.5020** |

The timeout regression is **fixed** and seat symmetry is intact. But the guild band is still **3.4×**
the pre-SP figure, and deck spread is now marginally the widest of the three states.

### 23.2 The §22.4 lever-1 hypothesis was wrong

§22.4 recommended this change on the reasoning that the tier had lost a third of its per-turn
capacity and needed the headroom back. **The capacity was restored — and past restored, since
turns-to-deploy now beats the pre-SP tier — and the guild reshuffle largely stayed.** Capacity was
therefore at most a third of the effect, not the cause.

| Guild | R14 | R15 | R16 | R16−R14 |
|---|---:|---:|---:|---:|
| Imperial Legion | 50.4 | 53.7 | **54.3** | **+3.9** |
| Gourmet Guild | 49.7 | 53.7 | **53.6** | **+3.9** |
| Shadow Legion | 50.5 | 56.6 | **53.9** | **+3.4** |
| Trashfighters | 50.0 | 49.6 | 48.7 | −1.3 |
| Mages Guild | 51.3 | 44.7 | **45.9** | **−5.4** |
| Bards College | 48.1 | 41.7 | **43.6** | **−4.5** |

Halving the tax bought Mages +1.2 and Bards +1.9 back out of the 6.6 and 6.4 they had lost. The
axis did not move — the same three guilds are up and the same two are down.

**Why the extra point did not help the guilds that needed it.** A spawn point is not a neutral
resource: a body-centric deck converts it into board presence at full rate, while an effect-centric
deck can only convert it into a card it was already going to cast under the one-per-turn cap. Adding
a fourth point therefore *widens* the gap it was meant to close — which is exactly what the deck
spread going 18.0 → 18.6 records. The correlation of the R16−R14 delta with a deck's support-point
total also **strengthened** (−0.34 in round 15 → **−0.50** here), i.e. the surviving damage tracks
the tax more cleanly now that the pool confound is gone.

### 23.3 Standing

| | Decks |
|---|---|
| **Above 54** | Dark Shadows 59.2 · Fury of the Empress 58.6 · Scrumptious Sizzle 57.3 · Legion Bulwark 54.7 |
| **In band (10)** | Feral Pack 53.7 · Death & Taxes 53.6 · Iron Chef 52.7 · Forager's Table 49.4 · Wild Growth 49.0 · Arcane Academy 48.8 · Elemental Storm 48.4 · Blades for Hire 48.1 · Black Sails 47.5 · Bardic Flames 47.3 |
| **Below 46** | Showstoppers 45.3 · Trashfighters Fury 43.9 · Alchemical Chaos 41.8 · Magical Music 40.6 |

Elemental Storm — first in the tier for twelve rounds and the standing round-15 lever — is now 11th
at 48.4 without ever being touched. That is the clearest single illustration that this mechanic
re-sorts the tier on an axis unrelated to the one rounds 8–14 were tuning.

### 23.4 The self-test flag is the known artifact

`--selftest --games=400` flagged one mirror: Fury of the Empress 0.560 [0.511, 0.608], bit-identical
to the flag the pre-SP baseline produced. In the full sweep at the same seed its mirror is
**0.515 [0.466, 0.564]** — comfortably containing 0.5. This is the 18-way multiple-comparison problem
§21.3 documented, not a seat bias. Timeouts were 0/7200 and all other mirrors passed.

### 23.5 Where this leaves the mechanic

The mechanic is implemented correctly and now costs the tier nothing in match length. What it still
does is tax guild identity, and two rounds of tuning have established that **the tax's existence,
not its size or the pool it is drawn from, is what moves the guild band.** Remaining options:

1. **Make Specials free at every rarity, price Gear only.** The one-per-turn cap already brakes
   Specials; Bards and Mages are the two guilds whose gameplan is Specials. This is the last tuning
   lever that targets the actual axis rather than the magnitude.
2. **Keep it and re-tune Mages/Bards card power upward** by roughly +4 to +5 win rate. This is real
   work — it re-opens cards rounds 8–14 settled — but it is the only option that keeps the mechanic
   at full strength.
3. **Revert.** Rounds 8–14 spent six rounds getting the guild band to 2.9; this mechanic costs
   ~8 points of that and no tuning found so far returns it.

**Recommendation:** if the mechanic is wanted for its own sake, take option 1 and re-sweep; if the
guild band is the priority, option 3. Do not ship the current numbers — four decks sit above 54 and
four below 46.

## 24. Round 17 — RECRUIT, one-phase turns, uncapped support

Seed 20250, 129,600 matches, timeout **0.0001**, player-seat **0.5024 [0.500, 0.505]**. Compared
against round 16 (`round16_sp4/merged_sp4.json`).

A rules round, not a tuning round. Eleven changes; the ones that move numbers:

- **RECRUIT** — one Common/Odd Minion per turn per side costs 1 less while a carrier is alive.
  Carried by **Empress Rachel** (Imperial Legion) and **Bonehunter Squatch** (Shadow Legion).
- **COMMAND** stopped being a minion-count self-buff and became a second VALOR (+1 DMG to allies).
- **Royal General Daniel / Royal Captain Tony** traded VALOR for INSPIRE (+1 SHD instead of +1 DMG).
- **The one-Special-per-turn cap is gone**; spawn points are the only limit on gear and specials.
- **PLAY and COMBAT collapsed** into one free-form phase; resurrection costs spawn points.

### 24.1 Standing

| | R16 | **R17** |
|---|---:|---:|
| Deck spread | 18.6 | **20.2** |
| Guild band | 10.7 | **12.2** |
| Timeout rate | 0.0001 | 0.0001 |
| Player seat | 0.5020 | 0.5024 |

| Guild | R16 | R17 | Δ |
|---|---:|---:|---:|
| Imperial Legion | 54.3 | **55.0** | +0.7 |
| Shadow Legion | 53.9 | 53.5 | −0.4 |
| Gourmet Guild | 53.6 | 53.0 | −0.6 |
| Trashfighters | 48.7 | 49.3 | +0.6 |
| Mages Guild | 45.9 | 46.4 | +0.6 |
| Bards College | 43.6 | **42.8** | −0.9 |

Both spread metrics widened again. Three decks now sit above 54 (Dark Shadows 59.6, Fury of the
Empress 58.3, Scrumptious Sizzle 57.5) and five below 46, with **Magical Music at 39.4 — the lowest
any deck has recorded in this audit.**

### 24.2 RECRUIT went to the two guilds that were already winning

This was flagged before the change and the sweep bears it out, though modestly: Imperial Legion took
the keyword and the top spot (+0.7 to 55.0). The effect is small because RECRUIT is capped at a flat
1 point — but it is additive to a guild that did not need it, and Imperial now leads the tier.

**RECRUIT introduces no seat bias.** All three mirrors of decks carrying or facing it sit on 0.5:
Fury of the Empress **0.497 [0.449, 0.546]**, Dark Shadows 0.507, Legion Bulwark 0.490. The
`--selftest` flag on Fury (0.578) is once more the 18-way multiple-comparison artifact §21.3
documented, not a real asymmetry — worth re-checking here specifically because a new per-side
resource is exactly the kind of change that *could* have created one.

### 24.3 Uncapping Specials was the biggest single mover, and it cut both ways

The largest deltas are not the RECRUIT decks — they are spell decks reacting to the removed cap:

| Deck | Guild | R16 | R17 | Δ |
|---|---|---:|---:|---:|
| Elemental Storm | Mages Guild | 48.4 | **52.0** | **+3.7** |
| Blades for Hire | Imperial Legion | 48.1 | 51.1 | +2.9 |
| Alchemical Chaos | Mages Guild | 41.8 | 43.0 | +1.2 |
| Arcane Academy | Mages Guild | 48.8 | **45.5** | **−3.4** |
| Iron Chef | Gourmet Guild | 52.7 | 51.1 | −1.7 |
| Showstoppers | Bards College | 45.3 | 43.9 | −1.4 |

Mages Guild net **+0.6** — the cap removal gave the guild back roughly what round 16 could not, but
distributed it unevenly (Elemental Storm +3.7, Arcane Academy −3.4). **Bards College got nothing
(−0.9)** despite being the other Specials-identity guild, which is the round's most useful negative
result: casting *more* Specials per turn only helps a deck whose Specials scale, and the Bards'
support package is buffs that do not.

### 24.4 Where the tier stands

Rounds 15–17 have now moved the guild band 3.1 → 14.9 → 10.7 → **12.2**. Every round since spawn
points began pricing support has widened it, and no lever tried so far has brought it back. The
support-cost mechanic is doing what it was asked to do; it is still re-sorting the tier along guild
identity, and the three-round trend says that is structural rather than a tuning artifact.

The mechanics added this round are working correctly — the engine is clean, matches resolve, no seat
bias, timeouts effectively zero. **The balance is not shippable as-is:** Magical Music at 39.4 needs
roughly +7 to reach band, and Dark Shadows at 59.6 needs −6.

## 25. Gear & Special composition audit (0.5.0-Alpha)

Categories assigned by `tools/tcg_sim/` composition audit; per-card assignments are archived in
`tools/tcg_sim/out/composition_audit.json`. Balance figures are the round-17/18 sweep.

**Gear (45 S25 cards)** — offense 22, defense 13, utility 10. Classified by gear-ability keyword
first (an offensive keyword with no defensive one is offense, and vice versa), falling back to the
stat balance (damage+speed vs shield+HP). Potions are always utility.

**Specials (48 S25 cards)** — categorised by what the card *is*, then by target shape:

| Category | n | Rule |
|---|---:|---|
| `offense_single` | 3 | SINGLE_ENEMY / SINGLE_ANY damage |
| `offense_splash` | 2 | SPLASH_ENEMY, or a non-zero splash radius |
| `offense_multi` | 12 | ALL_ENEMIES |
| `friendly_buff` | 23 | heals, stat buffs, resurrection — anything aimed at your own side |
| `tempo_control` | 8 | stun / lullaby / dispel / recall / steal, with **no** damage |

A damage special that *also* stuns (Ring Toss) is categorised by its target shape, not as tempo —
the damage is the body of the card and the stun is a rider. Two cards (Recall, Steal) set their
effect inside a helper rather than in the resolver arm, so they are mapped explicitly.

### 25.1 The multi-target hypothesis is confirmed

| Category | r vs win rate | top-6 mean | bottom-6 mean | gap |
|---|---:|---:|---:|---:|
| **special.tempo_control** | **−0.720** | 0.00 | 2.33 | **−2.33** |
| **special.offense_splash** | **−0.646** | 0.00 | 1.00 | −1.00 |
| **special.offense_multi** | **+0.442** | 2.83 | 1.17 | **+1.67** |
| special.friendly_buff | +0.293 | 4.67 | 3.33 | +1.33 |
| special.offense_single | +0.283 | 0.50 | 0.17 | +0.33 |
| gear.offense | −0.289 | 2.83 | 4.33 | −1.50 |
| gear.defense | +0.220 | 2.67 | 1.17 | +1.50 |
| gear.utility | +0.105 | 1.50 | 1.50 | 0.00 |

**Every one of the top six decks runs zero tempo-control specials and zero splash specials.** The
bottom six average 2.33 tempo and 1.00 splash. Multi-target runs the other way: 2.83 in the top six
against 1.17 in the bottom six.

**It is the SHAPE, not the volume.** Total offense specials per deck correlates at only **+0.144** —
the good and bad decks carry a similar *number* of offensive specials. What separates them is
whether those specials hit the whole board.

### 25.2 It is not purely a guild artifact

Splash and tempo are concentrated in Bards and Mages, the two losing guilds, so the raw correlation
could be guild identity rather than category. Holding guild constant, the best deck in a guild
carries more multi-target than its worst in **4 of 6 guilds** (mean within-guild Spearman **+0.17**):

| Guild | best → worst multi-target |
|---|---|
| Shadow Legion | Dark Shadows 3 → Black Sails 0 ✔ |
| Trashfighters | Feral Pack 4 → Trashfighters Fury 1 ✔ |
| Bards College | Bardic Flames 4 → Magical Music 1 ✔ |
| Mages Guild | Elemental Storm 5 → Alchemical Chaos 2 ✔ |
| Gourmet Guild | Scrumptious Sizzle 4 → Forager's Table 4 (tie) |
| Imperial Legion | Fury 2 → Blades for Hire 4 ✘ |

So the effect is real but **partial**: within-guild it is a weak positive, and Imperial Legion is a
clean counter-example (its *worst* deck has the most AoE). Multi-target is a genuine contributor,
not the whole story — the guild-identity tax from §22–24 is still the larger term.

### 25.3 The concrete composition gaps

Ranked by how far each underperformer sits from the top-six profile:

| Deck | win% | Gap against the winning profile |
|---|---:|---|
| **Magical Music** | 39.4 | The worst offender on every axis: **3 splash** (most in the tier), only **1 multi**, 2 tempo, and **6 offense gear / 0 defense gear**. It is built entirely on single-point damage. |
| **Showstoppers** | 43.9 | **4 tempo** (the tier's most), 1 multi, 1 splash, 0 defense gear. |
| **Alchemical Chaos** | 43.0 | 2 multi, 1 splash, 2 tempo — a diluted Elemental Storm without its 5 AoE. |
| **Trashfighters Fury** | 44.4 | **3 tempo**, only 1 multi, while sibling Feral Pack (53.9) runs 4 multi and 0 tempo. |
| **Arcane Academy** | 45.5 | 2 multi vs Elemental Storm's 5, plus 2 tempo. |
| **Black Sails** | 47.4 | **0 multi-target** — the only deck in the tier with none — against Dark Shadows' 3. |

### 25.4 Recommended composition levers

1. **Black Sails: +2 multi-target**, swapping its single-target and tempo slots. It is the only
   zero-AoE deck and its guild sibling with 3 AoE is the tier leader.
2. **Magical Music: convert 2 of its 3 splash into multi-target**, and move 2 gear slots from
   offense to defense. It is the extreme on three separate axes and sits 6.1 points below the next
   worst deck.
3. **Trashfighters Fury and Showstoppers: cut tempo to at most 1**, converting the rest to AoE.
   Zero of the top six decks run any tempo at all.
4. **Do not simply add AoE to Imperial Legion decks** — it is the guild where the relationship
   inverts, and it is already the top guild at 55.0.

**Caveat on causation.** These are 18 observations with confounded guild identity. The correlations
justify a targeted experiment — change Black Sails and Magical Music, re-sweep, and see whether the
predicted movement appears — not a tier-wide rebuild on the strength of an r-value.

### 25.5 Engine bug found and fixed during this audit

The PLAY/COMBAT collapse (§24) shipped with `_run_ai_play_phase` calling `_execute_end_phase()`
*after* `_run_ai_combat`, which already ends the turn itself. In live play that advanced the turn
twice, consuming the player's turn and handing the AI back-to-back turns until it won — reported as
"turns keep advancing even without the player playing anything."

**The headless simulator did not catch it, and could not have.** With both seats on the AI the
turns recurse: side A's end-phase starts side B's whole turn inside its own stack frame, so the
entire match resolves in the innermost call and the duplicate `_execute_end_phase()` only runs as
the stack unwinds, after the match is already decided. Re-running the sweep on the fixed build
returns **all 324 matchup cells bit-identical** — the bug was completely inert in AI-vs-AI and only
manifested when a real player's turn actually waited for input. The round-17 balance numbers
therefore stand.

`_run_player_combat` was removed at the same time: it was dead after the collapse and was a second
path into `_execute_end_phase()`.

## 26. Round 19 — the stance fix, and what it revealed

Seed 20250, 129,600 matches, timeout 0.0001, player-seat 0.5018. Compared against round 18.

The round's changes were the stance-aware keyword fix (a keyword printed on an ability slot is live
only in that stance; 110 of 363 cards also listed their ability's keyword in the always-on top-level
array, which defeated it) plus the new DESPAWN keyword on Mushroom Spirit Taylor.

| | R18 | **R19** |
|---|---:|---:|
| Deck spread | 20.2 | **28.1** |
| Guild band | 12.2 | **19.3** |
| Timeout rate | 0.0001 | 0.0001 |
| Player seat | 0.5024 | 0.5018 |

| Guild | R18 | R19 | Δ |
|---|---:|---:|---:|
| Shadow Legion | 53.5 | **60.3** | **+6.8** |
| Gourmet Guild | 53.0 | 56.6 | +3.7 |
| Trashfighters | 49.3 | 50.3 | +1.0 |
| Imperial Legion | **55.0** | **48.0** | **−7.0** |
| Mages Guild | 46.4 | 43.6 | −2.8 |
| Bards College | 42.8 | 41.1 | −1.7 |

Imperial Legion was the guild built on always-on VALOR / COMMAND / INSPIRE auras. Making keywords
respect their printed slot took that away and Shadow Legion inherited the tier: Legion Bulwark −9.7,
Fury of the Empress −6.4, against Death & Taxes +8.1 and Black Sails +5.8. Tier-wide healing fell
22% and resisted damage 10% — the same fix removing always-on defensive keywords.

**The balance was propped up by the bug.** These numbers are worse and truer, and the R17/R18
recommendations were computed against distorted data. Every correlation in §25 was therefore
recomputed against R19 before being acted on (§27).

## 27. Round 20 — the composition reseed

Seed 20250, 129,600 matches. Eight decks reseeded within their own guild pools; the three top decks
and Legion Bulwark deliberately untouched.

### 27.1 §25's correlations survived R19

| Category | r (R18) | r (R19) | top6 / bot6 (R19) |
|---|---:|---:|---|
| `special.offense_splash` | −0.646 | **−0.697** | 0.00 / 1.00 |
| `special.tempo_control` | −0.720 | **−0.605** | 0.33 / 2.17 |
| `special.friendly_buff` | +0.293 | **+0.409** | 4.50 / 3.17 |
| `gear.offense` | −0.289 | −0.274 | 2.67 / 3.83 |
| `gear.defense` | +0.220 | +0.213 | 3.50 / 2.00 |
| `special.offense_multi` | +0.442 | +0.240 | 2.83 / 1.67 |

Splash and tempo got *worse*, friendly-buff got stronger, and multi-target weakened but stayed
positive. The winning profile is: **zero splash, at most one tempo, four-plus friendly buffs, some
defensive gear.**

### 27.2 The reseed

Tier totals moved along every measured gradient: splash 7→2, tempo 20→11, multi 43→52, buff 67→71,
offense gear 64→56, defense gear 39→44. All 18 decks re-validate through `DeckDefinition.validate`.

| | R19 | **R20** |
|---|---:|---:|
| Deck spread | 28.1 | **21.3** |
| Guild band | 19.3 | **16.6** |
| Decks outside 45–55% | 9 | **7** |

**Bards College was the success.** The guild went 41.1 → **46.1 (+5.0)**, from worst to fifth.
Magical Music, the tier's floor, went 35.7 → **42.7 (+7.1)**; Showstoppers 41.8 → **48.7 (+6.9)** and
is now in band. Cutting Ring Toss (splash) and Showstopper/Lullaby (tempo) for Fire Dance
(multi-target) and free Common potions did exactly what the correlations predicted.

### 27.3 The Mages reseed BACKFIRED, and that is the round's real finding

| Deck | R19 | R20 | Δ |
|---|---:|---:|---:|
| Elemental Storm | 49.4 | **45.9** | **−3.5** |
| Arcane Academy | 43.4 | 42.2 | −1.2 |
| Alchemical Chaos | 40.2 | 41.8 | +1.6 |

Mages Guild fell 43.6 → 42.4 and is now the bottom guild. Elemental Storm lost Chain Lightning
(splash) and Mass Dispel (tempo) — both "bad" by the tier correlation — and gained Mana Surge and a
Ring of Warding, both "good". It got worse by 3.5 points.

**This is an ecological fallacy and it should be treated as a standing warning.** A correlation
measured ACROSS decks does not license a change WITHIN one. Splash and tempo correlate with losing
because losing decks carry them; Elemental Storm was the deck that used them well. `outlier_cards.py
--within-guild` says the same thing directly: Elemental Storm's edge over its guild siblings is its
fire package (Firestorm, Flame Staff, Fire Mage Mik), never its tempo slots, and the cards added to
the two losing Mages decks (Arcane Barrier −10.3, Ring of Warding −7.4, Blizzard −7.4) sit on the
losing side.

**Correction applied.** Chain Lightning and Mass Dispel are restored to Elemental Storm, paid for by
the Ring of Warding and one Mana Surge; one Mana Surge is kept, because a zero-buff deck was a
genuine outlier. Reseed on tier correlations only where a deck is an EXTREME on an axis (Magical
Music's 3 splash, Showstoppers' 4 tempo) — never to nudge a deck already at the mean.

### 27.4 The guild band is a CARD POOL problem, not a deck-list problem

The ceiling on any reseed. Counting only what each guild's pool *contains*:

| Guild | R19 win% | buff specials | defense gear | splash | tempo |
|---|---:|---:|---:|---:|---:|
| Shadow Legion | 60.3 | 5 | 2 | 0 | 1 |
| Gourmet Guild | 56.6 | 5 | 4 | 0 | 1 |
| Trashfighters | 50.3 | 5 | 3 | 0 | 1 |
| Imperial Legion | 48.0 | 4 | 2 | 0 | 0 |
| Mages Guild | 43.6 | 2 | 2 | 1 | 2 |
| Bards College | 41.1 | 2 | **0** | 1 | 3 |

Pool `(buff + defense gear)` against guild win rate: **r = +0.82**. Pool `(splash + tempo)`:
**r = −0.67**.

**Bards College owns zero defensive gear** — all six of its gear cards are offense, plus one potion.
Mages owns two buff specials against Shadow's five. No deck list can be dealt cards its guild does
not have, which is why §25's "move 2 gear slots from offense to defense" was never executable for
Magical Music. Closing the last of the guild band needs **new cards** (or repurposed ones), not
another reseed: give Bards a defensive gear card and a second buff special, and give Mages a third
buff special.

## 28. Round 21 — scaled element ticks, measured alone

Seed 20250, 129,600 matches. The deck lists are round 20's; the only change is the element rules —
Fire/Storm/Poison ticks scaling with their stack count, plus the flame-vs-HP and storm-vs-shield pool
affinities. Storm still flipped its 50/50 true-damage coin and HIGH_HEAT still nullified burn.

| Guild | R20 | R21 | Δ |
|---|---:|---:|---:|
| Gourmet Guild | 55.8 | **62.3** | **+6.5** |
| Shadow Legion | 58.9 | 58.9 | 0.0 |
| Trashfighters | 50.1 | **56.1** | **+6.0** |
| Bards College | 46.1 | 47.3 | +1.2 |
| Imperial Legion | 46.7 | **38.3** | **−8.4** |
| Mages Guild | 42.4 | **37.0** | **−5.4** |

Guild band **16.6 → 25.3** — the widest this audit has recorded. Legion Bulwark fell to **36.1%**.

**Scaled damage-over-time is a shield-deck killer and a resistance-deck gift.** The guilds that
gained are the ones that can refuse the tick: Gourmet owns HIGH_HEAT (which nullified burn outright
in this build) and the tier's deepest defensive gear. The guilds that collapsed are the ones whose
plan is a big shield — Legion Bulwark is the shield deck, and a 5-stack storm tick that also
half-bypassed shields went straight through it.

This round is a **decomposition point, not a shippable state**: it isolates "scaling + affinity" from
the two follow-up rules measured in round 22.

## 29. Round 22 — final element rules, and the lever that actually matters

Seed 20250, 129,600 matches. Three changes on top of round 21: HIGH_HEAT halves burn instead of
nullifying it, storm's 50/50 true-damage branch is removed (it always goes through the shield), and
Elemental Storm's deck is restored (§27.3).

**All three together moved the tier by almost nothing.**

| Guild | R21 | R22 | Δ |
|---|---:|---:|---:|
| Gourmet Guild | 62.3 | 61.8 | −0.4 |
| Shadow Legion | 58.9 | 59.1 | +0.2 |
| Trashfighters | 56.1 | 56.4 | +0.3 |
| Bards College | 47.3 | 47.9 | +0.5 |
| Imperial Legion | 38.4 | 38.5 | +0.2 |
| Mages Guild | 37.0 | 36.3 | −0.7 |

Guild band 25.2 → **25.5**. Every guild moved less than a point.

### 29.1 Why the storm change cancelled itself

Removing the true-damage branch does two opposing things at once, and they are almost exactly the
same size. Storm no longer bypasses shields at all (which *helps* shield decks), but the +50% shield
affinity now applies to **100%** of storm ticks instead of 50% (which *hurts* them). Net effect on
Imperial Legion, the guild that lives behind shields: **+0.2**.

The rule is still worth having — storm having one statable job beats a coin flip — but it is not a
balance lever, and it should not be reached for as one.

### 29.2 HIGH_HEAT halving is a smaller lever than it looks

Gourmet Guild lost **0.4** from a change that took its signature keyword from full immunity to a
halving. HIGH_HEAT is on few enough cards, against few enough fire sources, that the tier barely
notices. It was worth doing on design grounds — the immunity was an accident of `int(1 * 0.5)`
rather than an intent — but it does not pay for Gourmet's lead.

### 29.3 The real finding: the scaled tick IS the distortion

Against round 20 (the last build before the element rules changed):

| Guild | R20 | R22 | Δ |
|---|---:|---:|---:|
| Gourmet Guild | 55.8 | **61.8** | **+6.0** |
| Trashfighters | 50.1 | **56.4** | **+6.3** |
| Bards College | 46.1 | 47.9 | +1.8 |
| Shadow Legion | 58.9 | 59.1 | +0.1 |
| Mages Guild | 42.4 | **36.3** | **−6.1** |
| Imperial Legion | 46.7 | **38.5** | **−8.2** |

Guild band **16.5 → 25.5**; deck spread 21.3 → **33.9**; decks outside 45–55% **7 → 14**. Legion
Bulwark, the tier's shield deck, sits at 36.4.

Scaled damage-over-time is a large redistribution that neither follow-up rule touched. A 5-stack burn
dealt 5, then `ceil(5 x 1.5) = 8` to HP — against creatures whose HP is typically 6–9.

*(An earlier draft of this section called it "a shield-deck killer and a resistance-deck gift". Round
23 tested that directly and it is WRONG — see §30.2. It is left corrected rather than deleted because
the wrong reading survived two rounds of numbers that were consistent with it.)*

**The next lever is the tick constants, not another reseed.** `BURN_TICK_DAMAGE`,
`STORM_TICK_DAMAGE` and `POISON_TICK_DAMAGE` are all 1, and every point is multiplied by the stack
*and then* by the pool affinity. The scaling rule itself is sound and readable ("5 pips, 5 damage");
what needs pricing is what one pip is worth. Options, cheapest first:

1. **Drop the pool affinities to 1.25**, or apply them only when the tick is 3+. The affinity is
   currently compounding on top of the scale, which is where the 8-damage tick comes from.
2. **Sub-linear scale above a threshold** — e.g. full value to 3 stacks, half value beyond — keeping
   "more pips hurt more" while capping the runaway.
3. **Halve the base tick** for the two elements that also carry an affinity, leaving poison at 1.

Any of these is one constant and a re-sweep. What should NOT happen is reseeding decks to chase a
distortion that comes from the tick arithmetic — §27.3 is the standing warning about that.

## 30. Round 23 — halving the fire and storm ticks

Seed 20250, 129,600 matches. `BURN_TICK_DAMAGE` and `STORM_TICK_DAMAGE` drop from a full point per
stack to **0.5** (ceil at the point of use, so a single pip never deals zero); `POISON_TICK_DAMAGE`
stays at **1.0**. This is §29's option 3.

| Guild | R20 (pre-element) | R22 (full tick) | **R23 (half tick)** | R22→R23 |
|---|---:|---:|---:|---:|
| Shadow Legion | 58.9 | 59.1 | **60.8** | +1.8 |
| Trashfighters | 50.1 | 56.4 | **58.1** | +1.7 |
| Gourmet Guild | 55.8 | 61.8 | **57.7** | −4.1 |
| Bards College | 46.1 | 47.9 | **45.5** | −2.3 |
| Imperial Legion | 46.7 | 38.5 | **40.2** | +1.7 |
| Mages Guild | 42.4 | 36.3 | **37.6** | +1.3 |

| | R20 | R22 | **R23** |
|---|---:|---:|---:|
| Guild band | 16.5 | 25.5 | **23.2** |
| Deck spread | 21.3 | 33.9 | **33.4** |
| Outside 45–55% | 7 | 14 | **14** |

**Halving recovered 2.3 of the 9 points.** It did the intended thing to Gourmet (−4.1, as HIGH_HEAT
matters less when burn is weaker) and gave Imperial and Mages back about 1.5 each — but Shadow and
Trashfighters *also* gained, so the band closed far less than the per-pip cut suggests it should.

### 30.2 The shield-deck explanation was wrong

§29 attributed the R21/R22 distortion to scaled DoT punishing shield decks. Round 23 tests it
directly, correlating each deck's Δ(R20→R23) against how much defensive gear it runs:

**r = −0.003.** There is no relationship at all. Iron Chef (7 defensive gear) fell 3.3; Feral Pack
(3) gained **14.9**; Black Sails (0) fell 3.1. Shields are simply not the axis.

### 30.3 What the movement actually tracks

The decks that gained are creature-combat decks that swing repeatedly:

| Gained | Δ | | Lost | Δ |
|---|---:|---|---|---:|
| Feral Pack | **+14.9** | | Blades for Hire | −6.2 |
| Trashfighters Fury | **+10.0** | | Fury of the Empress | −5.9 |
| Dark Shadows | **+7.6** | | Legion Bulwark | −5.2 |
| Scrumptious Sizzle | +4.8 | | Arcane Academy | −4.9 |

**The leading hypothesis is attack frequency, not defence.** Stacks are applied *on hit*, and a stack
now adds damage every turn it survives — so a deck that attacks often compounds twice over, while a
deck that wins through Specials gains nothing from the change at all. That fits the guild picture:
Imperial Legion has almost no elemental proc package, and Mages Guild's "elemental" identity is
*direct* elemental damage from Specials rather than stack application — which is why the fire-and-storm
guild went DOWN when fire and storm got stronger.

This is a hypothesis, not a measured result. Testing it needs a per-deck "expected stacks applied per
turn" metric joined against Δ, the same way §30.2 tested and killed the shield reading. **Do not tune
on it until it has been tested** — the shield explanation also looked obvious and survived two rounds
before the data refuted it.

### 30.4 Where this leaves the element work

The scaling rule is implemented, verified (`tools/test_element_ticks.gd`, 20 assertions) and reads
well. The tier is NOT balanced around it: 23.2 band against 16.5 before, and 14 of 18 decks outside
band. The remaining levers, in order of how well-founded they are:

1. **Test the attack-frequency hypothesis** (§30.3) before any further tuning.
2. **Reduce the pool affinities** from 1.5 to ~1.25 — §29's option 1, still untried, and the one
   change that hits fire and storm without touching how stacks accumulate.
3. **Price poison.** It is the one tick still at a full point per stack and the only one that
   bypasses shields entirely, and it accounts for 42.6% of all damage dealt in the tier.

## 31. Round 24 — halving the proc chance of multi-attack creatures

Seed 20250, 129,600 matches. A creature whose effective SPEED exceeds
`MULTI_ATTACK_PROC_THRESHOLD` has its elemental proc chance multiplied by
`MULTI_ATTACK_PROC_MULT` (0.5), on the reasoning that it rolls that proc once per swing and so
accrues stacks in proportion to its attack count.

**Result: no measurable effect.** Guild band 23.2 → 23.2; every guild moved 0.1 or less except
Trashfighters at −0.4.

### 31.1 Why: the two card sets are disjoint

S25 contains **14** cards that can push a creature above one attack per turn (13 with a positive
`speed_modifier`, one HERDSTRIKE). **Zero of them carry any stacking-element proc.**

| Guild | multi-attack cards | of which carry a stacking proc |
|---|---:|---:|
| Bards College | 5 | 0 |
| Trashfighters | 5 | 0 |
| Imperial Legion | 4 | 0 |
| Shadow Legion | 0 | — |
| Gourmet Guild | 0 | — |
| Mages Guild | 0 | — |

Halving the proc chance of creatures that have no proc chance halves nothing. The one live path is
**speed-granting GEAR equipped onto a proc-carrying creature** — `tf_fury_amulet` grants FURY (+1
combat turn), and Trashfighters is the only guild that runs it alongside real proc weight, which is
exactly where the single −0.4 came from.

### 31.2 The rule is still right; it is just not a lever *yet*

Rolling a proc once per swing genuinely double-dips now that ticks scale with the stack, and that
asymmetry should be priced whether or not a current card exploits it. The rule is kept as **forward
pricing**: the first card printed with both multi-attack and an elemental proc would otherwise be
mispriced from day one, and it is far cheaper to have the rule in place than to discover it later.

It should NOT be counted as balance work. Nothing in the tier changed.

### 31.3 What the data actually points at

§30.3's attack-frequency hypothesis is now **refuted** alongside the shield hypothesis (§30.2). The
measured predictor is **elemental proc weight** — the sum of `elemental_chance` across a deck's
cards, restricted to stacking elements — against the gain from the whole element change:

**r = +0.544**, the strongest relationship this audit has found for the element work.

| Deck | proc weight | Δ (R20→R23) |
|---|---:|---:|
| Feral Pack | 1200 | **+14.9** |
| Trashfighters Fury | 1050 | **+10.0** |
| Dark Shadows | 1200 | **+7.6** |
| Blades for Hire | 100 | −6.2 |
| Fury of the Empress | 0 | −5.9 |
| Legion Bulwark | 0 | −5.2 |

Two explicable exceptions: Scrumptious Sizzle and Forager's Table gained (+4.8, +3.7) on zero proc
weight — Gourmet gains **defensively** from HIGH_HEAT and its resistance package as everyone else's
ticks get stronger, rather than by dealing tick damage itself.

**The lever that tracks the problem is the proc itself, tier-wide** — the printed `elemental_chance`
values, or the number of stacks a landed proc applies. That scales against Shadow's 800 and
Trashfighters' 500 proportionally while barely touching Imperial's 100. Targeting a *subset* of
proc-carriers (as this round did) cannot work when the subset is empty.

### 31.4 Three hypotheses, two refuted, one measured

Worth recording as method, because two plausible stories survived multiple rounds of consistent
numbers before being tested and killed:

| Hypothesis | Test | Verdict |
|---|---|---|
| Scaled DoT punishes shield decks | correlate Δ against defensive gear | **r = −0.003 — refuted** |
| Scaled DoT rewards attack frequency | count multi-attack cards; sweep the nerf | **disjoint sets, no effect — refuted** |
| Scaled DoT rewards stack application | correlate Δ against elemental proc weight | **r = +0.544 — supported** |

Correlate the *direct mechanism* before tuning on a story about it.
