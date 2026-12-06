# I-490 lane evidence: release gate and baseline

This is the **lane** gate for the [entire-highway release plan](../../plans/rochester-highway-generation-release.md), not a rendering screenshot, aerial-survey certification, or grade check. It evaluates both carriageways across the *shipped Rochester footprint*, not all of the interstate in New York. On Xena main at `471258c5` the gate is **not clear**.

| Exclusive native-strip category | Road length (both directions counted separately) |
| --- | ---: |
| Through-lane count and paint width agree within 0.20 m of a bound inventory record, outside a fork | 39.990 km |
| Bound ordinary section with paint-lane width outside tolerance | 2.995 km |
| Fork: reconcile through and auxiliary lanes with surveyed paint separately | 3.128 km |
| No directly bound directional inventory band at sampled station | 6.764 km |

The 11,929 rendered strips total 52.877 directional km; the 1,330 input road fragments total 52.873 km. Of the 46.109 input km with direct [NYSDOT RIS](https://gis.dot.ny.gov/hostingny/rest/services/Roadways/RoadwayData/MapServer/0) evidence, 7.615 km indicate two lanes, 31.908 indicate three, and 6.586 indicate four. Existing manually fitted corridor records may cover portions without an atlas binding; preserve those as a separate provenance, not as unverified new RIS matches.

**Independent findings (overlap, do not sum):**

- On 720 ordinary strips the lane width implied by the painted travel span differs from the registered lane width by more than 0.20 m: 2.287 km narrower, 0.707 km wider. Paint agreement alone does not prove a drivable or unpinched lane.
- On 825 ordinary strips (3.491 km) paved width measured normal to the segment differs by more than 0.50 m from lanes plus both official shoulders. Inventory is a comparison target, not proof that shoulders cannot legitimately taper.
- Outside forks on directly matched stations, zero extent was flagged for a different encoded lane count or for missing divider/edge shader flags. This is not proof of uninterrupted *visible* paint everywhere: clearance masks, clipping, conflicting layers and the 6.764/3.128 km classes need their own evidence.
- In particular, 14 cm fragments at a tile boundary next to a ramp can connect a legacy three-arm-mouth width directly to full inventory width. This produces a visually sharp width step without any inverted triangles. The width-step scan identifies these independently from inversion flags. A remedy should fit the full taper on a connected interval rather than reserve a handful of hand-authored points.
- The residual from a source centerline chord measures generator displacement only. It cannot prove lateral agreement with orthophotos. NYSDOT RIS gives lane facts; native lane semantics, footprint + orthophotos, and actual driven/visible output must be reconciled independently.

## Reproduce

Use pinned source Godot with an isolated disk-backed profile per project rules. Supply a JSON path to retain one record per strip (source ID, tile, location and station, official ID, lane counts/widths, shader flags, shoulder-inclusive width and issue reasons). Raw source polygons and the full generated report do not need to be in git.

```sh
godot --headless --path . res://tools/audit_rochester_i490_lane_truth.tscn -- /tmp/i490-lanes.json --require-clear
```

Omit `--require-clear` for a read-only census without failing on known findings. Strict mode must return nonzero until each flagged length has evidence or a separately validated exception. Never loosen the tolerances to certify the current result. Distances are binned by the actual emitted strip midpoint rather than rounding up entire official inventory records.

## Directional corridor review ledger (not runtime authority)

Compile one ledger over the entire local I-490 network before changing the generator. It starts with **all 1,330 mainline source fragments (52.873 directional km)**, traverses actual same-grade portals including unnamed legs, and follows ramp-class continuations to their receiving roads. The 2,085 candidate branch fragments (54.785 directional km) are an **inclusive review set**, not an assertion that all of them belong exclusively to this interstate. For example a neighboring interchange may share the ramp graph. No city geometry, runtime streaming or gameplay routing reads this review ledger.

Original stable source ID + physical endpoints + travel direction identifies a directed arc; display names do not. For each of eight uninterrupted mainline chains (four per direction), stations run across GIS row and tile boundaries rather than resetting every fragment. The file exposes all 16 chain ends and 306 receiving-road contacts; there is **not** yet a joined corridor reference across neighboring chain ends. For all 3,421 directed arcs it records native painted lane count and implied width intervals, source-bound inventory intervals, both pavement widths, lateral paint offset, compiled centers and existing graph successors. Native and inventory intervals use the inner paint line as their reference. They do not establish where that line actually lies in the imagery. A proposed through-lane continuation by ordinal is labeled explicitly and only made at a one-to-one, evidence-matching continuation. Never interpret a valid graph path as permission for a specific lane movement.

The [checked baseline](rochester-i490-review-baseline.json) retains source hashes and the canonical ledger hash. It reports 11,964 native branch strips, 207 unresolved branch-lane decisions and 2,218 continuations that need independent lane evidence. Of the reviewed directed arcs, 68 have no sampled ribbon; 143 have some unassigned station coverage (includes those 68). Some belong to junction aprons; a missing row ribbon does **not** by itself prove an actual hole. Resolve from native asphalt, paint, collision and aerial evidence, not inferred inventory widths. These counts are diagnostics, not a percent complete.

Of those 143 intervals, **three mainline fragments account for only 0.12 m**. The other 140 are on branch arcs, with 3.224 km of aggregate unassigned strip station. Of the 65 completely unsampled branch arcs (1.938 km), 45 belong to registered fork members covering 1.772 km. The native pipeline trims member strips inside some shared fork decks, so do not lay duplicate pavement over these intervals. Prove which surface, paint and collision own each movement. Review the other approaches (including Fairport and Buffalo Road) against their junction trims; do not assume every absent strip belongs to an apron.

**Independent evidence and negative controls.** The [April 2025 City project presentation, existing ramp map p.42](https://monroepes.org/wp-content/uploads/2025/04/NY3537-Riley-Presentation.pdf#page=42) distinguishes separate westbound and eastbound entrances in the South/Clinton/Howell area. Its mapping to three stable input approaches, including the separate Byron feeder present in NYS Streets, is pinned in the [connector checks](rochester-i490-connector-witnesses.json). These first two directed fragments per approach prove identity only, not through-lane paint, continuity or turn authorization. BINs 1050122 and 105012B in the [NYSDOT bridge inventory, p.24](https://www.dot.ny.gov/main/bridgedata/repository/MonroeBridgeData.pdf#page=24) independently identify over-Ramp-Z crossings; georeference the decks and test order in 3D before accepting the overlap. The compiler's connector tests catch removal even when a parallel route survives; a display-name change does not invalidate surviving geometry. A separate Godot fixture puts a divider **1.25 m** off the expected location without altering any deck vertices and checks the physically emitted paint UVs rather than counting valid asphalt triangles. This controlled test is not itself a screenshot or proof of real-world stripe positions.

Rebuild the review artifact into a disk-backed scratch folder with the source checkout, a pinned native Godot and isolated user/config/data directories:

```bash
scene=res://tools/audit_rochester_i490_lane_truth.tscn
compile=tools/compile_rochester_i490_ledger.py
witness=docs/games/festquest-overworld/rochester-i490-connector-witnesses.json
"$GODOT" --headless --path . "$scene" -- "$OUT/main.json" --network "$OUT/graph.jsonl"
python3 "$compile" "$OUT/graph.jsonl" "$OUT/main.json" "$OUT/provisional.json.gz" --branch-ids "$OUT/ids.json"
"$GODOT" --headless --path . "$scene" -- "$OUT/branches.json" --branch-ids "$OUT/ids.json"
python3 "$compile" "$OUT/graph.jsonl" "$OUT/main.json" "$OUT/ledger.json.gz" --branches "$OUT/branches.json" --connector-witnesses "$witness" --summary "$OUT/summary.json"
python3 -m unittest discover -s tools -p test_compile_rochester_i490_ledger.py
"$GODOT" --headless --path . res://tools/verify_rochester_emitted_stripe.tscn
```

The source hash set covers the effective endpoint graph, every native observation and selected direct provenance files; it is a diagnostic fingerprint, not the runtime pack signature. The branch search can under-include missing/unlabeled non-ramp components that do not join an existing port; independently index interchanges, bridges and entrances. Next: verify independent centerlines/stripe endpoints/usable lane envelopes, tie unresolved station intervals to actual apron geometry and validate lane/AI/GPS movement continuity before any replacement generator is accepted.

## Exact inventory width sections (review only)

Export exact registered intervals rather than transferring the native paint
samples back into the generator. Then merge identical source widths and
shoulders across directed GIS rows in corridor station coordinates. The
separate artifact does **not** shape an alignment, reconstruct a physical
taper, assign ramp lane permissions, or feed the runtime:

```bash
scene=res://tools/audit_rochester_i490_lane_truth.tscn
"$GODOT" --headless --path . "$scene" -- "$OUT/main.json" --network "$OUT/graph.jsonl" --inventory "$OUT/registered.jsonl"
python3 tools/compile_rochester_i490_ledger.py "$OUT/graph.jsonl" "$OUT/main.json" "$OUT/ledger.json.gz"
python3 tools/compile_rochester_i490_lane_intents.py "$OUT/ledger.json.gz" "$OUT/registered.jsonl" "$OUT/intents.json.gz"
PYTHONPATH=tools python3 -m unittest discover -s tools -p 'test_compile_rochester_i490*.py'
```

For the current native export this gives 449 spans across eight mainline
chains; one identical cross-section spans 39 source rows. The spans
partition 52.873 directional km into 42.342 km with registered through-width
intent outside authored forks, 4.593 km on protected fork rows, and 5.938 km
without applicable exact inventory outside those rows. These are exact
source-band/whole-fork categories, not the rendered-strip bins above.
The rounded source bands may weld endpoints within 2 mm. Longer gaps and
ambiguous travel direction stay explicit; conflicting overlapping evidence
or a different exact source port fails the build. The 34 registered
lane-count changes and 267 width/shoulder changes between adjacent known
sections are marked as unverified and include a source coordinate for the
next inspection. That coordinate is **not** the physical taper. Use
independent pavement and stripe evidence to constrain where each real
transition starts, ends and preserves the adjacent through lanes. Build
actual continuous cross-sections from those constraints before cutting
tiles. No runtime behavior or playtest readiness changes here.

Generate the complete lane-count imagery request manifest separately:

```bash
python3 tools/plan_rochester_i490_width_witnesses.py "$OUT/intents.json.gz" "$OUT/witness-requests.json"
PYTHONPATH=tools python3 -m unittest discover -s tools -p 'test_plan_rochester_i490*.py'
```

This creates 34 unreviewed request windows (21 eastbound, 13 westbound),
640 m square in EPSG:26918, with a requested 0.3125 m pixel interval.
Use the returned imagery extent and projection before measuring. The
[official 2023 natural-color service](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer)
describes approximately 12-inch resolution; a requested pixel size is not
a measurement accuracy claim. A successful metadata response neither proves
paint is visible nor supplies a taper location. Keep requested metadata
and large images in scratch; save separately reviewed transition endpoints
and unresolved occlusions as evidence.

### Register paint separately from lane ownership

With the source downloads and ArcGIS export metadata already cached:

```bash
python3 tools/render_rochester_i490_witness_strips.py \
  "$OUT/ledger.json.gz" "$OUT/witness-requests.json" "$OUT" "$OUT/station-strips"
python3 tools/review_rochester_i490_paint_evidence.py \
  "$OUT/ledger.json.gz" "$OUT/witness-requests.json" "$OUT" \
  docs/games/festquest-overworld/rochester-i490-initial-paint-review.json \
  "$OUT/first-paint-constraints.json"
```

The strip keeps distance along the directed ledger chain horizontal and
metres to driver right vertical, using the returned UTM export metadata
and oriented pixel centers. Transparent regions mean no imagery or no
continuous mainline in the source chain, not a blank piece of road. The
strip can show both road decks in a crossing and does not resolve which
is the matching deck. Measurements are reprojected from the checked
originals, not taken from the contact sheet. The brightness check catches
gross transcription shifts; it does not distinguish paint from a glint,
concrete joint, or another carriageway.

Initial reviewed cases:

- I-490 westbound at the Inner Loop connection: measured envelope of two
  continuing lanes spans 7.19–7.50 m at three stations, within review
  uncertainty of the 7.32 m nominal section. The divider changes from
  solid to dashed roughly **43–55 m upstream** of the nominal 2→4
  inventory boundary. This is paint, not the beginning of widening.
- I-490 eastbound at the Platt Street connection: the right-side solid
  separator changes to short dashes roughly **120–145 m downstream** of
  the nominal 2→3 inventory boundary. The left-side gore visible upstream
  is distinct; never use it to make right-side through lanes narrower.

Both are partial constraints. The overcrossing obscures part of the
approach. Do not place tapered geometry from these brackets alone. Use
an unobscured survey/as-built section or corroborating imagery, separate
crossing deck elevation, and verify lane ownership before promoting.
No source rasters or game road geometry are committed by this pass.

The [NYS 2020 orthophoto service](https://orthos.its.ny.gov/arcgis/rest/services/wms/2020/MapServer)
independently shows the same separation layouts in the two downtown
windows. The railroad still covers the same surface, so the older
imagery does not promote either case to a surveyed taper.

Use I-490 eastbound at the NY-204 westbound entrance as the first
unobscured physical merge candidate (witness `e83b8235887dbf04`,
mainline `main-472b77ddc660530c`, nominal station 967.889 m).
The ramp enters at driver right and is already a paved strip before its
white edge joins the freeway. The adjacent highway carries two visible
lanes while the ramp opens to a third. Treat the entering surface as a
parallel full-width ramp converging into a shared apron rather than
inventing a lane that grows from zero by shrinking either continuing
lane. The eastbound runway of continuing lane edges, ramp inner edge
and outer pavement edge are visible; the rail crossing is below this
deck in the photo. Before compiling a recipe, bind the exact ramp path
and elevations through the native graph/collider and measure the
specific connection boundaries from the orthophoto. No coordinates or
width rules proposed here are runtime authority.

### NY-204: first repeatable horizontal merge candidate

```bash
python3 tools/compile_rochester_i490_merge_cross_sections.py \
  "$OUT/ledger.json.gz" "$OUT/intents.json.gz" "$OUT/witness-requests.json" "$OUT" \
  docs/games/festquest-overworld/rochester-i490-ny204-merge-review.json \
  "$OUT/ny204-candidate.json" --overlay "$OUT/ny204-candidate-over-aerial.png"
PYTHONPATH=tools python3 -B -m unittest discover -s tools -p 'test_*rochester_i490*.py'
```

The first 64 m candidate produces 113 untiled cross sections. It holds
both continuing lane widths and the entering lane width at the documented
3.6576 m nominal scale. The right-side gap closes monotonically to a
shared painted boundary with a continuous tangent: it does not consume
through-lane width. The fitted edges lie within 0.62 m of the six withheld
paint marks. Those marks were excluded from the sparse fitting controls;
this is a residual inside aerial interpretation uncertainty, not a claim
about survey accuracy. The window keeps the right apron isolated from the
next downstream marking change. The compiler binds the observed ramp to
an identical grade-aware native source port, but no lane permission or
continuous vertical profile follows from port equality alone.

The native Godot audit of the associated ramp and downstream mainline
row found 17 emitted strips. The direction-matched mainline contains
8.71 m of flagged painted width: 4.344, 3.963 and 2.888 m instead of
3.6576 m. The 39.50 m entering branch remains RIS-unmatched in the
native width census. Do not compare the candidate's upstream 64 m to
that downstream failing row as if it already fixed those strips. The
next integration must reconcile both portions, including the downstream
divider offset, the few-metre section with a different deck tier and
the upstream ramp lead-in. Only then can native pavement, paint,
collision, terrain and lane routing share this profile.

Negative tests reject wrong ramp side, a folded world strip, a one-metre
through-lane squeeze, known paint moved onto plain pavement, overlap,
and same-XY/different-tier connections. Equivalent knot input ordering
produces the same station sections. Neither the candidate schema nor
the aerial overlay is an active game asset.

### NY-204: one physical approach proof, not a repaired interchange

The shared Godot section sampler exported 129 current pavement strips from 18 exact
directed-row bindings on the entrance and I-490 approaches. The registered photo
window and the GIS connector are different things: the matching native source
port is at **−6.10 m** relative to the inventory anchor, while the right-side
paint rails meet near **−60 m**. At that earlier contact, the original alignment
places the left pavement about **0.66 m higher** than the right. Neither an equal
source tier nor coincident XY is evidence of a weld. The current downstream
mainline also reaches **7.49%** on a native strip near world XZ
(−8598.6, 1562.0); that is a measured in-game grade, not a surveyed grade or a DOT
compliance finding.

The registered 2023 strip shows a separate dashed marking emerging on the
left between roughly −20 and 0 m, while the right-side short-dot separator
continues past +100 m and meets the right edge farther downstream (around
+120 to +135 m). Cars, shadow and the seam at the crossing make precise marking
origins uncertain. These are independent observations, **not** a verified lane
permission map. The right merge alone cannot explain the native 2→3 lane-count
change. Track both paint boundaries separately and look for an independent
vintage or design source before parameterizing the downstream lane sections.

The isolated experiment feathered the whole ramp cross-section toward the
through-deck edge beginning 33 m before contact, preserving ramp crossfall.
It moved the ramp by at most 0.663 m; the steepest ramp inner-edge grade in the
64 m prototype was 4.33%. Both versions use the production strip emitter and
trimesh collider, not a placeholder plane. Each passed **1,665** inside-lane
ray checks, used 896 pavement triangles, and sampled 54 joined-section edge
pairs. The simulated lip went from **658.6 mm** to **1.1 mm**. Width error was
below 1 mm and maximum mesh/collider vertical deviation was under 0.06 mm.
These figures do not validate the adjacent terrain, outer shoulders, road paint,
grade beyond the window, or a live drive. Up to 1.74 m of the candidate paint
envelope currently lies beyond existing pavement support. The native source
alignment still fails the weld gate and the prototype stays off by default.

Reproduce from the registered case, ledger and horizontal candidate:

1. Run `tools/review_rochester_i490_merge_deck.py prepare LEDGER REQUESTS CASE QA_DIR`
   to derive the exact review arm IDs and row subset.
2. Run `tools/audit_rochester_i490_lane_truth.tscn` headless with
   `-- QA_DIR/baseline.json --branch-ids QA_DIR/rows.json --xyz`.
3. Run `tools/review_rochester_i490_merge_deck.py CANDIDATE QA_DIR/baseline.json
   QA_DIR/arcs.json OUTPUT.json` twice, once without and once with
   `--candidate-weld`. Run Godot headless using
   `--script tools/verify_rochester_i490_merge_deck.gd -- OUTPUT.json` for each.
4. Keep the native baseline red. Only move toward integration once both physical
   marking transitions, the downstream grade, and cut/fill at both ends are
   bounded and validated against the approved source evidence. Do not overwrite
   the runtime road from this prototype.

### NY-204: independent lanes and elevation, not a terrain-shaping problem

Registered 2020 and 2023 photos agree that the left marking first shows a new
dash near **−8 to −6 m**, while the right short-dot separator persists past
**+100 m** and runs into the right edge band around **+119 to +130 m**. The
left edge starts widening before the left dash. Keep the two transitions
independent; neither proves lane-to-lane permissions. Ten 2020 mark samples
are held out for the downstream cross-section fit. The 2024/2025 services returned
an identical blank image for this extent; valid extent/alpha isn't evidence.

The open span is real. The [NYSDOT bridge inventory
(BIN 1048642)](https://www.dot.ny.gov/main/bridgedata/repository/MonroeBridgeData.pdf#page=7)
records eastbound I-490 on a three-span, 75.9 m bridge over CSX/Amtrak. The
[official point](https://gis.dot.ny.gov/hostingny/rest/services/Asset/NYSDOT_Structures/FeatureServer/0)
maps to +31.875 m, 0.04 m from the center in this review grid, distinct from
the westbound bridge or I-490 over NY-204 about 223 m back. The conservative
−22 to +79 m no-fill guard covers the oblique structure; it is not a survey.

**Cause of the false hump:** native source 442397384 follows the inventory
approach profile, which rises from about 179.9 m to 182.5 m while the observed
road falls. The coupled fit rejects ground returns on elevated-tagged rows
when inferred height differs from ground by at least 1.5 m. That guards against
lower underpass returns but does not establish an upper roadway *outside* the
carrier span. Existing vendored points confirm the discrepancy. The 12,495
Godot terrain probes establish intentional free space under the bridge. A
smooth candidate tied to the *existing* outside approach grades barely moves
the peak (7.48% to 7.42%) and leaves the road floating. Filling underneath
would conceal the grade error and risk burying the rail opening.

Independent [FEMA/NY classified lidar](https://gisdata.ny.gov/elevation/LIDAR/FEMA_2019/Monroe/18TTN775790.las)
verified 36 class-17 lane-interior bridge bins and 84 class-2 road-course bins
outside the guard. Game deck median disagreement inside was 0.12 m; outside,
the largest game excess was **3.02 m at +118 m**. The observed 12 m-window grade
remains at or below 1.5% versus the abrupt simulated 7.49%. A continuous
**−100 to +162 m** center course fit based on 135 eligible observations and
66 holdouts had a maximum holdout residual of **0.034 m** and peak grade of
**1.41%**. These are fit results in an approximate NAD83/NAVD88 overlay,
not a survey-accuracy claim. Ground returns beneath the upper deck were excluded.

Use the existing exact-source companion/inventory compiler for integration.
Continue past both fit endpoints until the new profile can tie in without
recreating a hump: the full-height difference isn't resolved at +162 m.
Measure the ramp's own station/height bands before deciding how much to move
either arm, rather than assuming the earlier 0.66 m ramp-only lift is right.
Keep both carriageways and the lower rail opening separate. The profile still
needs a terrain/shoulder, crown, paint and collider check and a native drive.
Default road assets remain unchanged.

### Extended approach and ramp trial (NY-204 / I-490 EB)

[Extended classified observations and Godot proof](rochester-i490-ny204-extended-grade-review.json)
cover −370 to +550 m on the through lanes and −300 to the shared port on
the ramp's own course. The mainline does **not** tie cleanly in either
direction. It is 1.60 m high west of the merge at −190 m and still 0.29 m
high at +550 m; the apparently separate NY-204 upper span west of the merge
also runs high against its own class-17 returns (2.18 m at −230 m). Keep it
distinct from the CSX span. Near the merge, the ramp is mostly within 0.05 to
0.10 m of its own class-2 observations; raising the entire ramp by the
original 0.66 m would be wrong.

The QA-only grade compiler reused the exact-edge DeckRepairs matcher and
native RoadSections with the registered lane geometry. At the downstream
approach (+79 to +165 m), the steepest sampled grade dropped from 7.48% to
1.59%. The measured remaining collision lip fell from 0.659 m to 0.075 m
before a seam correction. The residual correction is at most 0.084 m and
keeps the ramp edge under 1.71% after paint contact. The mesh collider
check probes 1,665 lane positions and 54 seam pairs. This is still an
experiment: its outer sections deliberately tie into the uncorrected game
grade (not independent survey ties), and the lateral candidate still
extends outside old pavement by up to 1.74 m. The default lane widths,
terrain envelope, deck supports, routing and playtest remain unchanged.
Do not ship a grade-only workaround or count the remaining width flags as
fixed.

### Lane-owned pavement and tile clipping trial (NY-204 / I-490 EB)

The [physical trial controls](rochester-i490-ny204-pavement-review.json)
carry two continuous 3.6576 m through slots on one shared edge datum.
Left widening and the left dash are separate from the right auxiliary stripe
and taper. An actual non-travel slot distinguishes the open area between
approaches from the paved chevron apron. No ramp or merge gets a second
triangle over the through lanes. The ten independent paint offsets agree
within 0.155 m with these review controls, not a survey accuracy claim.

The off-default compiler cuts 5,256 accepted triangles into 5,324 faces
across two native-sized tiles with no area loss; 34 triangles cross the tile
boundary. Godot uses those exact faces for both isolated render meshes and
collision: 13,275 probes, 180 intentional open-apron samples, no unresolved
missing or extra collision, 34 shared-seam rays, and under 1 mm through-width
error. Three point rays along exact longitudinal triangle edges were
half-open at engine precision; probes 1 mm to either side hit the same
continuous surface. This is not a driving result. The review has no
production paint/route handoff, terrain cut/fill or bridge supports; no
default assets have been published.

### NY‑204 eastbound: witness-bound ramp and shared consumers

A single photo feature was doing two jobs. The ramp's inner painted edge
becomes a dotted separator around station −60. The solid **outer** stripe
in both available vintages still curves past that point. Forcing the
auxiliary geometry to become tangent on the inner marking's station
truncates the curve. The optional `--aux-witness` compile uses the new
source-bound outer-stripe samples and searches a monotone Bernstein fit
whose final three coefficients are zero. This keeps the approach smooth
through its physical tangent and exactly preserves the two 12-ft through
slots and the full-width auxiliary before its downstream taper. The
revised trial tends to that tangent at −36, separate from the painted
separator and the pavement/apron weld. The model stays within 0.395 m of
2020 holdouts and 0.263 m of withheld 2023 samples. This fits a visible
mark; neither image establishes lane-change permissions or survey accuracy.

Run `tools/fit_rochester_i490_upstream_collar.py` after the shared pavement
compile. It verifies the input digests and changes only the four
exposed shoulders, leaving the lane and marking controls unchanged.
The −93 m upstream plane now matches both grade-candidate footprints,
removing 1.485 m of unmatched new pavement and 2.866 m of unmatched
retained pavement, without paving the open gore; original geometry is
restored from −72 onward. This is a horizontal proof only: baseline
driving surfaces at that cut still disagree by up to 0.97 m in height.
At +155, the review surface is up to 2.658 m below the incumbent one,
and 2.687 m of its combined shoulder/road width has no incumbent match.
Grade-candidate interior lane samples reduce that height difference
to 21 mm but **do not** fix the external joint. Both photo vintages still
show three lanes beyond +155 through approximately +245. Don't taper
them to match a narrow native shoulder or tie this deck back to the
wrong incumbent height. Use a longer witnessed alignment plus real
support profiles and source-owned replacement boundaries.

`tools/compile_rochester_i490_pavement_consumers.py` maps lane centers and
stripe samples directly onto the same baked triangles used by wheel
collision. It emits only same-lane longitudinal continuations. It does
not add any legal cross-lane successor or mark the lane-termination as
a legal merge. With the latest review collar, the native 13,475 pavement
rays detected no holes or unexpected ground; 210 open-gore samples
correctly found no new road, and 34 shared seam rays passed. All 1,637
interior lane-center samples and 1,863 stripe edge/center samples hit
the candidate's exact two tile colliders. Replicated seam vertices
match in world coordinates and both through widths stay within 1 mm
of 3.6576 m. These isolated tests deliberately do not mount a second
copy of the production route or certify the external seams.

`tools/verify_rochester_i490_candidate_drive.tscn` uses the shipped sedan,
motorcycle and GPS guidance over the exact candidate collision: both
through lanes and the auxiliary-local route passed. The same controller
at the same approximate 49 mph test pace missed the 0.95 m lateral
tolerance on the preceding auxiliary path (1.19 m); it now stays within
0.80 m on the revised path, with 100% sampled ground contact. Both through
tests traversed the two compiled tile owners and stayed within 0.40 m
of center. The auxiliary test doesn't cross the same tile boundary;
that's the geometry's actual extent. This is an internal controlled
speed, not a presumed real-world ramp speed or public playtest.

`tools/verify_rochester_i490_pavement_seating.tscn` overlays the existing
pavement envelope onto real terrain samples and runs each quality tier.
The cut-only review cleared 36 upper intrusions while leaving over 15,000
deep samples under the deck; omitting the incumbent envelope does not
materially change the underlying lack of support. A bounded downstream
embankment trial reduces deep samples over its measured inner window
from 3,124 to 292. An independent upstream trial with coarse-lattice
protection for the open gore reduces its deep core samples from 1,805
to 698. It leaves the sampled gore center and 21,360 protected bridge
samples unchanged. Neither trial resolves the full under-deck support
or proves the boundary tie on the surrounding shoulders and abutments.
This is not replacement ground,
bridge supports, or an as-built abutment design. The compiled trial
inputs and artifacts remain on Xena. No production profiles, route
graphs, terrain packs or default settings changed.
