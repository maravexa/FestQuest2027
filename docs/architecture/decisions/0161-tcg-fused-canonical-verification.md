# ADR 0161: Fused TCG canonical verification and retained rollover

Status: implemented and verified within the bounded batch; performance/core gates open

Date: 2026-11-09

Supersedes: [ADR 0160](0160-tcg-owned-snapshot-normalization.md)'s in-place
normalization and accepted-depth-proof implementation before integration. Its
exact installed compatibility policy remains applicable.

## Context

The in-place normalization experiment passed correctness checks but did not remove
enough traversal work. The initial baseline spends about 40 ms comparing the live
and replayed completed snapshots and another 45 ms making a canonical copy.
Independent exact comparison followed by canonical copying traverses the same
graph twice. Rollover then copies an already verified after-image again.

## Decision

Fuse completed live/replay comparison and canonical copying into one bounded
traversal. It must accept exactly the same types, field/array order, integral-float
equivalence and observational-time exception as the existing exact comparator,
and return the same canonical bytes as the independent generic copier. Validate
both event prefixes, retain the shared node/depth budgets, and return only newly
allocated containers. Do not mutate either input. Keep the standalone generic
comparison/canonicalization functions as independent oracles and for other owners.

No-op rejection remains before this traversal. Failed comparison, canonicalization,
dispatch or size checks preserve the accepted tape and after-image and discard the
speculative verifier. Publish the canonical result as the private accepted rollback
state only after all checks pass. Begin already produces canonical state. Resume
may retain the canonical graph its private replay already computed for the final
digest, avoiding a new resume-only traversal; public replay results are unchanged.

After exact continuity proof against a newly captured live snapshot, rollover may
retain the private immutable accepted graph. Allocate a new root and row shells;
take only freshly validated timestamp strings from the caller. This preserves
stored observational timestamps. Other containers come exclusively from private
accepted data. Later captures allocate new graphs and replace references instead
of modifying retained data. Exports still detach everything. Recompute the normal
baseline JSON and native-depth proof at rollover and include those costs in its
measurement; no new JSON or depth-proof cache is introduced.

The fixed scalar prefix copier may use native shallow row copying after all types
are validated and the full structural budget is charged. Nested data always uses
the bounded copier. No live-history cache, event-count validity assumption,
version change, history pruning or worker access to gameplay objects is permitted.

## Compatibility and verification

Use ADR 0160's exact full-source anchor to retain baseline save identity only for
the independently verified equivalent implementation. Keep actual source hashes
in build provenance. Further source/rules changes cannot inherit that alias.

Require fused/generic parity in both directions, malformed prefixes, deep/cyclic
data, exact boundary budgets, signed integers, close floats and detached outputs.
Exercise older/nested event mutations, rejected speculative work, retained-baseline
isolation after later commands, timestamp preservation, deep rollover, timed play,
32/33 boundaries and fresh processes. Run existing checkpoints/journals/UI fixtures
baseline-to-new and new-to-baseline. Repeat matching UI samples, and report resume,
action, journal, cumulative autosave, worker, queue and barrier scopes separately.
Physical Android, exports and the full core/performance gates remain separate.

## Verified outcome

The [dated batch report](../../audit/2026-11-09-tcg-capture-latency.md) records
25 passing selectors, repeated UI measurements, six cross-baseline cases,
separate resume preparation, parser/Python checks and preserved exploratory failures.
The source-bound compatibility policy retains the committed baseline identity.
No physical Android or fresh exported-product acceptance is claimed.

The current compatibility fixture deliberately targets the reviewed baseline. A
future semantic rules/build change must use its own identity and update that
expectation deliberately; do not refresh the alias merely to make the fixture pass.
Only independently verified equivalent source changes may receive another binding.
