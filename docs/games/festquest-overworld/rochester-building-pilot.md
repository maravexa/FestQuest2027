# Rochester building pilots

The preview has two bounded, locally authored neighborhoods:

| Playtest area | City zoning reference | Game massing |
| --- | --- | --- |
| West Main × Fitzhugh | Center City District, with CCD-M confirmed at the inspected downtown block points | Brick mid-rises, masonry civic buildings, and glass office infill |
| Park × Oxford | R-2 and C-1 confirmed within the small test window | Residential gables and neighborhood storefronts, with the Oxford Mall street corridor kept open |

Building placement, orientation, height, facades, and individual identities are
game designs, not city survey or a reconstruction of the current city. The
separately authored Times Square Building is the first landmark silhouette;
the other named skyline boxes keep separate clearance reservations and remain
approximate. This document covers the detailed frontage kit, not the separate
general massing layer.

## Reference, not an imported building dataset

The [City of Rochester Zoning Districts layer](https://maps.cityofrochester.gov/server/rest/services/Open_Data/Zoning_Districts_Open_Data/FeatureServer/0)
was checked 2026-12-04 with point samples and a projected envelope for each area.
The [city Building Footprints layer](https://maps.cityofrochester.gov/server/rest/services/Open_Data/Building_Footprint_Open_Data/MapServer/0)
returned 16 and 74 footprint hits in the reference windows respectively,
without fetching or packaging its polygons. These counts include all features
intersecting the tested window and are neither current-building counts nor art
targets. The City describes the dataset as available for public use, but its
metadata does not identify a clear CC0 redistribution grant for the contracted
geometry sources. No city footprint or zoning polygons are packaged. The
[City Oxford Street Mall description](https://www.cityofrochester.gov/locations/oxford-street-mall)
also informed the small commercial/residential transition; exact property uses
and preservation boundaries are not represented.

Reference windows in game X/Z meters: downtown X −210…25/Z −380…−195;
Park–Oxford X 2070…2260/Z 310…480. XY projection is the base map NAD83 /
UTM 18N (EPSG:26918), with projected easting `287550 + X` and northing
`4781100 − Z`. Game rectangles are independent design boundaries.

## Frontage and infill

The [2019 City commercial corridor study, p. 28](https://www.cityofrochester.gov/sites/default/files/2025-11/2019%20Commercial%20Corridor%20Study%20FINAL.pdf#page=28)
distinguishes primarily residential Park Avenue from small pockets of neighborhood
retail. The game prioritizes detached siding-clad houses, gables, chimney silhouettes
and a restrained small storefront pocket. Sixteen additional house lots align to the
imported at-grade Park/Oxford centerlines and leave the median clear rather than
randomly filling leftover grass. Their roadside setback, orientation, height and
color are deterministic; they get an illustrative residential game class, not a
claim to the real zoning of individual parcels. The downtown streetscape mixes
period masonry, civic pilasters and parapets, and modern metal-and-glass buildings,
with windows under real shallow frames and visibly differentiated street entrances.
Commercial placards are fictional. The City’s
[City Hall architecture notes](https://www.cityofrochester.gov/rochester-city-hall-history-and-architecture)
inform masonry detail, not a model of City Hall. The reusable industrial template
is shaped for service bays and clerestories; it has a unit fixture, not an installed
industrial neighborhood. Building generation does not apply to VR maps.

Trim, wall finishes, signage, roof silhouettes and frontage geometry in this kit are
original procedural assets. Doors remain visual; these solid shells have no interior
gameplay. Occupied panes remain emissive during the day. A single Rochester clock blends
their strength continuously (0.34 daytime minimum, 1.05 night maximum,
interpolating from +15° to −11° solar altitude; the normalized clock remains a
fallback). Near façades and Times Square share one opaque
pane material. Existing background block batches and approximate named skyline
models each use their existing single mesh and material draw: floor/bay occupancy
is a deterministic function of the building/face seed baked into that mesh.
Illuminated background apertures outlive the fine trim fade and taper between
560 m and 900 m while the building is resident. The shader adds visible luminance,
not light cast onto the ground; street lights are independent. There is no fixture
or per-pane time update, and VR layers do not create the Rochester clock.

## Runtime and checks

A building must pass a rotated whole-footprint check against road segments from
all intersecting tiles, not a center-point check against one tile. The check includes
the road half width plus 4 m for sidewalks and margin, the baked junction, landmark
reservations, start staging, and all previously accepted parcels. Plan-view checks
reserve space below elevated roads too. Small decorative relief stays within the
additional pad; an entirely blocked footprint never shifts to another block.

Each resident detail tile owns one static body of simple boxes fitted to its visible
hulls. The shell, windows, relief, trim, fittings, roof and occupied panes use instanced
batches. Window relief and close hardware end at 185 m (12 m hysteresis); main
silhouettes and basic apertures remain. There is no Node per window, and placard
text is capped at one per named building and culled at 50 m. This follows
[Godot’s guidance on grouping MultiMeshes spatially](https://docs.godotengine.org/en/stable/tutorials/performance/using_multimesh.html).
Only hulls and major gables opt into Object Shadows; residency owns the render
batches and collision.

The production-scene check is `res://tools/verify_festquest_rochester_buildings.tscn`
using a disposable profile, followed by
`res://tools/verify_festquest_rochester_window_lights.tscn`.
On the checked Xena revision the West Main center cell contained 6 shells,
747 window/door pieces and 5 signs. Park/Oxford’s cell contained 24 shells,
620 window/door pieces and 1 sign. Counts are instance counts, not GPU benchmark
results. Neither fixture implies citywide completeness.

For the rendered A/B, set `FQ_WINDOW_LIGHT_CAPTURE=1` in a GPU-capable isolated
session and run the window-light scene. Compare at the actual viewport resolution recorded in the output. It compares noon
and midnight in West Main, the cityline, and Park–Oxford. The off variant hides
only foreground overlays and zeroes distant pane emission; streetlight state,
camera and unrelated render settings are identical for each scene/phase pair.
The current shader emits in a normal opaque fragment pass
([Godot spatial shader reference](https://docs.godotengine.org/en/stable/tutorials/shaders/shader_reference/spatial_shader.html)).
`window-profile.json` reports GPU viewport timing only if the renderer supplies
nonzero timer results. Present intervals are separate and are not GPU timings
or a handset FPS guarantee.

## South Avenue and East Broad corridor parcels

The small South × East Broad pilot contains original frontage strips, not
imported parcel/building shapes. The City’s [Center City Master Plan](https://www.cityofrochester.gov/departments/neighborhood-and-business-development/center-city-master-plan)
informs the streetscape. December 4, 2026 point queries to the City’s
[Zoning Districts service](https://maps.cityofrochester.gov/server/rest/services/Open_Data/Zoning_Districts_Open_Data/FeatureServer/0)
requested only `LABEL,CATEGORY` and `returnGeometry=false`. The northwest
sample near the intersection and the South Avenue ramp sample were CCD-R;
two samples east of the junction were CCD-T. These facts inform lower riverfront
massing and a taller Midtown transition. They do not define the legal boundary,
heights, property use, surveyed building form, or setback of any parcel.
The [City terms](https://www.cityofrochester.gov/terms-use) describe
non-commercial sharing with exceptions; an unrestricted reuse grant for
packaged City/County geometry was not established. No parcel polygons,
owner/address records, or protected map assets were downloaded or packaged.

The planner uses the same hash-bound `south-broad-v1` geometry artifact as the
vehicle routes. It admits only the jointly versioned, at-grade frontage bindings.
A spatial index reserves the actual sampled road edges, conservative mitered
sidewalk and corner envelopes, and structure clearance before sizing the
oriented lots. A steep or conflicting lot is skipped rather than moved into an
adjacent block. Each accepted lot reserves an oriented strip alongside and
behind the façade so incidental block massing cannot intrude. The I-490
onramp is a nonbuilding control; the Erie Aqueduct retains its own crossing
reserve. Authored scenery, elevations and named landmark reservations outside
those bounded strips remain separate.

The production check `res://tools/verify_festquest_rochester_corridor_parcels.tscn`
boots the normal Overworld and checks deterministic source/station placement,
rotation, missing/mismatched data, real building collision and overlap against
the streamed road and sidewalk collision triangles. The checked pilot placed 16 lots; 18 candidates were omitted for clearance,
slope, or bounds. The generated stock intentionally covers a few blocks, with no doorway interiors, owner data,
permit claims or citywide densification.

## Downtown skyline road clearance

The hand-authored skyline is separate from procedural footprints. Legacy Tower's
old anchor at world (442, −208) put its facade across *both* divided NY‑31/East
Broad Street carriageways, immediately east of South Avenue. This was not the
aqueduct structure, a random building seed, or a road elevation problem. Two
other authored anchors intruded on Stone Street and the S‑383 corridor.
The skyline registry now uses projected **building centers**; road labels,
navigation, reserved infill and scene geometry reference the same entries.
Simple landmark shells now have a static body aligned to the rendered bounds.

| Landmark | Reference point (lat, lon) | Game X, Z (m) |
|---|---|---:|
| [Legacy Tower](https://en.wikipedia.org/wiki/Legacy_Tower_(Rochester,_New_York)), [owner's address](https://buckprop.com/properties/) | 43.154778, −77.605830 | 582.18, −199.36 |
| [The Metropolitan](https://en.wikipedia.org/wiki/The_Metropolitan_(Rochester,_New_York)), [owner's location](https://www.gallinadev.com/property/the-metropolitan/) | 43.156550, −77.606863 | 504.31, −398.77 |
| [Gannett Building](https://en.wikipedia.org/wiki/Gannett_Building), [city's 55 Exchange address](https://www.cityofrochester.gov/sites/default/files/2026-01/2023%20Final_0.pdf#page=28) | 43.153890, −77.612500 | 36.77, −117.64 |

These are approximate position controls converted with the existing building
importer's UTM projection, not a survey or new licensed footprint geometry.
The existing skyline silhouettes, including orientation and dimensions, are
unchanged. No nearby neighborhoods or landmarks were turned off.

![Street-level and overhead S-31 comparison; same cameras before and after moving Legacy Tower](rochester-s31-skyline-comparison.jpg)

Regression: `tools/verify_rochester_skyline_clearance.tscn` boots the real game,
screens all named skyline envelopes against the final road sections/junctions,
and reenacts the former transform as a negative control. It screens the **whole
S‑31** building corridor and tests physical vehicle-height volumes in both
affected lanes. This fixture tests building clearance, not road grade or a
whole-city claim of zero overlap. To recapture the matched views on Linux,
set `FQ_ROAD_AUDIT_LANDMARKS=1` and run
`tools/capture_rochester_road_audit.sh --aerial`.


### Authored sites and the editor share the parcel guard

Rochester validates authored skyline and static Build Mode objects against
the same cooked road, sidewalk and junction footprints used for corridor
parcels. It tests the full footprint, including editor rotation and scale,
and considers height: a genuinely separate deep tunnel does not block an
above-ground site. Reserved crossings, water and accepted named landmark
footprints are also off limits. This is a **game occupancy rule**, not
municipal zoning certification.

At load an invalid fixed landmark remains in source, is not mounted or
reserved, and gets a named DEV map finding with the conflicting street or
reservation. A valid fixed site keeps its authored coordinates. In the
editor an invalid placement is refused before history is recorded; an
invalid prior edit blocks Save to Core with a reason, without rewriting
the existing save. Other maps without this guard and mobile actors keep
their normal placement behavior. The live S-31 regression also exercises
these paths and verifies that a clear plot remains buildable.

### Physical storefronts and historic homes

Seven reusable building families are selected from stable footprint IDs and
the existing game land-use overlay: Gothic Revival, Victorian, Tudor,
rowhouse, porched duplex, strip-center storefront and big-box warehouse.
They are not replicas or classifications of individual real buildings.
Park Avenue uses the historic palette; commercial and industrial families
need compatible footprint dimensions. Real footprints remain road- and
landmark-clear; the Park authored lots feed the same production builder.

Eligible lots can be entered and exited with the normal Overworld interact
binding; no dev mode or interior loading screen is required. A solid
ground floor, four walls with real openings and a ceiling define an empty
room. The opening, door animation and its collision have a single owner.
The same day/night window policy is used, without individual window lights.
Buildings with no valid connection retain background massing instead of
growing an exit over a street, neighboring site or unsafe grade. A
seeded secondary side/rear door must have its own safe sidewalk connection
to a different street. Duplex or strip-center fronts can have several
pedestrian doors when each approach fits. Larger loading bays are façade
details, not drive-in garages.

The address selector reserves the full width of a short, graded access
strip between the façade and a nearby, eligible sidewalk. It connects to
the actual built sidewalk centerline used for pedestrian navigation, at its
published grade. It rejects wet ground, active road reservations and both
authored and imported neighboring footprints. A lot across a tile seam
without an eligible same-tile sidewalk remains background massing rather
than acquiring a residency-dependent door. Short but physically built
sidewalk runs count even where they are too short to schedule NPCs.
Industrial footprints with no sidewalk can instead connect to a
grade-safe apron outside the actual asphalt edge; this does not generate
a fake sidewalk or send the player into a travel lane. The ramp/strip
geometry is built from the accepted height samples. This is a game navigation rule, not a civic accessibility claim.
All regular tile publication and teardown still apply. Structural pieces,
door visuals and weathered facade layers are batched; only a used hinge
creates a tween. Dense parcel checks and mesh assembly run in slices
using the existing stream budget rather than building the entire block
on one frame. Doors reset closed after unload. Fast travel intentionally
rejects the inside of a building even though walking in is allowed.

Run the focused fixture with `FQ_BUILDING_FIXTURE_ONLY=1`. The full
`tools/verify_rochester_enterable_buildings.tscn` goes through the real
Overworld menu, streams three representative districts and tests open,
physical traversal, return and shut against unpinned footprint lots. The
last access sample must ray-hit the actual sidewalk collider independently
of the new building and its own entry strip. An industrial apron instead
needs supported ground outside the road and a separate ray hit on the
adjacent asphalt deck.
Use `tools/capture_rochester_road_audit.sh --building-units` in a private
compositor to reproduce the exterior and interior reference captures.
