# Rochester bridge grades: what is actually covered

[Per-BIN audit (TSV)](rochester-bridge-body-audit.tsv) lists **all 397** NYSDOT structure records in the clipped regional survey, including every exclusion. The official Rochester boundary contains 168 of these records. **72 city road decks / 150 regional road decks** now have a securely matched upper roadway with native grade measurements. The previous regional reader bound 132. Ten new binds came from municipal public roads, eight from checked NYS source/route aliases. Another five city / seven regional structures have separate bespoke models. A river, rail crossing, pedestrian walkway and stacked ramp at the same coordinates are not necessarily a public road deck.

The other 91 city records comprise 59 nonroad or ambiguously named ramp carriers, 28 outside the supported structural families, and four outside the length/span bounds. The regional window also has 73 eligible road-carrier records not securely matched to a shipped road. Do not interpret a zero grade-failure count as proof that every physical structure or open-world approach is represented or surveyed. Surface grade, support framing, clearance measurements, crest/drivability and DOT certification are distinct. The audit does not certify real-world safety or set a universal engineering grade.

## Why roads were launching vehicles

NYS street levels express topology, not metres of asphalt elevation. Most imported roads on bridges formerly sampled the underlying earth plus a level offset. A valley bottom or ground-class underpass thus produced a dip or a short ramp on the upper carriageway. Flattening an entire road from a screenshot would also flatten the lower road and break adjoining ramps.

* Bind the carried centerline to the official crossing identifier, exact NYS road identity, direction, XY and tier. A nearby lower road is not acceptable.
* Fit the upper deck to publicly available 2018 USGS 3DEP classified deck returns (1,574 sampled station medians for 141/150 BINs); ground or exposed lower-road samples (21,720) do not set the height of the upper deck. Sparse evidence remains explicitly inferred. One classified station gives elevation, not a measured longitudinal slope.
* Fit approaches on actual longitudinal stationing. Couple vertically separated crossings with clearance inequalities, equal-tier shared ports with common heights, and smoothly stop adjustments at exterior ties. Preserve earlier surveyed geometry; rejoin a neighboring synthetic endpoint over its full approach to the next actual control, rather than just the last GIS segment. No per-frame solve, network request or full-region mesh is involved.
* The offline solve here touched 3,064 adjacent source rows within bounded collars and solved 31,343 elevation points with 130 crossing constraints. The shipping compressed asset is about 205 KiB. Exact source bindings determine applicability at load. Models supplied by a mod do not inherit an unrelated street's profile by name.

## Native evidence

The verifier samples each bound, physically identified *bridge body* at intervals no longer than one metre in the game. It computes maximum absolute rise/run over about four metres, across source edges as needed; this is separate from the potentially much longer approach envelope. Results use the ordinary Godot world-surface function, not a plot of the solver's internal targets.

| Native bridge-body result | Before | After |
| --- | ---: | ---: |
| City BINs over 12% in a ~4 m window (of 72) | 49 | 0 |
| Regional BINs over 12% in that window (of 150) | 111 | 0 |
| Worst short window in city | 50.32% | 9.88% |
| Worst short window in region | 50.32% | 10.93% |
| North Street / Inner Loop, BIN 1050060 | 33.17% | 0.74% |
| I-490 over ramp, BIN 1093810 | 38.07% | 4.89% |
| NY 15A over the Erie Canal, BIN 4443310 | 39.36% | 6.00% |
| I-490 BINs 1023021 / 1048642 | 45.36% / 26.15% | 0.42% / 4.53% |

The shortest ~1 m intervals reach 13.09%; not all real approaches are flat. No sampled grade-tier crossing clearance regressed past its guard; no adjacent bridge-body sample split had a height step above 12 cm. The 71 direct class-17 fits each had median absolute disagreement to the observed station heights of at most 0.173 m. The TSV includes actual per-BIN errors, including inherited, partially constrained and inferred fits; the 0.173 m result is **not** a claim about those categories. This is agreement to evidence used in fitting, not a separate survey.

The physical collision test enters the overworld through the menus and drives the production sedan across North Street and separately underneath it. It covered 108.9 m on the upper deck and 102.8 m below: all 411/398 physics frames on-floor, no crest launch. Near the crossing the car was at 159.64 m versus 153.89 m on the other run. The adjacent legacy I-490 BIN1040262 fitted course remained within its original 3.8% cap across its 618.1 m route (−2.69% to +1.42%). Ordinary-road exact-port, legacy deck/survey and structural-framing tests remain separate regression gates.

### Cumberland junction / North Street bridge appearance

The bridge's north terminal roadway is drawn by the Cumberland Street four-way junction, not a standalone road strip. That patch fully trims the last 9.41 m road row. At the nominal abutment station, the underside sits within existing terrain, so a free-standing full-width support there would be wrong. At the mouth of that same patch, the two cheeks are exposed: each now uses a small grounded wing made by the shared structural kit. Each wing's complete candidate footprint is tested against the emitted junction triangles, actual ground, water and neighboring live road envelopes. The lower I-490 crossing and unsafe center/other-end bearing locations remain open. The map adds two supports to the existing mesh batch and no second road collider, asphalt, lane geometry, or height profile.

The whole-region support test adds exactly two grounded wing positions at this crossing. A physics ray hits each wing structure without hitting a duplicate roadway collider, and the separate production sedan test drives both levels. This validates modeled clearances and attachment, not the exact design or materials of the real infrastructure.

### Outside edge barriers and heavier piers

The generic framing component now follows live roadway sections for both outside bridge edges. Raised sections with proven inventory/survey/crossing evidence can install a 1.08 m chamfered concrete parapet. Where the existing sidewalk actually extends outside the road, the barrier follows its raised outer fascia rather than crossing the walking strip. Bridge guardrails stay off unrelated lower tiers and keep accepted openings clear. Barriers neither reroute vehicles nor replace pavement surface collision. The existing weathered concrete scan uses one world-aligned material on the batched frame and rails, so it does not reset at tile edges or add a new per-pier draw. Vertical proportions are inspired by [NYSDOT Bridge Manual §6.3](https://www.dot.ny.gov/divisions/engineering/structures/manuals/bridge-manual-usc) and [Bridge Detail Sheets](https://www.dot.ny.gov/main/business-center/engineering/cadd-info/drawings/bridge-detail-sheets-usc), not certified crash-tested installations or a map of exact real-world parapet models.

Across the full native fixture, 145 bound structures gained outer edge protection (21.67 km both sides combined on 166 tiles), including six sidewalk source identities. Ninety-four exact cross-tile rail endpoints have no vertical step. Five inventory structures remain outside this generic guard for existing bespoke or opening/visibility safety reasons. The understructure uses a wider visibly solid concrete shaft and stepped cap only when a full enlarged footprint has ground and clears water and nearby lower roads. There are 109 safe enlarged footings; tight positions retain their already accepted compact shape. Minimum accepted lower clearance remains 4.8 m. A native collision ray identified the guardrail and pier as separate shapes on the shared per-tile structural body. Driving both existing test stretches on the North Street upper and I‑490 lower decks continued to work.

### Divided highways: check the other carriageway

A BIN's original binding can cover one carriageway without constraining the other.
At **I-490 Exit 23 / Allen Creek (1048880)**, the westbound street tier rose a
synthetic four metres across 15.7 m. The nearby eastbound profile was smoother
but still several metres above the observed road course. The independent USGS
class-2 station strips are dense and track both carriageways continuously across
this short frame. They constrain the modeled road course here; they are not a
survey of the frame interior or the stream bed. At **NY-590 / Browncroft Blvd
(1026059)**, the northbound road over NY-286 is now tied to returns on its own
approaches and to a *laterally transferred* class-17 control from the southbound
deck at the crossing. The latter is a model assumption, not a measurement of
northbound crossfall. NY-286 keeps its own lower road, while the adjoining Linden ramps follow their
own class-2 road-course strips. The old eastbound exit rose to 123.63 m where
the source changes name at the creek; both named halves now meet at the
observed 119.86 m. The westbound entrance has its own longitudinal alignment;
neither ramp is just snapped to the freeway next to it.

The roadway cross-sections shared by rendering and collision give these
centerline peak grades at the reported spots: westbound I-490 **27.50% to
2.09%**, eastbound creek approach **10.18% to 1.81%**, northbound NY-590
**21.98% to 0.77%**. On the named bridge/transition rows the steepest tested
wheel track is **2.10%**. A separate 3.53 m ramp-merge nose where the crown is
restored reaches **4.87%** at the left wheel track. Browncroft pavement
reference levels are separated by 4.819 m northbound and 4.625 m southbound
(not overhead clearance measurements).

Regenerate or verify the compact, exact-source controls with
`python3 tools/bake_rochester_companion_carriageways.py --check`. The native
`res://tools/verify_rochester_companion_carriageways.tscn` regression includes
39 road rows, withheld survey points, both merge noses, the eastbound street-name transition, and both Browncroft levels. The two ramps peak at 3.99% on the measured wheel tracks.
To reproduce fixed camera views on a private display, set
`FQ_ROAD_AUDIT_COMPANIONS=1 FQ_ROAD_AUDIT_SKIP_DRIVE=1` when running
`tools/capture_rochester_road_audit.sh`.

### NY-104 at Irondequoit Bay

The [NYSDOT crossing](https://www.dot.ny.gov/portal/page/portal/news/traveler-advisories/2025/2025-08-121)
runs across the northern terrain-extension pack. The bare-earth import put both
mainlines near the water surface and then climbed the banks through the
abutments. The statewide relative tiers also label parts of the west landing
as zero; those tiers describe topology, not altitude or whether a bridge is
present. A 44.64% north-side pavement grade at the east bank and 35.40% on the
companion carriageway were model defects; the opposite shore reached 35.01%.

Both courses now use independent [USGS 3DEP class-17 deck and class-2 asphalt
returns](https://usgs-lidar-public.s3.us-west-2.amazonaws.com/NY_FEMAR2_Central_3_2018/ept.json),
with observation counts and spread pinned in
`tools/data/rochester-ny104-bay-lidar.json`. The deck gently climbs toward
Webster from about 99.0 to 103.8 m NAVD88; the approach rises separately.
Across 31 shipped source fragments the pavement samples peak at **0.96% on
the deck** and **3.80% over both complete fitted courses** including approaches.
Withheld observations cover the main span and grade-zero landing; the existing
shared Webster ramp tie remains unchanged. The exact-source model does not
replace the road outside the observed span or alter the lower geography.

This is a vertical road fix, not a certified bridge survey or a new model of
the trusses, pier geometry, or lane counts. Use the companion verifier and
`FQ_ROAD_AUDIT_BAY=1 FQ_ROAD_AUDIT_SKIP_DRIVE=1` for the fixed bridge viewpoints.

## Reproduce

Sources: [NYSDOT bridge inventory](https://gis.dot.ny.gov/hostingny/rest/services/Asset/NYSDOT_Structures/FeatureServer/0), [City of Rochester boundary](https://maps.cityofrochester.gov/server/rest/services/Hosted/City_Boundary/FeatureServer/0), [USGS 3DEP NY FEMA Region 2 Central 2018 EPT](https://usgs-lidar-public.s3.us-west-2.amazonaws.com/NY_FEMAR2_Central_3_2018/ept.json). Projection is NAD83/UTM 18N for the frozen road inventory; vertical evidence is metre NAVD88. Modern reconstruction/excavation and unclassified decks can disagree with 2018 imagery.

1. From the repository root, fetch/recheck the binding: `python3 tools/bake_rochester_bridge_framing.py --fetch --inventory /tmp/bridge-inventory.json --check`. Source changes are intentionally not silently accepted.
2. Run `FQ_BRIDGE_BASE_PATH=/tmp/bridge-base.json godot --headless --path . res://tools/dump_rochester_bridge_base.tscn`. This exports the prior native alignment without the solution being fitted.
3. Cached, public station evidence is under `tools/data/rochester-bridge-*-lidar.json.gz`. To refresh, the optional Python sampler needs numpy and laspy with a LAZ backend. Run `tools/sample_rochester_bridge_lidar.py` using Python and then again with `--ground /tmp/bridge-base.json`. No LAZ reader or network access needed in-game.
4. `OPENBLAS_NUM_THREADS=1 python3 tools/bake_rochester_inventory_profiles.py /tmp/bridge-base.json`. The bake uses NumPy; only the compact profile is loaded in production.
5. `FQ_BRIDGE_METRICS_PATH=/tmp/bridge-metrics.json godot --headless --path . res://tools/verify_rochester_inventory_profiles.tscn`; also run `verify_rochester_inventory_drive.tscn`, `verify_rochester_deck_repairs.tscn`, `verify_rochester_bridge_framing.tscn`, `verify_rochester_ordinary_alignment.tscn` and `audit_rochester_vertical_alignment.tscn` from `res://tools/`.
6. Download the official boundary polygon in EPSG:26918, SWIS 261400. Rebuild the TSV with `python3 tools/report_rochester_bridge_scope.py /tmp/bridge-inventory.json /tmp/rochester-boundary.json /tmp/bridge-metrics.json docs/games/festquest-overworld/rochester-bridge-body-audit.tsv`.
