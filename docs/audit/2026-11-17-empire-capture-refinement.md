# Empire fresh-capture refinement — 2026-11-17

Baseline: `81f2e83a`. This refines the existing exact-source adapter under
[ADR 0195](../architecture/decisions/0195-empire-save-handoff-performance.md).
Typed field reads preserve order and aliasing; admitted property descriptors cache
which fields require per-value text/container/Resource inspection. Every mutable
value is still read for each checkpoint, with unchanged source/layout gates,
content identity, detached byte format, bounds and worker/Store validation.

No rules/source identity owner, shared Store, generic writer, persisted schema,
autosave cadence or explicit durability boundary changed.

## Local evidence

Pinned Godot `4.7.2.stable.official.ed1daf0bf`, frozen source and disposable profiles.
Evidence root: `/home/mara/Documents/Codex/2026-11-16/task-11/`.

- `save-verified/results.json`: eight selectors pass with no errors or source drift:
  content packet/identity, world packet, owned writer, actual autosave performance,
  world restart, session and terminal settlement restart.
- Nondefault values in all seven layouts compare with independent reflected codec
  output; every typed string field retains its capture limit. Existing nested edits,
  alias isolation, same-object source reload, unknown/dynamic schemas, malformed
  packets, failed writes/CAS and restart checks continue to pass.
- `capture-pairs2/output.log`: eight alternating-order pairs in one process,
  baseline/candidate median capture 50.218/37.792 ms. The earlier bulk-read-only
  experiment had no consistent benefit and was not accepted alone.
- Actual frame-loop callback: median 79.654 ms, range 75.854–83.853 ms over five
  samples. Worker completion was observed 574–609 ms after each callback.
- Separate initial/latest explicit barriers: 601.953/409.323 ms. These remain
  synchronous and are not improved by this change.

The early `capture-checks` and `save-final` runners correctly failed source-drift
checks while independent leak probes were being edited in the same snapshot.
Their per-scene outcomes are diagnostic only. `save-verified` used stable source.

These results do not establish a frame-budget pass, compiled-product timings or
Android acceptance. Further callback and explicit-barrier reduction remains open.
No hosted CI, release, export or player-profile mutation was performed.
