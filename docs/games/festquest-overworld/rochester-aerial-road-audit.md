# Rochester aerial road audit

The aerial pass complements the [drivable surface audit](rochester-dot-audit.md).
A true north-up plan view makes lane tapers, shoulder joins, missing curb
connections and horizontal overlaps easier to spot. An oblique camera shows
deck stacking and obvious changes in road profile. Grade values come from the
actual pavement sections in the road audit, not from a screenshot.

## Reproduce on Xena

```sh
FQ_AUDIT_GODOT="$HOME/.local/opt/godot-4.7.2/godot" \
FQ_AUDIT_VIDEO_FILE="$HOME/.local/share/godot/app_userdata/FestQuest 2027/settings/video.json" \
bash tools/capture_rochester_road_audit.sh --aerial
```

The isolated game session enters through the normal menu. It anchors streaming
at the subject, holds daylight fixed, waits for the local 3×3 road tiles and
writes the raw PNGs and `result.json` to the printed scratch directory. It
never uses personal saves. Distant tiles can still be queued; judge only the
main subject, not an apparent pavement end at the edge of the streamed area.
Use `FQ_ROAD_AUDIT_VIEWS=aerial-east-i490-oblique` to repeat a single camera.
Set `FQ_ROAD_AUDIT_AERIAL_POINT=-2480,-560` to capture north-up and oblique
views of a different finding from its world X/Z coordinates.
Keep the same render settings and view before and after each geometry change.
These captures are not a controller test or frame-rate benchmark.

The plan cameras are orthographic with negative Z up (north). For a picture of
width W and height H, world coordinates at pixel (u, v) are
`x = look_x + (u - W/2) * ortho_size_m / H` and
`z = look_z + (v - H/2) * ortho_size_m / H`. Oblique positions need a ray and a
surface height. Do not infer a junction merely because two roads overlap in
plan view.

## Xena reference pass

Six raw 1920×1080 views rendered in Godot 4.7.2 Compatibility on the RX 6700 XT
with High Rochester graphics and terrain. Observations are from the pre-pass
native captures, not claims that the issues were fixed.

| Camera | Road finding |
|---|---|
| `aerial-gates-plan` | Abrupt northwest shoulder taper at X/Z approximately (−5644, −799), nearest I-490 source 437630009 and Exit 9A source 437630057. Serrated southeast shoulder near (−5321, −578), on I-490 442396342 approaching 442396336. Review lane and shoulder transitions separately from elevation. |
| `aerial-gates-oblique` | The three main crossing levels are distinguishable here. Nearby ramp/deck approaches still warrant profile review: the imported screen flags Exit 20B source 437630850 at (−5359, −598) at approximately 34%. |
| `aerial-ames-oblique` | Surveyed carriageways are continuous in this view. Lane and median transitions near the visible kink still warrant a marking check; don't infer a vertical defect from a change of paint. |
| `aerial-ridge-oblique` | Short spur ends in grass within the local subject area, not at the distant draw boundary. Its projected endpoint matches East Ridge Road to NY-590 SB source 437617970 at about (5328, −5587); no other frozen source endpoint is within 1 m. Check the source connector and routing before joining or deleting it. |
| `aerial-west-main-plan` | Paint and marked crossing registration can be inspected without elevation perspective. Multiple sidewalk edges taper abruptly; distinguish intentionally authored curb/driveway openings from gaps before altering the street. |
| `aerial-east-i490-oblique` | One carriageway visibly ripples along the cut. Source 515877624 on the held register includes approximately 9.0% at (7346, 3555) and 8.5% at (7282, 3495), plus abrupt crest/sag groups. Repeat this exact camera and the physical road sampler after a grade change. |

The east I-490 comparison was repeated after fitting the ground-level pavement.
The readout confirmed identical eye XYZ, target XYZ, perspective and
1920×1080 resolution. The visible outer edge and dash waves on the opposite
carriageway are reduced. The numeric comparison remains a road sampler
measurement; the wider scenery can differ while outer tiles stream. Custom
coordinate mode was also exercised at (−2480, −560) in both views.
