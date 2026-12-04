# South Avenue and East Broad Corridor Pilot

Use the ordinary Rochester Overworld on Xena. From the default West Main
spawn, use the map to mark the east–west river crossing immediately south of
East Main. Follow it east along East Broad (NY 31) to South Avenue. The separate
highway portion is farther south: South Avenue passes **below** the I‑490
mainline and then **above** the eastbound feeder. Do not take a raised road as
permission to turn onto a crossing at the same X/Z.

## What the pilot proves

- The selected NYS Streets routes have one versioned correction manifest.
  Source row/crossing grade and input digest constrain its scope. Fitted
  elevation feeds paved strips, collisions, approaches, junction/speed lookups
  and the footprint used by the pilot's buildings.
- Art and gameplay agree on which roads and supports exist. The Broad landmark
  models seven masonry arches under an upper roadway, with founded piers and
  abutments. The feeder and mainline remain independent usable grade layers,
  rather than volume-filled road ribbons.
- The City zoning labels inform two frontage character types. Authored game
  plots face the real road; they are checked against the compiled road,
  sidewalks, junctions and structure reserves. A municipal parcel survey is
  not bundled. The 16 accepted lots do not constitute metropolitan coverage.
- The bounded visible Genesee surface follows USGS [NHDPlus HR NHDArea](https://hydro.nationalmap.gov/arcgis/rest/services/NHDPlus_HR/MapServer/8)
  reach `120006547`, cross-checked against Rochester's river mapping. A small
  positive render offset avoids fighting the coarse terrain mesh. It
  suppresses generated buildings and plants inside the same polygon. This is
  a scenery reach, not city-wide shoreline, water physics or swimming support.

Roadway elevation controls use [USGS 3DEP lidar](https://usgs-lidar-public.s3.us-west-2.amazonaws.com/NY_FEMAR2_Central_3_2018/ept.json);
available returns are dated observations. A lower ramp obscured by a bridge is
interpolated from visible approaches. The [state inventory](https://gisportalnyqa.dot.ny.gov/hostingny/rest/services/NYSDOT_Structures/MapServer/0)
distinguishes the masonry aqueduct, its upper roadway and the separate
subway span. None of the game clearances are engineering certification.

The drivable bridge is a deliberate existing-world baseline, not a claim about
what roads will be open on the game's August 2027 start date. Rochester's
[Aqueduct Reimagined program](https://www.cityofrochester.gov/departments/department-environmental-services-des/roc-riverway)
envisions removing the upper vehicle deck. If that variant is modeled, update
the route access and bridge together, instead of leaving drivable invisible
geometry.

## Acceptance evidence on Xena

At no more than one metre between centerline samples, over the full 1.58 km
of converted source paths including the transitions to untouched roads:

| Path | Imported worst grade | Pilot worst grade |
| --- | ---: | ---: |
| East Broad / NY 31 | 62.88% | 4.02% |
| South Avenue | 28.96% | 7.55% |
| South Avenue to I-490 eastbound | 18.00% | 5.87% |
| I-490 eastbound deck | 53.54% | 8.20% |
| I-490 westbound crossing | 49.89% | 5.83% |

These are game profiles. The two South Avenue ramp surfaces are separated
by 6.01 m at the shared plan-view point; physics queries separately strike
the upper and lower road. The parcel checks found zero conflicts with 189
nearby projected production road, curb or sidewalk triangles.

The 1080p virtual-display streaming stress move followed 684 m from the
South Plymouth ramp onto I-490 at 110 mph, crossing four resident tile
centres with **zero frames missing the current collision tile**. The
post-change presentation p95 was 25.75 ms, versus 25.73 ms in the baseline
run. Six intervals exceeded 33 ms. This is a camera/streamer stress probe,
not a claim about cornering or a steady 60 FPS. No citywide performance claim
follows from this report.

With normal 60 Hz physics in the real rides, all five cutoffs were reached
with zero missing tiles. Presentation p95 was 20.4 ms on the feeder and
33–37 ms on the East Broad/South Avenue drives. Downtown does not meet the
proposed ~22 ms goal yet. Treat it as a correctness and art pilot; profile
the residual downtown pacing before rolling the density out city-wide.

## How to verify

1. Run `res://tools/verify_rochester_broad_south.tscn` with the repository's
   pinned Godot in a disposable profile. It tests native scene loading,
   elevations, collision-layer separation, pier foundations, river exclusions
   and five real sedan/motorcycle drive segments.
2. Run `res://tools/verify_festquest_rochester_corridor_parcels.tscn` to check
   deterministic lot placement, the hash/epoch guard, street-facing facades,
   visible and collision ownership, and projection against native meshes.
3. On Xena, run `tools/capture_rochester_road_audit.sh --corridor` for repeatable
   street, under-bridge and frontage views, and `--corridor-drive` for real
   driving views and timings. The harness sets up a private virtual display
   and uses a fresh save. Set `FQ_AUDIT_GODOT` to the pinned binary. Native
   present intervals include compositor/CPU time and are not bare GPU time.

This is a single corridor pilot. Remaining network grades, traffic, wider
regional expansion, faithful blocks outside the pilot, and broader editor
frontends are later work. See [ADR 0218](../../architecture/decisions/0218-rochester-corridor-and-frontage.md).
