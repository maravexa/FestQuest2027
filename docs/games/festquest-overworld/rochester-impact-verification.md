# Rochester road and impact verification

Use the pinned Godot 4.7.2 executable and a disposable player profile:

```sh
FQ_AUDIT_GODOT=/path/to/godot tools/verify_rochester_roadside_pass.sh --impact
```

The ordinary Overworld menu integration checks four paths with the live
controller, the selected avatar and an actual physical contact: player vehicle
to Character Creator pedestrian; player vehicle to breakaway signal fixture to
a second pedestrian; player vehicle to a pooled NPC car with the same identity
after crash promotion; and motorcycle to wall, rebound, rider ragdoll, then
on-foot control and camera recovery. Its road, wall and walking lane are test
fixtures, not a census of every Rochester intersection.

The smaller checks isolate the steepness and contact cases: soft glances
stay drivable, solid collisions rebound, a parked vehicle can be displaced,
and a continuous 155 m test crest maintains contact at 30, 65 and 96 MPH.
The sedan left that crest at 116 MPH and the motorcycle at 128 MPH. Those
results are for the test shape, not a hard minimum speed for every road.
Missing roadway still falls under gravity. The separate North Street drive
checks both levels of a real streamed overpass at normal driving speed.

| Subsystem | Reused production path and scope |
| --- | --- |
| Driver and rider | Rochester's existing vehicle, mount, camera and input handoff. No vehicle model destruction. |
| Pedestrian | Character Creator wardrobe and skeleton, with a proximity-bound hitbox, native articulated physics only on impact, then existing walking and capsule recovery. No effect in the VR layers. |
| Nearby traffic | Existing identities, pooled contacts, timers, and instanced car models. A bounded set can switch to dynamic physics when struck. |
| Street hardware | Existing streamed static shapes and batched visuals. Only a hit fixture gets a temporary physical body; its intact state stays off across tile remounts in that Overworld session. When the last mast is lost, the existing stop-and-yield traffic policy applies at the dark junction. |

For the original North Street report, use the same camera before and after:

```sh
FQ_AUDIT_GODOT=/path/to/godot FQ_ROAD_AUDIT_NORTH_CLEARANCE=1 \
  FQ_ROAD_AUDIT_SKIP_DRIVE=1 tools/capture_rochester_road_audit.sh
```

Crosswalk alignment and steel bridges have their own production captures and
physical geometry checks; the bridge style selection is an art interpretation,
not a claim of verified as-built steel rails. Road Auditor geometry warnings
are game defects, not certification of real roads.
