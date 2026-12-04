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
All **4,263** open markers, source feature IDs, world coordinates and measured
limits are also in [the compressed CSV](rochester-road-screen-open.csv.gz).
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
I-390 (532), S-390 (240), I-590 (214) and S-590 (160). A particularly severe
remaining I-490 edge at (−2963.20, −564.02), source 515877642, measures 48.1%
over 4.6 m. This ID has no bound bridge inventory record: establish the
ground/structure relationship and adjacent grade-separated courses; fit tie-in
heights and physical clearance before touching the underlying terrain.
For undersized radii beyond the current pavement footprint, edit lane
alignments with their ROW/parcels, medians and endpoints together.
The 177 historical acute intersection/approach-angle screens require
source/sight-line review, **not** mechanically rotating Rochester streets.
Bridge supports and distant visual detailing are independent of drive height.
