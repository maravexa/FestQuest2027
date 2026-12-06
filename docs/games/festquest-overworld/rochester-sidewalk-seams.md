# Rochester sidewalk continuity

This checks the generated sidewalk network, not official sidewalk inventory.
Sidewalk admission stays with the existing road-surface kit. Do not infer
pedestrian access or bridge continuity from nearby XY geometry.

## Citywide gate

Run the native Godot `tools/audit_rochester_sidewalk_seams.tscn` with an isolated
profile and a JSON output filename after `--`. The fixed generator is enabled
by default. It invokes the production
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

The real-menu fixture probes the State Street join and Thurston Road tile
boundary. It confirmed 48 near-seam rays on continuous sidewalk and another
39 on the walk farther into the approaches. Nine wider approach probes are
outside the intentional narrowing, and repeated rays excluding the other
surfaces confirmed no buried sidewalk at those points. This still does not
certify every intersection or resolve the remaining offset-shape flags.

## Separate check: sidewalks overlapping live travel lanes

At State Street/Allen, the successful continuity test and a raised sidewalk
across asphalt coexist. At five screenshot-matched wheel probes, the
sidewalk is 6.6–11.9 cm above the road. The same collider stacks and
positions occur with the old ribbon script from `e31eb813` and with the
enabled citywide seam fix. Therefore the obstruction is real, but not
caused by enabling that fix. A seam-only check cannot establish lane
clearance.

`tools/verify_rochester_footway_pavement.tscn` launches from the main menu
and checks the State Street tile's exact generated road and sidewalk meshes.
On a QA-only copy, it fits both the sidewalk and curb to the compiled
asphalt triangles. Five formerly obstructed probes hit the road first; four
legitimate adjacent positions still hit the sidewalk. The first rendered
comparison confirms the concrete is gone from the lane but leaves nearby
grass from separate grade aprons. Clipping the 105 overlapping apron faces
eliminates the visible grass needles at this hotspot in a second test.
Retain coordinated curb and sidewalk geometry, not a larger generic outline.
Captures use
`tools/capture_rochester_road_audit.sh --footway-pavement`.

The operation is constrained by the two fitted surface planes, not their
XY overlap alone. Unit checks cover same-grade partial overlap, overhead
and lower walk preservation, exact shared edges, partial grades, and
splitting an unprotected pedestrian route at the road. It is not a
substitute for reconnecting a sidewalk around a junction or generating a
real crosswalk. Do not enable the candidate by default without path, curb
ramp, bank, adjacent-tile, boundary, and frame-budget checks. The initial
generic clipper took about 145 ms for that tile, too expensive to leave
as synchronous per-tile work without further optimization.

`tools/audit_rochester_footway_pavement.tscn -- OUTPUT.json [tile...]` reports
exact same-level footprint conflict area using shipped roadway and
footway geometry. It includes compiled junction patches but not every
runtime parking apron or custom ramp. The full compiler census visited
4,440 tiles, with sidewalks on 3,245. It flagged overlap on 230, with 112
tiles at 10 m² or more. This is a prioritized inspection list, not a count
of physically blocked roads or certified pedestrian gaps. The optimized
read-only scan's median tile clip took 21.9 ms and p95 took 55.4 ms; do
not put it straight into the synchronous streaming path. First classify
large conflicts as duplicate/parallel roads, corner overlap, or actual
vehicle obstruction, and batch the correction off the frame path.

The default generator now shares an offset axis across isolated sub-0.85 m
source chords and their two through neighbors. Compare with the previous
default using the seam audit's `--without-short-axis` option. Only same-grade, exact welded edges with no crossing/setback
ownership qualify. It preserves the native pavement and derives both
sidewalk platforms from the physical curb direction. Connected clusters
of short bends (for example Atkinson Court) still need a common curved
boundary; imposing one tiny chord's frame across a cluster is unsafe.

There are 870 remaining seam audit flags (909 before this change, 39
additional repairs without new or worsened flags, and 19 additional
fully welded tile-boundary joins). At Abbottsford Drive the same probe
grid before/after hit 40/54 vs 54/54 on the real sidewalk and remained
27/27 on the road. Both owning tiles must be ready for the live test.
The renderer and the real-menu collider agree. In all 186 edited tiles
(282 source rows), an exact asphalt comparison detected no added
sidewalk footprint overlap. It found only thin bevel contact changes:
maximum 0.00277 m² per tile (0.0711 m² total); the Abbottsford
road probes remained clear. State/Allen's separate pre-existing overlap is not fixed
by the short-chord change.
