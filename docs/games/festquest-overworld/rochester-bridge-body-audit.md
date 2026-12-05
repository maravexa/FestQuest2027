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

## Reproduce

Sources: [NYSDOT bridge inventory](https://gis.dot.ny.gov/hostingny/rest/services/Asset/NYSDOT_Structures/FeatureServer/0), [City of Rochester boundary](https://maps.cityofrochester.gov/server/rest/services/Hosted/City_Boundary/FeatureServer/0), [USGS 3DEP NY FEMA Region 2 Central 2018 EPT](https://usgs-lidar-public.s3.us-west-2.amazonaws.com/NY_FEMAR2_Central_3_2018/ept.json). Projection is NAD83/UTM 18N for the frozen road inventory; vertical evidence is metre NAVD88. Modern reconstruction/excavation and unclassified decks can disagree with 2018 imagery.

1. From the repository root, fetch/recheck the binding: `python3 tools/bake_rochester_bridge_framing.py --fetch --inventory /tmp/bridge-inventory.json --check`. Source changes are intentionally not silently accepted.
2. Run `FQ_BRIDGE_BASE_PATH=/tmp/bridge-base.json godot --headless --path . res://tools/dump_rochester_bridge_base.tscn`. This exports the prior native alignment without the solution being fitted.
3. Cached, public station evidence is under `tools/data/rochester-bridge-*-lidar.json.gz`. To refresh, the optional Python sampler needs numpy and laspy with a LAZ backend. Run `tools/sample_rochester_bridge_lidar.py` using Python and then again with `--ground /tmp/bridge-base.json`. No LAZ reader or network access needed in-game.
4. `OPENBLAS_NUM_THREADS=1 python3 tools/bake_rochester_inventory_profiles.py /tmp/bridge-base.json`. The bake uses NumPy; only the compact profile is loaded in production.
5. `FQ_BRIDGE_METRICS_PATH=/tmp/bridge-metrics.json godot --headless --path . res://tools/verify_rochester_inventory_profiles.tscn`; also run `verify_rochester_inventory_drive.tscn`, `verify_rochester_deck_repairs.tscn`, `verify_rochester_bridge_framing.tscn`, `verify_rochester_ordinary_alignment.tscn` and `audit_rochester_vertical_alignment.tscn` from `res://tools/`.
6. Download the official boundary polygon in EPSG:26918, SWIS 261400. Rebuild the TSV with `python3 tools/report_rochester_bridge_scope.py /tmp/bridge-inventory.json /tmp/rochester-boundary.json /tmp/bridge-metrics.json docs/games/festquest-overworld/rochester-bridge-body-audit.tsv`.
