# Rochester Playtest Release Gates

A successful component check is evidence for that component. It does not make
the integrated city playtest ready. Use the production menu and the default
Overworld settings. Report real omissions explicitly. Keep any task with a
failed acceptance criterion open.

## Appearance and street behavior

- Pedestrians and close drivers use the actual Creator/MakeHuman assets,
  not geometric figures. Inspect a native moving street scene and a closer
  fit check. Test several seeded bodies, clothes, and poses; the same
  character must survive view reuse and streaming. Do not render player
  cosmetics or modify player equipment as part of crowd spawning or capture.
- Traffic meshes use approved licensed source assets at both LODs. Check
  civilian silhouettes, wheels on pavement, transparent windows, visible
  drivers below the roof, and identity when changing LOD. Style samples
  alone do not validate a live fleet.
- Re-run the distinct traffic and signal tests. An art change must not
  reset lane directions, collision, population limits or GPS. Compare warmed
  and moving native frame times under the same renderer/configuration;
  describe test conditions rather than extrapolating from submission CPU.

## Road coverage, grade and continuity

- Compare the current production road input to the City of Rochester
  boundary and authoritative NYS street data, including distances/partial
  spans, not just IDs. Record excluded private, restricted, pedestrian,
  parking and unknown classes. Never confuse a completely absent local
  street with a distant terrain render cutoff.
- Use independent older-build failure points. The municipal playtest checks
  Campbell, Maple, Glide, Dewey, Parsells, Bay, Garson and Norton.
  Check in-scene pavement, near-lane offsets and legal graph arcs, then
  drive neighborhoods on both sides of the city across tile seams. Use
  matched native street-level and north-up aerial shots.
- Bridge profiles must use a continuous engineered course between
  approaches. Surveyed surface elevations rank above inferred profiles.
  The terrain under a span is a constraint for support/clearance, not a
  deck height input. Check approach joins, cross-traffic separation,
  consistent GPS tier, and drive at normal road speeds. List any source
  conflicts rather than claiming an identical survey or regulatory approval.
- Distant road albedo is a nonphysical continuation only. Use real collision
  where the streamed tile is ready. A/B the existing far terrain atlas at
  fixed native camera/lighting and verify elevated lanes are not printed on
  the ground below them.

## Crossings, roadside controls and bridge hardware

- Inspect crossings at walking height and from a shallow aerial angle. The
  curb ramp and sidewalk must meet the visible terrain and collision, with
  no floating edge or overlay flicker. Confirm detectable warning panels
  belong to actual crossing approaches, not arbitrary sidewalk ends or
  motorway shoulders. Test an ordinary intersection and a tile boundary;
  a single downtown pilot cannot establish citywide continuity.
- For a stop-controlled approach, inspect the readable sign from the driver's
  actual lane and confirm it faces approaching traffic. Use separate checks
  for the physical sign, source provenance, and AI/autopilot behavior. A
  mounted sign does not prove a car stopped, and inferred game controls are
  not an inventory of real Rochester signs.
- Drive above and below one representative overpass, then inspect it from the
  side. A rail must belong to the upper deck, stay out of the travel lane
  and sidewalk, and remain continuous between loaded tiles. Check the new
  concrete envelope does not foul lower carriageways, sidewalks, or water
  clearances; don't equate inventory-matched span types with measured piers.
- Measure braking from the same speed on the same level pavement using the
  normal bike controls. Track service braking, rear brake, and coasting
  separately. Verify the sedan and cruise handling did not change.

## Reproduce

- Roadside regression batch in clean profiles: set `FQ_AUDIT_GODOT` to
  the pinned executable and run `bash tools/verify_rochester_roadside_pass.sh`.
  This checks stopping physics, real menu dismount, stop-control placement,
  ramp collision and bridge deck protection. Native visual checks are still required.
- Standard production menu plus physical route/ray fixtures:
  `tools/verify_rochester_municipal_playtest.tscn`.
- Character and traffic fixtures:
  `tools/verify_rochester_character_views.tscn`,
  `tools/verify_rochester_road_traffic.tscn`,
  `tools/verify_rochester_live_traffic.tscn`.
- Use the independent bridge-profile and live-drive fixtures in the bridge
  documentation; keep the Culver/Monroe/Clinton freeway regressions too.
- Native integrated street and wide-road A/B capture:
  `bash tools/capture_rochester_road_audit.sh --street-release`.
  For before/after framing use the same custom aerial anchor and video
  settings and the matched comparison script. The wide-road diagnostic
  turns fog off **in the capture only**, so it tests road albedo rather than
  kilometres of haze.
- Recheck the default night pavement atlas after expanding the road graph:
  `bash tools/capture_rochester_road_audit.sh --pavement-release`. All existing
  lamp inputs must remain within the memory ceiling; compare matched native
  dark/lit images with the three actual spotlights off. A daytime photo does
  not cover this dependency.
- Archive a compact test receipt with Xena commit, source coverage, skipped
  work and paths to evidence. Do not publish a release or change user save
  data to run these checks.
