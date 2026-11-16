# Arena Quick Play foundation — local evidence, 2026-11-16

## Delivered behavior

Arena adopts the opt-in shared menu shell with owned-operative selection, mode/map/view controls, scrolling setup and persistent actions. Admission precedes the run receipt. Proving Ground supplies an authored opening weapon pickup; map editing, validation and JSON loading preserve its positions. Scene-owned presentation consumes real shot/hit/spawn/death/pickup/result events through AudioMgr and shared 3D effects. Effects Off retains basic feedback. Focus-loss pause, pickup lifetime/collection, tracer teardown, touch HUD clearance and third-person camera placement are corrected.

See [Arena contracts](../games/icon-arena/README.md) and [ADR 0204](../architecture/decisions/0204-arena-quickplay-foundation.md).

## Local verification

Pinned Godot: `4.7.2.stable.official.ed1daf0bf`. No hosted CI, exports or user profiles were used. Concurrent Xena edits made the first live-tree manifest unstable, so subsequent checks used a frozen source snapshot prepared with `tools/ci/prepare_contract_project.py`, isolated XDG profiles and prepared imports. The preparation stripped 238 authored model references; captures use primitive fallbacks.

Evidence root on Xena: `/home/mara/Documents/Codex/2026-11-16/task-4/`.

| Evidence directory | Result |
| --- | --- |
| `arena-camera-verified` | `arena_rendered` PASS (32 captures, 19.57s); `arena_quickplay_smoke` PASS (28.03s); zero runner errors |
| `arena-final-regressions` | `arena_brawl_runtime`, `mini_game_ui`, `owned_ui_overlays` PASS; zero runner errors |
| `arena-regressions` | Nine checks PASS: Arena/Brawl runtime, mini-game UI, progress, progress restart, particle runtime quality, audio, audio lifecycle, menu action button, cross-game settings/VFX |
| `arena-parse/bounded.log` | 1,397 scripts parsed; zero failures; `RESULT: PASS` |
| `arena-menu-baseline` | `menu_standards` reproduces the same single failure with HEAD versions of all modified tracked files in the disposable snapshot |

The shared menu failure is `new AI history records use an Icon name`: the fixture expects Chef Julia for the Iron Chef deck. The fixture, deck, profile selection and history code are unchanged by this work. It also failed before restoring HEAD; no unrelated TCG expectation was changed.

`git diff --check` and `python3 tools/ui_test_catalog.py --check` pass (243 selectors). New Arena fixtures are available through the shared runner/Testing Editor.

## Acceptance limits

The smoke enters production Quick Play, spawns two live AI, walks into the opening Area3D pickup, fires actual input through physics/hitscan, kills respawning AI and reaches the normal ten-kill victory. It verifies cover, ammunition, registered cue dispatch, Effects Off feedback, save-failure retry, once-only settlement/navigation and another launch. Controlled lane positions, automated aim and elevated player HP isolate this pipeline from balance; kills and victory are not injected.

Rendered checks request 1280×720, 1920×1080, 1024×600 and 1024×768 windows with normal/enlarged text. Production retains a 1920×1080 canvas and letterboxes other aspect ratios; this is not proof of a native 4:3 canvas. Touch is simulated, and audio uses Dummy. Screens include main, setup, touch match and pause; the camera check places the boom behind the operative.

Physical Android/controller acceptance, audible mix, complete authored model assets, thermal/frame-rate endurance, general bot cover/pathfinding and arena-edge recovery remain unverified or prototype limitations. No active-match process recovery is claimed. The implementation is committed locally on Xena `main` after Mara’s approval; unrelated concurrent changes were preserved. Publishing remains reserved for the coordinated final push.
