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
