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
(attack×2 + HP). Split-personality flip conditions are evaluated by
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
| growing_tank | TRANSMUTATION_WARD + FORAGE/REGENERATE | Protect ward creature |
| vampire_sustain | LIFESTEAL | Target killable enemies for heal |
| icon_sniper | DIRECT + STEALTH_100 | Bypass front row, snipe Icons |
| pirate_loot | LOOT | Target geared enemies |
| stance_dance | ACROBAT/GRACEFUL_TRANSITIONS | Always attack stance (auto-flip) |
| freeze_lock | Frost > 30% + ELEMENTAL_PARRY | Stack frost, deny turns |
| stun_chain | Storm > 40% | Stack storm, shock/stun |
| poison_immune | Poison > 30% + ROTBORN | Flood poison |
| master_healer | CHEF_MASTERY + HEAL > 20% | Double healing output |
| companion_pair | COMPANION | Spawn partner Icon early |
| body_double_anchor | BODY_DOUBLE | Spawn cheap minions as shields |

## Decision Scoring

All AI decisions use scoring functions that combine personality weights + deck profile:

- _score_spawn(): synergy groups influence spawn order
- _choose_target() / _find_*_target(): element stacking, keyword interactions (target selection lives in `AIController`)
- _choose_stance(): synergy-aware (acrobats always attack, formation creatures defend)
- _score_gear(): protect key synergy pieces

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

### Gear vs. offensive potions

`AIPlayScorer._score_gear` treats most gear as a self-buff (targets the AI's own creatures). The exception is the offensive **POISON-element potion** (Health Poison): `subclass == "potion"` + gear ability `element == POISON`. It is a DEBUFF, so `_score_offensive_potion` aims it at ENEMY creatures, skips ROTBORN/ANTIDOTE targets (immune to / blocks poison), and values it by stack count and target HP. The potion is consumed on equip via the shared `tcg_match_manager._consume_offensive_potion_if_needed` (used by both the player and AI equip paths).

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

DIRECT, RANGED, MOMENTUM, BURN_ON_HIT, DODGE_50, REFLECT_MELEE, PARRY, ELEMENTAL_PARRY, TAUNT, FURY, ACROBAT, GRACEFUL_TRANSITIONS, RALLY, LOOT, BODY_DOUBLE, COMPANION, INSPIRATION, INSPIRE, VALOR, FORMATION, BOUNTY_HUNTER, UNDEAD_BANE, LIFESTEAL, TRANSMUTATION_WARD, CHEF_MASTERY, REGENERATE, FORAGE, HIGH_HEAT, STEALTH_100, ROTBORN, BONE_HUNTER, BONEY, POISON_BLADES, LAUNCHER, ANTIDOTE, CLEANSE, PICKPOCKET, UNTARGETABLE, RESIST, RESIST_MELEE, RESIST_ALL

### Parameterized keywords (read values off the carrying CardAbility)
- **RESEARCH** (Crescent Academy / Tutelage) — on a Scholar's `attack_ability`. "Attacking" a friendly
  Icon permanently empowers it instead of dealing damage; the grant is read from the ability's modifier
  fields (`damage_modifier` → +ATK, `shield_modifier` → +SHD, `speed_modifier` → +SPD, `health_modifier`
  → +HP) and applied via `TCGCardInstance.apply_permanent_buff` (never ticks down — accumulates all
  match). See docs/ICONS_AND_MINIONS.md → "RESEARCH (Tutelage)".
- **REGENERATE** — heals `damage_modifier` HP per turn (default 1 if 0). Works on creature abilities (stance-aware) and equipped gear (e.g. Misha's Amulet = 3).
- **ANTIDOTE** — resists Fire / Poison / Frost by default: 50% damage reduction on a direct hit AND full immunity to those stacks (no DoT or freeze ever accrues). Enforced in `apply_element_stack` (all stack sources) + combat pipeline step 8e. A card may narrow the resisted set via its ANTIDOTE ability's `elemental_resistances` (the Mages Guild alchemists resist Poison only); always ask `TCGCardInstance.resists_element_via_antidote(element)` rather than testing the keyword.
- **CLEANSE** — uses the HEAL targeting mechanic (friend or foe). Instead of healing, strips `damage_modifier` negative element-token stacks from the target. Carry on an ability with `element = HEAL`.
- **PICKPOCKET** — defense-stance reaction (Shadow Legion thieves). When the carrier is attacked while in DEFENSE stance, 50% chance to steal one random equipped gear from the attacker into its controller's hand (stat bonuses reversed via `strip_gear`). Carry on the `defense_ability`. Resolves in combat pipeline step 14b.
- **RESIST** — elemental damage resistance: reduces incoming damage by `resist_percent` when the attack's element matches the ability's `element` (e.g. "Resist Storm"; a default-`element` PHYSICAL ability like "50% Physical Resistance" reduces any PHYSICAL hit, melee or ranged). Combat pipeline step 8d + `resolve_incoming_damage`.
- **RESIST_MELEE** — Tall Stage / DJ Booth ("Melee DMG halved"): reduces **melee** attacks of ANY element by `resist_percent`, and only melee — ranged/spell hits and specials/splash are unaffected. Kept separate from a physical-element RESIST so a melee-halve never wrongly reduces ranged physical damage. Combat pipeline step 8d-bis; `resolve_incoming_damage` honours it under its `is_melee` flag so the hover preview matches.
- **Element `stack_count`** (CardAbility field, default 1) — number of stacks an on-hit proc applies. Arch Mage Mara / Fire Mage Mik / Ice Mage Ram set it to 2.
- **GRAVE_ROB** (Conjure Minion) — a combat action: instead of attacking an enemy, the creature may "attack the opponent's graveyard" (highlighted purple; click it). Spends one combat turn to raise the strongest creature from the opponent's graveyard under your control as Undead — the same logic path as the Grave Robbing special (`GraveyardResolver.resolve_graveyard_attack`). AI auto-conjures while the player's graveyard holds a raisable creature.
- **RECYCLE** — a combat action mirroring GRAVE_ROB, but it returns a card from EITHER graveyard to the recycler's HAND (instead of raising a creature onto the board) and scopes to GEAR cards only — SPECIAL cards are not recyclable. Click a highlighted graveyard to spend one combat turn; gated by hand space (`GraveyardResolver.resolve_graveyard_recycle` / `can_receive_recycled_card`). Carried on a class ability (the Trashfighter Recyclers) or a defense ability (Mages Guild's Enchanter Luke "Recharge"). AI recycles only when it has no enemy creature targets, preferring the player's graveyard.
- **REUSE** — the stronger RECYCLE. Functions identically but recycles GEAR **and** SPECIAL cards. Carried on Recycler Julia's "Re-use" defense ability. A creature with REUSE always operates at the wider scope (keyword detection is stance-independent, matching GRAVE_ROB).
- **UNTARGETABLE** — while active, nothing may be aimed at the carrier: no attacks, no single-target specials/splash, and no gear (friendly or hostile), enforced via `TCGCardInstance.is_untargetable()` (`has_active_stance_keyword(&"UNTARGETABLE")`, so it's stance-gated when carried on a stance ability). `can_be_targeted()` folds it into the attack-targeting path; the special/gear request chokepoints (`request_play_special` / `request_equip_gear` / `request_use_consumable`) and both the player UI highlights and AI play scorers drop untargetable creatures. Carried on Scraphopper's **Burrow** defense ability, so it applies only in DEFENSE stance. The board renders an "UNTARGETABLE" grey overlay (same treatment as STUNNED). AoE / face specials still resolve over the side (they aren't aimed at a specific card).
  - **Sleeping Icons are untargetable too.** `is_untargetable()` also returns true for any **Icon** that isn't yet `AWAKE` — i.e. throughout its summoning sickness (the PORTAL turn, then the SLEEPING turn). So an Icon can't be sniped (by attacks, specials, or gear) until it wakes; only once `AWAKE` does it become a valid target. **Minions stay targetable while sleeping** (they only sit in SLEEPING for one turn anyway). This reuses every UNTARGETABLE enforcement seam above, so no separate plumbing is needed. Like other untargetable creatures, a sleeping Icon doesn't *block* — if it's the only defender, attacks route to the player's face (this already happened during the PORTAL turn; the change just extends it through SLEEPING).
