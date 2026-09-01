# AI Logic — Architecture Reference

## AI Personality System (Existing)

5 personalities controlling tempo and risk tolerance:
- ALL_IN: dump creatures fast, attack aggressively, ignore defense
- DEFENSIVE: fill front row, prioritize shields, trade efficiently
- CONTROL: hold resources, target key threats, stack elements
- ATTRITION: slow grind, healing, outlast opponent
- COUNTERSTEAL: reactive, LOOT-focused, exploit enemy weaknesses

All per-mode decision tuning (stance rule, target rule, card-value and
mulligan weights, spawn/gear/potion/special adjustments) lives in
`AIPersonalityProfile` (`shared/types/ai_personality_profile.gd`); the five
canonical profiles are defined in its `for_mode()` registry. Tune a
personality there — the decision code in `ai_controller.gd`,
`ai_evaluator.gd`, `ai_mulligan.gd`, and `ai_play_scorer.gd` only reads the
profile. The shared threat formula is `AIEvaluator.calculate_threat_score()`
(attack×2 + effective HP, where effective HP is `current_hp + current_shield` —
a shield absorbs before HP, so ignoring it made every shielded body read as
softer than it is). Split-personality flip conditions are evaluated by
`BoardCondition.evaluate()`; `AIPersonalityFSM` delegates to it.

## Deck Analysis (AIDeckAnalyzer)

> **Implementation status: NOT YET BUILT.** This section and Synergy
> Detection below are the design spec for a future pass. Today only
> MOMENTUM-aware targeting and FORMATION-aware placement exist;
> `AIOpponentEstimator` records observed plays but its estimates are not
> yet consumed by the scorers.

Run once at match start. Scans full deck to produce a profile:
- element_vector: {ElementType: float} — distribution of attack elements
- primary_element / secondary_element
- keywords: {StringName: int} — count per keyword
- synergy_groups: Array[String] — detected combos
- aggro_score / control_score / sustain_score / combo_score (0.0-1.0)
- detected_flavor: descriptive name for debug

## Synergy Detection

| Synergy | Trigger | AI Behavior |
|---------|---------|-------------|
| momentum_chains | MOMENTUM + avg_damage ≥ 3 | Target weakest front-row for overkill |
| formation_wall | FORMATION + minion_count ≥ 6 | Fill front row, defense stance |
| aura_army | VALOR/INSPIRATION + minion_count ≥ 5 | Spawn aura Icon first |
| growing_tank | HEAL_ON_DMG + REGENERATE/REGENERATE | Protect ward creature |
| vampire_sustain | LIFESTEAL | Target killable enemies for heal |
| icon_sniper | DIRECT + STEALTH_100 | Bypass front row, snipe Icons |
| pirate_loot | LOOT | Target geared enemies |
| stance_dance | ACROBAT/AUTO_BRACE | Always attack stance (auto-flip) |
| freeze_lock | Frost > 30% + PIP_MELEE | Stack frost, deny turns |
| stun_chain | Storm > 40% | Stack storm, shock/stun |
| poison_immune | Poison > 30% + ROTBORN | Flood poison |
| master_healer | DOUBLE_HEALING + HEAL > 20% | Double healing output |
| companion_pair | COMPANION | Spawn partner Icon early |
| body_double_anchor | UNTARGETABLE_UNTIL_LAST | Spawn cheap minions as shields |

## Decision Scoring

All AI decisions use scoring functions that combine personality weights + deck profile:

- _score_spawn(): synergy groups influence spawn order
- _choose_target() / _find_*_target(): element stacking, keyword interactions (target selection lives in `AIController`)
- _choose_stance(): synergy-aware (acrobats always attack, formation creatures defend); surfaced burrowers and expendable sacrifice bodies are forced to ATTACK (see "Burrow Surfacing & Sacrifice Trades")
- _score_gear(): protect key synergy pieces

### The play threshold — how the AI declines to play a card

`TCGMatchManager._run_ai_play_phase` executes the plan it is handed verbatim, so a plan entry IS a
play. `AIPlayScorer.score_play_actions` therefore drops every action scoring below
`MIN_ACTION_SCORE` (0.0) before it returns: that is the only place a card can be held back for a
better turn. Without it the "don't play this" penalties — `NO_TARGET_PENALTY` (−8), the −10 for a
special with no valid target, the −10 for a resurrection with an empty source graveyard — only
reordered the plan and the card was cast anyway.

Every action that does something scores positive, so the cut removes only the penalised ones. Note
that this also switches on the negative `spawn_flat_adjust` weights (DEFENSIVE −2, COUNTERSTEAL −3):
those personalities now genuinely hold a marginal body back rather than merely ranking it last.

### The spawn-point budget — how the AI decides it cannot afford a card

Gear and Specials cost spawn points too (see `docs/ICONS_AND_MINIONS.md` → "Spawn Timing"), so a
plan is no longer a free list of wishes and the one-per-turn special cap is no longer the only
brake. Three things enforce the budget, outermost-first:

1. **Scoring** — `_score_gear` and `_score_special` charge `SUPPORT_COST_WEIGHT` (1.5) per point,
   matching the 1.5-per-point slope `_score_spawn` already uses, so a point is worth the same
   wherever it is spent. It is a penalty anchored at zero, not a cheapness bonus: a free support
   card scores exactly as it did before the ladder existed.

   `_score_spawn`'s own term is anchored to `SPAWN_COST_ICON`, **not** to `SPAWN_POINTS_PER_TURN`.
   The pool size is a balance lever that moves between rounds; tying the term to it would silently
   re-weight every spawn against every support card each time the pool changed. The Icon cost is
   the fixed ceiling the term was calibrated against.
2. **Planning** — `_fit_to_budget` trims the sorted plan to what the turn can actually pay for,
   greedily in plan order, so the highest-scoring actions reserve their points first. It runs
   *after* the tier degrade swap, letting a degraded AI commit its points to the worse action
   exactly as it committed its priority to it. `_score_gear` emits one action per candidate target
   and those duplicates are kept as fallbacks — the apply loop skips an equip whose target died
   earlier in the same phase and takes the next one — but a card is charged only once, since it can
   only ever be played once.
3. **Execution** — the apply loop re-checks affordability per action against what is actually left,
   because earlier actions in the same plan have since been paid for.

### Feature switchboard (AIFeatures) — and why AI improvements are feature-flagged

Every AI improvement that changes *decisions* (as opposed to fixing bugs) lands behind a named
flag in `icons_tcg/scripts/ai/ai_features.gd`, carried per seat on
`AIPersonality.ai_features` (default `["all"]` — the shipped game always runs everything on) and
parsed once by `AIController.setup()`. The reason is measurement, not configuration: the balance
sweep cannot value a symmetric AI change (both seats improve at once and the deck deltas cancel —
0.5 audit round 5), so the only honest instrument is an asymmetric sweep, new AI on one seat and
old on the other. `tools/tcg_sim/sim_matches.gd --features-p1/--features-p2` does exactly that,
and `--features-pN=none` reproduces the pre-feature AI bit-for-bit (no gated path consumes RNG or
alters scores when off). See `tools/tcg_sim/README.md` → "Measuring the AI itself".

Current features (all measured in 0.5 audit round 53):

- **`aoe_combo` — AoE volley planning.** Three parts. (1) *Kill valuation*: `_board_value_bonus`
  and the splash-scroll pick add `AOE_KILL_BONUS` (2.5) per enemy body the previewed damage
  finishes through its shield — kills, not chip, are what a sweeper is for, and a board left in
  ATTACK stance (no defense-ability shield) previews as exactly the wipe target it is. (2) *The
  joint volley pass* (`_plan_aoe_volley`): specials cost 1 SP against the 4-point pool, so up to
  four whole-board AoEs can fire in ONE turn (Elemental Storm's Blizzard + Firestorm +
  Thunderstorm). The pass replays the plan's sweepers against a simulated, dwindling enemy pool:
  members of a volley that jointly kills `AOE_COMBO_MIN_KILLS` (3)+ bodies (or the whole board)
  each gain `AOE_COMBO_BONUS` so they fire together as an alpha strike, and (3) a sweeper whose
  *marginal* effect is overkill (< `AOE_WASTE_EPSILON`) is dropped from the plan — the third
  Blizzard is held rather than burned on corpses.
- **`aoe_threat` — incoming-AoE awareness** (`icons_tcg/scripts/ai/ai_threat_model.gd`). The AI
  counts the opponent's *unspent* ALL_ENEMIES damage specials — deck + hand pooled by card id,
  which equals "deck list minus graveyard": deck-list knowledge, never draw order — and models the
  strongest one-turn volley (top damages, capped at the SP pool). Two consumers: `_score_spawn`'s
  overextension dampener (`OVEREXTEND_SPAWN_PENALTY` against adding a body the volley would kill,
  only while already 4+ wide and not behind on board), and
  `TCGMatchManager._brace_against_aoe` — after the side's attacks are fully spent, bodies left in
  ATTACK stance that the volley would kill flip back to DEFENSE for the shield
  (`recommit_combat_turns_for_stance` makes the post-attack flip free, the same mechanism as the
  burrowers' attack-then-dive). The brace deliberately skips burrow carriers, expendables,
  untargetable bodies, and carriers whose ATTACK ability is a standing effect
  (`AIThreatModel.ATTACK_STANCE_STANDING_KEYWORDS` — the broadcast auras and SP_DRAIN).
- **`mix` — move mixing.** `MIX_JITTER` (±0.6) of seeded score noise per play-phase action
  (applied after the MIN_ACTION_SCORE cut, so a rejected action is never resurrected), and
  `AIController._mix_target_pick`: combat targets the active rule scores within `MIX_TARGET_BAND`
  (1.0) of its best are picked uniformly from the seat RNG. Near-equal lines now vary between
  games — the path less traveled — while clearly-separated scores never flip. Distinct from the
  tier DEGRADE_CHANCE, which deliberately plays a *worse* action; mix only blurs ties.

**Experimental features (`AIFeatures.EXPERIMENTAL_FEATURES`) default OFF and are *not* implied by
`"all"`** — they are opt-in by name, and combine with it (`--features-p1=all,preview_targeting` is
the adopted set plus one experiment: the candidate configuration for an asymmetric sweep). This
inverts the contract every other flag follows, on purpose: an unadopted experiment must leave the
shipped game and every existing baseline bit-identical until someone names it. Promoting one out of
the list (and flipping its default to `true`) is itself a balance change and needs a re-baseline.

- **`preview_targeting` — target by damage actually landed** (experimental, default off).
  `AIController._efficient_trade_score` is the single source of truth for the EFFICIENT_TRADE rule;
  `_find_most_efficient_target` ranks by it and `_mix_target_pick` blurs that same ranking, so the
  two can no longer disagree (each previously carried its own copy of the formula). Switched off it
  is the original arithmetic exactly. Switched on, "can I kill it" is answered by
  `AIEvaluator.expected_damage` — a mirror of `TCGMatchManager.preview_attack`'s deterministic chain
  assembled from the same shared `DamagePipeline` primitives (the AI holds a `board_state`, not a
  match manager, so it cannot call that method; the modifier *tables* are never restated, only the
  order of the calls, so a rule change inside `DamagePipeline` reaches both). That makes the AI see
  the whole `defense_modifiers` chain (RESIST family, ANTIDOTE, immunities), its own
  offensive multipliers (UNDEAD_BANE, BEAST_BANE, BOUNTY_HUNTER, DOUBLE_HEALING) and
  HEAL_ON_DMG, none of which the raw `attack >= hp + shield` test could. Both branches are
  then weighted by `1 - get_dodge_chance()`: an 80%-dodge target used to score identically to a
  naked one. Nothing is rolled — dodge is used as a weight, never sampled.

  **Measured** (21-pair shard, seed 20250, 200 games/pair = 4,200 games per arm; candidate on the
  P1 seat, `--features-p2=all` baseline on P2):

  | | P1 win rate |
  |---|---|
  | control (`all` vs `all`) | 0.5312 |
  | candidate (`all,preview_targeting` vs `all`) | 0.5352 |

  **+0.40 pp, 95% CI [−1.73, +2.54] — not significant on magnitude.** But 11 of 21 cells moved and
  **10 of those 11 moved in the candidate's favour (sign test p = 0.012)**, mean +0.77 pp across
  moved cells, with mean turns and timeouts unchanged. So the direction is real and the size is
  below this instrument's resolution. Cost: **+2.1% sweep time** with one seat flagged (~+4% if both
  are). **Not adopted on this evidence** — a full-grid sweep is needed to size the effect before
  promoting it, and the cost means adoption should be judged on strength gained per sweep-second.

### Difficulty tiers

`AIPersonality.difficulty_tier` (1–4) controls **execution quality, not strategy** — every tier
uses the same personality profile, the same scorers and the same threshold. Three levers span it:

| Lever | Tier 1 | Tier 2 | Tier 3 | Tier 4 |
|---|---|---|---|---|
| `AIPlayScorer.DEGRADE_CHANCE` — chance per play phase of leading with one of the next 3 actions instead of the best | 0.35 | 0.20 | 0.08 | 0.00 |
| `AIMulligan` cards kept from the 5-card opening hand | 5 (none) | 4 | 3 | 2 |
| Single-target special targeting (`AIPlayScorer.SMART_SPECIAL_TARGET_TIER`) | leftmost body | leftmost body | evaluated | evaluated |

The mulligan runs **downward** on purpose: a redraw trades a card the scorer ranked below everything
else in hand for an unseen card of average deck quality, so shaping the opening hand harder is the
stronger play. Shipped content uses tier 2 (campaign / casual) and tier 3 (tournament leaders).

Two smaller tier reads exist: `AIBurrowPlanner.should_surface` subtracts 2/1 at tiers 1/2 (reachable
only by the two UNTARGETABLE cards in the corpus), and `AIOpponentEstimator`'s query methods gate on
tier ≥ 3 but have no consumer.

### Off-thread play-phase planning

`AIController.decide_play_phase` and the `AIPlayScorer` it fans out to are **pure** — they read
`TCGBoardState` / `TCGCardInstance` data and return an action plan, with no scene-tree access — so
the play-phase decision is computed off the main thread on `JobSystem`'s reserved **MINIGAME lane**
(`TCGMatchManager._decide_ai_play`) while a minigame layer is open, keeping the match UI/animations
responsive while the AI "thinks". The main thread suspends at an `await` until the plan returns, so
the board is never mutated concurrently; the plan is then applied on the main thread (board mutation
stays single-threaded). It falls back to a synchronous call when no minigame layer is active (e.g.
unit tests driving `TCGMatchManager` directly). Mulligan and per-attacker combat decisions remain
synchronous. See `docs/FESTQUEST_2027.md` → "Parallelism (JobSystem)".

**The AI owns its randomness.** `AIController.rng` is a per-seat `RandomNumberGenerator`, seeded in
`setup()` from the match seed and the seat (`seed * 2 + int(side)`), and it is what the tier degrade
roll and the burrow coin flip draw from. Nothing in the AI may call the engine's global `randf()` /
`randi()`: the scorer runs on a worker thread, and the global generator is both non-thread-safe and
seeded by `TCGMatchManager.setup_match` for LAN reproducibility — a worker drawing from it at a
timing-dependent point breaks exactly the guarantee that seeding exists to provide.

### Gear vs. offensive potions

`AIPlayScorer._score_gear` treats most gear as a self-buff (targets the AI's own creatures). The exception is the offensive **POISON-element potion** (Health Poison): `subclass == "potion"` + gear ability `element == POISON`. It is a DEBUFF, so `_score_offensive_potion` aims it at ENEMY creatures, skips ROTBORN/ANTIDOTE targets (immune to / blocks poison), and values it by stack count and target HP. The potion is consumed on equip via the shared `tcg_match_manager._consume_offensive_potion_if_needed` (used by both the player and AI equip paths).

## Burrow Surfacing & Sacrifice Trades (AIBurrowPlanner)

`icons_tcg/scripts/ai/ai_burrow_planner.gd` owns two related decisions the AI used to have no
answer for: when a burrowed creature comes up to fight, and when the AI writes off one of its own
creatures to free a board slot. `AIController` exposes it as `should_surface_from_burrow()` /
`should_reburrow()`, and `TCGMatchManager._run_ai_combat` drives it.

**The bug it fixes.** Every creature spawns in DEFENSE stance, and a burrowed creature answers
`false` to `can_attack()`. The AI combat loop gated on `can_attack()`, so a burrowed creature was
never activated at all — an AI Trashfighters Scraphopper (UNTARGETABLE on its `defense_ability`) stayed
underground for the whole match: untargetable, but never attacking and never trading, while the
player's board grew unopposed. The loop now gates on `can_act_in_combat()` and asks the planner.

**Surfacing** (`should_surface`, scored once per activation, before the first swing):

| Signal | Effect |
|---|---|
| **Screening is warranted** (`should_surface_to_screen`, below) | surfaces unconditionally |
| A swing would kill a valid target outright | +5 |
| Enemy board is empty (free face damage) | +5 |
| Projected board damage (ATTACK-stance attack × swings) | ×0.75 |
| Biggest enemy hit would kill it above ground (single-swing burrowers only) | −4 |
| Biggest enemy hit, non-lethal (single-swing burrowers only) | ×−0.5 |
| `AIPersonalityProfile.surface_bias` | ALL_IN +4, ATTRITION +1, CONTROL 0, COUNTERSTEAL −1, DEFENSIVE −1.5 |
| Difficulty tier 1–2 | −2 / −1 (see "Difficulty tiers") |

Score ≥ 4 surfaces, ≤ −2 stays under, and **anything between is a 35% coin flip** — the deliberate
"risk it every now and then" band that stops a burrower from being fully predictable.

The retaliation term is priced only for creatures that would be **stuck** above ground. Diving back
costs a combat sub-turn, so a multi-swing burrower hits once and re-buries itself inside the same
combat phase — it is never exposed on the player's turn, so it ignores the risk entirely. A
single-swing burrower has no spare sub-turn and pays the full penalty. In practice a Scraphopper
(2 attack, 2 swings, no kill on the board) scores 3.0 + bias: ALL_IN and ATTRITION surface every
turn, CONTROL and COUNTERSTEAL land in the coin-flip band, DEFENSIVE flips at 1.5 and surfaces
outright whenever a kill is available. Stat
projection accounts for the stance swap the creature hasn't made yet: `surfaced_attack` /
`surfaced_speed` add the attack ability's modifiers, and `surfaced_toughness` subtracts the defense
ability's shield_modifier, since that shell is shed on the way up.

**Screening — surfacing to BE HIT** (`should_surface_to_screen`, 0.6.2). Untargetability protects
the *creature*; it does not protect the *side*. The front-row-first rule sends an attacker at the
face only when it has no legal creature target, so a side whose whole board is burrowed has made
itself an empty board as far as the enemy is concerned, and eats the full incoming swing total to
the face every turn while its creatures watch, untouched. Below `SCREEN_HP_FRACTION` (0.45) of face
maximum, or once the incoming board would finish the match within `SCREEN_LETHAL_TURNS` (2), the
burrowers stand up and block. Two guards keep it from over-spending: it fires only when
`screen_targets()` finds nothing else already targetable (asked with the deciding creature
**excluded**, which is what lets `should_reburrow` reuse the same function to ask "if I dive, is
anything left?"), and only when there is live incoming damage at all. A screening creature also does
not re-burrow while it is still the only screen.

### Two projection traps this code has now hit twice

Both are the same mistake: reading a card's *authored fields* where the engine reads its *resolved,
stance-aware state*. Anything added to `AIBurrowPlanner` should be checked against both.

1. **Speed keywords are not `speed_modifier`.** `surfaced_speed` originally swapped only the
   authored `speed_modifier` field across the stance flip. HERDSTRIKE (+current HP) — and FURY (+1), until it was retired for a plain speed_modifier —
   are *keywords* in an ability slot, equally stance-gated, and were invisible to it. When
   Scraphopper's attack slot moved from Fury (a modifier) to Herdstrike (a keyword), its projection
   silently fell from 2 swings to 1 — which switched on the `swings <= 1` retaliation penalty and
   kept it underground, even though the card had in fact become *faster* surfaced.
   `_stance_speed_keyword_delta` now mirrors `get_effective_speed`'s arms.
2. **`can_release_burrow` must mirror `_stance_slots_grant`'s precedence.** The engine's rule is
   that a keyword claimed by the ATTACK or DEFENSE slot is decided by the stance and the top-level
   `keywords` array is *not consulted*. `can_release_burrow` used to test that array first and bail
   if UNTARGETABLE appeared in it — so a card printing UNTARGETABLE both in its array and on its defense slot (a
   redundant but legal authoring choice) was stance-gated as far as combat was concerned, while the
   planner called it unshakeable and refused to surface it for the entire match. This is the whole of
   the 30-point Trashfighters Fury collapse in the r061 sweep: one keyword added to a printed list.

Both are covered by `tools/probe_recoil_repair_screen.tscn`, which checks the projection against the
engine's own answer rather than against a constant.

**Attack, then dive** (`should_reburrow`, checked after each swing while sub-turns remain): the
safe default is one swing, then spend the remaining sub-turn(s) going back under, so the
untargetable shell is up again before the player's turn. Four cases keep it above ground: a swing
that kills something outright (a dead attacker can't retaliate), an undefended player (anything
spawned in reply lands asleep, so there is little to hide from), screening above, and sacrifice mode
below. This
check is **not** gated on having surfaced this phase — a creature left standing in ATTACK stance
from an earlier turn dives too, otherwise its first surfacing would strand it above ground forever.
A single-swing burrower can't both attack and re-burrow; spending a sub-turn is the cost of coming up.

**Sacrifice mode** (`is_expendable`): true when the creature's row is full, a stronger creature is
stranded in the AI's hand behind it (`best_blocked_hand_value`), and this one is worth less than
90% of what it is blocking (`AIEvaluator.evaluate_card_value`). Board space, not spawn points, is
the constraint — points refresh every turn, slots don't. An expendable creature stops playing for
survival:

- it surfaces unconditionally (the risk math is skipped — dying clears the slot, which is the point);
- it never re-burrows;
- `_choose_stance` forces ATTACK stance (shields are worthless on a body you plan to trade), and
- `_choose_target` switches to `EFFICIENT_TRADE` targeting so it hunts a kill rather than chipping
  the biggest threat.

Stance flips made by the engine emit `TCGMatchManager.creature_stance_changed`, which repaints the
board (BURROWED overlay, card orientation) and marks the LAN snapshot dirty. The player's own
right-click toggle still mutates stance silently and repaints through `board_display_changed`.

## Spawn Placement Strategy

WHAT to spawn is scored above; WHERE it lands is chosen by `TCGBoardState.get_spawn_slot(is_player, row, prefer_adjacent)`. The slot is resolved live against the current board each time a creature is placed (in `tcg_match_manager._run_ai_play_phase`), so the rank adapts as it fills.

- **Spaced (default):** Minions/Icons fill every-other slot first (evens, then odds), and the first pass only takes slots with no occupied neighbour. On the 9-slot front row this seats the first 5 creatures at 0,2,4,6,8 before backfilling 1,3,5,7; the 4-slot back row seats Icons at 0,2 before 1,3. This keeps creatures off each other's shoulders so a single splash hit can't catch two at once while the rank is sparse.
- **Adjacent (FORMATION-style):** Cards whose adjacency auras reward neighbours (detected via `AuraCalculator.wants_adjacent_placement` → currently the `FORMATION` keyword) do the opposite — they pick the empty slot with the most occupied neighbours, ideally landing *between* two allies for the max +2 bonus. With nothing to hug yet they seed centrally so later formation cards can cluster on both sides.

Example (Imperial Legion): non-formation cards like Huntress spread out across the rank, while Recruits and Royals slot into the gaps between them to maximise the Formation shield bonus.

## 18 Guild Flavors

### Imperial: Siege (momentum), Formation (stat wall), Hunters (anti-undead)
### Mages: Flame (fire stacks), Storm (stun), Frost (freeze)
### Trashfighters: Poison (true damage), Heal (growth), Speed (multi-attack)
### Bards: Fire Dance (acrobat), Hex (debuff damage), Shred (debuff shields)
### Gourmet: Fire Chef (resist + heal), Frost Chef (parry + heal), Sustain (pure heal)
### Shadow: Assassin (direct + stealth), Pirate (loot), Undead (lifesteal + sanguine)

## ALL_KEYWORDS Master List

**The registry is the source of truth — `Constants.KEYWORD_REGISTRY` in `autoloads/constants/tcg_constants.gd`.**
This list mirrors it in registry order and is only as fresh as its last regeneration; when the two
disagree, the registry wins. Ask `Constants.is_keyword_known(id)` / `Constants.keyword_status(id)`
in code rather than matching against this text. 89 entries as of 0.6:

FURY, ACROBAT, RALLY, LOOT, UNTARGETABLE_UNTIL_LAST, DIRECT, BURN_ON_HIT, DODGE, TAUNT, TAUNT_ON_HIT, MOMENTUM, UNTARGETABLE, SP_GAIN, COMPANION, PACK_LEADER, FORMATION, BOUNTY_HUNTER, LAUNCHER, LAUNCHABLE, UNDEAD_BANE, BEAST_BANE, VALOR, INSPIRE, VALOR, PARRY, ATTACK_PER_CASTER, ATTACK_PER_MAGE, STUN, RESIST, RESIST_MELEE, RESIST_SPELL, SPLASH, ANTIDOTE, CLEANSE, DOUBLE_ABILITY, DISPEL, HEAL_ON_DMG, OVERHEAL_PER_TURN, BLOODLUST, HERDSTRIKE, REGENERATE_ADJACENT, REGENERATE, ROTBORN, MAX_HEAL, PIP_MELEE, ATTACK_PLUS_HP, UNTARGETABLE, RESIST_ALL, ATTACK_EQUALS_HALF_HP, HIGH_HEAT, REGENERATE, DOUBLE_HEALING, FIRE_IMMUNE, AUTO_BRACE, MENDING, POISON_BLADES, HEAL_ON_KILL, STEALTH_100, OVERSHIELD_ON_DEATH, LIFESTEAL, PICKPOCKET, SP_DRAIN, RAISE_DEAD, RECYCLE, REUSE, HASTE, AMPLIFY, BROADCAST, AMPLIFY_X2, BROADCAST, HEAL_IMMUNE, RESIST_LAST_ELEMENT, COPY_ELEMENT_ON_HIT, DUELIST, ATTACK_EQUALS_HP, ATTACK_PLUS_HALF_HP, FERAL_GUARDIAN, STUN_MELEE, OVERHEAL_PER_UNSPENT_TURN, FERAL_VENGEANCE, DISABLE_GEAR, OVERSHIELD_ON_GEAR_BREAK

- **CODE_ONLY** (honoured by the engine, not hand-authored on cards): RANGED, PARRY, REFLECT_MELEE_2, SHIELD_BREAK, AOE_HEAL.
- **DEPRECATED** (aliases kept for back-compat and mod validation; never author new cards with them): `LOOT!` → LOOT, INSPIRATION → INSPIRE.

Names that appear in older notes and are **not** registered ids: `DODGE_50` (parameterized into
`DODGE` — the chance is the ability's `keyword_value`), `ELEMENTAL_PARRY` (replaced by
PIP_MELEE), `BONE_HUNTER` (the id is `OVERSHIELD_ON_DEATH`, no underscore), and `BONEY` (never existed).

Registered but carried by **no shipped card** today — implemented and reachable by mods, so do not
assume a deck can roll them: RALLY, PACK_LEADER, UNTARGETABLE, STEALTH_100, LAUNCHABLE, REUSE,
RESIST_SPELL, ACROBAT (a AUTO_BRACE alias), REFLECT_MELEE_2, AOE_HEAL, FERAL_GUARDIAN.

### Parameterized keywords (read values off the carrying CardAbility)
- **AMPLIFY** (Crescent Academy / Tutelage) — on a Scholar's `attack_ability`. "Attacking" a friendly
  Icon permanently empowers it instead of dealing damage; the grant is read from the ability's modifier
  fields (`damage_modifier` → +ATK, `shield_modifier` → +SHD, `speed_modifier` → +SPD, `health_modifier`
  → +HP) and applied via `TCGCardInstance.apply_permanent_buff` (never ticks down — accumulates all
  match). See docs/ICONS_AND_MINIONS.md → "AMPLIFY (Tutelage)".
- **REGENERATE** — heals `damage_modifier` HP per turn (default 1 if 0). Works on creature abilities (stance-aware) and equipped gear (e.g. Misha's Amulet = 3).
- **ANTIDOTE** — resists Fire / Poison / Frost by default: 50% damage reduction on a direct hit AND full immunity to those stacks (no DoT or freeze ever accrues). Enforced in `apply_element_stack` (all stack sources) + combat pipeline step 8e. A card may narrow the resisted set via its ANTIDOTE ability's `elemental_resistances` (the Mages Guild alchemists resist Poison only); always ask `TCGCardInstance.resists_element_via_antidote(element)` rather than testing the keyword.
- **CLEANSE** — uses the HEAL targeting mechanic (friend or foe). Instead of healing, strips `damage_modifier` negative element-token stacks from the target. Carry on an ability with `element = HEAL`.
- **PICKPOCKET** — defense-stance reaction (Shadow Legion thieves). When the carrier is attacked while in DEFENSE stance, 50% chance to steal one random equipped gear from the attacker into its controller's hand (stat bonuses reversed via `strip_gear`). Carry on the `defense_ability`. Resolves in combat pipeline step 14b.
- **RESIST** — elemental damage resistance: reduces incoming damage by `resist_percent` when the attack's element matches the ability's `element` (e.g. "Resist Storm"; a default-`element` PHYSICAL ability like "50% Physical Resistance" reduces any PHYSICAL hit, melee or ranged). Combat pipeline step 8d + `resolve_incoming_damage`.
- **ATTACK_EQUALS_HP** — while in ATTACK stance the carrier's **current HP replaces its printed attack** (`TCGCardInstance._bodyweight_base`), with gear/buff deltas still added on top; DEFENSE stance swings for the printed attack as normal. Distinct from ATTACK_PLUS_HP, which *adds* current HP — `get_effective_attack` skips the ATTACK_PLUS_HP term when both are present so HP is never counted twice. **Carried by the Trashfighter Deer Herd** (printed 1 attack / 2 HP, growing +1 HP per turn on its MAX_HEAL defense ability), which took the keyword over after the Sliders (Slippin Cyd / Sliding Christian) moved to ATTACK_PLUS_HALF_HP's additive half rate.
- **ATTACK_EQUALS_HALF_HP** — the same replacement at **half rate**: current HP / 2, rounded down, in ATTACK stance only. Carried by the Gourmet Bakers (Baker Elle, Baker Julie, Cheese Artisan Natalie).
- **ATTACK_PLUS_HALF_HP** — the ADDITIVE half-rate form: **+ current HP / 2**, rounded down, on top of the printed attack, ATTACK stance only. Carried by the Trashfighter Sliders (Slippin Cyd / Sliding Christian) since the half-rate pass. Pairs with OVERHEAL_PER_TURN (+1 max HP per turn), so two upkeeps grow the swing by 1. Skipped whenever the card also carries a replacement keyword, so HP is never counted twice; ATTACK_PLUS_HP wins over it on a card printing both.
- **FERAL_GUARDIAN** — an ADJACENCY aura giving **+2 SHD to each friendly creature in a neighbouring slot of the same row** (`AuraCalculator.FERAL_GUARDIAN_SHIELD`), regardless of subclass or card class — at most two receivers. Stance-aware (live only while the carrier guards); self-exclusion is structural, since nothing is adjacent to itself. Unlike every other aura it is NOT precomputed side-wide — adjacency is pairwise, so it is resolved per receiver. **It is also registered in `wants_adjacent_placement()`**, which makes the AI cluster it on spawn instead of applying the default spaced anti-splash rule; without that the aura mostly never fires (round 32). **Carried by no shipped card since the Trashfighter speed pass** (commit `7cd67123`) moved Mama Trash Cat to Scavenger/RECYCLE + a FERAL_VENGEANCE passive; the implementation and the placement hook are intentionally retained for mods and a future carrier.
- **DUELIST** — the Imperial Legion's Duelist subclass (Blademaster Rio / Mercenary Charlie): the carrier takes **50% less damage from the melee attack it parries**. Requires `PARRY` alongside it — the reduction is the duel itself, so a duelist stripped of its parry, or hit by a ranged/spell attack or a special, takes full damage. Combat pipeline step 8d-quater (`DamagePipeline.defense_modifiers`, so the hover preview matches), and the PARRY reflect at step 13 is unchanged.
- **RESIST_MELEE** — Tall Stage / DJ Booth ("Melee DMG halved"): reduces **melee** attacks of ANY element by `resist_percent`, and only melee — ranged/spell hits and specials/splash are unaffected. Kept separate from a physical-element RESIST so a melee-halve never wrongly reduces ranged physical damage. Combat pipeline step 8d-bis; `resolve_incoming_damage` honours it under its `is_melee` flag so the hover preview matches.
- **Element `stack_count`** (CardAbility field, default 1) — number of stacks an on-hit proc applies. Arch Mage Mara / Fire Mage Mik / Ice Mage Ram set it to 2.
- **RAISE_DEAD** (Conjure Minion) — a combat action: instead of attacking an enemy, the creature may "attack the opponent's graveyard" (highlighted purple; click it). Spends one combat turn to raise the strongest creature from the opponent's graveyard under your control as Undead — the same logic path as the Necromancy special (`GraveyardResolver.resolve_graveyard_attack`; the Grave Robbing SPECIAL stopped raising creatures in 0.5.10 — it steals graveyard GEAR to hand now). AI auto-conjures while the player's graveyard holds a raisable creature.
- **RECYCLE** — a combat action mirroring RAISE_DEAD, but it returns a card from EITHER graveyard to the recycler's HAND (instead of raising a creature onto the board) and scopes to GEAR cards only — SPECIAL cards are not recyclable. Click a highlighted graveyard to spend one combat turn; gated by hand space (`GraveyardResolver.resolve_graveyard_recycle` / `can_receive_recycled_card`). Carried on a passive ability (the Trashfighter Recyclers) or a defense ability (Mages Guild's Enchanter Luke "Recharge"). AI recycles only when it has no enemy creature targets, preferring the player's graveyard.
- **REUSE** — the stronger RECYCLE. Functions identically but recycles GEAR **and** SPECIAL cards. Carried on Recycler Julia's "Re-use" defense ability. A creature with REUSE always operates at the wider scope (keyword detection is stance-independent, matching RAISE_DEAD).
- **UNTARGETABLE** — while active, nothing may be aimed at the carrier: no attacks, no single-target specials/splash, and no gear (friendly or hostile). The chokepoint is `TCGCardInstance._has_hard_untargetable()`, reached through `is_targetable_by(actor_side)` (the allegiance-aware form every targeting check should use) and its enemy's-view wrapper `is_untargetable()`. It is stance-gated via `has_active_stance_keyword(&"UNTARGETABLE")`, so a stance-ability carrier is only hidden in that stance. The special/gear request chokepoints (`request_play_special` / `request_equip_gear` — potions go through the latter too) and both the player UI highlights and AI play scorers drop untargetable creatures. The board renders an "UNTARGETABLE" grey overlay (same treatment as STUNNED). AoE / face specials still resolve over the side (they aren't aimed at a specific card).
  - **No shipped card carries this keyword.** It is registered and implemented, and mods can author it. Scraphopper is *not* an example: its Burrow defense ability carries `UNTARGETABLE`, and `_has_hard_untargetable()` grants untargetability from a **separate UNTARGETABLE branch** alongside the UNTARGETABLE one (same stance-gating, same DEFENSE-only result). Don't cite Scraphopper when reasoning about UNTARGETABLE itself.
  - **Sleeping Icons are untargetable too.** `is_untargetable()` also returns true for any **Icon** that isn't yet `AWAKE` — i.e. throughout its summoning sickness, which is now the single `SLEEPING` turn a Minion also serves (see `docs/ICONS_AND_MINIONS.md` → "Spawn Timing"). So an Icon can't be sniped (by attacks, specials, or gear) on the turn it lands; once `AWAKE` it becomes a valid target. **Minions stay targetable while sleeping.** This reuses every UNTARGETABLE enforcement seam above, so no separate plumbing is needed. Like other untargetable creatures, a sleeping Icon doesn't *block* — if it's the only defender, attacks route to the player's face.

- **SP_DRAIN** — Mushroom Spirit Taylor's *Spore Blight* attack ability, and the only keyword that
  reaches across the board into the opponent's economy: while it is live, their DRAW phase refreshes
  `Constants.DESPAWN_SP_PENALTY` (1) fewer spawn points, per live carrier, floored at zero. Applied in
  `TCGMatchManager._despawn_penalty_against()` and announced on `despawn_applied`. Read with the
  stance-aware `has_keyword()`, so it only bites while the carrier holds ATTACK stance — a carrier
  that ends its turn braced in DEFENSE hands the point back. The AI does not yet reason about it
  (neither as a carrier choosing stance, nor as a victim planning around a smaller pool).

### SP_GAIN and the one-phase turn

Two engine changes the scorers had to absorb:

- **SP_GAIN.** `TCGMatchManager.spawn_cost_for()` is the only price anything quotes, and
  `_fit_to_budget` applies the discount to the first eligible Common/Odd Minion in plan order. The
  AI's plan and the apply loop can therefore disagree about *which* minion gets discounted — the
  board moves between planning and execution — but never about the total, because both spend
  exactly one discount on one eligible body.
- **One phase.** `_run_ai_play_phase` now spends its points, then calls `_run_ai_combat` itself, then
  ends the turn. The AI still plans plays and attacks as two separate decisions; they simply resolve
  inside one phase instead of two. The play/attack split is an AI implementation detail now, not a
  rule of the game.
- **No Special cap.** `AIPlayScorer.score_play_actions` used to refuse a second Special per turn via
  its `specials_played` argument. That cap was removed from the engine with the one-phase turn, so
  the scorer was playing to a rule the player is no longer bound by; spawn points are the only limit
  for the AI too now. The argument is still passed (the manager tracks it for the stats screen) but
  gates nothing — hence the leading underscore on the parameter.

### Keywords are stance-gated — what the scorers see

`TCGCardInstance.has_keyword()` is now stance-aware: a keyword printed on an attack ability is live
only in ATTACK stance, on a defense ability only in DEFENSE, on a passive always, and equipped gear
is never gated. See `docs/ICONS_AND_MINIONS.md` → "Stance decides when a keyword is live".

Two consequences for the AI, neither of which it currently reasons about:

- Every scorer that reads a keyword off a live creature now reads it **through the stance that
  creature is holding**, so e.g. a Mage's SPLASH stops being counted while it is braced.
- The **activated actions** (`RAISE_DEAD` / `RECYCLE` / `REUSE` / `LAUNCHER` / `LAUNCHABLE`) are the
  deliberate exception and stay stance-blind, on both the AI and the player paths, because the
  manager switches stance as part of resolving them. Nothing about AI conjure / recycle behaviour
  changed.
