# I‑490 noise barriers between exits 19 and 16

The [NYSDOT Noise Barriers inventory](https://gis.dot.ny.gov/hostingny/rest/services/Asset/NoiseBarriers/MapServer/0/query?objectIds=476,484&outFields=*&outSR=26918&returnGeometry=true&f=pjson)
maps two records through this corridor: 490I43E14 and 490I43W14A. Five runs
intersect the re-created stretch (2,606.878 m of source chainage, 12 tiles).
NYSDOT does not place a barrier from these two records immediately at Exit
16. The published geometry provides XY, not elevations, wall height,
materials or hardware; the 4 m textured concrete panels are a game model.

The source bake uses the existing EPSG:26918 Rochester world origin and
same 256 m tile grid. Original vertex locations and identities remain in
the data. At Allmeroth, Pembroke, Laburnam and the edges of the Culver ramps,
tapered fits shift the model no more than 3.6 m from the source line
over roughly 205 m of the corridor. The renderer checks each tile's actual
road mesh, including junction triangles. If later edits make that clearance stale,
the conflicting model span is omitted and reported as `screened_m` rather
than blocking a lane. Model bases follow both sides of the same
streamed terrain triangles and sink to hide exposed foundations. Tile
joins share the tangent and station; only actual run ends get a cap.
One textured mesh and one colliding concave batch per affected tile
reuse the existing bridge concrete finish and highway profile geometry.

## Rebuild and verify

Use `python3 -B tools/bake_rochester_noise_walls.py --fetch --check`
to validate the current upstream snapshot. Recording a newer source requires
reviewing changed alignments, then regenerating without `--check`. A cached
original query response can be replayed using `--source`. Re-run
`python3 -B -m unittest discover -s tools -p 'test_rochester_noise_walls.py'`
to check clip, ownership, ports, and source coverage independent of Godot.

The isolated `res://tools/verify_rochester_noise_walls.tscn` starts the real
Overworld menu and assembles all 12 affected production tiles. It checks
mounted length, unresolved pavement intersections, endcaps, triangle budget
and physics ray hits against the wall faces. To record actual in-game road and
aerial views, use the pinned Godot and the private capture runner with
`tools/capture_rochester_road_audit.sh --noise-walls`.
