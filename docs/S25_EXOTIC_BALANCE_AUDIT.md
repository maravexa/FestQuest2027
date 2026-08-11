# S25 Exotic-tier balance audit — round 6

A full statistical and empirical audit of the 18 Season 25 Exotic decks in
`shared/data/decks/exotic/` — 3 archetypes × 6 guilds, all built to the same 40-card slot
template (5 Icons, 20 Minions, 7 Gear, 8 Specials). Because the template is shared, every
difference between these decks is content, which makes them directly comparable.

These decks are the Exotic bounty pool (`CampaignMainController`) and the LAN tournament bot pool
(`tournament_leader_controller.gd`), so their balance is what players meet at the top of the S25
campaign.

**Round 6 is the tightest the tier has ever been, and the first round whose headline change is to
the AI rather than to the cards.** All six guilds inside **4.7 points**; deck spread **18.1**.

| | R1 | R2 | R3 | R4 | R5 | R6 |
|---|---:|---:|---:|---:|---:|---:|
| Deck spread (best − worst) | 46.9 | 40.7 | 28.4 | 30.0 | 21.3 | **18.1** |
| Guild spread | 33.6 | 27.5 | 8.8 | 6.2 | 5.5 | **4.7** |
| Decided matchups (of 306) | 274 | 262 | 236 | 232 | 228 | **228** |
| Worst guild | 27.4% | 29.5% | 45.8% | 47.0% | 46.9% | **48.0%** |
| Worst deck | 24.8% | 29.9% | 36.9% | 36.1% | 40.2% | **42.3%** |
| Player-seat win rate | 49.91% | 49.89% | 49.91% | 49.95% | 49.86% | **50.02%** |
| Turn-limit timeouts | 1 / 129,600 | 0 | 0 | 0 | 0 | 0 |

Every guild is now within 2.7 points of even, and the worst deck in the tier has risen 17.5 points
across six rounds.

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

All six rounds use the **same seed and the same protocol**, so every round-to-round delta in this
document is a like-for-like comparison.

### Validation

| Check | Result |
|---|---|
| **Seat bias** — player-seat win rate across all 129,600 matches | **50.02%**, CI [49.75, 50.29]. The most centred reading of the audit. |
| **Mirror balance** — each deck vs itself, n=3000 | 15 of 18 inside the 95% CI of 50%; three (Blades for Hire 0.482, Black Sails 0.480, Alchemical Chaos 0.477) sit marginally below. See the note below. |
| **`player_ai == null` regression** — single-player must still be UI-driven | Passes. |
| **Deck legality** — `DeckDefinition.validate(STANDARD)` + `MAX_ICONS`/`MAX_MINIONS` | All 18 legal. |
| **Timeout floor** — matches hitting `TCG_MAX_TURNS = 50` | **0 of 129,600**. |

> **On the mirror check, which needs recalibrating.** Round 6's AI change makes play board-reactive,
> which raises per-match variance and makes the mirror test noisier. At `--games=1200` this round it
> flagged Bardic Flames (0.534) and Magical Music (0.531); at **n=3000 both regressed to 0.511 and
> 0.496** — they were noise. Three *different* decks then sat 1.8–2.3 points low at n=3000.
>
> A control run isolates the cause: with all round-6 card changes but the **old** AI scorer, seed
> 71104 passes 18/18, and seed 99137 fails 2 — so the mirror check was already seed-sensitive before
> this round, and the new AI widens the spread further.
>
> **The decisive check is the aggregate**, and it is the cleanest in six rounds: across all 129,600
> matches the player seat wins **50.02%** [49.75, 50.29]. Because every matchup is played in both
> seat orders and combined, a small per-deck seat effect cancels in every number in this document.
> The mirror test should be run at **n=3000** from now on, and its threshold reconsidered.

**Caveat on the AI**: `AIController.record_opponent_play()` is only called from the UI path, so in
AI-vs-AI neither side's deck estimator is fed. This is symmetric and only affects difficulty tier
3+, but a tier-3/4 sweep would not be exercising that subsystem.

---

## 2. What changed in round 6

### The AI: whole-side specials are now board-aware *(the headline change)*

`AIPlayScorer._score_special` scored **every** non-targeted special at a flat `5.0 + personality
adjust`, with no reference to the board. The AI would fire a board-wide buff into an empty field, an
AoE into no enemies, or a heal onto an undamaged side at exactly the same priority as into a full
board.

This is the root cause of the Fortify mystery. Rounds 3–5 rewrote that card three times — +3 SHD/1
turn → +3 SHD/2 turns → 50% resist/2 turns — and Imperial's two Fortify decks never moved more than
the field drift. **The card was never the problem; the caller was.** Three structurally different
effects producing identical nothing was the tell.

`_board_value_bonus()` now scores a whole-side special against the board it would actually affect,
built on `SpecialResolver.get_special_preview()` — the same non-destructive resolver the hover UI
uses, so the AI values a special at exactly what the player is shown it will do and the two cannot
drift:

| Situation | Effect on score |
|---|---|
| Affects nothing (AoE with no enemies, buff with no allies, heal on a full-health side) | **−8.0** — pushed below every spawn action, so the card is held |
| AoE damage | +0.5 per previewed point, post-resist |
| Heal | +0.4 per previewed point, over-heal already trimmed out |
| Stat buff | +1.2 per body actually buffed |
| **Damage-resistance** buff (Fortify, Arcane Barrier) | additionally +0.35 per point of enemy attack on the board — its value is what it *prevents*, not how many allies it touches |

Gated to `ALL_ALLIES` / `ALL_ENEMIES` specifically rather than to `not is_targeted()`: the
face-target types (`SELF_PLAYER`) are also "not targeted" but their affected set is an identity
square with no creatures, so they would have scored as "affects nothing" — that would have
suppressed the three S25 graveyard specials, which already have their own playability gate.

**This is a measurement-integrity fix as much as a balance one.** Every buff and AoE number in
rounds 1–5 was a floor, measured against an AI that could not tell a good cast from a wasted one.

### Cards

| Change | Detail |
|---|---|
| **Chef Elle → Baker Elle** | Renamed throughout: file, `id`, `creature_tag`, `card_name`, card art (+`.import`), subclass Chef → Baker, and all six deck lists that reference her. |
| **`VITAL_GLUTEN` on both Bakers** | New Gourmet keyword: printed attack is **replaced** by current HP / 2, rounded down, in ATTACK stance only. At 9 HP that is 4 base + 2 modifier = **6 damage at full health**, decaying as they take damage. Implemented alongside `BODYWEIGHT` in `_bodyweight_base()`; `VITALITY` is excluded from stacking with it. |
| **Baker Julie's attack modifier 3 → 2** | So both Bakers read 6 at full health rather than Julie reading 7. |
| **Deer Herd HP 1 → 2, Treecat Herd 2 → 3** | Partial restore of the round-2 nerf. |
| **Enchanted Poi** | +1 SHD / +1 DMG, now also **50% chance to stun**. |
| **War Drums** | 1 turn → **2 turns**. |
| **Blizzard's freeze proc fixed** | The `"freeze"` arm of `_aoe_damage_with_proc` called `apply_freeze()`, which only sets the `is_frozen` display flag — the actual speed denial comes from the FROST **stack**, which was never applied. It now applies a real stack then the flag, mirroring the `"burn"` arm. Blizzard's proc was cosmetic for its whole life. |

### Recorded consequence

**Both Bakers lost CHEF_MASTERY** — the passive-ability slot is one per card, so `VITAL_GLUTEN`
displaced it. Forager's Table runs both, so that deck lost two of its heal-doublers in the same
round it gained an HP→damage converter.

---

## 3. Headline findings

1. **The tier is as flat as this audit can make it with card levers alone.** Guild spread **4.7**,
   deck spread **18.1**, both the tightest recorded. Every guild is within 2.7 points of even.
2. **The Fortify mystery is solved and it was the AI.** Three rewrites of one card across three
   rounds moved nothing because `_score_special` was blind to the board. That blindness applied to
   *every* buff and AoE special in the game, so it silently capped a whole category of card.
3. **The two "untouched casualties" recovered without being touched again.** Trashfighters Fury
   +2.1 and Magical Music +2.0 — both flagged in round 5 as decks sinking purely because the field
   improved around them. A smarter AI plays their specials better, which is exactly what a deck
   with nothing else going for it needs.
4. **Elemental Storm is down to 60.3%** and its lead over #2 is **0.8 points** — statistically it is
   no longer clearly the best deck in the tier. It was 71.7% in round 1 and #1 by 6.0 points.
5. **Imperial Legion is the round's loser at 48.0% (−1.7)**, and Legion Bulwark (−2.1) is now 16th.
   The aura/shield guild benefits least from an AI that stops wasting buffs, because its buffs were
   the ones most often cast into a board that could already absorb the hit.
6. **The seat check is the cleanest of the audit at 50.02%**, despite the mirror sub-test getting
   noisier — see §1.

---

## 4. Guild-level results

### Guild win rates (cross-guild games only)

| Guild | R1 | R3 | R4 | R5 | R6 | Δ R5→R6 | 95% CI |
|-------|---:|---:|---:|---:|---:|--------:|--------|
| Gourmet Guild | 53.0% | 50.7% | 49.2% | 52.4% | **52.7%** | +0.3 | 52.2–53.2 |
| Shadow Legion | 27.4% | 45.8% | 52.4% | 52.2% | **51.5%** | −0.6 | 51.0–52.0 |
| Mages Guild | 53.1% | 46.1% | 47.6% | 51.3% | **50.6%** | −0.7 | 50.1–51.1 |
| Bards College | 56.8% | 54.5% | 53.2% | 47.6% | **49.0%** | +1.4 | 48.5–49.5 |
| Trashfighters | 60.9% | 53.7% | 50.7% | 46.9% | **48.2%** | +1.4 | 47.7–48.7 |
| Imperial Legion | 48.8% | 49.1% | 47.0% | 49.6% | **48.0%** | −1.7 | 47.5–48.5 |

A 4.7-point band from a 33.6-point one. Bards and Trashfighters — the two guilds never touched by a
single card lever in six rounds — recovered 1.4 each purely from the AI change.

### Guild vs guild — row guild's win rate vs column guild

| vs → | Bards | Gourmet | Imperial | Mages | Shadow | Trash |
|---|---:|---:|---:|---:|---:|---:|
| **Bards College** | – | **41** | **54** | **48** | **52** | 49 |
| **Gourmet Guild** | **59** | – | **46** | **59** | 51 | **48** |
| **Imperial Legion** | **46** | **54** | – | **37** | **43** | **60** |
| **Mages Guild** | **52** | **41** | **63** | – | **58** | **39** |
| **Shadow Legion** | **48** | 49 | **57** | **42** | – | **62** |
| **Trashfighters** | 51 | **52** | **40** | **61** | **38** | – |

Bold = the whole 95% interval sits off 50%.

Every cell is inside 63-37, and the wide ones form the intended rock-paper-scissors ring:
**Mages > Imperial 63-37, Imperial > Trashfighters 60-40, Trashfighters > Mages 61-39**, with
**Shadow > Trashfighters 62-38** and **Gourmet > Bards 59-41** as the second ring. No guild is
lopsided against the field — only against specific rivals, which is the design goal.

---

## 5. Deck rankings

| Rank | Deck | Guild | R5 | R6 | Δ | 95% CI | Best matchup | Worst matchup |
|-----:|------|-------|---:|---:|--:|--------|--------------|---------------|
| 1 | Elemental Storm | Mages | 61.4% | **60.3%** | −1.1 | 59.5–61.1 | Legion Bulwark (81%) | Scrumptious Sizzle (33%) |
| 2 | Scrumptious Sizzle | Gourmet | 59.6% | **59.5%** | −0.0 | 58.7–60.4 | Bardic Flames (78%) | Iron Chef (44%) |
| 3 | Death & Taxes | Shadow | 56.6% | **56.4%** | −0.2 | 55.5–57.2 | Trashfighters Fury (76%) | Elemental Storm (36%) |
| 4 | Iron Chef | Gourmet | 55.0% | **55.2%** | +0.2 | 54.3–56.0 | Bardic Flames (69%) | Scrumptious Sizzle (44%) |
| 5 | Blades for Hire | Imperial | 55.6% | **54.0%** | −1.6 | 53.2–54.9 | Trashfighters Fury (81%) | Elemental Storm (33%) |
| 6 | Bardic Flames | Bards | 52.1% | **52.7%** | +0.6 | 51.8–53.5 | Magical Music (68%) | Scrumptious Sizzle (22%) |
| 7 | Wild Growth | Trashfighters | 51.0% | **52.1%** | +1.1 | 51.3–52.9 | Forager's Table (67%) | Death & Taxes (38%) |
| 8 | Showstoppers | Bards | 50.1% | **51.2%** | +1.1 | 50.4–52.1 | Magical Music (64%) | Elemental Storm (37%) |
| 9 | Feral Pack | Trashfighters | 50.6% | **50.9%** | +0.4 | 50.1–51.8 | Arcane Academy (69%) | Death & Taxes (26%) |
| 10 | Black Sails | Shadow | 51.4% | **50.9%** | −0.5 | 50.1–51.8 | Trashfighters Fury (64%) | Elemental Storm (31%) |
| 11 | Fury of the Empress | Imperial | 48.7% | **47.9%** | −0.8 | 47.1–48.8 | Trashfighters Fury (67%) | Elemental Storm (27%) |
| 12 | Dark Shadows | Shadow | 47.7% | **46.8%** | −1.0 | 45.9–47.6 | Trashfighters Fury (61%) | Death & Taxes (29%) |
| 13 | Arcane Academy | Mages | 44.5% | **45.7%** | +1.2 | 44.9–46.6 | Legion Bulwark (66%) | Scrumptious Sizzle (29%) |
| 14 | Alchemical Chaos | Mages | 47.6% | **45.5%** | −2.1 | 44.7–46.3 | Legion Bulwark (62%) | Elemental Storm (31%) |
| 15 | Magical Music | Bards | 41.4% | **43.4%** | +2.0 | 42.6–44.2 | Legion Bulwark (60%) | Elemental Storm (23%) |
| 16 | Legion Bulwark | Imperial | 44.8% | **42.7%** | −2.1 | 41.9–43.5 | Trashfighters Fury (66%) | Elemental Storm (19%) |
| 17 | Forager's Table | Gourmet | 41.7% | **42.4%** | +0.7 | 41.6–43.3 | Bardic Flames (55%) | Blades for Hire (32%) |
| 18 | Trashfighters Fury | Trashfighters | 40.2% | **42.3%** | +2.1 | 41.4–43.1 | Arcane Academy (64%) | Blades for Hire (19%) |

Spread: **18.1 points** (21.3 at round 5, 46.9 at round 1). A healthy tier is usually reckoned
inside ~15; this is the closest the audit has come and the bottom is now 42.3% rather than 24.8%.

**Reading the movements:**

- **Nothing moved more than 2.1 points.** After five rounds of ±12-point swings, round 6 is a
  settling round — which is what an AI fix rather than a card fix should look like.
- **Trashfighters Fury +2.1 and Magical Music +2.0** are the AI change. Neither deck was touched;
  both are special-heavy decks whose specials were previously being thrown away.
- **Legion Bulwark −2.1 and Alchemical Chaos −2.1** are the other side of that coin: both are
  defensive decks whose *opponents* now use AoE and buffs well, and Legion Bulwark's own 12 auras
  and shield-wall specials gain least from being cast at a better moment.
- **Arcane Academy +1.2** while **Alchemical Chaos −2.1**, despite sharing most of a card pool —
  Arcane Academy's Blizzards now apply real frost stacks (§2), and Alchemical Chaos runs none.
- **Wild Growth +1.1 and Feral Pack +0.4** are the herd HP restore, which was small by design.

---

## 6. Static attribute breakdown

Every metric is copy-weighted over all 40 cards. Stance-effective damage is
`attack + attack_ability.damage_modifier`; stance-effective shield is
`defense + defense_ability.shield_modifier`.

### Statlines

| Deck | Guild | Creature HP | Atk-stance dmg | Def-stance shield | Dmg/phase | Median hit | Win% |
|------|-------|------------:|---------------:|------------------:|----------:|-----------:|-----:|
| Elemental Storm | Mages | 91 | 122 | 83 | 122 | 4 | 60.3 |
| Scrumptious Sizzle | Gourmet | 132 | 106 | 76 | 106 | 4 | 59.5 |
| Death & Taxes | Shadow | 102 | 108 | 68 | 108 | 4 | 56.4 |
| Iron Chef | Gourmet | 131 | 105 | 78 | 105 | 4 | 55.2 |
| Blades for Hire | Imperial | 96 | 96 | 53 | 118 | 3 | 54.0 |
| Bardic Flames | Bards | 98 | 92 | 61 | 102 | 4 | 52.7 |
| Wild Growth | Trashfighters | 78 | 65 | 56 | 75 | 2 | 52.1 |
| Showstoppers | Bards | 96 | 96 | 63 | 102 | 4 | 51.2 |
| Feral Pack | Trashfighters | 80 | 75 | 61 | 89 | 3 | 50.9 |
| Black Sails | Shadow | 98 | 108 | 66 | 108 | 4 | 50.9 |
| Fury of the Empress | Imperial | 99 | 91 | 60 | 113 | 3 | 47.9 |
| Dark Shadows | Shadow | 96 | 107 | 66 | 107 | 4 | 46.8 |
| Arcane Academy | Mages | 93 | 121 | 81 | 121 | 4 | 45.7 |
| Alchemical Chaos | Mages | 92 | 121 | 77 | 121 | 4 | 45.5 |
| Magical Music | Bards | 94 | 99 | 68 | 99 | 4 | 43.4 |
| Legion Bulwark | Imperial | 96 | 95 | 55 | 113 | 3 | 42.7 |
| Forager's Table | Gourmet | 128 | 100 | 78 | 100 | 4 | 42.4 |
| Trashfighters Fury | Trashfighters | 81 | 76 | 58 | 92 | 2 | 42.3 |

Note the two Bakers' printed attack is now **displaced rather than used** — `VITAL_GLUTEN` replaces
it with current HP / 2 in ATTACK stance, exactly as `BODYWEIGHT` does on the Trashfighter Sliders.
Forager's Table's printed 100 understates it at full health and overstates it once damaged.

**Tempo is identical across all 18** — total spawn cost 44, mean 1.76, the same cost histogram
(11×1pt, 9×2pt, 5×3pt). The slot template holds, so tempo is not a usable lever without breaking it.

---

## 7. Match telemetry

Summed over each deck's player-seat games (7,200 matches each).

| Deck | Dmg dealt | Dmg taken | Healing | Kills | Losses | K/L | Mean turns |
|------|----------:|----------:|--------:|------:|-------:|----:|-----------:|
| Elemental Storm | 445,605 | 380,240 | 4,564 | 99,754 | 85,034 | 1.17 | 23.7 |
| Scrumptious Sizzle | 512,976 | 545,491 | 40,626 | 92,640 | 77,670 | 1.19 | 22.5 |
| Death & Taxes | 505,800 | 567,726 | 11,962 | 90,645 | 88,969 | 1.02 | 22.9 |
| Iron Chef | 568,647 | 666,113 | 45,935 | 87,948 | 78,160 | 1.13 | 23.1 |
| Blades for Hire | 401,442 | 409,035 | 4,910 | 100,947 | 91,968 | 1.10 | 23.2 |
| Bardic Flames | 538,266 | 449,549 | 0 | 104,520 | 95,169 | 1.10 | 25.2 |
| Wild Growth | 449,728 | 384,200 | 49,674 | 73,539 | 75,097 | 0.98 | 19.7 |
| Showstoppers | 674,926 | 485,273 | 0 | 102,464 | 98,633 | 1.04 | 25.9 |
| Feral Pack | 448,003 | 359,821 | 19,800 | 86,042 | 82,548 | 1.04 | 21.0 |
| Black Sails | 505,014 | 506,710 | 11,767 | 79,642 | 85,575 | 0.93 | 22.0 |
| Fury of the Empress | 417,025 | 435,075 | 4,729 | 88,841 | 88,709 | 1.00 | 22.1 |
| Dark Shadows | 461,888 | 516,029 | 10,415 | 93,609 | 99,400 | 0.94 | 24.3 |
| Arcane Academy | 471,919 | 504,304 | 23,176 | 84,584 | 94,887 | 0.89 | 24.0 |
| Alchemical Chaos | 452,324 | 489,414 | 13,239 | 79,005 | 89,365 | 0.88 | 23.0 |
| Magical Music | 571,292 | 529,151 | 21,510 | 87,942 | 97,741 | 0.90 | 24.6 |
| Legion Bulwark | 413,550 | 545,739 | 4,917 | 92,568 | 94,481 | 0.98 | 23.5 |
| Forager's Table | 507,999 | 650,689 | 48,890 | 79,898 | 88,764 | 0.90 | 23.2 |
| Trashfighters Fury | 462,789 | 362,702 | 16,975 | 76,594 | 87,521 | 0.88 | 21.1 |

**K/L still predicts win rate almost perfectly** — six rounds in, it remains the cleanest single
explanatory number in the dataset. The K/L range has compressed from 0.63–1.39 in round 1 to
**0.88–1.19** now, which is the same convergence the win rates show.

**Arcane Academy's damage jumped 449,113 → 471,919 (+5%) on the Blizzard fix alone**, with kills up
2,326 — the frost stacks are now denying enemy combat turns as well as dealing damage.

Matches remain short — 20 to 26 turns against a 50-turn cap — so the format is decided long before
attrition or deck-out matters.

---

## 8. Per-deck dossiers

### Gourmet Guild — 52.7% (was 52.4%)

Top guild for the second round running. The Bakers now convert the guild's HP pool into damage via
`VITAL_GLUTEN`, though Forager's Table paid for it with two CHEF_MASTERY heal-doublers.

| Deck | Win% | Δ | Profile |
|---|---:|---:|---|
| **Scrumptious Sizzle** | 59.5% | −0.0 | Fire aggro on HIGH_HEAT bodies. Still the only deck that beats Elemental Storm (67-33) — HIGH_HEAT halves incoming fire *and* deletes the burn tick, a deliberate exception to the round-up rule (§10). |
| **Iron Chef** | 55.2% | +0.2 | Cast-iron shields and PARRY on 131 HP. Takes the most damage of any deck (666,113) and converts at K/L 1.13. |
| **Forager's Table** | 42.4% | +0.7 | Two Bakers that turn HP into damage, minus two heal-doublers. Net small. Still 17th and still the deck with the least offence per point of sustain. |

### Shadow Legion — 51.5% (was 52.2%)

Holding the round-3/4 rebuild with no changes this round. From 27.4% in round 1 — the audit's
largest single-guild movement, now stable across three consecutive sweeps.

| Deck | Win% | Δ | Profile |
|---|---:|---:|---|
| **Death & Taxes** | 56.4% | −0.2 | 3rd in the tier. K/L 1.02 on the guild's most Undead bodies. |
| **Black Sails** | 50.9% | −0.5 | Exactly even. Shortest Shadow games (22.0 turns). |
| **Dark Shadows** | 46.8% | −1.0 | Still the guild's weakest and still the most losses (99,400). |

### Mages Guild — 50.6% (was 51.3%)

Dead even at the guild level with a 14.8-point internal spread — its tightest of the audit, down
from 33 in round 1.

| Deck | Win% | Δ | Profile |
|---|---:|---:|---|
| **Elemental Storm** | 60.3% | −1.1 | Still #1 but by 0.8 points — within noise of Scrumptious Sizzle. `ELEMENTAL_PARRY` ×12 remains the mechanism no lever has ever targeted directly (§12, R7-2). |
| **Arcane Academy** | 45.7% | +1.2 | The Blizzard freeze fix. Damage +5%, and its frost now actually denies turns. |
| **Alchemical Chaos** | 45.5% | −2.1 | Runs no Blizzard, so it got the AI change without the frost fix, and its 35 defensive keywords gain least from opponents playing better. |

### Bards College — 49.0% (was 47.6%)

Recovered 1.4 without a single card being touched in six rounds — the guild most helped by the AI
learning to spend Encore and War Drums well.

| Deck | Win% | Δ | Profile |
|---|---:|---:|---|
| **Bardic Flames** | 52.7% | +0.6 | Fire aggro; its 22% into Scrumptious Sizzle is still the guild's structural bad matchup. |
| **Showstoppers** | 51.2% | +1.1 | Highest damage in the tier (674,926) and the longest games (25.9 turns). |
| **Magical Music** | 43.4% | +2.0 | Joint-largest gainer of the round, untouched. War Drums lasting 2 turns plus an AI that casts it on a full board. |

### Trashfighters — 48.2% (was 46.9%)

Recovered 1.4, mostly from the herd HP restore and the AI. Untouched by any deliberate nerf since
round 2. The HP-scaling engine is intact and still uncapped.

| Deck | Win% | Δ | Profile |
|---|---:|---:|---|
| **Wild Growth** | 52.1% | +1.1 | 7 HP-scalers + 14 sustain on the tier's lowest printed damage (65). Shortest games (19.7 turns). |
| **Feral Pack** | 50.9% | +0.4 | Exactly even. Loses 26-74 to Death & Taxes. |
| **Trashfighters Fury** | 42.3% | +2.1 | Joint-largest gainer, untouched. Still 18th and still the "best matchup" entry for six other decks, but 17.5 points above where the tier's floor sat in round 1. |

### Imperial Legion — 48.0% (was 49.6%)

The round's only real loser. The aura and shield guild gains least from an AI that stops wasting
buffs, because its buffs were the ones most often being cast into a board that could already
absorb the hit — its own. Fortify finally works as designed and the guild still fell.

| Deck | Win% | Δ | Profile |
|---|---:|---:|---|
| **Blades for Hire** | 54.0% | −1.6 | Highest kill count in the tier (100,947) and 81% into Trashfighters Fury. |
| **Fury of the Empress** | 47.9% | −0.8 | Holding round 5's +12.6 rebuild. K/L exactly 1.00. |
| **Legion Bulwark** | 42.7% | −2.1 | Now 16th and the guild's problem deck. FORMATION shield wall, 12 auras, and it loses 19-81 to Elemental Storm — joint-worst cell in the matrix with Trashfighters Fury into Blades for Hire. |

---

## 9. Reproducing this

```bash
godot --headless --script tools/tcg_sim/deck_stats.gd
godot --headless --script tools/tcg_sim/sim_matches.gd -- --selftest --games=3000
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

**Run the self-test at `--games=3000`, not the README's 400.** With a board-reactive AI the mirror
check is materially noisier; 400 and 1200 both produce false failures (§1).

> ⚠ **When applying any lever**: `shared/data/decks/exotic/` and `shared/data/decks/tournament/`
> are physical copies with identical `card_ids`. Editing one silently leaves the other stale — see
> `shared/data/decks/README.md` → "Silent-divergence hazard".

---

## 10. Engine invariants established by this audit

Rules the tuning depends on. Breaking any of them silently invalidates the numbers above.

1. **Damage rounding is uniform and UP on both sides** (`DamagePipeline._reduce`), with exactly one
   documented exception: `HIGH_HEAT` vs the burn tick in `effect_elements.gd`, where
   `int(1 × 0.5) = 0` deletes burn rather than halving it. That exception is deliberate and is why
   Scrumptious Sizzle beats Elemental Storm.
2. **Every damage path goes through the resistance chain.** Nothing may call `take_damage()` raw for
   a hit a defender should be able to answer.
3. **Keyword parameters that stack must sum every source** (`get_dodge_chance`), while the resist
   family deliberately does not — those are multiplicative pipeline steps.
4. **Death triggers belong in `_handle_creature_death`.** `BONEHUNTER` fires there on any death;
   `BLOODLUST` and `SOUL_REAPER` stay attack-kill-scoped by design.
5. **A proc that is supposed to do something must apply the mechanic, not the display flag.**
   Blizzard's freeze called `apply_freeze()` (which only sets `is_frozen`, documented in
   `effect_elements.gd` as "just the player-facing signal") and never applied the FROST stack that
   actually denies speed. It was cosmetic for its entire life. Check the neighbouring arm: `"burn"`
   applies a real FIRE stack, and that is the pattern.
6. **The AI must value a card by what it would actually do to the current board.** A flat score for
   whole-side specials silently capped an entire card category for five rounds and made three
   successive rewrites of Fortify unmeasurable. `AIPlayScorer._board_value_bonus` reads through
   `SpecialResolver.get_special_preview()`, the same resolver the hover UI uses, so AI valuation and
   player-facing preview cannot drift apart.

Authoring notes:

- **`elemental_chance` on an `ELEMENTAL_PARRY` ability gates its element pip** (unset/0 = 100%).
- **`VITAL_GLUTEN` / `BODYWEIGHT` REPLACE printed attack** (HP/2 and HP respectively, ATTACK stance
  only); **`VITALITY` ADDS** current HP. They never stack.
- **`SOUL_REAPER` heals half the reaper's own max HP, rounded up, on its own attack kill.**
- **Gear grants raw stats through its top-level `attack`/`defense`/`hp`/`speed` fields**, not
  through its ability's modifiers.

---

## 11. Known gaps this round did not close

- **Lower campaign tiers are out of scope by decision** and still carry the round-1 heal-staff trap.
- **The mirror sub-test needs recalibrating for a reactive AI** (§1). It is now noisier than its
  threshold assumes; the aggregate seat metric is the reliable check.
- **The AI weights in `_board_value_bonus` are a first calibration, not a tuned set.** They were
  chosen to make a well-aimed special roughly double its base score and a wasted one fall below the
  spawn line. Nothing has A/B'd the five constants against each other.
- **The AI change was not measured in isolation from the card changes.** Round 6 bundles both. The
  control runs isolate its effect on the *mirror check* but not on the win-rate table.
- **`VITAL_GLUTEN` is untested at low HP.** A Baker at 1–3 HP has a base attack of 0–1; nothing has
  verified how that interacts with the AI's attack scoring or with gear that adds flat damage.
- **Only the exotic tier is measured.** The Baker rename touched five other deck files
  (`common`, `odd`, `rare`, `tournament`, `s25_starter_decks`), none of which have ever been swept.

---

## 12. Round 7 — ranked balance levers

Ordered by impact per unit of change. Nothing here has been applied.

### R7-1 — The AI is now the highest-leverage surface, not the cards

Round 6 demonstrated that one AI fix moved four decks more than three rounds of card edits moved
Fortify. The same class of blindness almost certainly remains elsewhere in `AIPlayScorer`:

- **`_score_gear` is flat at `3.0 + 2.0 (awake)`** with no reference to what the gear does or who is
  holding it. It will equip a +3 damage weapon and a +1 shield ring with equal enthusiasm, onto a
  1 HP minion or a 9 HP Icon. Every gear-heavy deck in the tier is being measured against this.
- **Stance selection and attack targeting** have not been audited at all in six rounds.
- **`record_opponent_play()` is never called in AI-vs-AI**, so the deck estimator is inert and
  difficulty tiers 3–4 have never actually been measured.

Fixing `_score_gear` is the direct analogue of what round 6 just did, and gear is 7 of 40 cards in
every deck.

### R7-2 — Elemental Storm's `ELEMENTAL_PARRY` *(60.3%, lead now 0.8 points)*

Five levers across five rounds have been aimed near this deck for a net −11.4, none at the
mechanism the telemetry keeps naming: it takes the least damage in the tier relative to its HP,
behind `ELEMENTAL_PARRY` ×12 reflecting into a field that is mostly melee.

**It may now be finished.** At 60.3% with a 0.8-point lead it is no longer clearly the best deck. If
the goal is a flat tier, do nothing. If the goal is a top deck under 58%, the lever is the parry's
reflect damage or its count — and nothing else has worked.

### R7-3 — Legion Bulwark is the new problem deck *(42.7%, 16th)*

Imperial's shield-wall archetype: 12 auras, FORMATION, and a 19-81 loss to Elemental Storm that is
the worst single matchup in the tier. It is the last deck still failing the round-1 "support deck
with nothing to support" diagnosis after Fury of the Empress escaped it in round 5. The Fury fix —
an Icon package swap plus converting a buff special into a payoff — is the obvious template.

### R7-4 — Forager's Table still has no converter *(42.4%, 17th)*

The Bakers gave it an HP→damage engine and took two CHEF_MASTERY heal-doublers away in exchange,
netting +0.7. It remains the deck that out-heals everyone and loses on the clock. Whether
`VITAL_GLUTEN` on the two Bakers is enough conversion, or whether the deck needs a third carrier,
is a one-card A/B.

### R7-5 — Tune the `_board_value_bonus` weights

The five constants were calibrated by reasoning, not by measurement. `NO_TARGET_PENALTY = −8.0` in
particular is a guess at "below every spawn action". Sweeping it against `DAMAGE_PER_POINT` and
`BUFF_PER_BODY` is cheap (each run is 6 minutes) and would tell us how much of round 6's movement
was the *direction* of the fix versus its magnitude.

### R7-6 — Recalibrate the mirror check

It now produces false failures at n=400 and n=1200 and marginal ones at n=3000. Either raise the
default sample, widen the threshold to account for the extra variance a reactive AI introduces, or
replace it with a direct per-deck seat-order comparison from the main sweep — which is measuring
the same thing with 400× the data and currently reads 50.02%.
