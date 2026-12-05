# I-490 scale: Culver to South Clinton

**Finding:** The westbound exit splits are correctly spaced. Two other things shrink this corridor on screen: cut banks have been flattened, and motorway pavement pinches to two lanes at some merges. Do not stretch the map or change vehicle speed to compensate.

## Survey controls

NAD83 / UTM zone 18N (EPSG:26918), metres. Godot X = easting − 287550, Z = 4781100 − northing. The named anchor is the point where the signed off-ramp diverges from the directional mainline, **not** the cross street, the sign or the ramp's destination. Exit 16 is westbound only; the eastbound counterpart is not a valid interchange anchor.

| Westbound split | World X,Z | Next westbound split, measured along the carriageway | NYSDOT RIS geometry |
|---|---:|---:|---:|
| 19 Culver Rd | 3410.22, 1119.33 | 903.52 m | 903.52 m |
| 18 Monroe Ave | 2510.42, 1201.04 | 721.75 m | 721.75 m |
| 17 South Goodman St | 1792.14, 1271.56 | 1,034.34 m | 1,034.34 m |
| 16 South Clinton Ave | 986.25, 788.80 | **2,659.61 m total** | **2,659.61 m** |

Eastbound 17 → 18 → 19 is 647.43 + 819.64 m; do not average opposite-carriageway stations. [NYS Streets](https://nysgeohub.ny.gov/arcgis/rest/services/Transportation/NYS_Streets/MapServer/5) was matched against the [NYSDOT Roadway Inventory](https://gis.dot.ny.gov/hostingny/rest/services/Roadways/RoadwayData/MapServer/0) directional route in EPSG:26918: project each exit anchor onto the correct RIS carriageway, prorate the two bounding features and sum intervening polylines. WB anchor inventory object IDs, in order: 12684, 27457, 4605, 812. The state products share cartographic linework; this is not an independent engineering survey or a guarantee that acceleration feels right. At exactly 55 mph the westbound distance takes 108.2 seconds; this is a unit conversion, not a timed test drive.

## Observed geometry before the local repair

Native Godot 4.7.2 on Xena; 645 generated mainline section samples on the westbound path. At the Culver split (near 3332.57, 1126.23) the game emits **two painted lanes across 10.20 m of pavement**. RIS #12684 indicates three 3.749 m through lanes (11.25 m before shoulders). Across the westbound run, 281.99 m (10.6%) receive no directional lane band. Running the baker's match, median and ramp tests separately shows all 40 suppressed station bands have inventory and all fail the parallel-ramp clearance test. These are not missing state records or evidence the entire road is too narrow. A typical covered three-lane section here is 14.90 m shoulder-to-shoulder.

At the **Monroe Avenue/NY‑31 overpass**, the WB pavement crown was 153.55 m versus 150.42 m in the [USGS 3DEP bare-earth model](https://www.usgs.gov/3d-elevation-program) at world (2129.23, 1238.80). Relative to the center, the banks 45 m to each side rise 3.30 m and 5.07 m in the fine source terrain; they rise just 0.34 and 0.50 m in the generated scene. Across 434 at-grade section samples inside the east high-detail region (world X >1600), the median road crown sat 0.52 m above that model and the maximum was 3.13 m. The 2 m game reference is resampled from the 1 m 2018 NY_FEMAR2_Central_2018_D19 dataset; it is **not** the height of the bridge deck and does not measure changes since acquisition. Other parts of the corridor have only 16 m terrain in the shipped map. Signs, road furniture and camera perspective can influence perception but are not evidence of the demonstrated dimensional errors.

## Repeatable checks

From the checkout, with a current Godot 4 binary:

```sh
python3 tools/audit_rochester_i490_exit_scale.py --west-rows /tmp/fq-i490-wb.json
godot --headless --path . tools/audit_rochester_i490_exit_sections.tscn -- /tmp/fq-i490-wb.json
```

The first check follows signed FT/TF edges, compares each split distance against RIS within 1 m, and verifies that EB does not invent an exit 16. The scene exercises real cross-section, crown and bank geometry and reports whether the local design gate is open. Append `strict` to make a remaining gap a failed verification. A diagnostic command exiting successfully is not evidence the geometry passed the design gate.

**Acceptance targets (game QA, not highway design certification):** keep split distances, correct the through-lane count and width at the gore, retain both directions' shoulders/tapers where evidence supports them, avoid coplanar pavement/collision/paint, and compare the NY‑31 trench and the independent overhead deck separately. The scene budgets 0.75 m centreline and 1 m side-bank differences at the named at-grade trench control. GIS captures, Godot aerial and cockpit views should use identical positions.

**Merge treatment:** suppressing a lane band avoids drawing two roads on the same plane but introduces an artificial pinch. Do not simply re-enable those rejected strips. Partition the pavement into the mainline through band and a divergence/convergence surface, with continuous outer edges and exactly one owner for each piece of collision and paint. Validate silhouettes, gore markings, rearward connectivity and duplicate collision on each side of a merge before broadening to other interchanges.

## Georeferenced ramp cross-check

[Spring 2023 NYS orthoimagery](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer) provides a separate visual check of paint and pavement. Export crops in EPSG:26918 and apply the origin above. The state inventory's directional lanes and widths are controls, not proof of the longitudinal extent of a painted merge. For example, the Culver WB route-side graph junction is east of the painted gore. Keep route ports, pavement seams, and linework stations distinct.

The following is the baseline rejection register before local shared-pavement fixes. Lengths sum rejected bake windows, not measured lengths of real taper markings. The X ranges are station sample centers.

| Direction | Mainline source | Rejected sample X (m) | Rejected length | Separate route beside the samples |
|---|---|---:|---:|---|
| WB | 442396988 | 3331–3366 | 41.27 m | Culver Exit 19 (515877736), three through plus marked exit lane |
| WB | 437635260 | 2776–2812 | 43.48 m | Culver WB entrance (437635261) |
| WB | 437635517 | 2416–2458 | 49.32 m | Monroe Exit 18 WB (515877620) |
| WB | 437635652 | 1870–1899 | 37.15 m | Monroe WB entrance (437635653) |
| WB | 442397089 | 1686–1746 | 67.32 m | South Goodman Exit 17 WB (515877814) |
| WB | 442397052 / 437635344 | 1209–1237 | 43.44 m | South Goodman WB entrance (437635316 / 442397058), under Meigs; **not** the Clinton exit |
| EB | 437635576 | 2385–2422 | 44.46 m | Monroe EB entrance (437635623) |
| EB | 442397082 | 1850–1885 | 41.66 m | Monroe Exit 18 EB (437635705) |
| EB | 442397104 | 1640–1707 | 73.74 m | South Goodman EB entrance (442397105) |
| EB | 437635393 / 437635680 | 1199–1224 | 38.89 m | South Goodman Exit 17 EB (437635420 / 437635727), under Meigs |

Actual Clinton Exit 16 (X986.25) is a separate WB-only branch. The 2023 state aerial shows four approach lanes: two continue left and two continue onto the right-hand exit. Do not carry a neighboring three-lane inventory observation through this branch indiscriminately. Where photos or profiles disagree, record the source date and keep the decision bounded to its observed segment.

## Joined roadway QA on Xena

The production sampler takes a road-aligned recipe only when the exact same-grade mainline and ramp source ports match. It divides ownership at a physical pavement mouth while the GPS graph deliberately retains the imported routes. Buffer widths, lane widths, crossfall, taper extents and paint stations stay separate. The main and auxiliary lanes share one surface through the join; chevrons and line patterns are generated in the road material rather than as another sheet of asphalt.

Run the game-level checks from a disposable profile, never the player's saves:

```sh
qa=$(mktemp -d)
mkdir -p "$qa"/{data,config,cache}
export FQ_CONTRACT_USER_ROOT="$qa" XDG_DATA_HOME="$qa/data" XDG_CONFIG_HOME="$qa/config" XDG_CACHE_HOME="$qa/cache"
godot --headless --audio-driver Dummy tools/verify_rochester_culver_drive.tscn
godot --headless --audio-driver Dummy tools/verify_rochester_culver_drive.tscn -- west-entrance
godot --headless --audio-driver Dummy tools/verify_rochester_culver_drive.tscn -- monroe-exit
godot --headless --audio-driver Dummy tools/verify_rochester_culver_drive.tscn -- east-link
godot --headless --audio-driver Dummy tools/verify_rochester_motorway_fork.tscn
godot --headless --audio-driver Dummy tools/verify_rochester_monroe_cut.tscn
```

The road split lengths still come from the first Python command above. The scene's additional GPS check starts before the Culver split, ends just past the Clinton split, and includes these endpoint margins, for a 2733.32 m control; this avoids snapping to the exit ramp at a shared port. Do not compare that value directly to the 2659.61 m split-to-split length. At the Monroe cross-section the south `+45 m` sample intersects Field Street. The strict bank gate keeps the uncontaminated north control and reports the excluded one; pavement and collision at Field are checked separately.

For native inspection use the same `FQ_ROAD_AUDIT_AERIAL_POINT` and settings on both runs of `capture_rochester_road_audit.sh --aerial`. The helper's `--aerial-title` option rejects different camera elevations, targets, projection, resolution, renderer or terrain/render quality. Aerial QA suppresses transient weather only in its isolated profile.
