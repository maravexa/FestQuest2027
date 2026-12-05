# I-490 pavement alignment baseline

Measured on the Rochester production loader with the previously welded downtown motorway forks and the Clinton/Byron junction repair (Xena main at `a2bb470b`). The source metric is the sum of projected GIS chords; the drawn metric uses the same cross sections and fork remaps as the game mesh. This is an audit, not a geometry change or a claim of highway engineering compliance.

| Scope | Rows | Source IDs | Source course | Drawn ordinary strips |
|---|---:|---:|---:|---:|
| I-490 EB traces | 665 | 205 | 26.485 km | 5,977 |
| I-490 WB traces | 662 | 201 | 26.388 km | 5,944 |
| I-490-named ramps/connections | 1,673 | 324 | 45.365 km | 9,699 |

Mainline directions are assigned to whole exact-XY/tier connected carriageway traces (seven), not local heading; two long carriageways bend back slightly in X. These counts cover the loaded named routes and any I-490 fork-owned companion segments, including interchanges with adjoining highways. They do not count unnamed links by proximity or claim that each label is one ramp. Ramps span 129 unique labels; 57 rows emit no standalone strip, e.g. inside shared mouths or other trims. The audit records 74 **matching-scope** exact-tier ports shared by at least one ramp and a mainline, not 74 verified road geometries. Other connections are not inferred from intersections in the top-down view.

## What is and isn't actually angular

- Degree-two matching-scope source joins preserving travel direction: on the mainline, 2/1,242 exceed a 10° course change; at ramps, 253/1,539 exceed 10° and 20 exceed 20°.
- In the native strips outside known fork-owned rows, mainline rendered center chords change direction by >5° at 5/1,154 seams; 95th percentile 1.88°, max 7.46°. Ramps exceed 10° at 237/1,441 seams and 20° at 16; p95 14.60°, max 33.67°. Measure first visible chord at least 0.25 m long, discard missing spans and authored forks; degree here is within the matched inventory, so a nonmatched street can still produce a junction trim. Exaggerated angular changes where a different arm or polygon owns the patch are candidate flags, not automatically defects.
- Nominal mesh station spacing is already ≲4.8 m (longest actual native center chord 4.804 m). Ordinary interior chord changes top out at 4.68° on the mainline, 2.29° on ramps. A uniform subdivision pass only adds triangles to the flat sides: the worst turns are at source-row joins, and width or edge position can jump separately with little centerline turn.
- A GPS control independent of the strip frame reported 165 I-490-only route legs, **2,733.318879 m** vs **2,733.319372 m** reference (westbound, before Culver to past Clinton). Keep that control fixed when changing rendered geometry.

| Fixture (Godot X,Z metres) | Exact identity | Raw course jump → mesh chord jump | Use |
|---|---|---:|---|
| Culver WB exit 19 (3055.64,1127.23) | 479064744 on both sides | 33.67° → 33.67° | At the low-speed channelized approach to Culver, not the freeway-speed running course. Another 25.58° ~3.2 m away. Preserve the terminal geometry separately from the previously repaired mainline merge. |
| Penfield EB exit 22 (6107.49,1867.57) | 437636912 on both sides | 26.07° → 26.04° | Near a final slip-lane crosswalk. Preserve the low-speed control mouth, independently from ramps at cruising speed. |
| Exit 21 WB → NY 590 NB (5692.99,1108.11) | 437634996 on both sides | 11.22° → 11.13° | Broad running curve with ~4.64/4.46 m native chords. Useful in a geometric fitter rather than just smoothing the highest-angle terminal. |
| South Clinton WB (590.70,198.89) | 442396638 on both sides | 26.82° → 25.02° | Continuous ramp distinct from recently repaired at-grade Byron street mesh. |
| Monroe EB (2174.37,1270.37) | 437635623 / 442397090 | 28.02° → 28.02° | Different ramp labels, 1.69 m strip-edge discrepancy. Topology/patch review before curve fitting. |
| Gates crossover (~−4773,−676) | 437630463 between opposite I-490 carriageways | Width fault, not a centerline kink | Keeping center alignment and replacing incorrect junction-mouth behavior is the treatment. |

For the terminal exclusions, see these [Culver](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer/export?bbox=290525%2C4779900%2C290685%2C4780060&bboxSR=26918&imageSR=26918&size=800%2C800&format=jpg&f=image) and [Penfield](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer/export?bbox=293577%2C4779152%2C293737%2C4779312&bboxSR=26918&imageSR=26918&size=800%2C800&format=jpg&f=image) registered 2023 reference crops.

A follow-up run with the independent Exit 21 WB → NY 590 NB pilot in place counted all 17 same-label reciprocal joins on that route: maximum 11.33° → 0.907°, joins over 5° went from 8 to 0, and the cited 437634996 seam improved from 11.126° to 0.566°. Its source port and web-map/GPS distance were unchanged. Five other named Exit 21 connection label groups were unchanged in that run. This is comparative evidence for a running ramp, not a completed full-corridor repair.

## Gates: a width and lane-marking fault, not an alignment redesign

The [registered NYS ITS spring 2023 orthoimage crop](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer/export?bbox=282630%2C4781700%2C282930%2C4781880&bboxSR=26918&imageSR=26918&size=1500%2C900&format=jpg&f=image) shows a small median crossover east of the grade transition. Projected width of the entire image is 300 m, north-up, at 0.20 m/pixel; origin offset 287550 E / 4781100 N, with positive Godot Z to the south. Both source centerlines follow the photographed pavement. Pavement shoulders and marked bands continue across the maintenance crossover; the WB photograph appears to show four marked bands including short-dot separators. A still photograph alone does not prove which are designated main, auxiliary or accessible to public turning traffic. Review the road-specific lane delineation, rather than treating all four as equally valid through routing lanes.

The municipal overlay imported the crossover as a bidirectional `Connecting Road` (437630463, fallback half-width 4.2 m), which makes **both** ports degree-three generic junctions, though each otherwise has exactly two I-490 approaches. The regular strips are trimmed roughly 8–9 m per side; the junction does emit a separate patch, so the strip separation itself is not proof of an open collision hole. The base I-490 rows' width fallback is 5.1 m half-width; generic junction mouth plus that fallback generates artificial opposing width pinches both before and after the crossover.

| Direction / adjacent IDs | Port (X,Z) | As sampled in the production strip |
|---|---|---|
| EB bridge approach 800071254 → level 437630462, both RIS 18453 | (−4773.34,−655.89) | At (−4785.75,−654.33) deck 10.61 m and stripe envelope 9.13 m; 4.64 m later (−4781.15,−654.91) deck flares to 20.73 m and stripes still squeeze to 8.84 m. After the mouth another pinch to 13.05 m occurs near (−4760.22,−657.36). Enabled lane count across these points remains four. The road returns to 18.29 m wide with 14.63 m paint band and 0.61/3.05 m shoulders after the trim. |
| WB level 437630237 → bridge approach 800071255, RIS 20315 → 29321 | (−4772.44,−697.11) | At (−4763.75,−696.70) deck 20.73 m and the stripe band 8.84 m; a neighboring 4.73 m span ends (−4759.03,−696.47) with deck 10.43 m and stripe band 8.95 m. Three lanes remain enabled across both samples. Western approach 800071255 encodes two lanes, with a 7.98–8.84 m stripe envelope in these end probes. RIS uses 3.6576 m lanes plus 0.61/3.05 m shoulders in both directional records. |

The registered plot distinguishes the physical edge problem from the fitted source alignment: on both carriageways the fabricated lateral changes are much sharper than the photographed smooth edges. Classify the crossing separately from ramps/ordinary intersections, preserve a continuous directional strip with an explicit shoulder/auxiliary profile, and keep the paved service crossover from becoming a public U-turn in GPS/traffic. At bridges retain mesh/collision layering; smoothing down a profile is not a substitute for preserving grade separation.

## Reproduce

From the repository root, using a Godot instance with project imports ready:

```sh
audit_dir="$(mktemp -d)"
godot --headless --audio-driver Dummy --path "$PWD" \
  res://tools/audit_rochester_i490_curvature.tscn -- "$audit_dir/report.json"
# Save the exact linked NYS crop above as "$audit_dir/gates.jpg".
python tools/plot_rochester_i490_curvature.py \
  "$audit_dir/report.json" "$audit_dir/gates.jpg" "$audit_dir/gates-overlay.png"
```

The plot uses Pillow; it compares the stored ordinary strip sides to aerial photography at fixed coordinates. Do not ship the aerial image with game assets. The overlay does not draw junction patches, traffic or terrain. The headless census exits non-zero if the independent routing control fails or source joins are absent. It intentionally does not yet set curvature thresholds that can mistakenly reject legitimate sharp ramp terminals or classify a simulator as DOT-compliant.

### Corridor rollout from the source network

`python3 tools/audit_i490_exact_port_candidates.py --report /private/path/i490.json`
splits the frozen source at real branches and direction or elevation-tier
mismatches. It never promotes an offline fit to gameplay. Of the 248
directed chains in this conservative pass, 34 mainline and 56 ramp chains
fit the first geometric envelope with exact source ports. Another 50
mainline and 66 ramp chains need surveyed controls or bounded
regularization; the remaining 42 are short or controlled fragments. This
is a review queue, not a lane inventory or a claim that 90 curves are
correct. The joined production network carries additional forks not
represented in the source-only count.

Confirm both paved edges against orthophotography before opting in an
ordinary chain. Keep source topology and lane directions immutable;
near branches, keep measured gore/divider geometry and blend tangents
only on the approach. For a low-speed terminal, the surveyed curb and
painted turn are the controls instead of the freeway fit threshold.
Gameplay adoption requires agreeing pavement, markings, collider,
traffic pose and GPS, plus matching overhead and driver-level review.

### Surveyed references for the next interchange playtests

The [GTC/NYSDOT Ramp Reconfiguration Study, Existing Conditions §§2.1.2 and 2.1.5](https://www.gtcmpo.org/sites/default/files/pdf/2022/22-03-07_upwp_7952_ramp_reconfig_study_final_report.pdf#page=33)
distinguishes the surveyed layout from its proposed lane extensions.
Check painted edges against the registered aerial before editing. These
historical measurements are not proof of current markings or closures.

- **WNS → WN vs. WS:** the raw source splits at **(5651.86, 1374.31, 0)**.
  The two directed branches begin on distinct source IDs, **437635610**
  (NY‑590 north, WN) and **437635611** (I‑590 south, WS). Verify the
  lane choice and routing for both. Coordinates are game X, Z and GIS tier.
- **WN → Blossom Road:** the existing drive stops before this lane-choice
  check. The raw northbound graph links the WN join **(5717.88, 1071.07, 0)**
  to the Blossom exit decision **(5827.70, 847.86, 0)** in about **250 m**;
  exit source **437633967** is distinct from the northbound through path.
  The study's **1,150 ft (351 m)** weave refers to physical ramp features,
  not these graph ports. Compare stripe and gore limits before treating
  that difference as a scale defect. Test both continuing and taking Exit 6.
- **WS → I‑590 south:** use Exhibit 2.1.2‑2 and bridge BIN **1074120**.
  The route passes under SE/SW, over I‑590, then under East Avenue
  and I‑490. The raw ramp has grade transitions around stations **216–331 m**
  after the split; the whole named branch is **671 m**, not the taper.
  The study's outer-curve merge is about **299 m**, with grades near
  **5%** around the crossing. **ES** adds a right-hand lane beside it.
  Preserve the deck order and keep the merge distinct from the lane addition.
- **South Avenue:** historical [City Inner Loop Improvement Study, Figure 2](https://www.cityofrochester.gov/sites/default/files/migrated/WorkArea-linkit.aspx-LinkIdentifier-id-ItemID-8589950661.pdf#page=15)
  distinguishes the right-side auxiliary lane toward Goodman from a
  separate left-side add lane. Match the current aerial and game source
  before transferring width, merge or grade assumptions to the retained
  145 m approach. Its motorcycle A/B is still a separate open check.
