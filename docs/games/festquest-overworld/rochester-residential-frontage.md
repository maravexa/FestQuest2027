# Rochester residential frontage

The fences are an interpretation of documented shared residential parcel
edges, not observations that a property actually has a fence. Only a seeded
subset is included. The three normal kits are chain-link, vertical board
timber and wrought iron. The tile uses a shared unit-bay mesh per style and
a single two-sided, finite-height collision batch; the renderer does not
spawn individual fence scripts. Timber and galvanized mesh reuse the existing
High Falls CC0 rail textures. See [boundary source and coverage](rochester-residential-boundaries.md).

Bays are clipped to the tile, seated against its cooked ground and dropped if
they would obstruct pavement, sidewalks, buildings, water, or a planned walk
or drive. Severe grade changes and constrained footprints are also reasons
not to place a bay. Fences do not modify the building or road GIS.

Existing Park Avenue architectural kits remain in place. Ordinary residential
footprints now use the same hollow building shell, animated door, and
pedestrian path used by existing enterable houses. The main frontage is
chosen from the actual road geometry on the best viable side, not a fixed
world-facing wall. Pedestrians join a verified sidewalk or, where no modeled
walk is present, a roadside landing outside the travelled asphalt. The
driveway is an optional second strip from a house's frontage to the real
edge of a local street, preserving the separate pedestrian entrance. Wide
enough parcels are selected deterministically, and shared public corridors,
ramp coordinates, other buildings, unsuitable slopes or tight approaches
are not paved over. The retained access surfaces use a constrained grade envelope,
rather than tracing the terrain mesh's dips; joins follow the exact road-edge
tangent. The existing level-aware pavement clipper cuts only the staged
grade bank where the new surface takes over, updating both the rendered
bank and its collider. Neighboring banks can extend through a tile seam, so
a constrained near-seam pad gets a closed facade instead of an approach
that cannot be safely cleared by the parcel's tile. Rochester's [public works construction details](https://www.cityofrochester.gov/departments/department-environmental-services-des/public-works-construction-details)
(S608-21/S608-22) inform keeping the existing sidewalk continuous at these
approaches; this is not an engineering certification. A visible closed door with no interaction is preferred
to bluffing an unsafe approach at an otherwise valid but constrained house.

Static ordinary-house wall, ground floor and roof faces are assembled in a
single tile-owned collision shape. Animated leaves remain independent. Road
candidates are cached in local 32m bins; bounds and outlines of nearby building
footprints are reused in all entry and fence clearance tests. No online
queries occur during a play session.

## Verification

Use the pinned Godot in an isolated XDG profile and run
`res://tools/verify_rochester_residential_frontage.tscn` to check Park
Avenue/Oxford, Orchard Creek Circle and Southland Drive. Use
`FQ_RESIDENTIAL_CAPTURE=1` on a native run to create fixture screenshots,
and `FQ_ROCHESTER_TILE_TIMES=1` to record streaming durations.
`tools/capture_rochester_road_audit.sh --residential-frontage` drives its
own private Wayland/Forward+ session when `FQ_AUDIT_RENDERER=forward_plus`
is set. The verifier probes centers and both sides of every approach segment,
checks real pavement and fence collision, and physically walks through one
ordinary house. At Orchard Creek Circle it also enters a production sedan
and applies ordinary throttle across the driveway mouth. The existing
enterable-building tests still cover all historic/commercial shapes and now
recognize the ordinary home as another supported family.


The first Xena hardware acceptance passed all 18 recorded checks. The 155 m
samples contained 24, 36 and 16 enterable homes respectively (23 driveways
and 53 path-only entrances). All 90 fence collision probes hit, and no
sampled route collided with a fence or disappeared beneath the road bank.
The Orchard sedan travelled 6.61 m beyond the road edge. That proves the
three named playtest areas, not every lot in the metro region; constrained
house pads remain non-interactive until their grading or connection is known.
