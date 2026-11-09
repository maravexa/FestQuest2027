# ADR 0147: Incremental journal verification

Status: accepted — correctness and bounded optimization verified; performance gate open

Date: 2026-11-03

## Context

[ADR 0146](0146-production-command-recovery-and-chunk-retention.md) established
production segmented journals but measured synchronous preparation/verification
stalls of about 527 ms for first spawn and 397 ms for a volley in a real UI
fixture. Asynchronous disk writes do not remove this main-thread simulation work.

## Verification invariants

Reuse the verified detached engine in place across accepted commands rather than
repeatedly cloning and snapshotting it. Pass a single captured authoritative state
through command start/completion handling where the boundary permits reuse. All
Godot objects and simulation remain on the main thread; this design does not
move mutable match graphs into a worker.

`begin_from_state(state)` strictly restores the captured state and returns success
plus its digest. `capture_completed_state(command, state)` executes on the private
incremental verifier, takes one post-dispatch snapshot and compares its full digest
with the supplied captured live state. Existing manager-based wrappers remain
adapters. Cache the last verified snapshot for reconstruction only on failure;
do not repeatedly restore it on successful actions. Preserve strict clock and
source-identity checks and reject corrupt replay as before.

Strict full-state digest and rules/build identity validation remain required.
An accepted tape is immutable on failure. If speculative verification fails or
diverges, dispose of the speculative verifier and reconstruct from the last
accepted prefix rather than publishing or persisting partially verified state.
Checkpoint fallback remains explicit and must not conceal a verification failure
as a successfully journaled command.

Deferred flush, pause, terminal and profile barriers require a fresh authoritative
snapshot. A revision-only validity shortcut is unsafe because state can change
without the coordinator observing a new journal command. The optimization must
not reuse stale capture across these boundaries or skip unsupported-state detection.
The coordinator captures once at command start, once at completion and once at a
fresh deferred flush; cached digests do not replace live-state capture by revision.
No resource-fingerprint cache or thread handoff is introduced by this optimization.

## Full-precision verification identity

Default 15-digit JSON formatting can merge distinct floating-point values in a
digest. The inner command journal therefore moves to version 2 and uses full
precision for state digests, checksums and serialized-size accounting. Card
definition identity in the checkpoint codec also uses full precision under the
changed rules identity. The outer coordinator wrapper remains version 1.

ActiveSessionStore already uses full-precision serialization. Generic ProfileJSON
and transaction formats are unchanged by this targeted correction. Reject old
inner journal version 1 explicitly while preserving the saved input; do not
silently rehash or migrate it into a newly trusted tape. A failed save must not
replace its prior recovery evidence.

Verification must distinguish near-equal floats that previously collapsed, round
trip a durable journal across processes, and reject version-1 inner payloads.
This is a strict-verification correctness fix alongside the performance work,
not a general rewrite of profile serialization or compatibility policy.

## Avoiding redundant canonicalization

Native container `==` was rejected after deep false-equality and integer/float
metadata behavior failed the required semantics. For complete snapshots already
validated by the codec, use an exact bounded structural walk, with scalar-only
comparison matching `canonical_plain` and a fail-closed depth limit of 256.
Ignore only event `t_ms` presentation timestamps. Do not discard other event
fields, clock state or authoritative values; near-equal floats remain distinct.
This avoids repeated canonicalization without changing the wire or hash contract.

Still compute the full-precision SHA for each accepted after-image and verify
every replay entry. Fresh command-start, completion and flush captures remain
required. Independent semantic review and pinned close-float fixtures must verify
this comparison before relying on it.

At 32-command segment rollover, `rebase_verified_from_state(state)` may reuse the
private verified manager only when one exact comparison proves it matches the
requested state. Retain that manager, its private accepted after-image and digest;
reset the base, entries and canonical byte accounting without repeating proof or
restore. Failure preserves the accepted tape and the coordinator takes the strict
begin/restore path. Unknown clock or state also takes that path. Tests cover command 32,
the rebased command 33, fresh-process recovery and rejected states.

Investigating event-scalar encoding does not authorize an event cache or a mutable
history contract change. Segment length bounds command replay, not cumulative
history retained in a rebased checkpoint. Structural depth/value/card limits are
safety caps, not latency budgets; no claim attributes measured cost to events
alone without separate instrumentation.

## Bounded copying and envelope validation

Native deep copying can silently truncate a valid deeply nested journal payload.
Use a validated bounded copy: native duplication is permitted only after JSON
validation at depth 16 or less; deeper valid data uses an explicit recursive copy.
Reject depth violations explicitly without publishing partial data or changing
the accepted tape.

AsyncSessionWriter validates plain detached inputs before thread submission and
rejects Objects. ActiveSessionStore applies one consistent depth budget to the
complete envelope for writing and reading, with a maximum depth of 64. Validating a payload at depth 64 and
then reading its wrapper at the same limit is not a consistent contract. Store
schema stays unchanged. No-op comparisons must distinguish valid deep changes
instead of accepting native false-equality, and rejected input preserves existing
generations and files.

Regression coverage includes depth boundaries, caller mutation while queued,
threaded and synchronous paths, and retention of prior generations. These shared
changes require relevant Elements/store checks in addition to TCG journal tests;
they do not release downstream game gates.
Tests accept depth 64 and reject 65, preserve deep changed leaves through revision/
no-op handling, reject nested Nodes and oversized input, and verify fresh-process
readback. No fields are dropped to satisfy the bounds; schema, full-precision JSON
and 64-bit string identities remain unchanged.

## Fresh typed event encoding

A specialized event-scalar encoder may replace generic field dispatch while
preserving exact type tags, `_values` accounting and reference IDs. Nested event
data is always recursively encoded from fresh values; no event cache or mutable
history behavior changes. At 1,137 representative events, isolated generic
`EVENT_FIELDS` encoding measured roughly 90.8–98.7 ms versus 54.7–59.3 ms for
direct typed encoding. This component measurement does not establish total UI
latency; exact serialized parity and full-path tests remain required.

The first optimization pass provisionally reduced actual UI measurements to about
242/194 ms from 527/397 ms, but a longer 33-action fixture with 1,137 events reached
about 647 ms at command 32. These preliminary observations do not establish the
second pass's performance and do not close the gate. Measure initialization,
command preparation/verification, segment rebasing and deferred flush together.

## Measurement and acceptance

Measure the complete start/completion plus flush cost, including initial capture,
speculative execution, digest, fallback and 32-command segment boundaries. Include
actual UI actions and distinguish cold initialization from warmed subsequent
commands. Moving cost to a later flush is not a latency improvement unless that
cost is measured and the barrier remains correct.

Fixture-count correction for current reporting: the short actual-UI fixture has
61 cards (a 60-card deck plus one actor), not the earlier shorthand of 62. The
long UI fixture has 60 cards. Refer to the separate synthetic workload as the
enriched 32-action fixture; do not infer its total card count from the deck alone.
The same actual fixtures underpin the before/after timings, so this label
correction does not change the measurements. Prior ADRs retain their historical
wording; this clarification governs the current evidence.

Peer review must check verifier lifetime, accepted-prefix preservation, rejection
and corruption behavior, resume/rebase and every lifecycle barrier before relying
on this direction. Fresh-process parity and existing production recovery tests
remain required. Device budgets, complete lifetime archives and broader platform
acceptance are not inferred from a desktop optimization.

Prior ADRs and measured evidence remain preserved. Existing performance and
recovery tasks stay active; the core gate remains open and IconsTD/EmpireIcon
implementation stays blocked. No completion claim follows from this design.

## Final measured scope

The comparable enriched 32-action fixture reduced mean capture from 304.4 to
100.6 ms and full 32-command replay from 5,247.6 to 1,933.6 ms. Export rose from
31.2 to 35.1 ms after replacing unsafe native duplication with bounded copying;
begin rose from 69.5 to 112.6 ms because it now includes canonical base/digest
work. Legacy-style preparation measured 53.1 to 59.1 ms. Steady preparation plus
capture/export fell from about 389 to 194.8 ms, excluding flush. Do not report
only the improved component or omit these tradeoffs.

The definitive actual-UI run was isolated from other task Godot/export jobs.
Its 61-card untimed spawn/volley recovery callbacks measured 238.237/193.187 ms;
timed equivalents were 240.058/254.648 ms. Fresh-capture portions of explicit
durability barriers were 41.844/43.513 ms, while whole barriers measured
341.312/359.804 ms. Whole barriers include draining, validation and durable
commit/no-op checks, not just file I/O.

The 60-card 33-action UI fixture reached 1,137 events at step 32 and 1,174 after
verified rebasing at step 33. Recovery callbacks measured 520.302/810.481 ms,
with separate whole barriers of 421.198/841.375 ms. Across all 33 steps, recovery
mean was 374.996 ms, nearest-rank p95 520.302 ms and maximum 810.481 ms, retaining
initialization and rebasing samples. Total UI action time also includes real AI,
engine and handoff work and must not be labeled recovery cost.

These are descriptive headless workstation samples, not a statistically controlled
speedup or a mobile/rendered-frame budget. Segment rebasing reuses the verified
manager correctly but does not bound the cumulative event history in snapshots.
The performance gate remains open.

## Final verification and follow-up

All 34 distinct selectors passed with unchanged sources: 31 in the root suite and
three paired actual-UI selectors in the definitive isolated run. Parser coverage
was 1,241 scripts; 15 Python checks and the 27-file documentation check passed.
The full stripped Linux product passed 23 stages, including 20 runtime phases.
Android passed six unsigned build/static stages, with runtime/device testing
explicitly false. Neither result closes cross-platform/device acceptance.

Durable task-workspace evidence is under `verification/session6/`: `suite/`,
`ui-performance-logs/`, `ui-performance.json`, `journal-benchmark/`, `linux-export/`
and `android-static/`. Earlier busy/intermediate timings are not the definitive
UI sample. Correctness tests cover precision, bounded copying, deep equality,
rejected speculation, fresh barriers and 32/33-action restart continuity.

Performance is not solved. A next architecture may establish versioned history
ownership and chunks; no unsafe event-count cache, dropped state or changed mutable
history contract is introduced here. Existing performance, recovery and shared-store
tasks remain active. Core acceptance stays open and downstream TD/Empire remains
blocked. The isolated changes are uncommitted and reviewable, without merge,
publication or deployment.
