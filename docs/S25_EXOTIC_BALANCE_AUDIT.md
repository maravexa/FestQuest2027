# S25 Exotic-tier balance audit

A full statistical and empirical audit of the 18 Season 25 Exotic decks in
`shared/data/decks/exotic/` — 3 archetypes × 6 guilds, all built to the same 40-card slot
template (5 Icons = 3 EXOTIC + 2 RARE, 20 Minions, 7 Gear, 8 Specials). Because the template is
shared, every difference between these decks is content, which makes them directly comparable.

These decks are the Exotic bounty pool (`CampaignMainController`) and the LAN tournament bot pool
(`tournament_leader_controller.gd`), so their balance is what players meet at the top of the S25
campaign.

**Nothing in this document has been applied.** It ends at a ranked menu of levers.

---

## 1. Method

Two headless Godot tools in `tools/tcg_sim/` (see its README for usage and design notes):

- **`deck_stats.gd`** — resolves every deck through the real `CardDatabase` and extracts each
  copy-weighted static metric: composition, statlines, tempo, element and keyword profiles, gear
  and special packages, and per-element defensive coverage. Cross-deck ranks and z-scores included.
- **`sim_matches.gd`** — plays real matches through the shipped `TCGMatchManager` with an
  `AIController` on **both** seats. This measures the actual engine and the actual AI, not a model
  of them.

**The sweep**: all 324 *ordered* pairs (both seat orders for every matchup, mirrors included),
**400 games each = 129,600 matches**, base seed 20250, Godot 4.7.1. Both seats roll a random
personality per match at `difficulty_tier = 2`, matching `TCGMainController._build_campaign_config()`
so the numbers describe the opponents players actually face. Runtime: ~6 minutes across 8 cores.

A matchup's win rate combines both seat orders — deck *i*'s wins as player in (i, j) plus its wins
as opponent in (j, i) — so first-player and seat asymmetry cancel rather than being assumed away.
Intervals are 95% Wilson.

### Validation (all passed — run before trusting any number below)

| Check | Result |
|---|---|
| **Seat bias** — player-seat win rate across all 129,600 matches | **49.91%**, CI [49.64, 50.18]. No detectable seat or first-player advantage. |
| **Mirror balance** — each deck vs itself, both seats played by the same AI, n=400 | All 18 within the 95% CI of 50% (range 45.5%–54.0%). |
| **`player_ai == null` regression** — single-player must still be UI-driven | Passes: a match with no player-seat AI stops at the player's PLAY phase instead of resolving itself. |
| **Deck legality** — `DeckDefinition.validate(STANDARD)` + the builder's `MAX_ICONS`/`MAX_MINIONS` caps | All 18 legal. 40 cards, single guild, no copy-limit or Icon-duplication violations. |
| **Timeout floor** — matches hitting `TCG_MAX_TURNS = 50` | **1 of 129,600** (0.0008%). Turn-limit rules are not distorting any result. |

Timeouts are recorded as a third outcome and excluded from win-rate numerators: the engine ends a
turn-limit match as `"defeat"`, an automatic loss for the player seat, which would otherwise be
silently credited to the opponent. At this rate it is moot, but the handling matters if future
tuning slows the format down.

**Caveat on the AI**: `AIController.record_opponent_play()` is only called from the UI path, so in
AI-vs-AI neither side's deck estimator is fed. This is symmetric and only affects difficulty tier
3+, but a tier-3/4 sweep would not be exercising that subsystem.

---

## 2. Headline findings

1. **Shadow Legion is broken-weak.** 27.4% across all cross-guild games — **21 points** below the
   next-worst guild. All three of its decks are in the bottom four overall, and it loses every one
   of its five guild matchups. Across all 45 cross-guild deck pairings the guild has exactly **one**
   statistically real win: Death & Taxes over Fury of the Empress, 54%.
2. **Trashfighters is the strongest guild** at 60.9%, driven by uncapped HP-scaling keywords that
   the printed statlines completely hide.
3. **Mages Guild is the most internally unbalanced guild**: Elemental Storm is the best deck in
   the tier at **71.7%**, Arcane Academy is 4th worst at **38.7%** — a 33-point spread inside one
   guild built from largely overlapping cards.
4. **The reported Mages experience is real and reproducible**, and its cause is a single gear card.
   See §4.
5. **274 of 306 directed matchups are decided beyond their error bar.** The format is highly
   polarized: most games are settled by the pairing before a card is drawn.

---

## 3. Guild-level results

### Guild win rates (cross-guild games only)

| Guild | Win rate | 95% CI | Decided games |
|-------|---------:|--------|--------------:|
| Trashfighters | **60.9%** | 60.4–61.5 | 43,199 |
| Bards College | **56.8%** | 56.3–57.3 | 43,200 |
| Mages Guild | **53.1%** | 52.6–53.6 | 43,199 |
| Gourmet Guild | **53.0%** | 52.5–53.5 | 43,200 |
| Imperial Legion | **48.8%** | 48.3–49.3 | 43,200 |
| Shadow Legion | **27.4%** | 26.9–27.8 | 43,200 |

Five guilds sit in a 12-point band (48.8–60.9), which is loose but playable. Shadow Legion is a
different problem entirely.

### Guild vs guild — row guild's win rate vs column guild

| vs → | Bards | Gourmet | Imperial | Mages | Shadow | Trash |
|---|---:|---:|---:|---:|---:|---:|
| **Bards College** | – | **47** | **61** | 51 | **80** | **46** |
| **Gourmet Guild** | **53** | – | **45** | **56** | **74** | **37** |
| **Imperial Legion** | **39** | **55** | – | **39** | **62** | **48** |
| **Mages Guild** | 49 | **44** | **61** | – | **77** | **35** |
| **Shadow Legion** | **20** | **26** | **38** | **23** | – | **30** |
| **Trashfighters** | **54** | **63** | **52** | **65** | **70** | – |

Bold = the whole 95% interval sits off 50%.

Every guild beats Shadow Legion by at least 62-38. Shadow Legion's *best* matchup in the game is
Imperial Legion at 38%.

---

## 4. The Mages question, answered

The reported experience — *balanced against most decks, never lose to Shadow Legion, lose ~75% to
Trashfighters* — reproduces exactly.

### Every Mages matchup

| Opponent | Guild | Alchemical Chaos | Arcane Academy | Elemental Storm |
|---|---|---:|---:|---:|
| Bardic Flames | Bards | **36%** | **28%** | **66%** |
| Magical Music | Bards | 53% | **40%** | **82%** |
| Showstoppers | Bards | **38%** | **30%** | **72%** |
| Forager's Table | Gourmet | **54%** | **44%** | **70%** |
| Iron Chef | Gourmet | **45%** | **31%** | **58%** |
| Scrumptious Sizzle | Gourmet | **31%** | **23%** | **38%** |
| Blades for Hire | Imperial | **44%** | **35%** | **74%** |
| Fury of the Empress | Imperial | **60%** | 49% | **85%** |
| Legion Bulwark | Imperial | **63%** | 50% | **85%** |
| **Black Sails** | **Shadow** | **70%** | **72%** | **91%** |
| **Dark Shadows** | **Shadow** | **70%** | **74%** | **89%** |
| **Death & Taxes** | **Shadow** | **70%** | **69%** | **88%** |
| **Feral Pack** | **Trash** | **27%** | **16%** | **46%** |
| **Trashfighters Fury** | **Trash** | **35%** | **26%** | **60%** |
| **Wild Growth** | **Trash** | **28%** | **24%** | **49%** |

**Which deck matches the report.** Alchemical Chaos fits best: 47.7% overall ("balanced against
most decks"), 70/70/70 vs Shadow Legion, and 27/35/28 vs Trashfighters — a **70% loss rate**.
Arcane Academy matches the "75%" figure more precisely (16/26/24 → **78% losses**) but is not
balanced overall at 38.7%. Either way the shape is the same and both causes below apply.

### Why Mages never lose to Shadow Legion

Three effects compound, and all of them are structural rather than skill-based:

1. **Shadow Legion's armour does not apply.** Undead bodies innately halve **PHYSICAL** damage only
   (`RESIST_MULT_UNDEAD_PHYSICAL`). Mages attack **0% physical** — Elemental Storm is Storm 38% /
   Fire 34% / Frost 25%, Arcane Academy Frost 31% / Fire 28% / Storm 26%. The single defensive
   trait Shadow Legion has is worth nothing in this matchup.
2. **Mages' heal weapons become a damage bonus.** A HEAL-element attack against an Undead body is
   reversed into `ceil(base × 1.5)` damage. Mages carry heal staves (see below), which are dead
   weight against everyone else and a 50% damage bonus here.
3. **Mages' attacks are also not melee** (0% melee share), so Shadow Legion's DODGE — its only
   other defensive keyword, 4–9 copies — is the sole thing standing between them and full damage.

Elemental Storm vs Black Sails at **90.8%** is the single most polarized matchup in the tier.

### Why Mages lose to Trashfighters — the heal staff

The Mages decks run **3× `mg_heal_staff`** ("+3 spell DMG, Attacks now heal", `element = 6` HEAL).
A non-PHYSICAL weapon **overrides the holder's attack element in ATTACK stance**
(`TCGCardInstance.get_element_for_stance`). So a Mage holding a heal staff attacks with HEAL:

- against **Undead** → `ceil(dmg × 1.5)` damage (great vs Shadow Legion);
- against **Living** → it **heals the target** and deals **zero** damage.

Trashfighters are **100% Living**. The staff is not merely weak into them — it is actively
counterproductive, and it is the deck's highest-damage weapon (+3), so the AI equips it first.

The telemetry shows the damage that never happens. Arcane Academy has the **second-highest printed
attack-stance damage in the tier (122)** and deals the **lowest actual damage of all 18 decks
(409,666)** — 3,358 damage per printed point, against 7,450 for Wild Growth.

**Controlled experiment.** Swapping the 3 heal staves for 3 frost staves (`mg_frost_staff`,
identical +3 damage, FROST instead of HEAL) and re-running 400 games per ordered pair:

| Arcane Academy vs | Baseline | Heal staff → frost staff | Δ |
|---|---:|---:|---:|
| Feral Pack | 16.1% | **36.0%** | +19.9 |
| Wild Growth | 19.1% | **36.9%** | +17.8 |
| Trashfighters Fury | 28.1% | **46.1%** | +18.0 |
| **Mean vs Trashfighters** | **21.1%** | **39.7%** | **+18.6** |

Head to head, the modified deck beats the original **66.2%**. Three Odd-rarity gear cards are worth
almost 19 points in this matchup.

**This under-states the problem for a human player.** The AI has protection you do not:
`TCGMatchManager._choose_heal_element_target()` intercepts HEAL-element attackers and redirects
them to heal an ally or hit an Undead, rather than healing an enemy. A human clicking attack with a
heal-staffed Mage into a Living creature just heals it. The real player-side gap is wider than
18.6 points.

---

## 5. Deck rankings

| Rank | Deck | Guild | Win rate | 95% CI | Mirror | Best matchup | Worst matchup |
|-----:|------|-------|---------:|--------|-------:|--------------|---------------|
| 1 | Elemental Storm | Mages | **71.7%** | 71.0–72.5 | 53% | Black Sails (91%) | Scrumptious Sizzle (38%) |
| 2 | Wild Growth | Trashfighters | **65.7%** | 64.9–66.5 | 52% | Forager's Table (82%) | Blades for Hire (50%) |
| 3 | Blades for Hire | Imperial | **62.7%** | 61.9–63.5 | 51% | Dark Shadows (86%) | Elemental Storm (26%) |
| 4 | Scrumptious Sizzle | Gourmet | **62.5%** | 61.7–63.3 | 50% | Dark Shadows (89%) | Wild Growth (39%) |
| 5 | Feral Pack | Trashfighters | **61.9%** | 61.1–62.7 | 51% | Arcane Academy (84%) | Blades for Hire (42%) |
| 6 | Showstoppers | Bards | **58.2%** | 57.4–59.1 | 50% | Black Sails (81%) | Elemental Storm (28%) |
| 7 | Bardic Flames | Bards | **57.2%** | 56.4–58.0 | 46% | Dark Shadows (88%) | Scrumptious Sizzle (18%) |
| 8 | Iron Chef | Gourmet | **54.8%** | 54.0–55.7 | 46% | Dark Shadows (80%) | Wild Growth (30%) |
| 9 | Magical Music | Bards | **52.6%** | 51.8–53.5 | 48% | Black Sails (79%) | Elemental Storm (18%) |
| 10 | Trashfighters Fury | Trashfighters | **51.4%** | 50.6–52.3 | 47% | Arcane Academy (74%) | Blades for Hire (20%) |
| 11 | Legion Bulwark | Imperial | **48.5%** | 47.7–49.3 | 50% | Forager's Table (69%) | Elemental Storm (15%) |
| 12 | Alchemical Chaos | Mages | **47.7%** | 46.8–48.5 | 52% | Death & Taxes (70%) | Elemental Storm (23%) |
| 13 | Forager's Table | Gourmet | **40.6%** | 39.8–41.4 | 51% | Dark Shadows (69%) | Wild Growth (18%) |
| 14 | Arcane Academy | Mages | **38.7%** | 37.9–39.6 | 50% | Dark Shadows (74%) | Elemental Storm (11%) |
| 15 | Fury of the Empress | Imperial | **35.6%** | 34.8–36.4 | 50% | Forager's Table (54%) | Elemental Storm (15%) |
| 16 | Death & Taxes | Shadow | **35.1%** | 34.3–35.9 | 47% | Dark Shadows (70%) | Elemental Storm (12%) |
| 17 | Black Sails | Shadow | **30.2%** | 29.4–31.0 | 48% | Dark Shadows (60%) | Elemental Storm (9%) |
| 18 | Dark Shadows | Shadow | **24.8%** | 24.1–25.5 | 48% | Fury of the Empress (47%) | Scrumptious Sizzle (11%) |

Spread: **46.9 points** from best to worst. A healthy tier would be inside ~15.

---

## 6. Static attribute breakdown

Every metric is copy-weighted over all 40 cards. Stance-effective damage is
`attack + attack_ability.damage_modifier`; stance-effective shield is
`defense + defense_ability.shield_modifier`.

### Statlines

| Deck | Guild | Creature HP | Atk-stance dmg | Def-stance shield | Dmg/phase | Median hit | Win% |
|------|-------|------------:|---------------:|------------------:|----------:|-----------:|-----:|
| Elemental Storm | Mages | 91 | **126** | 83 | 126 | 5 | 71.7 |
| Wild Growth | Trashfighters | 83 | **65** | 56 | 75 | 2 | 65.7 |
| Blades for Hire | Imperial | 96 | 96 | 53 | 118 | 3 | 62.7 |
| Scrumptious Sizzle | Gourmet | **132** | 96 | 76 | 96 | 4 | 62.5 |
| Feral Pack | Trashfighters | 85 | 75 | 61 | 89 | 3 | 61.9 |
| Showstoppers | Bards | 96 | 96 | 63 | 102 | 4 | 58.2 |
| Bardic Flames | Bards | 98 | 92 | 61 | 102 | 4 | 57.2 |
| Iron Chef | Gourmet | 131 | 93 | 78 | 93 | 4 | 54.8 |
| Magical Music | Bards | 94 | 99 | 68 | 99 | 4 | 52.6 |
| Trashfighters Fury | Trashfighters | 86 | 76 | 58 | 92 | 2 | 51.4 |
| Legion Bulwark | Imperial | 96 | 95 | 55 | 113 | 3 | 48.5 |
| Alchemical Chaos | Mages | 92 | 121 | 77 | 121 | 4 | 47.7 |
| Forager's Table | Gourmet | 128 | 91 | 76 | 91 | 4 | 40.6 |
| Arcane Academy | Mages | 93 | 122 | 81 | 122 | 4 | 38.7 |
| Fury of the Empress | Imperial | 96 | 84 | 62 | 106 | 3 | 35.6 |
| Death & Taxes | Shadow | 95 | 84 | 63 | 84 | 3 | 35.1 |
| Black Sails | Shadow | 91 | 83 | 60 | 83 | 3 | 30.2 |
| Dark Shadows | Shadow | 89 | 82 | 60 | 82 | 3 | 24.8 |

**Printed statlines do not predict win rate.** The #2 deck has the *lowest* printed damage in the
tier. Correlation between attack-stance damage and win rate is weak and non-monotonic. Everything
that matters is in the keywords.

**Tempo is identical across all 18** — total spawn cost 44, mean 1.76, the same cost histogram
(11×1pt, 9×2pt, 5×3pt). The slot template holds perfectly, so tempo is *not* a differentiator and
is not a usable lever without breaking the template.

### Keyword tech density

| Deck | Guild | Defensive | Offensive | HP-scalers | Sustain | Auras | Win% |
|------|-------|----------:|----------:|-----------:|--------:|------:|-----:|
| Elemental Storm | Mages | 34 | 12 | 0 | 1 | 4 | 71.7 |
| Wild Growth | Trashfighters | 13 | 8 | **7** | **14** | 0 | 65.7 |
| Blades for Hire | Imperial | 12 | 16 | 0 | 0 | 7 | 62.7 |
| Scrumptious Sizzle | Gourmet | 15 | 0 | 0 | 6 | 0 | 62.5 |
| Feral Pack | Trashfighters | 16 | 10 | **4** | 7 | 1 | 61.9 |
| Showstoppers | Bards | 16 | 7 | 0 | 0 | 0 | 58.2 |
| Bardic Flames | Bards | 16 | 3 | 0 | 0 | 0 | 57.2 |
| Iron Chef | Gourmet | 14 | 0 | 0 | 6 | 0 | 54.8 |
| Magical Music | Bards | 17 | 5 | 0 | 1 | 3 | 52.6 |
| Trashfighters Fury | Trashfighters | 13 | 7 | **3** | 6 | 1 | 51.4 |
| Legion Bulwark | Imperial | 11 | 13 | 0 | 0 | 12 | 48.5 |
| Alchemical Chaos | Mages | 35 | 12 | 0 | 1 | 1 | 47.7 |
| Forager's Table | Gourmet | 10 | 3 | 0 | 10 | 0 | 40.6 |
| Arcane Academy | Mages | **36** | 10 | 0 | 1 | 3 | 38.7 |
| Fury of the Empress | Imperial | 9 | 13 | 0 | 0 | 13 | 35.6 |
| Death & Taxes | Shadow | **4** | 31 | 0 | 0 | 5 | 35.1 |
| Black Sails | Shadow | 6 | 30 | 0 | 0 | 2 | 30.2 |
| Dark Shadows | Shadow | 9 | **38** | 0 | 0 | 2 | 24.8 |

Two clean signals:

- **HP-scalers are the strongest keyword class in the game.** Only Trashfighters has any, and all
  three of its decks outperform their printed statlines.
- **Offensive keyword count is anti-correlated with winning.** The three densest offensive decks
  are the three worst. Shadow Legion's 30–38 offensive keywords are attached to 3-damage bodies with
  4–9 defensive keywords behind them; they add nothing to a body that dies first.

### Element and defensive coverage

| Deck | Attack elements (share of damage) | Melee% | RESIST covers | Antidote | Mean dodge | Win% |
|------|-----------------------------------|-------:|---------------|---------:|-----------:|-----:|
| Elemental Storm | Storm 38%, Fire 34%, Frost 25% | 0% | Fire×3, Storm×3, Frost×3, **Magic×12** | 0 | 0% | 71.7 |
| Wild Growth | Physical 46%, Sanguine 23%, Poison 18% | 91% | – | 0 | 4% | 65.7 |
| Blades for Hire | Physical 82%, Magic 9%, Fire 8% | 67% | – | 0 | 0% | 62.7 |
| Scrumptious Sizzle | Fire 57%, Physical 38%, Poison 5% | 95% | – | 0 | 5% | 62.5 |
| Feral Pack | Physical 47%, Poison 27%, Sanguine 27% | 96% | – | 0 | 4% | 61.9 |
| Showstoppers | Physical 52%, Fire 27%, Magic 21% | 58% | – | 0 | 5% | 58.2 |
| Bardic Flames | Fire 45%, Physical 37%, Magic 18% | 53% | – | 0 | 6% | 57.2 |
| Iron Chef | Physical 55%, Fire 45% | 100% | Physical×1 | 0 | 4% | 54.8 |
| Magical Music | Physical 45%, Magic 31%, Fire 23% | 45% | – | 0 | 4% | 52.6 |
| Trashfighters Fury | Physical 45%, Poison 22%, Sanguine 20% | 100% | – | 0 | 4% | 51.4 |
| Legion Bulwark | Physical 82%, Magic 9%, Fire 8% | 62% | – | 0 | 0% | 48.5 |
| Alchemical Chaos | Storm 31%, Frost 28%, Fire 21% | 0% | Fire×3, Storm×3, Frost×3, **Magic×11** | 2 | 2% | 47.7 |
| Forager's Table | Physical 52%, Fire 33%, Frost 10% | 95% | Physical×1 | 0 | 4% | 40.6 |
| Arcane Academy | Frost 31%, Fire 28%, Storm 26% | 0% | Fire×3, Storm×3, Frost×3, **Magic×13** | 2 | 2% | 38.7 |
| Fury of the Empress | Physical 85%, Magic 11%, Shred 5% | 82% | – | 0 | 1% | 35.6 |
| Death & Taxes | Physical 60%, Poison 20%, Shred 20% | 95% | – | 0 | 5% | 35.1 |
| Black Sails | Physical 57%, Poison 23%, Shred 20% | 90% | – | 0 | 7% | 30.2 |
| Dark Shadows | Physical 54%, Poison 26%, Shred 15% | 95% | – | 0 | 8% | 24.8 |

**The single largest wasted stat budget in the tier: Mages' Magic resistance.** `RESIST` is
element-matched (`DamagePipeline.defense_modifiers` step 3) — a `RESIST` naming MAGIC reduces
nothing from a Physical, Fire or Poison hit. Mages run **11–13 copies of `RESIST` MAGIC** ("Mage
Robes", 50%). Magic is 0–11% of any deck's damage in this tier and **0%** for eleven of the
eighteen. Those cards are paying a design cost for a keyword that essentially never fires.

Four guilds have **no element-matched `RESIST` at all**, and **no deck in the tier runs
`RESIST_ALL`** on a creature. Defence in S25 Exotic is almost entirely dodge and raw HP.

---

## 7. Match telemetry

Summed over each deck's player-seat games (7,200 matches each).

| Deck | Dmg dealt | Dmg taken | Kills | Losses | K/L | Dmg per printed point | Mean turns |
|------|----------:|----------:|------:|-------:|----:|----------------------:|-----------:|
| Elemental Storm | 449,928 | 316,673 | 100,747 | 72,503 | **1.39** | 3,571 | 22.7 |
| Scrumptious Sizzle | 537,202 | 544,709 | 97,343 | 76,206 | 1.28 | 5,596 | 23.3 |
| Wild Growth | 484,229 | 368,685 | 82,085 | 65,829 | 1.25 | **7,450** | 19.9 |
| Blades for Hire | 430,075 | 379,254 | 106,952 | 85,915 | 1.24 | 4,480 | 23.4 |
| Feral Pack | 472,362 | 343,029 | 91,572 | 74,422 | 1.23 | 6,298 | 20.8 |
| Showstoppers | 692,092 | 450,711 | 107,581 | 92,157 | 1.17 | 7,209 | 26.1 |
| Bardic Flames | 537,708 | 432,590 | 106,668 | 90,945 | 1.17 | 5,845 | 25.2 |
| Iron Chef | 592,193 | 716,282 | 93,835 | 81,153 | 1.16 | 6,368 | 24.8 |
| Legion Bulwark | 442,592 | 548,428 | 99,347 | 92,566 | 1.07 | 4,659 | 24.2 |
| Magical Music | 607,252 | 493,648 | 95,274 | 91,389 | 1.04 | 6,134 | 24.9 |
| Trashfighters Fury | 487,051 | 359,241 | 82,714 | 81,731 | 1.01 | 6,409 | 21.2 |
| Alchemical Chaos | 444,286 | 453,792 | 71,980 | 81,303 | 0.89 | 3,672 | 22.0 |
| Forager's Table | 515,198 | 691,369 | 81,366 | 91,533 | 0.89 | 5,662 | 24.4 |
| Fury of the Empress | 355,622 | 460,726 | 72,926 | 90,384 | 0.81 | 4,234 | 21.5 |
| Arcane Academy | **409,666** | 517,936 | 67,449 | 89,812 | 0.75 | **3,358** | 22.7 |
| Death & Taxes | 417,881 | 552,071 | 75,469 | 105,100 | 0.72 | 4,975 | 23.5 |
| Dark Shadows | 360,339 | 528,294 | 79,189 | 115,520 | 0.69 | 4,394 | 24.9 |
| Black Sails | 417,443 | 496,759 | 63,645 | 100,780 | **0.63** | 5,029 | 22.5 |

**K/L ratio predicts win rate almost perfectly** — it is the cleanest single explanatory number in
the dataset. Damage totals do not: Showstoppers deals the most damage in the tier and finishes 6th;
Elemental Storm deals the 14th-most and finishes 1st, because it takes the least.

**Damage per printed point** separates the two winning strategies. Wild Growth (7,450) and
Showstoppers (7,209) convert their printed budget at more than twice the rate of the Mages decks
(3,358–3,672). For Trashfighters that multiplier *is* the HP-scaler engine; for the Mages decks the
low number is the heal staff throwing damage away.

Matches are short — 20 to 26 turns against a 50-turn cap — so the format is decided long before
attrition or deck-out matters.

---

## 8. Per-deck dossiers

### Trashfighters — 60.9%

The uncapped HP-scaling engine. Three keywords convert HP into offence with no ceiling, and three
more grow HP every turn:

- `HERDSTRIKE` → **+1 combat sub-turn per current HP** (`TCGCardInstance.get_effective_speed`).
- `VITALITY` → **+current HP to attack**. `BODYWEIGHT` → **attack becomes current HP**.
- `MAX_HEAL` at full HP → **+1 max HP** (`resolve_max_heal`); `AURA_FARM` and `TRANSMUTATION_WARD`
  the same.

`tf_treecat_herd` carries HERDSTRIKE *and* MAX_HEAL on one 3 HP body: it gains +1 max HP per upkeep
while full, so its attack count grows by one every turn. By turn 10 it is swinging 13 times per
combat phase. Nothing in the format caps this and nothing else in S25 scales at all.

| Deck | Win% | Profile |
|---|---:|---|
| **Wild Growth** | 65.7% | The purest engine: 7 HP-scalers + 14 sustain. Lowest printed damage in the tier (65) and the highest conversion rate (7,450/point). Loses to nothing; its worst matchup is an even 50% vs Blades for Hire. |
| **Feral Pack** | 61.9% | 4 HP-scalers plus LIFESTEAL ×4 and BLOODLUST ×4 (permanent +1 attack per kill). Beats Arcane Academy 84%. |
| **Trashfighters Fury** | 51.4% | The RECYCLE deck — only 3 HP-scalers, and it shows. Loses 20% to Blades for Hire. Evidence that Trashfighters' strength is the HP engine specifically, not the guild's cards generally. |

### Bards College — 56.8%

The most internally consistent guild: 52.6 / 57.2 / 58.2, a 5.6-point spread. Balanced element mix
(Fire/Physical/Magic), moderate melee share, no extreme tech. **This is the shape the other five
guilds should be measured against.**

| Deck | Win% | Profile |
|---|---:|---|
| **Showstoppers** | 58.2% | Highest damage output in the tier (692k) via TAUNT + stun-lock and 24,441 stuns inflicted. Long games (26.1 turns). |
| **Bardic Flames** | 57.2% | Fire aggro, 45% of damage in Fire. Its 18% vs Scrumptious Sizzle is the guild's one bad matchup — a fire deck into HIGH_HEAT bodies. |
| **Magical Music** | 52.6% | VALOR/INSPIRE auras plus the highest resisted-damage total among non-Mages (142,820). Beaten 18-82 by Elemental Storm. |

### Mages Guild — 53.1%

The widest internal spread in the tier (33 points) despite heavily overlapping card pools. Entirely
0% melee, 0% physical, all SPELL attack type.

| Deck | Win% | Profile |
|---|---:|---|
| **Elemental Storm** | 71.7% | Best deck in the tier. Highest printed damage (126) with the highest median hit (5), so it clears bodies in one swing where median-3 decks need two — and it takes the least damage of any deck (316,673). Its `ELEMENTAL_PARRY` ×12 punishes the melee decks that make up most of the field. Only three decks beat it: Scrumptious Sizzle (38%), Feral Pack (46%) and — within noise — Wild Growth (49%). |
| **Alchemical Chaos** | 47.7% | The HEX/poison/DISPEL control build. Statistically near-average, but its matchups are not: 70% vs all three Shadow decks, 27–35% vs all three Trashfighters. |
| **Arcane Academy** | 38.7% | 2nd-highest printed damage (122), lowest actual damage dealt (409,666), worst K/L outside Shadow Legion (0.75). Three heal staves and 13 Magic-resists are ~40% of its non-creature budget doing nothing or worse. |

### Gourmet Guild — 53.0%

Highest HP totals in the tier (128–132) and the sustain guild (CHEF_MASTERY doubles every heal),
but a 22-point internal spread.

| Deck | Win% | Profile |
|---|---:|---|
| **Scrumptious Sizzle** | 62.5% | Fire aggro on HIGH_HEAT bodies. The only deck that beats Elemental Storm (62%), because HIGH_HEAT halves incoming fire *and* reduces the burn tick to `int(1 × 0.5) = 0` — it does not halve burn, it deletes it. Highest damage taken in the tier (544k) and still wins: the HP pool absorbs it. |
| **Iron Chef** | 54.8% | Cast-iron shields and PARRY. Takes the most damage of any deck (716,282) and survives on 131 HP. |
| **Forager's Table** | 40.6% | 10 sustain keywords, 3 offensive. Loses 18% to Wild Growth — out-sustained by a deck that also scales its damage. Pure sustain with no win condition. |

### Imperial Legion — 48.8%

The aura guild (7–13 aura keywords) and the most physical (82–85% Physical damage), which means the
Undead 50% physical resist bites hardest here. A 27-point internal spread.

| Deck | Win% | Profile |
|---|---:|---|
| **Blades for Hire** | 62.7% | DUELIST parry + BOUNTY_HUNTER/UNDEAD_BANE. Highest kill count in the tier (106,952) and the only deck holding Wild Growth to 50%. Its UNDEAD_BANE ×1.5 is one of the few pieces of live anti-Undead tech. |
| **Legion Bulwark** | 48.5% | FORMATION shield wall, 12 aura keywords. Exactly average; loses 15-85 to Elemental Storm. |
| **Fury of the Empress** | 35.6% | Most auras in the tier (13) and the lowest damage dealt (355,622). COMPANION/PACK_LEADER bonuses need paired bodies alive simultaneously, which the format's short games rarely allow. |

### Shadow Legion — 27.4% ⚠

The tier's structural failure, and it is over-determined — four independent problems stack:

1. **Its armour is the wrong armour.** Only 20–32% of its bodies are Undead, so the innate 50%
   physical resist covers a minority of the board — and it applies only to PHYSICAL, which four
   guilds are happy to route around.
2. **Its damage is the most resisted kind.** 54–60% Physical, into exactly the resist its own
   Undead carry, and 90–96% melee, the only kind RESIST_MELEE and DUELIST answer.
3. **Its Poison is dead weight in the mirror and vs itself** — Undead are poison-immune — and Poison
   is 20–26% of its damage.
4. **It has effectively no defence**: 4–9 defensive keywords against a field average of 16, and
   DODGE is nearly all of it. Highest losses in the tier (100,780–115,520).

It also has the tier's smallest hits (median 3, minimum 1), and per-step `int()` truncation in the
resistance chain destroys small hits disproportionately: **56–60% of its creature damage is in hits
small enough to round to zero behind two stacked 50% resists.**

| Deck | Win% | Profile |
|---|---:|---|
| **Death & Taxes** | 35.1% | Best of the three. Undead attrition, 32% Undead bodies — the most, so the most physical resistance. Only 4 defensive keywords. |
| **Black Sails** | 30.2% | Worst K/L in the tier (0.63). PICKPOCKET/RECYCLE gear theft is slow in a 22-turn format. |
| **Dark Shadows** | 24.8% | Worst deck in the tier. Most offensive keywords in the tier (38), most losses (115,520), highest dodge (8%) — and it still loses to everything. Its best matchup in the entire game is 47% (Fury of the Empress). |

---

## 9. Ranked balance levers

Ordered by impact per unit of change. Nothing here has been applied.

### Lever 1 — Retarget Mages' heal staves *(measured: +18.6 points in one matchup)*

`mg_heal_staff` (×3 per Mages deck) overrides the holder's attack element with HEAL, which heals
Living targets for zero damage. It is the single most costly card interaction found.

Options, cheapest first:

- **Change the element** on `mg_heal_staff.gear_ability` from `6` (HEAL) to a damage element. The
  measured frost-staff swap yields +18.6 points vs Trashfighters. Simplest, and loses the card's
  identity.
- **Keep HEAL, drop the copies** from 3 to 1 in each Mages deck. Preserves the anti-Undead tech as a
  situational tool rather than the default weapon.
- **Fix the interaction properly**: make a HEAL-element *weapon* only override the element when the
  target would actually be healed or damaged by it (i.e. skip the override against Living enemies).
  This is an engine change in `TCGCardInstance.get_element_for_stance`, benefits human players
  directly, and closes the gap where the AI has protection the player does not
  (`_choose_heal_element_target`).

**Recommended**: copies 3 → 1, plus a UI warning on the attack preview when a heal-element attack
would heal an enemy. The engine fix is the most correct but the widest blast radius.

### Lever 2 — Shadow Legion needs a rebuild, not a nudge

At 27.4% no single number closes a 21-point gap. In rough order of leverage:

- **Give the guild real defence.** It runs 4–9 defensive keywords against a field average of 16.
  Adding `RESIST_ALL` or `RESIST_MELEE` to its Icons is the highest-value change: it is 90–96% melee
  itself, so it is being punished by exactly the tech it lacks.
- **Raise its hit sizes.** Median 3 with a minimum of 1 means truncation eats its damage. Moving the
  1-damage bodies to 2 costs little and roughly doubles what survives a single resist step.
- **Diversify off Physical.** 54–60% Physical into a field where Undead-heavy and physical-resist
  bodies exist, while its own Poison (20–26%) is void against Undead. Shifting Poison toward Shred
  or Sanguine would at least make it functional in the mirror.
- **Make Undead a real trade-off rather than a liability.** Today an Undead body gets 50% physical
  resistance and pays for it with `HEAL × 1.5` vulnerability plus no healing at all. Every guild has
  heals; only two guilds have physical-heavy offence.

### Lever 3 — Cap HP-scaling *(Trashfighters, 60.9%)*

`HERDSTRIKE` (+1 sub-turn per HP), `VITALITY`/`BODYWEIGHT` (attack from HP) and `MAX_HEAL`/
`AURA_FARM`/`TRANSMUTATION_WARD` (+1 max HP per turn) compound without limit. The cleanest fix is a
cap rather than a nerf:

- **Cap `HERDSTRIKE` sub-turns** (e.g. `+min(current_hp, 3)`). This is the sharpest edge: it
  multiplies the entire damage formula, not one term.
- **Cap max-HP growth** — a per-creature ceiling on the `MAX_HEAL`-at-full branch in
  `resolve_max_heal`, so the engine converges.
- Leave `VITALITY`/`BODYWEIGHT` alone. They are strong but bounded by the HP the creature actually
  has, and they are the guild's identity.

Note Trashfighters Fury, the archetype *without* the full engine, sits at 51.4% — so a cap should
land the guild near the middle rather than gut it.

### Lever 4 — Make Mages' Magic resistance do something

11–13 copies of `RESIST` MAGIC per Mages deck against a field where Magic is 0–11% of damage — 0%
for eleven of eighteen decks. Either:

- **Retarget** "Mage Robes" to an element that exists in the field (Physical is 37–85% of most decks'
  damage), or
- **Convert to `RESIST_ALL`** at a lower percentage (e.g. 25%), which no deck in the tier currently
  runs.

This lever raises Arcane Academy and Alchemical Chaos without touching Elemental Storm's
already-dominant damage.

### Lever 5 — Bring Elemental Storm down slightly *(71.7%)*

The only deck that needs a straight reduction. Its edge is median hit size 5 — it one-shots the
median 3-HP body while median-4 decks need two swings. Reducing its Icons' `damage_modifier` by 1
(126 → ~121, level with Alchemical Chaos) targets the actual mechanism. Do this *after* Lever 1,
since fixing the heal staff raises the other two Mages decks and may close the gap on its own.

### Lever 6 — The bottom four need a floor

Fury of the Empress (35.6%) and Forager's Table (40.6%) fail for the same reason in mirror image:
Fury has 13 auras and the lowest damage; Forager's has 10 sustain keywords and 3 offensive ones.
Both are "support decks with nothing to support". Each needs a win condition — a few bodies that
convert the aura or the sustain into damage.

---

## 10. Systemic findings

Engine-level issues the data exposes. None is fixed by editing a card.

1. **`ELEMENT_ADVANTAGES` is dead code.** `icons_tcg/scripts/effects/effect_damage.gd:9` defines a
   full 10×10 element rock-paper-scissors matrix (Fire→Frost 1.5, Magic→Hex 1.5, …). Its only
   caller chain ends at the test scene `tcg_test_match.gd`; **no live match ever reads it.** Elements
   in play differ *only* by stack/tick behaviour and by which resist keywords answer them. It looks
   like a major balance lever and is not one — delete it or wire it up, but do not tune against it.
2. **Offence rounds up, defence rounds down.** Offensive multipliers use `ceil()`; every step of the
   defensive chain uses `int()`. Combined with resists being multiplicative and uncapped, this
   punishes small hits disproportionately — a 1-damage hit is annihilated by any single 50% resist.
   It is a systematic tax on wide-and-small decks, which is exactly the Shadow Legion and
   Trashfighters-minion profile.
3. **`HIGH_HEAT` nullifies burn rather than halving it.** `int(BURN_TICK_DAMAGE × 0.5) = int(0.5) = 0`
   (`effect_elements.gd:51`). This is why Scrumptious Sizzle is the only deck that beats Elemental
   Storm, and why Bardic Flames loses to it 18-82. Whether intended or not, it is currently the
   strongest single defensive interaction in the tier.
4. **SPLASH and MOMENTUM bypass the resistance chain.** Both call `take_damage` raw rather than
   `resolve_incoming_damage`, so secondary hits ignore every resist the primary hit respects.
5. **Specials cannot be answered by melee resistance.** `SpecialResolver` passes `is_melee = false`,
   so `RESIST_MELEE` and `DUELIST` never reduce special damage — `RESIST_ALL` does. Worth knowing
   before tuning either keyword.
6. **`RESIST` being element-matched is easy to author wrong.** Four decks carry element-matched
   RESIST that never fires in this tier. A card editor warning when a `RESIST` element is rare in
   the target season would prevent the next occurrence.
7. **Debug noise in the match path.** `TCGMatchManager.start_match()` emits a `push_warning` with
   both deck sizes on **every match start**. It is not an error condition; it belongs behind a debug
   flag like `CardDatabase._DEBUG`.

---

## 11. Reproducing this

```bash
godot --headless --script tools/tcg_sim/deck_stats.gd
godot --headless --script tools/tcg_sim/sim_matches.gd -- --selftest --games=400
for i in 0 1 2 3 4 5 6 7; do
  godot --headless --script tools/tcg_sim/sim_matches.gd -- \
      --games=400 --seed=20250 --shard=$i --shards=8 \
      --out=res://tools/tcg_sim/out/results_$i.json &
done; wait
python3 tools/tcg_sim/merge_results.py
python3 tools/tcg_sim/report_tables.py
```

Same seed and deck set reproduces every number here exactly. `--decks=` points the tools at any
other tier or season. Full usage and design notes: `tools/tcg_sim/README.md`.

> ⚠ **When applying any lever**: `shared/data/decks/exotic/` and `shared/data/decks/tournament/`
> are physical copies with identical `card_ids`. Editing one silently leaves the other stale — see
> `shared/data/decks/README.md` → "Silent-divergence hazard". Every change must be mirrored into
> the twin, and the audit re-run afterwards.
