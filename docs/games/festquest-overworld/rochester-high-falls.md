# High Falls and Pont de Rennes

The playable Rochester Overworld has a bounded High Falls overlook and the
Pont de Rennes crossing. Find the footbridge from Browns Race or Cataract Street.
The two approaches connect to the imported streets; beyond the bollards it is
an on-foot crossing, not a route for the vehicle GPS. Look upstream from the
span for the falls.

## Geographic and historical grounding

- Rochester's [bridge reopening, December 6, 2024](https://www.cityofrochester.gov/news/pont-de-rennes-reopens-offering-unparalleled-views-rochesters-skyline-and-high-falls)
  describes the 1891 crossing, its conversion for pedestrians, 858 ft length
  and the 96 ft falls. The [rehabilitation account](https://www.cityofrochester.gov/departments/department-environmental-services-des/pont-de-rennes-bridge-rehabilitation-and-browns)
  describes the wrought-iron bridge and its two-bank pedestrian connection.
  The game models a 261.4 m central truss with 34.8 m more in its terrain ties.
  It is a simplified six-span lattice silhouette, not a restoration model.
- The lip was fitted to a 450 × 430 m, 1 m cell [USGS 3DEP window](https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer)
  in NAD83 UTM 18N, with local easting `287550 + X` and northing
  `4781100 − Z`. The waterfall point alone is a poor crest proxy:
  its location is already over the plunge pool in the terrain data.
  The `148.05 m` upper and `119.35 m` lower game stages approximate the
  elevation observations. They intentionally smooth gates and natural shelves;
  the implied 28.7 m game drop is not a stage record or engineering survey.
- The exact local NYS Streets IDs `437629065`, `442396037`, `437628722`,
  and `437628589` replace seven Platt Street fragments at the bridge; elsewhere
  Platt Street topology and the raw GIS bundle are unchanged. Short buried landing slabs overlap
the last four and a half metres of the retained streets on each bank. The batch
  reserves the reasonable truss/lip footprint so random buildings do not
  occupy it. No public terrain tiles, photos, or engineering drawings are copied
  into the project as landmark art.

## Runtime

The gorge face, water curtain, and bridge use tile-owned static meshes.
A shared crest query aligns the curtain and the Genesee water panels.
The waterfall is bounded to the wetted near-crest band (local X −49…36 m);
the extended dry gorge walls deliberately have no water sheet.
The authored gorge reserve excludes generic infill from the immediate
falls and bridge view while keeping adjacent urban terrain. The rock face
uses the existing [CC0 Poly Haven surface scan](https://polyhaven.com/a/smooth_concrete_floor)
for grain, world-aligned and tinted as local strata. The curtain uses the
existing Vampirates/biome `WaterSurface` material as
a body layer, with a meter-scaled animated sheet for downward streaks.
The four fixed `OceanFoamSpray.make_surface_spray()` emitters use the same
sprite and factory as Vampirates. Emitter counts are capped at 152 total,
they gate by 245 m distance and water-quality tier, and the moving sheet stays
visible without the particles. Existing ocean-mode emitter defaults remain
unchanged. Neither waterfall simulation nor dynamic hydrologic flow is implied.

The walk, upper rail envelopes, seated piers and approach bollards have
deliberate collision shapes; truss details and waterfall rock art do not
introduce additional navigation volumes. A patterned, wide, raised overlook
reads separately from the two-lane road. Automated check:
`res://tools/verify_rochester_high_falls.tscn` using a disposable profile.
Render the staged landmark with the private-display
`tools/capture_rochester_road_audit.sh --high-falls` fixture.
