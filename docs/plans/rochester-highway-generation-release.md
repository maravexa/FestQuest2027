# Rochester highway generation and release gate

The target is the **entire playable I-490**, both directions and every
represented ramp, merge, diverge and grade crossing, not a selected camera.
The existing published revision remains the default until its replacement
passes the complete gate. A location that fails becomes a machine-generated
work item with a reproduction, not a request for the player to find more defects.

## Compile a corridor before cutting it into tiles

1. Resolve the effective directional graph after municipal extensions and
   Core/mod overrides. Lock endpoints, true lane-change/gore stations,
   deck elevations, grade transitions and survey-confirmed control points.
   Preserve legal directed lane connections, not just centerline connectivity.
2. Fit a continuous, distance-based plan alignment to each carriageway,
   constrained by observed paved edges and those locks. Reject a fit that
   crosses another deck, goes outside the envelope, creates folds, or erodes
   a documented through lane. Use the existing horizontal chain fitter;
   extend its input from exact-port pilots to both complete carriageways
   and ramp chains. Capture ground grade independently of plan alignment.
3. Compile a lane graph along distance from each carriageway origin. Read
   lane count and widths from directional inventory and confirm actual
   merge geometry using registered imagery. Keep a through lane at its
   documented width; introduce/end ramp and auxiliary lanes explicitly.
   A taper consumes corridor distance across as many source rows as needed.
   The length of a GIS line or its last 14 cm before a tile boundary is
   never the taper length. Separate through lanes, shoulders, and gore.
4. Bake one shared indexed set of lane boundaries and station IDs.
   Pavement, lines, traffic, GPS, road colliders, bank keepouts and terrain
   seating consume it; tile cutting happens last and keeps boundary IDs.
   Use the existing road-section, fork, editor and terrain-bake pipeline.
   City geometry is a data source, not a second road format or a game-engine rewrite.

## Data and confidence

- [NYSDOT Roadway Inventory](https://gis.dot.ny.gov/hostingny/rest/services/Roadways/RoadwayData/MapServer/0)
  provides directional travel-lane counts and widths and traffic counts.
  Inspect field definitions and units against returned observations; mark
  unmatched or missing records rather than deriving widths from AADT.
  Counts/observed demand drive traffic, not geometry.
- [NYS orthophotography](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer)
  supplies pavement edges, lane markings and gore/taper witnesses. Keep
  source date, coordinate reference, direction, and resolution in reports.
  Where bridge shadows hide paint or vintages disagree, retain the last
  verified geometry and report the exception rather than averaging decks.
- [ASAM OpenDRIVE lane geometry](https://publications.pages.asam.net/standards/ASAM_OpenDRIVE/ASAM_OpenDRIVE_Specification/1.8.0/specification/11_lanes/11_06_lane_geometry.html)
  is a useful model for distance-based lane sections independent of the
  render grid. There is no need to change our file format to adopt it.

## Fail the candidate build, not the playtest

- Produce a coverage ledger for both directions, every ramp, each
  connection, and all known grade crossings. Report any unmatched source
  segment and distinguish imagery-confirmed, inventory-only, inferred and
  incompatible segments. No missing segment silently falls back in a
  supposedly complete release.
- Inspect **individual lane width over distance**, at adaptive samples and
  all semantic/tile boundaries, against the observed/inventory envelope.
  A through lane may not pinch to accommodate another lane; a real narrower
  lane requires a source-backed interval. Compare paint and physical lane
  boundaries; screen width derivatives so even positive-area, non-inverted
  pinches fail. Plot failing lane widths and station locations, not just
  overall pavement widths. Assert unchanged through-lane connectivity and
  exactly one owner of each lane opening/closure and merge mouth.
- Check folds, overlaps, holes, unwanted edge reversals, shoulder intrusion,
  collider continuity, and grade separation at all seam and gore stations.
  Fixtures for actual known failures: South/Clinton, Exits 19–16 (including
  Goodman, Monroe, Culver), Gates, and I-590. Commit no new exceptions that
  merely hide a failure.
- Rebuild all active terrain and pavement tiers. Run production Godot drives
  for both full directions, under/over crossings, and enter/exit paths at
  each interchange. Fail on blocked or missing collision, missing road tiles,
  lane-input/routing disagreement, or regressions relative to the previous
  validated pack. Keep both the compiled candidate and its test evidence on Xena.
- Generate a matched aerial and driver-height atlas, with real imagery and
  lane widths where available. Review it internally before promoting the
  new road pack; the player receives a ready build, a route to test if she
  wants it, and a short list of any unresolved, evidenced discrepancies.

The existing fixes and four verified cul-de-sacs are incremental improvements,
not certification of this corridor gate. Ordinary-street winding work proceeds
against the same compiled surface without weakening the highway checks.
