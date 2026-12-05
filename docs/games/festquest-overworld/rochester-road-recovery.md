# Wrong-deck vehicle recovery

Geometry is the first line of defense. At a grade-separated crossing the
collision needs a driveable upward-facing surface and independently wound
solid edges/soffit where the structure exists. Do not turn every asphalt
triangle double-sided: neighboring triangles at an at-grade merge can then
block legal traffic. The renderer and collider should agree on bridge
ownership, elevation, and clearance.

A driven sedan or motorcycle keeps a short history of confirmed tire-height
poses on ordinary road. The fallback acts only when the chassis is actually
intersected by a driveable road top, driver input asks for motion, and the
vehicle has remained nearly stationary for at least 0.55 seconds. It does
not turn a normal wall impact, valid overhead road, deliberate flight,
airborne crest, or flooded road into a forced reset.

The restore candidate is a previous supported pose, never a ray from the
sky or a nearest-route guess. It must still be loaded, be at approximately
the same height, be no more than 18 metres away and 3.5 seconds old, and
pass a hull occupancy query including cars and obstacles. The game does
nothing if there is no safe candidate. Normal throttle resumes from zero
at the recovered pose. This is a local fail-safe, not a manual fast-travel
mechanic or a replacement for repairing the mesh.

Run the regression in an isolated Godot profile:
`res://tools/verify_rochester_vehicle_recovery.tscn`.
It tests the bounded history and actual 3D contacts, including clear
lower/upper surfaces, pavement inside the hull, an obstructed restore pose,
and an unloaded tile.
