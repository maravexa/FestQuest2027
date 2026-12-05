# Ordinary Rochester road edge cook

A turn on an ordinary street can contain several 20 cm source chords. Several metres of pavement on each side of those chords means a tiny change in heading can drive an inside bank backwards. A triangle can fold into the previous strip while its center still advances. Rotating the section enough to fix the triangle does not necessarily make a smooth kerb: preserving the exaggerated miter distances makes a comb-shaped footprint even after all triangles face the right way.

The geometry compiler starts from actual Godot cross-sections, never approximate screen-space polygons. Short dense runs are discovered across the full region, even if they do not appear in the winding failures. On a reciprocal two-leg chain, a distance-windowed curve fits the nominal physical half-width, tapering to exact unedited ports. The separate small-fragment solve constrains the *same* center and yaw for both owners of a shared seam. The accepted sparse resource retains each original station as a binding fixture. No runtime optimizer or Python dependency; the shared section sampler supplies identical positions for native rendering and collision. Authored fork/reference-line profiles, civic junction mouths and grade-separated crossings do not participate.

### Reproduce

Use Python 3 with NumPy and the project-pinned Godot. Use a fresh private XDG_DATA_HOME for headless tools; they need the project autoloads but not a player save. From project root:

```bash
export GODOT=/path/to/pinned/godot
export QA_DIR="$(mktemp -d)"
export XDG_DATA_HOME="$QA_DIR/data"
"$GODOT" --headless --path . res://tools/audit_rochester_road_edges.tscn -- "$QA_DIR/raw.json" --uncorrected-ordinary
"$GODOT" --headless --path . --script res://tools/export_rochester_short_edge_source.gd -- "$QA_DIR/raw.json" "$QA_DIR/sections.json"
OPENBLAS_NUM_THREADS=1 python3 tools/cook_rochester_short_edge_fit.py "$QA_DIR/sections.json" "$QA_DIR/proposed.json.gz"
cmp "$QA_DIR/proposed.json.gz" ff27/data/rochester/rochester-ordinary-edge-fit.json.gz
"$GODOT" --headless --path . res://tools/verify_rochester_short_edge_fit.tscn
"$GODOT" --headless --path . res://tools/audit_rochester_road_edges.tscn -- "$QA_DIR/actual.json" --require-clean
```

For changed GIS, compare the emitted grades, widths, seam distances and stability of centers rather than expecting the old byte hash. If the result changes, re-cook the terrain/pavement before visual approval. Reject a release if the loader reports a stale source or baseline, an authored mouth moved, the city winding count increases, width steps appeared, or either inside bank reverses. The cache rejects an entire stale/mismatched resource rather than applying half of a seam.

The two strongest observed quantization cases are Grand Teton Street (XZ -2725,-6950) and Affinity Lane (-5147,-9841). Compare their rendered banks in both overhead and oblique views, with terrain seated against the new pavement. The generic angle check screens dense-digitization runs, not deliberately sharp junctions throughout the city. This cook neither certifies real-world road design nor determines authoritative freeway lanes.

To visit either measured curve, enable Dev Tools, open the map (M), and choose **Grand Teton · Road Curve** or **Affinity Lane · Road Curve** from Playtest, then fast travel. Both selections land on the named roadway and can be verified with `tools/verify_rochester_cooked_bench_pins.tscn -- --ordinary-curves`.
