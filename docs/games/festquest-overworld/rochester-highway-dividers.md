# Rochester highway medians and barrier fixtures

The [NYSDOT Roadway Inventory](https://gis.dot.ny.gov/hostingny/rest/services/Roadways/RoadwayData/MapServer/0)
reports median type and width for roadway inventory intervals. The December
4, 2026 query exactly matches the existing directional lane atlas geometry
and record identities: canonical lane-source SHA-256
`10fdb75ecaede9027714d6d547f5184f19f9ead8b2264f79a6cc4447aad938e4`.
The derived pack adds facts for 554 already bound records; there is no
runtime GIS request or raw GIS geometry copy.

| Official classification | What the game shows |
| --- | --- |
| 2, unprotected | Existing separation, ground and shoulder; no manufactured divider |
| 4, positive barrier, unspecified | Neutral solid divider silhouette; material and profile are illustrative |
| 6, positive barrier, semi-rigid | Representative galvanized W-beam with posts; hardware model is illustrative |
| 7, positive barrier, rigid | Representative concrete safety-shape profile; exact design not known |

Visual reference: [NYSDOT Standard Sheets 606](https://www.dot.ny.gov/main/business-center/engineering/cadd-info/drawings/standard-sheets-us/606)
for representative concrete and corrugated-beam families. These are not
modeled or presented as compliant hardware or known installations.

The project uses the **reported width as an eligibility guard**, not a
precise surveyed coordinate for the barriers. NYSDOT does not publish
each barrier offset, tie-down, device endpoint or crash attenuator on
this layer. Width and type are properties of inventory intervals, not a
construction inspection or verified current site conditions. The game
fixture bounds are modeled from the paired road geometry. The typology
and lane-side placement are not a standard for building roadway
hardware.

## Placement and streaming

- Assembled from the exact same directional cross-sections as the
  visible/collidable asphalt, preserving markings and road boundaries.
  Positive barriers are baked on one side of the median; opposing
  directions do not create duplicate meshes. Separate carriageway
  records must agree on type, grade compatibility and game-world fit.
  On a shared NY 390/590 inventory axis only, the existing opposing
  carriageway may bound available space when its lane details aren't
  independently verified.
- The longitudinal base uses the actual inner pavement surface and
  extends into the pavement edge under the visible lip. Levels are
  topology tags, not literal deck height. Same-grade roots, road width,
  bearing and physical height are checked together; major ramps,
  grade crossings, narrow shoulders, ambiguous or mixed records,
  and missing approaches can leave gaps rather than placing a barrier
  over a usable lane or producing unsupported geometry.
- Terminal noses are square prototype meshes at placed sections whose
  source transitions to explicitly unprotected on the same alignment.
  Tile cuts, uncertain source changes and rejected ramp intervals do
  not become yellow terminal hardware. No crash attenuator location or
  model is claimed or inferred. This pass does not survey outside
  shoulders, gore devices, or the locations of individual steel posts.
- Each streamed tile owns at most one collision body and one mesh with
  vertex colors. Existing section frames are reused; a bounded local
  index lazily samples only cross-sections of nearby potential conflicts.
  Geometry shares its epoch with the roadway tile, so it doesn't leave
  orphan collision or visible strips when that tile unloads.

## Production fixture

The December 4 Xena headless check fitted **20.70 km** of divider across
I-490 (11.07 km), I-390 (2.97 km), I-590 (2.80 km), NY 390 (1.64 km)
and NY 590 (2.21 km). These are single barrier lengths, not summed
per direction or total verified coverage. The placements include
17.65 km unspecified, 1.05 km semi-rigid and 2.00 km rigid, and four
eligible square terminal stations. There were 92 joined tile crossings;
maximum measured base-position seam error was under 0.5 mm. All
three types passed lateral physics rays; no accepted lane-side base fell
through the aligned pavement or encroached on the travel width in the
fixture. CPU planning for the 185 candidate tiles had p50 9.2 ms / p95
19.7 ms aggregated per tile while other Xena work was active. These
numbers exclude visual submission and are not native frame times; the
runtime budget callback yields between owner sections.

Examples: I-490 near Exchange uses NYSDOT type 4 on both sides of the
unbroken documented inventory. The wider modeled shape
originally failed the 0.256 m game pavement gap and 0.352 m inner
shoulder near Exchange. The slimmer 0.30 m non-surveyed type-4
silhouette fits each of the five measured fixture cross-sections
without moving either deck or adding a false terminal. The unchanged
rigid and steel families retain their original widths.
NY 590 near modeled world `(5690.97, -3937.56)` is an accepted
semi-rigid-to-unprotected transition. Shape and hardware offsets at
this site are representative, not surveyed.

## Reproduce

```sh
python3 -B tools/bake_rochester_highway_dividers.py --inventory /tmp/rochester-ris-medians.json --fetch
python3 -B tools/bake_rochester_highway_dividers.py --inventory /tmp/rochester-ris-medians.json --check
godot --headless --path . res://tools/verify_rochester_highway_dividers.tscn
```

After an upstream RIS change the bake deliberately rejects a mismatched
lane snapshot; update both with a reviewed alignment audit. Missing or
unclassified locations remain uncovered.
