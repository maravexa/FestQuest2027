# Stitching sidewalk mouths

The asphalt junction owns each exact cross-section at its approach mouths.
The concrete corner and adjoining approach ribbon now compute the same
absolute-world width budget, with the same mapped opposing carriageway halo.
They use the same narrowed curb, walk and terrain-apron endpoints. This also
applies when the patch is published in a different tile than the neighboring
ribbon. Road surfaces, lanes, signal ownership and route topology are not moved.

Tight curved returns can have a valid asphalt outline and a folded concrete
offset. An unrestricted corner that passed the existing check keeps its
normal strips. A folded or median-constrained corner instead tries independent
walk and curb polygons; it accepts only simple, triangulable outlines without
overlap with each other or the resolved asphalt polygon. The original mouth
coordinates stay put. If necessary, it tries a bounded inward reduction at the
interior stations, retaining at least 70% of the nominal offset used in that
candidate. It never creates a sidewalk across a traffic lane or converts a
thin median to a pedestrian crossing. An unresolved corner stays open for
source review. These are gameplay geometry checks, not surveyed or rated curb
ramps.

The existing grade shoulder can also turn back over a tight recovered
walk. The tile clips only overlapping grade-apron triangles against solved
corner footprints before emitting the combined render/physics surface. The
retained apron vertices follow their original height planes, without changing
terrain samples or moving the sidewalk to hide the conflict. Ordinary corners
do not engage this clipping pass.

## Park Avenue and Oxford Street

The five asphalt mouths are real in the bundled graph: Park Avenue east and
west, Oxford north, and separate one-way carriageways to and from the south.
The southwest Oxford-to-Park corner had been rejected by the old sidewalk
offset. The southern split’s inbound and outbound sides had different
allowable widths, but the corner used full width at both. The shared solver
restores that southwest sidewalk and matches the narrow split at both ports.

Verification: the real Rochester scene streamed all five returns. The ten
mouth cross-sections agreed with their approach ribbons within 0.25 mm and all
ten adjacent traffic-lane rays hit pavement. Before apron masking, a
22.3 mm sliver of the grade bank occupied part of one walking triangle.
After masking, 37/37 exact emitted walking-triangle centers hit the actual
sidewalk collider. The production fixture also checked 318 pavement sample
points across four junctions.
Run `tools/verify_festquest_rochester_walk_corners.gd` for fast positive and
negative fixtures and `tools/verify_festquest_rochester_network.tscn` from a
disposable profile for the streaming/collision regression.

## Citywide coverage and the Five Corners exception

The pinned production-derived, unedited-source graph exposes 6,959 eligible
curve returns on already-accepted asphalt patches. The old offset rejected 35;
the shared solver emits 6,926 and still guards 33. Six returns use the guarded
triangulation path in this inventory. These totals do not include crossings
without accepted asphalt geometry, missing GIS paths, or incomplete control
inventory, and they are not a full-city visual or accessibility inspection. Near-corner apron
masking applies to the owning tile's sidewalk and curb banks; a future
geographic pass should explicitly test shape ownership where a tight corner
sits on a tile boundary.

At the likely Lake/Lyell/State/Smith Five Corners location (world X −799.99,
Z −1338.75), the bundled graph has six physical mouths because southbound and
northbound SH‑940M are split. Five sidewalk returns pass the geometry check.
The cap between SH‑940M rows 800010008 and 800010031 still fails closed; the
available space needs an explicit surveyed median/island shape rather than
forcing a normal-width walk between opposing traffic. No site-specific geometry
was added there.
