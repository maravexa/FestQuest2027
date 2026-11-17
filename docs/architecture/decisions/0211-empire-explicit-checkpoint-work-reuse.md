# ADR 0211: Empire explicit checkpoint work reuse

Status: accepted

Date: 2026-11-17

## Context

After [ADR 0205](0205-empire-explicit-save-cache-ownership.md), the latest explicit
barrier still took about 415 ms in a compiled Linux product. Fresh content identity,
world reconstruction and repeated normalization of unchanged input remained
synchronous costs. Explicit save must continue to return a durable result.

## Decision

Extend ADR 0205's serial Empire writer ownership. Its private Store opts into a
bounded exact-input proof; the default shared Store and generic writer paths keep
their original behavior. This narrowly supersedes ADR 0205's statement that the
shared Store implementation remains unchanged.

Before considering this proof, validate the entire candidate against the existing
plain-data/depth/numeric contract, read and hash both disk generations, and apply
binding, session, retirement and expected-revision checks. Compare the exact sorted,
full-precision JSON of the admitted native record (revision placeholder zero) with
private immutable text remembered after a successful durable write or an ordinary
normalized no-op. Require the same freshly read revision and record checksum.
Only an exact match skips normalization and normalized graph comparison. No public
caller may supply a validation token or access a private cached graph.

Reuse the input encoding for normalization on a miss. Retain proof text only up to
`MAX_BYTES / 4` characters, bounding native UTF-32 and worst-case UTF-8 storage;
larger valid records retain the original durable size limit and ordinary path.
Text APIs, retirement, failed publication, atomic temporary-file verification and
replacement retain their checks. The existing flush/verify/rename boundary is
preserved; this does not add filesystem fsync or certify power-loss durability. A cache is an optimization, never durable truth.

Fresh content identity may read typed fields for the existing seven exact-source
resource layouts. Reuse the packet adapter's source/layout/compiled-provenance
admission; every value is read anew, including nested definitions, strings beyond
packet bounds, and mutable containers. Unknown, dynamically described or reloaded
schemas retain reflection. The original codec, rules/source identity owners and
identity JSON representation remain unchanged.

After initial canonical admission primes the world adapter, synchronous capture
may use the existing guarded packet adapter and validated reconstruction. A
supported malformed packet fails closed; unsupported worlds retain canonical
capture. Successful packet capture has already refreshed metadata, so it need not
repeat the prime traversal after committing. The writer still validates the full
reconstructed payload before publication. Terminal durability remains synchronous.

## Consequences

There is no save-format, checksum, schema, content identity, cadence or durability
boundary change. Both generations remain retention roots. Cache equality does not
admit NaN, objects, over-depth graphs, stale revisions, changed content or retirement.
The extra immutable text is bounded and exists only for the opting-in Empire owner.

Local differential tests compare default/opt-in receipts and both durable generation
files across valid/invalid inputs, mutation, corruption, external writers and
retirement. Typed identity is compared with the original codec for all definitions
and every nondefault stored scalar. Production checkpoint/restart and compiled
source-stripped acceptance remain required. See the [verification contract](../../games/empire-icon/verification.md)
and [measurement report](../../audit/2026-11-17-empire-explicit-barrier.md).
