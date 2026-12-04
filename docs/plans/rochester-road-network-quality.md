# Rochester road network quality pass

The previous milestone established a playable West Main/Fitzhugh junction.
This work changes the default road generator, verifies its behavior away from
that block, and gives the road editor the same kinds of inputs. The target is
the readable cross-sections, intersections, continuity and authoring affordances
of [Cities: Skylines II's road tools](https://www.paradoxinteractive.com/games/cities-skylines-ii/features/road-tools),
not a claim to replicate its rendering, traffic simulation or proprietary implementation.

## Source limits

`python3 tools/audit_rochester_road_pack.py` inventories the packaged geometry
without Godot or network access. Baseline: 5,783 source IDs represented by
18,807 fragments in 1,167 tiles, or 618 km counting both carriageways. The
extract covers local streets around the center and selected larger routes
elsewhere, not every street in the projected area. The pack has only three
nominal half-widths; none are measured. About a third of source fragments are
under 12 m. Of 1,874 endpoint groups at one grade with at least three incident
fragments, 414 have a fragment under 8 m. There are 2,914 grade-keyed endpoint
groups that cross tile boundaries, and 217 XY locations with multiple grades.
A source-fragment boundary is neither a painted line break nor a street corner.

[NYS Streets](https://gis.ny.gov/system/files/documents/2023/07/streets_data_dictionary.pdf)
is useful for alignment, names, one-way flags and topological grade. It does not
supply actual curb locations, turn restrictions, or surveyed road profiles here.
[NYSDOT Roadway Data Viewer](https://gis.dot.ny.gov/hostingny/rest/services/Roadways/RoadwayDataViewer/MapServer/)
is a separate source. Its published roadway inventory layer includes functional
classification, pavement type and direction but does not expose a through-lane
count field. Treat lane counts as gameplay design defaults unless verified,
and do not swap the length-backed posted speed catalog for guessed limits.

[NYSDOT Highway Design Manual, Chapter 2](https://www.dot.ny.gov/divisions/engineering/design/dqab/hdm/chapter-2)
distinguishes lane width, shoulder width, cross slope, curve radius, and
superelevation by road classification. Approximate paved routes with a shallow
crown. A crowned road is not the same as a superelevated off-ramp; apply superelevation
only when the source or an author defines its curvature, handedness and transitions.
Use the [FHWA MUTCD, Part 3](https://mutcd.fhwa.dot.gov/pdfs/11th_Edition/mutcd11thedition.pdf#page=577)
for plausible paint sizes and conventions: yellow separates opposing directions or
marks the left edge of a divided one-way carriageway, white separates same-direction
lanes and marks the right edge. Do not infer legal passing zones or crossings from a
name, local class, or ray hit.

## Contracts

1. **Alignment and junctions.** Build common mouths from exact plan coordinates
   and a grade key. Driveable top and physics must share the same boundary
   samples. Use a shared lateral frame and compatible width at continuation
   nodes; grade-separated roads never snap to each other. Junction trims must
   fit both approaches; unsafe/ambiguous footprints remain explicit exceptions,
   not automatically welded merges. A patch that passes geometry validation
   still needs the road-visible and drive-through checks.
2. **Near geometry.** Cross-section profiles carry surface, lanes/shoulders,
   crown, and provision for walks/curbs. Vary geometry where curvature and
   topography need it; straight roads do not need uniform fine tessellation.
   Visual fascia, paint, sidewalks and contact surfaces must use a shared
   grade-aware definition so none hover, punch through, or undermine a deck.
3. **Surface, paint, walks.** Use road-local station and lateral coordinates for
   ribbons, lane-phase continuity and concrete alignment. Curbs need stable
   end faces, and junction corners can use their own frames. Markings may be
   shader layers on the actual top rather than separately colliding geometry.
   Use physical dimensions and mipmaps; keep road grain and paint readable
   at the seat height and while moving. CC0 and a source record for third-party art.
4. **Roadside assets.** Reuse geometric pole/arm/sign meshes, batch repeated
   objects in bounded spatial groups, and put detailed shapes within the near
   view. Distinguish fixture emission from actual light cast; keep actual
   dynamic lights in a bounded pool, and do not light the lower street through
   an upper highway deck. Verified existing fixtures and plausible generated
   placement are different.
5. **Authoring.** A draft is not a live edit. Preview, validation, target layer,
   durable Core save, activation and rollback must be visible separately.
   Terrain, tile dependencies, posted estimates, collision, rendering and
   navigation must all understand the active data revision before offering it as
   a general replacement for a live corridor. Keep unverified edits from
   implicitly replacing geometry the player is already driving on.

## Acceptance

| Setting | What has to be visible and tested |
| --- | --- |
| West Main/Fitzhugh at curb and from the cockpit | Pavers align with sidewalk direction; curbs and crossings meet; no double-painted asphalt or hidden holes on basic turns. |
| Park/Oxford away from the default spawn | Profile repeats on a different neighborhood; blocks, paths and shoulders follow roads rather than flattening across them. |
| Plymouth ramp and I-490 curve | Marking widths and phase are plausible from the seat; close and mid-distance road surface has no visible disconnected strips. |
| I-490/590 upper and lower viewpoints | Decks stay separate, road does not disappear into terrain, and underside has a real silhouette. The upper fixture must not cast light down through it. |
| Fixed night views and one timed drive | Real light pools, legible signs and roadway, plus consistent traffic-independent camera capture; collect one identical baseline/current drive for load spikes if possible. |
| Streamed boundaries and missing data | Real collision across a tile transition, capped build queue and active lights, separately reported fallback/rejected junctions, and no zero-coverage estimate presented as surveyed. |

Capture comparable views with identical pose, time of day, rendering backend and
viewport. Inspect pixels and full frames rather than reporting that PNGs exist.
Record object/triangle/draw-call counts and frame intervals during the same
settled sample; stationary render samples are not sustained driving benchmarks.
Do not enlarge the collision ring to hide bad seams. Godot's
[HLOD](https://docs.godotengine.org/en/stable/tutorials/3d/visibility_ranges.html)
and [MultiMesh guidance](https://docs.godotengine.org/en/stable/tutorials/performance/using_multimesh.html)
support visibility cutoffs and tile-sized batches; static collision remains
separate from visual LOD, to avoid removing a road under a driver.
