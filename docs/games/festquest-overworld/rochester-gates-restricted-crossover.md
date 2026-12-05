# I-490 Gates: restricted median service crossover

The [NYS 2023 aerial](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer)
shows a tapered service apron between continuous directional highway
carriageways, not a public crossroad. The statewide [street centerline](https://nysgeohub.ny.gov/arcgis/rest/services/Transportation/NYS_Streets/MapServer/5)
is Connecting Road source 437630463 (FCC A73, jurisdiction code 12)
between world X/Z (−4772.44,−697.11) and (−4773.34,−655.89). The source GIS
doesn't establish public access or engineering dimensions. The bounded
service classification reflects the conservative simulator policy for this
specific authored crossover; it is not independent evidence of current
municipal access rules.

The former public graph treated the road as two two-way tee junctions. The
ordinary junction builder cut back each mainline; one eastbound reference
section at X −4785.75 widened from 10.61 m to 20.73 m at the newly created
mouth just 4.6 m farther along. Ordinary GPS and AI could then cross the
median. This change checks the exact GIS and municipal snapshot hashes,
source attributes, both grade-zero ports and their four expected signed
interstate approaches. It excludes the service edge before public route,
traffic, lane, map and ordinary intersection indexing without deleting
the paved median shown in the aerial.

The restricted physical apron reuses the production highway's two inner
shoulders for its exact mesh and collision boundaries. It contributes only
unstriped triangles between the shoulders and does not modify the public
through lane geometry, lane counts, signage or route directions. The
middle taper and flare widths are bounded aerial estimates, not a
survey. Eastbound directional records report four lanes; westbound
records change between three and two. Some visible outer dotted bands
may be auxiliary; this work does not declare them additional through
lanes from image counts. The divider planner retains its evidence-backed
adjacent hardware and is tested against the emitted apron.

Run `res://tools/verify_rochester_gates_crossover.tscn` in a fresh
headless Godot profile. It checks intact physical shoulders and paint,
native one-sided collision on the restricted surface, unchanged legal
through travel, and absence of a public U-turn through the apron.

Integrated Xena proof: zero shoulder-weld gap, native asphalt in **482 of
482** pad samples, and effectively zero overlapping surface area
(<0.00003 m²). The nearest test itinerary between opposing directions
uses a legal **3.619 km** route rather than the 41 m source crossover.
The test retained both original through directions and never modified
the generic divider inventory or mesh code.
