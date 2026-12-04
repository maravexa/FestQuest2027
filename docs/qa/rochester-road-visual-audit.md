# Inspect Rochester roads as the player sees them

Launch from a built/imported project on Linux. Captures use the real entry menu, character creation, shell, tile streamer, HUD, lighting and video settings. The camera is fixed for comparison; the test never reads a personal save, uses the existing desktop display or drives the character with simulated input. Requires KWin's virtual backend; headless/dummy screenshots are not replacements.

    FQ_AUDIT_GODOT=/path/to/godot tools/capture_rochester_road_audit.sh
    python3 tools/compare_rochester_road_audit.py /tmp/BEFORE /tmp/AFTER /tmp/roads.jpg

Each invocation prints a fresh, private artifact directory (PNG frames, logs and result.json). Optional: set FQ_ROAD_AUDIT_VIEWS to comma-delimited exact anchor names and FQ_ROAD_AUDIT_SKIP_DRIVE=1. The sheet tool's --views option uses space-delimited names. No CI jobs, network downloads or production profile changes.

**Read the image first.** Walk down West Main and cross Fitzhugh: check aligned joints, material grain, the point where traffic paint yields to the zebra, and the grass-side edge. Park/Oxford provides a separate residential example; compare the five approaches, sidewalk turning radii and lane mouths. Examine Plymouth's ramp and I-490 at a grazing angle; stand underneath the I-490/S-590 stack to catch light leaking through a torn deck. Check the night street approach *and* the close pool. A lit window/lamp lens is not evidence that pavement receives lighting. These fixed cameras do not certify every road, building, district or junction.

**Measure scale separately.** Each settled camera gets 120 present intervals plus renderer draw calls and primitive counts. A separate 684 m, 55 mph scripted camera/player anchor follows actual route linework over four streaming centers; this probes loading, not steering, suspension, alignment with traffic, or device playability. P50/P95/P99/max are wall time between presents on the private compositor, not GPU timings, interactive FPS or Android results. VSync, game setup, background work and shared GPU scheduling influence results. Inspect queue, cell readiness and worst recorded frames; high-detail close geometry that is batched may increase triangles without meaningfully increasing draw calls. Repeat a trace with no concurrent GPU jobs before attributing a stall.

**Practical acceptance gates.** Zero visible through-deck sky slits, misaligned slab grids, or ready-center misses on this route. For 60 Hz the nominal frame budget is 16.7 ms, not a claim the current build hits it. Investigate any repeated >33 ms frame, especially while loading tiles; a frame over 50 ms is worth tracing even when P95 looks flat. Compare each neighborhood against its own baseline. One short run cannot establish a regression distribution or a device guarantee. Artwork and performance remain independent acceptance gates.

**Engine references.**
- [Godot: optimizing 3D performance](https://docs.godotengine.org/en/stable/tutorials/performance/optimizing_3d_performance.html). Bound visible geometry spatially and choose LOD where it changes cost, not simply because a mesh is detailed.
- [Godot: MultiMesh](https://docs.godotengine.org/en/stable/tutorials/performance/using_multimesh.html). Instance repeated props by spatial cell: a single citywide batch cannot cull its individual lamp poles.
- [Godot: mesh LOD](https://docs.godotengine.org/en/stable/tutorials/3d/mesh_lod.html). Automatic LOD on asset import is not guaranteed for runtime-generated ArrayMesh ribbons. Verify the actual topology, draw calls and rendered silhouette before adopting manual LOD.

## Dusk and night sky regression

    FQ_AUDIT_GODOT=/path/to/godot tools/capture_rochester_road_audit.sh --celestials

Inspect the before/after-horizon rooftop pair: the Sun should illuminate from above and stop casting geometry shadows after it crosses the horizon while the twilight sky remains. The second post-sunset frame hides the directional light and should show the same illumination. The test checks dawn/dusk boundary values, Off/Low/High shadow settings while paused, restoration of the legacy shader, and real 1920×1080 sunset and moon views (normal 62° and zoomed 18° cameras). It does not test weather masking, actual lunar phases, or the phone renderer.
