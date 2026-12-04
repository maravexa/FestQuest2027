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
