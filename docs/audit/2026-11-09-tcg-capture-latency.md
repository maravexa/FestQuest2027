# TCG capture-latency batch — 2026-11-09

Status: bounded implementation verified; performance/core acceptance remains open.
Baseline is committed `main` `4def3d4881ea384c9087670ea9ad9489475e9141`.
This batch is an uncommitted patch on that baseline. Mara selected capture latency
from the [reconciled plan](../plans/mini-game-foundation-refactor.md); no other
implementation batch, CI repair, release or data migration was performed.

## What changed

- [`tcg_command_journal.gd`](../../icons_tcg/scripts/persistence/tcg_command_journal.gd)
  now compares the completed live/replay state and builds its canonical detached
  copy in one bounded traversal. Both prefixes/types, deep data, exact numeric
  semantics, ordered arrays and shared budgets retain the independent comparator
  and generic copier as verification oracles. Neither input is mutated.
- At rollover, exact fresh continuity proof permits reuse of the private accepted
  canonical graph. New root/row shells receive the freshly validated timestamp
  strings. Later captures replace their private graphs and cannot mutate the
  retained baseline. Export remains detached; baseline JSON and native-depth proof
  are still computed and timed. No live history is cached, shortened or trusted
  by event count, length or revision.
- Private resume retains the canonical graph already computed for its replay
  digest. Public replay results and wire schemas remain unchanged. The fixed
  prefix copier uses shallow row copying only after validation; overflow always
  uses the bounded traversal.
- A TCG-only installed compatibility policy preserves baseline saves despite the
  persistence source changes. Actual source provenance remains the actual hashes.
  No live engine/resource objects are sent to storage workers.

[ADR 0161](../architecture/decisions/0161-tcg-fused-canonical-verification.md)
owns the final design. [ADR 0160](../architecture/decisions/0160-tcg-owned-snapshot-normalization.md)
records the superseded in-place experiment and retained exact compatibility policy.
No earlier accepted ADR was rewritten.

## Like-for-like UI measurements

Pinned Godot `4.7.2.stable.official.ed1daf0bf`, Linux x86-64, Ryzen 7 1700,
16 logical CPUs. The same imported assets and byte-identical UI fixture scripts
are used. Three sequential before and three sequential final after runs each use
fresh writer/reader processes and disposable XDG profiles. No concurrent Godot or
export job was started by this task. Desktop load, CPU clocks and thermals were
uncontrolled: the initial baseline load was 2.28/2.58/2.77; final-run start was
4.31/3.78/3.57. Results are descriptive elapsed wall-clock intervals, including
possible descheduling, not CPU-cycle or physical-device measurements.

The long fixture is unchanged: two 30-card Scraphopper decks, seed 9123456,
Instant animation, human first, 10,000 HP and 33 real UI end-turn/AI handoffs.
Event counts are 1,137/1,174 at steps 32/33. All twelve before/after long writer
cases finish with the exact same authoritative digest:
`02563c0de5c38d20742a117cea37407dab6447046f021ec744255bf2b925313b`.
Each reader verifies exact fresh-process restoration with no duplicate progression.
All 99 final measured autosave actions submit and complete one non-no-op job with
one scheduling frame. Startup autosaves are drained/accounted separately.

Milliseconds below are medians of each run's step-33 sample, with the final
three-run range. Journal time sums preparation and completion callbacks; it is
not one uninterrupted stall. It is already contained within action wall time.
Autosave main-thread work sums measured capture/handoff/finish windows. Queue wait
includes scheduling, remaining main-thread work, worker execution and polling;
it is not a main-thread stall or pure disk latency. The manual barrier is a
separate experiment and includes fresh capture/validation/drain/commit.

| Scope | Baseline median | Final median (range) |
| --- | ---: | ---: |
| UI action wall time | 447.598 | 383.362 (377.572–417.516) |
| Journal callbacks (two main-thread windows) | 402.536 | 336.846 (332.261–359.749) |
| Cumulative autosave main-thread work | 169.639 | 167.510 (163.523–181.084) |
| Whole-queue await after action | 329.593 | 335.118 (312.042–357.606) |
| Separate manual journal callbacks | 409.058 | 335.286 (332.535–351.568) |
| Separate synchronous checkpoint barrier | 250.485 | 257.352 (252.936–263.344) |

Turn-33 journal callback time is about 16.3% lower in these samples.
Across all 33 growth steps, the autosave-case journal mean ranges
238.031–240.431 ms before and
224.523–227.759 ms after;
nearest-rank p95 ranges are
294.018–304.329 and
285.768–329.660 ms.
The correlated growth steps are not an independent latency distribution; first
action and rollover are retained. The largest final action wall interval is
1127.501 ms; the first-action cost remains.

A fresh adjacent baseline recheck measured autosave/manual step-33 journal work
at 405.888/393.039 ms, autosave main-thread work at 166.017 ms, queue wait at
316.834 ms and manual barrier at 240.843 ms. It supports the same order of cost,
but does not remove uncontrolled desktop variance. No autosave/queue/barrier
improvement is claimed. Avoid interpreting the journal reduction as a total UI
or Android speedup.

A coherent final sample attributes about 63 ms to fused comparison/copy instead
of about 88 ms to the old separate comparison/copy windows. Retained rollover
row/root copying takes about 2.6 ms instead of roughly 45 ms of full canonical
copying. Fresh snapshots, comparison, JSON and depth proof still cost time;
phase windows are nested and must not be added to their parent totals. Exact
per-run/per-action phases, worker and scheduling times remain in measurements.json.

## Resume preparation measured separately

Three alternating baseline/current fresh processes resume the same pre-parsed
baseline-written, one-entry rebased journal. Median `Journal.resume` elapsed time
is 488.924 ms before (473.861–512.622) and
460.591 ms after (452.586–469.947).
This includes validation, detached replay and baseline preparation. JSON file
reading/parsing, autoload startup, menu mounting and complete product resume are
outside this probe. No work was hidden by treating those scopes as equivalent.
The new private replay reuses an existing canonical result rather than adding a
resume-only normalization pass.

## Save compatibility and correctness

[`recovery_compatibility.tres`](../../icons_tcg/data/recovery_compatibility.tres)
binds the exact complete new implementation identity
`8328bf1c23bc1e480512efe2bb05f5bd34d53479cdec81d4992f6263293a709c`
to baseline compatible rules identity
`ca2aa9bceadd1863f7bb3f7fbb810b01bb47d37bd6152c28aedb23cd3199335c`.
The resolver validates policy shape/checksum/digest grammar and duplicate anchors.
An unknown or changed implementation retains its own identity; it cannot inherit
this alias. Engine/build/content/card/version guards and corruption preservation
remain strict. The trusted installed Resource is a preload dependency, not a save-
provided path. Its own anchor excludes the policy data to avoid a circular hash;
this is installed-product trust, not protection against hostile product replacement.

All six cross-baseline cases pass: baseline writer/new reader and new writer/
baseline reader for the existing authoritative checkpoint, command-journal and
actual UI restart fixtures. These cover real subsequent randomized combat/AI,
terminal and special commands, exact state, ordering and no duplicate effects.
This establishes equivalence to this baseline within the checked contracts;
older different build/engine/rules/content saves remain outside the alias.

## Verification and retained evidence

- 25 distinct selectors pass across the final stable six-selector focused
  suite, fifteen-selector regression suite and four mounted selectors repeated
  three times. Every run has zero strict-log errors and unchanged executable sources.
- Regression includes timed/direct-volley boundaries, Quick Play, Campaign,
  tutorial, terminal settlement, reward batching/championship, storage writer,
  provenance, event rows and cancellation/RNG checks. It is not every possible
  card interaction or arbitrary match mode.
- Six cross-baseline cases and six successful resume probes pass.
- Parser: 1262 scripts checked, 0 new failures, 0 known-broken. Python generator/platform tests: 15 pass.
- Exploratory candidate logs remain under candidate1-ui, candidate2-ui-1/2/3,
  focused-first/normalize/retained and candidate2-focused. The initial fused run
  caught a test variable-name collision and a real StringName-versus-String key
  construction defect; both were corrected before final acceptance. Its failed
  aggregate/source-stability record remains in fused-initial-failures. An initial
  resume probe compiled too early for autoload globals; the corrected delayed-load
  entry point is the accepted probe. The wrong-directory Python import invocation
  was corrected. None of these failed invocations is relabeled as passing.
- The historical headless dummy-texture failure remains unexplained; clean current
  tutorial runs do not close it. Physical Android rendering/lifecycle/performance,
  fresh exports, Windows prerequisites and full core acceptance remain unverified.

All evidence, exact commands, source manifests, raw profiles, stage timings and
summarizers are retained at
`/home/mara/Documents/Codex/2026-11-09/task/capture-latency/`.
`verification-summary.json` joins the final suites, cross-baseline tests, parser,
resume probes and common state digest. The original reconciliation evidence and
releases are untouched.

Reproduce the UI measurements in an unchanged, normally imported project with:

```sh
python3 tools/run_tcg_contract_checks.py \
  --godot /home/mara/.local/opt/godot-4.7.2/godot \
  --checks tcg_live_journal_restart tcg_live_journal_timed \
    tcg_live_journal_performance tcg_live_journal_autosave \
  --timeout 180 --output /absolute/new/ui-run-1
```

Repeat into fresh directories. Cross-baseline and resume harnesses are retained
alongside their inputs. Pure Python checks run from tools with
`python3 -m unittest test_recovery_build_manifest test_recovery_platforms`.
No CI configuration or release was changed, and no new workflow was triggered.
The earlier baseline Shared contracts download failure remains separate from these
local checks. This batch does not authorize another implementation scope or unblock
TD/Empire adoption; the performance and core gates remain open.
