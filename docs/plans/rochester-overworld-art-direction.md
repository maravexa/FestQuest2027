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
