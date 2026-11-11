# Separate sealed S25 runtime boundary

Date: 2026-11-11. Local work after `cac36638`; no commit, push or app release.
See [ADR0180](../architecture/decisions/0180-elements-s25-separate-runtime.md).

## Scope

The S25 adapter has its own Godot class and checksum-named artifact directory.
Its catalogue admits exactly 197 source base cards. Provisional pairs, Original
cards, numeric overrides and sandbox mutations reject without fallback. Native
metadata binds source/content/protocol and exposes compiled body/gear/life roles,
actual active damage element/type, action/stance availability, nonrecursive worn
gear identity and exact hexadecimal native hashes. Source presentation can use
these immutable roles instead of interpreting current TCG definitions as rules.

Default sealed income is three faction quanta; development fixtures retain their
one-income default. This prevents a one-point standing tax from accidentally
removing the entire default income. Native mark timing and the existing Chroma
mark multiplier remain adaptations of the source SP economy. No upgrade curve
or arbitrary effect upload is introduced.

The loader validates manifest shape, local descriptor/library paths and bytes,
checks actual loaded descriptors, and records the active artifact accurately when
current and already-loaded compatible builds differ. Frozen content may resolve
verified local matching content/protocol on another platform; a foreign binary
hash is never treated as a local checksum. This is an implemented boundary with
simulated portability checks, not observed Android portability. Different loaded
content blocks new admission without unloading an existing run. Original's
loader, installed artifacts and protected recovery inputs remain exact.

Original export/recovery-manifest guards reject a sealed S25 adapter in the
Original slot. S25's own export integration is subsequent work. New optional
runtime-check registration and its prerequisite bring Testing Editor to 194
selectors; that inventory does not claim every selector passes.

## Evidence and conditions

`/home/mara/Documents/Codex/2026-11-09/task/s25-runtime/`. Offline Rust 1.94.1,
pinned Godot 4.7.2 Linux, fresh absolute XDG per process; private imported project
and immutable minimal copies. No real user profile copied. No performance,
physical Android, Windows, APK installation/publication or end-to-end season claim.

- Five sealed native cases cover exact base/source classes and compiled roles,
  metadata identity, atomic cross-season/pair/override/mutation rejection,
  three-income normal gameplay/replay and exact nonrecursive equipped gear.
- Initial same-process tests load exact installed Original Linux SHA
  `79f33bfdebdf09937430ed48a31e5f3a9ced3035116735c1f75cfcd5956ec9dd`
  with the separate S25 library in both orders: 61 checks each. Twelve Original
  handoffs remain raw-byte identical to a control instance while S25 also plays.
- Final compatible-loaded test: 64 checks. A debug adapter is deliberately loaded
  while the index selects matching release content; frozen identity records the
  actual loaded debug bytes. Both old Original and S25 continue independently.
- Final incompatible-loaded test: seven checks. Different current S25 content
  rejects, but explicit frozen old content resolves its retained loaded adapter;
  exact Original replies stay unchanged. These are local process checks, not a
  physical cross-platform transport test.
- `runtime-godot-final/results.json` records the full-project runtime/admission
  checks and season contract. The first malformed-record run found mixed-type
  comparisons that emitted script errors even while returning false; type guards
  now precede comparisons. That failed run is retained and not counted as pass.
- Development/full-source goldens, ordinary build-without-data, immutable-library
  Original comparisons, engine/match/session restart/reward/inventory checks,
  compiler/release guards and final integration manifest record subsequent final
  verification. Original comparison scope remains the same bounded 395 raw and
  canonical replies, not a cross-binary checkpoint migration claim.

Remaining: actual child registration, per-season owned cards/decks/progression and
once-only settlement; player/AI controls; frozen session/process-restart and LAN;
actual level-only carousel; production presentation/input/layout and own export
integration. No S25 player menu is activated by this runtime-only batch. Existing
narrow-shop failure, CI download failure and physical Android limitation remain
as documented previously. No unrelated infrastructure changes are included.

Final recorded scopes: 289 development wrapper plus 31 upstream cases, five sealed
native cases (debug/release), 2,041 source/native assertions, 32 runtime checks,
27 season-contract cases and Testing Editor pass; 129 ordinary native cases,
15 strict compiler, nine release-slot guards and eight editor-catalogue/worker
cases. `source-runtime-final/results.json` has no errors or source drift. Both
395-reply Original comparisons pass and all five required Original selectors
pass. The ordinary build works with S25 data absent/restored unchanged. Vendor
verification covers 37 pinned files and 73 reviewed patch applications.

`integration.json` records reviewed source/doc hashes, the full checked baseline
and all 21 protected Original inputs. It installs no S25 or Original binary into
the repository, and creates no commit/push/release. The retained native artifacts
remain in the isolated workspace for the following integration phase.
