# Arena sky, cutlass combat and HUD acceptance — 2026-11-17

Implementation: `e6563c6902ba8ecb753ecdfa63c37133b3a3716b`, based on Xena `main`
`4336966323e97ae6801c51810df0dcd55498968d`. The implementation was pushed to
`maravexa/FestQuest2027` over SSH. No hosted CI was run or enabled.

## Delivered behavior

- Normal blue sky and inexpensive clouds, visible sun/moon and night stars. Arena's
  pausable 600-second clock, aligned orbit and local ambient profile leave the
  overworld orbit/clock/zone policy intact.
- Broad recessed coliseum bays and closed slab portals with heavy piers/lintels and
  one-to-eight light marks. Geometry is **3,920 triangles / nine material batches**;
  the tested seven-metre retaining boundary, eight gates/spawns, ramps and routes
  remain intact. There are no extra dynamic lights.
- Existing overworld Iron Cutlass assembly, real Sword_Regular_A animation and
  startup/active/recovery contact timing. The representative card-derived cadence
  was 0.490196 s, startup 0.137255 s and active end 0.254902 s. Range stays 2.5 m,
  damage stays card-derived and each strike damages at most one victim. Bow/spell
  retain 55 m hitscan. No inventory/blueprint damage bonuses or combo multipliers
  are imported into Arena.
- Grounded roll/action ownership, unscaled mouse aiming, independent mouse/stick
  sensitivity, inversion/deadzone settings and frame-rate-independent camera easing.
  Existing movement/sprint/gravity/jump parameters remain unchanged. Pointer capture
  now checks native window focus, fixing an observed X11 `NO GRAB` error.
- Shared passive square portrait/name presentation in Arena and Brawl. Local players
  use account identity; opponents keep fighter identity and the Arena scoreboard
  keeps operative identity. Names wrap without ellipsis. Shield/health numbers and
  Brawl percent/stocks/shield/meter semantics remain owned by their games. Weapon
  glyphs use light alpha silhouettes on a dark backing, left of the named weapon.
- **Black Sun Experiment: Off / Subtle / Full**, default Off, under Pause → Settings
  → Video. Reviewed material classes have authored independent tonal targets;
  unknown materials keep their appearance. Texture/normal/roughness detail and
  lighting remain in the existing material pass; HUD/pickup/impact semantic colours
  are preserved. Exact original material overrides return when Off. This is an
  artistic false-infrared approximation, not spectral rendering.

See [the current contract](../games/icon-arena/sky-combat-and-hud.md) and
[ADR 0212](../architecture/decisions/0212-arena-sky-combat-and-identity.md).

## Verification method and final results

Pinned Godot **4.7.2.stable.official.ed1daf0bf**, Linux X11, Compatibility/OpenGL 4.6,
Mesa 26.2.4, AMD Radeon RX 6700 XT. Compatibility is the configured desktop and
mobile renderer. Every run used disposable XDG/user-profile directories; no real
profile was copied or reset. Physical input claims are kept separate below.

Concurrent achievements/currency work changed six unrelated sources while an early
main-checkout run was executing. That run correctly failed its stable-source gate;
a partially edited currency API also produced runtime errors. Those changes were
neither overwritten nor included in this commit. Final candidate verification used
an isolated copy of committed `43369663` plus exactly this Arena patch. Its final
runner reports show **zero source changes during execution**.

| Final check | Result | Evidence directory under the task root |
| --- | --- | --- |
| arena_sky_combat (headless) | PASS, zero failures | candidate-logic/arena_sky_combat |
| arena_quickplay_smoke | PASS, zero failures | candidate-logic/arena_quickplay_smoke |
| arena_brawl_runtime | PASS, zero failures | candidate-logic/arena_brawl_runtime |
| arena_coliseum | PASS, zero failures | candidate-logic/arena_coliseum |
| brawl_slice | PASS, including movement/combat/balance fixtures | candidate-logic/brawl_slice |
| cross_game_settings_vfx | PASS | candidate-logic/cross_game_settings_vfx |
| minigame_rebinding | PASS | candidate-logic/minigame_rebinding |
| ui_consistency | PASS | candidate-logic/ui_consistency |
| docs | PASS | candidate-logic/docs |
| arena_rendered | PASS, all 94 required contexts | candidate-rendered/arena_rendered |
| brawl_rendered | PASS | candidate-rendered/brawl_rendered |
| arena_presentation | PASS, 61 captures, zero runtime errors | stable-focus-presentation/arena_presentation |
| All project GDScript forced loads | PASS, 1,424 scripts, zero new failures | candidate-parse.log |
| Testing Editor catalogue | PASS, 252 selectors for this commit | tools/ui_test_catalog.py --check |
| Current TCG documentation | PASS, 28 files, zero issues | tools/verify_tcg_docs.py |
| Scoped Markdown links / git diff whitespace | PASS | local static checks |

The new combat fixture tests real rig hand movement, matching clip/cadence, delayed
contact, an entire active window crossed in one physics step, one-hit deduplication,
the one-victim damage ceiling, wall/range/initial-overlap behavior, pause, roll,
swap/death cancellation and missing-animator fallback. It also checks account
identity, shared square dimensions, long-name wrapping and all three weapon glyphs.
The controller convergence check compares identical target following at 30 and
144 Hz; mouse conversion and controller/touch events are simulated inputs.

Visual contexts include 1024×600, 1024×768, 1280×720, 1920×1080, 2560×1080 and
3840×2160, normal/enlarged text and touch. The presentation fixture additionally
covers 2048×1080 and 2560×1440. Actual production TCG, Arena and Brawl contexts were
captured. The TCG board's allocated identity control measured 209×246 on a
1908×994 board; it was used as a cropping/identity reference, not copied as a fixed
HUD allocation. The shared Arena/Brawl picture holder is 108 logical pixels at the
reference canvas, bounded to 96–128 independently of neighbouring stats.

### Earlier failures and corrections

The original Quick Play fixture occasionally missed an injected fire event when it
sampled only two render frames. It now holds that real input for 100 ms. Direct
melee range tests wait through startup/recovery and isolate camera aim while doing
that timed check; they still exercise the real pawn/world resolver. Real input,
AI damage, kills, normal ten-kill victory, pickups, respawn, save retry and repeat
launch remain checked.

A desktop focus change legitimately paused production physics while the long
presentation fixture continued manually ticking a motor, then invalidated cached
scoreboard controls. The snapshot fixture now avoids taking desktop focus,
restores only its owned test world if interrupted, preserves its requested
scoreboard/scroll state and reacquires controls after awaits. Independent Quick
Play coverage retains real product focus/pause checks. These changes do not turn a
failed parse/runtime error into an ignored success: the final strict fixture has
zero engine errors.

Sword snapshot sampling now restarts a paused AnimationPlayer before each seek and
waits for the skeleton's deferred update. An independent probe and a retained
assertion verify that the imported hand actually moves through the contact phase;
checking only the logical action name would not establish that.

## Warm rendering comparison

The captured three-operative scene contains an ability and ammo pickup for every
element. Comparison pickups are frozen so their expiry/bob cannot change the
workload. The same camera route, time of day, settings and 120-frame sample are
used for Normal → Full → Off. Particles/bloom are off. GPU values below sum the
Arena SubViewport and root viewport render timers; wall-frame values include the
60 Hz presentation cap. Captures are disabled during timed samples.

| Phase | GPU median normal / Full / Off (ms) | GPU p95 normal / Full / Off (ms) | Full wall-frame median / p95 / p99 (ms) |
| --- | --- | --- | --- |
| Opening day | 4.527 / 4.546 / 5.125 | 8.408 / 8.563 / 9.328 | 16.741 / 17.663 / 17.928 |
| Noon | 5.111 / 5.152 / 4.538 | 9.853 / 8.317 / 8.515 | 16.661 / 17.770 / 17.874 |
| Dusk | 4.610 / 4.543 / 4.556 | 8.376 / 8.333 / 8.766 | 16.716 / 17.561 / 17.846 |
| Night | 4.617 / 4.586 / 4.602 | 8.674 / 8.267 / 8.363 | 16.624 / 17.791 / 18.142 |

These samples do not establish a statistically significant performance win/loss;
the optional treatment remained within observed baseline variation on this GPU.
The process texture counter stayed 162,458,080 bytes (154.93 MiB), including cached
UI/other-game content. Draws were 317–319 and primitives about 107k in this crowded
route; these are whole-process renderer counters, not exclusive Arena allocations.
No second scene render, fullscreen mask or per-object light was added.

The original stationary presentation baseline measured 16.684 ms median / 17.851 ms
p95 at 1920×1080. The final stable presentation measured 16.734 / 17.588 ms. Both are
capped desktop wall-frame samples, not proof of an uncapped rate or phone budget.

## Cold startup diagnostic and remaining acceptance

Separate processes used an empty copied Godot shader cache and
`MESA_SHADER_CACHE_DISABLE=true`, while leaving imported assets and OS filesystem
caches available. A small three-operative scene produced:

| Diagnostic | Synchronous world build (ms) | Maximum of first 15 frame intervals (ms) | Later median / p95 (ms) |
| --- | --- | --- | --- |
| Production Off, ordinary variant warmup | 906.746 | 3600.934 | 16.678 / 17.765 |
| Production Full | 858.748 | 3503.798 | 16.704 / 17.968 |
| Off, originals restored before first draw | 975.722 | 3891.707 | 16.733 / 17.848 |
| Diagnostic with optional adapter preparation skipped | 672.353 | 3902.622 | 16.732 / 17.699 |

These are one-shot diagnostics, not isolated compiler timings or a startup
optimization claim. **Cold first-render stalls remain substantial even without the
optional adapter.** Do not describe this work as certifying smooth cold startup.
The normal/full steady comparison is warm-cache evidence; the experiment remains
optional and Off by default. No system or main-checkout shader cache was deleted.

Not performed: physical Android touch/controller acceptance, integrated-GPU/phone
thermal endurance, audible mix, alternate Vulkan renderer or exported-runtime
verification. No APK/export was built in this pass. Crouch remains a visual stance
using the full collider. The historical body_v1/CharacterBoneMap naming mismatch
also remains documented in the [existing finding](../findings/2026-11-17-body-v1-bone-map.md);
this pass verifies actual clips/mounts/hand motion, not complete skeleton_v1 mapping.
Existing asset-UID fallbacks and the unknown `pendant` inventory warning remain
baseline warnings and are not hidden by the runner's error gate.

## Retained local evidence

Task root: `/home/mara/Documents/Codex/2026-11-16/task-18/`.

- `candidate-logic/results.json`, `candidate-rendered/results.json` and
  `stable-focus-presentation/results.json`: final clean candidate reports.
- `main-focus-visible/arena_sky_combat/`: actual main-source sky/HUD/cutlass captures
  and GPU comparisons. Its selector passed; the overall combined run was rejected
  for concurrent unrelated source changes described above. Treat that distinction
  explicitly when citing the measurements.
- `stable-source-proof.json`: frozen base and scoped file hashes.
- `candidate-parse.log`: complete force-load result.
- `cold-probe-results.json`, `cold-probe-no-warm/output.log` and
  `cold-probe-no-adapter/output.log`: startup diagnostics.
- `diagnostic-probes/`: retained startup/rig probe sources, outside the project.
- `commit-result.json` and `reviewed-arena.patch`: exact implementation commit scope.

Representative images are `main-focus-visible/arena_sky_combat/captures/`:
`celestial_0.35_mode_0.png`, `celestial_0.35_mode_2.png`,
`celestial_0.0_mode_0.png`, `sky_0.35_mode_2.png`,
`hud_1024x600_true.png`, `brawl_1024x600_true.png`,
`cutlass_phase_0.4.png` and `cutlass_firstperson.png`.
