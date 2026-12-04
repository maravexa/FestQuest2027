# Metro Rochester Building Coverage

The general Rochester layer now places oriented shells using actual building
footprints rather than randomly filling a downtown circle. The dataset covers
the existing 18.4 km-wide GIS grid from its northern Lake Ontario cells to its
southern edge, including Park/Oxford, Clifford, Lyell, the Lake Avenue corridor,
and Charlotte. It does **not** add missing local streets, new terrain, modeled
interiors, legal zoning boundaries, or surveyed door/roof geometry. The city’s
named skyline models, southern corridor, and authored frontage lots retain
priority.

## Source and Use

- [Microsoft Global ML Building Footprints](https://github.com/microsoft/GlobalMLBuildingFootprints),
  [November 12, 2026 release index](https://bfppub.blob.core.windows.net/%24web/2026-11-12/dataset-links.csv),
  US level-nine quadkeys `030232023` and `030232201`. These are imagery-derived
  polygons with estimated heights, not a cadastral survey. Read this release's
  explicit CDLA grant, not the ODbL terms of Microsoft's older state archives.
- The [CDLA-Permissive-2.0 agreement](https://cdla.dev/permissive-2-0/) is
  distributed beside the data as `ff27/data/rochester/ROCHESTER_BUILDING_DATA_LICENSE.txt`
  and embedded as text inside the game asset. No network fetch at game runtime.
- The [City zoning layer](https://maps.cityofrochester.gov/server/rest/services/Open_Data/Zoning_Districts_Open_Data/FeatureServer/0)
  was queried for LABEL/CATEGORY only on December 4, 2026; no City polygons or
  parcels are redistributed. Observed point categories include Park/Oxford
  R-2, Clifford R-1, Charlotte H-V, Corn Hill R-3, South Wedge C-2, and
  Center City CCD-R. M-1 was verified near Lyell at game X −3000/Z −1080 and
  east of the Public Market at X 2000/Z −1080. Those points inform independent
  game palette regions; the class of an arbitrary individual building is
  **not** a verified zoning fact. The base terrain/road/water sources remain
  under their separate documented provenance.

The footprint model builds a conservative oriented rectangular shell from
each polygon. It removes tiny accessories and poorly fitted or anomalously
large footprints, insets uncertain roof edges, and clamps height estimates by
archetype. Main windows are fixed to the facade, with cartographic glass,
gable houses, commercial facades and industrial clerestories reusing Rochester's
time-driven pane shader. Buildings have no modeled interior. Streets/sidewalks,
bridges in plan view, water, high slopes and overlapping reservations veto
placement. The initial bake checks the known road/water dataset; when a tile
mounts, it also checks live road geometry and authored landmark/river masks
before allocating physics. Sparse model or map coverage is kept sparse rather
than adding random structures to fill water, parks or gaps.

## Coverage and Budget

| Measure | Source bake |
|---|---:|
| Imagery footprints examined within the admitted map envelope | 152,561 |
| Metro shell candidates admitted after offline exclusions and caps | 120,878 |
| Occupied 256 m owner cells | 4,305 |
| Park/Oxford / Charlotte candidates | 671 / 630 |
| North/Clifford / Lake Avenue corridor candidates | 3,471 / 1,777 |
| Ground street/sidewalk / bridge / water rejections | 5,279 / 18 / 15 |
| Tile-cap exclusions | 20,267 |
| Per-tile cap | 60 visible shells / 60 boxes / ≤4 batched silhouette meshes |
| Data payload | 2.36 MB gzip |

Baked candidate counts are not real-world inventories or live visible counts.
Authored pilot reservations, active edits, terrain and water can cull further
at runtime. Dense tiles spread the cap across 64 m subblocks rather than erase
a whole address row. The original polygon does not carry tenant identities.
One tile owns each accepted box even if a geometric corner crosses a tile
seam. The renderer spatially batches by 256 m tile and silhouette family;
frustum/range culls whole batches. Facade detail and emission fade separately,
without separate fixtures, per-window draw calls, or per-frame tile rebuild.
One static body per tile keeps the same rotated footprint as its visible hull.
This is not a claim about on-device FPS.

## Reproduce or Audit

Input quadkey file SHA-256 values:
- `030232023.csv.gz`: `80a1d60aee6dacb15bbbeca91af0620bd223eafb49cd41f25ee1c1c491c0498c`
- `030232201.csv.gz`: `4d5e8e9bbc6fa0e59a51efb6ef703179124412a71d733a27cd03824d145d7593`

    python3 tools/bake_rochester_building_coverage.py 030232023.csv.gz 030232201.csv.gz \
      --out ff27/data/rochester/rochester-building-coverage.json.gz

Output SHA-256: `61df247c2ecce8c549da7aa0b81b94a983206eb68ddd73113c6e40954857b4f5`.

Use a disposable Godot profile for:

    godot --headless --path . res://tools/verify_rochester_building_coverage.tscn

The test includes individual collision orientation, batch and shape ceilings,
a real physics ray, released collision after unload, and the separate city
emission update. A direct 60-shell headless mount on Xena took about 1.9 ms
median / 2.0 ms max across eight repetitions. Pack decode/live-road indexing
took about 310 ms once at startup. The mount fixture samples synthetic flat
ground, so neither timing includes actual terrain generation, full scene
streaming or slow-device performance.
