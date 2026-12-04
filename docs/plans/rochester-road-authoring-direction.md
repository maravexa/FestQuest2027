# Rochester road authoring direction

## What Cities: Skylines demonstrates

The [Cities: Skylines II road tools diary](https://www.paradoxinteractive.com/games/cities-skylines-ii/features/road-tools)
(2023-06-19) documents curved and parallel roads, slope readouts, road types
with different lane layouts, cut-and-fill, bridge clearance, editable street
furniture, and pieces for known interchanges and transitions. Their ramp
example explicitly widens the freeway to add a merge lane before connecting
the ramp. These are public design behaviors. They do not reveal how proprietary
meshes are generated, drawn, or streamed. In particular, they do not imply
that cities are made by stitching static road models end to end.

That suggests the right comparison is **designed road composition vs.
extruding imported centerlines**, not Unity vs. Godot. For Rochester, the
real network gives identity and routing, but its 2D survey centerlines and
discrete crossing tags say little about curb shape, sidewalk transitions,
longitudinal grade or the actual carriageway layout. Sampling a ground
height grid more closely cannot recover the structure of a bridge deck.

[ASAM OpenDRIVE](https://www.asam.net/standards/detail/opendrive/) is a useful
public model, not a runtime dependency: use one reference alignment with
distance along the road, independent longitudinal elevations and lateral
cross sections, plus lane-to-lane connections at junctions. Keep the GIS source
and game design overrides distinct. Do not use a shared XY point to imply a
connection between an underpass and its overpass.

## Recommendation: a reusable kit, not a renderer or engine migration

1. **Keep the existing runtime mesh, collision and streaming handoff.**
   Change its input from isolated short source fragments to compiled,
   grade-aware corridor assets. Each section needs an along-road station,
   transverse dimensions, profile transition, edge blend, and selected
   marking/surface/furniture defaults with a record of inferred vs. authored.
2. **Design the road before designing its shoulders.** Fit a continuous
   vertical profile with a slope budget and measurable deck clearance. Use
   that profile to cut or fill terrain and generate both the drivable surface
   and a recoverable roadside slope. If an interchange fails validation,
   author a transition/merge module rather than grid-snapping or softening
   the wrong surfaces.
3. **Use authored pieces where they buy visual quality.** Reusable curb and
   retaining-edge profiles, bridge walls/parapets, curb ramps, drains,
   mounted signs and lighting. Sweep common sections along the alignment.
   Place prefabs at designed nodes. Add sidewalk variations and dense street
   frontage with small reusable sets, rather than globally increasing
   subdivisions on flat roads or trying to texture a missing shape.
4. **Bake and stream groups, not one object per seam or fixture.** Cache
   checked in a way that ties the derived revision to the road/terrain source
   and authored inputs. Keep a stable, simpler contact mesh and retain it
   until safely out of reach. Use spatially batched repeats, manual near/far
   geometry for procedural ribbons, and a limited pool of dynamic lights.
   The last test found a reproducible tile hitch, so put per-stage timings on
   geometry and tile attachment before adding more city-wide effects.
5. **Test a connected corridor, then scale.** Exercise an entry, a turn,
   off-road return, ramp or bridge transition, and multiple stream seams
   from the cockpit and sidewalk. Preserve both camera cell readiness and
   replicated physics. Evaluate repeatable hitch frequency on Xena and a
   representative handheld before calling the higher detail scalable.

## Godot renderer tradeoff

The project config currently selects **Compatibility** for desktop and
mobile. That still supports authored mesh detail, conventional normal-mapped
materials and lighting; it does not explain empty lots, abrupt hills, or
unsurveyed road cross sections. [Godot's renderer overview](https://docs.godotengine.org/en/4.7/tutorials/rendering/renderers.html)
and [Decal documentation](https://docs.godotengine.org/en/4.7/classes/class_decal.html)
distinguish Forward+ features such as screen-space ambient occlusion from
features available on both paths. Keep paint and sidewalk feature masks in
geometry/shaders on the shared renderer tier; high-spec effects may be optional
experiments, not requirements. [Godot's mesh LOD guidance](https://docs.godotengine.org/en/4.7/tutorials/3d/mesh_lod.html)
covers real visual detail with lower-cost distant geometry. Comparing two
renderers with unchanged art tests renderer differences, not the ceiling of
Godot, a proposed art direction, or hardware requirements.

In the Dec 4 Xena comparison (Godot 4.7.2, RX 6700 XT, 1080p, private virtual
display), switching stock Compatibility to stock Forward+ changed the scene's
tone but did not make the same buildings, grass lots and motorcycle more
believable. Staying in Compatibility and enabling the existing **Low** sun
shadows better anchored vehicle wheels and building bases. That is a useful
optional visual setting, not a default change. The tests covered fixed camera
snapshots as other road work was progressing, so do not use their timings as
a matched performance result. Repeat on the target handheld before promoting a
more expensive default.

### December 4: recessed street section

At-grade local streets now use a shallow cut relative to the source ground. The road alignment, junctions, driving collider and curb share the same updated elevation function. Mixed ports taper into the untouched route before the join; numbered routes, ramps and raised decks are protected. The renderer closes the rear sidewalk edge against the actual streamed terrain triangles using the same world-space ground finish. This is a heightfield cut with fitted edges, not an arbitrary terrain boolean or an engineered real-world road profile.

City curve refinement is capped per corner rather than increasing the triangle count on every street. The asphalt uses smoothly varying normals over the same crown and collision; its world-space aggregate and wear fade keep a correctly welded junction from looking like a pasted-on patch. Sharp fallback forks and missing sidewalks still need their own geometry work. Revisit the longitudinal profiles, actual bridge clearances and richer street frontage next; denser straight-road triangles alone won't address those issues.
