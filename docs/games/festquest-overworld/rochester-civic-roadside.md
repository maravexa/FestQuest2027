# Rochester Civic Roadside

The generated resource packs build on the existing lane profiles, upper-deck
exclusions, stop-bar paint, and West Main traffic-signal pilot. A source match
controls placement; reaching an arbitrary GIS junction never gives it lights.
The sources, topology checks, and budgets are separate from the dev road editor.

| Detail | Source and coverage |
| --- | --- |
| Street-light fixtures | [City of Rochester street-lighting point layer](https://maps.cityofrochester.gov/server/rest/services/Open_Data/Street_Lighting_Open_Data/FeatureServer/0), imported December 4, 2026. 1,450 additional City-linked positions with road-name corroboration, against 28,153 public source points collected. The bake and runtime skip ambiguous, off-road, water and grade-separated points and selects roughly one per 35 metres rather than installing every record. The point is municipal; the lamp shape and photometrics are game assets. Existing West Main and bridge fixtures are retained. |
| Street-name blades | 170 additional contextual name signs from intersecting road names in the existing project GIS pack. These are proposed positions, not an official sign inventory. |
| Posted speed signs | Two signed lanes on I-490 read the exact same verified value as the HUD (40 mph on NYSDOT IDs `437632798` and `437632775`). [NYSDOT speed-limit asset layer](https://gis.dot.ny.gov/hostingny/rest/services/Roadways/RoadwayDataViewer/MapServer/2) evidence is pinned to the repository's source report. Ambiguous roads and inferred design speeds receive no numbers by this pass. |
| Traffic signals | [Monroe County DOT current municipality list](https://www.monroecounty.gov/files/dot/pdfs/2026-09-19%20Signals%20List%20for%20MCDOT%20Website-Sorted%20by%20Municipality.pdf), revised September 18, 2026 ([agency operations page](https://www.monroecounty.gov/dot-signalops)). The bake parses 413 complete Rochester three-color rows, excludes 123 compound/midblock candidates and 240 unresolved/ambiguous matches, and proposes 50 junctions (31 four-arm and 19 T). A second gate requires the actual compiled junction mouths, unambiguous inbound lanes, and room for a stop line. 32 compiled locations are accepted beyond West Main (19 four-arm and 13 T); the remaining 18 candidates (12 four-arm and 6 T) stay unsupported. Location identity is official; lane arrows, stop-bar offsets, mast models, and timing are authored for the game. |

## Engineering contract

- Stop bars are a single mesh per loaded tile; paint follows the exact road
  facets and cannot reintroduce a junction overlay. No physical collision for paint.
- At most four county signal assemblies at once, selected camera-relative up
  to 235 m with hysteresis; all their visible lenses are grouped and share
  meshes. No hardware light is added. Their simulation time is global and
  their fixed offset remains stable when a tile is unmounted. Unsupported,
  misjoined, or inactive approaches return `unknown` rather than `proceed`.
- Green, yellow, and all-red phases never give two conflicting streets green.
  At a T, the paired through road receives the longer green, stem movement
  cannot proceed into the blank leg, and false-phase plans are rejected. A
  permitted left still yields to opposing traffic unless the approach has no
  opposite. These are simulation permissions; they are not navigation advice
  and do not establish a route across any absent lane.
- Daylight uses shared mesh instances with distance-tiered fixture detail.
  At night the existing three shadowless projected spotlights follow the
  camera across actual city fixtures. There is no per-pole real light, no
  source-photometry claim, and no global night shadow pass.
- Posted-speed and municipal position records are bound to the bundled road
  pack hash; verify/refresh the bake when replacing ground-road source data.
  Additional county sites around the map require their official source match,
  valid compiled intersections, and explicit treatment of one-ways,
  multi-leg intersections, flashers, protected arrows, or customized timing.

## Rebuild and test

```bash
python tools/fetch_rochester_curb_points.py /tmp/city-curb.json
python tools/bake_rochester_civic_roadside.py /tmp/city-curb.json
pdftotext -layout /tmp/county-signal-list.pdf /tmp/county-signal-list.txt
python tools/bake_rochester_signal_catalog.py /tmp/county-signal-list.txt
python tools/test_rochester_civic_roadsides.py
scratch="$(mktemp -d)"
FQ_CONTRACT_USER_ROOT="$scratch" XDG_DATA_HOME="$scratch/data" \
  XDG_CONFIG_HOME="$scratch/config" XDG_CACHE_HOME="$scratch/cache" \
  godot --headless --path . res://tools/verify_rochester_civic_roads.tscn
```

The official downloads are offline build inputs. Exports include generated
GDScript resources and make no network requests. A native run of the same test
scene with `FQ_CIVIC_CAPTURE=1` and `FQ_CONTRACT_USER_ROOT` pointing to a writable
scratch directory captures matched noon/night views and compares the same
roadway with/without the real light pool, separately from glowing lenses.

The native Xena test verified Alexander × University and Church × State in
both light states, including nonfloating stop bars, forward-facing lenses,
mast colliders, all-red ordering, and an identical camera with the pooled
light enabled and disabled. 32,550 sampled lower-frame pixels changed.
This does not certify other graphics backends, worst-case framing or
physical handling beyond the tested PC build.
