# Rochester: aerial-assisted city generation

Use GIS to say **what exists and what it means**, aerials to confirm **where
the visible edges are**, and the existing game generators to decide **how it
plays**. Don't use a vision model to redraw authoritative zoning, connect
across an overpass, infer tree trunks from their crowns, or turn every asphalt
patch into a parking lot.

## Implemented: offline evidence compiler

`tools/bake_rochester_citygen_evidence.py` joins bounded, local EPSG:26918
snapshots on the same metre origin as the game. It produces 0.5 m review masks
as scanline spans, source hashes, world-coordinate tree candidates and clipped
trail segments with stable upstream IDs, named zoning masks, overlap areas,
and an aerial review image. Polygons preserve holes (curbed medians or river
islands), distinct zoning categories are not merged at disputed edges, and an
input with the wrong CRS, duplicate IDs or a transfer-limit flag fails rather
than yielding partial geometry. The image is compared to vector evidence, not
baked as a texture. The report is explicitly review-only; it is not used
during game startup and is not an import approval.

This is not GIS coverage proof. ARCGIS polygons may include whole city blocks
and be oversize for a bounded query. Use one immutable download per layer and
revision, page with exact object-ID inventory, deduplicate features, and clip
locally for a city bake. Keep source release, bounds, CRS, hash, license and
confidence in the input manifest. Aerial source extents must match the vector
query extent exactly; aspect checking alone cannot establish registration.

### Sources and contracts

| Local name | Source used | Treatment |
|---|---|---|
| aerial.jpg / optional cir.jpg | [NYS ITS Spring 2023 RGB](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer), [date-matched CIR](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023_cir/MapServer), [public imagery use terms](https://data.ny.gov/Public-Safety/Statewide-Digital-Orthoimagery/amsv-rmfz) | RGB surfaces and approximate vegetation reflectance clues. The displayed CIR render is not calibrated NDVI. It cannot tell grass from canopy or locate trunks. |
| pavement.json / buildings.json | [Rochester basemap layers](https://maps.cityofrochester.gov/arcgis/rest/services/BaseMaps/ROC_Streets_BaseMap/MapServer/layers), 73 and 68 | Road/structure reference only; no access or deck height. Validate both coverage and vintages before citywide use. |
| parks.json / paths.json | Same basemap, 80 and 78; filter Type='Path' on 78 | Park boundary and mapped path footprint, not a path connectivity or legal access graph. |
| optional trail_lines.json | [Existing City trail layer](https://maps.cityofrochester.gov/server/rest/services/Planning/FLUP/MapServer/1), OBJECTID_12 / NAME / Trail_Name / Status | Clip existing segments, leave intersections with roads, buildings or water for grade/clearance review. Do not import a proposed planning line. [County trail inventory](https://maps.monroecounty.gov/server/rest/services/Hosted/County_Park_Trails_View/FeatureServer/0) is complementary, not the same schema. |
| water.json | Basemap layer 77 in pilots; [state hydrography](https://gis.ny.gov/hydrography) for missing scope and regional joins | Polygon is a water extent clue, not flow, stage, depth or a substitute for the existing water physics. Review overlap with actual bridge decks. |
| zoning.json | [City base zoning layer 2](https://maps.cityofrochester.gov/server/rest/services/App_PropertyInformation/ROC_Zoning/FeatureServer/2) | Use ZONE_LABEL. Verify preservation and overlays separately before changing procedural development. Zoning is neither current building use nor the player-facing district. |
| trees.json | [City tree inventory layer 0](https://maps.cityofrochester.gov/server/rest/services/Open_Data/Trees_Open_Data/MapServer/0) | Keep inventory points and flag overlap rather than falling through to an inferred placement. Use existing species fields and foliage LOD; only infer plant clusters from cleared evidence. |

City and county vector terms require their own review before release; the
state's aerial use terms don't grant rights to other sources. No rasters,
third-party vector snapshots or paid models are included in the repo.

### Pilot outcome

- **Park/Oxford:** 123 tree records inside the sample and 32 surface-proximity
  flags. The flags are review candidates, not wrong City trees; older data,
  verge width and a deliberately wide screen may produce legitimate flags.
  CIR/RGB found 3,804 m² of possible vegetated ground in parks after setbacks.
  This is neither canopy coverage nor a tree count.
- **High Falls/gorge:** two City path-footprint features, five City centerline
  records covering High Falls Terrace Park Paths and the Genesee Riverway Trail,
  and roughly 64,947 m² of mapped water. Keep trail geometry continuous through
  canopy where the source is continuous, but leave crossings unresolved until
  measured deck/shore profiles or connectors establish grade and access.
- **Spring Street:** one known parking seed with paved appearance and the
  effective road/building/path exclusions found 91.5% of the existing traced
  lot but overran the boundary (54.6% precision / 52.0% IoU). The proposed
  outline is *rejected* and existing driveable parking remains unchanged.
  This baseline specifically shows why one seed and a color threshold
  cannot be auto-promoted. The geometry-only review gate is ≥80% IoU and 90%
  precision against an independent trace; that still does not approve
  entrances, aisles, ownership, striping or grade.

### Next build stages

1. **City dataset, tiled once.** Bound by district/parcel spatial index rather
   than per-pixel API calls. Fuse the separately planned curb/median compiler
   with real parcels, footprint/height evidence, a land-cover mask and elevation.
   Keep lane/sidewalk, parking, shoreline and tree exclusions as shared inputs,
   not separately implemented heuristics or art. Promote source observations
   over inference; authored overrides keep priority with a diffable revision.
2. **Playtest vertical slices.** Add a Parks/Trail layer to the existing terrain
   and walking mesh paths, with a separate grade-aware graph for crossings.
   Verify named links and grade from High Falls Terrace and Riverway through a
   foliage-obscured section. Fit actual water footprints but retain existing
   water level, river/falls components and swim physics until separate evidence
   supports changes. In Oxford match terrain/median curbs, planted footprint,
   observed trunk rows and parcel-aligned building setbacks. Include fast-travel
   pins and same-camera street/aerial checks.
3. **Parking and canopy held-out comparisons.** Fit lots from an independent
   known-parking inventory or mapped aisle plus parcel and pavement boundaries;
   measure geometry, clearances and entry elevation before reusing the
   Spring Street parking and traffic actor components. Test on the City's
   [five documented Public Market lots](https://www.cityofrochester.gov/departments/department-recreation-and-human-services-drhs/public-market-transportation-and-parking)
   without using the verification outlines as input. For non-inventory trees
   combine approved newer leaf-on imagery with LiDAR height above ground;
   keep turf, shrub and tree classes separate. Don't add trees to lawns based
   only on an infrared signal.
4. **Citywide dry run and staged activation.** Publish district counts of
   observed, inferred and rejected shapes on the Dev map. Check terrain seams,
   reserved parcels, pedestrians never routed through water, driveable parking
   entrances, and building clearance citywide. Feed only accepted shapes to
   the current cook/stream lifecycle. Keep snapshots/assets off runtime; batch
   foliage/distant meshes and compare the same drive's frame-time tails and
   memory before changing default coverage.

Reproduce with Python 3, NumPy and Pillow (offline tools only):
```sh
python3 -B -m unittest discover -s tools -p test_bake_rochester_citygen_evidence.py
python3 -B tools/bake_rochester_citygen_evidence.py <snapshot/gorge> <scratch/gorge-review> \
  --bbox 287200 4781730 287720 4782250
```
Use ArcGIS envelope `geometryType=esriGeometryEnvelope`, `inSR=26918`,
`outSR=26918`, `returnGeometry=true`, `f=json`; fetch the aerial exports
with `bboxSR=26918` and `imageSR=26918`. Sample bboxes: Oxford
`289570 4780577 289830 4780837`; Spring `287230 4781080 287490 4781340`,
seed `287366 4781190`, bounded search `287329 4781134 287396 4781233`.
Spring requires `--parking-seed`, `--parking-box`, `--effective-roads`
(from the existing effective export) and optionally `--parking-reference`:
a JSON EPSG:26918 polygon with keys `epsg` and `rings`.

## Playable trail pilot: High Falls Terrace

The east bridge landing and existing upper Brewery Line walk are the first
gameplay test, not a full Riverway or State Park rebuild. The [City's completed
Brewery Line](https://www.cityofrochester.gov/departments/department-environmental-services-des/brewery-line-trail)
is the intended historical reference. The [November 18, 2026 State Park
groundbreaking](https://www.iloveny.com/thebeat/post/governor-hochul-announces-groundbreaking-for-high-falls-state-park-in-rochester/)
does not imply that the separate future Heritage Walk or construction site
was complete by the in-game date.

An expanded UTM 18N query (287390,4782140,287780,4782530) found no City
layer-78 Path polygon at the bridge/overlook. City FLUP ID 120 matches the
retained east bridge endpoint within 0.81 m. FLUP 117–119 are park paths
farther inland (nearest vertex ≈109 m away); no nearest-neighbor connection
is made. The traced visible upper rim from the [Spring 2023 NYS RGB aerial](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer)
and USGS 3DEP 1 m working crop use those exact bounds. Sample height is about
153–155 m at the upper walk, compared with a 151.32 m game bridge endpoint
and a steep gorge alongside it. The first grade is an explicitly designed
tie to the existing model, not a surveyed construction slope. The horizontal
positions and widths are independently fitted game controls rather than an
external vector snapshot or an as-built survey.

The reusable park path samples a curved centerline at metre-scale stations.
The same immutable fit seats the worker terrain, anchors the walk surface
and railing, reserves planting/building clearance, and draws the pedestrian
line on the map. Each strip has one streaming tile owner. The short landing
must resolve to the new physical walk, not the lower bank below it. The
new pedestrian line is not added to the vehicle router; no lower-gorge
shortcut, simulated terrain flood level, or general pedestrian router is
introduced. The road walk material and the existing High Falls rail/body
helpers are reused. No network or imagery is used by the runtime.

Xena playtest: **B → M → Playtest → High Falls Terrace Trail**, then click
the map pin and accept the ordinary on-foot prompt. Or walk to the east
end of Pont de Rennes and follow the path above the gorge. The test is
`res://tools/verify_rochester_terrace_trail.tscn` with an isolated profile;
for native captures run `tools/capture_rochester_road_audit.sh --terrace-trail`.
The terrain recipe includes this path data and the three existing 27-tile
ground packs are regenerated with the existing cooked-terrain verifier.

Pilot input fingerprints (the source images themselves are not shipped):

- NYS ITS Spring 2023 RGB crop, 1200 × 1200 export:
  `42c93e85f7cdd552f222e4b0e2fe8dcb8080de8b79a60c3e7580f504ee64fd39`.
- USGS 3DEP terrain export, 390 × 390 F32 metres:
  `173f10ee003f5a588aefc6a1ea37cbb4060af533350f74484204b13726de4da8`.

### Trail entrance and railing finishes

At the east bridge landing, the last driven Platt Street approach
(`437628563`) still owns its pavement. The path's loft is clipped against
the **fitted production road cross-sections**, including each section's
left/right widths and trims. Both the visible trail and its collision are
built from the clipped faces, and the supporting edge is clipped too. There
is no paint decal or hidden sidewalk collider under the travel lane. The
normal bridge-to-overlook walk can use the intact asphalt for the small
overlap rather than crossing a raised path over it.

The member UVs follow the length of each post and beam so the PBR scans read
correctly on bent and vertical parts. High Falls defaults to galvanized
steel; other park paths can select weathered timber through the same
component's finish field. The shape, rail collider and draw batches are
unchanged by a material swap. The native comparison uses matching close-up
framing and does not alter the player's game settings.
