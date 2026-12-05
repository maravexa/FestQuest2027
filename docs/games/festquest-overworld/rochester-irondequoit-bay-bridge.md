# NY-104 Irondequoit Bay Bridge

The vertical correction remains the signed, two-course 2018 USGS 3DEP fit.
This pass adds the bridge that carries those surfaces, not a new grade model.

| Element | Implemented basis |
| --- | --- |
| Six lanes, three in each direction | NYSDOT RIS directional attributes, bound to the two existing source centerlines by the shared highway lane/paint compiler. Main deck travel lanes are 13.3 ft (4.054 m); adjacent 12 ft (3.658 m) lanes and 10 ft (3.048 m) outside shoulders remain where supported by the inventory. |
| Narrow bridge median | One physical concrete parapet separates the two otherwise independent roadway planes. Exterior concrete rails use the normal bridge-edge renderer and colliders. |
| Steel deck trusses and piers | The original NYSDOT design and inspection photos support a continuous steel deck-truss family, ten concrete pier lines, the center arch and paired half-arches. Fitted station placement and member dimensions are recreation art, not surveyed engineering dimensions or clearance certification. |
| Water appearance | The 2025 US Census main Irondequoit Bay polygon underlies a visual-only surface using the existing waterfront water material. No terrain cut, invented bathymetry, or changes to swim/boat rules. Pier feet follow the actual terrain currently present in the game, not an underwater survey. |

The public [NYSDOT RIS layer](https://gis.dot.ny.gov/hostingny/rest/services/Roadways/RoadwayData/MapServer/0)
reports a shared inventory axis through the bridge. It records zero outside
shoulder on most of the central deck; an isolated 10-ft shoulder record
(OBJECTID 6969) is overridden by the uninterrupted section visible in the
[official NYS aerial](https://orthos.its.ny.gov/arcgis/rest/services/wms/Latest/MapServer/export?bbox=293720,4787250,294620,4787750&bboxSR=26918&imageSR=26918&size=1800,1000&format=jpg&f=image).
The compiler fits the lane envelope to the local distance between opposing
NYS Streets centerlines instead of overlapping the median. Neighboring merge
mouths continue to use the existing endpoint width/seam rules.

The [NYSDOT inspection announcement](https://www.dot.ny.gov/portal/page/portal/news/press-releases/2012/2012-06-07)
and its [contract inspector's primary field report](https://vertical-access.com/wp-content/uploads/2019/06/Irondequoit-Bay-Bridge.pdf)
support steel and concrete construction. The [AISC 1971 award record](https://www.aisc.org/globalassets/nsba/prize-bridge-brochures/1971prizebridgebrochure.pdf#page=25)
provides the contemporary geometry reference. The waterline comes from
[2025 Monroe County TIGER/Line AREAWATER](https://www2.census.gov/geo/tiger/TIGER2025/AREAWATER/tl_2025_36055_areawater.zip),
HYDROID 11015481916428, reprojected to the same game coordinates as the
road. The distinct [Dewitt Road missing crossing](rochester-road-evidence-dewitt.md)
is not added by this bridge work.

## Repeatable checks

- `python3 tools/bake_rochester_bay_lanes.py --check` verifies the exact-source lane table from the pinned RIS export.
- `python3 tools/bake_rochester_bay_waterline.py --census <Census ZIP> --check` verifies the shoreline data.
- `godot --headless --path . res://tools/verify_rochester_bay_bridge.tscn` validates lane widths, active independent profiles and tile-owned pier/rail plans.
- `FQ_ROAD_AUDIT_BAY=1 FQ_ROAD_AUDIT_SKIP_DRIVE=1 tools/capture_rochester_road_audit.sh` captures both landings and the trusses with native streamed geometry and physics.

On Xena's High Forward+ run, the bridge visibly carried all six painted
lanes, the exterior parapets and shared median, and the trusses and pier
lines over the mapped bay surface. Native physics hit six lane centers, four
barrier rays, and a concrete pier. The two independent deck contact rays
were within 0.152 m of the USGS samples. Emitted wheel-track grade across the
main deck peaked at 0.96%; the optional wider approach crown is steeper, up
to 4.47% on one outside wheel track. Both direct roughly 700 m routes remain
navigable in their legal directions.
