# Rochester driving slice

From the full FestQuest title screen, select **Enter the Overworld**. The first run opens
the existing Character Creator; select **Start Game**. The spawn is downtown, just
north of I-490 near South Fitzhugh Street. Walk beside the sedan or motorcycle and
press **E**. Use **W/A/S/D** for throttle, steering, and brake/reverse, **Space** for the
handbrake, and **E** to exit once stopped. Drive west to South Plymouth Avenue for the
named eastbound ramp, or explore the cross-town road geometry. These are prototype vehicles,
not simulations of suspension, transmissions, or motorcycle balance. Scroll the wheel
to ease the occupied chase camera in and out. The HUD uses measured planar travel for its prominent **MPH** readout and a modest
speed-sensitive field of view without changing vehicle performance. The separate
**Map Limit** field is informational game data: it shows a posted value only for a
matched segment from the map snapshot, **Unknown** on unreviewed or ambiguous mapped
roads, and **Off road** where no mapped road surface matches. It does not enforce
limits, add fines, or represent live or legal navigation guidance.
Each occupied vehicle casts one forward light on the road.

In the sedan, press **V** (the remappable **Cycle Camera View** action) to
switch between chase and the left-seat cockpit view. Scroll in chase view to zoom;
switching back restores your previous chase zoom. Both cameras use the same driving
physics and speedometer. The current cockpit is part of the prototype car, not a
factory-accurate Challenger. The motorcycle retains its chase camera.

The top-left district strip and minimap sit below the full vitals stack and update in play. Use **M** for the larger **Rochester World Map**,
then drag to pan, scroll to zoom, or select **Center on me**. **M** or **Esc** closes it.
Gameplay pauses only while this map is open. The nearby street remains a separate
top-of-screen label and distinguishes stacked road decks by elevation.

Click the map to set a waypoint, or choose **I-490 Light Pilot** to mark the upper
westbound deck. The purple minimap marker gives a bearing and straight-line distance,
not street routing. **Clear Waypoint** removes it. Dragging still pans the map.

With **B** Dev Mode active and its other panels closed, select a pin and use
**Fast Travel (On Foot)**. This checks for a safe landing and leaves your vehicle
behind; land and stop first if mounted. The lighting pilot lands on the upper deck,
not the road below. To see it at night, open the Overworld console with backtick
and enter `clockset midnight`.

While mounted in Dev Mode, **Space** toggles flight, **R/F** changes altitude,
and **Shift** boosts. Turn off flight to land, or leave Dev Mode to return to
ordinary driving. In normal play **Space** remains the handbrake.

Use **Esc** from Rochester to enter The Younger Scrolls or Vampirates. **Return to
Overworld** restores the Overworld checkpoint; use **I** to open the existing CyberGIRL
mini-game launcher. The apartment remains usable from the dedicated FestQuest title button.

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
masses are generated in code; real building footprints, textures, and precise dimensions
were not imported. Game district regions are approximations and do not claim official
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
8 m and 16 m cells share their edge heights. The same conditioned terrain is used for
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
