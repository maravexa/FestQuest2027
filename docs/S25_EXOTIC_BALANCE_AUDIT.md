# S25 Exotic-tier balance audit — round 7

**Every number in rounds 1–6 was measured with auras switched off. This round is the first
that measures the game players actually play.**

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
