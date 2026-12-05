# I-490 Exit 19 WB at Culver Road: aerial terminal controls

## Finding

The 33.67° source-polyline kink at (3055.64, 1127.23) is on the **northbound right turn at the Culver Road end of Exit 19**, not on I-490 or the higher-speed running part of the ramp. It is a real one-way branch, not a service road, but the cartographic polyline hugs its curb-side paint rather than describing the turning-lane center. Do not increase its radius to mainline or free-flow ramp scale. The visibly striped part of the true turn has an approximate **14 m lane-center radius**. The crosswalk/merge is a terminal intersection, not a turn to extrapolate as an unconstrained 14 m arc.

[NYS Streets layer 5](https://nysgeohub.ny.gov/arcgis/rest/services/Transportation/NYS_Streets/MapServer/5) corroborates the functional split. Query `NYSStreetID IN ('479064744','479064576','515877736','479064573','479064574')`, with `outSR=26918`:

| NYSStreetID | Object ID | FCC / source speed | Role |
|---|---:|---|---|
| 515877736 | 155274 | A63 / 45 | Shared WB exit approach, leads into the local two-lane split. Its existing earlier mainline-fork treatment is independent. |
| 479064744 | 169202 | A60 / 25 | Curbed, clockwise right-turn branch; joins northbound Culver. |
| 479064576 | 169201 | A63 / 45 | Sibling, nearly straight at the fork, reaches Culver south of the right-turn branch. Do not delete or fuse into the right-turn axis. |
| 479064573 / 479064574 | 169200 / 169206 | A31 / 35 | Culver surface street on either side of the right-turn branch's mapped tie. |

These are attribute values, not independently verified posted or advisory signs. The northbound connection is clear in the linework and physical layout; the painted aerial is not enough to prove the other branch's legal turning restrictions or priority rules.

## Registration

- [Primary NYS spring 2023 detail, north-up EPSG:26918](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer/export?bbox=290540%2C4779915%2C290710%2C4780040&bboxSR=26918&imageSR=26918&size=1700%2C1250&format=png32&f=image); [extent JSON](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer/export?bbox=290540%2C4779915%2C290710%2C4780040&bboxSR=26918&imageSR=26918&size=1700%2C1250&format=png32&f=json) confirms the exact requested extent. SHA256 when retrieved: `24b69a9ec9fcda82d83e8380432446c605be8fc2d29f4d21a60441da7f5b31ef`.
- [Wide 2023 context, 500 × 100 m](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer/export?bbox=290495%2C4779905%2C290995%2C4780005&bboxSR=26918&imageSR=26918&size=2500%2C500&format=png32&f=image) shows the earlier mainline gore and the separate terminal fork. At 0.20 m/pixel, its first pixel-boundary corner is game X=2945, Z=1095.
- [Corroborating 2020 NYS detail](https://orthos.its.ny.gov/arcgis/rest/services/wms/2020/MapServer/export?bbox=290575%2C4779950%2C290630%2C4780015&bboxSR=26918&imageSR=26918&size=550%2C650&format=png32&f=image) shows the same splitter geometry; tree/vehicle occlusion prevents solving the unseen end. The crosswalk markings differ, so pick paint from 2023, not a blend of years.
- Detail spacing is 0.10 m/pixel at export, not a statement of orthophoto accuracy. For zero-based pixel-center indices `(u,v)`, `X=2990+0.10*(u+0.5)`, `Z=1060+0.10*(v+0.5)`. Local to UTM: `E=287550+X`, `N=4781100-Z`. Match center points; never crop/reproject and reuse the original pixel origin.

## Visible edge picks

Manual world-metre coordinates, in travel order. A point on the driver's right is on the *inside* of this right-hand curve. The left striped edge is the curved side of the **painted gore on pavement**, not a physical concrete island or curb. Together the stripes bound the legal right-turn travel lane. Use them as geometry controls, not as an instruction to remove asphalt elsewhere in the intersection.

| Right edge, curb-side solid paint X,Z | Left edge, splitter-side solid paint X,Z |
|---|---|
| 3095.80, 1128.90 | 3095.65, 1133.55 |
| 3089.85, 1129.25 | 3090.20, 1133.95 |
| 3079.80, 1130.20 | 3079.60, 1134.90 |
| 3072.90, 1130.70 | 3073.05, 1135.50 |
| 3067.90, 1131.30 | 3068.05, 1136.05 |
| 3063.90, 1131.40 | 3063.90, 1136.00 |
| 3061.20, 1130.85 | 3061.55, 1135.65 |
| 3058.95, 1129.70 | 3058.45, 1134.85 |
| 3056.90, 1128.35 | 3056.20, 1133.70 |
| 3055.95, 1126.80 | 3054.35, 1132.00 |

The outer curb/pale shoulder is north or northeast of the right paint and the other pavement edge is south of **both** lanes at the freeway-side retaining edge. They are not both edges of the right-turn lane. For a broad physical-envelope sanity overlay only, use these entry cross-sections (do not use as survey-grade curb knots):

| Near X | North asphalt/pale shoulder transition Z, approximate | South paved-side retaining boundary Z, approximate |
|---:|---:|---:|
| 3090 | 1128.7 | 1138.8 |
| 3080 | 1129.6 | 1139.9 |
| 3070 | 1130.3 | 1140.7 |
| 3065 | 1130.7 | 1141.0 |

Hard edge uncertainty is roughly ±1 m in this export; paint is the tighter control. The downstream road edge and exact receiving lanes are poorly observed under trees/vehicles. Confirm the shape against a better angle or independent survey before treating the hidden area as a hard-coded lane center. Do not pull the curb-side pavement into the sidewalk or build an island from the gore. The diagonal ladder crosswalk near (3055,1125) to (3047,1141) is a continuous pedestrian seam across the outlet. Keep the whole surface and crosswalk when compiling the turn, sibling approach, and Culver junction.

## Turn shape and acceptance

A reproducible shared-center least-squares estimate over the last six samples in each paint column (subtract origin X=3065,Z=1120 for numerical conditioning): solve `2*x*cx+2*z*cz+b_edge = x²+z²` for `cx,cz,b_right,b_left`, using one edge indicator per row. For each edge, take the mean geometric distance to that center. This yields common center **(3065.18, 1119.84)**, paint radii **11.70 m right / 16.36 m left**, implied **4.65 m** paint-to-paint normal width. Maximum abs radial residual is 0.17 m right / 0.16 m left (RMS 0.10 / 0.12 m). This is a useful local apparent arc, not evidence that the real roadway is one circular arc or surveyed to those residuals.

Candidate center points, in travel order for the roughly 82°–130° span supported by both stripes:

```text
3067.13, 1133.73
3065.18, 1133.87
3062.75, 1133.66
3060.38, 1133.02
3058.17, 1131.99
3056.16, 1130.59
```

For the entry tangent, the observed paint midpoints are about (3095.73,1131.23), (3090.03,1131.60), (3079.70,1132.55), (3072.98,1133.10); blend into the arc instead of creating a new curvature step. In particular the shared routing node **(3093.16,1132.94)** is not the center of either complete pavement surface or the individual right-turn lane: retain graph continuity, but let the visual/alignment geometry attach to an overlapping continuous junction envelope and driveable lanes. The source hinge sits only **0.37 m** from the fitted curb-side stripe where that stripe is observed. Within the span supported by both stripes, three neighboring source knots are **1.43, 1.52 and 1.78 m** inside the target center radius. A global ≤1.32 m source drift gate is inappropriate at this terminal; qualify replacements by the measured edges instead.

Suggested localized acceptance: project at least 12 edge-normal cross-sections over the measured curve and tangent, target ≤0.35 m and gate ≤0.50 m lateral error against the directly visible paint picks, without exceeding the conservatively observed asphalt envelope. Require smooth tangent/curvature joins for the measured branch; keep the 2023 crosswalk and splitter clear and maintain continuous drivable and pedestrian collision. Verify both Culver turn branches and the preexisting upstream WB mainline fork; preserve graph ports, correct legal turn connectivity, deck/terrain grading, and the independent I-490 corridor-distance regression. Screen road options including terminal turn lanes separately from freeway running-road radii. Display truthfully as **source controls, not implemented or in-game verified**.

Tracking: FestQuest road realism, HeimTasks #222.
