# Rochester active transportation cohort

This is a FestQuest street-art and simulated signal pass, **not a navigation,
pedestrian timing or engineering product**. Actual recorded locations and the
authored game representations are tracked separately.

## What is sourced

- The existing [Monroe County signal inventory](https://www.monroecounty.gov/dot-signalops)
  locates three-/four-arm signal sites. Existing safeguards still require the
  corresponding grade-zero deck mouths, acceptable road directions and full
  stop-line fit on the shipping surface.
- [City of Rochester, Existing Crosswalks and Stop Bars Proposed for Replacement](https://maps.cityofrochester.gov/server/rest/services/Hosted/Public_Web_Map/FeatureServer/1)
  describes *existing* markings in a replacement project, not an exhaustive
  survey or a guarantee that replacement work has happened. We filtered the
  1,111 features to marked-crossing records (not stop-bar-only), matched the
  side and orientation to the County/NYS junction, and retain the City FID on
  each accepted matched arm. The candidate catalog covers 60 arms at 19 sites
  **before** game geometry validation. We did not infer actual head hardware,
  phase programming, markings design, ramp construction, or device timings.
- [City of Rochester, Street Design Bike Markings](https://maps.cityofrochester.gov/server/rest/services/StreetDesign/Bicycle_Facilities/FeatureServer/3)
  publishes the designated corridors. The game ships a **named, reviewed
  cohort of 17 of the 171 records labeled Bike Lanes**, not an automated
  roll-out from all 171 and not a complete inventory. Source classifications
  can contain shared lanes. Of the 154 not selected, 12 explicitly describe a
  directional/offset exception, 3 describe a shared/off-road type under the
  nominal label, 1 has incomplete labels, and 138 simply remain unreviewed.
  These are descriptive triage counts, not verified negative coverage. Next
  expansion needs confirmed side/turn limits and geometric fit per corridor.
  Sharrows, bike boulevards, trails, cycle tracks, contraflow and ambiguous
  arrangements were not selected. City feature IDs
  and applicable extents are retained, but no raw City geometry, imagery,
  logos or style layers are copied. Road shapes come from the existing NYS
  deck pack. The binding cookbook records both source hashes and fails
  closed against a different base road pack.

`tools/bake_rochester_active_transportation.py` reproduces the compact
bindings from the two JSON query snapshots (`outSR=26918`, full page), the
existing GIS pack and the County signal catalog. The source snapshots are not
committed. The original City facts are subject to the [DataROC terms](https://data.cityofrochester.gov/pages/terms),
which link public-use information and reserve existing rights; carry the
terms' required modified-data disclaimer on the download site when publishing
an application that relies on the City data. The terms can also be verified
through the [official terms page data](https://www.arcgis.com/sharing/rest/content/items/444dbdbe366e4ce8bea88ff3e9a629c9/data?f=json).

## What is modeled

- A crosswalk is emitted only when both adjacent sidewalk returns also fit.
  The game draws high-visibility white bars on the same crowned triangles as
  the drive surface. Physically validated sidewalk-only examples are marked
  `inferred_from_compiled_sidewalks`; City matches are
  `city_existing_crosswalk_location`. The 4.72 m stop line remains beyond the
  zebra and ordinary longitudinal paint is cleared through it. The game does
  not claim accessibility certification, surveyed curb cuts or a measured
  hardware inventory.
- Opposite facing head pairs share the existing traffic clock. They show
  white WALK only while the corresponding crossed approach stays red, then a
  flashing orange hand during clearance and steady hand afterward. Game
  clearance scales with the fitted road width at 3.5 ft/s, following the [County's
  documented timing basis](https://www.monroecounty.gov/dot-faq) as a modeling
  reference. The game yields relevant turning traffic during WALK/clearance;
  a signal timing is not a safe-to-cross guarantee. The heads add at most three
  batches per active signal and no dynamic lights; four nearby signal kits at
  most are active. Pedestrian beacons and exact real-world countdown/pushbutton
  behavior are not part of this pass.
- Painted bike separators and original white bicycle stencils occupy a
  compact 1.25 m game band with modeled side, lane width and gutter. They are
  not driveway access, legal cycling advice or lane guidance based on a
  survey. A row narrower than the configured car travel buffer is omitted;
  dual- or single-side fit respects the source road's one-way direction.
  Junction approaches leave at least 5.8 m of game marking clearance from
  their cut mouth. No blanket green, painted sharrow-as-lane, bike routing,
  physics changes or raised hardware are introduced. Bike paint adds one
  shared-material static draw per applicable tile with a distance cap. The
  original elongated rider stencil uses the visual convention in
  [FHWA MUTCD §9E.01](https://mutcd.fhwa.dot.gov/pdfs/11th_Editionr1/part9r1.pdf#page=40),
  without claiming real design compliance.

Enter through the shipping FestQuest menu in
`res://tools/verify_rochester_active_transportation.tscn` to check the loaded
street names, City evidence and inferred examples, pedestrian conflicts and
streamed head phases, and real pavement ray samples below the bike paint.

### Xena acceptance checkpoint

The shipping production graph retains **37 City-matched legs at 12 locations**
and **67 clearly tagged sample legs**. At Alexander/University (County 124,
City FID 785), the retained model spans 8.40 m between `(1650.83, −560.47)`
and `(1647.42, −552.80)` in Rochester game coordinates, giving 8 s of game
clearance after WALK. Conflicting vehicles stay red and affected turns yield.

The bicycle pass retains all 17 named source features in **125 fitted road
sections across 13 corridors**, about 3.685 centerline-km after production
trims and buffers (not two-way lane-km), with 203 markings. Ten physical
surface rays passed across West Main, Andrews/State, South, University, and
one-way Broadway. Remaining exclusions are bridge/grade fit, narrow/busy
geometry, mismatched direction or endpoints and excluded junction approaches;
no entire-road or citywide completeness is claimed. The existing West Main
special pilot retains its authored traffic signals and painted crossings;
this phase adds the shared walking kit to the validated *network* sites.
