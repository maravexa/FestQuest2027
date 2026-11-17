# Empire explicit checkpoint barrier — 2026-11-17

Baseline persistence: `33b70c7c`. Integrated on Xena `main` after concurrent Arena
and shared-menu commits through `2c2d1993`; their sources and pending reward work
were preserved. Pinned engine: `4.7.2.stable.official.ed1daf0bf`. No hosted CI.
Evidence root: `/home/mara/Documents/Codex/2026-11-16/task-11/`.

## Finding and change

The retained ~415 ms compiled barrier was not dominated by filesystem replacement
for an unchanged checkpoint. A source phase probe measured 380.205 ms total:
78.379 ms complete native-input admission, 101.140 ms JSON normalization,
15.652 ms fresh generation reads/hashes, 8.885 ms normalized comparison, plus
fresh content identity and world capture. It still synchronously proved durability.

[ADR 0211](../architecture/decisions/0211-empire-explicit-checkpoint-work-reuse.md)
records the accepted work reuse:

- Only the serial Empire writer opts into a bounded private exact-input proof.
  Complete plain-data validation, both disk reads/hashes and all CAS/envelope checks
  precede exact JSON equality. On a miss, the encoding is reused for normalization.
- Fresh typed reads use existing exact-source/layout/compiled-provenance gates for
  seven resource layouts, retaining reflection for unknown/dynamic/reloaded schemas.
- Warm explicit capture uses the already guarded world packet and validated
  reconstruction, retaining canonical fallback and refusing supported malformed
  packets. Successful capture avoids a redundant metadata-prime traversal.

The original world codec and rules/source identity owners remain unchanged.
Schema, identity JSON, checksums, 8 MiB durable limit, cadence, two retention roots,
flush/verify/rename, terminal settlement and synchronous return boundary stay.
No filesystem fsync or new power-loss guarantee is claimed. Other games keep the
Store's default path and generic writer. Proof text is limited conservatively to
`MAX_BYTES / 4` characters; larger valid input uses ordinary normalization.

## Controlled source comparison

`barrier-full-packet-matched/summary.json` and `output.log` retain six alternating
same-process pairs per scenario using actual `Session.checkpoint()` calls, a
production six-faction world (1,858 resources; 1,033,017-byte payload), the same
receipt/content identity, separate Stores with identical bindings, and a retained
baseline capture/identity/Store. Both durable generation files are compared after
every pair. All comparisons pass; zero failures.

| Scenario | Baseline median | Candidate median | Median paired delta |
| --- | ---: | ---: | ---: |
| Unchanged checkpoint | 387.057 ms | 296.017 ms | −92.325 ms |
| Changed tick | 476.975 ms | 466.779 ms | −14.878 ms |
| Late resource amount mutation | 480.150 ms | 453.307 ms | −22.207 ms |

This is about a 24% reduction for the unchanged barrier. These are local Linux
measurements under uncontrolled host load. Changed writes retain their full durable
work. Cache-only experiments improved unchanged input but sometimes regressed
changed writes; they were not accepted alone. The combined implementation above
also reduced the changed scenarios in the retained paired experiment.

## Verification

- `barrier-verified/results.json`: all 14 shared persistence, Empire identity/packet,
  owned-writer, production performance, world/session restart, TCG checkpoint and
  strict threaded teardown selectors pass; zero errors or source drift.
- The existing `empire_owned_writer` selector includes 84 default/opt-in durable
  byte/receipt comparisons. It covers Unicode, typed arrays/StringNames, numeric
  precision, insertion order, unsupported values, warmed NaN/null collisions,
  cycles/depth64/65, stale CAS, alias/caller/public-read mutation, JSON API
  independence, cache-size fallback, older-generation corruption, external changes
  and retirement. No shared runner/catalogue change was needed.
- Every nondefault stored scalar in the seven typed layouts and long text beyond
  packet bounds matches canonical reflected identity. Existing all-card/nested
  mutation, unknown/dynamic, source reload and compiled admission checks pass.
- Production performance asserts typed identity and world reconstruction selection;
  malformed supported capture preserves both generation files, then valid retry
  succeeds. Changed live content remains refused before publication.
- `barrier-main-checks/results.json`: the three modified behavior fixtures pass on
  actual shared `main`, with no source drift. `barrier-main-parse/output.log`:
  1,421 scripts checked, zero new or known-broken failures. TCG documentation and
  `git diff --check` pass.

The broader `barrier-final-contracts` run additionally exposed a pre-existing
`tcg_session_recovery` failure: stale-callback/coalescing assertions followed by a
missing `scheduling_frames` key and timeout. `barrier-tcg-baseline` reproduces the
exact same log SHA256 `d086c35efa2db32ef6a03346b18f243d283968e1581c86853d7fc88619eb23fa`
on unchanged baseline source. This is not reported as a passing check or silently
repaired in this scoped persistence change. Existing deck layout failures recorded
in the teardown report remain separate.

## Compiled product

`barrier-build-results.json`: clean local import and normal/diagnostic Mini3D Linux
exports pass. The first import encountered ten dependency-MD5 cache errors
(`barrier-product-import.log.initial-failed`); a subsequent clean import passed.
That initial failure is retained and is not counted as successful evidence.

`barrier-product-acceptance/results.json`: all 11 compiled stages pass, including
normal launcher/native close, provenance, real Play/pause/Resume, three-process
world continuation, four-process terminal settlement and production save profiling.
All 940 production bytecode payloads match between normal and diagnostic products;
advertised asset/provenance references resolve. No production sources, artifacts
or verifier tooling changed during acceptance. The compiled persistence/test sources
match the files integrated on main (`barrier-final-sources.json`); the build is a
frozen baseline plus this scoped change, separate from concurrently edited menus
and rewards, which were checked in the actual-main parser/behavior run above.

The compiled profile selects 989 typed definitions, guarded world reconstruction
and exact-input no-op. Latest explicit barrier: 325.938 ms; initial: 580.271 ms.
The latest Store cost is 151.873 ms: complete admission 82.183 ms, native input
encoding 54.328 ms, fresh disk reads/hashes 14.859 ms and exact comparison 0.459 ms;
normalization is zero for this exact repeat. Typed identity remains fresh at
75.603 ms. Autosave callback samples remain 105.955–116.923 ms (median 112.067 ms),
with worker completion observed separately 483.916–525.649 ms later. These are
separate diagnostics rather than costs to add together.

`barrier-compiled-pairs/results.json` adds four alternating fresh-process pairs
against the retained baseline compiled diagnostic product, using the same six-faction
fixture (1,858 resources; 1,032,961-byte payload in both products) and independent
isolated profiles. All eight runs pass compiled provenance, existing admission/
durability checks and candidate fast-path assertions. This is a process-level
performance comparison, separate from the exact two-generation same-world proof
in the controlled source experiment above.

Compiled latest-barrier medians: **417.860 ms baseline → 320.518 ms candidate**
(about 23% lower); median paired delta −101.235 ms. Baseline range 413.085–427.167 ms;
candidate range 304.188–332.995 ms. Initial-barrier medians: 634.529 → 596.678 ms;
one initial pair regressed by 14.537 ms, so no consistent initial-save win is claimed.
Raw runs, artifacts' SHA256 values, errors and profile isolation are retained.

## Bounded residual investigation

A follow-up against `b8231755` investigated the remaining ~321 ms barrier and
stopped after two isolated prototypes. No additional production code was accepted.
Evidence: `residual-results.json`, `residual-dispatch/` and `residual-unsorted/`
under the evidence root above. Committed persistence/test hashes remain unchanged.

The unchanged compiled checkpoint performs no replacement write. Its measured
151.873 ms Store phase contains full input validation (82.183 ms), native JSON
encoding (54.328 ms), both fresh disk reads/hashes (14.859 ms) and comparison
(0.459 ms). Fresh identity takes another 75.603 ms. The remaining roughly 99 ms
includes world capture/reconstruction and coordinator checks; this residual is
arithmetic, not a separately isolated phase measurement. The cost is predominantly
fresh CPU work required by the current synchronous contract. These observations
do not establish an irreducible filesystem-durability floor.

A request-local content census found 989 visits to 989 distinct Resources, all
using admitted typed layouts. Memoizing repeated definitions within a request
therefore offers no reuse in the production fixture. Caching values across requests
would conflict with detecting direct live content mutation.

Each prototype used six alternating same-process checkpoint pairs per scenario
against unchanged `b8231755` Store behavior. Both generation files and revisions
matched after every pair; the probes exited cleanly with zero failures. The table
reports median **paired** candidate-minus-baseline elapsed time, not subtraction
of separately calculated medians; host load remains uncontrolled.

| Prototype | Unchanged | Changed tick | Late resource mutation |
| --- | ---: | ---: | ---: |
| Check container types first in plain-data validator | −2.010 ms (4/6 faster) | −17.031 ms (5/6 faster) | −8.202 ms (4/6 faster) |
| Unsorted private input encoding; persisted JSON still sorted | −3.421 ms (4/6 faster) | +3.910 ms (1/6 faster) | −3.855 ms (4/6 faster) |

The validator-only microbenchmark improved by a median paired 7.343 ms over twelve
pairs, but the target unchanged barrier had little consistent end-to-end benefit.
Unsorted input encoding saved only about 1–3 ms in its own phase and regressed
changed-tick saves in five of six pairs. Neither justifies changing the current
implementation or sorted-input proof contract for the remaining material stall.
These discarded prototypes were not submitted to compiled/device acceptance and
are not reported as production gains.

The current safety requirements remain: reread mutable content, validate the full
candidate (including unsupported values, finite numeric limits and depth), read/hash
both retention roots, enforce CAS/retirement, and return only a completed durable
result. A substantial further reduction would need a separately designed and
verified implementation, such as native validation/serialization or a nonblocking
save API whose completion still gates close/settlement. Neither was implemented or
validated here. Further iteration stops at the verified ~321 ms result; no checks
were bypassed and no new latency claim is made.

## Remaining limits

Hundreds of milliseconds of explicit synchronous work remain, including full input
admission and fresh content/world capture. Autosave still has a material callback
stall. These checks do not establish a 16.7 ms frame-budget pass, physical Android
latency/touch/controller/thermal acceptance, cross-product portability or power-loss
durability. No APK, release, publication, hosted workflow or player-profile mutation
was performed. The earlier project-level teardown fix continues to pass strict
source lifecycle checks; upstream native allocation identity remains unproven.
