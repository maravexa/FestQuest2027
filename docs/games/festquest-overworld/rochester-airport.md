# Rochester airport observatory

From the upper west end of the terminal, watch a regional jet land on 28 while another waits short of 22. Follow the first jet to the north apron, through its stand dwell and pushback, and back to 28 for departure. The second jet departs on 22, later returns on 22, and taxis via A to the other stand. Both move without player input. The observatory position and building heights are an artistic interpretation of the public viewing area. [ROC airport services](https://www.rocairport.com/services)

## Visiting in the overworld

Enter Rochester, open the map with M, and select **Playtest → KROC Observatory** to mark the public-side terminal entrance. The three runway strips appear on the city map and minimap. The existing street graph ends before the terminal. The marker supports the final approach on foot. Dev Build Mode also offers Fast Travel directly to the entrance. On foot, press E at the entrance to watch from the upper-west terminal, and press E again to return to the player camera.

## Running the standalone slice

Use Godot 4.7.2. From the checkout root run `python3 tools/run_kroc_airport.py`. Pass `--godot /path/to/godot` to select the binary. The launcher copies just the airport and its check into a temporary project. In an imported full FestQuest checkout, open `ff27/airports/kroc/observatory.tscn` and run the current scene. The first-person sightline follows the aircraft from a fixed terminal viewpoint. V cycles the observatory, overhead field view and aircraft-follow camera. T selects 1×, 4× or 16× speed. P pauses. The three on-screen buttons provide the same controls.

At 16×, the first gate arrival takes about 12 seconds from launch and the full repeating timetable takes 75 seconds. The module builds its own aircraft, terminal, pavement and markings with Godot primitives. It requires no asset download, marketplace account or network connection.

## Registration and sources

The runways use actual physical end coordinates from FAA NASR `APT_RWY_END.csv` and widths from `APT_RWY.csv`, filtered to `ARPT_ID=ROC`, cycle effective November 26, 2026. Projection reuses `project(lon,lat)` from `tools/bake_rochester_building_coverage.py` with the Rochester pack's EPSG:26918 origin (287550, 4781100). Airport primitives use metre offsets from the local graticule anchor 43°07′ N, 77°40′ W, which projects to game X/Z (−4499.19, 3877.47). [FAA NASR cycle and APT download](https://www.faa.gov/air_traffic/flight_info/aeronav/Aero_Data/NASR_Subscription/2026-11-26/#csv)

| Runway | Published size (ft) | End elevation by designator (ft) | Shipped DEM at the two ends (m) |
| --- | --- | --- | --- |
| 04/22 | 8,001 × 150 | 527.4 / 558.9 | 160.66 / 170.16 |
| 10/28 | 6,402 × 150 | 554.9 / 541.4 | 168.94 / 164.90 |
| 07/25 | 4,000 × 100 | 545.0 / 536.0 | 165.93 / 163.24 |

The drawing uses the full pavement length and offsets the 10 and 28 threshold marks by the published 298 and 600 feet. Taxiway animation control points were read from the graticule of the 913 × 1400 render of FAA diagram 00351AD. The five compound gray movement-area outlines in the original vector PDF supply the taxiway and apron pavement, including islands, curved edges, deicing areas and connecting spurs. The north apron, forked concourses, parallel taxiways, tower south of 07/25 and selected connectors establish the silhouette. Stands, hold positions and traffic timings are authored for play. Raw chart and imagery are external references. [FAA diagram, November 26–December 24, 2026](https://aeronav.faa.gov/d-tpp/2612/00351AD.PDF) · [FAA Rochester layout notes](https://www.faa.gov/flight_deck/roc)

The spring 2023 NYS aerial reference confirmed the forked concourses, public-side canopy, north apron and gate positions. The terminal exterior uses approximate measurements of visible features in a 1 m/pixel export, EPSG:26918 extent (282350,4777800) to (283950,4779000). Building heights and individual bridges are authored. No aerial pixels are redistributed. [NYS 2023 orthoimage service](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer) The county airport layer describes its data as intended for the primary viewer or purchaser. The prototype ships original modeled scenery. [NYS Monroe County orthoimagery](https://gis.ny.gov/monroe-county-orthoimagery-downloads) · [NYS building footprint provenance](https://data.gis.ny.gov/maps/a6bbc64e38f04c1c9dfa3c2399f536c4/explore) · [County airport layer terms](https://maps.monroecounty.gov/server/rest/services/Transportation/Transportation_Airport/MapServer/2/iteminfo)

## Simulation and verification

`traffic.gd` bakes rounded ground tracks once. Each aircraft has a repeating 1,200-second timetable. Sampling an absolute second locates a leg directly. Landing rolls decelerate, takeoff rolls accelerate, the nose keeps its heading while reversing off stand, and inactive off-map legs have no visible aircraft. The bounded two-flight timetable gives 22 a departure slot 12 seconds after the 28 arrival clears. It reserves the crossing for the returning aircraft's taxi across 10/28. This slice uses fixed slots and two dedicated stands. Additional flights will require an allocator for gates and crossing slots.

`runtime.gd` has no frame processing of its own. The host passes an absolute time and observer position to `present()`. Within 3 km of the airfield origin, it samples at presentation time. From 3 to 8.5 km, it updates positions at most once per simulated second during forward playback. Beyond 8.5 km it hides the layer and skips aircraft sampling. Reentry and rewinds restore the sampled state directly. The distant tier uses the same small aircraft meshes and intentionally steps once per second. It has no per-aircraft navigation or rigid-body physics.

Run `python3 tools/run_kroc_airport.py --check`. The check verifies three distances against FAA runway lengths, two complete cycles at quarter-second intervals, million-second-scale replay, position continuity, at least 40 m center separation when both aircraft are visible, protected runway bookings, gate dwell, culling, far sampling and rewind. Verification used Godot 4.7.2 and a private Mesa software-rendered display at 1100 × 680 to inspect all three views. Integration frame times, physical controller and touch-device behavior remain unmeasured.

## Native terrain, clock and streaming

The Rochester map samples its own 16 m DEM beneath every pavement triangle and grounded aircraft. A smooth inverse-distance residual passes through the six published end elevations. Runway paint follows the same profile, grounded jets face along the grade, and airborne tracks blend to runway altitude. The field rises about 9.6 m between ends 04 and 22. The standalone scene retains its flat preview ground.

The airport runtime derives simulation seconds directly from the persisted Rochester UTC and the existing cycle duration. The new-game phase is 22 seconds into the timetable. Pause, time edits and saved UTC reproduce aircraft state. Aircraft presentation evicts past 8.5 km. Pavement and terminal geometry load within 3.1 km and evict past 3.5 km. The public entrance and terminal shells use the normal map interaction and collision systems. Generated city buildings and greenery respect an authored airport clearance envelope.

White runway edges, green threshold rows, red end rows and blue taxiway lights use batched camera-facing points. Shared Rochester solar elevation drives their twilight fade. Displaced arrows, thresholds, designators, centerlines, aiming points on the two longer runways, and solid/dashed holding positions follow the grade. Fixture locations are procedural. The airport reuses the game's Poly Haven asphalt and concrete materials. [Rochester material credits](../../../ff27/assets/rochester_surfaces/SOURCES.md)

## Rebuild and native acceptance

With Poppler and Shapely 2.1 installed, run `python3 tools/bake_kroc_pavement.py 00351AD.PDF ff27/airports/kroc/pavement.bin.gz`. The source digest pins cycle 2612. The bake preserves chart cutouts, clips the polygons on a 24 m grid, and emits 5,721 triangles. The packed mesh is 28,746 bytes. It covers about 0.75 square kilometres of charted taxiway and apron surfaces.

On Linux with the pinned Godot binary, KWin and a GPU, run `FQ_AUDIT_GODOT=/path/to/godot bash tools/capture_kroc_world.sh`. It creates a private display, player profile and save slot. The check boots through the menus, selects the map waypoint, uses the developer travel control, enters and leaves the observatory, checks all six elevations, and verifies identical aircraft states after eviction and a production save/load. It captures the normal player sightline, a clear-weather overhead inspection and night lighting. The standalone continuity and clock check runs independently with `--check`.

HeimTasks feature #197 tracks the airport. The playable scope uses two scheduled flights and an exterior terminal. Further work includes additional routes and gate assignments, interiors, more detailed aircraft art, export smoke tests and performance measurements on target hardware.
