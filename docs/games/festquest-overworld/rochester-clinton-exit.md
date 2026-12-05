# I-490 Exit 16, South Clinton Avenue

The WB approach has two through lanes to the left and a two-lane drop to its right. The EB carriageway does not have an Exit 16 branch. [Spring 2023 NYS ITS imagery](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer) shows one ordinary divider and two short-dot dividers on the WB approach between the Averill and Alexander overpasses. The short dots become two sides of a white chevron gore and an ordinary exit-lane divider; beyond the gore the mainline and the ramp each have one divider. The [NYSDOT directional inventory](https://gis.dot.ny.gov/hostingny/rest/services/Roadways/RoadwayData/MapServer/0) corroborates four approach lanes and a 3.749 m lane width (record 812) but does not label how those lanes are assigned.

## Stations and bounds

Use EPSG:26918, X = easting − 287550, Z = 4781100 − northing and normalized increasing-station (southeast) axis (0.46710628, 0.88420118). WB travel is opposite the axis. Take the GIS routing port (986.25, 788.80) as relative station zero.

| Control | Relative station |
|---|---:|
| Start of short-dot marking near the WB side of Averill | +85 to +110 m |
| Existing geographic ramp-routing port | 0 |
| Alexander Street crossing | −56 m |
| Painted gore tip | about −115 m |
| Physical branch mouth used by the joined pavement | −302 m |

The pavement seam is a game weld in the observed widening, not a surveyed bridge, legal sign placement, or exact survey of the first grass pixel at the gore. The heading, outline, and road graph are separate: this component does not relocate signed route 16 or move either overpass, and does not add a branch to EB. Recent construction after 2023 was not independently checked. No photo is distributed as an asset.

To reproduce the aerial measurements, request three [ArcGIS export](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer/export) crops with bboxSR=26918, imageSR=26918 and size=1500,1500: [288295,4780215,288695,4780615], [288080,4780440,288480,4780840], and [288515,4779920,288915,4780320]; rotate into the station frame above. Compare to [the corridor audit](rochester-i490-exit-scale.md).

The shared motorway-fork renderer owns asphalt, collision footprint and lane-specific marks through the mouth. The road pack owns legal routing and the prior grade model. The recipe fades into existing terrain and geometry outside the measured split; the rest of the ramp and nearby Goodman merges retain their own source rows.

## Verification

tools/verify_rochester_clinton_exit.tscn launches through the actual Overworld menu under a disposable FQ_CONTRACT_USER_ROOT. It checks two through lanes, two exit lanes, the exact shared seam, the Averill paint transition, route selection, and sedan movement along both branches. Pass -- sections-only after the scene path to skip the drives. tools/verify_rochester_motorway_fork.tscn checks the emitted pavement triangles for gaps and overlaps.

The runtime fixture verified 7.498 m of through paint width plus 7.498 m for the exit lanes (excluding the gore and shoulders), a 2.5 mm-or-smaller mouth-edge error, and both four-tile sedan routes. It checks handling and contact under scripted inputs, not human playability or bit-for-bit reproduction of post-2023 lane paint.
