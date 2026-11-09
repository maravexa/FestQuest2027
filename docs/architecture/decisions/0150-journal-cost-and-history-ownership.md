# ADR 0150: Journal cost and history ownership

Status: stages 1 and 2 implemented and verified within scope — core acceptance open

Date: 2026-11-03

## Context

[ADR 0149](0149-autosave-accounting-and-headless-investigation.md) removes the
measured duplicate autosave job while preserving fresh captures and durable
barriers. Its long fixture still spends 496.297 ms in journal callbacks at turn
33 (177.690 ms preparation and 318.607 ms capture); the overall action is
538.437 ms. Autosave main-thread work and whole-queue durability are separate
scopes. These measurements do not identify the cost of each history traversal.

## Proposed investigation

Measure journal start, live capture, detached verification, equality, copying,
canonicalization, hashing and rollover with explicit nested/exclusive accounting.
Retain the same baseline and actual-UI fixtures, including the 32/33 boundary,
real mutations of older events, failure rollback and fresh-process restoration.
Do not substitute last-job timings for cumulative work or hide new costs in flush,
startup, teardown or replay. Preserve source hashes and failed runs.

Audit who creates, mutates, exposes and consumes event history and nested event
data/card references before proposing immutable ownership. Count or length alone
cannot prove immutability. Existing codec v3 freshly encodes all history, including
later edits to old events; any replacement must preserve this observable contract
or explicitly version and review its changed semantics and compatibility policy.

No cache, immutable event representation, history pruning, chunking or trusted
revision shortcut is approved by this decision. A concrete design must name the
ownership boundary, mutation escape paths, validation rules, fallback, versioning,
recovery behavior and measurable acceptance before implementation relies on it.
Godot objects remain on their permitted thread; detached plain data does not make
an engine/resource reference safe for worker access.

## Acceptance and limits

Require exact authoritative state/next-action parity, complete ordered history,
close-float and signed-integer fidelity, older-event/nested-data mutation tests,
failed-verification preservation, 32/33 rollover, lifecycle barriers and fresh
processes. Retain full snapshot fallback for any unsupported path unless a
separate reviewed design changes it. Measure actual UI and durability together
with isolated phases; lower microbenchmark cost is not mobile acceptance.

Core acceptance remains open. Android device interruption/resume, unresolved
headless texture failure, Windows prerequisites, unsupported recovery modes and
remaining provider/editor/presentation contracts are independent gaps. TD and
Empire implementation remain blocked. Tracking drafts are local only; prior
publication denials remain unchanged.

## Accepted stage 1: schema-specific traversal

The measured 498.983 ms baseline attributes approximately 55 ms to three copies,
56 ms to two comparisons, 24 ms to JSON and 2 ms to SHA. These nested phase samples
are not an independently additive whole-action benchmark. Optimize traversal of
already explicit codec v3 / event_schema 1 snapshots, without caching, worker
objects, ownership transfer or a wire-version change.

The exact snapshot comparator retains generic handling for all other fields. For
17-slot event rows, validate all 16 scalar prefix slots as Strings, compare the
15 nontimestamp strings directly, ignore only the timestamp value (not its type
or row shape), and recurse through tagged event data using the generic exact
structural semantics. Avoid copying rows merely to compare them. Unsupported or
malformed shapes must fail closed or take the conservative generic path; they
must never gain acceptance because of the specialized path.

The snapshot canonical-copy helper specializes those same 16 strings, recursively
copies event data and preserves detached containers. Its optional timestamp-zero
mode is only for normalization/hash use. It must produce identical canonical JSON
and digests to the generic implementation, with the SAME shared node/depth budgets
across the entire snapshot. Generic helpers remain unchanged for commands and
arbitrary tapes. All history remains freshly traversed; this is not immutable
history ownership or an event-count cache.

Verify generic/specialized parity, deep and close-number cases, malformed prefix
and timestamp types, mutation isolation, shared budget boundaries, rollover and
fresh-process replay. Persistence owns implementation, the Store auditor owns
parity tests and the tournament auditor reviews this narrow traversal contract.
Final measured results appear below; performance acceptance remains open. The separate tournament
lifecycle proposal is not implementation authorization and does not enable that
mode.

## Accepted stage 2: private segment-baseline cache

This is a narrow exception to the earlier no-cache proposal. Cache only the
canonical JSON and shallow-copy depth proof of the privately owned detached
segment baseline. This is not a cache of mutable live history. The assignment
audit confines `_base`/`_canonical_base` replacement to detached begin, rebase and
resume; the initial verified-state alias is not mutated and exported data detaches.

Install baseline and cache atomically only after successful begin/rebase/resume.
Failed admission retains the previous accepted cache and tape. Preserve the cache
on close because the existing contract allows exporting the accepted tape after
close. No caller may mutate or obtain a borrowed private baseline.

Native `duplicate(true)` is allowed for export only after proving actual container
depth at most 16 across all containers, including overflow event data and all other
fields. The proof may skip fixed validated scalar strings; deeper structures use
the existing bounded copier. Count the one-time proof and canonicalization cost
in prepare/rebase/resume measurements rather than hiding it from action totals.

Export combines freshly encoded entries with the cached baseline JSON in the
same sorted base/entries/version structure. Full-precision checksum, canonical
bytes and UTF-8 size must remain identical; reuse cached baseline JSON for existing
size accounting. This changes neither wire format nor live capture/verification.
Test Unicode/escapes, byte/digest/size parity, deep fallback, exported mutation
isolation, failed operations, rebase/resume and export after close. Persistence
owns implementation, the Store auditor parity tests and the tournament auditor
independent review. Final verification appears below; performance acceptance remains open.

## Final isolated UI evidence

All four final paired UI selectors pass without engine errors or source changes.
All 33 automatic-save turns retain one durable non-no-op job, one-frame scheduling
and exact fresh-process recovery. The fresh isolated baseline, stage 1 and final
stage 2 measure turn-33 journal callbacks at 498.983, 419.275 and 385.156 ms;
means are 286.070, 257.185 and 230.564 ms, and p95 values are 369.457, 316.469 and
290.478 ms. These are bounded measured improvements, not performance acceptance.

Final turn-33 preparation is 167.292 ms, including 23.928 ms cached canonical JSON
creation and 11.301 ms depth proof. Export alone is 11.468 ms versus stage 1's
66.404 ms; it must not stand in for the full preparation cost. Automatic-save
whole-queue wait is 309.163 ms and cumulative main-thread work 160.181 ms,
separate from journal callbacks. Manual turn-33 journal/barrier measurements are
384.034/237.481 ms. Remaining synchronous costs keep the performance gate open.

Task-workspace `verification/session9/ui-performance.json` (schema 4) retains
baseline, intermediate and final metrics with logs and source hashes. Focused
checks cover schema traversal, rollback, precision, equality, private cache and
provider lifecycle. The initial cache fixture used an illegal stance on a
mesmerized actor; its failed evidence is preserved alongside the corrected test.
Linux passes all 27 stripped-product stages, including 24 runtime phases and the
new snapshot/cache/provider contracts. Android passes six unsigned build/static
stages; both packages match 114 source fingerprints. Parser coverage passes
1,247 scripts, Python checks 15 and documentation checks 27 files. Platform
reports reside in `verification/session9/linux-export/` and `android-static/`.
Android runtime and Windows prerequisites remain unverified/blocked. All 39 broad
selectors pass without engine errors or source changes; together with the four
isolated paired UI selectors, all 43 distinct selectors pass. The corrected cache
fixture passes 69 assertions; its earlier failed fixture is preserved separately.
