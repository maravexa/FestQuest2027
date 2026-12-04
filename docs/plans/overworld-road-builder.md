# Overworld Road Builder and Finger Lakes Expansion

**Status:** phased work. The playable Rochester build remains the regression baseline
until each replacement corridor passes local drive checks. The existing mini-games and
VR maps are outside this migration. See [the Rochester slice](../games/festquest-overworld/rochester-driving-slice.md).

## 1. Scale and Road Graph

* The existing GIS coordinates are in meters. The prototype sedan is about 1.78 m
  wide and 4.18 m long; the nominal player capsule is 1.8 m tall. Take a known-size
  third-person capture (lane, curb, door and vehicle) before resizing actors. The
  prototype uses a 10.2 m ribbon and one center marking per Interstate carriageway;
  it visually reads as two lanes regardless of the real configuration. Compare
  two valid lane profiles and a fixed-camera pass before changing handling or FOV.
* Use a versioned, map-scoped graph with stable IDs for nodes, edges, profiles and
  surface polygons. An edge carries its editable curve, direction, elevation
  mode/profile, lane arrangement, and nullable posted limit plus provenance.
  Separate raw imports from explicit authored overlays. Stamp the base hash and
  bake version; a conflicting import must not silently relocate authored edits.
* Ship presets for dirt, gravel, unpainted pavement, painted local streets,
  collectors, highways, and exit ramps. Override material, lane counts **by
  direction**, lane/shoulder widths, curb, center/edge paint, and signs/light policy.
  A separated highway comprises two one-way carriageways; do not apply the whole
  highway lane count to both. Keep world units in meters and player-facing speed
  in mph. Start at 3.5–3.66 m for authored highway lanes, then verify by segment.
* The HUD uses measured horizontal velocity. Use the [NYSDOT posted-limit layer](https://gis.dot.ny.gov/hostingny/rest/services/Roadways/RoadwayDataViewer/MapServer/2)
  for validation, not the NYS Streets average travel-speed field. Only use known
  verified or explicitly game-authored values, and keep ambiguous matches unknown.
  Resolve the road and its limit from one grade-aware query. No enforcement or fines.

## 2. Junctions, Driving Surfaces and the Editor

* Bake road geometry and longitudinal paint distances before clipping into 256 m
  cells. At a shared same-grade node, trim incident strips once, join their approach
  corners into a single top patch, and blend grade to its perimeter. Make the
  crossing visually continuous without stacked asphalt. Leave distinct elevation
  groups unconnected; road underside/fascia is render-only and must not snag cars.
* Test straight joins, bends, T and 4-way junctions, acute forks, lane changes,
  taper/gore for an exit, an overpass, and a junction straddling a tile seam. Reject
  invalid, crossing or collapsed outlines. Verify that top colliders match the
  shared edge, stripe phase carries across cells, ramps stay connected, and both
  vehicles can drive straight/turn without falling through. Prove on one local
  street plus the I-490/I-590 interchange before replacing more roads.
* Add a **Roads** tool to existing Dev Build Mode and reuse Map Maker's viewport
  conventions. Draw/move/snap curves, split/join segments, edit width/lanes/paint,
  and preview grade/sculpt changes. Crossing detection can suggest a node, but
  auto-connect only after the designer confirms same grade. Regenerate dirty
  tiles/neighbor seams on edit; reuse undo (including terrain conditioning).
  Rochester has no legacy TerrainGenerator. Use an active-map capability for the
  road graph and sparse sculpt deltas rather than copying full height snapshots.
  Promote a tested collision bake at a physics boundary and avoid swapping it
  under an occupied vehicle.
* Parking lots are grade-aware polygons with snapped driveway entrances, adjustable
  edges and optional painted stalls/aisles. They are not very wide roads;
  first prove one surface and one connection, with no curb blocking the driveway.
* Use an explicit **Save to Core** for the data resource, gated to the development
  editor. Validate before writing, and keep runtime saves and VR progress separate.
  An invalid edit keeps the previous valid bake playable. Required round-trip:
  import/create a new map, author a road plus lot, save, reload, edit, undo,
  then drive through on the reloaded map. Same inputs must bake identically.

## 3. Districts and the Regional Drive

* Keep the existing EPSG:26918 anchor (287550 E, 4781100 N), with world X east and
  −Z north. Extend one signed 256 m tile grid; do not scale the current map or grow
  a single monolithic texture/raster. Pre-bake terrain from [USGS 3DEP](https://www.usgs.gov/3d-elevation-program)
  with a common vertical datum and edge samples. Use native 1 m LiDAR selectively
  for cuts/gorges where it changes the appearance. Compare at fixed geometry budget
  first. Bare-earth terrain provides neither bridge decks nor map-perfect grading.
* Define the city/town or region as the broad **zone**, with bounded neighborhood
  **districts** nested inside; landmarks may be optional overlays. Do not use
  legal land-use zoning as a substitute for neighborhoods. Clip to parent bounds,
  resolve overlaps deterministically, fill uncovered city portions with named
  authored districts or a labeled remainder, and test every point of the city
  mask, including waterfront. Use stable IDs and modest boundary hysteresis so the
  HUD and map agree. [NYS civil boundaries](https://gis.ny.gov/civil-boundaries)
  and [Rochester neighborhood reference](https://maps.cityofrochester.gov/arcgis/rest/services/RPD/City_Neighborhoods/MapServer/0)
  are references; public service access is not a redistribution grant. Use sources
  with clear reuse rights or authored outlines before checking in new data.
* Import offline [CC0 NYS Streets](https://gis.ny.gov/streets-addresses) geometry
  corridor-first. Audit travel lanes and posted limits by signed route, direction
  and linear position against [NYSDOT RIS](https://www.dot.ny.gov/risviewer).
  For the first complete drive: downtown → I-490 → NY-96 → Victor → Farmington
  → NY-332 → Canandaigua; then US-20/NY-5 → NY-64 → Bristol Mountain parking.
  Verify the alternate Thruway route after this route works. The source envelope
  can cover about 44 × 57 km; this is not a commitment to fill every acre.
* Ship incremental corridor packs only after each passes two-way continuous drives,
  collision readiness at existing/new seams, grade-separated ramp checks, and
  save/reload at stops. Record active-cell peak, frame timing, package growth and
  farthest-drive behavior on Xena; mobile/handheld need their own measurement.

## 4. Signs and Night Lighting

* Generate station-based signs from graph semantics (posted limit/change, street
  name, highway/exit, stop/yield where authored) and fixtures from road class,
  junctions and lots. Keep spans out of junction no-placement areas and do not
  duplicate on shared cell edges. Share the speed field with the HUD. Place signs
  for approach direction and test them by driving; [FHWA MUTCD](https://mutcd.fhwa.dot.gov/)
  is a visual reference, not a compliance claim.
* Default: batch static pole/sign meshes by cell and material; keep emissive
  fixtures and a low-cost road-bound light-pool representation at medium/far
  distance. Night-only, distance-prioritized real downward spots in a fixed,
  reusable near pool. Budget overlap per mesh, not just total lights. Keep these
  shadowless at first and preserve budget for occupied headlights. Reuse day/night
  signals; avoid per-pole per-frame updates.
* Test grouped pools versus near spots on the same night drive. A single oversized
  light shared across arbitrarily neighboring poles can light the wrong bridge,
  sidewalks or buildings and blur distinct pools. If grouping, combine only on
  a contiguous same-grade span and validate where the light actually falls.
  Godot's [rendering architecture](https://docs.godotengine.org/en/4.7/engine_details/architecture/internal_rendering_architecture.html)
  and [light documentation](https://docs.godotengine.org/en/4.7/classes/class_light3d.html)
  explain why raising the Compatibility renderer's light limit or relying on light
  projectors is a poor default. Benchmark day/night p95/p99 frame times, draw calls,
  residency and active lights, plus sign readability and correctly lit road
  surfaces at representative speeds.
