# Rochester highway cross-sections

Rochester's imported Interstate road strips used a 5.1 m symmetric game
half-width and painted two same-direction lanes throughout. The
[NYSDOT Roadway Inventory](https://gis.dot.ny.gov/hostingny/rest/services/Roadways/RoadwayData/MapServer/0)
publishes separate primary/reverse travel lane counts, lane widths and
shoulder widths. The Erie/Brown approaches illustrate why direction and
station matter: I-490 near Exchange has four 12-ft lanes per carriageway;
other parts of the road have three or two. A known corridor-wide count
must not be assumed from one bridge or interchange.

| Route | Bound directional distance / imported directional distance |
| --- | ---: |
| I‑490 | 46.11 / 52.87 km |
| I‑390 | 19.40 / 21.27 km |
| I‑590 | 13.41 / 16.88 km |
| NY 390 | 12.84 / 27.54 km |
| NY 590 | 10.13 / 16.25 km |

The pack binds 2,425 exact NYS Streets rows across the base and north
tile sets. Distances count each directional strip once, not center-of-
corridor mileage or painted ramp lengths. Matched mainline sections
carry inventory lane counts. NY 390/590 sometimes publish directional
counts and widths on a common inventory axis; only bounded, heading-
compatible matches receive those data. Where the survey match is weak,
an interchange ramp is too close, or the corridor leaves known coverage,
the previous width and count remain in effect. Lane counts on individual
ramps were not inferred from the mainline.

## Geometry and paint

- Binding uses existing road identity, endpoints, both grade tags and
  travel direction. It does not split or reroute roads or alter surveyed
  grade/elevation. The bridge/road collision consumes the same rendered
  cross-sections. Width changes preserve an exact same-grade cross-tile
  seam and taper into a merge's original mouth. Opposing carriageways
  do not get widened into one another; measured width alone is not a
  license to ignore the available median.
- Reported travel width and shoulder width are converted from feet.
  Unknown widths use a 12-ft default and missing shoulders use 2 ft
  inside / 6 ft outside. These fallbacks are not surveys. Shoulder
  constraints and lane-center offsets near the median are modeled from
  nearby geometry. A mapped parallel same-grade ramp can limit outer
  shoulder pavement before a merge. Exact gore striping or individual
  intersection signs are not attributed to the inventory.
- Paint uses the existing distance-based shader. Solid yellow denotes
  the driver's left edge, solid white denotes the right edge, and white
  dashes separate moving lanes (the road is still one-way). This follows
  the applicable [MUTCD marking conventions](https://mutcd.fhwa.dot.gov/kno_11th_Editionr1.htm)
  without representing the game as a surveyed traffic-control product.
  Geometry and existing world-station phase are shared with collision;
  no new per-lane shader, decal or scene node is required.

Source: bounded NYSDOT RIS query inspected December 4, 2026. Inventory
records can change and do not guarantee current construction or
as-built dimensions. Only derived road bindings ship. To check the
exact bake, use the pinned official JSON response. The included SHA‑256
identifies the canonical route geometry and attributes of the source,
rather than constant response byte formatting. The bake supports fetching
a fresh comparison copy explicitly.

```sh
python3 -B tools/bake_rochester_highway_lanes.py --inventory /tmp/ris-rochester.json --fetch
python3 -B tools/bake_rochester_highway_lanes.py --inventory /tmp/ris-rochester.json --check
godot --headless --path . res://tools/verify_rochester_highway_lanes.tscn
```

Absent or low-confidence inventory still needs a reviewed mapping.
Preserving bounded road geometry takes precedence over drawing a claimed
lane beyond a real pavement envelope. Existing adjacent-rail clearances
are gameplay constraints, not real-world engineering approvals.
