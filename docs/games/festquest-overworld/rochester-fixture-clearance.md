# Keeping pedestrian and vehicle paths clear of fixtures

Rochester source points describe the pole or intersection, not necessarily a
safe foothold on the game's finished street. A source point that predates a
wider sidewalk or new curb return can land directly on the path, even if its
road name and elevation were correct.

The shared fixture gate indexes the streamed road and parking-apron faces,
walks, curb faces and tactile warning panels. It validates the whole fixture
footprint at its own deck height, adding a small margin; a point alone would
miss cases where the concrete foot straddles the edge. A safe source point
stays unchanged. A blocked one can move a short distance toward the same
side's verge, without traversing a neighboring travel lane, or remain
unmounted if it cannot fit. Legacy elevated feet are never pushed off an
overpass. Near tile seams the gate waits for adjacent geometry before
mounting anything.

City lamp render batches, collision shapes, mounted name blades and the
pooled near lamps use the same fitted foot. Sparse name and speed blades,
stop posts, vehicle signal masts and pedestrian posts reuse the gate without
changing their source IDs, roadway stop lines, priorities or phase logic.
Distant pavement glow remains approximate baked coverage derived from the
source inventory; it is not a separately mounted pole. Index and fitted
positions are local to resident tiles and reset when the tile is rebuilt.

Run `res://tools/verify_rochester_fixture_clearance.tscn` in a disposable
Godot profile for mesh and production checks. The optional `--synthetic`
parameter runs only planar and stacked-level edge cases. The native
`tools/capture_rochester_road_audit.sh --fixture-clearance` route records the
same checks and stills at Fitzhugh and Oxford. Regulatory dimensions and
complete citywide coverage are not inferred from this game-world guard.
