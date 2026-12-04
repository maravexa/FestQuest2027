# Ordinary Rochester roads: vertical-curvature guard

The map has metre units: projected source x/z are UTM metres relative to
the Rochester origin. The HUD converts actual model metres per second to
mph; 140 mph is about 62.59 m/s. At that speed, gravity alone cannot
maintain contact over a smooth convex transit with radius below ~399 m
(ignoring suspension/dynamics). An apparently modest +6% / −6% profile
can launch a body at a sharp join; maximum grade and crest curvature
are different physical quantities. [FHWA's vertical-curve guide](https://highways.dot.gov/safety/speed-management/speed-concepts-informational-guide/chapter-4-engineering-and-technical)
describes why grades need a transition length.

## What changed

- The Exchange Boulevard and Brown Street I‑490 crests near the city
  were artifacts of draping topology tags over the 16 m bare-earth DEM.
  The corrected east/west profiles use pavement returns from USGS 3DEP
  and keep the Exchange and Brown lower roads independent. At Exchange,
  LiDAR eastbound rises about 3% through the reported candidate rather
  than changing from climb to descent; the two decks are around
  161.94/161.52 m over the roughly 155.20 m lower pavement. The Monroe
  ramp shares the newly measured 161.90 m westbound port; the other
  junctions remain tied to the existing game. At Brown, the two verified
  control heights are 161.97 and 160.83 m. Existing South Avenue bridge
  geometry, support and lower-ramp controls remain in use. The candidate
  coordinates are diagnostic, not the confirmed route of someone's drive.
- Away from such bridges and junctions, the offline bake selects short
  convex spikes on exact, zero-grade-tier road fragments. The curve
  matches the production approach height and slope at both ends. Windows
  are at least 17 m from either exact source port; the bake leaves
  unrelated intersecting streets alone and rechecks a 21 m exclusion for
  tagged upper/lower roads at runtime. Patches only engage on an exact
  named row and matching grade: no freeway/ramp/path links are created,
  no source terrain height field is recooked, and no existing measured
  or authored profile loses priority.
- Adjustment bounds are +0.30 / −0.72 m and sampled slopes are below 9.5%.
  The runtime checks the cubic's grade and curvature analytically before
  a cheap terrain-displacement check. The shared terrain, asphalt and
  collision samplers all consume the same fitted centerline. A gate
  rejects dubious fits rather than globally flattening hills. This is
  not a promise that real roads are tuned for 140 mph. Intentional jumps
  and off-road handling are separately defined.

Across the base and Charlotte packs, 360 of 363 candidate windows activate:
13.192 km of combined centerline, including 145 northern windows. The three
rejected windows were filtered by the runtime safety checks. Largest
sampled convex curvature across the accepted windows fell from 0.14147 to
0.01173 m⁻¹; greatest measured displacement was 0.630 m. At the Exchange
eastbound crest probe it fell from 0.07255 to 0.00011 m⁻¹, with a running
grade of 2.83–3.08%. These are scattered corrections, not a continuous route
or a count of surveyed streets. Existing unsampled/bad grade separators
(especially I‑390 approaches and other NY‑104/stacked ramps) remain
explicit targets for further measured alignment.

## Provenance and verification

The [USGS Central New York lidar project](https://usgs-lidar-public.s3.us-west-2.amazonaws.com/NY_FEMAR2_Central_3_2018/ept.json)
uses the collection identifier `_3_2018`; the flight date was 2019
([NOAA project metadata](https://www.fisheries.noaa.gov/inport/item/69414/full-list)).
Controls use nearby classification-2 road/terrain or classification-17
bridge returns, not unfiltered closest points. The observed ranges are
historical, not modern engineering certifications. Original anchors remain
at junctions when the adjoining course is not in the same repair.

```sh
python3 -B tools/bake_rochester_ordinary_alignment.py --check
python3 -B tools/bake_rochester_south_broad_pilot.py --check
python3 -B tools/bake_rochester_deck_repairs.py --check
godot --headless --path . res://tools/verify_rochester_ordinary_alignment.tscn
godot --headless --path . res://tools/verify_rochester_deck_repairs.tscn
scratch=$(mktemp -d)
FQ_CONTRACT_USER_ROOT="$scratch" XDG_DATA_HOME="$scratch" \
  godot --headless --path . res://tools/verify_rochester_broad_south.tscn
```
