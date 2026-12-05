# Monroe Avenue: I-490 lower carriageways

The exit-to-exit distance stayed unchanged. See [the corridor scale audit](rochester-i490-exit-scale.md) for directional anchors, source conventions, and the independently audited lane geometry.

## Initial lower-carriageway repair

Fit both existing I-490 carriageways to exposed approach measurements from the bundled [USGS 3DEP](https://www.usgs.gov/3d-elevation-program) bare-earth grid (2018 NY_FEMAR2_Central_2018_D19, native 1 m resampled to 2 m); curve smoothly through the obscured crossing. This is a derived game profile, not newly surveyed pavement or a bridge-clearance survey. The correction tapers to the previous alignment at the edges of a 370 m window. It is enabled only for the full pair of matching NYS road courses, and disabled if an imported same-tier road joins inside the window. The two existing shared plan coordinates are crossings with NY-31 one level above; no at-grade ramp physically joins inside the fitted interval.

Pavement geometry, physics and GPS use the same course. The terrain samples the road underside and tapers the cut more tightly; nearby ramp and local road ground masks remain in place. That initial repair did not move the separate NY-31 deck or ramp elevations. The follow-up below supersedes the old upper heights; neither pass changes routing topology or world scale.

## Initial lower-road measurements on Xena

At westbound world (2129.23, 1238.80):

| Measure | Before | After | 2 m bare-earth reference |
| --- | ---: | ---: | ---: |
| Westbound crown, metres | 153.55 | 150.76 | 150.42 |
| Ground rise 45 m on the north side, from crown | +0.34 | +3.13 | +3.30 |
| Ground rise 45 m on the south side, from crown | +0.50 | +3.29 | +5.07 |

The south sample is **inside Field Street pavement** (1.6 m from NYS centerline 437635709). It is not exposed bank. The south figure above is historical, not an exposed-bank acceptance target. The follow-up measured the street itself, rather than lifting the entire embankment to match a misclassified probe.

Across 434 westbound fine-grid corridor stations, median crown minus ground fell from 0.52 m to 0.43 m, and the maximum from 3.13 m to 1.90 m. This is a remaining-corridor diagnostic, not an assertion that all sites have independent survey coverage.

## Field Street and upper Monroe landing

The NYS centerlines label the Field Street / NY-31 junction as relative tier zero. That is a connectivity tag, not proof the street is on the ground. The [2018 USGS classified point cloud](https://usgs-lidar-public.s3.us-west-2.amazonaws.com/NY_FEMAR2_Central_3_2018/ept.json) has **101 bridge-deck returns** at that exact junction, median 156.26 m. The old game crown was 151.66 m and plunged about 35% from the adjoining span. The lower freeway already occupied its correct grade.

The six coupled courses fit NY-31, Field Street and four ramp approaches against [125 classified observations](../../../tools/data/rochester-monroe-field-lidar.json). Only consecutive ground observations can seat the terrain; measured bridge-deck bands never backfill the underpass. The bake pins same-tier ports and binds every fitted segment to its source ID and elevation tier. An unseen ramp change must be reviewed on re-import. The simplified crown may sit a few centimetres above a lidar median; the data is historical, not current as-built clearance.

| Native validation | Previous crown | New crown | 2018 median |
| --- | ---: | ---: | ---: |
| Field / Monroe shared landing | 151.66 m | 156.26 m | 156.26 m, deck |
| Monroe over I-490 WB | 157.38 m | 156.69 m | 156.61 m, deck |
| Monroe over I-490 EB | 155.13 m | 156.48 m | 156.40 m, deck |
| Exposed Field St at (2134.82, 1281.82) | 154.39 m | 155.58 m | 155.45 m, ground |

The exposed Field Street terrain seat is 155.26 m. The steepest of the six upper curves is 4.93%; the lower freeway remains at 2.26% maximum within its fit. Five streamed physics rays hit the matching pavement on both carriageways, both upper crossings and Field Street. Deck-top separation of 5.97 / 5.75 m is **not** signed vehicle clearance.

For local physics and routing proof, use the Godot binary with an isolated data directory (not a launcher that forces a personal save directory):

```sh
qa=$(mktemp -d)
FQ_CONTRACT_USER_ROOT="$qa" XDG_DATA_HOME="$qa/data" \
  XDG_CONFIG_HOME="$qa/config" XDG_CACHE_HOME="$qa/cache" \
  godot --headless --path . res://tools/verify_rochester_monroe_cut.tscn
```
