# Arena lower-floor containment correction — 2026-11-17

## Delivered behavior

This corrects the seating-access behavior of the earlier coliseum pass on
`c81f3d42`. Players remain in the lower octagonal arena. The continuous retaining
face is now 7 m high instead of 2.2 m, with seats at 7–10 m and the box balcony /
canopy raised by the same 4.8 m. Arcade details follow the raised seats. Gate
facades remain closed, with solid retaining collision behind them to the full
7 m height. The lower floor, cover, walking ramps and eight spawn sites retain
their layout. The outer top remains 22 m.

The default highest cover is 3 m. The conservative motor envelope is 4.86 m,
including jump rise, one discrete launch tick and clearance, leaving 2.14 m below
the retaining top. Taller edited starter cover automatically raises the retaining
face to the rounded-up envelope plus 2 m; the surrounding architecture follows.
Unexpected pawn placements outside the lower octagon, on the retaining top / in
seating, or below the floor return to a clear gate without healing or scoring.

The [current coliseum contract](../games/icon-arena/coliseum.md) owns dimensions
and behavior. The existing editor still round-trips all spawn / obstacle data and
native map resources. No schema or asset source changed. Existing
[CC0 attribution records](../../icon_arena/assets/materials/README.md) remain in
place. Architecture remains nine material batches / 6,152 triangles, with no new
lights, texture sets or dynamic navigation work.

## Local acceptance

Godot 4.7.2, Compatibility renderer on Xena's RX 6700 XT, full source avatars,
Dummy audio and new disposable profiles. Evidence is under
`/home/mara/Documents/Codex/2026-11-16/task-9/`.

- `containment-headless`: all five selectors passed with zero runner errors and
  unchanged executable source manifests. Coliseum 57.74 s; actual Quick Play
  gameplay / pickup / combat / victory / respawn smoke 28.79 s; presentation
  18.86 s; shared Arena/Brawl runtime 5.38 s; shared mini-game UI 4.68 s.
- `containment-rendered/arena_coliseum`: passed in 79.33 s, zero engine errors,
  eight captured production / architectural views. Reviewed spawn gameplay,
  raised tiers / gates, box seating, oblique overview and night / Effects Off.
- `containment-rendered/arena_presentation`: passed in 112.48 s with zero
  failures / engine errors and 61 captures. Normal/enlarged scoreboard, vitals
  and simulated touch were checked at 1024×600, 1024×768, 1280×720, 1920×1080,
  2048×1080, 2560×1440, 2560×1080 and 3840×2160, plus avatar / lighting views.
- `containment-rendered/arena_rendered`: all 94 required whole-screen menu /
  match / pause / weapon contexts passed in 98.21 s, zero engine errors. The
  complete rendered runner reports unchanged executable source manifests.
- `containment-parse.log`: 1,410 scripts loaded, zero new failures / known-broken.
- Documentation verification: 28 files, zero issues. Testing Editor catalogue:
  247 selectors, current.

The collision fixture pauses world simulation/recovery while manually stepping the
real shared CharacterMotor. It forces upward launches at highest-cover elevation
right beside all eight facets, eight corner joints and both edges of each gate
frame (32 attempts), then performs actual sprint jumps from 3 m cover, the 2.4 m
central platform, and both 0.9 / 1.2 m flank platforms in two directions each.
All remain within the lower octagon on every sampled physics step. This also
bounds coyote-edge launches without depending on the distance from a platform to
the wall. Separate forced seating / wall-top / below-floor placements verify
recovery without a health or kill-count change. Existing safe spawn, navigation,
walking-ramp, editor serialization and camera-clearance assertions pass.

The warmed desktop low-settings sample with both AI active recorded median
16.656 ms / p95 18.417 ms over 120 frames, 91 draw calls / 249 objects at the sampled
frame, and 155,901,167 global texture bytes including UI/avatar assets. VSync and
scene state influence these diagnostics; they do not certify mobile capacity.

## Limits

Physical Android, touch/controller ergonomics, audio, exports and sustained thermal
performance remain pending. Checks here are local source physics / rendering and
simulated input acceptance. No hosted private-repository CI or APK installation
was used. The earlier bone-map / overworld material findings remain unchanged.

The correction was prepared against `c81f3d42` in an isolated checkout. Concurrent
shared-checkout menu work is outside this correction and its acceptance baseline;
integration checks require disjoint changed paths and preserve those working files.
