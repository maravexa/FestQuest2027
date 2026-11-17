# Background-loading teardown — 2026-11-17

Baseline: `81f2e83a`; save-only commit `58a8ae84` is independent.
Implementation: [ADR 0210](../architecture/decisions/0210-background-loaded-tcg-leaf-views.md).

## Diagnosis and fix

A four-file independent project reproduces one zero-reference RefCounted at exit
when a worker compiles a script containing a nested scene preload. It creates no
game/UI nodes. The equivalent synchronous control has none. Core controller loads
reproduced TD two / TCG five. The trigger also covers the two small installed data
Resources. Native ResourceLoader defines an anonymous RefCounted-derived LoadToken,
but no native allocation stack identifies the leaked objects conclusively.

The project avoids the trigger through three scene-equivalent leaf factories and
main-thread registration ownership of the two installed data Resources. Existing
scene paths, trusted recovery policy, effect data, rules identity and ordinary
`.new()` behavior remain intact. Menus still load asynchronously. Core and Elements
browser consumers use the same factory; no shared loader workaround or GC sweep
was introduced.

## Local verification

Pinned Godot `4.7.2.stable.official.ed1daf0bf`, frozen source, disposable profiles.
Evidence root: `/home/mara/Documents/Codex/2026-11-16/task-11/`.

- `native-reproducer/results.json`: isolated minimal threaded case reproduces the
  warning; isolated synchronous control exits cleanly. Earlier nonisolated attempts
  failed app-data directory creation and are superseded, not acceptance evidence.
- `leak-negative/results.json`: original source exits zero and prints both PASS
  markers, but the new runner correctly fails its 12 teardown diagnostics.
- `teardown-final/results.json`: nine selectors pass with zero errors/source drift:
  authored leaf parity, cold background loads and repeated launcher transitions,
  browser artwork, filter layout, deck editing, installed recovery compatibility,
  presentation, particle quality and Elements collection layout.
- `td-and-parse/results.json`: TD UI and all 1,421 snapshot scripts (including
  temporary probes) pass. `main-parse/results.json` independently passes all
  1,407 actual shared-checkout scripts; `main-teardown/results.json` passes both
  new contracts on the integrated tree with zero source drift.
- Broader `deck_xl` / `deck_portrait` checks fail identically on original and
  candidate source (`deck-baseline` / `leak-verified`). They race existing phased
  initialization; exploratory readiness waits expose further existing geometry/
  picker expectations. Those test/production changes were not integrated. This
  batch does not certify those legacy contracts.

## Compiled product acceptance

`product-acceptance/results.json` passes all 11 existing full Mini3D Linux stages:
ordinary launcher/native close, compiled provenance, actual Play/Resume, three
world-restart processes, four terminal/receipt restart processes and actual save
profiling. Normal and diagnostic builds contain 940 identical production bytecode
payloads; advertised assets and packaged provenance resolve. Inputs/artifacts did
not change during acceptance.

`packed-teardown-results.json` passes cold background controller loads and 20
TCG/TD launcher cycles (40 transitions), with zero script/engine errors and zero
ObjectDB/leaked-resource diagnostics. The separately included teardown fixture is
compiled inside an explicitly instrumented sibling. `teardown-package-pair.json`
verifies all 940 production bytecode payloads match the normal artifact exactly.

The first editor attempt failed sandbox socket initialization and stale dependency
MD5 reads; a fresh host-access import and both exports then completed without
errors (`build-results.json`). An attempted external scene diagnostic was correctly
rejected by the production template's disabled path overrides; it was not counted
as route evidence. The explicit included-fixture sibling supplies that proof.
The normal artifact and ordinary launcher received no diagnostic controls.

The compiled save callback median is 100.285 ms (95.000–113.515 ms); initial/latest
explicit barriers are 583.847/414.926 ms. The fresh-capture refinement is active,
but these are still material stalls. No compiled before/after percentage or
frame-budget pass is claimed. See the [save report](2026-11-17-empire-capture-refinement.md).
No hosted CI, release signing, publication or player-profile changes are included.
Physical Android, touch/controller, audio and thermal acceptance remain separate.
