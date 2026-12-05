# Rochester Civic Roadside

The generated resource packs build on the existing lane profiles, upper-deck
exclusions, stop-bar paint, and West Main traffic-signal pilot. A source match
controls placement; reaching an arbitrary GIS junction never gives it lights.
The sources, topology checks, and budgets are separate from the dev road editor.

| Detail | Source and coverage |
| --- | --- |
| Street-light fixture locations | [City of Rochester street-lighting point layer](https://maps.cityofrochester.gov/server/rest/services/Open_Data/Street_Lighting_Open_Data/FeatureServer/0), pulled December 4, 2026. 2,072 City-linked light locations (+622), retaining 1,440 of the previous 1,450 points. Their exact public XY is preserved to 1 cm in game coordinates. 758 selected records explicitly say Pole; the rest leave the support type blank. The game's cobrahead, mounting form, color and photometrics are assets, not field observations. 261 fixtures matched a waterfront-pack street, 155 beyond the original north boundary. |
| Street-name guides | 1,223 guide sites confirmed against the [Official City Street Names](https://maps.cityofrochester.gov/server/rest/services/Hosted/Official_City_Street_Names/FeatureServer/0) (1,978 names retrieved December 4, 2026) and two intersecting names in the bundled NYS road GIS. The checked data includes both source name IDs for each site. The actual corner and street names are mapped facts; the sign hardware position, side, artwork and mounting are modeled for the game. 712 sites use at least one street from the merged waterfront road pack; that number is not a count of sites entirely beyond the old boundary. |
| Posted speed signs | Two signed lanes on I-490 read the exact same verified value as the HUD (40 mph on NYSDOT IDs `437632798` and `437632775`). [NYSDOT speed-limit asset layer](https://gis.dot.ny.gov/hostingny/rest/services/Roadways/RoadwayDataViewer/MapServer/2) evidence is pinned to the repository's source report. Ambiguous roads and inferred design speeds receive no numbers by this pass. |
| Traffic signals | [Monroe County DOT current municipality list](https://www.monroecounty.gov/files/dot/pdfs/2026-09-19%20Signals%20List%20for%20MCDOT%20Website-Sorted%20by%20Municipality.pdf), revised September 18, 2026 ([agency operations page](https://www.monroecounty.gov/dot-signalops)). The bake parses 413 complete Rochester three-color rows, excludes 123 compound/midblock candidates and 240 unresolved/ambiguous matches, and proposes 50 junctions (31 four-arm and 19 T). A second gate requires the actual compiled junction mouths, unambiguous inbound lanes, and room for a stop line. 32 compiled locations are accepted beyond West Main (19 four-arm and 13 T); the remaining 18 candidates (12 four-arm and 6 T) stay unsupported. Location identity is official; lane arrows, stop-bar offsets, mast models, and timing are authored for the game. |

## Where the inventory stops

- [The City's Culver/University sign inventory](https://www.cityofrochester.gov/sites/default/files/2024-10/PIN%204CR0.21%20COR%202025%20PM%20Project%20Final%20Design%20Report_psr_fdr.pdf) documents 491 historical sign faces at 286 engineering stations in 2024. Appendix A puts the roadway alignment plans under separate cover; station/side/offset is insufficient to recover exact field XY here. Some entries were slated for relocation or removal. It is not a current georeferenced sign layer and did not generate sign locations in this bake.
- The [NYSDOT overhead sign structure layer](https://gis.dot.ny.gov/hostingny/rest/services/Asset/NYSDOT_Structures/FeatureServer/2) locates structures but exposes no panel messages. The [GTC Rochester signage study](https://www.gtcmpo.org/sites/default/files/pdf/2024/upwp_6216_-_downtown_sign_assessment_-_final_report.pdf) shows 2016 wayfinding inventories on annotated mapping, not a contemporary citywide public sign-face feed. No STOP, turn restriction, temporary parking regulation, exit label or guide legend is invented from these sources.
- Published records lacking an admissible real road/grade match are not placed, nor are conflicting sides, open water, one-way or grade-separated guide intersections. The lane and sign code does not assume that missing City records imply missing infrastructure outside game coverage.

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
- Post feet start from the same triangulated grade vertex sampling as streamed collision, then a bounded physics queue fits each visible foot to its actual streamed ground or sidewalk. City XZ is unchanged. The original arrival assets load first; expanded city setup yields in ~4 ms slices. Daylight retains two instanced meshes per active cell; after dark the existing three shadowless spotlights and height-banded pavement atlas are reused. Selection reserves atlas pages for authored and bridge sites and stops at 3,050 estimated ground pages. Keep the earlier central priority IDs only when they pass the newer safety/provenance guards. At most twelve nearby guide/signpost objects are mounted at once; verified posted signs and the authored arrival sign take precedence.
- Posted-speed and municipal position records are bound to the bundled road
  pack hash; verify/refresh the bake when replacing ground-road source data.
  Additional county sites around the map require their official source match,
  valid compiled intersections, and explicit treatment of one-ways,
  multi-leg intersections, flashers, protected arrows, or customized timing.

## Rebuild and test

```bash
python tools/fetch_rochester_curb_points.py /tmp/city-curb.json --names /tmp/city-names.json
python tools/bake_rochester_civic_roadside.py /tmp/city-curb.json --names /tmp/city-names.json
pdftotext -layout /tmp/county-signal-list.pdf /tmp/county-signal-list.txt
python tools/bake_rochester_signal_catalog.py /tmp/county-signal-list.txt
python tools/test_rochester_civic_roadsides.py
scratch="$(mktemp -d)"
FQ_CONTRACT_USER_ROOT="$scratch" XDG_DATA_HOME="$scratch/data" \
  XDG_CONFIG_HOME="$scratch/config" XDG_CACHE_HOME="$scratch/cache" \
  godot --headless --path . res://tools/verify_rochester_roadside_coverage.tscn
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

Updated headless Xena build: raycast support and paired pole foot coincide at
Alexander Street (154.459 m) and North River Street (78.862 m); the Charlotte
guide identifies Lake Avenue × Hincher Street. Pacing split 364.4 ms of sampled
setup across frames, with 5.7 ms maximum in this run. The atlas uploaded 3,062
pages, 8,432,896 bytes including the lookup, and still uses three real lights.
This is not an additional native or handheld rendering benchmark.

## Breakaway props

Intact stop signs, speed signs, nameposts, lamps, signal masts, and WALK indicators stay in
their existing render batches or capped sign spawns. Real side contacts
use the collider's shape index to find a specific fixture. The game scores
the normal component of approach speed and weights a sedan hit above a
motorcycle hit. Small posts yield far earlier than a lamp or a signal
mast; a narrow glancing hit does not count. These values are game tuning,
not real hardware or injury specifications.

After a qualifying hit, the fixture's original collider is disabled and
the same visible parts fall together under physics. Signal foundations
stay down and detached lamp/lens meshes stop emitting. Collapsing debris
can knock down either a street pedestrian or the on-foot player through
their existing impact receiver. A crossing stops giving WALK once both of its
indicators are knocked out. A lamp loses its near spotlight at once;
the coalesced far-light rebake replaces the atlas without clearing the rest
of the city's illumination. No unhit fixture runs a RigidBody; damaged
fixtures stay disabled across tile/visual reload for the current session.
The scene caps live debris at 24 and retires it after 55 simulated seconds.
When every mast at a junction falls, the game stops issuing permissive light
states there. Traffic uses the existing complete-stop dwell and cross-traffic
yield rule until the world session is reset; partial damage leaves the fixed
cycle running. The game does not simulate cabinet repairs or exact arrival-
order negotiation among stopped vehicles.

Run the focused real-collision, force-class, debris-contact and remount
checks with `res://tools/verify_rochester_breakaway_props.tscn` using the
same disposable headless environment as above.
