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
falls and bridge view while keeping adjacent urban terrain. The rock face uses
[CC0 Poly Haven rock scans](../../../ff27/assets/rochester_surfaces/HIGH_FALLS_TEXTURES.md)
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

## Air and rock materials

This pass keeps the same 28.7 m drop, crest control, verified wetted width,
shoreline, riverbed and bridge collision. It gives the water a true curved
surface normal. Low-frequency streams hold their shape while streaks and
aeration travel through them. The time-to-fall remapping increases visible
downstream speed as the sheet descends. Breaking foam is a separate signal
from water color; very fine detail falls away as its projected size approaches
a pixel. Directional light scatters through backlit aeration so a shadow-facing
wall still reads as water. The sheet does not emit light at night. The cliff surface layers the
[documented CC0 photo scans](../../../ff27/assets/rochester_surfaces/HIGH_FALLS_TEXTURES.md)
over varying bedding and an independent darkening/smoothing wetness mask.
Normals use the same neighboring samples on each tile, rather than averaging
away steep dry-bank shelves.

- **Low:** broad lit sheet, one cliff albedo sample, no close normals,
  no extra translucent underlay and no particles.
- **Mid:** layered, breaking foam streaks, mixed and offset rock scans,
  close normals, and two of the existing foam emitters.
- **High:** finer derivative-filtered rivulets and rock microlayer,
  four bounded emitters (152 total; no additional emitter nodes over
  the previous High Falls build). Detail that is too small to resolve
  fades out. The 245 m emitter range is unchanged.

These use the existing Water Quality setting. Neither shader reads the
screen or relies on a Forward+ depth/normal buffer; see
[Godot 4.7 spatial shader built-ins](https://docs.godotengine.org/en/4.7/tutorials/shaders/shader_reference/spatial_shader.html).
The matched material check is:
`FQ_HIGH_FALLS_AB=1 tools/capture_rochester_road_audit.sh --high-falls`.
It compares old and new materials on the same emitted geometry, camera,
water level, and noon light; includes Low/Mid/High views; and measures
whole-frame present intervals in the private compositor, not isolated
shader GPU time or a handheld FPS guarantee.

On the Xena 1080p Compatibility rerun, the legacy curtain's median was
81.7% screenshot luminance across 646 projected samples; Low/Mid/High were
35.1%, 39.7%, and 40.1%. The High recapture moved 70% of its fixed samples
by over 4/255 in 0.55 s. Neither statistic by itself scores realism: matched
foot-of-falls and Pont de Rennes views are the visual check. Present costs
were not monotonic in the one short run (33.6–35.7 ms p95 across the scene).
Low nevertheless skips the extra texture/normal branches, a translucent
mesh draw, and all four emitters. The Genesee pool remains a separate
shared water renderer; the waterfall change does not restyle its waves.
