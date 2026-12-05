# I-490 ramp and through-deck welds: Exits 19–16

The I-490 source graph puts ramp endpoints where their *routes* connect,
not where the paved merge or split starts. On the two sides of Goodman
and west of Monroe, different ramps also share short mainline fragments.
Drawing each GIS centerline as a separate crowned ribbon put ramp and
interstate pavement across the same drive lane. The overlapping triangle
tops were up to 0.52 m apart at Goodman, 0.57 m at Monroe and 0.58 m west
of the Clinton fork. Top-only collision prevented one underside failure
mode but did not make two competing road surfaces safe.

The shared motorway component now supports a corridor with multiple
physical mouths. It uses the original route IDs and grade-zero ports,
preserves the source route graph and directional lane metadata, and adds
a common transverse frame and crown shared by both edges at each mouth.
Before the mouth, the mainline and branch surfaces own complementary
intervals. After it, only the common through-deck carries that pavement.
On neighboring merge/exit pairs this avoids resetting the entire
carriageway to the narrow GIS node between the two. A grade change,
unrecognized extra leg, or moved port falls back rather than absorbing
a different bridge or mod road.

Source: [Spring 2023 NYS RGB orthophotos](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer)
(projected EPSG:26918) and [NYS Streets](https://nysgeohub.ny.gov/arcgis/rest/services/Transportation/NYS_Streets/MapServer/5).
The published control stations are aerial-based game design fits, not
surveyed real-world lane boundaries or as-built geometry. Directional
[NYSDOT Roadway Inventory](https://gis.dot.ny.gov/hostingny/rest/services/Roadways/RoadwayData/MapServer/0)
records now supply three-lane markings on the reconstructed Goodman–Monroe
through bands (12 ft eastbound and 12.3 ft westbound), and the verified
three- to four-lane transitions near Meigs and South Avenue (12–12.5 ft).
The seam code restores official markings only if the entire travel band
fits; it does not shrink the stated lane width to force an extra stripe.
Other legacy inventory records are left alone.

| Expected mouth | Mainline source leg | Ramp source leg |
| --- | --- | --- |
| Goodman westbound entrance, west side | 437635344 | 437635316 |
| Goodman eastbound exit, west side | 437635393 | 437635420 |
| Goodman eastbound entrance, east side | 442397104 | 442397105 |
| Monroe eastbound exit | 442397082 | 437635705 |
| Goodman westbound exit, east side | 442397089 | 515877814 |
| Monroe westbound entrance | 437635652 | 437635653 |
| SH-940T connection west of Exit 16 | 441656506 | 441656518 |
| South Avenue eastbound entrance | 437633645 | 441656497 |

## Verification

- Re-run `res://tools/verify_rochester_i490_corridor_forks.tscn` in headless
  pinned Godot with a private disk-backed profile. It consumes production
  road sections, compares welded inner/outer XYZ edges, checks the actual
  rendered/collidable triangle footprint for same-level overlap, and
  checks that the route IDs and the lane paint are still present.
- Independently clipped overlapping triangles in a wider corridor extract:
  about 2,499.01 m² before; below 0.00002 m² after, allowing floating-point
  roundoff. The unrelated two-deck crossings are not collapsed.
- Rebuild the production pavement-clearance envelope and source-hashed
  terrain cache after modifying either the new recipe or the component.
  Native bridge collision and driver recovery have separate fixtures;
  this fixture is not a claim that every I-490 design element was surveyed.

### Detecting sawtooth edges

The nominal pavement width and a centerline by themselves don't reveal a
fold. Run the native city scan against the same compiled sections used by the
game, using the pinned engine and a fresh, disk-backed test profile:

```sh
godot --headless --path . res://tools/audit_rochester_road_edges.tscn -- /tmp/road-edges.json
```

- **Inverted strip:** at least one of the four pavement triangles has reversed
  orientation in plan view with area above 0.0025 m². The report identifies
  the source row, tile, station and coordinates. Pass `--require-clean`
  after the JSON path to also fail on non-fork inversions.
- **Backward projection:** a side moves more than 2.5 cm backward along the
  station chord. A skewed strip can do this without a reversed triangle.
- **Width step:** a lateral edge moves more than 0.75 m over less than half
  a metre (and by more than 1.25 times the station spacing). Inspect these
  even when every triangle is upright. The two sides of an intentional split
  do *not* have to match each other: the check applies to each emitted strip
  independently, using its own side of the mouth.

The scan covers ordinary road ribbons and fork strips, not every mesh in a
junction or a whole final landscape. Use mounted and aerial inspection for
soil, lighting, curb and material artifacts. The approved South Avenue test
drives both vehicles; `verify_rochester_clinton_exit.tscn` also checks the
westbound Exit 16 remains driveable below the footbridge. Keep visual
evidence and these geometry/physics checks separate.
