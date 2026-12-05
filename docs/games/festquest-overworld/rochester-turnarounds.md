# Rochester Cul-De-Sacs

The Rochester road graph does not identify turning circles. A normal dead end
still ends normally. The four source-confirmed paved bulbs below get a single
filled asphalt turnaround and a continuous curb and sidewalk around the outside.
This is not an inventory of all cul-de-sacs, a survey of existing sidewalks, or a
claim that every real-world turnaround uses this design. Retain real islands or
an unusual geometry for separate source review rather than applying this template.

| Source street ID | Street | Measured stem / bulb width | World terminal X, Z |
| --- | --- | --- | --- |
| 437616152 | Candlelight Drive | 10.68 / 24.47 m | −2338.65, −6683.98 |
| 437612538 | Sheppler Street | 7.28 / 18.80 m | −1126.63, −8024.38 |
| 437608745 | North Lemoyn Avenue | 10.64 / 23.76 m | −379.91, −10746.37 |
| 437629783 | Berwick Road | 7.80 / 24.08 m | 5850.52, −525.84 |

The production network admits each record only at the exact, same-grade,
one-leg terminal. Real intersections claim their approaches first. The existing
junction code trims the stem and welds its two curb edges to the bulb using
identical vertices. The map uses the same asphalt triangles for render, collision
and the offline terrain clearance bake. The ordinary junction sidewalk builder
takes the same perimeter, so there is no separate circular mesh cutting into
the road or a grass ring remaining in the center. This change does not move the
source route, insert a new driving loop into navigation, or alter other road ends.

## Playtest

On the Rochester map, choose **Playtest → Sheppler Street · Cul-de-sac**.
With Dev Mode enabled, click the map pin and confirm Fast Travel. You land on
the street about 22 m before the bulb. The native Godot pin test enters from
the production menu, selects the marker, confirms travel, waits for nine
resident cells and raycasts the landing to the actual Sheppler Street deck:

`res://tools/verify_rochester_cooked_bench_pins.tscn -- --sheppler-turnaround`

## Evidence and How to Extend

Use the City of Rochester's [municipal pavement layer 73](https://maps.cityofrochester.gov/arcgis/rest/services/BaseMaps/ROC_Streets_BaseMap/MapServer/73)
and [pavement outside city layer 74](https://maps.cityofrochester.gov/arcgis/rest/services/BaseMaps/ROC_Streets_BaseMap/MapServer/74).
Download their complete `query` responses into scratch, requesting polygon
geometry with `outSR=26918`. Fetch IDs first and page if a response is truncated;
merge complete feature batches in the same ArcGIS JSON shape. The inspected
snapshot returned 818 features on layer 73 and one multipart feature on layer
74. Input polygons and imagery are inspection references, not runtime assets.

```sh
python3 -B tools/audit_rochester_turnarounds.py \
  "$scratch/city-73-pavement.json" "$scratch/city-74-pavement.json" \
  --output "$scratch/turnaround-candidates.json"
```

The review script joins road ends to the measured layer, checks both shoulder
distances over several stations and rejects an outline that does not close past
the widened pavement. It reported four named candidates across 75,823 bundled
road rows. Review accepted candidates against the [NYS spring 2023 aerials](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer)
in the same projection before adding controls to
`ff27/data/rochester/rochester_turnaround_records.gd`. If pavement coverage or
topology is missing, leave the terminus unmodified until a better source is
available. The screen is intentionally conservative and does not count
nonstandard or undocumented bulbs.

For reproducibility, SHA-256 of the two source snapshots:

- Layer 73: `d04c022201962574ee88270ecda00c5c3b989243cfd9a6de9022f71f412c7f46`
- Layer 74: `e4f3e286c4b73784ea314fd5c855e7d05f3d9ee4eb3067130ab29f78d359ed9d`

Use `tools/verify_rochester_culdesacs.tscn` with the pinned Godot and a disposable
profile. It checks the actual map's compiled mesh: all four centers, no duplicate
tile ownership, exact mouth vertices, sub-metre subdivision, and the continuous
sidewalk and curb ribbons. Rebuild all three pavement seat and cooked ground
tiers for changes that affect the road footprint. Verify a rendered and
collidable high-tier stream before release.
