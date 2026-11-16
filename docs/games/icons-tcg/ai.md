# AI decisions

[`AIController`](../../../icons_tcg/scripts/ai/ai_controller.gd) controls either seat through the same production [`TCGMatchManager`](../../../icons_tcg/scripts/tcg_match_manager.gd) used by human matches. It chooses an opening-hand mulligan, scores card plays, chooses combat stances/targets, and handles specific keyword actions. It is a heuristic player, not a general search engine.

## Decision ownership

[`AIPersonalityProfile.for_mode()`](../../../shared/types/ai_personality_profile.gd) defines tuning for ALL_IN, DEFENSIVE, CONTROL, ATTRITION, and COUNTERSTEAL. [`AIPersonalityFSM`](../../../icons_tcg/scripts/ai/ai_personality_fsm.gd) evaluates configured personality changes through `BoardCondition`. [`AIPlayScorer`](../../../icons_tcg/scripts/ai/ai_play_scorer.gd) scores hand actions, removes scores below zero, applies optional mixing and tier-dependent ranked choices, then fits actions to the available SP budget. Gear scoring reads stats, keywords, and replacement value; it is not a stat-blind placeholder.

Personality restraint cannot leave an empty side permanently inert: if every affordable creature scores below zero while that side has no board, the scorer retains its highest-scoring creature as a neutral fallback. Normal score filtering resumes as soon as the side has board presence.

The manager first handles eligible graveyard respawns, applies the returned card plan with live affordability/target/slot checks, may buy one draw when no legal hand play remains, then attacks and ends the turn. It does not replan the entire hand after that paid draw. Human players can interleave actions more freely than this AI sequence. Current base income and banking are defined in [turns and combat](turns-and-combat.md); there is no separate four-point AI economy.

Difficulty tiers 1–4 feed multiple heuristics. Quick Play and Campaign map authored deck-name grades to Common = 1, Odd = 2, Rare = 3, Exotic/Tournament = 4; custom decks default to 2. Rematches preserve this mapping, and LAN tournament bots use 4. Explicit simulator tiers still override the deck grade.

Common samples uniformly from the best three remaining viable hand actions; Odd/Rare sample the best two; Exotic/Tournament take the highest score. This ranking is sampled throughout the play plan before budget fitting. Ordinary combat target selection uses the same choice widths with the personality's target rule; dedicated keyword overrides and safety checks retain their own policies. Optional score jitter applies only below tier 4. These policies do not prove that every higher tier wins more often.

Creature slots are selected against the live board after earlier plays resolve. On the nine-square Minion row, Exotic/Tournament's default order (one-based, left to right) is **5 → 1 → 9 → 3 → 7 → 2 → 8 → 4 → 6**. Odd/Rare use **5 → 3 → 7 → 1 → 9 → 4 → 6 → 2 → 8**. The four-square Icon row uses **2 → 4 → 1 → 3**. Common chooses between random empty squares and clustering beside existing allies with equal probability.

Top-tier positioning weighs active FORMATION and FERAL_GUARDIAN gains for both the new creature and its neighbors against shared splash vulnerability within two squares. Vulnerability uses production damage resistance for representative physical ranged and fire/storm/poison spell damage; complementary defensive kits can outweigh the default order. Melee-only resistance does not protect against splash. This is a bounded local heuristic, not exhaustive enemy-spell or whole-board search. The simulator accepts separate `--tier-p1` / `--tier-p2` and feature settings; use the [simulator instructions](../../../tools/tcg_sim/README.md) for the actual invocation and content scope.

## Feature defaults

[`AIFeatures.parse()`](../../../icons_tcg/scripts/ai/ai_features.gd) interprets `AIPersonality.ai_features`:

| Feature | Purpose | Included by `all` |
| --- | --- | --- |
| `aoe_combo` | Joint sweeper valuation and avoiding wasted follow-up effects | Yes |
| `aoe_threat` | Spawn restraint and post-attack defensive stance against potential enemy sweepers | Yes |
| `mix` | Seat-seeded score jitter below tier 4 | Yes |
| `counterplay` | Check local Parry/ward trades, retarget, brace, or hold | Yes |
| `turn_undead` | Evaluate conversion using resistance and enemy healing | Yes |
| `preview_targeting` | Use expected-damage scoring for selected ordinary target heuristics | **No; explicit opt-in** |

An empty list or `none` alone disables all features. Explicit feature names enable only those entries; `all,preview_targeting` includes the experiment. `all` therefore does not mean every declared feature is on.

[`AIThreatModel`](../../../icons_tcg/scripts/ai/ai_threat_model.gd) uses opponent deck-plus-hand contents to estimate unspent sweepers; this is deck-list knowledge, not a draw-order prediction. `AIOpponentEstimator` records observations, but its estimate getters are not consumed by the scorers. No implemented `AIDeckAnalyzer` or general synergy-discovery pass is claimed here.

## Preview and concurrency constraints

[`AIEvaluator.expected_damage()`](../../../icons_tcg/scripts/ai/ai_evaluator.gd) adapts the same pure [`attack_outcome.gd`](../../../icons_tcg/scripts/effects/attack_outcome.gd) calculation as the manager's hover preview. It returns damage, kill potential, dodge probability, and a healing flag; useful healing contributes zero combat damage to AI scoring. The manager preview additionally reports healing amounts, resisted/overkill values, and separate return effects. Prediction accounts for ward healing before comparing damage against HP and shields. Counterplay uses a local exchange estimate; neither path proves that a whole turn is optimal. The [ward regression](../../../tools/verify_tcg_preview_ward_contract.tscn) and attack-outcome checks compare predictions against production commits, not only against each other.

`AIController.setup()` gives each seat its own `RandomNumberGenerator`, derived from the explicit seed or the owning board's seed. Engine combat/shuffle rolls use `TCGBoardState.match_rng`; unrelated global draws and other matches do not consume it. Play planning currently runs atomically on the authoritative thread because the scorer traverses mutable board/card graphs and there is not yet a complete detached planning model. Plans carry match-generation and state-revision tokens; every delayed continuation checks its generation, turn, phase, and side before mutating, and each planned action is revalidated against live resources, ownership, targets, and slots. This favors ownership safety over background-frame responsiveness, so dense-board planning remains a performance boundary to measure before expanding the scorer. Do not add scene-tree access or engine-stream RNG draws to a scoring path. Re-run seeded balance baselines after the transition described in [ADR 0011](../../architecture/decisions/0011-tcg-match-randomness-and-prediction.md).

The named counterplay/conversion checks and seeded simulator runs in [verification](verification.md) establish bounded scenarios only. Full preview purity, feature-off historical equivalence, balance, and monotonic difficulty require dedicated evidence.

Rendered Instant play now yields between committed actions when its cooperative 2 ms budget has
expired. It resumes through the same generation/turn/side guards and does not reorder actions or
RNG draws. Headless retains synchronous defaults; atomic planning itself is still indivisible.
Opt-in `--measure-mini-games` samples are bounded and expose planning percentiles through
`RuntimeWorkMetrics.snapshot()`. See [ADR 0110](../../architecture/decisions/0110-bounded-mini-game-work.md).

## S25 environment/economy choices

Blight is held while its opponent-refresh tax is pending, and a single plan admits
at most one copy. After refresh consumes that debt, another copy can extend denial.
The caster's immediate SP gain is valued separately from poison. Weather is held
against Barrier or matching live weather; deferred damage receives no immediate
kill credit. Barrier value weighs opposing pressure against the caster's paused
friendly offense. These are heuristics, not certified optimal play. Storm stacks
no longer imply guaranteed self-lethal damage in target ranking, because the shock
can arc to a neighbour. All neighbour choices use the board RNG; previews and
cosmetic environment particles do not advance it.

## Line of sight and forward orders

Target scoring uses the board's ordinary legal-target query, including clear diagonal
rays to back Icons, DIRECT, Taunt and fixation. Efficient-trade scores add expected
same-column Momentum damage, including both dodge chances and a surviving formed
Recruit's cancellation. Preview queries do not roll future RNG.

Canonical Rachel's ATTACK action is a self-targeted Command. The AI values the current
friendly forward lanes and uses the normal admitted action. Stampede's score includes
ready friendly Beast strikes instead of the retired enemy stance-flip bonus. Current
lane values are heuristics: they do not project every earlier death, future proc or
new aura after a stance change. Healing an opposing creature subtracts value. A non-positive or unavailable Rachel
order is held; it cannot fall through into ordinary self-target scoring.
See [the combat contract](turns-and-combat.md) and [ADR 0203](../../architecture/decisions/0203-tcg-line-of-sight-and-orders.md).
