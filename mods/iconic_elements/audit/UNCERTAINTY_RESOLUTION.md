# Three original-engine uncertainties: targeted static findings

This records the static pass; the later approved implementation is recorded in [IMPLEMENTATION_1327](IMPLEMENTATION_1327.md). That implementation removes the completed-placement grace and retains six-Aether as an intentional repair. The static pass changed documentation only. The passing automated baseline remains 115 native/upstream tests, 130 deterministic replays and 13 headless suites; none of those numbers proves original Flash scheduling. See [implementation status](IMPLEMENTATION_1327.md), [prior continuation](STATIC_CONTINUATION.md) and [evidence conventions](../ENGINE_EVIDENCE.md).

Primary artifact: preserved Elements 1.327 SWF SHA-256 `ed265382a655c0341d33c4995e31449c5f338e68474150424f1270659946298f`. `A(tag):offset` means an action payload-relative byte offset at the named decompressed SWF tag. `B(button,condition,payload):offset` identifies the previously inventoried button action. Placement/removal tags below are decompressed SWF offsets. This document independently summarizes behavior; original assets and bulk disassembly remain private.

## Findings and decisions

| Question | Established result | Status and implementation implication |
| --- | --- | --- |
| Six-Aether `immortal` | Both recipe paths assign the spelling `immortal`; inspected activation/target branches recognize `immortality`. Human admission pays and consumes readiness before the unmatched dispatch. | High confidence preserved-client spelling defect in the inspected human path. Approved decision: retain working Quint as an intentional remaster repair; it is not literal client parity. |
| Initial Flooding grace | Both placement handlers set global Flood active. Both creature-turn predicates use one-based position greater than five, with no age/grace check. | High confidence conditional rule after completed placement; no static support for a separate eight-slot grace. The former native grace was a scoped gap under that precondition, now corrected. Same-tick placement/removal/monitor interleaving remains unresolved. |
| Nested death / win | Replacement occupancy is assigned before death observers; Boneyard cannot claim that occupied slot. Observer helper order and authored terminal clip-removal frames are established. | Several local dependencies resolved; initialization visibility, nested callbacks and competing terminal transitions still require scheduling evidence. Do not change winner policy or broad death ordering yet. |

## Six-Aether Golem: dispatch defect versus intended ability

The six-Aether test is `count[12] >= 6`. Initialization assigns `skill = immortal`, activation cost two and Earth activation element: A(6261394):5931–5997; mirrored A(6344110):5937–6003. Two-Aether's passive immunity state is separate from this activated ability and must not be conflated with it.

The human creature button B(2610,2,6237002):1716–1987 checks quanta and readiness, debits the skill cost at 1890–1929, clears `skflag` at 1930–1944, and handles Readiness at 1945–1987. The multi-ability target predicate at 5005–5213 compares the skill to `immortality` at 5062–5067. It does not compare to `immortal`. The final direct immunity branch at 8794–8899 instead tests `divineshield`. None of those literal branches admits the six-Aether spelling. The tail still performs shared HP checks and UI cleanup; “no immunity activation” does not mean no side effects at all.

Both target-effect handlers use `immortality`: B(2617,2,6247382):9695 and B(2673,2,6330898):9373. The former's following action sets invulnerable state, clears frozen and sets the immortal flag. The AI activation predicate also uses `immortality`, A(96403):13251–13263; the autotarget effect branch uses that spelling at A(39737):53940–54040. The literal-reference census found `immortal` as a state/visual name and as the two recipe assignments, not as a recognized skill alias. It is not a proof about arbitrary externally supplied dynamic names or unavailable server code. AI payment/refund behavior for a rejected unknown skill is not claimed equivalent to human admission.

For an otherwise ordinary ready human Golem with sufficient Earth and no external skill mutation, the inspected path therefore supports: pay two Earth, consume ordinary readiness, no matching targeted immunity effect. This is a probable historical bug, not evidence that a remaster should deliberately charge for a no-op. The functional intention is strongly suggested by the nearby recognized ability but cannot be proven from a misspelling alone.

Current `original_integrity` selects `Skill::quint` at six Aether. Its current implementation makes a creature immaterial and clears freeze. Approved decision: retain that repair and label it an intentional divergence. Permanent regressions cover the retained behavior.

Discriminating checks:

- Construct six-Aether recipes for both owners and base/upgraded Integrity; record skill string, cost, passive flags and readiness before activation.
- Compare a normal `immortality` source against the Golem using the same available quanta and target. Observe whether target selection opens, quanta change, readiness changes and immunity/freeze change.
- Repeat at one Earth, with Readiness, and on the opponent/AI path. Do not generalize a human click result to AI admission.
- If the repair is selected, permanent tests should assert two-Earth payment, legal targets, freeze clearing, other-status preservation and independent two-Aether passive behavior. Those tests would document the chosen repair, not reproduce the defective spelling.

## Flooding: no explicit initial eight-slot state

Root placement names establish sides: sprite 2567 is `p*` (for example tag 6220748 names `p1`); sprite 2539 is `pe*` (tag 6189723 names `pe1`). Their frame-three application handlers both set `_root.flood = 1`: A(6209685):3228–3291 and A(6178626):3417–3480. They also request the flood visual. No numeric slot threshold or new/old counter is assigned there.

The creature handlers test `pos > 5 AND flood == 1 AND statu != invulnerable AND costelement != Water AND costelement != Chroma`: A(6268825):9541–9632 and mirrored A(6351383):9391–9482. This is the Flood alternative to the ordinary lethal-health condition. It clears card/occupancy and enters reset. There is no conditional distinction between newly installed and established Flood in that predicate.

The root timeline dispatches occupied human creature turns in frame 159, A(6478869):62–288, before human permanent turns in frame 164, A(6479444):62–288. The mirrored root dispatches are frames 192 and 197, A(6493847) and A(6494428). These are ordered requests, not proof that every child action finishes synchronously. Adrenaline's intervening root loop is visible at A(6479178):41–118 and A(6479305):0–54.

Human permanent upkeep tests one Water at A(6213786):2843–3028; insufficient quanta clear that permanent and request frame one. Opponent upkeep is A(6182941):6153–6338, near the end of that permanent handler. These paths do not directly clear the shared Flood flag. Monitor sprite 2812 frame three, A(6472071):2051–2360, rescans both sides' nineteen permanent slots while Flood is active, retaining the flag if any occupied Flood source exists and clearing it otherwise.

Worked conditional example: after a Flooding placement handler has completed, while its source remains present, a vulnerable non-Water/non-Chroma creature at position six reaches its turn's death predicate. Both original handlers remove it. Position five does not satisfy the Flood predicate. Native initial `flooding=7` instead preserves positions six through eight on the first pass. That difference does not require choosing a terminal tie policy or assuming that the whole AVM1 runtime is synchronous.

The remaining scheduling question is narrower: which flag is visible when a source is just placed, destroyed or removed for unpaid upkeep near a monitor tick? Root creature-before-permanent request order suggests why unpaid upkeep cannot simply be assumed to protect creatures that already took their turns, but callback completion must still be observed.

Implementation proposal from the static pass (now completed for the initial boundary; no timing changes): make Original initial placement use the five-slot boundary, update `flooding_safe_slots` and rule text, and replace the current initial-eight assertions. Preserve Open behavior. Add both-seat tests at slots five/six/eight, a funded newly placed Flood, multiple Flood sources, Water/Chroma/immaterial/burrowed exemptions and source removal. Keep zero-upkeep same-tick cases explicitly unresolved until their ordering is established; do not use that uncertainty to retain an unsupported blanket grace rule.

## Death observers and terminal lifetime

The ordinary local path remains reset → replacement request → death observers → Gravity Pull cleanup/Salvage. Reset's effect-idle gate is A(6259671):889–951: prior existence must be one and the effect clip must be on frame one before requesting `die`. Multiple requests to an already busy effect are therefore not automatically independent deaths.

Death-effect A(6149751):346–750 first clears parent existence, then handles replacement. Phoenix assignment sets replacement card and `ctrl=1` at 456–508 before requesting parent frame two at 538–560. The Aflatoxin replacement sets `ctrl=1`, its identity and poison state at 582–653 before requesting initialization at 683–705. Only afterward does it call `deathtrigger` with the previous identity at 721–750.

The helper at A(96403):16214–18485 performs these local steps:

1. For indices one through 23, process human Scavenger then opponent Scavenger at each index; occupied matching observers gain one base/current attack and health. This is interleaved by index, not all human observers followed by all opponent observers.
2. Apply the two Bones shield branches, then initialize Soul Catch totals.
3. For permanent indices one through 19, process human Boneyard, opponent Boneyard and the two Soul Catch branches. Boneyard excludes the supplied Skeleton identities.
4. Credit the accumulated human and opponent Death quanta after that scan.

Boneyard's slot condition is `ctrl == 0 AND def == 0 AND iexist != 1`, A(96403):17267–17354 and mirrored 17712–17799. Consequently the just-reserved Phoenix/Aflatoxin slot cannot be selected, even if its other initialization fields are pending. This resolves the “Boneyard overwrites the reserved replacement before initialization” hypothesis. It does not settle whether a nested callback sees old or initialized skill/stats, or whether newly spawned objects join a later traversal. Unholy Shield and fake-death callers remain separate entry paths.

Independent placement parsing establishes that monitor sprite 2812 is placed at root frame 155, tag 6475361, depth 13589; RemoveObject2 tag 6498557 removes that depth at frame 243. Representative `p1`, `pe1`, `c1`, `ce1` depths are removed at frame 245 (tags 6504905, 6504829, 6505029, 6505221). Lose and win entry actions are at root frames 242 and 247. Thus terminal progression has authored display-list teardown, not merely an endlessly running monitor. How a direct jump constructs the destination display list and drains already queued actions is still runtime semantics, not established by tag order alone.

The monitor's frame-two HP checks issue loss then win if both conditions hold, A(6470006):1902–2023. HP helpers independently request transitions; no global first-winner latch has been identified in these paths. Competing hypotheses remain: the first transition cuts off later work; a later request replaces it; or a queued action/clip removal changes the result. Native retains its first winner. No change to that policy is justified yet.

## Minimal isolated observation proposal

No original game was executed and no runtime was installed. Existing static tooling cannot establish AVM1 scheduling simply by listing local actions. Before requesting execution, identify an already available compatible Flash player and whether it exposes frame/action tracing. A replacement runtime/emulator is comparative evidence until matched against the preserved Flash player.

The proposed permission scope is one offline disposable sandbox, a private copy of this exact hashed artifact, fresh Flash shared-object storage and no mounted personal saves, accounts or network. If no compatible tracing runtime exists, request its exact tool/version separately; do not install one speculatively. If instrumentation is needed, approve a separate private trace build, retain the original hash and instrumentation diff, and label observations from modified bytes.

Three short scenarios discriminate the remaining hypotheses:

| Scenario | Required observations | Decision enabled |
| --- | --- | --- |
| Six-Aether Golem versus a normal immortality source | Source skill, selector entry, quanta/readiness, target status; human and AI separately | Confirm defective activation versus a hidden alias; choose remaster repair policy |
| Fresh Flood, slots five/six/eight, both seats; then zero upkeep and destruction | Placement completion, shared flag, creature turn entry, permanent upkeep, monitor rescan | Validate no blanket grace and determine transient removal/upkeep edges |
| Phoenix+Aflatoxin with both-seat Scavengers/Boneyards; simultaneous lethal plus queued heal | Frame/clip identity, occupancy, initialized fields, observer entry, HP writes, lose/win requests and result entry, clip teardown | Determine initialization visibility, nested ordering and terminal precedence |

Log monotonic event indices and before/after state rather than screenshots alone. Keep attack totals and final winners separate from event ordering. Repeat mirrored seats and distinguish a reproducible result from historical server behavior, which this client cannot recover.

## Verification and preservation

Thirteen selected raw Push records were independently decoded from the action bytes and their constant pools, including both misspelled assignments, activation cost, recognized target strings, both Flood assignments/thresholds and both terminal requests. The files were located within the decompressed artifact. The independent record-length walker again reported no instruction-boundary or branch-target errors (145,944 records and 4,087 branches); this validates structure, not complete opcode semantics. Placement parsing also used the SWF's binary tag/bit fields instead of trusting timeline labels alone.

Private evidence retains the placement inventory and raw-check script/results. No bulk recovered source is included here. Gameplay, tests, lockfile and existing profiles are untouched; the prior passing baseline is preserved by file hashes, not represented as a newly rerun runtime test.

The concrete, unexecuted [offline observation plan](OFFLINE_OBSERVATION_PLAN.md) supersedes the preliminary proposal above.
