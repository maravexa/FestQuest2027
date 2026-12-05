# Rochester regional public-road coverage

Rochester's original municipal road selection stopped around city limits,
while the footprint-backed building layer populated the entire playable
Rochester rectangle. This was a source coverage gap: changing map zoom,
streaming distance, or building LOD cannot recover roads that were never
imported.

The regional supplement uses [NYS Streets layer 5](https://nysgeohub.ny.gov/arcgis/rest/services/Transportation/NYS_Streets/MapServer/5)
in EPSG:26918 and the existing 1:1 metre projection and 256 m tile grid. It
does not extend the terrain. It imports only missing portions of accepted
public source IDs; the original base, waterfront, municipal, airport,
DeWitt, and Commodore packs remain authoritative in their existing footprints.
Landmark exclusions (such as retired Platt Street geometry) remain intact.
The normal road builder, paint and routing paths receive the supplement.
Grounded curb and roadway faces use the normal geometry pipeline; the fitted
vertical profiles and terrain-clearance caps are baked, not procedural
grading work added to every player load.

| Inventory | Count |
| --- | ---: |
| Source features checked | 23,084 |
| Eligible public IDs in the playable terrain | 21,074 |
| New or extended source IDs | 6,765 |
| New clipped road fragments | 29,777 |
| Added public-road centreline | 1,073.03 km |
| Additional at-grade spans with conditioned elevations | 22,951 |
| Building tiles without a public road in that same tile, before → after | 1,709 → 193 |

The same-tile check is a screening metric, not an access-to-building test.
A remaining tile may be served from a neighboring tile or from private
access that was intentionally not imported. The offline inventory checks
all accepted source geometry within the playable bounds, allowing known
landmark exclusions and sub-6cm quantization residuals. It is not field
certification of lanes, speeds, turn restrictions, traffic controls,
sidewalks, access to every property, or off-map coverage.

## Rebuild and check

1. Use `python3 -B tools/bake_rochester_regional_roads.py --cache /path/to/source.json.gz --refresh`
   to snapshot and verify the official object inventory and build the
   deterministic supplement. Use `--check` without `--refresh` to replay a
   saved source snapshot without changing game data.
2. Run `python3 -B tools/bake_rochester_network_alignment.py --regional`
   to rebuild only new at-grade profiles. Then run
   `tools/bake_rochester_pavement_envelope.sh` with the pinned Godot.
   Regenerate all three cooked ground packs using the
   [cooked ground recipe](rochester-cooked-chunks.md).
3. Run `python3 -B -m unittest discover -s tools -p 'test_rochester_regional_roads.py'`.
   With a fresh disk-backed `FQ_CONTRACT_USER_ROOT` and matching XDG directories,
   run `res://tools/verify_rochester_regional_roads.tscn` on the pinned Godot.
   The contract checks legal GPS connections, topmost pavement, streamed
   seams and the real sedan input path through two formerly incomplete
   areas, plus an unchanged city street.
4. In Dev Tools, open the map with **M** and choose **Orchard Creek Circle**
   or **Southland Drive** in **Playtest Locations**. The former is in the
   northwestern suburbs and the latter is a southern connector. Neither
   location is a substitute for a citywide visual or engineering survey.
