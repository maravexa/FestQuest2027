# ADR 0148: Compact event checkpoints and durability

Status: accepted — bounded implementation verified; performance and core gates open

Date: 2026-11-03

## Context

[ADR 0147](0147-incremental-journal-verification.md) improved journal verification
and fixed precision/deep-copy defects, but long-history rollover and explicit
durability barriers remain expensive. This follow-up evaluates representation
and copy-phase changes without treating event count as proof of immutable history.

## Compact event representation

Checkpoint codec version 3 introduces `event_schema: 1` with fixed 17-slot rows in
the existing `EVENT_FIELDS` order. All 16 scalar slots are strings, retaining exact
signed 64-bit decimal integers, StringName/text distinctions through the schema,
and original field semantics. Slot 16 contains recursively tagged event data.
Validate exact row length, scalar types, integer grammar and event sequencing.
The structural budget remains 16 scalar values plus recursively counted data.

Capture every event freshly and retain complete history. Encode events before
cards so reference IDs keep the established traversal contract. No immutable-by-
count assumption, event cache, history loss or silent mutable-data omission is
permitted. Old checkpoint codec version 2 is rejected while preserving its input;
the inner journal container remains version 2 and its embedded codec identifies
the representation. No silent compatibility migration is introduced.

The 1,137-representative-event prototype reduced full payload size from 724,703
to 459,782 bytes (about 36.6%), canonical copying from roughly 130 to 95 ms and
normalization/hash work from roughly 209 to 137 ms. Direct event-encoding gains
were minor/noisy. The expected benefit is downstream copy/hash/storage footprint;
these prototype observations do not establish actual-UI or durability latency.

## Validated cache and receipt paths

The store may borrow only private already-validated cache references, with cached
depth/hash metadata. It rereads and hashes both committed slots before reuse;
there is no unvalidated borrowed input or mtime-only shortcut. Public results are
copied once and remain detached. Validate the complete candidate once before
publication, retaining exact full-record depth/number/type rules.

An explicit receipt-only option for commit/submit can omit a redundant returned
payload when the caller only needs the durable result. Existing APIs retain their
default result shape. Cache reuse, receipt-only calls and worker submission must
not expose mutable private state or bypass rejection/preservation semantics.

## Synchronous barrier and queued autosaves

After a successful fresh synchronous barrier, the coordinator may use a token to
supersede only earlier queued automatic requests represented by that committed
state. Requests arriving later remain pending, and failed requests are not silently
cleared. Failure of the barrier does not authorize dropping queued work. Teardown
still captures fresh authoritative state; request tokens are not state-validity
proofs and cannot replace a lifecycle snapshot.

Durability optimization must retain atomic generation replacement, validated
detached input and failure preservation. Separate capture, copying, serialization,
validation, worker drain and disk phases in measurements rather than moving an
unreported cost between them.

Instrument capture, copy, serialization/hash, cache validation, worker drain and
durable publication separately, plus end-to-end barriers and 32/33 rollover.
Verify receipt/default API parity, public mutation isolation, stale cache detection,
rejected candidate preservation and request ordering under success/failure.

This design does not authorize unreviewed shortcuts or claim that the performance
gate is satisfied. Preserve earlier ADRs and evidence;
existing performance, recovery and store tasks remain active. Core acceptance
and downstream TD/Empire implementation remain blocked.

## Verified milestone and limits

The original 33-selector root suite passed 32 with unchanged sources. Tutorial
assertions passed, but the middle process emitted `ERROR: Parameter "t" is null.`
and a dummy-texture RID leak at exit, so the strict aggregate failed. A fresh
isolated three-phase tutorial run passed without errors or source changes. No fix
was made and the cause remains unknown; preserve the original failure rather
than describing it as a corrected defect. Combined with four source-stable paired
UI selectors, all 37 distinct selectors have passing evidence across the runs.

Parser coverage was 1,243 scripts and 15 Python tests passed. Linux passed 24
stripped-product stages, including 21 runtime phases. Android passed six unsigned
build/static stages with exact provenance/ABI/alignment checks; device runtime
remains untested and Windows prerequisites remain blocked.

The definitive UI sample measured step-33 recovery at 488.273 ms versus the
preceding 810.481 ms, and synchronous durability at 267.359 versus 841.375 ms.
The long manual-action mean was 273.537 ms recovery and 160.997 ms durability.
Short untimed spawn/volley/barrier measured 235.652/195.265/193.319 ms; timed
equivalents were 236.7/252.013/238.533 ms. These are headless descriptive samples,
not proof of a mobile frame budget or statistically controlled total speedup.

At autosave step 33, whole-queue wait was 689.932 ms. The last job's main-thread
blocked and observed-durability measurements were 188.948 and 334.920 ms; they
are not cumulative across all jobs. Whole-queue mean/p95/max were
373.168/413.696/689.932 ms. Cumulative multi-job main-thread cost remains
unmeasured. Performance is still open despite the reduced copy/rollover costs.

Task-workspace `verification/session7/` retains the root suite, isolated tutorial
retry, definitive `ui-performance.json` and platform reports. Prior evidence and
accepted ADRs remain unchanged. Three broad tasks remain active and core/downstream
gates remain blocked. The session7 HeimTasks payload is local-only because remote
publication was denied pending destination-specific approval; no update is claimed.
