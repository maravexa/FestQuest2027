# Rochester sidewalk continuity

This checks the generated sidewalk network, not official sidewalk inventory.
Sidewalk admission stays with the existing road-surface kit. Do not infer
pedestrian access or bridge continuity from nearby XY geometry.

## Citywide gate

Run the native Godot `tools/audit_rochester_sidewalk_seams.tscn` with an isolated
profile and a JSON output filename after `--`. Add `--review-citywalk-seams`
inside the isolated fixture for the candidate; player defaults are unchanged. It invokes the production
ribbon emitter on every eligible tile along exact, same-level source ports.
It checks both curbs under the actual emitted taper and facing-road budget,
including border tiles and protected crossing exclusions. It intentionally
does not replay authored plazas, parking extenders, corner fans, or a vehicle
drive; those need native map fixtures. The audit-only collector has no
production caller. Compare revisions with
`tools/compare_rochester_sidewalk_audits.py BEFORE AFTER REPORT`.

| Godot headless census | Affinity fix alone | Shared taper and triangulation |
|---|---:|---:|
| Eligible road rows | 42,655 | 42,655 |
| Tiles with native sidewalk rows | 3,248 | 3,248 |
| Paired road joins examined | 30,951 | 30,951 |
| Joins flagged for sidewalk discontinuity/clearance | 990 | 909 |
| Both sidewalk sides join | 29,318 | 29,382 |
| Both sides join across a tile boundary | 6,473 | 6,481 |
| Rejected sidewalk slices | 353 | 350 |

81 flagged pairs pass the candidate mesh audit. No previously passing pair became flagged and no
still-flagged pair lost another side. This is not a claim that all 909 are
holes: about 359 have a protected opening on a short approach whose existing
junction layout leaves no sidewalk segment. Diagnostic classes overlap.
The remaining real offset rejections include short inner bends. Fail
closed rather than paving a road, median, bridge underpass, or crosswalk.

Two root causes were isolated. A fixed 1.3 m width recovery could leave a walk
narrow at an otherwise welded degree-two port because its source chord ended
first. Recover across the available length, with neither setback moving.
A second issue rejected simple concave strips merely because the preferred
triangulation was wrong. Try the other diagonal, leaving the curb footprint
unchanged. A strip whose edges actually cross still fails both diagonals.

Next: build a shared sidewalk boundary along the connected curb course before
tile ownership, preserving real junction/driveway/crosswalk boundaries.
On an inner curve, use a valid curb-to-outer-edge fillet or clip the ordered
outline against adjacent road/keepouts rather than just shortening an offset
independently on each tile. Give each genuine short intersection approach to
the existing corner planner; only reshape its protected opening against
the actual adjacent road mesh. Keep full-width sidewalks wherever supported.

The live default-map acceptance remains open. The first candidate run hit
87 of 96 rays cast at fixed offsets across State Street and the Thurston Road
tile seam. That test is intentionally separate from the mesh result: it can
catch parking/terrain/other layers that the offline census omits. Do not
treat fixed-offset misses as a proven hole or ignore them; resolve against
the actual walk cross-section and rendered scene before enabling the candidate.
