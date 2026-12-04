# Rochester airport observatory

From the upper west end of the terminal, watch a regional jet land on 28 while another waits short of 22. Follow the first jet to the north apron, through its stand dwell and pushback, and back to 28 for departure. The second jet departs on 22, later returns on 22, and taxis via A to the other stand. Both move without player input. The observatory position and building heights are an artistic interpretation of the public viewing area. [ROC airport services](https://www.rocairport.com/services)

## Running the slice

Use Godot 4.7.2. From the checkout root run `python3 tools/run_kroc_airport.py`. Pass `--godot /path/to/godot` to select the binary. The launcher copies just the airport and its check into a temporary project. In an imported full FestQuest checkout, open `ff27/airports/kroc/observatory.tscn` and run the current scene. The first-person sightline follows the aircraft from a fixed terminal viewpoint. V cycles the observatory, overhead field view and aircraft-follow camera. T selects 1×, 4× or 16× speed. P pauses. The three on-screen buttons provide the same controls.

At 16×, the first gate arrival takes about 12 seconds from launch and the full repeating timetable takes 75 seconds. The module builds its own aircraft, terminal, pavement and markings with Godot primitives. It requires no asset download, marketplace account or network connection.

## Registration and sources

The runways use actual physical end coordinates from FAA NASR `APT_RWY_END.csv` and widths from `APT_RWY.csv`, filtered to `ARPT_ID=ROC`, cycle effective November 26, 2026. Projection reuses `project(lon,lat)` from `tools/bake_rochester_building_coverage.py` with the Rochester pack's EPSG:26918 origin (287550, 4781100). Airport primitives use metre offsets from the local graticule anchor 43°07′ N, 77°40′ W, which projects to game X/Z (−4499.19, 3877.47). [FAA NASR cycle and APT download](https://www.faa.gov/air_traffic/flight_info/aeronav/Aero_Data/NASR_Subscription/2026-11-26/#csv)

| Runway | Published size (ft) | End elevation by designator (ft) | Shipped DEM at the two ends (m) |
| --- | --- | --- | --- |
| 04/22 | 8,001 × 150 | 527.4 / 558.9 | 160.66 / 170.16 |
| 10/28 | 6,402 × 150 | 554.9 / 541.4 | 168.94 / 164.90 |
| 07/25 | 4,000 × 100 | 545.0 / 536.0 | 165.93 / 163.24 |

The drawing uses the full pavement length and offsets the 10 and 28 threshold marks by the published 298 and 600 feet. Taxiway control points were read from the graticule of the 913 × 1400 render of FAA diagram 00351AD. The north apron, forked concourses, parallel taxiways, tower south of 07/25 and selected connectors establish the silhouette. Stands, hold positions and traffic timings are authored for play. Raw chart and imagery are external references. [FAA diagram, November 26–December 24, 2026](https://aeronav.faa.gov/d-tpp/2612/00351AD.PDF) · [FAA Rochester layout notes](https://www.faa.gov/flight_deck/roc)

For a later exterior art pass, compare the Rochester, Chili and Gates orthoimagery tiles and check individual footprint source attribution before including any geometry. The county airport layer describes its data as intended for the primary viewer or purchaser. The prototype ships original modeled scenery. [NYS Monroe County orthoimagery](https://gis.ny.gov/monroe-county-orthoimagery-downloads) · [NYS building footprint provenance](https://data.gis.ny.gov/maps/a6bbc64e38f04c1c9dfa3c2399f536c4/explore) · [County airport layer terms](https://maps.monroecounty.gov/server/rest/services/Transportation/Transportation_Airport/MapServer/2/iteminfo)

## Simulation and verification

`traffic.gd` bakes rounded ground tracks once. Each aircraft has a repeating 1,200-second timetable. Sampling an absolute second locates a leg directly. Landing rolls decelerate, takeoff rolls accelerate, the nose keeps its heading while reversing off stand, and inactive off-map legs have no visible aircraft. The bounded two-flight timetable gives 22 a departure slot 12 seconds after the 28 arrival clears. It reserves the crossing for the returning aircraft's taxi across 10/28. This slice uses fixed slots and two dedicated stands. Additional flights will require an allocator for gates and crossing slots.

`runtime.gd` has no frame processing of its own. The host passes an absolute time and observer position to `present()`. Within 3 km of the airfield origin, it samples at presentation time. From 3 to 8.5 km, it updates positions at most once per simulated second during forward playback. Beyond 8.5 km it hides the layer and skips aircraft sampling. Reentry and rewinds restore the sampled state directly. The distant tier uses the same small aircraft meshes and intentionally steps once per second. It has no per-aircraft navigation or rigid-body physics.

Run `python3 tools/run_kroc_airport.py --check`. The check verifies three distances against FAA runway lengths, two complete cycles at quarter-second intervals, million-second-scale replay, position continuity, at least 40 m center separation when both aircraft are visible, protected runway bookings, gate dwell, culling, far sampling and rewind. Verification used Godot 4.7.2 and a private Mesa software-rendered display at 1100 × 680 to inspect all three views. Integration frame times, physical controller and touch-device behavior remain unmeasured.

## Overworld handoff

1. Bring the local airport commit onto an integration branch after the road changes settle. The production entry point is `ff27/scenes/maps/map_fq_rochester.tscn`. Mount the airport runtime and scenery at the registered X/Z origin. The standalone `observatory.gd` owns a demo camera, light, UI and clock. Use the existing map's equivalents in gameplay.
2. Replace the demo's flat field slab with terrain-conforming pavement, terminal foundations and the same ground-height function for grounded aircraft. `rochester_load_data.gd::dem_height` bilinearly samples the shipped 16 m grid. At the six runway ends, sampled terrain is within 0.20 m of the published elevations converted to metres. The main runway ends differ by about 9.6 m, so a single plane at airport elevation would visibly float or clip. Preserve absolute height along final approach and climb when terrain streaming ends.
3. Give a single overworld owner responsibility for calling `present()`. Anchor phase to persisted Rochester UTC from `day_night_cycle.gd`, allowing for its accelerated sky clock. For a fixed default daylight-cycle duration D seconds, converting elapsed game UTC to elapsed airport seconds with D/86400 preserves real-time aircraft speed at 1×. Verify pause, developer clock edits, midnight, save/load, and stream-out/reentry against the integrated clock. Use the existing video profile and scene lifecycle for drawing distance.
4. Verify the upper-west terminal sightline and airfield scale in the driving build, including grade transitions and the intersection hold. Compare versions from the same saved time and position. Profile the existing world with the airport loaded and culled. Then refine concourse placement and taxi curves against imagery and extend traffic or exterior detail as needed.

HeimTasks feature #197 under FestQuest Rochester epic #192 tracks the integration.
