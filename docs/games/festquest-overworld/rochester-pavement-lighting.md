# Rochester night pavement

Rochester's fixture system keeps three nearby real spotlights for car/building
interaction, with actual City-linked fixtures driving a separate visual
lightfield for the paved receiving surface. Their warm, broad footprints show
up on asphalt, lane/junction paint, concrete curbs, and sidewalks without
adding real lights or geometry. The projected contribution is diffuse, not GI
or a substitute for the actual lamps or car lights.

## How it scales

- Every existing fixture supplies its head coordinates, orientation, height,
  and street-vs-elevated type. The city and upper-deck footprint have separate
  size, strength, and receiver lanes in the atlas. Two map-sampled slopes
  follow non-flat pavement; model fit tapers to zero at 2.15 m from the expected
  receiver height. Underpasses and upper roads use independent atlas channels
  even when their world XZ coordinates coincide. A gutter duplicates the
  world-space analytic footprint across page joins, so there is no seam.
- A bounded 64 m page index refers only to populated pages. The expanded city's
  road and junction catalogue exceeded the old 7,600-page cap, disabling the
  entire distant lightfield. The bake now chooses the densest uniform grid
  (24, 20, or 16 interior samples per cell) that fits the existing 21 MiB
  memory ceiling, including page-table and padding costs. All admitted
  pages share one density to preserve bilinear seam continuity. Texture
  upload still uses only two shared textures:
  a compact RGBA8 page table and a linear RG16F atlas. Build sampling is paced
  and the CPU raster runs once on a background worker. Both day and night reuse
  one uploaded field; no per-frame texture uploads or projection objects.
- Current renderer controls fade by the graphics setting (300/420/620 m;
  final 115 m fades smoothly). Daylight exits before any texture sampling;
  twilight fades based on Rochester solar elevation. Surface lookup uses one
  nearest page sample, one filtered sample for each present height band, and
  a local attenuation where the real spotlight already illuminates the ground.
  Camera look direction, remapped HUD controls and vehicle code are unchanged.
- Project shader parameters are consumed only by Rochester-specific pavement
  materials and reset when leaving this world. A texture build owns only its
  CPU input and may be cancelled independently of the scene; recycling an
  outgoing map never waits for that worker. Results publish only to the
  current map generation. Both idle samplers share a one-pixel fallback. The stadium, Overworld interior
  and VR materials do not use them; the shader configuration is independent
  of the launcher's renderer restart settings.

## Reproduce the proof

Use a disposable user-data path (all Godot and profile files are isolated):

```bash
scratch="$(mktemp -d)"
FQ_CONTRACT_USER_ROOT="$scratch" XDG_DATA_HOME="$scratch/data" \
  XDG_CONFIG_HOME="$scratch/config" XDG_CACHE_HOME="$scratch/cache" \
  godot --headless --path . res://tools/verify_rochester_pavement_lighting.tscn
```

For native proof use `tools/capture_rochester_road_audit.sh --pavement-release`
with the pinned Godot build or run the same scene in a working graphics
session with `FQ_PAVEMENT_CAPTURE=1`. The two identical Jefferson Avenue camera views
have **all real spotlights switched off**. The test records drawn-object
counters, captures the pavement A/B, measures lower-pavement pixel differences
at source-identified fixtures beyond the real-light radius, and checks the
daylight zero-state. On Xena (Godot 4.7.2, Compatibility, 1920×1080), both render states
submitted 243 draw calls. This stationary run is mostly display-paced and is
not a GPU microbenchmark or handheld certification. The field held 1,660
source-linked/authored fixtures in 2,644 pages (~6.88 MiB combined, including
five elevated pages); the isolated worker bake took 1.18 s. The camera's
7×7 sample averaged +0.021 at 131 m, +0.010 at 177 m, +0.008 at 264 m,
and +0.005 at 367 m, with the physical spotlights off in both frames.

Run `res://tools/verify_rochester_pavement_lifetime.tscn` headlessly for a
deterministic teardown test. It deliberately holds a live worker, removes the
outgoing world, then verifies cancellation/reaping and prevents the outgoing
shader owner from clearing a replacement atlas. A separate case removes a
world while it is still sampling grade on the main thread. The production
loading test covers the actual VR round trip and return to title.

Municipal network expansion: the previous fixed cap rejected 10,149 pages
outright. The adaptive build admitted 6,917 fixture inputs and 10,329
populated pages (including four elevated pages). The 20-sample tier uses
20,399,596 bytes for both textures, below the unchanged 21 MiB cap. In a
matched Xena Forward+ 1080p test, both states submitted 438 draw calls; the
lit pavement gained +0.063 at 177 m, +0.050 at 264 m, +0.033 at 367 m and
+0.009 at 455 m, with all three real spotlights disabled. Daylight returned
to zero. This is a matched street capture, not a sustained-drive frame test.
