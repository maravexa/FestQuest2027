# Commodore Parkway and Penfield Road

This is the bounded #195 repair for the former isolated Commodore Parkway
loop. It is not a survey of all the surrounding streets.

## Evidence

- The [December 5, 2026 NYS Streets query](https://nysgeohub.ny.gov/arcgis/rest/services/Transportation/NYS_Streets/MapServer/5)
  gives an active two-way public stem, `481561442`. The original GIS
  included only the 20 pieces of A61 loop `481561441`. The
  [latest NYS aerial](https://orthos.its.ny.gov/arcgis/rest/services/wms/Latest/MapServer/export?bbox=295074,4779771,295142,4779839&bboxSR=26918&imageSR=26918&size=680,680&format=jpg&f=image)
  shows a short dead-end apron and no continuing paved loop through the
  woods. Keep the terminus at the published stem endpoint (7557.35, 1300.97);
  do not infer extra lines to nearby driveways.
- Restore the verified Commodore–Inwood links, the Lafayette/Washington/
  Clebourne continuation, and Penfield Road (C-269) to the exact two-way
  NY-96 junction (5918.11, 1884.62). Preserve NY-96, the freeway below,
  existing ramp directions and both existing Clebourne tails.
- The [NYSDOT structure register](https://gis.dot.ny.gov/hostingny/rest/services/Asset/NYSDOT_Structures/FeatureServer/0)
  identifies Penfield's two-span steel crossing as BIN **1048519**, 262 ft
  (79.86 m) long. The [state bridge aerial](https://orthos.its.ny.gov/arcgis/rest/services/wms/Latest/MapServer/export?bbox=293682,4779162,293842,4779290&bboxSR=26918&imageSR=26918&size=1000,800&format=jpg&f=image)
  shows the upper deck and independently routed freeway below. Forty
  upper-deck observations from the
  [2018 USGS 3DEP point cloud](https://usgs-lidar-public.s3.us-west-2.amazonaws.com/NY_FEMAR2_Central_3_2018/ept.json)
  are between 139.28 and 139.78 m NAVD88. The closest clear ground returns
  tie each end to its approaches. At the west Exit 22 approach, the
  frozen DEM placed the existing ramp mouth about 1 m low. Fit that exact
  68 m approach to its 29 sampled ground stations, keeping its upstream
  fork at the existing height.
- The nearby CSX bridge (BIN **7048520**) carries rail, not a second road.
  Where no road class-2 returns penetrate the short covered gap, join the
  two observed roadway entrances smoothly without creating new roadway
  connectivity at the tracks. This does not reconstruct the railway span
  or its headroom. Deck width and approach paint are game approximations;
  turn lanes, signal plans, and lane-level survey work are not claimed.

## Import and acceptance

The offline baker binds 64 road fragments across 24 public IDs before
any topology, junction, terrain, or routing index is built. The retired
pieces must all match their frozen ten-field signatures exactly or the
supplement is rejected without a partial removal. Bridge framing reuses
the normal survey-bound steel girder, pier and clearance pipeline.
The frozen inputs are stored under `tools/data/rochester-commodore-source.json.gz`;
`python3 tools/bake_rochester_commodore.py --check` reproduces the outputs.

The previous High auditor reported **36.84%** on the nonexistent loop.
The replacement road profiles peak at **6.525%** in the offline station
samples, including the changed span of the older exit ramp. These are
simulation measurements, not a DOT compliance or clearance certificate.
`tools/verify_rochester_commodore.tscn` checks live routing, road mesh and
collision, the existing lower freeway elevations, and the actual terrain
where the old loop appeared.

Production title-to-map verification measured **6.50%** maximum over 514
rendered road intervals, no elevation step at the four checked connections,
and **nine of nine** expected road ray contacts. Both route directions crossed the
upper bridge and the under-rail road without a legal turn onto the freeway at
the overpass. The two imported I-490 centerline elevations remained
133.555247 m and 134.247084 m. The corresponding upper deck elevations were
139.770 and 139.667 m.

The common framing generated 12 girder bays and a physical support. Its
existing 4.8 m game clearance guard declined eight candidate bays where full
framing would overlap the highway clearance envelope. The road and its
collision are continuous; this is not a full cosmetic framing reconstruction.
