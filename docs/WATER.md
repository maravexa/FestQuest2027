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
the wave params (amplitude/length/speed), and the rogue params. A map builds one (see
`IslandMap._build_water_config`), installs it on `OceanState.set_active()` so the swim/boat surface
matches, adds an `OceanRenderer` with it, and `OceanState.clear()`s on exit.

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

## Tuning knobs
- Ocean look/feel: the `WaterConfig` fields (per map). The island's are in `IslandMap._build_water_config`.
- Inland shoreline softness: `TerrainGenProfile.shore_fade_depth` (moddable, global).
- Plane reach vs. fog: `WaterConfig.plane_extent` — size it so the plane edge sits deep in the map's fog.

## Known follow-ups
- Exposing the ocean `WaterConfig` knobs in the Map Maker UI / `IslandGenConfig` token (today they're set
  in code in `IslandMap`). The data seam (`WaterConfig`) is in place; only the editor wiring is pending.
- The finite festival map's single `WorldBuilder._build_water` mesh is unchanged (only the Bog floods,
  coarse) — it can adopt the same alpha-feather if more festival water is added.
- `OceanState.time` advances in real time even while the overworld is paused behind CyberGIRL (the
  autoload isn't under the paused layer), so the swell phase steps once on resume — cosmetic.
