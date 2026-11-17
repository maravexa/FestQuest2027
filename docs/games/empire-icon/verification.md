# Empire foundation verification

Current contracts: [ADR 0193](../../architecture/decisions/0193-empire-authoritative-world-foundation.md) and
[save handoff ADR 0195](../../architecture/decisions/0195-empire-save-handoff-performance.md) and
[explicit-save cache ownership ADR 0205](../../architecture/decisions/0205-empire-explicit-save-cache-ownership.md).
Use pinned Godot 4.7.2 and [shared verification](../../systems/verification.md).
Every new fixture refuses to run without the runner's disposable
`TCG_CONTRACT_USER_ROOT`; never point it at a player profile.

| Selector | Checked behavior |
| --- | --- |
| `empire_runtime` | Existing HUD, command routing, input suspension and fog work checks. |
| `empire_recovery` | Actual world JSON reconstruction and continuation; queues, research, economy integer keys, fractional carry, garrisons, construction attribution, ships, hero respawn, AI, projectiles/cooldowns, explored forest and finished-building visuals; malformed types/IDs/references/content/fog/float transport. |
| `empire_restart` | Three fresh processes (`seed`, `continue`, `compare`) compare the next projectile impact and continued authoritative world with uninterrupted play. |
| `empire_session` | Real profile/store lifecycle, detached/coalesced saves, profile changes, frozen practice, failed terminal writes/settlement/retirement, existing Play admission and simulated held Select/rotation. |
| `empire_session_restart` | Four fresh processes (`seed`, `terminal`, `settle`, `verify`) retain a pending result across receipt commit and failed retirement, then settle once and isolate a later profile. |
| `empire_presentation` | Real shared effects/AudioMgr consumers, authored/missing/suppressed audio, shape None, fog/restore suppression, actual projectile arrival, freed shooters and pooled reuse. |
| `empire_world_budget` | Two normal six-faction maps validate, persist, reload through a new store, reconstruct and match the next tick; reports separate desktop costs. |
| `empire_rendered --visible` | Production match/controller, whole-screen simulated touch and layout evidence; capture with `TCG_CONFORMANCE_CAPTURE_DIR`. |

The simulation advances fixed 1/60-second steps: faction research/abilities, AI,
hero respawn/fog, buildings, units, then the projectiles that existed at step start.
A terminal event stops remaining phases. Each callback runs at most eight steps
and retains the entire remainder. Balanced terrain samples own height/land rules;
Terrain Density only rebuilds the displayed mesh. Resource depletion and building
clearance remove authoritative roster/grid/blocker ownership immediately, before
deferred visual freeing. Missing optional tree/prop scenes use existing procedural
fallbacks without attempting to load absent files, including clean CI snapshots.

Recovery restores a completed checkpoint, not every intervening command. The
normal automatic cadence is 1,800 simulation ticks (30 seconds). Initial admission,
pause/focus suspension and terminal settlement use synchronous barriers after
pending writes drain. An accepted queue submission is not a durable save. Only a
confirmed completed write advances the stored revision. The first terminal save
freezes the initiating receipt/outcome before once-only progression; retirement
comes afterward. Unsupported, corrupt, changed-content and foreign-profile files
remain untouched. The existing Play route handles resume/discard; no recovery
button was added to the main menu.

Installed map data, gameplay definitions, authoritative source hashes and engine
version bind compatibility. Float fields use finite IEEE754 hexadecimal leaves;
64-bit RNG state uses decimal strings. The source-stripped provenance augmentation
preserves existing TCG/Elements identities. Runtime acceptance of a new stripped
Empire product remains separate from its build-time manifest check.

The performance continuation leaves every rules/source identity owner, the codec,
world and shared persistence owners byte-identical to `07a70b5c`. Original saves
retain their identity and JSON format. Only exact-source adapters use private native
byte packets; unknown sources/layouts/subclasses use the safe canonical path.
Every autosave still reads mutable content afresh. Empty compiled script source
requires a validated packaged manifest outside editor/source runtime, exact hashes,
and runtime layout/property guards. Product acceptance must explicitly prove the
packet path was selected; source timings alone do not establish compiled behavior.

Additional focused scenes (the runner registers matching selectors):

| Selector | Checked behavior |
| --- | --- |
| `empire_content_identity` | Original signature parity, direct/nested edits, library/schema reload and unknown/dynamic fallback. |
| `empire_content_packet` | All definitions, Resource sharing, direct edits, source/compiled admission policy, detached pure Thread expansion, malformed/bounded packets. |
| `empire_capture_packet` | Every-field canonical parity including yaw/float bits, resource metadata/amount/knowledge changes, live-array ownership, unknown-world fallback, original restore/next outcome and truncated-core rejection. |
| `empire_owned_writer` | Detached bytes/context, full Store admission/CAS, changed/malformed content/world refusal before Store, alias isolation, registry/profile deletion and pause/predelete/fallback barriers. |
| `empire_save_performance` | Production six-faction world and actual frame-loop coordinator callback; asserts guarded packets, separate phase costs, explicit latest barrier and direct live-content mutation preserving both save generations. |

The performance fixture also has manual fresh-process `seed`, `continue`,
`legacy-verify` and `canonical-yaw` stages. The retained-baseline proof starts with
an actual original 07a `seed` profile, resumes/writes in the new runtime, then loads
an exact `git show 07a70b5c` coordinator script in a separate process. Its initial
restored graph is exact. Original direct codec capture/restore independently shows
an existing next-step decorative yaw ULP difference for unit 1875:
`00000060f2e8c13f` versus `00000080f2e8c13f`. Only `units[*].yaw`, which simulation
never reads, is masked in this longer cross-restoration next-outcome comparison.
Same-world packet/canonical parity still checks every field exactly. Failed initial
whole-graph evidence remains retained alongside the explicit limitation.

Observed pinned Linux desktop diagnostics (2026-11-13), Verdant Isle, six factions,
1,858 resources and a 1,032,990-byte payload: the original coordinator capture plus
async submission consumed 268 + 106 ms on main. The packet callback samples and
separate explicit barriers are recorded below. Worker elapsed time is asynchronous
and distinct from main callback duration. These costs remain a material desktop
stall above a 16.7 ms frame budget; no Android or rendered-latency pass is claimed.

| Final sample | Main-thread cost | Separate asynchronous observation |
| --- | ---: | ---: |
| Actual autosave callback, five sequential samples | median 93.041 ms; min 89.644 ms; max 98.394 ms | worker completion 553.438–587.800 ms after callback |
| Fresh content packet capture | 55.566–62.763 ms | original identity expansion/hash is performed on worker |
| World packet capture | 26.012–28.040 ms | legacy full graph is reconstructed on worker |
| Registered writer submission | 0.150–0.167 ms | full Store validation/CAS/checksum/write remains on worker |
| Explicit initial durable barrier | 562.911 ms | synchronous |
| Explicit latest-state durable barrier | 761.860 ms | synchronous |

This is roughly a 75% reduction from the original 374.732 ms combined main-thread
capture/submission diagnostic, with a remaining 90–98 ms callback stall. Samples
use the production coordinator from the fixture's actual `_process` loop, force
the normal cadence boundary for five repeats, and disable simulation while awaiting
worker completion. They are headless callback diagnostics, not rendered frame-time
or device acceptance. The final run also retains canonical capture (36.018 ms),
canonical coordinator capture/content check (116.573 ms), and native fallback submit
(27.896 ms) as separate diagnostics. Do not add worker time to main-thread cost or
claim the explicit barriers are asynchronous.

The frozen 16-check source regression reports zero errors and source drift in
`empire-save-frozen-final/results.json` under the coordinated task evidence root.
The original 07a seed, two-direction fresh-process continuation, unchanged-owner
hash manifest and canonical yaw witness are retained in separate evidence folders.
Compiled-product packet selection is checked separately by the full-product export
harness; physical-device performance remains unverified.

Full-product acceptance now uses the existing Mini3D Linux product and a separate
instrumented sibling, per [ADR 0196](../../architecture/decisions/0196-empire-product-export-acceptance.md).
The final 11-stage run passes ordinary launcher/native close, compiled provenance,
actual Play/pause/Resume, world/terminal restart and explicit packet selection in all
five frame callbacks. All 919 production bytecode payloads match across both builds;
140 provenance sources and all 1,224 advertised imports resolve. Compiled callback
median is 104.390 ms (103.269–109.692 ms), with 519.662/731.383 ms initial/latest
barriers. These remain material stalls. The repaired/signed full Android debug APK
passes payload, signature and ZIP/ELF 16 KB static checks; it was not installed or
published and retains configured code14 metadata. Source/export identities are
validated within each runtime; cross-product profile portability is not certified.
The [acceptance report](../../audit/2026-11-13-empire-save-export-acceptance.md)
records artifacts, hashes, evidence and remaining limits.

Resource metadata compares detached prior identity, exact position bytes, type,
name and visual configuration before cache reuse. Amount/knowledge and all content
values are read afresh. Initial admission, explicit barriers and loaded checkpoints
prime the metadata adapter without skipping validation. Further reduction of content
capture remains performance work; the 30-second cadence and durable barriers stay.

The rendered Fastest8 contexts show an oversized landmark tree crossing the
foreground at the initial HQ focus. The authored landmark scale and camera
composition were not changed in this batch; those captures do not establish
visual acceptance of that composition.

These checks establish bounded local checkpoint/restart behavior. They do not
certify physical Android touch/Back/background/relaunch, thermal or large-map
rendering budgets, Windows, two-device LAN, power-loss/fsync durability or a
command-journal replay protocol. Simulated screenshots/input are recorded
separately from physical-device acceptance.

## Building controls and skirmish selection

The title skirmish screen presents the six playable factions, five existing maps,
one to five distinct rivals and the existing AI strategies. The match owner still
owns roster fallback, save admission and recovery. The title Help action is absent;
match Help remains available.

The command palette contains real faction-resolved building definitions. The
`example_ei` authoring pack stays available to editors but is excluded from this
live palette. Eight commands fit two rows; additional authored/mod buildings use
explicit pages. Compact tabs follow physical width and measured enlarged names,
not only the logical 1080-high canvas. Entity action rows also page without
scrolling; garrison portraits stay grouped into rows. The non-pausing action
panel draws above field touch controls, and Empire supplies their opt-in
`gui_exclusion` callback so a new finger on the panel cannot start a field gesture.
Existing held fingers retain their owner.

Run `mini_ui_round2` for the production menus, data updates, editor routes, command
palette and dense action paging. Its supported contexts are 1920×1080, 1280×720,
1024×600 and 1024×768, with normal/enlarged text. `empire_rendered` adds actual
Fastest8 admission, HQ action pages and simulated finger/selection/pause checks.
These remain desktop simulations; physical Android touch, Back, background and
resume require an attached device.

## Fresh content capture refinement (2026-11-17)

Exact-source content packets read typed fields in bulk, then inspect only text,
container and Resource lanes. Descriptor caching includes those inspection indices;
every live field, source hash, graph/byte budget and worker admission remains.
`empire_content_packet` additionally compares nondefault values across all seven
layouts with the original reflected codec and checks every live string bound.

Eight alternating same-process pairs measured median content capture of 50.218 ms
before and 37.792 ms after this refinement. The production six-faction fixture's
five callback samples measured 75.854–83.853 ms (median 79.654 ms); asynchronous
completion followed 574–609 ms later. Initial/latest synchronous barriers were
601.953/409.323 ms. These are pinned Linux source diagnostics under uncontrolled
host load; callbacks and barriers remain material stalls above one frame. Physical
Android performance remains unverified. The subsequent full Mini3D Linux product
passes 11 compiled acceptance stages with 940 production bytecode payloads identical
between normal and diagnostic artifacts. Its callback median is 100.285 ms
(95.000–113.515 ms), with 583.847/414.926 ms initial/latest explicit barriers. Source
and compiled samples are separate observations, not a controlled comparison. See the
[refinement report](../../audit/2026-11-17-empire-capture-refinement.md).

## Explicit checkpoint work reuse (2026-11-17)

[ADR 0211](../../architecture/decisions/0211-empire-explicit-checkpoint-work-reuse.md)
extends serial ownership with a bounded private exact-input proof, exact-source
typed content reads and guarded warm world reconstruction. This supersedes the
earlier statement above that shared persistence implementation remains unchanged;
the opt-in affects only the Empire writer. The original codec and rules/source
identity owners, default Store path, save format and durable boundary stay intact.

`empire_owned_writer` now includes the default/opt-in Store differential corpus:
84 paired durable-file/receipt comparisons, Unicode and typed containers, complete
plain-data admission, NaN/null collision refusal, depth64/65, stale CAS, alias/public
read mutation, text API independence, bounded-cache fallback for large valid input,
corruption in the older generation, external context/revision changes and retirement.
`empire_content_identity` additionally checks every nondefault stored scalar in all
seven admitted layouts and text beyond packet bounds against original reflection.
`empire_save_performance` proves typed identity and guarded reconstruction were
selected and a malformed supported capture preserves both files before valid retry.

Six alternating same-process pairs per scenario compare actual checkpoint calls
with the retained baseline and compare both generation files after every pair.
Median unchanged barrier: 387.057 → 296.017 ms; changed tick: 476.975 → 466.779 ms;
late resource mutation: 480.150 → 453.307 ms. These are pinned Linux source
diagnostics under uncontrolled host load, not physical-device or frame-budget
acceptance. The remaining costs are material. Compiled results and full evidence
are in the [explicit-barrier report](../../audit/2026-11-17-empire-explicit-barrier.md).

All 11 Mini3D compiled acceptance stages pass, with 940 identical production
bytecode payloads across normal/diagnostic builds. Four alternating compiled
baseline/candidate pairs also pass: latest-barrier median 417.860 → 320.518 ms
(about 23% lower). Source and compiled comparisons are separate; initial-save
cost and the remaining explicit/autosave stalls are not frame-budget passes.
