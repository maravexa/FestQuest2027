# Cross mini-game implementation — 2026-10-14

Scope: the [20 prioritized audit findings](2026-10-14-cross-mini-game-refactor-audit.md).
The original audit remains a dated baseline. Current contracts belong to the linked owner documents.
No native rules, public enum values, save keys, card identities or seeded action ordering are changed.

## Implemented changes

| Finding | Change and owning code | Verification |
| --- | --- | --- |
| F01 | [3D render adapter](../../shared/util/mini_game_renderer_settings.gd) applies live shadows, fog, AA and supported glow, including newly attached nodes. Compatibility exposes a real MSAA fallback; unsupported motion blur is removed. | Settings/VFX and Arena/Brawl runtime checks |
| F02 | Namespaced action, analog, rebinding and touch adapters cover TD selection/placement/Recall/stance/sell, Empire command/camera/cursor and Arena/Brawl movement/aim/combat. Finger ownership and held-action reset are shared. | Gameplay device actions; Empire and Arena/Brawl runtime |
| F03 | Elements uses configurable actions and stable UID navigation through native legal targets, play, activation, discard, inspection and cancel. Existing pointer handlers remain authoritative. | Native gameplay device actions; classic UI |
| F04 | Shared settings reflows tabs and rows, scrolls content and wraps Audio labels; Empire uses measured HUD height, compact tabs and responsive popups. Setup subtitles are removed. | All settings tabs at 360×640, 640×360, 1280×720 and 600×900; Empire geometry |
| F05 | [Profile store](../../shared/progression/mini_game_profile_store.gd) isolates all three 3D games, freezes initiating-profile terminal receipts, commits once and exposes retryable failure. Practice counters are separate. Legacy data remains recoverable without inventing qualification. | Profile switching, corruption, atomic failure, restart, imported archives and receipt idempotence |
| F06 | Saved and launched rosters use owned eligible cards, deterministic owned defaults and dormant reserves. Explicit empty rosters remain empty; player sides cannot borrow unowned AI pools. | Progress and actual gameplay launch checks |
| F07 | Version-1 `card_loaded` validated transforms and immutable `mini_game_result` observers have production dispatch sites, ordering, identity, bounds and unload contracts. | Production converter transform/rejection and committed-result observer checks |
| F08 | Registered TD Special profiles can be purchased/cast in MOD loadouts; Campaign qualification stays shipped-only. Empire mod buildings appear in command HUD; Brawl card moves and Arena mode factories register explicitly. | Real custom Special damage; imported move/map/stage/building; runtime command checks |
| F09 | [Shared content validation](../../shared/util/mod_content_validation.gd) and domain validators serve editor/import boundaries. File, geometry, group, spawn and aggregate limits reject invalid batches before registration or eager expansion. `games` restricts game-specific loading. | Malformed/extreme pack, atomic batch and direct-wave expansion checks |
| F10 | Trusted versioned provider/path registration supports another reviewed ruleset without editing shell switches, with stable context/identity/priority and optional lazy loading. | Second-provider routing/editor and existing Elements provider checks |
| F11 | Generic artwork, grids, catalogue shell and panel expansion move into shared ownership behind old TCG adapters. Pure card stats path-load [optional 3D construction](../../shared/combat/icon_unit_visual.gd). Game-specific controllers and combat rules retain their owners. | Shared/legacy cache identity, existing card browser and asset-stripped CI staging checks |
| F12 | Shared pickers bind a viewport-sized cell pool to stable logical items; scrolling and controller focus recycle cells safely. Offscreen/stale thumbnail work cancels. | 10,000-item fixture, viewport bounds, selection/focus and stale completion |
| F13 | Lazy and optional aggregate streaming queues have admission limits, cancellation and safe stale delivery. Presentation finalize lanes share a cooperative 4 ms frame budget; worker defaults are bounded. | Queue pressure/reset/cancellation and virtualization checks |
| F14 | TD cleanup compacts enemies in place and reuses living-wave counts. Mobile has a retained-time 2 ms / 24-step update budget; desktop retains its existing cap. Direct calls still get fresh wave counts. | Deterministic benchmark, overlapping waves/combat and retained backlog checks |
| F15 | Opt-in bounded metrics distinguish TCG planning, Elements encoding/native calls/decoding, commits and presentation binding. Rendered Instant AI yields between authoritative actions with existing stale-turn guards; headless stays synchronous. Elements retains constant Graveyard styles and dirty identity binding. | AI yield and existing action/RNG contracts; native binding diagnostics |
| F16 | Empire static thumbnails render once; unchanged fog uploads and unchanged resource exploration visibility are skipped. Existing spatial hashes/projectile pooling/forest MultiMesh remain intact. | Empire runtime and fog/thumbnail checks |
| F17 | Scoped 3D particles suppress allocation at Off, cap active effects by tier, scale counts and retire effects on live changes. Meaningful hit/tracer/UI cues remain. | Allocation/active-cap/live-change scope checks and existing 2D particle contracts |
| F18 | Hosts clear held gameplay state on suspension/focus loss/teardown, freeze match-owned Arena respawns and guard modal command/camera routing. Modal discovery is cached rather than scanning the full tree each query. | Pause/focus/timer checks and nested/hidden/removed modal guards |
| F19 | Arena Deathmatch now has acting opponents, score/time limits, explicit terminal signaling, frozen play and once-only shared results/settlement. Unfinished modes remain identified as prototypes. | Real movement, kill/timeout/tie outcomes, pause and result paths |
| F20 | All games have descriptor-owned Help, accurate current documentation and version-aware save-slot restoration. Unknown/future envelopes survive unchanged. CI selects 3D/plugin runtime coverage and retains strict isolated logs. | Help/descriptors, slot versions, CI selector tests and runtime contracts |

Shared decisions: [ADR 0109](../architecture/decisions/0109-cross-mini-game-runtime-contracts.md)
and [ADR 0110](../architecture/decisions/0110-bounded-mini-game-work.md).
Owner documentation: [settings](../systems/settings.md), [progression](../systems/mini-game-progression.md),
[asset catalogues](../systems/ui/asset-catalogues.md), [mod extensions](../modding/extension-contracts.md),
[TCG verification](../games/icons-tcg/verification.md), [TD verification](../games/icons-td/verification.md)
and each mini-game README.

## Verification and performance evidence

Godot `4.7.2.stable.arch_linux.ed1daf0bf`: 35 distinct contract selectors pass across the final
runs and focused corrective reruns. All successful selectors require exit zero, their completion
marker and zero engine/script errors. All runs report no executable source changes during execution.
The TD run includes a whole-project **1,075-script parse with zero failures**; the native classic
Elements suite passes **1,190 assertions**. CI selection passes nine Python tests. `git diff --check`
and changed Markdown link validation are clean.

- TCG/cross-game evidence: `/tmp/festquest-cross-final-tcg-20261014/results.json`, 22/23 initially.
- Corrective evidence: `/tmp/festquest-cross-final-rebinding-20261014/results.json`, 1/1.
- Retained-wave correction: `/tmp/festquest-cross-final-wave-budget-20261014/results.json`,
  2/2, and `/tmp/festquest-cross-final-wave-regression-20261014/results.json`, 4/4.
- TD evidence: `/tmp/festquest-cross-final-td-20261014/results.json`, 12/12.
- Independent clean CI snapshot: `/tmp/festquest-mini-ci-assets-final-evidence-20261014/results.json`,
  10/10, including separate progression writer/reader processes.

The sole initial failure was an old helper assertion expecting raw `(1,1)` diagonal input. Arena's
new analog adapter returns a bounded vector; the shared motor already normalized movement before
this change. The fixture now checks normalized diagonal direction, its existing positive-forward
convention and cancellation of opposing actions. Its focused strict rerun passes; production
movement was not changed to satisfy the obsolete helper expectation. The final benchmark also
caught a guard that conflated invalid expansion with trusted zero-spawn precursors. Separating
validation from an empty queue restores that existing contract; a focused fixture now checks both
zero-spawn compatibility and atomic oversized-wave rejection. The affected strict checks and all
three final benchmark trials pass with the original signature and tick count.

Checks use disposable XDG profiles; no personal user data is used. New CI coverage uses the existing source-hash and
fail-closed log runner. Headless geometry is tested against actual allocated bounds, rather than
requested minimum sizes. Clean CI snapshots omit unavailable 3D asset roots and strip model
references; runtime checks still exercise the supported primitive/fallback paths. Editor imports
emit sandbox TCP/ADB permission messages here; strict runtime checks independently reject all
engine/script errors. A normal network-enabled CI editor environment is still needed to exercise
the complete bootstrap gate.

The TD fixed-seed wave-40 benchmark completed three trials before and after the cleanup refactor:
88.48 versus 85.81 microseconds per tick on this workstation. All six trials produced the identical
`fafe340775d93dbfa70e96cce4567d664b16926bed38bca6c099a3ebf5dcb735` signature and 3,028 ticks.
The final guard-compatible three trials averaged 89.21 microseconds per tick, also with identical
outcomes. The variation does not establish a reliable TD CPU speedup. Allocation reuse and
retained-time scheduling are checked improvements; these timings do not predict Android FPS.
The backlog fixture separately forces a one-microsecond budget and proves identical ordered state
after draining retained simulation time.

Empire's 96-overlapping-source fog probe fell from approximately 17.36 ms to 7.72 ms per tick
(56% less CPU work), with full bitmap parity against the original mask. Unchanged exploration
skips the 16,000-resource fixture scan: approximately 3 microseconds instead of 15–20 ms on its
initial update. These are workload-specific headless measurements, not GPU or thermal results.

Elements profiling located repeated Graveyard button styling/font shaping in the retained
player panels. Installing constant glyph/font/styles once, while retaining live tooltip/layout,
identity, palette and native forecast updates, reduced 100 warmed refreshes from **40.53 ms mean /
44.15 ms p95** to **3.88 ms mean / 4.41 ms p95**. Ten legal native actions (12 causal binding passes)
fell from **44.46 ms mean** to **5.30 ms mean / 7.40 ms p95**. Native command costs in this fixture
were below 0.56 ms, encoding below 0.013 ms and decoding below 0.32 ms. These CPU measurements
include opt-in diagnostics and are fixture/workstation-specific. Existing dense reconciliation,
causal/privacy presentation and native device-action checks pass after the change.

## Acceptance limits

Physical Android and controller testing, safe areas/keyboard occlusion, rendered GPU frame
percentiles and thermal behavior have not been exercised in this environment. These hardware
acceptance parts of F02/F03/F04/F14/F15/F16/F17/F18/F20 remain unverified. Synthetic tests establish
routing, geometry, lifetimes and bounded work; they do not certify device comfort or frame targets.
Atomic native calls, AI planning, texture upload and model construction cannot be preempted by a
cooperative frame budget. The metrics expose those remaining measurement boundaries. A compiled engine with 3D modules
removed has not been executed here; the pure-stat adapter avoids static 3D dependencies and the
asset-stripped CI snapshot is independently exercised.
