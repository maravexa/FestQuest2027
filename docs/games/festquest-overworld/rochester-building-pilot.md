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
approximate. Outside the two pilot windows, generic shells stay visually simple
but now have road-clear footprints and streamed collision.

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

## Runtime and checks

A building must pass the full rotated lot-extent check against road segments
from all intersecting tiles, not a center-point check against one tile. The
check includes the road half width plus 4 m for the West Main sidewalk, its
fascia and placement margin, a separate check around the baked junction polygon,
the landmark reservations, and the spawn staging space. Clearance works in
plan view even at bridges, conservatively reserving the space below an elevated
road. Placement fails closed instead of moving a rejected lot onto another block.

Each resident building tile owns one static body with box shapes sized to the
visible building shells. Render draws use instanced hulls, details and gables
rather than an object/draw submission per window. Decorative details remain
noncolliding; near-tile residency owns the colliders, so they are removed with
the shells. Pilot shells and gables respect the usual Object Shadows setting instead
of enabling global shadows or adding a light per building. Generic city blocks
share one static body of simple boxes per resident 256 m tile, capped at 36
placement attempts; no shadow load is added for those basic silhouettes.

Run the production boot, clearance, collision, and residency proof in a
disposable profile with `res://tools/verify_festquest_rochester_buildings.tscn`.
