# Arena sky, combat and HUD

## Sky and experiment

Arena uses `ia_sky.gdshader` and the scene-owned shared lighting renderer. Its
600-second pausable cycle starts at 0.35; dawn/noon/dusk are 0.25/0.5/0.75. Only
Arena changes `DayNightLightingProfile.orbit_offset`; the overworld default is
unchanged. A single shadowed light follows the sun, switching to the opposing moon
at night, while the astronomical directions remain available to the sky. The combat
profile keeps ambient illumination at least 0.6 (night 1.0).

Clouds default on and use three noise samples, a scene-owned clock quantized to 5 Hz,
and no shader TIME dependency. The sky has a 32px incremental radiance map and colour
ambient lighting. Orbit uniforms still change during the cycle; quantizing clouds
alone does not promise a 5 Hz radiance update. Fog affects 12% of sky, preserving
clouds and celestial disks above the unchanged 22 m coliseum. Sky Clouds is a per-game
Video option. Shadows, fog, AA and particles retain their existing setting owners.

Video also offers **Black Sun Experiment: Off / Subtle / Full**; Off is default.
This is authored false infrared, inspired by material-dependent infrared capture
([Greig Fraser interview](https://www.arrirental.com/en/about/overview/news/interview-on-dune-part-two-with-greig-fraser-acs-asc)).
It cannot estimate spectral reflectance from RGB. Reviewed material classes have
independent tonal targets: stone 0.82, floor 0.36, recess 0.045, stock skin 0.95,
stock garments 0.16. Visible luminance retains texture detail within those targets;
it does not select a material's target. The shader retains scan UV/triplanar scale,
normal/roughness inputs and ordinary lighting. Known toon/garment shader variants
retain their existing shading code. Unknown/custom materials keep their original
appearance. HUD, gates/aisle lights, pickups, weapons and impacts retain semantic
colours. No extra scene render, fullscreen mask or per-object light is added.

Variants are local to a world and shared by original material/tone. They warm at
zero strength while the match mounts; Off restores the exact original overrides
after that warmup and on subsequent toggles. Other worlds/material resources are
never edited. Night comparisons, like daylight comparisons, require readable
combatants and pickups; this experiment remains opt-in pending device acceptance.

## Attack ownership and controller

Sword presentation assembles `bp_sword_basic` through the existing WeaponAssembler,
ModelMeshBuilder and GearFit path. It retains the repository cutlass provenance;
no new texture/mesh pack or film asset is shipped. A missing assembly falls back to
the existing procedural silhouette. Mounted swords follow the hand's real sword
clip; the first-person silhouette has a matching timed swing instead of double
animating the third-person blade.

Melee has startup until 28% of the unchanged card-derived cadence, active contact
from 28–52%, then recovery until 100%. Sword_A (generic attack fallback) is scaled
to that cadence and locks the action pose through recovery. Spell and ranged use
their own available cast/shoot states. Movement remains code-driven and can continue
during an attack. Crouch remains a visual stance, with the existing full capsule.

One trigger spends one ammo unit and emits one start event. During melee's active
window the world resolves three overlapping capsule samples along the elapsed
24-degree arc, including initial overlap and a tick spanning the whole active
window. Each sample is bounded to 16 broad-phase results; occlusion rays reject
victims behind solid cover. A per-swing victim set prevents repeated damage. Each strike damages at most one
victim, preserving the previous single-pellet damage ceiling. Range
stays 2.5 m, damage/cadence remain IAWeapon's card-derived values, and scoring remains
world-owned. Bow/spell keep immediate 55 m hitscan. No overworld charge/combo damage,
finisher multiplier, stamina charge or attack queue is imported.

Swap/equipment replacement, death, roll and match end cancel pending contact without
refunding ammo or resetting cadence. Pause freezes it. Roll starts only when grounded
and owns the body; attacks cannot start during a roll. Held fire continues to chain
at the existing cadence once recovery ends.

Pointer capture is requested only while the owning window has focus; focus loss
retains the existing pause/release path. Captured mouse input uses unscaled `screen_relative`; mouse and stick sensitivity
are independent, with 50/75/100/125/150/200% presets. Controls also exposes vertical
inversion and 10–30% look-stick deadzone. Defaults preserve 100% speed and 20% deadzone.
Namespaced remapping/touch actions remain authoritative. Camera position uses
exponential easing for consistent convergence across frame rates, preserving direct
look response, existing spring-arm collision/parallax and exact respawn reset.
Shared motor speed, 5x sprint, acceleration, jump buffering/coyote time and gravity
are unchanged. This pass does not claim physical controller feel or crouch clearance.

## Shared HUD identity

`shared/ui/hud_identity.gd` is passive: callers supply texture, authored ArtFocus,
name and UI context, then append game-specific stats to its details column.
The picture holder is strictly square regardless of source texture or neighbouring
stats; ArtFocus supplies the same square crop used by TCG. Names use the responsive
STAT role and smart wrapping, with no clipping/ellipsis or length-based font shrink.
A missing picture uses initials on the same dark framed tile.

The shared match-HUD token is `clamp(round(canvas_height * 0.1), 96, 128)` logical
pixels: 108 at the reference 1080 canvas. Arena and Brawl use exactly the same token
and picture crop at the same canvas size. The production TCG board reference measured
209x246 for its *allocated identity control* at a 1908x994 board; that gameplay-owned
control is not a fixed HUD portrait token. Its targeting, HP and preview behavior
remain with TCG. The new HUD token is a compact approximately half-width reference
appropriate beside shooter/platform-fighter stats, rather than copying a board cell.

Arena shows account picture/name from ProfileMgr beside shield-over-health bars;
the bars retain a quarter of canvas width and numeric values. The whole group sits
above the touch movement region when touch is visible. The weapon's contrasting
MELEE/RANGED/SPELL glyph sits left of its name/type/ammo. Brawl uses account identity
for the local player and explicit fighter identity for the opponent, while retaining
percent, stocks, shield squares and meter semantics. TCG/TD/Empire's existing board,
profile-bar and HUD ownership is not migrated into this passive component.

## Verification

Run `arena_sky_combat` via `tools/run_tcg_contract_checks.py`. Its deterministic
manual attack clock exercises startup, large-step active contact, deduplication,
wall/range/overlap, cadence, cancellation, pause and missing-clip fallback on the real
world/rig. It checks sensitivity conversion and 30/144 Hz camera convergence.

With `--visible` it renders production Arena/Brawl/TCG contexts, long names and all
weapon types at 1024x600, 1024x768, 1280x720, 1920x1080, 2560x1080 and 3840x2160,
normal/enlarged text and touch. It captures actual sword poses, celestial bodies and
normal/Black Sun at identical day/noon/dusk/night times, including Effects Off and
all elemental pickups. Frame-time percentiles, draw calls, primitives and texture
memory are desktop source evidence; device thermal/physical inputs/exported runtime
require separate acceptance. Keep arena_coliseum, arena_presentation,
arena_quickplay_smoke, arena_rendered, arena_brawl_runtime, brawl_slice,
brawl_rendered, cross_game_settings_vfx and minigame_rebinding as regressions.

See the [acceptance report](../../audit/2026-11-17-arena-sky-combat-and-hud.md) for
actual clean candidate results, GPU/cold-cache measurements and outstanding device checks.
