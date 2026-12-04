# Rochester Overworld Art Direction

**Target:** early-2010s open-world street readability. Use richer near-camera silhouettes, physically sized facade details, and occupied street edges. Keep the VR games and minigames on their existing visual tracks.

| Layer | Production approach | Limit |
| --- | --- | --- |
| Terrain | Use denser 4 m cells only around downtown and Park Avenue. Match both height and the shading field where 4/8/16 m grids meet. Use the same shading and world-space ground material at rear curb joins. | This improves the mesh and ground finish, not the resolution of the underlying survey. Bridge vertical alignment and the separate incomplete Oxford curb return are still open. |
| Street-front buildings | Keep road/sidewalk exclusion and collision hulls. Render distinct brick, stone or siding runs; sized windows and doors; trim and believable roof silhouettes. Orient lots to a street where possible. | Illustrative infill, not real parcel/survey reconstruction or enterable interiors. |
| Background fabric | Consolidated opaque mesh per visible tile. Simple residential gables, commercial parapets and office roof stacks; antialiased world-scale glazing and material treatment. Keep existing road clearance and collision boxes. | Near-detail parts stay in authored lots. Reassess the entire filled rectangle before expanding density. |
| Foliage and street objects | Use deterministic scatter, distance tiers and instance batches. Reserve sidewalk, carriageway and occupied-building space. Prefer CC0 high-detail sources up close and small silhouettes at distance. | Planted forms are approximations of regional landscaping, not a tagged plant/utility survey. |
| Lighting | Keep the budgeted streetlamp rig and unaffected user video preferences. Test actual sun/shadow and moon views around the horizon. | Raster screenshots demonstrate appearance at the shown settings, not frame rate on other devices or a calibrated astronomy simulation. |

## Verification

- Launch from **Enter the Overworld** on a disposable profile. Check West Main at street level, travel to Park/Oxford, then re-enter a previously streamed cell. Use the same camera and renderer for comparisons.
- The native renderer audit supports `FQ_ART_SHADOWS=0|1|2` and `FQ_ART_MSAA=2` for that isolated run. Leave those unset when checking the default settings. These do not extend the settings page or modify a player's save.
- Keep geometry, physics, and light tests separate from render timings. Record p95/p99, worst frame interval, submitted primitives/draws, and unready tile frames from the moving-camera trace. The sample is not a live driving FPS guarantee.
- On another substantial quality pass, prioritize designed roadway grades and better block frontage before adding global triangle counts.

[Godot visibility ranges](https://docs.godotengine.org/en/stable/tutorials/3d/visibility_ranges.html) · [Godot GPU instancing](https://docs.godotengine.org/en/stable/classes/class_multimesh.html) · [Godot 3D antialiasing](https://docs.godotengine.org/en/stable/tutorials/3d/3d_antialiasing.html)

## Driving follow-up

Staged terrain rows, road sections, walk segments and collision publication across frames for already-warm maps. Initial spawn and developer teleport still build their safety ring before reveal. Source data and collision geometry do not change because of the timing split. Tree detail now uses eight baked viewpoints from attributed CC0 leaf and needle sources. Distant and midrange trees use the same palette and silhouette; these are scenic impostors, not full 3D crowns for close walking inspection. Shrubs remain geometry within a near distance budget.

A native Xena Compatibility screen test used the same 684 m path and 1920×1080 viewport. No center tile was unready during the moving samples. These are observed present intervals, including CPU and compositor contention, not controlled GPU time or mobile guarantees.

| Test | Median | p95 | p99 | Worst |
| --- | ---: | ---: | ---: | ---: |
| First richer-art pass, synchronous 55 mph | 16.72 ms | 20.48 ms | 121.78 ms | 313.39 ms |
| Paced geometry, 55 mph | 17.03 ms | 27.78 ms | 33.38 ms | 38.36 ms |
| Paced geometry and directional trees, 110 mph | 17.46 ms | 33.18 ms | 37.24 ms | 47.73 ms |

Later grades must be judged independently of these timing samples. `tools/audit_rochester_grade_hotspots.tscn` samples named imported links in 2 m steps against the effective height provider and ranks remaining corridors. It is a diagnostic for apparent slopes and source IDs; it is neither a measured road survey nor a mandate to flatten genuine hills. Check same-grade port ties and below-deck obstruction before extending any fitted grade.
