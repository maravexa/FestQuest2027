# Rochester driving slice

From the full FestQuest title screen, select **Enter the Overworld**. The first run opens
the existing Character Creator; select **Start Game**. A new game starts on the west
approach to **West Main Street and Fitzhugh**, facing the junction with the sedan and
motorcycle within a few steps. Existing saves keep their saved positions; use
**M → Playtest → West Main Playtest** to mark the block, or enable **B** first to fast-travel
there on foot. Look for the corner street signs and the working streetlights at night.
Walk beside either vehicle and press **E**. Use **W/A/S/D** for throttle, steering, and brake/reverse, **Space** for the
handbrake, and **E** to exit once stopped. Drive west to South Plymouth Avenue for the
named eastbound ramp, or explore the cross-town road geometry. These are prototype vehicles,
not simulations of suspension, transmissions, or motorcycle balance. Scroll the wheel
to ease the occupied chase camera in and out. The **bottom-right** card shows measured
planar speed in **MPH**; chase view also uses a modest speed-sensitive field of view
without changing vehicle performance. On foot the same card uses a decimal
place and measures actual horizontal movement, including zero at an obstacle.
Rochester's ordinary walk and run target about **3.0 and 9.0 MPH** before effects
such as stamina; other maps keep their own movement profiles.

**J** toggles the remappable **Rochester Cruise Cap** for the current ride. It
limits forward throttle to the applicable game limit **plus 5 MPH** without
holding speed or pressing the brakes. When a lower limit is acquired it rolls
off speed smoothly. Between conflicting road surfaces or off road it waits.
It suspends during flight, and dismounting turns it off. Ground boost does not
bypass an active cap.

**Map Limit** is a verified posted value; **Default Limit** is a game rule;
**Custom Limit** is an explicit authored override and wins over both. Defaults
are 15 MPH service/parking, 20 unpaved, 25 local, 30 collector/ramp, 35 numbered
arterial and 55 freeway. Legacy rows do not preserve the original full
functional-class field: retained ramp metadata, route shields and conservative
local defaults cover the import, with authored class metadata taking priority.
These numbers are gameplay defaults, not representations of Rochester traffic
law. The system does not add fines.
The occupied sedan casts two forward beams; the motorcycle casts one. Both have a
dim red rear light that brightens while braking and dims again when the brake releases.

In the starter car, press **V** (the remappable **Cycle Camera View** action) to
switch between chase and the left-seat cockpit view. Scroll in chase view to zoom;
switching back restores your previous chase zoom. Move the mouse in either view:
chase orbits the vehicle, and cockpit look turns your head while leaving the seat in place.
Looking around does not steer. Both cameras use the same driving physics and speedometer. The starter car uses the [CC0 Spectral GT RS](https://github.com/JaronKBragg7337/spectral-gt-rs),
with a working windshield view; it is a fictional sports car, not a Challenger.
The motorcycle retains its chase camera.

The minimap sits at **top right**; the district stays below the top-left vitals.
Use **M** for the larger **Rochester World Map**,
then drag to pan, scroll to zoom, or select **Center on me**. **M** or **Esc** closes it.
Gameplay pauses only while this map is open. The nearby street remains a separate
top-of-screen label and distinguishes stacked road decks by elevation.

The map fills the viewport; status, controls and playtest shortcuts float above
it on translucent overlays. Click a destination to route along the game's
connected streets. The main map and minimap share the route, actual road
distance and a next-turn prompt. As you move it trims the part already
traveled. After a sustained wrong turn it recalculates from the current road.
The router connects compatible same-grade endpoints, respects the imported
one-way and authored lane directions, and doesn't connect two decks merely
because they share an X/Z point. It uses distance, not live traffic or
real-world signed turn restrictions.

An off-road pin can snap to a nearby road while keeping its original marker
and Dev travel location. If nothing connects, the pin remains without a
fake route or mileage. Pick **Playtest → I-490 Light Pilot** to select the known upper
deck at I-590/S-590; use **Clear** for the pin and guidance. Pan and zoom never
change the destination.

With **B** Dev Mode active and its other panels closed, select a pin and use
**Fast Travel (On Foot)**. This checks for a safe landing and leaves your vehicle
behind; land and stop first if mounted. The lighting pilot lands on the upper deck,
not the road below. To see it at night, open the Overworld console with backtick
and enter `clockset midnight`.

While mounted in Dev Mode, **Space** toggles flight, **R/F** changes altitude,
and **Shift** boosts. Turn off flight to land, or leave Dev Mode to return to
ordinary driving. In normal play **Space** remains the handbrake.

Ordinary paved roads keep the sedan and motorcycle on the road, including
crests on Allen Street and I-490. A real gap still lets the vehicle fall; the
controller does not invent a deck or pull the vehicle onto another level.
Natural off-road crests and intentionally authored jumps can launch a vehicle
when speed and real contact allow it. Give a paved jump its own collision body
in the `rochester_jump_surface` group; never mark a whole ordinary road or tile.
Launches keep their horizontal momentum. The sedan uses 9.81 m/s² and the
bike uses a deliberately heavier 14.5 m/s² gameplay gravity. There is no
normal-play jump button or midair forward thrust. Bike steering becomes
progressively shallower at speed. In normal play **Space** is a progressive
rear brake: it cuts power and limits the bike's cornering grip, while the
sedan can rotate into a slide. Opposite throttle applies the stronger service
brakes before reversing.

Water drag builds with wheel immersion and speed. The engine loses thrust
when the intake submerges; momentum and gravity continue, so a fast entry
carries farther than a slow one. Forward and reverse cannot drive a flooded
vehicle along the riverbed. In deep water **E** dismounts alongside the
current vehicle: the rider uses existing swimming, diving and breath controls
while the abandoned vehicle continues toward the physical bed. There is no
teleport, automatic return to a bank, or invisible shoreline barrier. The
intake heights and damping are archetype tuning, not measured vehicle specs.

Use **Esc** from Rochester to enter The Younger Scrolls or Vampirates. **Return to
Overworld** restores the Overworld checkpoint; use **I** to open the existing CyberGIRL
mini-game launcher. The apartment remains usable from the dedicated FestQuest title button.

## Streets and neighborhoods

The default West Main/Fitzhugh playtest is one bounded, four-approach streetscape:
smooth approaches, tapered edges, raised walkable sidewalks, painted crossings,
a street-name sign, and three night streetlights. The existing overpass pilot
reuses those same three light nodes when you're near it. Their stronger light
pools visibly reach pavement and sidewalks rather than merely glowing at the fixture.
Most road geometry is now generated from shared deck, junction and finish rules.
A normal stretch has roughly 2% fall to either edge; at joined mouths the crown
runs out and no hidden ribbon overlaps the solid junction surface. Compatible
short source pieces can share a junction approach. The packaged graph generates
1,210 automatic junctions in 345 tiles in addition to the authored West Main
junction. Near-collinear, sharply angled, folded, or too-short approaches retain
conservative fallback coverage. Grades on stacked interchanges remain approximate.

West Main × Fitzhugh now runs the [first traffic signal pilot](rochester-traffic-signals.md),
using the same stop line the road paints and a signal clock that survives tile
streaming. A protected conflicting movement is never admitted; the pilot does
not spawn traffic or enforce fines. [South & Broad](rochester-lane-use.md) adds an
authored left-turn lane and adjacent through/right lane; use **M → Playtest → South & Broad**
to inspect the paint and approach.

The city-core and east-side sidewalk profiles include Park and Oxford Street.
Concrete expansion joints follow the road rather than the world axes. On
supported rounded corners the sidewalk, curb and driveable junction share the
same port; a deliberately unresolved merge leaves its corner open. CC0 asphalt,
concrete, grass and dirt use mipmaps. Paint is part of the pavement shading, so
there is no overlapping paint collider. Markings and lanes are game profiles,
not a survey. Generated streetscape assets never imply municipal fixture positions.

**Editing a drivable junction:** With DEV TOOLS enabled, press **B**, **Tab**,
then **Roads**. West Main × Fitzhugh exposes the four approaches’ shared lane width,
markings, and a speed override (0 inherits, 5–85 MPH overrides). **Preview**
changes only the diagram. **Save My Draft** stores an
explicitly reloadable personal draft; other players and normal map loads ignore
it. In the Godot editor, **Save Roads to Core** writes the versioned project
asset. Leave and re-enter the map to drive that revision, without replacing a
collider under a moving vehicle. The surrounding imported roads keep their
original connections. Invalid files, mismatched import revisions and unsupported
topology edits fall back to the shipped geometry. This is *not* a map-wide
freehand road or parking-lot editor.

Other individual source roads can override their speed in
[rochester-speed-overrides.json](../../../ff27/data/rochester/rochester-speed-overrides.json).
In `mph_by_source_id`, use the NYS semantic road ID (as a string) and a whole
number 5–85; delete an entry to inherit. The file binds to the packaged road
digest, so a stale map will not silently repurpose a different ID.

Known zones inform the template palette, not exact reconstructions:
[official zoning](https://www.cityofrochester.gov/departments/neighborhood-and-business-development/zoning-map)
for use and mass, and the [City's 2019 corridor study, p. 28](https://www.cityofrochester.gov/sites/default/files/2025-11/2019%20Commercial%20Corridor%20Study%20FINAL.pdf#page=28)
for local character. Downtown gets Center City office and civic shells.
**M → Playtest → Park Ave Playtest** marks Park Avenue and Oxford Street, where houses with
gable roofs dominate the test lots alongside a small storefront pocket. These
are independently authored, deterministic game lots and building dimensions;
no City parcel, footprint, or zoning geometries are redistributed. Several
street-facing entries use an adapted [CC0 Poly Haven model](https://polyhaven.com/a/modular_urban_apartments_facade).

Each pilot lot is validated by its entire transformed footprint against roads,
sidewalk allowance, neighboring tiles, and reserved landmarks. The tile owns the
batched visuals and the matching solid shell collision. Structural shadow
casting follows video settings. Detailed windows get steady warm-white, cool-white
and occasional RGB panes at dusk and night without one light per window. Outside
those pilots, generic city blocks use
the same whole-footprint street clearance and solid shells, but remain simple
non-shadowing stand-ins. The separately authored Times Square Building
uses its Art Deco setbacks and four-fin skyline silhouette as landmarks, based on
the [City DRI brief, p. 11](https://www.cityofrochester.gov/sites/default/files/2024-10/Rochester%20DRI%20Application_Round%208.pdf#page=12)
and [building owner's gallery](https://www.timessquarebuilding.com/gallery-1);
it is an exterior game interpretation, not a measured survey. Other landmark
reservations still use placeholders.

The [South Avenue and East Broad pilot](rochester-south-broad-pilot.md) adds
versioned road controls, the aqueduct and river, and compiled frontage lots.

## Data and attribution

The packaged offline bootstrap was generated 2026-12-04 by
[the GIS extractor](../../../tools/build_rochester_slice.py). It uses:

* [USGS 3DEP Elevation ImageServer](https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer),
  public-domain U.S. government elevation data, resampled into a 16 m local grid.
* [NYS ITS Street and Address Maintenance](https://gis.ny.gov/streets-addresses) and the
  [NYS Streets street-segment layer](https://nysgeohub.ny.gov/arcgis/rest/services/Transportation/NYS_Streets/MapServer/5),
  distributed as CC0. Road surface meshes are derived from the public centerlines; no
  house addresses are imported. Interchange decks and lane widths are authored estimates.

The optional local [posted-limit catalog](../../../ff27/data/rochester/rochester-posted-limits.json)
includes eight individually reviewed downtown I-490 source IDs from three
[NYSDOT Posted Speed Limit](https://gis.dot.ny.gov/hostingny/rest/services/Roadways/RoadwayDataViewer/MapServer/2)
records checked 2026-12-04. It packages only those posted values, factual source IDs and
measures, no DOT geometry or DOT dataset. Both ends and the interior of each identified
same-direction line matched the named DOT event, with at most 0.01 m observed discrepancy
in sampled alignments. Coverage is deliberately sparse, expires when the road pack digest
changes, and neither implies city-wide limits nor captures temporary restrictions.
The NYS Streets [data dictionary](https://gis.ny.gov/system/files/documents/2023/07/streets_data_dictionary.pdf)
defines its separate `SPEED` field as average travel speed; the game does not treat it as posted.

The projected extent is 18.432 × 12.288 km in NAD83 / UTM 18N (EPSG:26918), centered
on easting 287550 and northing 4781100. The runtime subtracts the origin and uses
X east, Y elevation in meters, and −Z north. Placeholder blocks and simplified landmark
masses are generated in code; real building footprints and precise dimensions
were not imported. The ground scans are listed in the
[surface source record](../../../ff27/assets/rochester_surfaces/SOURCES.md). Game district regions are approximations and do not claim official
boundaries or cover all municipal neighborhoods. The main Genesee bridge and ramps need
an exterior/visual pass: road z-level tags describe topology, not measured deck elevations.
No runtime network request is involved.

Regenerate into a scratch directory with Python 3 and Pillow, inspect the new manifest
before replacing the checked-in pack, then rerun the scene checks below. The sources are
live and versioned by their publishers; regeneration is reproducible in procedure, not
necessarily byte-identical against a later upstream update.

```sh
python3 tools/build_rochester_slice.py /tmp/rochester.gis.gz
```

## Streaming proof and limits

256 m cells have a render mesh and road/terrain collider. A near ring (radius three cells)
loads one package per frame, and the one-cell wider retention ring prevents churn on the
seam; the vehicle brakes before entering a non-resident cell. A coarse distant terrain
mesh provides a horizon but is never used as collision. Road ribbons collide from above
only, so the underside of an overlapping ramp does not catch a vehicle on the through
carriageway. Render-only thickness, shoulders and painted edges improve the read of the
road deck without introducing new collision faces. Downtown and signed-road cells use
8 m geometry derived from the existing 16 m inputs, not denser surveyed data. Adjacent
8 m and 16 m cells share their terrain edge heights. Compatible shared road ports
use one lateral seam frame and exact shared grade even when their graphics are
built independently for adjacent tiles. At-grade shoulders are seated to the
actual local terrain triangles. Elevated spans have separate raised decks and
closed sides, with no inferred supports intruding into cross-traffic. The same conditioned terrain is used for
local visibility and ground collision. Code feathers small cuts into at-grade shoulders
without flattening elevated approaches; the far mesh is masked wherever near terrain
is resident. The known eastbound I-490 shoulder near I-590 is checked on the runtime
mesh. Solid bridge structures and surveyed deck elevations are outside this preview.

A scripted Xena run started each vehicle on the South Plymouth ramp and drove I-490
eastbound past I-590 toward Linden Avenue without repositioning the vehicle mid-drive.
At fixed 60 Hz and 300 simulated seconds per vehicle, the sedan covered 8.55 km and
the motorcycle 8.57 km. Both crossed 42 cells with a maximum of 64 resident packages
and zero collision-readiness vetoes. These are headless input-driven continuity checks
(28.39 and 27.87 wall-clock seconds with the conditioned terrain and accelerated
simulation), not a human playtest or a frame-time benchmark. Asynchronous builds, visible traffic continuity,
and Android/Steam Deck acceptance are unverified. Spatial traffic records, representations,
and collider allocation should remain separate from terrain-cell ownership.

With pinned Godot and prepared imports, use a scratch profile for each command:

```sh
test_root=$(mktemp -d)
mkdir -p "$test_root/data" "$test_root/cache" "$test_root/config"
FQ_CONTRACT_USER_ROOT="$test_root" XDG_DATA_HOME="$test_root/data" \
  XDG_CACHE_HOME="$test_root/cache" XDG_CONFIG_HOME="$test_root/config" \
  godot --headless --path . res://tools/verify_festquest_rochester.tscn
```

The short Rochester suite exercises both the South Plymouth ramp and the I-490/I-590
merge with both vehicles. Run `res://tools/verify_festquest_layer_split.tscn` with a separate scratch profile
to verify the Rochester → VR → Overworld round trips and the existing mini-game.
