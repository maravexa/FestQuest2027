# Rochester municipal road coverage

## Why so many streets were missing

The first importer requested all streets inside a 4.6 × 3.6 km downtown box.
Outside it, the original pack mostly kept shielded routes and ramp-class
features. The later waterfront bake added local roads in a corridor, not the
rest of Rochester. Raising rendering distance cannot draw a street that was
never in the network. Small streets fading at low map zoom is a separate
presentation choice.

## What ships

At ordinary Rochester startup, before building the terrain cuts, transit graph,
intersections, building-clearance checks, map and bicycle/signal caches, merge a
third offline layer into the two established data packs. Its manifest pins both
parents by SHA-256. Keep the original rows, original ordering within each tile,
road IDs, direction and grade endpoints; add missing **pieces**, not a repeated
copy of every feature sharing an ID. Previously authored document IDs still
resolve against the original base. A missing/corrupt or incompatible city pack
now stops loading with a diagnostic rather than silently dropping the city. A GPS
graph that does not build is an error, not a playable scene with broken routing.

| Source/control (5 Dec 2026) | Result |
| --- | ---: |
| NYS features in the city envelope (including suburbs outside the polygon) | 19,049 |
| Municipal address-side or intersects a component of the official city polygon | 10,083 |
| Active public motor-road source IDs in the release scope | 9,553 |
| Fully represented in the two original packs | 6,374 |
| Entirely missing before this change | 3,145 |
| Partly missing before this change | 34 |
| Added source carriageway length | 409.58 km |
| New tile fragments / affected 256 m tiles | 8,256 / 755 |
| Source fragment checks >6 cm across all selected streets | 24,941 |
| Source IDs with an uncovered fragment >6 cm after overlay | 0 |

Source: [NYS Streets, statewide street centerlines, layer 5](https://nysgeohub.ny.gov/arcgis/rest/services/Transportation/NYS_Streets/MapServer/5);
municipal limit: [City of Rochester municipal boundary](https://maps.cityofrochester.gov/server/rest/services/Hosted/City_Boundary/FeatureServer/0),
SWIS 261400, all three returned features and their holes. Requested projected
metres in EPSG:26918. Page inventory starts from all object IDs; every fetched
page is checked for IDs and truncation. Full published attributes, not street-name
heuristics, select active/public motor classes. Keep whole qualifying road objects
up to their natural end junction, including short border continuations. Length is
map centerline, counting parallel carriageways separately; it is not an official
mileage statistic or navigation dataset for real driving.

The 530 exclusions are explicitly counted in
`ff27/data/rochester/rochester-municipal-inventory.json`: private/parking/off-road
jurisdictions, pedestrian paths, driveways, gated streets, unclassified other
thoroughfares and planned features. These are not converted into new public car
routes. The four Platt Street IDs for the pedestrian Pont de Rennes are NYS class
A71 and do not count as missing motor streets. The overlay does not delete
unrelated old assets, certify all suburbs, survey lane widths or infer real
traffic signals at every crossing. Query speed is not a posted speed limit.
New streets carry functional class, jurisdiction, source-aware paint policy and
direction. Streetscape widths/paint/sidewalks where not surveyed are game
profiles.

At-grade conditioning now considers all three road layers before creating
corridors, preserving surveyed/raised-road exclusions and junction collars. The
offline product contains 27,541 conditioned spans over 1,243.63 km in the
whole playable network; 5,762 of those spans have source IDs newly completed
or added in this pass. Bridges have their own engineering-profile pipeline.

## Release proof

- `python3 tools/test_rochester_municipal_network.py`: municipality/hole/crossing
  selection, partial-ID and reversed segment subtraction, private/planned/nonmotor
  exclusion, frozen-parent hashes, fragment tile ownership, and eight independently
  discovered formerly absent IDs including the one-way Campbell Street.
- `python3 tools/bake_rochester_municipal_network.py --check`: refetch from the
  two government endpoints and compare the generated pack and JSON report byte
  for byte without writing. A later source change requires review, not a silent
  replacement. `--cache <boundary.json> <envelope-features.json.gz>` accepts a
  previously completed fetch. `python3 tools/bake_rochester_network_alignment.py --check`
  checks the grade bake against all three frozen parents.
- On Xena, the normal game menu loaded, GPS accepted 45,924 effective segments,
  the 8 eastern/western/northern official IDs routed, and all 72 roadway collider
  checks passed. The actual sedan drove west on Campbell for 335 m through 3 tiles
  and on Parsells for 340 m through 2. A physical drive on two streets is not a
  claim to have playtested 9,553 streets individually.
- Two native Godot 4.7.2 Forward+ 1920×1080 RX 6700 XT shots, top-down and
  oblique, confirmed the previously missing Parsells network, surfaces, junctions
  and sidewalk/building separation. Repeat with
  `FQ_ROAD_AUDIT_AERIAL_POINT='3294.11,-1330.50' FQ_AUDIT_RENDERER=forward_plus FQ_AUDIT_GODOT=/path/to/godot tools/capture_rochester_road_audit.sh --aerial`.
  This isolated capture is geometry proof, not a benchmark of a saved high-quality
  profile, traffic density, or all-day conditions.
- Bicycle layout cache rebuilt on the final network: 125 layouts, 30 tiles.
  Production-vs-replay geometry matched with all 30 tiles cached and none rebuilt;
  stale and edited geometry exercised the rejection/rebuild path.
- Fresh government re-fetch and three-pack alignment check reproduced the release artifacts. Signal layout reference/replay matched across all 32 existing validated signal sites; this is not a claim that every signal in Rochester has been surveyed.
