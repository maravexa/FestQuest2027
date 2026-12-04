# Rochester Lane-Use Markings

West Main/Fitzhugh has white stop bars on the four inbound lanes, not across
opposing traffic. The 0.45 m bars sit at least 1.22 m before the existing
crosswalks. The bar placement and signal-stop target use the same approach
offset; decorative stripe settings do not remove regulatory stop bars.
Existing Core width edits still move the lane bounds the bars use.

The map’s exact **South Avenue → East Broad** at-grade inbound carriageway
has a two-lane **game** profile. Existing solid road space supports two lanes
about 3.53 m wide in the nominal 8.4 m roadway. A second direction is not painted
into this one-way segment. Use **M → Playtest → South & Broad** to mark the approach and **B** for on-foot Dev travel.
The left lane has left-turn arrows; the right has
straight-and-right arrows. Both repeat upstream prior to a single white bar,
and bind only when the left, through and right exits belong to the same
grade-zero junction. The adjacent bridges and unrelated streets do not acquire
turn arrows. This is a representative layout, not verified Rochester lane
inventory or the legal movements at that real-world intersection. In
particular, earlier [City Main Street design material](https://www.cityofrochester.gov/sites/default/files/migrated/WorkArea-DownloadAsset.aspx-id-21474839723.pdf#page=19)
describes a South Avenue two-way proposal; the pinned street pack carries a
one-way approach here.

The prototype follows [FHWA’s MUTCD marking conventions](https://mutcd.fhwa.dot.gov/kno_11th_Editionr1.htm)
for white stop lines, crosswalk setbacks and repeated
[lane-use arrows](https://mutcd.fhwa.dot.gov/pdfs/11th_Edition/mutcd11thedition.pdf#page=618).
Its original stamp shapes subdivide into the actual crowned asphalt triangles
and use the same scanned aggregate and off-white pigment as nearby markings.
There is one overlay draw per marked terrain tile, no paint collider,
and no global new stamp pass. Other inferred lines remain game visuals.
The production check is `res://tools/verify_rochester_turn_markings.tscn`;
set `FQ_TURN_MARKING_CAPTURE=1` for a rendered run in a private GPU session.
