# Park Avenue / Oxford Art and Traffic Handoff Pilot

Use the existing map to fast travel to Park Avenue × Oxford Street
(local **2150.62, 392.96**). The real mapped planting near
**2167.80, 444.82** is an oak: walk closer to see the existing CC0 source
in full 3D, back away to see it become the less expensive mesh and card.
The coordinates are in local world metres, not geographic coordinates.
No profile changes or DEV graphics toggle is required.

## Bound the work

- Only this small Park-area rectangle promotes oak and pine. It uses the
  already shipped sources that produced their impostors. Four near
  assets or fewer enter at 38 m and remain until 48 m; five mid assets
  or fewer enter at 72 m and can remain until 82 m. There is still only
  one representation of each tree. Asset requests start before the near
  range and install at most one prototype per update. The existing
  scenery remains the fallback for an unavailable source. The greenery
  placer keeps clear of the whole enterable building footprint and its
  validated entry strips, not just the old solid building proxies.
- The existing low-resolution city floor sits 6 m below grade. The
  render-only Park patch adds 1,813 vertices to the existing far-ground
  material/batch and uses the same occupied-tile discard mask. At the
  boundary it blends back to the actual background interpolation.
  There are no new colliders, navigation patches, or changes to the
  surveyed road grade.
- Park ambient traffic uses a maximum of twelve missing-tile proxies
  between 155 and 520 m. Only a real at-grade actor whose world
  position agrees within 0.70 m with those far terrain triangles can
  use one, and only after the road albedo exists. It displays that
  model's existing far body silhouette and actual lamps, retaining ID,
  paint, heading, brake state, and world position. No near car, driver,
  or contact collider appears until its full tile is active.
  Raised roads, out-of-scope terrain and genuinely unsupported grades
  do not get proxy traffic. This is not citywide persistence or a
  longer traffic spawn range.

## Reproduce and interpret

Run `tools/verify_rochester_park_actor_lod.tscn` for synthetic cap,
resource, and identity gates. Set `FQ_PARK_LOD_PRODUCTION=1` to open the
real Overworld and inspect the mapped oak, sidewalk-side routes, and a
tagged car through a controlled one-frame tile publication change.
The existing broad `tools/verify_rochester_road_traffic.tscn` is a
separate compatibility gate.

The cap fixture submitted 27,544 high-tree and 4,483 mid-tree source
triangles at full capacity. It submitted 18,639 total proxy triangles
for twelve cars in its particular mixed-car case. Mesh materials and
shadow cost need native measurement; these are workload counts, not
FPS, GPU timings, or an assessment of sustained driving.

For a matched fixed-camera native comparison in a private compositor,
run `tools/capture_rochester_road_audit.sh --park-actors`. It captures
the card and actual near-mesh at the same camera and logs warm
presentations. It does not alter settings or substitute for the
staged 120-second driving benchmark.
