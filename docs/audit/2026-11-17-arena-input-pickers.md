# Arena input, weapon and picker follow-up — 2026-11-17

## Delivered

All four Quick Play selectors extend the existing ImagePickerGrid and instantiate its VirtualAssetGrid. Arena supplies owned operative, mode, map and view entries; the shared component owns asynchronous artwork, virtualization, logical navigation and selection. Cell names wrap and reflow, and shared menu styling distinguishes selected choices without dimming readable text. The footer remains outside scrolling content.

MiniGameSettings now declares Arena left-mouse fire, right-mouse held zoom and wheel zoom adjustment. Keyboard/controller mappings remain independent, with matching controller and touch actions. Sword strikes reach 2.5 m; bow and spell both reach 55 m. Bow FOV steps are 45/37.5/30 degrees; spell steps are 25/20/15/10. Sword has no scope. Third-person crosshair targeting accounts for the camera offset without extending the authoritative strike range.

Sword, bow/arrow and glowing hands have lightweight procedural held/first-person/pickup visuals. Pickups use a 0.20 m visible radius, 0.35 rad/s rotation and the source element; collection remains forgiving at 0.7 m. Shared ElementPalette, ProjectileFx3D, ImpactBurst and AudioMgr provide elemental presentation. Explicit silence and Effects Off remain respected. Soft glow stays visible in Compatibility without requiring postprocess bloom.

See [ADR 0206](../architecture/decisions/0206-arena-weapon-input-and-pickers.md) and [Arena contracts](../games/icon-arena/README.md).

## Local evidence

Pinned Godot `4.7.2.stable.official.ed1daf0bf`, frozen prepared source and disposable profiles. No hosted CI, export, installation or real-profile mutation. Evidence root: `/home/mara/Documents/Codex/2026-11-16/task-4/`.

| Evidence | Result |
| --- | --- |
| `arena-feedback-final-headless` | PASS: arena_quickplay_smoke (24.72 s), arena_brawl_runtime, minigame_rebinding, gameplay_device_actions, particle_runtime_quality; zero runner errors |
| `arena-feedback-precommit` | PASS: final arena_quickplay_smoke (24.92 s), minigame_rebinding (3.77 s); zero runner errors; Arena/settings/fixture bytes matched main |
| `arena-feedback-shared-ui` | PASS: asset_picker_virtualization and mini_game_ui; zero runner errors |
| `arena-feedback-picker-reviewed` | PASS: arena_rendered, 51 captures / zero failures / zero runner errors, 34.09 s |
| `arena-feedback-parse/output.log` | PASS: 1,399 scripts, zero parse failures |
| Static checks | git diff --check; Testing Editor catalogue check (243 selectors); local Arena documentation links |

Smoke evidence includes actual InputEventMouseButton fire/zoom/wheel events, trigger and synthetic touch zoom, pause/focus/death FOV cleanup, range boundaries through actual pawn.fire/world raycasts, a third-person mouse-driven sword hit, elemental particle emission, registered sound dispatch and explicit silence. Production menu admission, Area3D pickup, AI movement/fire/deaths, normal ten-kill victory, save failure/retry, once-only settlement/navigation and second launch remain exercised. Controlled lane positions, automated aim and elevated player HP isolate the pipeline from balance; kills and victory are not injected.

Rendered checks assert ImagePickerGrid inheritance and the actual VirtualAssetGrid instance, absence of dropdowns, sparse/eight-operative rosters, long-name cell fit, directional focus, GUI pointer selection, width-dependent column changes, stable selection and repeated opening. They cover 1280×720, 1920×1080, 1024×600 and 1024×768 with normal/enlarged text, plus three first-person weapon captures. Production retains its 1920×1080 canvas and letterboxes other aspects. An additional saved-image pixel check confirms visible Start text in all 24 setup captures (`start-label-pixels.json`). Apparent missing labels in tool image previews were disproved by byte/pixel comparisons of the saved PNGs; no runtime workaround was introduced.

## Limits and integration

The snapshot strips unavailable authored 3D model references and uses primitive operative fallbacks. Weapon silhouettes themselves are procedural. Controller/touch inputs are synthetic, audio is Dummy, and no physical-device, audible-mix, thermal/endurance or balance acceptance is claimed. Bot navigation and active-match recovery retain the prototype limits documented for Arena.

The follow-up is scoped to Arena on Xena main. Concurrent TCG work was preserved. Shared edits are limited to optional mouse descriptors/labels in MiniGameSettings and the existing runner/catalogue metadata; the shared picker implementation itself is unchanged. Mara authorized the local commit and SSH push after verification; completion is recorded in Git and the task handoff.
