# ADR 0162: Session-store validation traversal

Status: accepted; bounded implementation verified on 2026-11-10

Date: 2026-11-09

## Context

After ADR 0161, the three-run turn-33 medians are about 168 ms cumulative
autosave main-thread work, 335 ms queue wait and 257 ms synchronous barrier.
The representative handoff spends about 78 ms validating/detaching plain data;
the barrier spends about 70 ms validating the same complete record shape.
Validation precedes copying and worker admission under ADR 0149.

## Decision

Keep validation on the same thread and at the same boundaries. Traverse every
value, but recurse only into containers. Check primitive children directly in
their parent's loop and establish the nonempty container's minimum maximum depth
once, instead of calling a GDScript function and updating a maximum for each leaf.

Preserve the exact supported types, finite/safe-number limits, String/StringName
key checks, initial-depth semantics and maximum depth across scalar leaves and
empty containers. Unsupported objects, packed arrays, callables, signals, cyclic
or excessive-depth input still fail before copying or publishing a job. Native
deep copying keeps the same existing proven-depth gate; no borrowed proof or
caller-owned graph is accepted. No record, checksum, schema, revision, identity,
generation, corruption, tombstone or durability behavior changes.

This is a shared Store implementation optimization, not game adoption or a new
recovery mode. The writer still owns one detached prepared job, workers still
receive no game objects, and barriers still drain and freshly capture. The tested
one-frame autosave coalescing policy remains intact. Do not remove scheduling
delay by reintroducing redundant jobs or weaken disk validation to report a gain.

## Acceptance

Compare the optimized result with the original recursive validator and explicit
expected depths across every scalar/type boundary, mixed/empty containers,
aliases, deep and cyclic data. Verify complete copy isolation and actual Store
and threaded/threadless Writer behavior. Run card recovery, corruption/CAS,
settlement, profile lifecycle and compatibility checks, including Elements as a
shared consumer. Repeat the same mounted TCG UI workloads and report main-thread,
worker, queue and explicit-barrier scopes separately. Preserve previous work and
failed experiments; Android and exported-product acceptance remain separate.

## Accepted serialized-job path

The generic graph APIs retain their validation-before-copy contract. Add an
opt-in path whose input is an immutable JSON String instead of a caller-owned
payload graph. Main-thread admission validates the fixed identity and context,
serializes/detaches that context, and seals only strings/scalars into the Store's
one-shot prepared job. No caller graph, object or borrowed validation token enters
the worker. The worker parses a new private payload graph, constructs its own
bound envelope, validates the whole record, then applies the existing two-slot
reads, CAS, no-op, checksum, size and atomic-publication guards. A malformed text
job may be admitted but can never report durable success or publish state.

JSON parsing supplies the same numeric/StringName normalization as the old
serialize/parse pass. Construct normalized envelope numeric fields as floats and
replace the bounded revision as a float after CAS, preserving existing schema-1
bytes and public result types. The ordinary graph path remains unchanged. The
synchronous text path parses/validates on the main thread and still acknowledges
only a durable commit. Threadless fallback consumes the same job synchronously.

Journal export may return an additional, explicitly requested frozen JSON form
using its already-computed canonical baseline/entries/checksum. Keep the ordinary
export API/result shape unchanged. The coordinator holds that text privately with
its accepted exported graph, invalidates them together, and uses text only after
the same new live capture and exact continuity proof. Tutorial, terminal and
unmapped snapshot fallback retain the graph path. Do not infer freshness from the
cached text or skip lifecycle captures. No coalescing/scheduling policy changes.

Measure text preparation, worker parse/validation and all durable phases. Worker
validation is real work, not eliminated work. The intended total saving comes
from avoiding a redundant graph copy and full serialization; lower main-thread
cost alone does not establish lower queue or barrier time. Require exact schema-1
file/result parity against the graph path, malformed/overdepth/unsafe-number
rejection, READY/RUNNING guards, mutation isolation, failure/retry, both-generation
corruption checks, profile deletion and old/new recovery in both directions.

## Verified outcome and remaining limits

Three fresh alternating before/after mounted workload pairs measured turn-33
medians of 163.885 → 91.460 ms cumulative autosave main-thread work,
314.148 → 243.865 ms whole-queue await and 245.480 → 183.610 ms separate
synchronous checkpoint barrier. Worker elapsed rose 82.852 → 88.266 ms;
parsing/validation moved there and duplicate copying/serialization was avoided.
The one-frame schedule and fresh live-history checks remain unchanged. Journal
callback/action time is essentially unchanged in this batch.

Independent validator parity, exact graph/text bytes/results, mutation isolation,
job guards, failure/retry, lifecycle deletion and affected recovery/compatibility
checks establish the bounded contract. They do not establish physical Android,
threadless performance, fresh-export or full core acceptance. Frozen text adds a
retained representation whose heap cost was not profiled. See the
[batch report](../../audit/2026-11-10-tcg-autosave-barrier-latency.md) for measured
scopes, sources, repeat ranges, regressions, evidence and limits.
