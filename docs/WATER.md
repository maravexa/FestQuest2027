# Water — the FF27 overworld water system

The reusable water layer for every FF27 overworld map. It cleanly separates two concerns that the old
per-chunk water mesh conflated (which caused the gridded coastlines, "air-cube" holes and shore gaps):

| Concern | Owner | Notes |
|---|---|---|
| **"Is there water here / how deep?"** (the field) | `WaterSurface.base_level_at()` → `BiomeMap.water_level_at()` / `IslandOceanProvider.water_level_at()` | The STILL line. Pure on (x, z). Depth/navigability/swim-classification read this. |
| **"What surface do I rest ON?"** (displaced) | `WaterSurface.level_at()` = base + `OceanState.surface_offset_at()` | Adds the wave offset in OCEAN mode. SEAT bodies/boats here so they bob with the drawn swell. |
| **"Draw the surface"** | `OceanRenderer` (constant-sea maps) / `ChunkManager._compute_water_arrays` (inland field water) | See below. |

On a LAKE / non-ocean map the two surface queries are identical (wave offset 0).

## Two render paths

### 1. OceanRenderer — constant sea level (the island, and any map that declares a global sea)
`ff27/scripts/ocean_renderer.gd` (`OceanRenderer`, a `MeshInstance3D`). **One camera-following flat
plane** at `sea_level`, transparent, extending UNDER the land. The opaque terrain drawn in front of it
**occludes the shoreline**, so the coast is pixel-perfect at any slope — no per-cell water mesh, none of
the stair-step / air-pocket / shore-gap artefacts. It is **one draw call** regardless of map size.

- **Colour + shore foam + wave amplitude** come from a **CPU-baked depth field** (`sea_level − ground`),
  baked into an `RGBA8` texture (8-bit-normalised so it filters on any integrated GPU — no screen-space
  `DEPTH_TEXTURE` read, Compatibility/GL3.3-safe). Rebaked synchronously only when the player crosses a
  coarse grid (`DEPTH_RECENTER`), `depth_tex_size²` height samples — cheap and rare.
- **Waves** (`ocean.gdshader`) displace the plane vertices in WORLD space (so the swell never swims as
  the plane follows the camera). The vertex sum is the **exact mirror** of `WaterWaves` (`water_waves.gd`)
  — change one, change both. With depth the swell grows in **amplitude** AND **wavelength**
  (`deep_wave_length_mult`) and slows its **clock** (`deep_wave_speed_mult`): shallows are calm, deeps
  roll as big, slow, long swells rather than fast chop (which would jitter a boat sampling across its hull).
- **Rogue waves**: deep-ocean only, scheduled by `OceanState`, a gaussian swell enveloped up/down over
  its lifetime, pushed to the shader AND read by `WaterWaves` so the galleon-height swell lifts the boat.

### 2. ChunkManager per-chunk mesh — inland FIELD water (lakes/ponds/bog/oases on the infinite map)
Where the water level is a spatial field (different biomes at different levels), the chunk water mesh
stays. Its shoreline is now **per-vertex alpha-feathered** (`shore_fade_depth`): each quad corner's
opacity fades to 0 at the waterline, so the edge follows the terrain crossing smoothly instead of
stepping cell-by-cell. Skipped entirely in `island_mode` (the OceanRenderer owns island water).

## The data contract — `WaterConfig`
`ff27/types/water_config.gd`. One per map. `mode` (LAKE flat / OCEAN waves), `sea_level`, the render
plane size/tessellation, the depth-tint ramp (shallow/mid/deep + foam, `shallow_depth`/`deep_depth`),
the **murk ramp** (`murk_depth` — the depth by which opacity reaches ~full, usually shallower than
`deep_depth`, so shallows stay clear while the deep ocean turns murky/dark and hides the seabed at
range), the **animated shore foam** (`foam_band` width + `foam_scale`/`foam_scroll_speed` for the
texture-free churn that covers water/shore gaps), the wave params (amplitude/length/speed), and the
rogue params. A map builds one (see `IslandMap._build_water_config`), installs it on
`OceanState.set_active()` so the swim/boat surface matches, adds an `OceanRenderer` with it, and
`OceanState.clear()`s on exit.

## Quality tiers — `VideoSettings.water_quality` (Low / Mid / High)
Pause → Video → **Water Quality**. `OceanRenderer` reads the tier: it scales the plane subdivision
(`QUALITY_SUBDIV_MULT`) and pushes a `quality` uniform the shader uses to gate tiered FX, re-applying
live on change. **Low** = the tuned 1-draw-call plane + cheap fragment FX only (organic foam churn, depth
murk). **Mid** adds the organic sun-sparkle glints + the **fresnel sky reflection** (a second-render-FREE
reflection: at grazing angles the surface takes the sky/horizon colours + a sun glint, rippled for
shimmer; `OceanRenderer._update_reflection_uniforms` feeds the live sky palette + sun). **High** swaps the
fresnel for a **true planar reflection** (`PlanarReflection`: a half-res `SubViewport` renders the scene
from a camera mirrored across the sea plane, sampled by the shader as `reflection_tex` — a real second
scene render, so **run Pause → Performance → Measure Scene Costs** after enabling it) and turns on the
**foam-spray** particles (`OceanFoamSpray`). Fragment-only FX never touch the vertex wave sum (which must
mirror `WaterWaves`).

### The organic-noise fix (sparkle + foam)
The old sparkle/foam field was a product of a few sines; thresholding its peaks produced a perfectly
regular **grid of white circles** (geometric + faintly psychedelic). `ocean.gdshader` now uses hashed
value-noise **fbm** (`hash21`/`vnoise`/`fbm`, a domain-warped `foam_churn`) for both the shore foam and
the open-water sparkle, so the blotches/glints read organic and non-tiling. The fresnel/planar reflection
also uses a cheap `ripple_normal` (3 value-noise taps) to shimmer.

### 3D marine fog patches — `OceanFog`
The Compatibility renderer has **no `FogVolume`** and the Environment's exponential depth fog is uniform,
so patchy sea fog is faked with a handful of large, soft, low-alpha camera-following billboards
(`CPUParticles3D`, the `WeatherSystem` idiom) hanging just above the water line and drifting on the wind.
Emission is gated to when there's actually water near the player (marine-only). Spawned by `OceanRenderer`
on OCEAN maps.

### Reflection layer note
The water plane is moved to its own visual layer (`OceanRenderer.WATER_VISUAL_LAYER`) so the planar-
reflection camera's cull mask can exclude it (it can't reflect its own underside). The main overworld
camera renders all layers, so the water still draws normally.

## The clock — `OceanState` (autoload)
`ff27/scripts/ocean_state.gd`. Owns the wave clock `time` and the rogue scheduler, holds the one active
`WaterConfig`. Only ticks while an OCEAN config is active, so non-ocean maps pay nothing.

## Buoyancy seam
`WaterSurface.level_at()` (displaced) is the single seam: the player's swim float target
(`_process_swim`), the boat seating (`_process_boat`) and the hull transform (`Boat.set_ridden_transform`)
all read it, so they bob with the drawn waves automatically. The boat additionally samples the surface
at bow/stern/port/starboard to **pitch and roll** onto the swell (`Boat._ride_surface`). Depth /
navigability checks (`PlayerController._navigable`, plant rooting) read the STILL `base_level_at()` so a
wave trough never falsely beaches a boat or wobbles plant placement.

The **swimmer** is a special case: its swim/wade **classification** (`_evaluate_water`) reads the STILL
line, and `_process_swim` **clamps the body centre** at the still line (`_clamp_swim_y`, mirroring
`shark_creature._clamp_y`). Otherwise a crest/rogue could float the player above open water and flip them
into walk/sprint movement — the old "skate on the surface" bug. The bob target still uses the displaced
surface, so the visual bob is intact; the clamp only caps the crest.

## Tuning knobs
- Ocean look/feel: the `WaterConfig` fields (per map). The island's are in `IslandMap._build_water_config`.
- Murkiness: `WaterConfig.murk_depth` + a high `color_deep` alpha. Shore foam: `foam_band` (ring width) +
  `foam_scale`/`foam_scroll_speed` (churn). Wave calm: the shared `WaterWaves` tables (`LEN/AMP/SPD_MULT`)
  **must be mirrored in `ocean.gdshader::vertex()`** + the per-map `wave_*` fields.
- Inland shoreline softness: `TerrainGenProfile.shore_fade_depth` (moddable, global).
- Plane reach vs. fog: `WaterConfig.plane_extent` — size it so the plane edge sits deep in the map's fog.

## The "waves speed up when I sprint" note (analysis + the land fix)
Not a bug in the clock. `OceanState.time += delta` is pure wall-time with **no velocity coupling**. The
apparent speed-up is a **traversal / Doppler** effect — a faster observer crosses the world-space wave
field quicker and meets crests at a higher rate. For **boats** the longer/calmer swells + a moderate
`BOAT_SPRINT_MULT` + slower `Boat._ride_surface` tilt ease keep it gentle.

For the **player on land** the on-foot `SPRINT_MULTIPLIER` (5×) is much higher, so sprinting along the
shore whipped the crests past. `OceanRenderer._update_wave_drift` softens this: a lagged **`wave_anchor`**
chases the player capped at `WAVE_ANCHOR_FOLLOW_SPEED` (~1.3× walk), and the lag (`player − anchor`,
capped at `WAVE_DRIFT_MAX`) is pushed to the shader as **`wave_drift`**, subtracted from the swell
sampling position so the crests ease past instead of racing. It's **visual only** and ~0 whenever the
buoyant surface matters (walking/swimming are under the cap → drift ~0), so the `WaterWaves` mirror still
holds where it counts. It is switched **OFF while boating** (`PlayerController.is_boating()`): a boat
samples the true un-drifted surface, and its own gentler sprint already tames its Doppler.

## Visual-technique menu & boat-combat roadmap
The tiered "Y2K ocean" technique options (toon bands → scrolling normals → planar reflection → SSR-out)
with per-technique perf tradeoffs, and the pirate-ship-wars boat-combat roadmap (ship HP → cannons →
boarding → naval AI, built on the existing `Boat`/`ShipBlueprint`/`ShipRegistry` foundation), live in the
approved plan file for this work. Reflection (Mid) and foam-spray particles (High) are the outstanding
tier features — plumbed via `water_quality` but pending in-editor wiring + a Measure Scene Costs pass.

## Known follow-ups
- **Planar reflection + foam-spray are now wired** (Mid = fresnel sky reflection, High = true `SubViewport`
  mirror + `OceanFoamSpray`). Still to do in-editor: run **Measure Scene Costs** on High to record the
  second-render GPU-ms, and eyeball the mirror (no Godot in CI here) — `PlanarReflection` uses a proper
  look-at basis + a shader `reflect_flip_x` toggle (default true); flip it if the mirror is laterally
  reversed. The Compatibility renderer has no oblique near-plane clip, so the mirror can include seabed
  just under the waterline near shore (subtle behind the ripple + fresnel weighting; tune `planar_distort`
  / `reflect_strength`).
- Exposing the ocean `WaterConfig` knobs in the Map Maker UI / `IslandGenConfig` token (today they're set
  in code in `IslandMap`). The data seam (`WaterConfig`) is in place; only the editor wiring is pending.
- The finite festival map's single `WorldBuilder._build_water` mesh is unchanged (only the Bog floods,
  coarse) — it can adopt the same alpha-feather / animated foam if more festival water is added.
- `OceanState.time` advances in real time even while the overworld is paused behind CyberGIRL (the
  autoload isn't under the paused layer), so the swell phase steps once on resume — cosmetic.
