# Elements 1.327 engine and IconicElements gap audit

Current disposition: [CURRENT_SIGNOFF](CURRENT_SIGNOFF.md) consolidates resolved slices, accepted divergences, corrected event-order slices and remaining coverage. Historical baseline findings below are not all current failures.

Audit date: 2026-10-23. Baseline: repository commit `de8a8356cf97d5087d097f1593f72bbd5f708314` plus the preserved, validated Original Neurotoxin working change and existing documentation. The original artifact is SHA-256 `ed265382a655c0341d33c4995e31449c5f338e68474150424f1270659946298f`. No gameplay fixes are part of this audit.

The audit establishes a comprehensive **structural inventory** of the preserved client and a systematic card/ability coverage ledger. It does **not** establish complete behavioral parity or finish every cross-card interaction. Verified local rules, demonstrated gaps, intentional local policies and unresolved semantics are separated below. Remaining static work is identified as unfinished analysis, not misreported as an access denial or something only a runtime could answer.

The [focused static continuation](STATIC_CONTINUATION.md) resolves additional neutral-helper, human targeting, copy and recomputation paths. It corrects the earlier generalized Infect timing and adds three isolated probes. Its findings supplement the eleven-test baseline.

## Current implementation status

The [permanent regression implementation ledger](IMPLEMENTATION_1327.md) resolves G02, G03, G04, G07, the mapped G09 hit gate, established G10, G11/G12 and the mapped G31–G33 recipe paths. It adds G40 (Patience) with mirrored bytecode evidence. Remaining exceptions and historical-bug policies are explicit there. The expected/actual table below records the audited pre-fix baseline; it is not the current failure list.

## Deliverables and coverage denominator

- [Reconstruction guide](../ENGINE_RECONSTRUCTION.md) and [stable evidence convention](../ENGINE_EVIDENCE.md).
- [Rule paths and worked transitions](RULE_PATHS.md): setup, action transactions, ordered attacks, ability arithmetic, death and presentation boundaries.
- [All 2,038 action blocks](ACTION_COVERAGE.csv): portable locations, payload fingerprints and explicit coverage status, including unreviewed blocks.
- [Client dispatch inventory](DISPATCH_INVENTORY.md): all 68 named function definitions and all 109 root action blocks, plus responsibility and scope limits for sprite/button dispatch.
- [Card matrix](CARD_MATRIX.md): all 531 definition records in one of two mirrored definition timelines, accounting for all 478 current catalogue rows and all 53 unmatched frames.
- [Ability/passive matrix](ABILITY_MATRIX.md): 166 distinct nonempty definition/branch literals; current catalogue expressions and candidate test references. Literal aliases and dynamic dispatch mean this is not a count of independent gameplay abilities.
- [Isolated diagnostic fixtures and runner](../tests/audit_1327/README.md): no automatic integration into the normal test suite and no production-code edits.

The independent structural walker checked 145,944 action record boundaries and 4,087 If/Jump destinations across 1,749 frame blocks and 289 button blocks. It found no boundary discrepancy against the original decoder. The sole flagged clip-action placement has no handlers. This closes the missing-placement concern, but it does not prove AVM1 execution semantics or nested timeline order. The card definitions' extracted literal fields agree between both timelines; dynamic expressions and inherited state remain outside that comparison.

Among the 53 frames without a direct current-code match: 22 are empty definitions, 26 have literal alias candidates, four are empty-equipment sentinel candidates, and one is an unmapped `moo` creature. Aliases/reachability are not assumed. This is a defensible inventory denominator; no numeric claim of completed behavioral coverage is made.

## Findings with current implementation and tests

All original anchors below resolve through [ENGINE_EVIDENCE](../ENGINE_EVIDENCE.md). Current owners: [game.rs](../third_party/openetg/src/rs/src/game.rs), [skill.rs](../third_party/openetg/src/rs/src/skill.rs), [catalogue](../third_party/openetg/src/vanilla/cards.csv), [native tests](../native/tests/original.rs), [Flash-derived regressions](../native/tests/flash1327_poison.rs), [match adapter](../scripts/match.gd). Symbol names are preferred over fragile line numbers.

“Equivalent” below always means the stated slice, not the entire ability. “Confirmed gap” describes evidence disagreement, not permission to change it. Impact is gameplay consequence, not a severity score.

| ID / domain | Original expectation and evidence | Current actual / owner | Status, coverage and impact | Smallest next regression or decision |
| --- | --- | --- | --- | --- |
| G01 Neurotoxin | Repeated ordinary qualifying hits set condition1; two hits + one play gives poison3. N1/N3 | `Game::add_neuro` Original branch is idempotent | Equivalent tested slice after existing fix; both-seat Flash fixture passes. Ordinary poison and Open behavior preserved | Retain existing tests; no new correction |
| G02 Nymph definitions | Frames320/2320 cost9, A(5157852):215 and A(5302444):215 | Catalogue1320/3320 cost8, `get_card` returns8 | Confirmed literal/default-runtime gap; diagnostic fails for both variants. Changes affordability | Test at8/9 Gravity, then decide 1.327 versus later-version cost |
| G03 Full-hand deck-out | `drawcard` requests loss before slot search; A(96403):24206–24725; W2 | `drawcore` checks capacity first, empty deck + full hand leaves player alive | Confirmed helper gap; both seats fail diagnostic. Can postpone loss | Test ordinary turn plus explicit-draw spell, distinguish Bravery's skip behavior |
| G04 Neutral payment distribution | Q2 chooses an element uniformly and retries empty pools | `spendscramble` samples individual quanta by total weight | Confirmed algorithm gap, source comparison; no stochastic test needed for proof. With pools9/1, original next paid element is ~50/50 versus native90/10 under uniform RNG | Controlled RNG fixture for9/1 pools; decide intended distribution |
| G05 Neutral payment ceiling | Q2 stops after200 random attempts even if debt remains; then caller continues | Native admitted spending pays all requested units | Confirmed helper divergence; probable original underpayment bug. Sparse pool/high Dissipation absorption is sensitive | Decide not to copy bug by default; test sufficient total with adversarial RNG sequence |
| G06 Capped quanta feedback | Q1 cap75; Q2 dispatches requested +3 from74 | Native gain observations generally report actual delta1 | Confirmed helper/presentation difference, caller coverage partial | Keep numeric cap; explicitly choose feedback meaning and test capped gain |
| G07 Targeted self-Purify | Human selection adds neuro poison before cure: P=-2 → -1 → -3; HC/player target/cancel paths in RULE_PATHS | `useactive` resolves spell then neuro; cure clears flag, final -4 | Confirmed human-path gap; both human-controlled seat probes fail. AI original path may agree with current final result | Decide one symmetric remaster rule; do not silently change prior positive-poison fixture |
| G08 Cancellation | A(6410436):164–546 refunds payment, conditionally rolls back poison and restores card | `match.gd` submits only a fully targeted valid action; cancellation normally has nothing to undo | Architectural divergence with potential equivalent completed/cancelled outcomes; no general parity proof | Test cancel at negative poison, resource cap, full hand and end-turn selection |
| G09 Adrenaline | A1 attack1 sequence qualifies strikes1/4 for neuro/venom | `skill::throttle` permits strikes1/2 | Confirmed throttle difference; both-seat isolated Hit probes fail. Full strike/block integration still needed | Decision remains open; test first/last blocked and per-strike effects before shared-throttle change |
| G10 Flooding | A(6268825):9501–9672, mirrored A(6351383):9351–9522 kill vulnerable one-based positions>5 | `v_endturn` uses zero-based index>5 for established Flood, preserving six; initial7 preserves eight | Confirmed established-boundary gap; sixth-slot probes fail both seats. Existing six/eight test asserts current behavior | Decide five-safe behavior; trace initial placement/upkeep before changing grace policy |
| G11 Ice Bolt probability | HC:5616–5676 uses round(r+0.05D); at D2 candidate probability60% for uniform r | `v_icebolt` threshold7/20 =35% at same tier | Confirmed formula gap by raw/static comparison. No original runtime was used | Controlled random boundary tests at .4 and damage tiers; decide intended probability |
| G12 Ice Lance duration | HC:6329–6451 sets3; only Congeal sets4 | `v_icebolt` sets4 for upgraded source | Confirmed local duration gap; deterministic high-resource own-creature probes show4 on both seats versus3 | Base/upgraded creature/player-target durations; keep separate from probability correction |
| G13 High-damage Ice Bolt asymmetry | Own target accepts candidate>=1; opponent target B payload6330898:6052–6201 accepts==1 | Native uses a single threshold path | Confirmed original predicate contradiction, probable bug; intended behavior unresolved | At D16, test random input making candidate2; choose symmetric intended behavior |
| G14 Lethal creature poison | T2 then attack then late death gate | `v_attack` delays poison death until after attack | Equivalent tested ordinary slice; both seats pass | Add frozen, generator, Adrenaline and shield-reaction death cases before broader claim |
| G15 Phoenix + Aflatoxin | Init A(6259671):694–827 overwrites mode2 with1; D2 replaces with Cell | `die` installs Cell before Phoenix vacancy check | Equivalent tested base-Phoenix collision, both seats pass | Upgraded Phoenix, fake death, simultaneous replacement and readiness |
| G16 Creature vs weapon defenses | Separate original turn paths; creature zero/negative and shield reaction predicates differ | Native shares `v_attack` with kind-dependent branches | Unresolved full equivalence. Current successful ordinary block tests cover only selected paths | Matrix: creature/weapon/flying weapon × negative/zero/positive × shield |
| G17 Psionic / Gravity Pull | Original psionic resolves before ordinary hit, Gravity Pull zeroes face attack; Vampire redirect heal | `v_attack` has dedicated psionic/pull branches | Source-level broad agreement, detailed damage clamp/reflection timing unresolved | Overkill pull, negative attack, reflection, neuro copied to psion |
| G18 Turn/resource order | T1 creatures before p-slot turn scan; mark is p5; nested exceptions include Patience | `v_endturn` runs mark and permanent callbacks before creatures | Confirmed scheduling difference; gameplay equivalence unresolved without dependency cases | Ordered event trace with resource consumer/generator, shield upkeep and death |
| G19 Death observer order | D1 interleaves both sides' scavengers per slot, then bones, then permanent scan | `proc_data` invokes own event then whole owner side then foe, with creatures/permanents/shield/weapon | Confirmed traversal difference; individual outcome differences unresolved | Two sides' death-reactive effects with newly spawned tokens and vacancy ordering |
| G20 Terminal precedence | W1 requests root transitions at HP changes; separate check requests lose then win | `die(Player)` fixes first nonzero winner | Unresolved original scheduling/tie semantics. High impact | Original runtime trace of simultaneous HP loss, reflection, sacrifice and late heal |
| G21 Setup/shuffle | A(6463485):1665–2037 three full-range swap passes outside PvP | `Game::shuffle` uses native seeded RNG | Confirmed algorithm difference; deterministic architecture is intentional, exact historical distribution policy not decided | Distribution properties, opening fixture; no promise of same-seed replay |
| G22 Opening redraw | A(6467371):178–1116 one automatic replacement if seven costs all nonzero | `init_player` one-time paid-opening branch, existing repaired fixture | Broad contract agrees; exact ordered replacement/short decks unresolved | Known prearranged deck and both seats; existing card-conservation test is not full parity |
| G23 Mutation | HC:11175–11645 yields10% kill,50% Abomination,40% random | `v_mutation` same proportions, different RNG interval assignment | Distribution agreement only; candidate pool, readiness and exact RNG stream unresolved | Candidate-set comparison and ordered random inputs; avoid treating interval difference as probability bug |
| G24 Dynamic definitions / Cell | Golem and Integrity literals are overwritten by recipe; upgraded Cell attack0 | Current upgraded Cell attack1; Golem gaps separately below | Cell reachability unresolved; do not diagnose dynamic cards solely from literal rows | Establish upgraded Cell creation before a fix |
| G25 Catapult arithmetic | HC:11671–12147 rational/ceil formula | Native integer formula | Derived arithmetic agrees for H1–499 unfrozen/ordinary frozen; no interaction proof | Freeze>10, negative health, reflection, death-before-damage and poison transfer |
| G26 Target legality/visibility | Selection category and button exposure participate; effect buttons are not full validators | `canactive`, `can_target`, skill filters, backend validation and adapter | Unresolved full mapping. Current target/privacy tests validate native contract only | Exhaustive ability/target-class table, cloak/immaterial/own/foe/empty targets |
| G27 Passive/monitor state | Shared fields/idle clips drive Freedom, Nightfall, cloak, swarm, Hope | Native event/pure-skill recalculation | Unresolved cadence and stacking | Cross-turn/replacement status traces; prioritize dynamic buffs before death settlement |
| G28 Sound/particle boundaries | V1, Q2 and attack label selection distinguish poison/cure/heal/quanta/hit | Native Fx + observations → match adapter → battle view | Partial mapping; arithmetic parity does not imply trigger parity | Semantic event tests for repeated poison, zero hit, capped quanta and cure; replacement assets only |
| G29 Layout/results delay | No measured original/current performance comparison | Board fitting and result-tail wait are current inspection points | Unresolved presentation concern; no diagnosis or repair claimed | Profile responsive sizes and win-to-title critical path separately |
| G30 Server-dependent behavior | Preserved client sends/reads network/account/PvP data; archive PHP replacements are not authentic server code | Local progression, friendly LAN and offline policies | Intentional local policies where already documented; historical server rules unavailable | Preserve boundary; do not reconstruct economy/security from stubs |

| G31 Golem placement | Recipe initialization gives 1/4 for lone Integrity; A(6261394):2504–6035, mirrored A(6344110) | `v_integrity` stores a template, but Original Golem lacks `shardgolem` play hook; placed creature0/0 with no activation | Confirmed both-seat gap; two diagnostics fail for stats and ability | Isolated placement/recipe attachment, then recipe-specific tests; no fix in audit |
| G32 Integrity consumption | HS:13622–14315 consumes original Light shard and other matched shards | `v_integrity` uses Open `ShardList`; Original Light remains in hand | Confirmed both-seat consumption gap; third Integrity diagnostic fails | All twelve base/upgraded shards, no unrelated cards consumed |
| G33 Golem recipe | Original attack/health weights and ordered active overwrites in RULE_PATHS | Stored initial template4/1 rather than1/4; highest-count selector; Light selects mend but its activation-cost match is omitted | Confirmed static recipe differences; initial template observed both seats. Placement/consumption mask later symptoms | Separate weighted-stat, tie/threshold and target/heal fixtures after admission/placement correction |
| G34 Copy state | Both destination timelines preserve own-owner mythosis and omit opposing-owner mythosis after vacant-slot reset; A(6261394):1392–2079, A(6344110):1385–2073 | `cloneinst` preserves Aflatoxin for both origins | Same-owner probe passes; opposing-owner probe fails both seats. Confirmed local divergence, original intent unresolved | Decide cross-owner status semantics; test delayed source changes, transformations and readiness |

| G35 Positive neutral adjustment | Q2 shared tail changes no element 1–12 pool for positive element-zero adjustment | `spend(side,0,-3)` credits three random quanta | Confirmed helper difference; both-seat probe fails. Real cancellation reachability remains caller-specific | Audit legal neutral-cost callers; do not copy a likely lost-refund bug automatically |
| G36 Activation cancellation | Human activation prepays and consumes readiness; card-zero cancel does not undo it. Infect removes source and Accretion grows/removes before target completion | Adapter commits after target; `virusinfect`/`accretion` resolve inside the action | Confirmed transaction-order divergence; original AI Infect differs from human. No native cancel move | Decide intended cancellation behavior; source/death/resource trace around no valid targets |
| G37 Eclipse transition | Human initializer adds extra health to human creatures on Nightfall-to-Eclipse; other inspected branches do not | Native stat/event model is different; exact scenario not diagnosed here | Confirmed original contradiction, probable bug; current parity unresolved | One qualifying creature per side, transition then remove both sources; choose intended symmetric rule |
| G38 Death sound boundary | Death observers at sprite 2521 frame 514; sound at 518, return 527 | Native observations/presentation are separate | Verified original frame-local order; no measured wall-clock parity | Keep rule completion independent of replacement audio; trace interrupted effects |
| G39 Human target categories | All ten common selector categories mapped at A(6407028):333–3137 | `Tgt::full_check`, per-skill filters, adapter | Controller-local coverage complete, complete game legality still unresolved | Compare caller/category table to native tests including cloak, invulnerability, flying weapons and no valid targets |

## Diagnostic evidence

The isolated eleven-test audit suite compiled and ran offline against a copy of the current validated tree and exact existing lockfile. It produced **two passes and nine expected parity assertion failures**, with no infrastructure failure:

| Probe | Observed current result | Original slice expectation | Outcome |
| --- | --- | --- | --- |
| Nymph costs, both variants | [8,8] | [9,9] | Gap reproduced |
| Full-hand empty-deck draw, both seats | [alive,alive] | loss requests | Gap reproduced |
| Negative-poison human self-Purify, both seats | [-4,-4] | [-3,-3] | Gap reproduced |
| Adrenaline isolated Hit throttle, both seats | [1,1,0,0] each | [1,0,0,1] each | Gap reproduced; not full attack integration |
| Established Flood, sixth creature, both seats | survives | removed | Gap reproduced |
| Upgraded Ice Bolt on own creature, both seats | frozen4 | frozen3 | Gap reproduced |
| Integrity alone / with Light, both seats | placed0/0 in both cases; stored4/1 | 1/4 or3/6 | Gap reproduced |
| Integrity + Light activation, both seats | no activation | creature Heal5 | Gap reproduced |
| Integrity + Light consumption, both seats | Light remains | Light consumed | Gap reproduced |
| Aflatoxin/Phoenix collision, both seats | base Cell | base Cell | Pass, scoped equivalence |
| Lethal-poison ordinary attacker, both seats | attacks then dies | attacks before death branch | Pass, scoped equivalence |

The existing validated Neurotoxin batch's 92 native tests and 130 deterministic observer-neutral duels remain prior evidence, not 1.327 parity coverage. Strict Clippy's previously reproduced backend warnings remain outside this audit. No original runtime, Godot/device/LAN execution or new dependency fetch was performed here.

## Remaining work and approvals

No action was denied, pending or uncertain. Static files and existing native test tooling were accessible. The missing evidence falls into two distinct categories:

1. **Accessible static analysis still unfinished:** full copy persistence and caller coverage around the now-mapped Golem recipe; remaining permanent activation and AI/PvP admission paths beyond the now-mapped common human controller; dynamic candidate lists and legacy aliases; all idle/monitor recomputation; every sound/effect caller and placement relation. The inventories give explicit owners and evidence starting points. This needs more analysis, not a broad tooling installation or a claim that all static work is exhausted.
2. **Runtime-sensitive semantics not established by this decoder:** action/frame interleaving, synchronous versus queued clip initialization, competing root jumps, multiple death callbacks and terminal settlement. The independent structural check cannot settle these merely by matching byte boundaries.

The smallest proposed runtime approval is a tightly scoped original 1.327 trace using an already available player, after verifying which existing executable can run it: offline, separate disposable state, no account connection, no asset publication, and only death/replacement/terminal and target-cancellation scenarios. This audit does not authorize that execution. If no existing player can supply useful tracing, report the exact missing executable/instrumentation before requesting an installation; do not request a broad Flash development environment preemptively.

Before any gameplay fix, select intended behavior for human/AI asymmetric Purify, Adrenaline, neutral-spend underpayment, high-damage Ice Bolt and terminal collisions. Straightforward version-specific candidates such as Nymph cost, established Flood boundary and Ice Lance duration still require explicit fix scope and tests. Do not wholesale revert mixed vendor patches or merge unrelated UI/audio work into a rules batch.

## Validation and prioritized continuation

The durable opt-in runner was executed from its installed repository location using the existing toolchain and offline cache. It compiled the private copy and reproduced the eleven-test result: two passes, nine named assertion failures, exit 101. The existing four Flash-derived Neurotoxin tests also passed in the private copy. These are test failures with working infrastructure, not blocked execution.

Vendor verification passed: 37 pinned files and 28 reviewed patches at the recorded upstream revision. SHA-256 comparisons preserved all 271 baseline source/test/provenance files captured before this audit, including the validated Neurotoxin source, patch, tests and Cargo.lock. Documentation links, whitespace and absence of private absolute evidence paths were checked. No additional production gameplay changes were made; prior gameplay changes remain visible in the working tree. New diagnostic code is opt-in under `tests/audit_1327`, outside Cargo's normal test discovery.

The smallest subsequent gameplay batch should isolate Integrity admission/placement from its recipe: first reproduce consumption and template application with all twelve shard identities, then test original weights, ordered thresholds and creature-heal targeting. This is a proposal, not authorization to implement it. A separate small batch can address straightforward version-specific Nymph cost and established Flood boundary after review. Keep Adrenaline, Purify human/AI timing, original underpayment and Ice Bolt asymmetry as explicit decisions.

The highest remaining audit risks are terminal/death scheduling, all target-admission paths (not merely effect branches), copy/reset persistence, dynamic buff recomputation and presentation interruption. Static follow-up can still reduce these uncertainties. Runtime approval is needed only for actual original execution, not for continuing accessible static analysis. Authentic historical server behavior remains unavailable from this archive.

## Continuation validation

Three additional opt-in diagnostics compiled with no warnings using existing offline dependencies: one scoped pass and two assertion failures. The original eleven-test fixture and runner were preserved byte-for-byte. See STATIC_CONTINUATION for exact scopes: opposing-owner Aflatoxin copying and positive-neutral helper gains are the two reproduced differences. No original-runtime result is claimed. The continuation runner is separate, so the original evidence remains reproducible unchanged.

## Three-uncertainty static follow-up

See [UNCERTAINTY_RESOLUTION](UNCERTAINTY_RESOLUTION.md) for current evidence and
scope. G10's initial-eight grace is now a scoped gap for a completed, still-active
Flood placement: both original predicates use position greater than five without
an age check. Same-tick placement/removal/upkeep remains a scheduling question.
The six-Aether recipe's `immortal` spelling does not match inspected
`immortality` dispatch; the human paid/no-target path is a probable client defect,
while current Quint is a retained repair candidate, not proven literal parity.
Death replacement occupancy and Boneyard vacancy admission resolve one local
ordering edge. Nested initialization visibility and final win/loss precedence
still require runtime scheduling evidence. No implementation change was made.

## Current resolution of the initial Flooding gap

G10 completed-placement initial grace is now resolved by the catalogue five-slot boundary and permanent both-seat regression. The six-Aether spelling defect is an approved intentional repair, not strict parity. See [implementation status](IMPLEMENTATION_1327.md#approved-flooding-boundary-and-golem-repair). Earlier tables record pre-fix observations. Same-tick Flood changes, nested initialization and competing terminal requests remain unresolved; see the [unexecuted trace plan](OFFLINE_OBSERVATION_PLAN.md).

## Offline observation boundary

The [Ruffle startup observation](RUFFLE_STARTUP_OBSERVATION.md) reached a repeatable login boundary with explicitly injected archived deck variables, but did not establish an offline duel. No requested battle-ordering case ran. Same-tick Flood timing, replacement initialization visibility, nested death callbacks and simultaneous terminal precedence retain their unresolved status. The missing validated login-to-duel fixture is unfinished setup work, not a reason to infer rules from forced frame jumps or enable external networking.


## Validated offline duel and bounded combat observations

[RUFFLE_COMBAT_OBSERVATION](RUFFLE_COMBAT_OBSERVATION.md) supersedes the earlier missing-duel prerequisite. A synthetic offline profile passed the original login-response, AI2 selection and duel initialization; 22 controlled probes then covered mirrored Flooding phase requests, Phoenix/Aflatoxin replacement visibility, ordered double deaths with Boneyard/Scavenger, and separate HP-helper versus monitor-only terminal paths. Flooding deaths preceded failed-upkeep removal in the tested phase; replacement slots were reserved before their new fields initialized; a both-zero monitor scan executed loss then win/settlement handlers on the pinned Ruffle build. These are scoped emulator observations, not Adobe scheduling proof, complete nested-event coverage or permission to copy conflicting terminal behavior. Exact setup, instrumentation limitations, hashes, offsets, remaining cases and proposed regressions are recorded in the report. Gameplay and the previously validated automated baseline remain unchanged.


## Final targeted observation: scoped results and policy still open

[RUFFLE_TARGETED_FINAL](RUFFLE_TARGETED_FINAL.md) records 26 further isolated runs using the validated fixture. Competing Flooding remains active when another source survives; one Water sustains only the first of two same-side sources. Original Scavenger card probes confirm that an earlier poison death can rescue a later Scavenger before its own poison turn; no authored damaging observer reentry was established. Nightfall removal invokes original Voodoo damage from positive HP: the tested board ordering changes win-only execution into loss-then-win execution, with repeated results and nonlethal controls. These are Ruffle observations with explicit fixture boundaries, not Adobe proof or a selected remaster policy. The report presents first-lethal, effect-completion/draw, explicit tie-break and compatibility options without implementing any. Gameplay and the prior automated baseline remain unchanged.
