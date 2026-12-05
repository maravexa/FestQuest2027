# Rochester bridge framing from road geometry

## Evidence and scope

The game differentiates the *existence and class* of an inventory bridge
from the *look and coordinates* of the generated framing.

The [NYSDOT Structures feature service](https://gis.dot.ny.gov/hostingny/rest/services/Asset/NYSDOT_Structures/FeatureServer/0)
provides BIN, facility carried, feature crossed, structure and material
class, bridge length and reported span count. These are not as-built
cross-sections, measured pier coordinates, bearings, clearance, or a model
of structural behavior. See [NYSDOT's inventory definitions](https://www.dot.ny.gov/bridgedata).
The December 4, 2026 bounded EPSG:26918 pull returned 397 point records in
the area of the shipped base and northern map extensions. The bake only
binds a compatible carried route or identifiable street name, a nearby
road segment, and same-grade/heading-compatible continuation at exact
known ports. It does not bind on nearest geometry alone, map location
alone, or assume the lower crossed road is the carrier. The generated
pack identifies the canonical public snapshot SHA‑256 and adds 132 candidate
BINs on 562 exact fragments. No runtime GIS access is needed.

Seven occupied or reviewed bespoke inventory assets keep their existing
structure path. Of the remaining exclusions at bind time, 106 didn't
match an eligible road, 74 were non-road or ambiguously identified ramps,
73 were culverts or specialty families outside this build, and five were
outside its dimensional guards. Rail bridges aren't a source of road
deck geometry. Arch, truss, movable and exceptional spans need separate
visual templates and surveyed controls; existing Broad/South corridor,
Veterans, Fairport and Boxart support geometry is not replaced.

## Geometry and guardrails

- Every compiled section attaches to the same cross-sections the road
  drew, including grade, crown and width. Standard families are a slab
  underside, repeated stringers/plate-like beams, and an enclosed box
  girder. Near bearings use tapered piers, crossheads or split concrete
  abutment wings instead of new road surfaces. Their locations are fitted
  approximations from an inventory span count, never surveyed centers.
- A section outside the BIN atlas uses a distinct grade-crossing
  evidence label only when the mapped level and a separated, materially
  lower crossing agree with a real opening in the current terrain.
  A high terrain sample, an unrecognized inventory code, and a nonzero
  GIS level alone cannot place a support. This also modestly covers
  unnamed branches when their real game geometry demonstrates clearance.
- The lowest modeled understructure leaves at least 4.80 m above an
  identified lower driveable envelope when it is placed. This is an
  in-game check, **not** the real clearance of the named bridge. A lane
  or an unresolved tight underpass wins over decoration: shallow
  framing gets reduced or omitted. Verified spans use a shallow exposed
  slab when a deeper girder cannot preserve the clearance. The road deck
  keeps sole ownership of the drive surface; visible soffit faces have a
  separate one-sided collision batch. Piers and split foundations check a padded footprint
  against nearby routes and their edge/sidewalk margins; at unknown
  crossings, no midspan supports are invented over a named water or
  railroad corridor. Xena's runtime checks against actual near-ground
  triangles, including the Genesee, north waterfront and pilot water
  extents supplied by the map. Unknown side paths, water channels, and
  reach edges still require better input data or author review.
- Bearings belong to one 256 m world tile and disappear with it. A
  compiled tile reuses its already-drawn deck segments, consults a
  bounded local neighbor index, and batches its visual framing into
  one unshadowed mesh. Its support and soffit static bodies are separately
  batched and neither doubles the road collider. Unqualified pavement and
  same-height forks keep top-only road collision. The generation checks production
  streaming budget between road rows; no draw calls per beam or pier and
  no new active lighting pass.

This is a network-wide pass, not a catalog of every Rochester bridge or
asset. A tall gap, low road, shallow DEM, missing carrier route, or
historically distinctive structure may still require an authored deck,
a better terrain tile, exact crest/bearing evidence, or a custom asset.
A future road-authoring option can use these same framing families by
choosing the desired bridge type and span/seat controls explicitly; no
new editor UI is added by this pass.

## Verified Xena results

The December 4 deterministic test used the frozen road files, real
vertical alignment, and the same triangulated ground heights as rendering.
It accepted **121 BINs** (3.480 km along directional sections), plus
**0.241 km** of separately labeled grade-crossing framing. The generator
placed 29 interior pier bents and 141 abutment stations in 92 tiles,
covering 332 grounded individual feet. A pair of directional structures
can both appear in distance totals. Twelve sampled cross-tile attachments
had zero height difference at their pavement reference. The minimum
protected lower-road envelope at accepted crossing structures was
4.80 m. Both synthetic wet and lower-lane-overlap cases preserved the
beams while suppressing the blocked support; the live physics fixture
found a solid support without a second road collider.

Planning across the candidate tiles measured 3.8 ms p50 / 19.0 ms p95
aggregated CPU time per tile while other Xena work was active. This
excludes mesh submission and is not a frame interval; the actual game
checks its budget between road rows.

## Vertical alignment is a separate input

Framing inherits the live road section, so it cannot fix a pavement profile
that imported terrain has already distorted. A source grade tag still
describes topology, not height. Keep surveyed deck paths where available;
otherwise fit a longitudinal profile between the approach ports and validate
the crossings below it. The ground and wet envelope govern bearing feet,
not deck height.

At Ford Street (BIN 4443800) the default build now runs a continuous
215.6 m course from Exchange Street to the Wilson Boulevard approach.
The same alignment group fits the 81.3 m Exchange slip road so the shared
port has one elevation. The main course went from sample slopes of
−36.46% to +48.04% to −0.41% to 0.00%. These are game mesh measurements,
not measurements of the actual bridge. Ford uses the existing corridor
profile, not a different bridge constructor. Its endpoints retain their
existing elevations; no lower river or terrain heights were substituted
for the deck. The Ford improvement does not imply other imported bridges
have validated height controls.

For the road editor, author vertical control points in road station metres
with either a constant grade or a gentle vertical curve. Save them with
the road and apply them to the same surface/collision, GPS and framing
pipeline. Regression examples should include a level bridge over an uneven
river, and the Gates I-390/I-490-style stacked crossing with independent
routes, lower-road clearance and reflow of piers after editing either road.
Reject invalid ties or inadequate clearance instead of making every
imported bridge flat or changing the lower road silently.

## Galvanized deck rails

A deliberately selected set of 11 structure IDs uses open, four-rail
galvanized steel instead of the solid concrete edge profile. It includes
both I-390 decks over the Rochester & Southern Railroad, the I-390–NY-33A,
I-490–NY-33 and I-590–Winton crossings, and two NY-104 crossings. These
are **game art assignments**, not as-built inventories. Do not infer
railing from the structural girder material. NYSDOT's
[bridge detailing index](https://www.dot.ny.gov/main/business-center/engineering/cadd-info/drawings/bridge-detail-sheets-usc/rs-steel-bridge-railing-usc)
lists the BD-RS2 four-rail bridge form and separately catalogs transitions
to highway guide rail. The modeled box sections and footplates use that
form for reference rather than representing crash-tested hardware.
Footwalks, all other structure IDs and inferred spans keep the concrete
style; bespoke assets are untouched.

The steel members reuse the highway divider extruder, with a steel-only
material surface in the existing bridge mesh rather than new instances
or a physics body per piece. Their post lattice follows the continuous
inventory bearing axis across source sections; individual steel tubes
and posts collide while the spaces between them remain open. The unchanged
bridge fixture confirms coverage (974 m combined edge length on the 11
IDs), four welded steel cross-tile ports, the concrete rail at North
Street, and preserved protected lower-road clearance. A dedicated ray
crosses the visible space between two steel rails without hitting an
invisible parapet. On Xena, the native 1920×1080 Compatibility capture
shows the rails above the grounded piers and viewed close alongside the
upper deck; the traffic car scale and the baseplates are visible together.
To repeat that inspection with a disposable profile:

```sh
FQ_ROAD_AUDIT_STEEL=1 FQ_ROAD_AUDIT_SKIP_DRIVE=1 tools/capture_rochester_road_audit.sh
```

## Exit 16 underpass collision

The pavement top remains one-sided. An approved above-grade framing span
emits a separate one-sided physical soffit using the same visible underside
and edge geometry, without a false floor below or a collision cap across
a tile portal. Braking, crest jumps and normal merging still use the drive
surface. Existing baseline general-purpose recovery remains separate from
bridge geometry: it may restore only a recently verified clear pose on the
vehicle's own deck.

The live Godot fixture enters through the real Overworld menu, waits for
all tile owners (including both sides of the Averill seam), then checks
109 upper/lower ray pairs and sweeps the actual sedan and motorcycle
capsules from below. Minimum tested room under the rendered soffit:

| Aperture | Physical roof hits | Minimum clear height |
| --- | ---: | ---: |
| Alexander Street above I-490 | 25/25 | 5.015 m |
| Averill Avenue above I-490 | 19/19 | 4.902 m |
| South Clinton pedestrian bridge, above I-490 | 41/41 | 7.245 m |
| South Clinton pedestrian bridge, above the signed exit ramp | 24/24 | 4.880 m |

These are game geometry checks, not public height restrictions or surveyed
road clearances. The test also verifies that the roof is not reported as
another driveable floor, both vehicles can move along the lower deck, and
normal seating on either deck is not classified as buried.

From a disposable profile on the pinned engine, run
`tools/verify_rochester_exit16_ceilings.tscn` for the four apertures, then
`tools/verify_rochester_clinton_exit.tscn` to exercise the existing lane and
GPS checks and a lower-ramp drive another 55 m past the pedestrian crossing.

## Next detailing pass

The native Xena High I-490/West Main underpass check confirmed that the
girder and fitted pier touch and the feet seat into the rendered ground.
It also shows the limit of the flat placeholder materials. Before adding
more polygons, compare the same underpass camera with metre-scaled CC0
concrete color, normal and roughness, weathering at joints and seat
contacts, and a restrained rough-steel finish. Then add visible deck
expansion joints without modifying the drive surface, tapered abutment
returns checked against the same lower-road/wet envelopes, and rail-
mounted or underside lights only where the footage/inventory supports
them. Keep the current per-tile batch, compare matched cameras and frame
times, and don't convert optional visual seams or poles into lane
collision.

## Reproduce

```sh
python3 -B tools/bake_rochester_bridge_framing.py --inventory /tmp/rochester-bridges.json --fetch
python3 -B tools/bake_rochester_bridge_framing.py --inventory /tmp/rochester-bridges.json --check
godot --headless --path . res://tools/verify_rochester_bridge_framing.tscn
```

### North Street / Cumberland approach wing

The North Street I-490 lane photograph exposed the east Cumberland junction
fascia beyond the span as well as the separately corrected freeway dirt
intrusion. The fascia traced to the exact exterior corner of the junction
at X/Z 889.99/-1037.20. The extra opening was open under the corner, not
missing pavement and not reason to refill the freeway cut. The shared
framing batch now wraps just that existing ~14.3 m corner in a weathered
concrete retaining wing, under the original road/walk surfaces. It does
not move the road or make a new rideable surface. The terminal-only
selector uses the surveyed bridge identifier and both junction mouth
IDs. It declines the entire addition if any sampled footing is wet,
missing, too deep, or near a separate lower road; the mesh reaches
under the actual rendered grade on each side, with solid side collisions.
`verify_rochester_north_retaining_wing.gd` uses actual network geometry
and physics rays above the upper edge and over the lower lane and
shoulder envelope, including a synthetic conflicting underpass.
