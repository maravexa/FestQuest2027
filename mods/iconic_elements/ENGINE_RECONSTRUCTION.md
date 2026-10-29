# Elements 1.327 reconstruction specification

This is an evidence-based reconstruction guide for IconicElements. It records independently summarized behavior from static inspection of one original Flash artifact, alongside the current implementation and remaining questions. It is **not a complete engine specification or a claim of full parity**. Original rules are the fidelity target; original bugs, timeline architecture and copyrighted presentation assets are not automatically requirements.

The comprehensive structural inventory and gap audit are in [ENGINE_GAP_AUDIT](audit/ENGINE_GAP_AUDIT.md). Detailed setup, action transactions, attack ordering, ability families and Golem recipes are in [RULE_PATHS](audit/RULE_PATHS.md); those expanded sections supersede the earlier coverage limits where explicitly stated. The audit remains incomplete at the behavioral-interaction level.

Read this with [the evidence ledger](ENGINE_EVIDENCE.md), [current source contracts](RESEARCH.md), [native integration](native/README.md) and [vendor provenance](third_party/openetg/README.md). Evidence identifiers below resolve to artifact hashes and stable byte locations in the ledger. These documents contain no original assets or recovered source.

## Status vocabulary and authority

- **Verified slice**: inspected original control flow supports the stated behavior, within the named entry path. It does not imply every caller or alternate path was covered.
- **Derived**: a worked consequence of verified arithmetic under stated assumptions; not an observed original runtime trace.
- **Intentional divergence**: a documented local policy or architecture choice. This label requires a decision, not merely a discrepancy.
- **Unresolved**: insufficient path coverage or an outstanding intended-rule decision. Keep diagnostic expectations separate from shipping requirements.
- **Confirmed mismatch**: an independently supported original behavior disagreed with a reproducible implementation fixture.

The original 1.327 artifact establishes version-specific evidence. OpenETG and IconicElements establish comparison behavior only. Wiki evidence may concern other versions. A user-reported symptom corroborates a problem, not a particular historical rule. Current executable code remains authoritative for what this build actually does.

## State and card model

A reconstruction should keep numeric simulation state separate from labels, animation state and display caches. The original often stores numbers under dynamically constructed names, then copies formatted values into visible variables. Those names are an implementation detail, not a required data model. [S1, P1, Q1]

| Concept | Minimum semantic state | Verified scope and limits |
| --- | --- | --- |
| Player | HP, maximum HP, signed poison, Neurotoxin condition, sacrifice state, sanctuary, elemental resources | Mirrored arithmetic helpers inspected. Not a complete player-status inventory. |
| Hand/deck | Ordered card identities, occupied hand slots, deck count | Hand compaction visits positions through 8; ordinary draw paths check deck exhaustion and hand capacity. Setup/shuffle/one-time redraw are expanded in RULE_PATHS; special draw callers remain partial. [S1, W2] |
| Creature | Card/previous-card identity, occupancy, existence, base/current attack and health, poison, frozen/delay/readiness, Adrenaline counter, resurrection state | Original names include `card`, `prevcard`, `ctrl`, `iexist`, `atk`, `atknow`, `def`, `defnow`, `adrush`, `resurrect`. Occupancy and pending death are distinct. [T1, T2, D1, D2] |
| Permanent/equipment | Identity, stack/occupancy count, ability/status state, ordered position | Root scans 19 `p` positions; inspected player handler uses `p4` for shield and `p10` for weapon. Do not translate this into 19 ordinary permanent slots. Current engine exposes 16 permanents plus separate equipment/mark concepts. [L1, T1] |
| Card definition | Identity, category, cost amount/element, skill and printed stats | The card matrix inventories 531 original definition frames and matches all 478 current rows by identity. Literal fields agree between two original timelines. Dynamic initialization, aliases and every ability interaction are not established by this match. |
| Resolution context | Acting side, current slot, pending target/action, continuation, RNG state | Required to explain original branching. Preserve semantic order without reproducing AVM1 clips or UI locks. |

Do not collapse replacement into deletion followed by a globally ordered callback until the death-entry paths are resolved. Do not use visible poison text as a signed numeric source. [P1, D2]

## Legal actions, targets and costs

**Verified slice, player hand button:** play requires `silence`, `lockskill`, `fastlock` and `glasslock` all zero, then sufficient `retq(costelement) - cost`. The accepted path sets a fast lock and schedules an unlocker. This describes the inspected UI handler, not a complete pure legality predicate. Human target-selection payment and cancellation are expanded in RULE_PATHS; all activation/AI guards and button visibility remain partially mapped. [L1]

For pillar/shard categories, that handler first searches the 19 positions for matching card identity and increments its count; otherwise it searches for a free position. It spends through `qadjust` on successful placement. Ordinary permanent placement uses a free position; shield and weapon placement select dedicated positions. Do not generalize pillar stacking to every permanent. Outer continuation and failed-placement consequences still need tracing. [L1]

Purify has recovered player, opponent and creature target branches. This proves behavior once those branches are reached, not that every visible object is a legal target. Native target filters and wrapper validation remain the current legality implementation. [C1]

## Quanta and randomness

**Verified helpers:** elemental indices 1–12 represent separately stored resources; `retq(0)` sums them. `addq`/`adjq` cap the resulting value at 75, with no lower clamp in these helpers. They are guarded by sanctuary being zero or the context belonging to that side (`who == player`, mirrored `cpu`). This is a caller-sensitive gate, not a universal description of Sanctuary. [Q1]

For an admitted colored adjustment, the helper adds the signed amount and dispatches a visual value to the corresponding quanta effect. Positive values receive a plus prefix. A requested gain can therefore differ from the actual capped numeric delta: with Q=74 and adjustment +3, numeric Q becomes 75 while the dispatched value is +3. **Derived**, helper-local; whether the visible clip transforms that value is unresolved. [Q1, Q2]

For neutral spending (negative adjustment, element 0), independently summarized control flow is:

```text
require a nonzero adjustment and the side/context sanctuary gate
remaining units = -adjustment; attempts = 0
while units still needed and attempts < 200:
    choose element floor(rand() * 12) + 1
    if that element has positive quanta:
        subtract one; record that element's spent amount
        count one paid unit
    attempts += 1
for each element with recorded spending:
    dispatch its signed quanta effect value
continue through the shared adjustment/effect tail
```

This is repeated uniform element selection with rejected empty pools, not weighted selection from all individual quanta. The 200-attempt ceiling is present even when an outer affordability check succeeds. The continuation resolves the shared tail: it writes only element-zero storage/effect state, while availability sums elements 1–12. Positive neutral adjustments therefore do not restore those pools. Caller reachability and original refund intent remain separate questions. Whether to retain an apparent underpayment edge is a future fidelity decision. [Q2]

**Verified RNG helper:** outside PvP, `rand` uses `Math.random`. In the PvP branch it converts a four-character seed substring to a number divided by 10,000, advances the starting index by one and wraps after index 196. `newseed` builds decimal digits with `floor(Math.random()*10)` for loop indices 0 through 200. These overlapping windows do not establish the full network seed protocol or every random call site. Modern deterministic RNG is a local implementation choice; exact historical RNG-sequence parity is unverified. [R1]

## Turn phases and attacks

The supported normal root scheduling skeleton is below. **Verified root edges, incomplete nested execution:** [T1]

```text
resolve defending player's poison/healing maintenance
perform the inspected pre-creature work, including Patience scan
scan acting creature positions 1..23 in order:
    for occupied positions, dispatch the creature turn timeline
    repeat the same position while the Adrenaline continuation requires it
scan acting permanent/equipment positions 1..19 in order:
    dispatch occupied positions' turn timelines
continue into subsequent root phases
```

The player maintenance path also calls `sync`. The two sides use different `gotoAndStop`/`gotoAndPlay` dispatch instructions. These differences and nested timelines prevent treating the skeleton as a complete synchronous event queue. The mark is position 5 in the later permanent scan; weapon position 10 has a separate turn path. All nested resource generation, network waits and draw variants are not completely ordered. Patience already occurs before the creature loop, so “all permanent effects follow creatures” is false.

At the inspected mirrored creature-turn prefix, current health becomes `min(maximum health, current health - poison)` before later attack computation. Negative poison heals up to maximum. Repeated turn entries can revisit this prefix. The ordinary attack proceeds before the late death gate; a both-seat native diagnostic agrees. Generator, frozen and nested-death cases still require tracing. [T2]

In the ordinary shield-resolved player-hit branch, shield handling precedes player HP adjustment. A resolved attack value of zero skips hit abilities. Fog/dusk dodge, bones and covered dissipation paths can zero that value. The condition is **nonzero**, not explicitly positive. RULE_PATHS expands negative attack, psionic and Gravity Pull routing; complete cross-defense equivalence remains unresolved. Do not extend this predicate to all damage. [N2]

### Poison, Neurotoxin and Purify

Signed ordinary poison accumulates through addition; replacement helpers set it directly. A qualifying Neurotoxin hit sets the condition to one, adds one ordinary poison, and dispatches the poison effect. Repeated qualifying hits do not increase the Neurotoxin condition's strength. [P1, N1]

The inspected player card button and opponent play frame each test condition equality to one and add one poison. There is no direct HP loss in these consequence slices. This does not prove every cancelled action, copied skill or field activation has the same consequence. Player versus AI intermediate ordering around target resolution differs. [N3]

Purify applies `P = min(P, 0) - 2`. Player targets also clear Neurotoxin and sacrifice and dispatch cure; creature targets clear mythosis and use the same poison arithmetic. This is not evidence that every status should be cleared. [C1]

Worked examples:

| Initial state/action | Supported result | Boundary |
| --- | --- | --- |
| P=0; two qualifying non-Adrenaline Neurotoxin hits; one ordinary legal card play | P: 0 → 1 → 2 → 3; Neurotoxin remains enabled | Both-seat regression; normal attack HP damage is separate. |
| Fully blocked/dodged ordinary hit | No new poison or Neurotoxin from that hit | Ordinary shield path only. |
| Purify at P=5 / 0 / -2 | P=-2 / -2 / -4 | Player condition/reset behavior differs from creature statuses. |
| Positive-poison self-Purify, then ordinary legal card play | P=-2, Neurotoxin off; no later Neurotoxin play increment | Does not settle negative-poison self-Purify intermediate ordering across callers. |

### Adrenaline decision remains open

The original updates its counter before the inspected on-hit test, which admits `adrush <= 1`. With uninterrupted attack 1 and initial counter 0, the derived post-update sequence is 1, 2, 3, 0: first and last strikes qualify. Current native throttling admits the first two. Equal total poison can conceal a different temporal result, especially when particular strikes are blocked. This is an **unresolved fidelity decision**, not an approved intentional divergence or an implemented correction. [A1]

## Death, replacement and terminal settlement

Within the original `deathtrigger(previous card)` helper, the inspected order is: [D1]

1. Creature slots 1–23, player then opponent scavenger at each slot, each incrementing base/current attack and health.
2. Opponent then player bones shield, adding two charges.
3. Permanent slots 1–19, processing boneyard and collecting soul-catch gains on both sides.
4. Apply accumulated soul quanta.

Boneyard excludes previous identities 206/2206; a destination requires `ctrl=0`, `def=0`, `iexist!=1`. These guards matter when a clip is empty but still resolving death. The helper's local order is verified; its ordering relative to every death source is not.

The inspected death-animation frame clears existence, handles Phoenix/Aflatoxin replacement scheduling, resets resurrection and calls the helper using previous identity. Replacement assignments precede that helper call, but queued initialization can interleave. Fake death and unholy shield also call the helper directly. The base Phoenix/Aflatoxin collision is now established: initialization lets Aflatoxin overwrite Phoenix replacement, producing a Cell; the native both-seat diagnostic agrees. Simultaneous deaths, upgraded/fake-death variants, replacement readiness and death-versus-win timing remain unresolved. [D2]

**New terminal constraint:** mirrored HP-add helpers invert the adjustment when sacrifice is positive. If resulting numeric HP is nonpositive they directly request the root lose/win timeline, then set the visible HP value to zero. They do not wait for a general end-of-turn settlement function. A separate root action checks player HP then opponent HP and can request both transitions sequentially. This is not sufficient to establish tie precedence: timeline jump semantics and pending callbacks must be resolved first. [W1]

Inspected ordinary draw paths check empty deck before the hand-capacity branch: player exhaustion requests lose, opponent exhaustion requests win. Therefore full-hand immunity to deck-out would contradict these local paths. All extra-draw, no-turn and special-card callers remain outside this finding. [W2]

A remaster may implement explicit ordered events and settlement boundaries. The boundary must be chosen from complete behavior evidence or recorded as an intentional decision; do not assume Flash animation completion is either always required or always irrelevant.

## Audiovisual semantics and presentation boundaries

Original effect calls are evidence of semantic intent, not permission to distribute original assets. Neurotoxin dispatches poison after the state changes; inspected infection changes creature poison and dispatches poisonfx. Purify dispatches cure. Embedded StartSound records associate sound 38 with poison effects and 200 with cure; heal uses 37 and an avatar variant 2699. These are artifact-local IDs, not filenames for new public assets. [V1]

Quanta helpers dispatch signed values per element, including separate spent-element values for neutral spending. This recovers a useful event boundary for resource feedback, but not the particle trajectory, emitter count, timing or complete sound mapping. Direct `addq` callers can bypass `qadjust` presentation; audit callers before claiming all changes animate. [Q2]

Current [`match.gd`](scripts/match.gd) adapts native observations; [`battle_view.gd`](scripts/battle_view.gd) owns presentation and quanta feedback. The existing damage and generic status effects are comparison behavior. A missing poison sound can be an observer/event mapping issue even when the arithmetic is correct. Future presentation work should specify trigger, target, signed value and causal action separately from the chosen replacement sound/art.

Responsive UI and win-to-title lag remain unmeasured presentation concerns. Current board fitting and result-tail waits are inspection/profiling points, not proven causes or original rules. No UI, audio or timing changes are included in this mapping batch.

## Implementation comparison and regression contract

| Original evidence | Current owner / checked behavior | Interpretation |
| --- | --- | --- |
| N1/N3 repeated hits | [`Game::add_neuro`](third_party/openetg/src/rs/src/game.rs), [Flash-derived fixtures](native/tests/flash1327_poison.rs) | Confirmed mismatch corrected only for Original: idempotent condition, ordinary poison still accumulates. Open behavior retained. |
| N2 blocked hits; C1 Purify | Same fixtures; [`skill.rs`](third_party/openetg/src/rs/src/skill.rs) | Both-seat checks passed; no additional correction needed in those exercised paths. Guaranteed `evade(100)` tests gating, not original dodge probability or RNG equivalence. |
| A1 strike timing | Native Adrenaline throttle in `skill.rs` and attack loop in `game.rs` | Unresolved decision; unchanged. |
| T1 phase skeleton | `v_endturn` / `v_attack` in `game.rs` | Native schedules mark, poison, begin-attack and permanent callbacks differently. This is a comparison lead, not proof every resulting behavior differs. |
| D1/D2/W1 | Native death/replacement and winner handling | Global equivalence unverified; no refactor authorized. |
| Q1/Q2/R1 | Native spending/RNG, backend observations, Godot adapters | Resource cap alone is insufficient to establish payment, RNG-consumption or visual parity. |

The four independently sourced tests cover repeated hits plus play, block/deterministic dodge, player/creature Purify arithmetic and resets, and Open compatibility. A pre-fix isolated build produced poison 4 rather than expected 3 after the repeated-hit case; the other three fixtures passed. The prepared fix makes all four pass. These tests exercise a deliberately small subset, not every original caller.

The completed implementation validation recorded 92 native tests and 130 deterministic observer-neutral duels across 65 accepted decks, plus type checks and vendor verification. Missing Akebono code 3042 remains an explicit catalogue rejection. Strict Clippy fails on pre-existing `backend.rs` warnings (collapsible conditions and items after test module), reproduced on the pre-fix comparison. No original runtime or Godot/device validation is implied. Re-run applicable checks when implementation changes; the documentation-only batch checks links, evidence references, preservation and provenance.

## Decisions and next verification

Intentional local adaptations are recorded in [RESEARCH](RESEARCH.md) and linked ADRs: native deterministic simulation, replacement presentation, local economy/account policy and friendly LAN. They are not evidence of historical mechanics. The confirmed Neurotoxin mismatch is corrected; Adrenaline is still a decision. Neutral-spend attempt exhaustion, phase-order differences and terminal ordering are **unresolved**, not yet classified as bugs to copy or fix.

The current prioritized continuation is maintained in [the gap audit](audit/ENGINE_GAP_AUDIT.md#validation-and-prioritized-continuation). Several earlier open questions now have local evidence and diagnostics; consult that ledger before repeating analysis or changing a rule.

For each added finding, record its artifact/hash and offsets, caller/path coverage, both-seat status, independent worked example, current code/test owner, and decision label. Never promote “not yet contradicted” into verified parity.

## Deep-audit continuation and implementation boundary

Use [the gap ledger](audit/ENGINE_GAP_AUDIT.md) for expected-versus-actual behavior, impact and proposed regressions; [the dispatch inventory](audit/DISPATCH_INVENTORY.md), [card matrix](audit/CARD_MATRIX.md) and [ability matrix](audit/ABILITY_MATRIX.md) provide explicit inventory denominators. The matrices are coverage tools, not parity certificates. The isolated [audit diagnostics](tests/audit_1327/README.md) reproduce nine failing expectations across eleven tests without changing production source.

The human negative-poison self-Purify path is a notable refinement of the arithmetic table above: selection first adds Neurotoxin poison, so initial -2 becomes -1 and then -3 after cure. Applying Purify's helper directly still gives -4. Current atomic spell resolution gives -4, and historical AI timing may also differ from the human path. Choose a symmetric intended remaster rule before changing code.

Integrity also needs separate admission, placement and recipe tests. Its original ordered thresholds and attack/health weights are documented in RULE_PATHS. Current Original rules leave a Light shard unconsumed and place a 0/0 Golem without an activation; stored recipe weights and skill selection also differ. None of these findings authorizes a gameplay correction in this audit.

## Focused static continuation

[STATIC_CONTINUATION](audit/STATIC_CONTINUATION.md) adds the complete ten-category common human target controller, activation/cancellation order, both-side copy-field transitions, neutral adjustment tail, monitor frame ownership and death-to-sound sequence. It distinguishes same-owner from opposing-owner Aflatoxin copying and identifies an asymmetric original Eclipse health transition. These are evidence and decisions, not approved gameplay fixes. Three new isolated native probes produce one scoped pass and two reproduced differences; the prior eleven probes and validated Neurotoxin work remain unchanged.

Human Infect source removal precedes target completion; the earlier after-success description applied only to the AI helper. Original cancellation of an activation does not use the hand-card refund branch. Keep these path distinctions when specifying a symmetric remaster transaction model.

## Implemented behavioral regression batch

[IMPLEMENTATION_1327](audit/IMPLEMENTATION_1327.md) is the current resolution ledger for the corrected Nymph, draw, neutral-spending distribution, self-Purify, poison/Neurotoxin Adrenaline, established Flooding, Ice Bolt, Integrity and Patience slices. It links permanent tests, identifies retained historical-bug safeguards and corrects the prior Adrenaline fixture and Integrity Light-cost audit descriptions. Earlier gap observations are baseline evidence, not a claim that those same failures persist after this implementation.

Patience evidence: A(96403):20972–21765 and mirrored 21766–22560 give +2/+2 ordinarily and +5/+5 for Water at one-based position greater than five while Flooding is active. The source hash and address convention above apply.

## Targeted uncertainty follow-up

[UNCERTAINTY_RESOLUTION](audit/UNCERTAINTY_RESOLUTION.md) supersedes the broad
unresolved labels for three inspected slices. Six-Aether assigns `immortal` while
the inspected activation/target branches recognize `immortality`: the human
path supports a paid unmatched activation, a probable historical defect requiring
an explicit repair policy. Completed Flood placement activates the same five-slot
predicate used later; no separate eight-slot grace appears in the inspected
original paths. Replacement occupancy is reserved before death observers, so
Boneyard cannot take that occupied slot while initialization is pending.

The new ledger provides raw offsets, mirrored-path limits, monitor placement and
terminal-removal tags, proposed regression cases and a minimal offline observation
plan. Cross-clip initialization visibility, transient Flood removal/upkeep timing
and simultaneous-lethal precedence remain unresolved. That static pass left gameplay unchanged;
its automated baseline was not proof of these original rules.

## Approved policy and boundary update

[Implementation status](audit/IMPLEMENTATION_1327.md#approved-flooding-boundary-and-golem-repair) now records five safe Original slots after completed Flood placement, without a separate initial grace. The working six-Aether activation is intentionally retained as a remaster repair of the probable spelling defect. Evidence remains the exact mirrored offsets in [UNCERTAINTY_RESOLUTION](audit/UNCERTAINTY_RESOLUTION.md), under the primary artifact hash above. New permanent both-seat regressions test these distinct statuses. No scheduling conclusion has been added. The [offline trace proposal](audit/OFFLINE_OBSERVATION_PLAN.md) remains unexecuted and awaits runtime inventory and execution approval.

## Offline Ruffle startup observation

[RUFFLE_STARTUP_OBSERVATION](audit/RUFFLE_STARTUP_OBSERVATION.md) records four bounded offline runs of the preserved client or private instrumented copies under pinned Ruffle. The unchanged client could not fetch deck variables; an explicitly injected archived-data fixture reproducibly reached the login entry. No validated duel state was established, so Flooding, nested death/Boneyard and simultaneous-lethal scheduling remain unobserved. The report preserves exact hashes, original offsets, inserted-prefix accounting, ordered startup evidence, repeatability and the missing login-to-duel fixture work. This is emulator startup evidence, not original Adobe scheduling or authorization for gameplay changes.


## Validated offline duel and bounded combat observations

[RUFFLE_COMBAT_OBSERVATION](audit/RUFFLE_COMBAT_OBSERVATION.md) supersedes the earlier missing-duel prerequisite. A synthetic offline profile passed the original login-response, AI2 selection and duel initialization; 22 controlled probes then covered mirrored Flooding phase requests, Phoenix/Aflatoxin replacement visibility, ordered double deaths with Boneyard/Scavenger, and separate HP-helper versus monitor-only terminal paths. Flooding deaths preceded failed-upkeep removal in the tested phase; replacement slots were reserved before their new fields initialized; a both-zero monitor scan executed loss then win/settlement handlers on the pinned Ruffle build. These are scoped emulator observations, not Adobe scheduling proof, complete nested-event coverage or permission to copy conflicting terminal behavior. Exact setup, instrumentation limitations, hashes, offsets, remaining cases and proposed regressions are recorded in the report. Gameplay and the previously validated automated baseline remain unchanged.


## Final targeted observation: scoped results and policy still open

[RUFFLE_TARGETED_FINAL](audit/RUFFLE_TARGETED_FINAL.md) records 26 further isolated runs using the validated fixture. Competing Flooding remains active when another source survives; one Water sustains only the first of two same-side sources. Original Scavenger card probes confirm that an earlier poison death can rescue a later Scavenger before its own poison turn; no authored damaging observer reentry was established. Nightfall removal invokes original Voodoo damage from positive HP: the tested board ordering changes win-only execution into loss-then-win execution, with repeated results and nonlethal controls. These are Ruffle observations with explicit fixture boundaries, not Adobe proof or a selected remaster policy. The report presents first-lethal, effect-completion/draw, explicit tie-break and compatibility options without implementing any. Gameplay and the prior automated baseline remain unchanged.


## Accepted terminal policy: retain the first winner

The user selected **retain current first-winner behavior** on 2026-10-23. [ADR 0111](../../docs/architecture/decisions/0111-iconic-elements-first-winner.md) records this intentional remaster policy, superseding earlier statements that the choice is open. Later damage/healing or another lethal result cannot replace the committed winner. Existing committed effects may continue; this is not a new immediate-cancellation rule. Do not add full-chain draw semantics or reproduce original/Ruffle loss-then-win double settlement. Existing sticky-winner and overkill tests support the stated limits; exactly-once rewards are not established by them. No gameplay or tests changed when recording this decision.


## Reward settlement verification

[REWARD_SETTLEMENT](audit/REWARD_SETTLEMENT.md) records first-winner receipt replay, duplicate presentation, cancelled callback/re-entry protection and five fresh-process journal recovery boundaries. The receipt and currency identity prevent repeated grants; the existing journal coordinates progression and achievements. The verified guarantee begins at a committed reward journal. A pre-journal crash cannot reconstruct an unsaved match outcome; no persistent-match schema or economy policy was added. Native committed-effect behavior remains unchanged.

## Current event-order sign-off

See [CURRENT_SIGNOFF](audit/CURRENT_SIGNOFF.md) for source-to-test mappings, corrected Flooding/Nightfall expectations, accepted first-winner policy and precise remaining coverage. Earlier validation reports are historical; the subsequent approved narrow event-order correction is recorded there.

## Broader aura/death-order audit

[AURA_DEATH_MATRIX](audit/AURA_DEATH_MATRIX.md) records initialization, overlapping auras, downgrade/withdrawal, lethal occupancy, observer order and replacement composition, with stable original offsets and permanent test references. It distinguishes three newly exposed gaps from the Eclipse installation defect and unresolved cross-clip casualty scheduling. This pass changes tests/documentation only; the accepted first-winner policy remains intact.

## Observed aura-withdrawal casualty boundary

[RUFFLE_AURA_WITHDRAWAL](audit/RUFFLE_AURA_WITHDRAWAL.md) records 18 isolated runs: lethal aura casualties clear before death observers, preventing rescue of a later one-health Scavenger. Surviving controls receive growth afterward. Pending death slots remain reserved; observed clip callback order differs from the monitor scan. This is pinned Ruffle evidence, not Adobe proof. No gameplay change or new engine test result is implied.

## Implemented aura casualty boundary

[AURA_DEATH_IMPLEMENTATION](audit/AURA_DEATH_IMPLEMENTATION.md) maps the original monitor/death-helper evidence and 18 Ruffle runs to two-stage casualty clearing, pending-slot reservations, explicit death dispatch and corrected observer traversal. It documents the placement-depth inference separately from observed behavior and retains first-winner completion. The Eclipse installation defect and broader interactions remain unresolved.

The [private audiovisual milestone](audit/AUDIOVISUAL_MAPPING.md) adds semantic
application notifications and opt-in external audio while retaining public
replacement sounds. Original associations and remaster timing choices are
explicitly separated; exhaustive audiovisual parity remains open.

Private audio correction: [original inventory and limits](audit/ORIGINAL_AUDIO_INVENTORY.md), [current routing evidence](audit/AUDIOVISUAL_MAPPING.md). This does not establish exhaustive audiovisual parity.
