# ADR 0149: Autosave accounting and headless investigation

Status: implemented and verified within the stated scope — performance/core acceptance open

Date: 2026-11-03

## Context

[ADR 0148](0148-compact-event-checkpoints-and-durability.md) reported whole-queue
autosave wait separately from the last job's blocked and observed times. It did
not measure cumulative main-thread cost across all queued jobs. The same milestone
retained a headless null-texture/RID error whose isolated retry passed without a
fix and whose cause remains unknown.

## Approved investigation scope

Instrument complete autosave episodes, retaining individual job/token identities
and all jobs contributing to queue drain. Report cumulative main-thread work,
elapsed queue wait, worker execution and observed durability separately. Nested
phase timings must not be added twice, and a last-job sample must not stand in
for the complete episode. Profiling must preserve existing request ordering,
barrier freshness, failure handling and persistence semantics.

Use bounded, isolated reproductions for the headless texture error, preserving
engine errors, process exits and cleanup evidence. A passing retry does not prove
a fix or identify a cause. Compare only supported lifecycle/teardown paths and
avoid introducing behavior changes merely to suppress an unexplained log.

## Accepted autosave scheduling change

The clean isolated baseline observed two submitted/two completed automatic jobs
and one semantic no-op on every turn, including the first. The trailing deferred
UI refresh queued the redundant job. Step 33 measured 370.688 ms cumulative
main-thread blocking and 675.618 ms whole-queue wait; across all 33 turns, means
were 207.269 ms blocked and 361.361 ms queue wait. Evidence is in
`/tmp/fq-session8-autosave-baseline-isolated`. The earlier approximately
373.800/671.361 ms profiling run overlapped a Store job and is not the isolated
baseline. The previous approximately 188 ms last-job figure omitted the other job.

Schedule automatic deferred flush at the next process-frame boundary so command
completion and its trailing UI requests can coalesce before capture. Capture is
still fresh and mandatory; this is not a timer/debounce, revision cache or stale
snapshot shortcut. Preserve generation tokens, failure handling and synchronous
pause/terminal/teardown barriers. A genuinely later mutation remains a fresh job.
Measure the added frame latency as part of whole-queue durability time.

## Corrective repaint/save-intent separation

The first final-UI run still produced two jobs and one no-op per turn despite
the one-frame scheduling change. The traced sequence coalesced command completion
and refresh in frame 14, began flush in frame 15, then received a cosmetic
face-hit completion refresh after handoff in that frame. Preserve this failed
performance result; the scheduling change alone did not establish coalescing.

The confirmed sole late-frame stack is `_on_face_hits_finished` → presenter
`_refresh_all` → controller `_refresh_all`; evidence is retained at
`/tmp/fq-session8-autosave-origin-trace`. Add a callback only for this confirmed
cosmetic `_on_face_hits_finished` route. Keep normal `_refresh_all`
and actual presenter/resolver refreshes as genuine recovery-save intents. Shared
queued repaint accumulates save intent with logical OR before any already-queued
early return. Flush snapshots and clears the queued flags, repainting normally
and requesting a checkpoint only when at least one genuine intent was present.

Verify cosmetic-only repaint creates no job, and both cosmetic-then-genuine and
genuine-then-cosmetic ordering retain the real save. This is not permission to
classify other callbacks as cosmetic, skip authoritative captures, or change
tutorial/untracked flows. Integrated evidence remains required before claiming
the duplicate job is resolved.

The corrected four paired UI selectors pass with unchanged sources and no errors.
Every one of the 33 autosave turns produces exactly one durable non-no-op job with
one frame of scheduling, and fresh-process recovery matches exactly. Turn-33 queue
wait measures 352.936 ms versus the clean baseline's 675.618 ms; cumulative
main-thread work measures 173.168 versus 370.688 ms. The action still costs
538.437 ms overall, including 177.690 ms preparation and 318.607 ms capture work.
These scopes are distinct, and performance acceptance remains open.
Across 33 turns, mean cumulative main-thread work falls from 207.269 to 99.657 ms
and mean queue wait from 361.361 to 215.253 ms. Turn-33 scheduling contributes
53.507 ms within queue wait. Its 496.297 ms journal callbacks are separate from
autosave accounting, not an additional job or a claimed frame budget.

The earlier 66-assertion failed run remains evidence that one-frame scheduling
alone was insufficient. All 33 broad-suite selectors pass without engine errors,
timeouts or source changes; together with four stable paired UI selectors, all
37 distinct selectors pass. This verification does not close the unresolved
headless texture investigation or establish device performance.

## Store-owned prepared commit job

`prepare_commit` constructs the complete candidate, validates it and detaches it
on the main thread before thread start. The Store owns only the private plain
record, validated depth, expected revision and receipt mode. An explicit
IDLE/READY/RUNNING state guard permits one consumption; cancellation is allowed
only while READY. The caller supplies no trusted borrowed proof or validation
token, and the worker receives no payload arguments to reinterpret as trusted.

The worker consumes that owned job while retaining both-slot reads/hashes, CAS,
schema/corruption checks, normalization and atomic publication. Public ordinary
commit retains its normal validation contract. The threadless path consumes the
same prepared job. Test one-time consumption, READY cancellation, invalid-state
calls, error cleanup, mutation isolation and parity with ordinary commits.

The implemented state guard is mutex-protected. Public reads/commits report BUSY
while a prepared job is pending or running; cancel, replacement and double
consumption are rejected in RUNNING. Error exits clear the job so a new validated
payload can retry. Worker validation timing is zero because complete validation
already occurs inside main-thread submission; do not report it as eliminated
total validation cost.

Preserve a clean instrumented baseline and immutable texture-reproduction source
copy before implementation. No texture repair is approved by the autosave/storage
design; that investigation remains separately evidence-driven.
Prior accepted ADRs, measurements and denial records
remain preserved. Performance/core acceptance stays open; downstream TD/Empire
implementation remains blocked.

## Bounded texture investigation

The immutable-source reproduction ran five cycles comprising 15 tutorial processes with no engine error or
RID leak and no changes across 1,244 recorded source hashes. It did not reproduce
the earlier null-texture/RID failure. No texture repair was made, and the original
cause remains unresolved. Passing these cases bounds only the tested conditions;
it must not be presented as a fixed or disproven defect.

Prepared-job isolated Store/Writer/cleanup checks pass, including actual-thread
RUNNING-state rejection, failure cleanup/retry and deep/caller mutation isolation.
Corrected isolated UI results are recorded above. The updated full stripped Linux
product passes 24 stages, including 21 runtime phases, without engine errors or
leaks. Android passes six unsigned build/static stages with matching source/native
provenance; device runtime remains untested and Windows prerequisites remain
blocked. Fifteen Python checks pass. Reports are retained in task-workspace
`verification/session8/linux-export/`, `android-static/` and `python-tests.json`.
The parser passes all 1,243 scripts with zero failures. Combined verification is
recorded in `verification/session8/combined-verification.json`; UI measurements,
baseline, failed intermediate run and traces remain alongside it. No performance/core
acceptance or remote tracking publication is claimed.
