# Rochester road geometry audit

Press **B** to enter Dev Build Mode. The minimap audit chip starts a background
scan of the complete loaded Rochester road pack, not just loaded scenery
tiles. Orange triangles are measured screening warnings; purple diamonds
identify geometry to review. Press **M** for the map, pan or zoom to a corridor,
then select a marker or page the local list. The details give the measurement,
threshold, and basis. Ordinary play does not start or display the audit.
No road is automatically edited.

## What is measured

| Check | Measurement | V1 interpretation |
|---|---|---|
| Grade | Absolute rise / horizontal run between production-section samples, in percent. Very short samples are skipped. | Assumed interstate envelope or explicit game QA threshold for the other classes. |
| Crest / sag | Change in the two chord grades divided into their midpoint spacing, in metres per percentage point of grade difference. | Approximate equivalent K, not a designed vertical-curve length or sight-distance proof. |
| Highway curve and banking | Radius through three centerline samples, including exact same-route and same-level through ports. Signed net edge-to-edge crossfall is positive when the outside edge is higher. | Radius against the assumed envelope. Net-bank/crown reviews do not assert a required superelevation rate. |
| At-grade skew | Acute crossing angle of distinct named ordinary road approaches at an exact at-grade junction. | Review when more than 30° from a right angle. This excludes ramps, ambiguous ports and near-opposing arms. It does not measure visibility. |

The freeway screen uses **assumed** 60 mph design speed, rolling terrain,
8% max superelevation, 4% max grade and 1,200 ft (365.76 m) minimum radius.
[NYSDOT Highway Design Manual, Chapter 2, Exhibit 2-2](https://www.dot.ny.gov/divisions/engineering/design/dqab/hdm/hdm-repository/chapt_02.pdf#page=42)
documents that example and alternate terrain and bank assumptions. The
[2026 revision](https://eieb.dot.ny.gov/publiceiebdocuments/Details/15698)
takes effect December 31, 2026 for relevant projects. Chapter 2's
[radius/superelevation tables](https://www.dot.ny.gov/divisions/engineering/design/dqab/hdm/hdm-repository/chapt_02.pdf#page=89)
also allow normal crown in suitable contexts; our bank prompt is a game QA
check, not a blanket rule that all turns must be banked.
[Chapter 5, §5.9.3.3](https://www.dot.ny.gov/divisions/engineering/design/dqab/hdm/hdm-repository/chapt_05.pdf#page=108)
is the guidance for flagging skew for review, not a mandatory rebuild.
[FHWA's alignment overview](https://www.fhwa.dot.gov/publications/research/safety/17098/009.cfm)
describes the K framework; grade-change review thresholds here are gameplay QA.

The GIS pack does not establish as-built design speed, crossfall, corridor
classification or approved design exceptions. Posted speed is never used as
a substitute for design speed. A road-design professional needs those inputs
and applicable criteria to establish compliance. Short fragmented curves,
unknown or unsampled rows, ramp geometry, sight distance, drainage, lane
widths, bridge clearance and the detailed superelevation transitions need
separate assessment. Grade hierarchy is used for topology, not elevation.

## Reuse in an authored map

`ff27/scripts/roads/road_geometry_auditor.gd` is independent of Rochester.
Pass ordered frames (`mid`, `left`, `right` world-metre Vector3s), a stable
road name/source ID, and a profile dictionary to `inspect()`. Profile keys
are documented at the function. Use `inspect_through()` at real geometry
continuations and `inspect_intersection()` when the caller knows the ports
are an at-grade road intersection. No road alignment, node or physics object
is modified by this API. Use `index()` for overlay queries. It groups nearby
findings by location and type without losing the retained measured value or
source. Build a validated mod/editor profile registry as a later deliverable;
this first release exposes the reusable API, not a new mod UI.

For Rochester the audit walks the same road sections as pavement including
the authored West Main edge cuts, road crowns and Ford profile. In v1 inspect
and rank findings before proposing a scoped alignment repair. Verify each
repair through the same auditor, physical collision, and rendered approach.
Fix vertical geometry before assuming more camber will correct the drive.

```sh
godot --headless --path . res://tools/verify_rochester_dot_audit.tscn
godot --headless --path . res://tools/verify_rochester_road_audit_view.tscn
FQ_AUDIT_GODOT=/path/to/pinned/godot FQ_ROAD_AUDIT_DOT=1 bash tools/capture_rochester_road_audit.sh
```

## Network repairs and unresolved register (2026-12-04, Xena)

Use **Dev → map road audit** for spatial inspection (the existing Dev overlay).
The latest survey pass below has **4,178** open markers. Their source feature IDs,
world coordinates and measured limits are in [the compressed CSV](rochester-road-screen-open.csv.gz).
Regenerate a detailed JSON after editing by setting `FQ_ROAD_ISSUES_JSON` to
a writable absolute path when running the DOT audit scene above. Neither the
thresholds nor the DOT detector changed in this repair. The same 36,402 rows
were checked; 418 out-of-scope and 871 too short/without a measurable
cross-section were not silently counted as clean.

| Grouped finding | Before | After |
|---|---:|---:|
| Excessive grade | 1,317 | 1,181 |
| Abrupt crest | 1,567 | 1,316 |
| Abrupt sag | 1,363 | 1,095 |
| Tight radius | 822 | 454 |
| Crossfall/bank | 659 | 40 |
| Acute intersection | 177 | 177 |
| **Total** | **5,905** | **4,263** |

**Geometry, not a map-UI change.** The offline fitter conditions short
terrain ripples along continuous, named ground-level courses (19,406 source
spans; 793.98 km). Up/down offsets are bounded at +0.27/−0.66 m, with zero
near protected junctions, surveyed controls and grade separations. At through
freeway ports the shared rendered and drivable cross-section receives an
actual tangent-continuous lateral easement (≤0.90 m from the source chord) and
representative signed banking up to 4%. The input GIS vertices did not move;
the resulting road surface **between** them did. These are not surveyed banks.

**Crossings.** The Gates I-490 carriageways and merge, upper Exit 9A,
both I-490 Erie Canal bridges and their merge, plus two identified
two-tier crossings (NYSDOT BINs 1040262, 1052192) have new continuous
elevation fits. On the Gates I-490 EB/WB and upper-ramp test sections, peak
absolute modeled grades fell from 19.84/24.18/31.50% to 3.05/3.55/5.21%;
at the canal, the west/east maxima fell from 36.10/31.50% to 3.57/2.13%.
The BIN identity is source evidence; prescribed upper-deck elevations here
are representative fits, **not** NYSDOT-surveyed deck heights. The general
fitter rejects ambiguous tiers, occupied branches, insufficient clearances
and unsupported approaches instead of publishing an attractive floating deck.
Across the **20 active** fitted profiles (including earlier work), tests
sampled 5.645 km every ≤2 m: the length exceeding 12% fell from 1.030 km on
imported surfaces to zero. This is not a measurement of the whole network.

**Evidence and boot cost.** Through the actual main menu into the overworld
on Xena's RX 6700 XT, native 1080p High, three road-surface rays at the same
Gates XY returned 162.128/168.654/175.250 m. The motorcycle, mounted and
settled before seeding its initial forward speed, traversed a 65.17 m
middle-deck segment, peaked at 66.60 mph and registered 0 airborne ticks
across 134 physics ticks. This is a short pass, not a 140 mph citywide test.
West and east static screenshots were checked; sampled present p95 was
33.2/27.7 ms, not an unloaded GPU performance benchmark. Use
`FQ_ROAD_AUDIT_GATES=1 FQ_GATES_RIDE=1 FQ_ROAD_AUDIT_SKIP_DRIVE=1` and
`FQ_ROAD_AUDIT_VIEWS=gates-westbound-three-decks,gates-eastbound-crossing`
with the native capture script to reproduce. The 748,093-byte offline pack
checked both source hashes and the supplied rows' source identities and took
288 ms to prepare in the data loader in one run. The optional full debug
scan took 22.0 s, not a per-frame cost; PCs and cache state will vary.

**Remaining work is real.** 1,635 warnings and 2,628 review markers are not
equivalent to confirmed defects or compliant roads. Start with I-490 (985),
I-390 (532), S-390 (240), I-590 (214) and S-590 (160). At this first checkpoint, the
I-490 edge at (−2963.20, −564.02), source 515877642, measures 48.1%
over 4.6 m. This ID has no bound bridge inventory record. The second pass below reconstructs
its actual pavement from independent classified elevation measurements.
For undersized radii beyond the current pavement footprint, edit lane
alignments with their ROW/parcels, medians and endpoints together.
The 177 historical acute intersection/approach-angle screens require
source/sight-line review, **not** mechanically rotating Rochester streets.
Bridge supports and distant visual detailing are independent of drive height.

### Second pass: follow the evidence above bare earth

The USGS 3DEP central NY lidar project distinguishes the pavement atop a bridge
(ASPRS class 17) from ground below it (class 2). The estimated ground around
I-390 was about 158 m where the actual instrument returns cluster near 172.75 m.
A linear four-metre offset based on an ordinal GIS connectivity tag cannot
represent this: the source even goes back to level 0 **on that bridge**.

We inspected six nearby course traces including ground-level tie-ins, sampled
at roughly 9 m or closer in the
[public EPT cloud](https://usgs-lidar-public.s3.us-west-2.amazonaws.com/NY_FEMAR2_Central_3_2018/ept.json).
The compact [reviewable observation set](../../../tools/data/rochester-lidar-profiles-20261204.json)
contains 569 retained positions: 240 bridge-classified plus 329 ground/approach
medians. Every station records model coordinates, source class, point count and
median; a model is not new survey data. Class-17 returns identify the span, **not**
the number, location or foundation of its piers. The existing framing component
now makes closed soffits/girders there, including at falsely ground-tagged
stations, but does not infer piers over unverified rail or water space.

| Carriageways | Fitted distance, both | Old peak absolute grades | New |
|---|---:|---:|---:|
| I-490 Mt Read/Ames corridor | 1,527 m | 48.22% / 35.62% | 4.12% / 5.01% |
| I-390 Genesee/Scottsville | 1,902 m | 50.32% / 39.43% | 3.44% / 3.41% |
| NY-590 Ridge corridor | 1,163 m | 46.20% / 31.40% | 5.42% / 2.71% |

All six courses join the exact original approaches and hold shared branch
heights (including the Ames St, Scottsville Rd and East Ridge Rd ramp mouths).
They do not snap together the two directions. The worst road-to-observation
difference was 0.89 m, at an unchanged Ridge ramp tie; per-course p95 ranged
from 0.025 to 0.600 m (inclusive of stations used as interpolation knots).
Of the three originally flagged feature IDs, 515877642 retains a radius
screen, but **none retains the original grade warning**.

Native Xena 1080p High, main menu → Overworld: three actual physics ray hits
against the road-surface collision were **167.994**, **171.744**, and **127.901 m**
versus observed **167.83**, **171.59**, and **127.83 m**. Max discrepancy 0.165 m,
including modeled crown. The native Gates motorcycle run described above is the
at-speed validation; these three are independent collision checks and rendered
views, **not** an end-to-end ride through all six courses. The Ames screenshot
exposes additional short lane dashes at a lane-layout seam; their origin is
not confirmed against a pre-repair shot. At Ridge, paint still reads as a single
lane at this location. Road paint/width, support detailing and the surrounding
landscape are not closed by this geometry result.

The repeated unchanged full scan is now **4,178** grouped markers, down from
4,263 after the first checkpoint and 5,905 originally. Breakdown: 1,145 grade,
1,292 crest, 1,070 sag, 454 radius, 40 bank and 177 skew (1,599 warnings /
2,579 reviews). The protected network fit now covers 19,356 at-grade rows;
792.14 km of eligible roads and 746,318 bytes on disk; latest worker prepare
took 340 ms on Xena. The six surveyed profiles take priority. Across all 26 exact profiles
(10.237 km), 1.561 km of raw imported grade above 12% is now 0 m. No global
map-compliance claim. The next high-severity records include western I-490
437634428 (45.4%/4.4 m) at (−8570.66, 573.11), central I-490 442396385
(38.9%/2.8 m), and parkway P-947A 441651300 (116.1%/3.5 m). Inspect actual
lower and upper travel paths for those, not ordinal tags.

```sh
FQ_ROAD_ISSUES_JSON=/tmp/road-issues.json godot --headless --path . tools/verify_rochester_dot_audit.tscn
python3 -B tools/export_rochester_dot_register.py /tmp/road-issues.json docs/games/festquest-overworld/rochester-road-screen-open.csv.gz
FQ_ROAD_AUDIT_SURVEY=1 FQ_ROAD_AUDIT_SKIP_DRIVE=1 \
FQ_ROAD_AUDIT_VIEWS=ames-surveyed-deck,genesee-surveyed-deck,ridge-surveyed-deck \
FQ_AUDIT_GODOT=/path/to/pinned/godot bash tools/capture_rochester_road_audit.sh
```

## Connected at-grade profiles and earthwork

Bare-earth elevation remains the source for the city landscape, but it is
not a surveyed driving surface. The offline road fit now uses a wider
longitudinal window along exact same-route, same-level chains. It selects
the stronger fit only when the sampled curvature falls without a material
increase in maximum grade or area over the game screen. The old fit is
the fallback. End collars preserve junction ties. True bridge buffers
remain in place, while prior ordinary at-grade windows reserve only their
exact spans, rather than blocking a parallel carriageway. The approved
millimetre corrections still feed the same mesh, collision and road
height lookup; this does not alter the horizontal road graph.

On fitted at-grade corridors the terrain can now form low fills as well
as cuts. Shoulder shaping follows the pavement and feathers into the
original ground. Existing grade-separated profiles remain in their own
vertical model. Fill is bounded and clipped beneath any nearby ordinary
pavement so it cannot cover an adjacent carriageway. This is a game
landform fit, not a survey or a DOT compliance claim.

Bake: 22,110 corrected spans / 921.29 km, including 549.34 km in 2,387
more strongly fitted chains. The largest baked pavement shift was +0.70 m
up and -1.12 m down. Godot 4.7.2 checked the same 36,402 road rows with
the same audit thresholds:

| Screen | Before | After |
| --- | ---: | ---: |
| Grade | 1,145 | 1,067 |
| Crest | 1,292 | 1,173 |
| Sag | 1,070 | 955 |
| Curve radius | 454 | 454 |
| Bank | 40 | 40 |
| Junction skew | 177 | 177 |
| Total | 4,178 | 3,866 |

East I-490 source 515877624 (around X 7,282 / Z 3,495) had five
grade warnings, the worst 9.00%, and seven crest/sag reviews. All twelve
clear on the new rendered/physical road sections; its sampled peak is 1.98%.
The opposite
carriageway retains its separately qualified ordinary windows and
has one more sag review outside those windows. West I-490 source
442396303 near X -2,480 / Z -560 drops its 4.48% grade warning and
crest review. Its raised proof stations had up to 0.70 m of supporting
fill, with a residual pavement-to-terrain separation of at most 0.251 m
at those stations. There are still 3,866 screens in the register.
Major interchange reconstruction, horizontal lane taper details
and grade-separated structures require source work rather than
stronger DEM smoothing.

Rebuild with the existing Python 3 + NumPy offline tool:

    python3 -B tools/bake_rochester_network_alignment.py

The production verification fixture is
res://tools/verify_rochester_at_grade_earthwork.tscn.
