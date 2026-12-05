# I-490 lane evidence: release gate and baseline

This is the **lane** gate for the [entire-highway release plan](../../plans/rochester-highway-generation-release.md), not a rendering screenshot, aerial-survey certification, or grade check. It evaluates both carriageways across the *shipped Rochester footprint*, not all of the interstate in New York. On Xena main at `471258c5` the gate is **not clear**.

| Exclusive native-strip category | Road length (both directions counted separately) |
| --- | ---: |
| Through-lane count and paint width agree within 0.20 m of a bound inventory record, outside a fork | 39.990 km |
| Bound ordinary section with paint-lane width outside tolerance | 2.995 km |
| Fork: reconcile through and auxiliary lanes with surveyed paint separately | 3.128 km |
| No directly bound directional inventory band at sampled station | 6.764 km |

The 11,929 rendered strips total 52.877 directional km; the 1,330 input road fragments total 52.873 km. Of the 46.109 input km with direct [NYSDOT RIS](https://gis.dot.ny.gov/hostingny/rest/services/Roadways/RoadwayData/MapServer/0) evidence, 7.615 km indicate two lanes, 31.908 indicate three, and 6.586 indicate four. Existing manually fitted corridor records may cover portions without an atlas binding; preserve those as a separate provenance, not as unverified new RIS matches.

**Independent findings (overlap, do not sum):**

- On 720 ordinary strips the lane width implied by the painted travel span differs from the registered lane width by more than 0.20 m: 2.287 km narrower, 0.707 km wider. Paint agreement alone does not prove a drivable or unpinched lane.
- On 825 ordinary strips (3.491 km) paved width measured normal to the segment differs by more than 0.50 m from lanes plus both official shoulders. Inventory is a comparison target, not proof that shoulders cannot legitimately taper.
- Outside forks on directly matched stations, zero extent was flagged for a different encoded lane count or for missing divider/edge shader flags. This is not proof of uninterrupted *visible* paint everywhere: clearance masks, clipping, conflicting layers and the 6.764/3.128 km classes need their own evidence.
- In particular, 14 cm fragments at a tile boundary next to a ramp can connect a legacy three-arm-mouth width directly to full inventory width. This produces a visually sharp width step without any inverted triangles. The width-step scan identifies these independently from inversion flags. A remedy should fit the full taper on a connected interval rather than reserve a handful of hand-authored points.
- The residual from a source centerline chord measures generator displacement only. It cannot prove lateral agreement with orthophotos. NYSDOT RIS gives lane facts; native lane semantics, footprint + orthophotos, and actual driven/visible output must be reconciled independently.

## Reproduce

Use pinned source Godot with an isolated disk-backed profile per project rules. Supply a JSON path to retain one record per strip (source ID, tile, location and station, official ID, lane counts/widths, shader flags, shoulder-inclusive width and issue reasons). Raw source polygons and the full generated report do not need to be in git.

```sh
godot --headless --path . res://tools/audit_rochester_i490_lane_truth.tscn -- /tmp/i490-lanes.json --require-clear
```

Omit `--require-clear` for a read-only census without failing on known findings. Strict mode must return nonzero until each flagged length has evidence or a separately validated exception. Never loosen the tolerances to certify the current result. Distances are binned by the actual emitted strip midpoint rather than rounding up entire official inventory records.
