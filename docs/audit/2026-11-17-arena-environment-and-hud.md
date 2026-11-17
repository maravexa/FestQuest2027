# Arena environment, operative and HUD acceptance — 2026-11-17

## Delivered behavior

The scoreboard now ignores source artwork's intrinsic minimum size, bounds portraits
to 80×80, wraps names and scrolls dense rosters beneath fixed headings. Shield sits
above health in a quarter-canvas-wide bottom-left cluster, with current/max values
and bars at least 32 logical pixels tall. Touch reserves the area above movement.

[ADR 0208](../architecture/decisions/0208-scene-owned-day-night-lighting.md) records
the explicit-reference shared lighting renderer/profile and shared sky implementation.
The overworld retains clock, map, interior, fog and quality policy. Arena has its own
pausable 600-second clock and a readable night profile. Its single directional light
follows the visible moon at night; per-game fog/glow settings remain authoritative.

Proving Ground has [documented CC0 1K materials](../../icon_arena/assets/materials/README.md)
and overlapping collidable perimeter walls. Measured motor jump rise is 1.500826 m.
The conservative cover-inclusive requirement is 4.86 m; three times that rounds up
to 15 m. Elevated sprint/jump and corner cases remain contained. Recovery changes
position/velocity without scoring or changing health. Custom maps keep their prior
material/containment contract.

The reproduced black pickup was the black-ink 512 px ammo glyph rendered 1.28 m wide,
covering the original 0.4 m orb. Ability orbs in the same Compatibility probe already
showed their elements. The final glyph shader samples alpha only and supplies element
colour explicitly on a 0.225 m quad. Orbs now have 0.15 m radius and a 0.45 m halo;
collection remains 0.7 m. Dawn/noon/dusk/night captures retain hue with bloom and
particles disabled. No per-pickup dynamic light is allocated.

[ADR 0209](../architecture/decisions/0209-arena-operative-avatar-adapter.md) records
the Arena-only stock-body migration through the injected overworld builder. Named
characters/custom scenes retain their own routing; generic replacements retain card
identity and source-body presets rather than borrowing the selected player avatar.
One animator owns the body, with real crouch and named hand/back mounts. Other games
retain model selection. Whole-screen captures cover idle, crouch, roll, firing,
death, respawn and first-person forward/full-down framing.

## Local evidence

Pinned engine: `4.7.2.stable.official.ed1daf0bf`, Compatibility renderer, RX 6700 XT,
Dummy audio, disposable profiles, full imported source avatars (not primitive-only
prepared-source substitutions). Evidence root:
`/home/mara/Documents/Codex/2026-11-16/task-9/`.

| Check / evidence | Result |
| --- | --- |
| `release-headless` | PASS: arena_presentation (18.11 s), arena_quickplay_smoke (25.92 s), arena_brawl_runtime (4.83 s); zero runner errors; unchanged source manifests |
| `release-presentation-rendered` | PASS: 61 captures, zero failures/errors; 112.98 s; unchanged source manifest |
| `release-rendered/arena_rendered` | PASS: existing 94-context production menu/touch/pause/weapon fixture; 95.33 s; zero errors |
| `shared-regression` | PASS: mini_game_ui, asset_picker_virtualization, menu_action_button; zero runner errors |
| `parse-final.log` | PASS: 1405 scripts, zero new failures / known-broken |
| Static checks | PASS: docs verifier, 244-selector Testing Editor catalogue, whitespace check and all six downloaded asset hashes |
| Production overworld phase probe | Captured morning/noon/evening/midnight on modified source and untouched `6937a02d`; matching sun energies/exposures and whole-screen review. Both visible runs produce the same 220 pre-existing null-material diagnostics; both 90-frame headless boots produce the same 55. This is baseline comparison, not a clean overworld runtime pass. |

The layout matrix requests 1024×600, 1024×768, 1280×720, 1920×1080, 2048×1080,
2560×1440, 2560×1080 and 3840×2160 with normal/enlarged text. Captures log actual
canvas/window dimensions. The project's stretch policy uses a 1920×1080 canvas for
standard/letterboxed sizes, 2048×1080 and 2560×1080 for those wide windows, and a
1920×1080 canvas at exact 3840×2160 fullscreen. An earlier windowed 4K attempt was
clamped to 3840×2044 and is not counted as exact 4K acceptance. Assertions cover
quarter-width bars, responsive text metrics, square real portraits, long names,
sparse/dense rosters, last-row reachability, held-Tab resize/release and touch-region
separation. Existing synthetic controller/keyboard/pointer checks remain passing.

Steady uncaptured 1920×1080 desktop sample: median 16.660 ms, p95 17.620 ms over
120 frames after warmup. The all-element showcase reports 235 draw calls / 385
objects and 160,496,868 texture bytes for the complete mounted scene, including UI
and avatar assets. These are diagnostic scene/global monitor values, not isolated
texture-palette memory or a sustained performance benchmark. PNG-write frame times
are excluded from the steady sample. Six source JPEGs total 4,002,199 bytes; imports
provide mipmapped desktop S3TC/BPTC and mobile ETC2/ASTC payloads.

## Failures investigated and remaining acceptance

Early attempts caught and fixed detached-tree global-transform errors, overly large
black ammo glyphs, night floor clipping and incorrect test lanes outside the new
perimeter. The expected orb radius changed with the requested visual reduction.
A later live canonical-map assertion failed against the unchanged body export; the
full issue is recorded in [the body_v1 finding](../findings/2026-11-17-body-v1-bone-map.md).
The final fixture verifies the actual exported animation rig and logs the historical
mapping audit separately. Complete frozen skeleton_v1 bone-map conformance remains
unclaimed; no frozen map/profile was rewritten to mask this finding.

Editor import attempts under the sandbox retain socket/ADB-listener diagnostics;
these are not successful workstation-listener/device checks. Existing invalid-UID
fallback and unknown-pendant warnings remain in logs. No hosted CI, builds, exports,
real profile writes or device installation were used.

Physical Android/touch/controller ergonomics, integrated-GPU/thermal endurance,
audible mix and exported-runtime acceptance remain pending. Source desktop images
and synthetic input do not certify those devices. General bot navigation, prototype
CTF/Control and active-match recovery retain their existing limits.
