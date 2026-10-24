# Reconstruction evidence and coverage ledger

Owner: [reconstruction specification](ENGINE_RECONSTRUCTION.md). This ledger makes evidence references portable without publishing recovered code or assets. All numbers below are decimal. Static coverage is not runtime verification.

## Artifact identity and reproducibility

Primary artifact: Elements 1.327, Flashpoint catalogue ID `e9914b91-68da-99f0-5bcc-94587cceddf9`, attributed to Zanzarino Design, catalogue release year 2011. Recorded source: `http://www.elementsthegame.com/`; launch file `elt1327.swf`.

- Original compressed SWF SHA-256: `ed265382a655c0341d33c4995e31449c5f338e68474150424f1270659946298f`; 4,276,167 bytes.
- CWS version 8; decompressed file length 6,742,530 bytes; 21 FPS; 274 root frames.
- Companion `decks7.txt` SHA-256: `05f727383dc1ab7a604cb4a965bed7c55a433961d5960fd7fd365aaf52cb87df`; 8,991 bytes. It is not proof of server-side behavior.
- Comparison repository baseline: `de8a8356cf97d5087d097f1593f72bbd5f708314`, plus the separately documented Original Neurotoxin correction.
- Secondary OpenETG revision: `1a86d6f81e020d781ad7c203cede320cced1ca64`; see [immutable hashes and patches](third_party/openetg/UPSTREAM.json).

For `A(tag):start–end`, decompress the original CWS body using zlib, retain the eight-byte SWF header with FWS signature, then locate the DoAction tag at `tag` in that decompressed file. Instruction offsets are relative to its action payload, normally tag + 6 for these long tags. Ranges identify relevant instructions, not byte-for-byte quoted code. For `B(id,index,payload):start–end`, `payload` is the absolute action payload offset in the decompressed file; instruction offsets are relative to that payload. `index` is the extraction-order button action index, with the absolute payload offset authoritative. Sprite/frame and sound references identify SWF structures.

Existing private tooling decoded frame and button action records and statically inspected branch targets. All decoded Jump/If destinations matched instruction boundaries; this checks disassembly structure, not correctness of every AVM1 opcode interpretation, stack argument order or nested timeline execution. No original-game execution, audio playback, Java or Wine was used. An independent reviewer with legitimate access can locate the same bytes from the hash and offsets; private absolute paths are not required by these references.

The archive yielded 1,749 DoAction blocks, 289 button action blocks, 314 sprites, 143 StartSound tags and 33 MP3 sound definitions. This is an inventory, not a percentage of semantic coverage. The PlaceObject3 placement at tag 5409103, payload 5409109 (54 bytes), was independently decoded: after its matrix, ratio, name and drop-shadow filter, its reserved field, all-event flags and terminator are zero. It contains no clip handlers; no PlaceObject2 clip actions were found. No AVM2 ABC was found. PHP archive replacements do not authenticate original server logic.

Original asset licensing and redistribution permission remain uncertain. Keep original audio/art, bulk action output and extracted source in a separate private workspace. These documents independently summarize facts; they grant no rights to the underlying materials.

## Stable evidence index

All entries refer to the primary SWF hash above.

| ID | Location | Supported scope |
| --- | --- | --- |
| S1 | A(39737):11447–11961; L1 and T1 below | Mirrored hand compaction through slot 8; observed state fields and indexed storage, not full dynamic catalogue behavior; see the card matrix for literal definitions. |
| P1 | A(39737):6067–6890, 6891–7698 | Mirrored signed poison add/set/read helpers; visible poison is not the authoritative signed value. |
| L1 | B(2631,2,6282876):1988–2192, 2441–3657 | Player play guards, affordability, pillar/shard stacking, permanent placement, shield/weapon selection. Opponent legality symmetry not established. |
| Q1 | A(39737):11962–12524, 13302–13867 | Mirrored elemental add/set/read, cap 75, sanctuary/context gate, neutral total. |
| Q2 | A(39737):12525–13301, 13868–14626 | Mirrored adjustment helpers, neutral negative spending loop, per-element effect dispatch, shared tail. Positive neutral semantics resolved helper-locally in STATIC_CONTINUATION; no element 1–12 restoration. |
| R1 | A(39737):11114–11446 | Seed creation and non-PvP/PvP RNG branches; no complete random-call inventory. |
| N1 | A(6268825):8732–8832; A(6351383):8582–8682 | Mirrored ordinary resolved-hit Neurotoxin application. |
| N2 | A(6268825):6595–8107, zero jump to 9501; A(6351383):6519–8031, zero jump to 9351 | Shield resolution, HP application and zero-hit skip; not all attack paths. |
| N3 | B(2631,2,6282876):15012–15061; A(6302586):15684–15733 | Player button and opponent frame card-play consequence; cancellation is now expanded in RULE_PATHS; every card-kind continuation remains partial. |
| C1 | A(39737):35853–36090, 38374–38611, 41005–41160; B(2380,0,5769773):3183–3451 | Player/opponent/creature Purify arithmetic and named resets; button corroboration. Mirrored button payload 6322733 was also inspected, but the explicit ranges here are the primary anchors. |
| A1 | A(6259671):600–614; A(6268825):3476–3680, 8564–8832; A(6351383):3443–3647, 8414–8682 | Counter initialization, mirrored Adrenaline arithmetic and on-hit throttle. Repeat edges in T1. |
| T1 | A(6477249):593–1148; A(6478869), A(6479178), A(6479305), A(6479368), A(6479414), A(6479444), A(6479757); mirrored A(6492614):247–760, A(6493847), A(6494158), A(6494286), A(6494351), A(6494398), A(6494428), A(6494743) | Root maintenance/creature/repeat/permanent scheduling, frames 158–167 and 191–200. Whole-block references identify short scheduling actions. |
| T2 | A(6268825):1795–1833; A(6351383):1762–1800 | Mirrored creature poison/heal prefix. |
| D1 | A(96403):16214–18484 | Local deathtrigger scan order and boneyard eligibility. |
| D2 | A(6149751):346–750; A(6132895):241–374; A(6259671):694–953; A(96403):7160–7226; A(6268825):6997–7029; A(6351383):6921–6953 | Death-frame entry/replacement/helper ordering; fake death and unholy shield callers. Not a global death scheduler. |
| W1 | A(39737):5086–5382, 5575–5872; A(6470006):1902–2023 | Mirrored HP-add sacrifice inversion and immediate terminal timeline requests; separate player-then-opponent HP checks. No tie-precedence conclusion. |
| W2 | A(6495612):67–275; A(6480633):249–288 and subsequent hand-capacity branch | Ordinary player/opponent exhaustion precedes hand capacity. Special draw callers unresolved. |
| V1 | A(39737):40913–41160; N1/C1; sprite 2521 frame 534 StartSound tag 6152757; sprites 2708/2724 frame 2 tags 6397428/6413855 | Creature poison/cure dispatch; poison sound ID 38. Cure ID 200 and heal IDs 37/2699 are inventory associations; complete call/timing mapping remains partial. |

## Coverage and confidence

“Mirrored” means both corresponding slices were inspected, not that every surrounding caller is symmetric.

| Domain | Coverage achieved | Important missing coverage | Confidence |
| --- | --- | --- | --- |
| State/card model | 531 definition frames, 478 current rows mapped; mirrored literal fields; setup and Golem recipe | Dynamic aliases, all initialization callers and serialization | Strong literal inventory, partial behavioral |
| Legal actions/targets | Human hand transaction, target payment/cancel, Purify branches | All AI/PvP guards, activation/visibility admission and refund edges | Partial caller coverage |
| Costs/quanta | Both helper families; cap, total, neutral spending and effect calls | All cost callers, shared neutral tail, refunds, sanctuary context transitions | Strong helper-local, partial global |
| RNG | Seed and rand helper branches | All random call order, PvP protocol, AVM1 coercion edge inputs; setup shuffle now mapped | Strong helper-local |
| Turns | Both root loop schedules, creature poison prefix | Nested callbacks, skipped turns and all status expiry; mark/permanent position order mapped | Partial mirrored |
| Attacks/defenses | Ordinary shield-resolved zero-hit gate and Neurotoxin | Full cross-defense matrix and nested reactions; routing now expanded in RULE_PATHS | Partial mirrored |
| Statuses | Signed poison, Neurotoxin, Purify resets, Adrenaline arithmetic | Full stacking/expiry/immunity matrix | Strong named slices only |
| Death/replacement | Helper-local order and several callers | Concurrent deaths, upgraded/fake-death replacements, queued initialization; base Phoenix/Aflatoxin collision tested | Partial; high reimplementation risk |
| Win/deck-out | HP helper requests and ordinary draw checks | Tie precedence, terminal cancellation, every draw/death path | Partial; high reimplementation risk |
| Audio/visual | Embedded inventory, poison/cure calls, quanta value dispatch | All sounds, emitter geometry, frame timing and interruption | Partial static only |
| Network/economy | Archive boundary identified | Authentic original server behavior | Unverified; outside batch |

## Test and maintenance anchors

Executable regression owner: [flash1327_poison.rs](native/tests/flash1327_poison.rs). Tests are `flash1327_repeated_hits_then_play_add_three_poison_both_seats`, `flash1327_blocked_and_dodged_hits_do_not_apply_neuro_both_seats`, `flash1327_purify_arithmetic_and_resets_both_seats`, and `open_neuro_stacking_and_card_play_are_unchanged`. The Open case is a compatibility check, not evidence about Flash. Existing [Original fixtures](native/tests/original.rs) cover broader implemented behavior; their existence alone does not establish original parity.

Reproduce applicable implementation checks using [native build instructions](native/README.md), [`run_integrity.py`](tests/run_integrity.py) and [`verify_vendor.py`](native/verify_vendor.py). The previous bounded implementation batch retained private red/green logs, aggregate results and baseline Clippy comparison; the reproducible in-repository fixtures are the durable test references. Documentation-only validation must preserve their bytes and the prepared patch.

When extending this ledger, include exact offsets and path limitations before promoting a rule to verified. Add a small independent fixture with a worked expectation, record both seats, separate original findings from current code behavior, and label intended deviations explicitly. Do not hide unresolved jumps, clip actions or button continuations behind an aggregate passing test count.

## Comprehensive static inventory and new evidence anchors

The [gap audit](audit/ENGINE_GAP_AUDIT.md) and its linked matrices record the deep pass. An independent raw-record walker checked 145,944 action records, 4,087 conditional/unconditional jump destinations, 68 function definitions, all 1,749 frame-action blocks and 289 button-action blocks. It did not reuse the semantic decoder. Function-body boundaries and clip-action layout were checked against Adobe's [SWF format specification, version 19](https://open-flash.github.io/mirrors/swf-spec-19.pdf). Matching structure does not prove stack interpretation, all string/coercion behavior or frame scheduling. No Try/With actions were present. A symbolic expression view was used only for navigation and checked against raw instructions for cited findings; unsupported expression renderings were not treated as executable evidence.

| ID | Stable original location | Supported slice / remaining boundary |
| --- | --- | --- |
| S2 | A(6463485):822–3837; A(6467371):178–1116 | Setup, three-pass non-PvP shuffle, seven-card draw and one-time paid-opening redraw; historical server choices unavailable |
| L2 | B(2631,2,6282876):3670–4072,14725–15061; A(6410436):164–546; B(2815,0,6476242):108–138 | Human targeted spell payment, selection Neurotoxin and cancellation; neutral refund/full-hand edge unresolved |
| F1 | A(6268825):9501–9672; A(6351383):9351–9522 | Flood kills vulnerable positions greater than five; initial/upkeep timeline interleaving partial |
| I1 | B(2617,2,6247382):5529–5739,6329–6451; B(2673,2,6330898):5427–5637,6052–6201 | Ice Bolt candidate formula and target predicate/duration discrepancy; probabilistic statements assume uniform non-PvP input |
| G1 | B(2631,2,6282876):13622–14315 | Human Integrity shard tally/consumption and conversion |
| G2 | A(6261394):2504–6035; A(6344110):2510–6041 | Mirrored Golem weights, threshold assignment order and skill costs; queued placement/copy persistence incomplete |
| G3 | A(6261394):1392–2079 | Own/enemy copy field asymmetry; surrounding reset semantics unresolved |
| M1 | A(6472071) | Shared Nightfall/Flooding/Freedom and pending-work monitor; exact scheduling unresolved |
| K1 | A(5157852):215; A(5302444):215 | Base/upgraded Nymph printed cost nine; catalogue matrix contains remaining definition anchors |

Human path abbreviations in RULE_PATHS identify exact button payloads. Mirrored native seat probes do not by themselves prove original human/AI/PvP symmetry. The new [opt-in eleven-test suite](tests/audit_1327/README.md) records two scoped equivalence passes and nine assertion failures, with expected values derived from these anchors. Detailed results and untested static differences belong to the gap ledger, not an aggregate parity percentage.

## Focused continuation anchors

See [STATIC_CONTINUATION](audit/STATIC_CONTINUATION.md) for worked transitions, caller limits and exact minimal runtime trace scenarios.

| ID | Stable location | New supported scope |
| --- | --- | --- |
| Q3 | A(39737):13158–13301,14502–14626 | Mirrored neutral shared tails and element-zero positive adjustment, distinct from the summed twelve pools |
| L3 | A(6407028):333–3137 | All ten human selector categories and both-side scans; not complete visibility/AI admission |
| L4 | B(2610,2,6237002):1665–2014,2810–2955,5820–6262; A(6410436):164–656; A(6411150):83–361; A(6411619):141–581 | Activation prepayment, human Infect/Accretion pre-target mutation, cancellation and staged cleanup |
| C2 | A(6261394):1392–2079; A(6344110):1385–2073; A(6259671):842; B(2617,2,6247382):6671–6991; B(2673,2,6330898):6423–6743 | Delayed source-field reads; own-owner mythosis copied, opposing-owner omitted in mirrored destination code |
| M2 | A(6178626):2188–2945; A(6209685):1882–2665; A(6472071):340–2051 | Asymmetric Eclipse installation, withdrawal and death routing; monitor is sprite 2812 frame 3 |
| D3 | A(6149751):366–1999; sprite 2521 frames 514/518/527; StartSound tag 6151805; A(6151983) | Death/replacement/observer/Salvage source order precedes later death sound; cross-clip scheduling unresolved |

The convenience renderer found five literal death-helper caller sites; a raw disassembly search corroborated their owning blocks, including the direct fake-death and Unholy Shield paths. This is a literal-call census, not proof that dynamic calls cannot exist. Raw instruction spot-checks corroborated neutral tail arguments, mirrored copy assignments, Eclipse health arithmetic and withdrawal's frame-one reset. No original code or assets are included here.

The separate [continuation fixture](tests/audit_1327/continuation_audit.rs) and [offline runner](tests/audit_1327/run_continuation.py) add one pass and two expected assertion failures. No prior test is relabeled as complete original parity.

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


## Remaster reward/persistence evidence

[REWARD_SETTLEMENT](audit/REWARD_SETTLEMENT.md) is current-remaster verification, not recovered Flash behavior: duplicate receipts/presenters, callback cancellation/re-entry and five modeled reward-journal interruption boundaries. It distinguishes in-process caching from fresh-process recovery and explicitly excludes pre-journal outcome recovery, concurrent profile writers and power-loss durability.

## Current event-order sign-off

See [CURRENT_SIGNOFF](audit/CURRENT_SIGNOFF.md) for source-to-test mappings, corrected Flooding/Nightfall expectations, accepted first-winner policy and precise remaining coverage. Earlier validation reports are historical; the subsequent approved narrow event-order correction is recorded there.

## Broader aura/death-order audit

[AURA_DEATH_MATRIX](audit/AURA_DEATH_MATRIX.md) records initialization, overlapping auras, downgrade/withdrawal, lethal occupancy, observer order and replacement composition, with stable original offsets and permanent test references. It distinguishes three newly exposed gaps from the Eclipse installation defect and unresolved cross-clip casualty scheduling. This pass changes tests/documentation only; the accepted first-winner policy remains intact.

## Observed aura-withdrawal casualty boundary

[RUFFLE_AURA_WITHDRAWAL](audit/RUFFLE_AURA_WITHDRAWAL.md) records 18 isolated runs: lethal aura casualties clear before death observers, preventing rescue of a later one-health Scavenger. Surviving controls receive growth afterward. Pending death slots remain reserved; observed clip callback order differs from the monitor scan. This is pinned Ruffle evidence, not Adobe proof. No gameplay change or new engine test result is implied.

## Implemented aura casualty boundary

[AURA_DEATH_IMPLEMENTATION](audit/AURA_DEATH_IMPLEMENTATION.md) maps the original monitor/death-helper evidence and 18 Ruffle runs to two-stage casualty clearing, pending-slot reservations, explicit death dispatch and corrected observer traversal. It documents the placement-depth inference separately from observed behavior and retains first-winner completion. The Eclipse installation defect and broader interactions remain unresolved.
