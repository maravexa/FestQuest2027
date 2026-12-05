# Rochester terrain provider micro-trial

This is deliberately not a full-game performance comparison. The reference path
for the production benchmark remains native Godot. Neither side of this isolated
trial includes road seating, terrain/player collision, authored assets, shadows,
traffic or asynchronous cell residency. Do not compare its setup wall times to
the production startup or infer a Deck result.

On Xena, Godot 4.7.2 loaded both implementations from the same 65,536 measured
2 m Park/Oxford samples (152.400–158.175 m NAVD88) from the bounded USGS refinement.
The extension returned all sampled interior lattice points with no float32
height difference. The native side constructed its mesh from the same bytes.
This validates a portable visual input and Linux loading, not integrated
collision, streaming, or renderer performance.

To reproduce in a **disposable** project (not the game checkout):

1. Export the one input with `python3 tools/export_rochester_provider_patch.py /path/to/test/ground.f32`.
2. Use an empty Godot 4.7.2 project. Copy in `tools/probe_rochester_terrain_provider.gd`.
   For the comparison only, copy the Linux libraries and extension manifest from
   the [official Terrain3D release](https://github.com/TokisanGames/Terrain3D/releases/tag/v1.1.0-stable).
   The tested archive's SHA-256 is
   `51b78bc758f5759cbc8eaaab14e5cf4e8661717e265fdd760f5abf945f15b243`.
   Let the project discover the extension once; no editor plugin is required.
3. Run the probe with the same Godot binary and `--headless --path /path/to/test --script res://probe_rochester_terrain_provider.gd`,
   once with `FQ_GROUND_PROVIDER=native` and once with `FQ_GROUND_PROVIDER=clipmap`.
   A native window saves a screenshot in that project's disposable user data.
   Keep the geometry data and camera constant.

The 1.1 terrain plugin is not shipped in Fest Quest and its format is not a mod
format. Its [documented residency limitation](https://terrain3d.readthedocs.io/en/1.1/docs/performance.html#terrain-regions)
still requires a separate runtime streaming comparison before choosing it.
