# Clinton / Byron ramp destination and road mesh

Separate from the I-490 through deck and the Clinton pedestrian bridge,
the westbound Exit 16 route reaches a four-arm surface node near X 708.30,
Z 494.80. The [NYS 2023 aerial](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer)
shows two closely parallel northern approaches: the southwestbound ramp
entering from its separated structure and the outbound northbound NY 15.
The west leg is Byron, joined to two-way South Clinton to the southeast.
NYS Streets models Byron's two channels as one two-way edge. This patch
does not change the source graph, pavement centerline or routing rules.

The [Monroe County signal list](https://www.monroecounty.gov/files/dot/pdfs/2026-09-19%20Signals%20List%20for%20MCDOT%20Website-Sorted%20by%20Municipality.pdf)
identifies this intersection as signal 245, Byron Street and Clinton Avenue
South. OpenStreetMap corroborates signal approaches on
[Byron](https://www.openstreetmap.org/node/5654053155), the
[ramp](https://www.openstreetmap.org/node/5654053158), and
[South Clinton](https://www.openstreetmap.org/node/14255983918),
plus a [south-leg crossing](https://www.openstreetmap.org/node/5654053174).
That is independent evidence of location, not a traffic phase plan or a
survey of pole coordinates. The existing signal runtime requires four
inbound axes for a split approach, so this repair doesn't invent a fourth
inbound lane or enable an incorrect signal plan. Split Byron lane geometry
and the existing three-inbound signal bind are separate work.

The shared road junction code accepts four exact grade-zero NYS Streets
source IDs and endpoints, then pulls 24, 27, 15 and 14 m respectively from
their known approaches. It fits one gentle planar top to the road mouth
heights and bounds vertical adjustment at the outer mouth vertices.
The concave curb boundary is verified simple and uses the built-in Godot
triangulator instead of a star fan. The ordinary neighboring road,
sidewalk, curb, collider, and marking paths still consume the same
compiled mouth records. A moved source, changed grade, additional leg,
or unsuitable heights refuses this bounded patch.

## Verification

- Exact production mesh probe before repair: **128.78 m²** of duplicate
  pavement across the four branches, including **65.93 m²** where the
  exit ramp met the northbound NY 15 approach. The worst sampled height
  disagreement on competing triangles was **0.161 m**.
- Final two-dimensional triangle clipping in the same local bounds
  found **0 m²** of competing faces, including the common patch edges.
- `res://tools/verify_rochester_clinton_surface_join.tscn` uses the final
  live road renderer to construct pavement, tests exact seam geometry
  and native one-sided physics, and checks room for ordinary curb
  returns and a tactile crossing without enabling an unbound control.
- Rebuild source-hashed terrain and pavement-clearance caches after
  changing the record or surface triangulation. Neither this patch nor
  its QA certifies real-world lane design or traffic-control compliance.
