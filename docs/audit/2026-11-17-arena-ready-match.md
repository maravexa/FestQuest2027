# Arena ready-match redesign — 2026-11-17

## Design and delivery

Mara's hands-on rejection exposed a weakness in the previous acceptance criteria: proving shared-grid inheritance and containment did not establish a usable match setup. The old screen also constrained artwork to an 84-pixel icon slot. The replacement opens a ready match with its operative, arena, AI count, objective and camera visible together. Green Start has initial focus and remains in a fixed footer.

An explicit Change Operative route opens the actual shared ImagePickerGrid/VirtualAssetGrid. Shared asynchronous Artwork subscriptions now draw full tile artwork with aspect-preserving cover crop and responsive wrapped names over a dark backing. Match Options uses shared action controls for camera/maps, with prototype practice modes separately disclosed. One available map is shown as information; additional maps become choices. Back restores the originating focus. No shared picker, text or button implementation was edited.

[ADR 0207](../architecture/decisions/0207-arena-ready-match-flow.md) records primary-source research from Halo Support and Bethesda's Quake Champions updates, the design inference and the superseded four-grid composition. Those sources support distinguishing a ready lobby from customization and reducing friction before play; they do not dictate Arena's layout. The previous combat/input contract remains intact.

## Local verification

Pinned engine: Godot `4.7.2.stable.official.ed1daf0bf`. Prepared source and disposable profiles under `/home/mara/Documents/Codex/2026-11-16/task-4/`. Changed runtime/fixture bytes were compared with the shared main checkout. No hosted CI, export or personal-profile mutation.

| Evidence directory | Result |
| --- | --- |
| `arena-setup-final-rendered` | PASS, 94 captures, zero fixture failures/runner errors, 73.28 seconds |
| `arena-setup-final-headless` | PASS: final production Quick Play/pickup/AI/combat/victory smoke (24.62 s), mini_game_ui (3.52 s); zero runner errors |
| `arena-setup-headless` | PASS: shared asset_picker_virtualization (4.88 s), menu_action_button (4.63 s); earlier smoke also passed |
| `arena-setup-text/output.log` | PASS: text standard, 84 checks / zero failures |
| Static checks | `git diff --check`, catalogue check (243 selectors), Arena local documentation links; strict text lint: zero errors, one existing currency_symbol computed-size warning |

The rendered matrix uses 1280×720, 1920×1080, 1024×600, 1024×768 and 2560×1080, each with normal and enlarged handheld text floors. Canvas is 1920×1080 for the first four and 2560×1080 for ultrawide; nonmatching aspects letterbox. Full screens cover main menu, sparse and changed ready states, dense chooser, long selected name, normal/practice options, touch match, pause and weapon visuals, plus empty-roster recovery.

Assertions check actual shared classes; loaded artwork and tile coverage; responsive label metrics and long-name wrapping; no scrolling on the ready screen; green Start after theme refresh; actual synthetic joypad direction/confirm/cancel and keyboard Enter/Escape events; focus restoration; pointer selection and release-outside cancellation; custom-map identity and removal fallback; persistent selections; gameplay touch/HUD separation. Victory smoke still uses production input, movement pickup, AI, raycasts, ten-kill settlement/save retry and repeat launch, with controlled aim/lane placement and elevated HP to isolate the pipeline from balance.

Initial local attempts found and resolved a typed-WeakRef parser issue, an old narrow shell width and excessive summary height with long names. A sandbox-only rendering attempt could not access X11; the approved display run completed. These attempts remain in the evidence root. Saved-image pixel checks confirmed that apparent missing unchanged text in tool previews was not missing from the PNGs.

## Limits

Inputs and handheld density are simulated. Physical Android/controller ergonomics, true touch gestures, audible mix, thermal/endurance, normal balance and exported builds remain unverified. Card artwork is real; the prepared project strips unavailable authored 3D operative references and uses primitive avatar fallbacks. Audio uses Dummy. Bot pathfinding and active-match recovery retain their existing prototype limits. The change does not claim to finish prototype modes.

Shared-checkout integration is limited to Arena UI/docs/fixtures and runner/catalogue metadata. Git records the final commit and SSH push outcome.
