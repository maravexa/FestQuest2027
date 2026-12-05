# I-490 horizontal reference, offline prototype

## Why this is separate from tessellation

A denser mesh does not turn a corner in the source centerline into a
curve. Give each directed carriageway and ramp a continuous, arc-length
reference; take mesh, paint and collision samples from that reference.
Keep lane and bearing *connections* at the named route ports and use the
existing physical merge/gore component for pavement ownership. A painted
gore need not coincide with a graph split. Keep elevation, bridge structure
and banking in their respective components. A horizontal cook does not
authorize changes to any of them.

The [ASAM OpenDRIVE reference-line model](https://publications.pages.asam.net/standards/ASAM_OpenDRIVE/ASAM_OpenDRIVE_Specification/v1.9.0/specification/09_geometries/09_02_road_reference_line.html)
is the design precedent, not a new file-format dependency. An explicit
line/spiral/arc is useful when the design radius, tangency stations and
transition lengths are known. Do not invent these from a few coarse GIS
vertices. The [spiral specification](https://publications.pages.asam.net/standards/ASAM_OpenDRIVE/ASAM_OpenDRIVE_Specification/v1.8.1/specification/09_geometries/09_04_spiral.html)
defines linear curvature progression along arc length; this cubic prototype
has continuous curvature within a chain but is not a clothoid and does not
certify civil-engineering compliance. The same station interface can
accept authored straights/arcs/spirals later without changing consumers.

## Prototype contract

- Fit an ordered chain in projected X/Z metres with a clamped C2 cubic spline.
  Adjacent rows share one position, first derivative, and second derivative
  in the fitting parameter. User-specified endpoint positions and headings
  are fixed. Endpoint curvature is not guaranteed to match an external chain.
- The schema's identity is `[source_id,x0,z0,tier0,x1,z1,tier1]` in native
  row direction, including fractional tiers. Native row ports and XY may
  only match exactly for the published prototype candidate. An aggregate
  source-pack SHA-256 and input SHA-256 preserve provenance; the fitter is
  not responsible for admitting that hash into a runtime revision.
- Chain stations are true distances obtained by integrating the spline
  velocity with adaptive five-point Gauss–Legendre quadrature. Each sample
  is `[ds_m,source_t,x,z,tx,tz]`. `ds_m` starts at zero inside the row's
  `span_m` on the directed chain. `source_t` remains a monotone binding to
  the **original** row, decreasing if that row is traversed in reverse.
  Tangents refer to canonical chain direction. Before replacing any
  spatial consumer, verify its source-vs-canonical station convention;
  keep existing vertical and lane interpolation on native source station.
- Verify original source proximity by comparing the two curves at the
  same normalized row parameter: the Bézier control hull bounds the
  separation from the same-parameter original chord. This is stricter
  than comparing the closest two points. Reject duplicate identities,
  jumps between tiers, backtracking, out-of-envelope fits and excess
  total length change. The experiment may relax interior XY controls
  for measurement, but the command-line exporter never publishes those
  experiments.
- Adaptive sampling rejects any interval whose Bézier control hull is
  outside 2.5 cm of the chord, or whose derivative control cone exceeds
  1° of heading change, or whose control-polygon length exceeds 4.8 m.
  A lower bound on curve speed and an upper bound on its derivative
  determinant give a conservative minimum radius. The proof applies to
  the continuous candidate, not just its display vertices.

The exact-port pilot is based on the bundled [NYS Streets projected
centerlines](https://nysgeohub.ny.gov/arcgis/rest/services/Transportation/NYS_Streets/MapServer/5)
used by the project (EPSG:26918, Rochester origin), not newly surveyed
pavement. Check the approved XY envelope and offsets against independent
[NYS orthophotography](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer)
and directional [NYSDOT inventory](https://gis.dot.ny.gov/hostingny/rest/services/Roadways/RoadwayData/MapServer/0)
or known fork controls before activating a new course. The bundled GIS by
itself does not prove a travel-band width, correct grade, lane taper or
merge shape.

## Xena results, December 5, 2026

| Candidate | What the offline fit establishes | Status |
| --- | --- | --- |
| Exit 21 WB to NY-590 NB | 18 rows and 5 source IDs; 346.792 m vs 346.585 m source; 0.779 m certified source envelope; minimum radius at least 45.7 m; 166 intervals vs a 4.8 m row-local baseline of 80 | Exact-port research payload; passes an explicitly chosen 35 m **prototype** guard, not a DOT threshold |
| South Avenue EB approach, before the authored taper | 27 rows kept, last 9 excluded; 568.831 m vs 568.485 m; 0.826 m bound; minimum radius at least 36.8 m | Research only; external end tangent still needs comparison to the protected pavement frame |
| WB I-490 from Exit 19 to 16, exact knot fit | 54 rows; exact knots force a much sharper local curvature bound (radius at least 44.4 m) | Do not activate this fit |
| Same through route, regularized controls | 11 pinned branch/grade/terminal nodes; at most 0.533 m shift of a degree-two knot; radius bound at least 212.6 m; full source separation at most 1.219 m; only −0.069 m length change over 2,659.6 m; 589 vs 583 intervals | Research only; validate against registered pavement and authorize each internally shifted port before any runtime use |
| Culver Exit 19 WB source 479064744 | Tight bend still only proves ≥6.3 m exact / ≥7.5 m for 0.55 m knot shift; 1.32 m shift only proves ≥9.0 m | Do not auto-fit; confirm ramp shape, independent paved edges and ties, then author/cook new controls |
| Penfield Exit 22 EB source 437636912 | ≥14.2 m exact / ≥16.5 m with ~0.42 m shift; ≥24.6 m requires ~1.53 m shift | Same ramp-specific review; no candidate shipped |

The ramp cook took about 23–30 ms CPU, and the through-route experiment
~42–55 ms per fit on Xena, excluding reading the base map. These are
offline times, not claims about game FPS. 166 intervals for a curved
single-lane ramp is not a citywide mesh-multiplier recommendation.
Use the already existing LOD/tile budgets: run the collision/near ring
through the shared high-quality curve samples, derive distant render
rings from the same canonical alignment with relaxed visual tolerance,
and retain identical canonical station IDs at tile, lane and junction
seams. Avoid recomputing or storing one independent curve per consumer.

## Integration and acceptance gates

1. Use the existing road sections/surface/terrain bake pipeline,
   RoadSurfaceKit, directional lane metadata and motorway fork recipes.
   Draft an immutable per-route offset of canonical station to authored
   source station. Keep grade-specific links, branch identity and protected
   recipes; never conflate stacked roads. All geometry consumers change
   together or continue using the prior revision.
2. Before moving a degree-two GIS vertex, prove the degree using the complete
   *effective* graph (including overlays), not only base GIS. Freeze
   entries, exits, grade changes, designed deck controls, paint joins and
   mod-owned ports. Reclassify unmatched cases instead of stretching them.
   Keep manual repeatable controls for Culver/Penfield or any corridor that
   cannot pass the source/clearance/curvature envelope.
3. Rebuild the corresponding pavement/terrain/collision data offline and
   compare full road **edges**, contact surfaces, lane separators, shoulder
   transitions, paint and gore seams at aerial and driver scale. Drive from
   both upstream and downstream into the merge, cross underneath it, and
   fail if any gap, double deck, terrain intrusion, bad grade or unexpected
   lane count appears. Keep the signed control sheet in Dev Roads, not
   baked artwork. The existing Gates width jump is a lateral profile issue,
   not something a centerline fit can hide.
4. Publish only validated revisions and default on Xena for playtesting.
   The commands below neither activate these payloads nor edit the map.

```sh
python3 -B tools/test_road_horizontal_chain.py -v
scratch=$(mktemp -d)
python3 -B tools/probe_rochester_i490_horizontal_chain.py \
  --source-output "$scratch/exit21-input.json" \
  --output "$scratch/exit21.json.gz" --svg "$scratch/exit21-plan.svg"
python3 -B tools/fit_road_horizontal_chain.py "$scratch/exit21-input.json" \
  "$scratch/rebake.json.gz" --source-error .82 --radius 35
cmp "$scratch/exit21.json.gz" "$scratch/rebake.json.gz"
```

The SVG is an offline geometry drawing (source and fitted curves), not
an orthophoto, a screenshot, or acceptance of in-engine pavement.

## Xena integration and review

The pilot is the **Exit 21 westbound I-490 → northbound NY-590** single
connector, not the whole interchange. The directional graph is unchanged. Away from the merge, the prior vertical
profile is preserved. The registered [NYS 2023 spring orthophoto](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer/export?bbox=293050%2C4779690%2C293390%2C4780065&bboxSR=26918&imageSR=26918&size=1360%2C1500&format=png32&f=image)
puts the fitted center and nominal seven-metre edges within the visible
paved route. Some paved gore and bridge/tie-in surfaces are wider; this
overlay is not a survey of those surfaces. Raster SHA-256: `a0bf6a846cc490deed254c3062fbba5bbfef15317f9aae7ed501501ba908bfe9`.
At zero-based pixel centers: X=5500+(u+.5)/4, Z=1035+(v+.5)/4.

The same frame generates pavement, physical collision and paint stations,
GPS and traffic heading. Lead-in forks and authored junctions continue to
win over the fitted course. The NY-590 receiving geometry reuses the
shared motorway fork: the ramp stops emitting its independent deck at the
visible merge, rather than at the later graph join. The northbound
receiving road then owns both the pavement and its painted auxiliary lane.
The lane envelope and paint phase use the corridor inputs; the merger
uses the same height on both sides, with no new vehicle recovery override.
The ramp and mainline mouth controls are taken from the actual intersecting
source spans: extrapolating an adjacent span introduced a visible 0.91 m
shoulder notch. Both shoulder welds now have zero measured position gap. Grade seams are cut against the actual
compiled asphalt before publishing the single roadside grade mesh and
collider; the native fixture caught a 34 cm overlapping bank that GPU
screenshots alone could miss. This is not a terrain-wide depth override.

`tools/verify_rochester_i490_horizontal_pilot.tscn` checks 18 source rows.
The final build verifies 16 ordinary lane-edge welds, actual streamed deck
collision before and after the join, and the named GPS route.
Add `-- --drive` for a real sedan run. High visual capture:
`FQ_ROAD_AUDIT_EXIT21=1 tools/capture_rochester_road_audit.sh --corridor`.
The Dev Playtest menu has a pin midway onto the connector, away from the
branch mouth. Gates is a separate service-crossover repair.

### South Avenue entrance

The admitted fit begins at (435.03, 192.48), runs 423.31 m across 21
source spans, and ends at the existing eastbound merge recipe. Grade
tiers, native endpoints, and the protected taper stay unchanged. The
directional lower ramp remains separate from the upper South Avenue
deck, including at (515.18, 397.19).

The [registered NYS 2023 aerial](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer/export?bbox=287910%2C4780520%2C288480%2C4781090&bboxSR=26918&imageSR=26918&size=1710%2C1710&format=png32&f=image)
verified the road course. The first full-fit experiment covered 569 m
and passed in a sedan, but the motorcycle stalled near the narrow
parallel approach; it drove that same course against the pre-change
surface. The final fit therefore excludes the six upstream rows
(about 145 m). Do not re-enable them without diagnosing the physical
overlap and checking both vehicles again.

Build the two exact-port alignment assets with
`python3 tools/bake_rochester_i490_live_curves.py --output /fresh/path.json.gz`.
The Exit 21 chain is unchanged. The optional
`FQ_SOUTH_REFERENCE_ONLY=1` fixture in
`tools/verify_rochester_broad_south.tscn` verifies the protected pieces
and both real vehicles along the connected entrance. The released
alignment passed the approximately 569 m end-to-end run in both the
sedan and motorcycle, starting on the unchanged approach and crossing
the new seam; neither drive encountered an unloaded collision tile.
