# Monroe Avenue: I-490 lower carriageways

The exit-to-exit distance stayed unchanged. See [the corridor scale audit](rochester-i490-exit-scale.md) for directional anchors, source conventions, and the remaining lane-width gate.

## What changed

Fit both existing I-490 carriageways to exposed approach measurements from the bundled [USGS 3DEP](https://www.usgs.gov/3d-elevation-program) bare-earth grid (2018 NY_FEMAR2_Central_2018_D19, native 1 m resampled to 2 m); curve smoothly through the obscured crossing. This is a derived game profile, not newly surveyed pavement or a bridge-clearance survey. The correction tapers to the previous alignment at the edges of a 370 m window. It is enabled only for the full pair of matching NYS road courses, and disabled if an imported same-tier road joins inside the window. The two existing shared plan coordinates are crossings with NY-31 one level above; no at-grade ramp physically joins inside the fitted interval.

Pavement geometry, physics and GPS use the same course. The terrain samples the road underside and tapers the cut more tightly; nearby ramp and local road ground masks remain in place. The separate NY-31 deck and ramp elevations, routing topology, road widths, exits, speed and world scale are not changed.

## Verification on Xena

At westbound world (2129.23, 1238.80):

| Measure | Before | After | 2 m bare-earth reference |
| --- | ---: | ---: | ---: |
| Westbound crown, metres | 153.55 | 150.76 | 150.42 |
| Ground rise 45 m on the north side, from crown | +0.34 | +3.13 | +3.30 |
| Ground rise 45 m on the south side, from crown | +0.50 | +3.29 | +5.07 |

The south sample is **inside Field Street pavement** (1.6 m from NYS centerline 437635709). It is not exposed bank. Its independent road/ground envelope stays protected. Investigate Field Street and its ramp tie with a separate alignment, rather than lifting the terrain through an active surface. The unchanged NY-31 surface is not validated as an as-built deck from bare-earth data. The full corridor's combined design gate remains open, independent of this local correction.

Across 434 westbound fine-grid corridor stations, median crown minus ground fell from 0.52 m to 0.43 m, and the maximum from 3.13 m to 1.90 m. This is a remaining-corridor diagnostic, not an assertion that all sites have independent survey coverage.

For local physics and routing proof, use the Godot binary with an isolated data directory (not a launcher that forces a personal save directory):

```sh
qa=$(mktemp -d)
FQ_CONTRACT_USER_ROOT="$qa" XDG_DATA_HOME="$qa/data" \
  XDG_CONFIG_HOME="$qa/config" XDG_CACHE_HOME="$qa/cache" \
  godot --headless --path . res://tools/verify_rochester_monroe_cut.tscn
```
