# Mini-game foundation reconciliation — 2026-11-09

This is a dated inspection and measurement of committed `main`
`4def3d4881ea384c9087670ea9ad9489475e9141` (Integrate minigame session recovery
and Android fixes), not a completed core-acceptance claim. The working tree was
clean at inspection. Only this report and the
[active plan](../plans/mini-game-foundation-refactor.md) are changed by this work.
No implementation batch, commit/push, export, release, personal-profile migration
or remote tracker update was performed.

## Reconciliation findings

The old plan mixed initial backlog with nine verified milestones and repeatedly
described now-committed code as isolated/uncommitted. The active plan now records
current outcomes, outstanding acceptance and unstarted choices. Historical detail
is retained in Git and ADRs 0142–0153; no accepted decision was rewritten.

- **Recovery exists within supported boundaries.** The shared two-generation store,
  asynchronous detached writer, local TCG Quick Play/graded Campaign/tutorial
  checkpoints and Elements resolved-command recovery are implemented. Production
  TCG command boundaries include timed play/direct volleys, strict verifier reuse,
  32-command rebasing and snapshot fallback. Tutorial uses engine/director
  snapshots. None restores an arbitrary suspended coroutine or LAN match.
- **Several original follow-ups are already implemented.** Portable build identity,
  transactional local settlement, Elements chunk retention/cleanup and cooperative
  materialization, compact event rows, exact numeric/state comparison, autosave
  accounting/coalescing and the private baseline cache must not be proposed as
  absent features. The measured latency problem remains despite those changes.
- **Mounted provider routing is no longer the missing fixture.** ADR 0151 covers
  the actual host/editor close lifecycle, malformed/parented returns, stale/freed
  callbacks, ready-time close and priority/tie/lazy-unload behavior. Asset/rules
  conformance remains separate. The shipped reviewed-provider scaffold is disabled
  deliberately; independent enabled fixtures already exist.
- **Customization export is bounded.** The strict version-1 Elements data overlay
  rejects unknown fields and references existing assets. It is not the initially
  envisioned general mod package, private asset bundler or broad extension-data
  round trip. Expansion needs a schema/asset decision, not a completion label.
- **Finished championship entitlement is protected; active bracket recovery is
  unsupported.** ADR 0153 supersedes ADR 0152's standard/tournament reward
  exclusion. `tcg_postmatch_batch.gd` persists a frozen profile-bound reward plan
  before results, resumes Finish Rewards and atomically settles stats/championship
  count/currency/acquisitions with receipts. Partial background settlement and
  interrupted retirement retain duplicate protection. The bracket advances in
  memory. `_start_battle()` explicitly excludes `_tournament_active` from live
  recovery; the independent 8/16/32 bracket codec is still only a prerequisite.
- **Acceptance stays open.** Reproducible physical Android interruption/performance
  coverage, asset/editor/presentation matrix, native long-replay budgets, explicit
  corruption repair and Windows prerequisites remain gaps. Earlier Android user
  feedback is useful product evidence, but the headless checks here do not supply
  a physical-device recovery/performance matrix. IconsTD/Empire implementation
  remains behind the existing core gate.

Owning sources include
[`tcg_session_coordinator.gd`](../../icons_tcg/scripts/persistence/tcg_session_coordinator.gd),
[`tcg_main_controller.gd`](../../icons_tcg/scripts/tcg_main_controller.gd),
[`tcg_postmatch_batch.gd`](../../icons_tcg/scripts/persistence/tcg_postmatch_batch.gd),
[`tcg_tournament_snapshot_codec.gd`](../../icons_tcg/scripts/persistence/tcg_tournament_snapshot_codec.gd),
the [provider contract](../../shared/util/tcg_ruleset_provider.gd), and
the [Elements coordinator](../../mods/iconic_elements/scripts/recovery_coordinator.gd).
The [TCG selector matrix](../games/icons-tcg/verification.md) owns checked scopes.

## Measurement conditions and reproduction

Pinned Godot `4.7.2.stable.official.ed1daf0bf`, Linux x86-64, AMD Ryzen 7 1700
(8 cores/16 logical CPUs). The editor archive SHA-256 matches the repository's
reviewed `cadd3204e728a35d3f13adb7fd0d7902636b79f6b95c40c265eb73b6c35329e4`.
All 8,484 tracked files have provenance hashes, including the committed
Elements extension descriptor and native binaries. No source assets or model
references were stripped. The existing `.godot` cache was copied to the disposable
project; this is a warm asset/import-cache measurement, not a clean-import proof.

Three sequential runs of the four existing mounted UI selectors each use fresh
writer/reader processes and disposable XDG profiles. No engine/export jobs were
run concurrently by this task. Desktop load was uncontrolled (initial 1/5/15-minute
load 2.28/2.58/2.77), with no CPU pinning or power/thermal control. Timings are elapsed
wall-clock intervals, including descheduling, rather than CPU-cycle measurements.
No rendering/GPU, touch/input-latency, Android or frame-rate claim follows.

Run from an unchanged, normally imported project with the pinned engine:

```sh
python3 tools/run_tcg_contract_checks.py \
  --godot /home/mara/.local/opt/godot-4.7.2/godot \
  --checks tcg_live_journal_restart tcg_live_journal_timed \
    tcg_live_journal_performance tcg_live_journal_autosave \
  --timeout 180 --output /absolute/new/ui-run-1
```

Repeat with new output directories for runs 2 and 3. The runner retains exact
commands, strict logs, source hashes and fresh-process parity. Snapshot Git metadata
is unavailable by design; `snapshot-manifest.json` binds the unchanged files to
the clean original HEAD. Original checkout imports and personal profiles are not
written. All logs/data, the summarizer and machine conditions are retained in
`/home/mara/Documents/Codex/2026-11-09/task/reconciliation/`.

The short fixture has 61 runtime cards and times spawn/draw/direct-volley paths.
The long fixture uses two 30-card `tf_scraphopper` decks, seed 9123456, Instant
animation, forced human first and 10,000 HP. It executes 33 real UI end-turn/AI
handoffs; event rows grow from 1,137 at step 32 to 1,174 at step 33. The segment
rebases to one entry at step 33; it does not bound total event history. This is
an intentional history-growth stress fixture, not a sample of ordinary match
duration. Startup saves, profile setup and teardown are outside action timings;
startup autosave is drained and recorded separately in the autosave case.

## Current TCG results

All four mounted selectors pass in all three runs (24 processes), with zero
strict-log errors and unchanged executable sources. Each fresh-process reader
verifies exact state and no duplicate progression/reward. Both long cases
retain verified-manager reuse at rollover. All 99 measured autosave actions
submit and complete exactly one non-no-op job with one scheduling frame.

Milliseconds below. Each range is across three runs of the same fixture.
The within-run p95 uses nearest rank over all 33 ordered growth steps; it
retains startup/first-action and rollover rather than discarding outliers.
Those correlated growth steps are not an independent latency distribution.

| Autosave-only metric | Per-run mean range | Per-run p95 range | Step 33 median (range) |
| --- | ---: | ---: | ---: |
| UI action wall time | 300.854–303.708 | 444.970–465.996 | 447.598 (444.970–465.996) |
| Journal callbacks, main-thread elapsed | 238.031–240.431 | 294.018–304.329 | 402.536 (401.674–423.851) |
| Cumulative autosave main-thread work | 95.766–96.392 | 111.344–118.649 | 169.639 (161.237–172.154) |
| Whole-queue wait after action | 215.282–217.331 | 228.797–241.594 | 329.593 (311.686–340.596) |
| Capture-to-observed durability | 155.470–156.365 | 173.026–179.709 | 269.046 (252.523–278.023) |
| Worker store elapsed, nested | 51.340–52.403 | 58.862–65.722 | 89.492 (81.280–92.811) |
| Pre-capture scheduling, nested in queue | 59.830–60.986 | 67.686–70.914 | 60.574 (59.194–62.586) |

The largest action wall interval across the autosave runs is 1124.188 ms (first action); it is not hidden by the step-33 summary. The largest journal
callback sum is 423.851 ms.

| Other matching scopes | Median across runs | Range |
| --- | ---: | ---: |
| Untimed spawn journal | 223.630 | 218.325–247.946 |
| Untimed volley journal | 179.551 | 162.599–185.174 |
| Timed spawn journal | 229.462 | 222.122–241.515 |
| Timed volley journal | 238.701 | 229.132–239.965 |
| Manual-loop step-33 journal | 409.058 | 408.357–416.329 |
| Manual-loop step-33 synchronous barrier | 250.485 | 250.326–260.539 |

The manual barrier is a separate experiment from autosave-only queue wait.
Short untimed/timed barrier totals range 198.615–206.576 ms.

Run 2 autosave step 33 gives a coherent phase example: preparation 175.771 ms
(42.983 ms live snapshot; 131.021 ms rebase), completion 226.765 ms
(40.668 ms live snapshot; 169.227 ms detached validation; 11.141 ms export,
plus bookkeeping). Rebase includes 45.013 ms canonical copy, 44.765 ms
comparison, 23.886 ms baseline JSON cache creation and 11.674 ms depth proof.
Detached validation includes another 40.003 ms codec capture, 41.221 ms
comparison, 46.667 ms plain copy and 25.331 ms JSON. These are nested
attribution windows, not additional totals. Export-only optimization cannot
remove the larger fresh-history traversal/copy/verification costs.

The measured headless main-thread costs remain hundreds of milliseconds.
This confirms an open performance gate; no mobile/frame-budget acceptance
or new optimization is claimed.

## Timing meanings

- **Journal callbacks:** synchronous main-thread preparation plus completion
  snapshot/verification/export, already contained within action wall time.
  Do not add them again to the action total.
- **Action wall time:** UI handoff plus live AI/engine work, callbacks and any waits
  to reach a safe human boundary. It is not solely recovery or uninterrupted CPU.
- **Cumulative autosave main-thread work:** fresh capture, validated handoff and
  finish/join windows across every job for the action. Trivial dispatcher/cleanup
  work outside those windows is excluded. It is separate from journal callbacks.
- **Queue wait:** elapsed await after reaching the action boundary until all
  pending/queued/writer work drains. It includes frame scheduling, main-thread
  autosave work, worker work and polling. It is not a main-thread stall duration.
- **Observed durability:** starts at autosave capture, so excludes pre-capture
  scheduling but includes worker execution and polling. **Worker total** is the
  nested store elapsed interval, not pure disk I/O or worker CPU time.
- **Manual barrier:** synchronous drain/fresh capture/validation/commit/acknowledgment
  at an explicit checkpoint. It is main-thread blocked elapsed time and is measured
  separately from the autosave-only queue. Nested capture/match/store/validation
  stages must not be summed with their parents.

## Historical comparison

Session9's 2026-11-03 final sample used the same engine and byte-identical mounted
benchmark scripts. The match engine, command journal, store and writer hashes also
match; the snapshot codec/coordinator and UI/profile consumers have later changes.
Both long fixtures contain exactly 1,137/1,174 events. This permits descriptive
comparison of matching scopes, not causal speedup/regression attribution under
uncontrolled load. The old evidence HEAD was `3267bfd5` plus dirty implementation,
not an execution of clean `3267bfd5`; its source manifest identifies that code.

| Matching step-33 scope | Session9 final sample, 2026-11-03 | Current median (three-run range) |
| --- | ---: | ---: |
| Autosave journal callbacks | 385.156 ms | 402.536 ms (401.674–423.851) |
| Cumulative autosave main-thread work | 160.181 ms | 169.639 ms (161.237–172.154) |
| Autosave whole-queue wait | 309.163 ms | 329.593 ms (311.686–340.596) |
| Manual-loop journal callbacks | 384.034 ms | 409.058 ms (408.357–416.329) |
| Manual synchronous barrier | 237.481 ms | 250.485 ms (250.326–260.539) |

Do not compare these with the earlier 168,551-byte synchronous-store microbenchmark,
the enriched 32-stance synthetic journal, event-encoder component timings or
Elements native replay as if they measured the same operation. Earlier session7
last-job timings were not cumulative multi-job work; current cumulative counters
are the correct scope. Historical failed runs and the unexplained dummy-texture/RID
failure remain preserved; current passing runs do not explain or close that defect.

## Focused verification and component measurements

Nine additional selectors pass with zero strict-log errors and unchanged
executable sources. Together with the mounted UI cases, this is 13 distinct
selectors; this targeted run does not repeat the historical 43-selector suite.

| Selector | Fresh result and scope |
| --- | --- |
| `championship_rewards` | Pass. Paired restart, ten frozen spins, bounty/Losers guarantees, failed final transaction, actual Finish Rewards routing and duplicate protection. |
| `reward_batch_restart` | Pass. Paired recoverable result/reel batch interruption and completion. |
| `tcg_tournament_checkpoint` | Pass. Paired standalone bracket codec/RNG/next-AI outcome; no production active-bracket restore. |
| `ruleset_host_lifecycle` | Pass. Mounted provider route/editor ownership, close timing, stale callbacks, malformed returns and routing/unload. |
| `tcg_snapshot_operations` | Pass. Exact specialized snapshot traversal/copy and budgets. |
| `tcg_journal_export_cache` | Pass. Privately owned baseline cache, parity, isolation and rejection. |
| `android_feedback` | Pass. Isolated reward/deck save boundaries and headless UI geometry; no physical Android runtime. |
| `tcg_journal_performance` | Pass. Enriched 32-stance component fixture with strict replay parity; excludes mounted UI/store flush. |
| `elements_recovery_performance` | Pass. 2,048 unique accepted native configure commands, chunk publication, cancellation/profile guards, corruption and subsequent-action parity. |

The TCG component benchmark reports initialization separately; no store flush is measured:

```text
JOURNAL BEGIN usec=123495
JOURNAL PREPARE mean_us=59389 max_us=65694 p95_us=64833
JOURNAL CAPTURE mean_us=101267 max_us=114298 p95_us=110197
JOURNAL EXPORT mean_us=9912 max_us=11281 p95_us=10861
JOURNAL REPLAY32 usec=1957392
```

Those per-stage p95 values cannot be summed into a p95 of their sum.
No component result substitutes for the mounted action/barrier results.

Elements uses two 128-card decks, seed 2027, and unique accepted configure
commands to isolate journal growth. It is synthetic rather than ordinary
combat. Each row below is one observation, not a repeated latency estimate.

| Commands | Full payload / manifest bytes | Full export + store ms | Incremental save ms | New blob bytes |
| ---: | ---: | ---: | ---: | ---: |
| 32 | 12256 / 613 | 6.423 | 5.863 | 0 |
| 128 | 30784 / 887 | 15.792 | 5.953 | 6330 |
| 512 | 104896 / 1979 | 56.673 | 7.136 | 6330 |
| 2048 | 401544 / 6348 | 212.292 | 10.997 | 6330 |

At 32 commands the failure-injection step already wrote the chunk before the
manifest failed, so the measured retry reuses it (zero new bytes). The later
samples each publish a new unique 6,330-byte chunk.

Cooperative complete restore takes 20.823 seconds for the 2,048-command
fixture. This is end-to-end elapsed recovery, including yielded work; it is
not one main-thread stall. The fixture does not measure the longest individual
native call or a rendered frame budget. Incremental-save improvements do not
make linear native reconstruction bounded. The historical 18.538-second
session4 result remains a separate source/conditions sample, not a controlled
speedup comparison.

## GitHub CI at this commit

- [Iconic Elements engine integrity](https://github.com/maravexa/FestQuest2027/actions/runs/42568719046):
  success, completed 2026-11-09 05:45:18 UTC.
- [Shared game contracts](https://github.com/maravexa/FestQuest2027/actions/runs/42568719091):
  failure, completed 05:42:59 UTC. Selection passed. All four `tcg`, `td`,
  `elements`, `mini_games` jobs failed installing the pinned editor after repeated
  HTTP 504 download responses (`curl` exit 22). Their test steps were skipped;
  missing-artifact upload failures followed. This is an unavailable-prerequisite
  result, not passing behavior evidence or an observed contract assertion failure.

Local focused runs do not replace those CI jobs or full exported-product checks.
No CI configuration, install source, engine pin, infrastructure or release was
changed, and no workflow rerun was requested. CI JSON/job details and the failed
logs are retained with local evidence.

## Decision boundary

Recommended choices and tradeoffs are in the active plan: TCG latency/ownership
design first for the measured stalls; physical Android acceptance for confidence
with little architecture change; active tournament recovery for new capability;
asset/editor/presentation conformance for closing the core gate. Elements native
restore work is a separate performance choice. All are proposals. Mara must choose
the next batch before implementation starts; no downstream gate or task was closed.
