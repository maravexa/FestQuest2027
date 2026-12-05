# Oxford Street Mall planting

The [City's Oxford Street Mall description](https://www.cityofrochester.gov/locations/oxford-street-mall)
locates the magnolia row between Park and Monroe. The [Trees Open Data layer](https://maps.cityofrochester.gov/server/rest/services/Open_Data/Trees_Open_Data/MapServer/0)
returns these points under the numbered Oxford Mall park sections, not the
Oxford Street address inventory. In the December 5, 2026 response, 85
points name the Magnolia genus across the six mall sections. Only the
transformed X/Z positions and illustrative size are bundled, not individual
property addresses, the full inventory, or City photography.

The existing tree atlas supplies a green deciduous stand-in for summer
rather than an exact magnolia asset or a pink bloom in August. One
existing instancing batch per tile renders the trees; there is no
extra physics body, lighting pass, or runtime download. The tree
placer checks the trunk disk against current pavement and building
access, instead of applying the wild plant rule that rejects narrow
medians wholesale. A conflicting point is omitted, never moved onto
a lane. This is independent of junction control and walkway repairs.

Against the **bundled road pack**, the focused headless check admitted
**71 of 85** inventory points, **14 within 100 m** of the existing Park
Ave fast-travel marker. Minimum measured trunk-center clearance was
**0.670 m**. Terrain sampling in this fixture is deterministic, not a
native drive or screenshot; runtime placement also uses the production
height and occupied-building checks.

Run: `godot --headless --path . --script tools/verify_rochester_oxford_planting.gd`.
