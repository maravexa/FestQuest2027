# Rochester native benchmark: what paid off, and what did not

The benchmark route is intentionally bounded. Use Dev Mode (B), the map (M), and the named fast-travel icons: **West Main Playtest** (downtown spawn), **Spring Street · Parking Lot** (the graded two-aisle parcel), **Park Ave Playtest** (Park and Oxford detailed ground), and **I-490 Light Pilot** (upper deck, not the underlying street). Road Lab is separately reached on foot through Pause after installing and enabling the sample world pack, as shown in [Road Lab](road-lab.md). Do not enable a fixture in a player's actual profile for a benchmark.

## Evidence on Xena

| Question | Observation | Decision |
| --- | --- | --- |
| Does cooking speed up terrain geometry? | 27 cells verified per graphics tier. High: 649,728 collision vertices and 2,340 edge samples match. The nine downtown workers took 129 ms cached vs 2,764 ms regenerated in one headless pair. | Keep the bounded source cache and verified fallback. Do not extrapolate this work to citywide frame time. |
| Is the native title-to-play delay fixed? | Two diagnostic RX 6700 XT Forward+ High fresh-profile runs: baked 52.37 s reveal / 5.40 s worst frame; exact fallback 51.40 s / 5.38 s. The runtime changes between recorded SHAs were QA fixtures/docs, but the checkout contained unrelated in-flight work. This is not a formal CPU/GPU A/B. Both checks retained AA, SSAO, SSIL, AgX, rides, ground collision and the input guard. | No startup-speed claim. Both miss the responsive-loading target. Reproduce on a clean revision with repeated cold and warm sessions before comparing candidates. |
| Where are the visible stalls? | Baked run stage wall time includes 17.5 s in first and last spawn-tile stages together, 6.7 s survey and network, and 5.4 s shell attachment. Long render gaps coincide with new surfaces and pipeline work. Stage wall time is not a GPU attribution. | Isolate render pipeline work and node attachment from CPU meshing; do not spend the next round lowering terrain resolution. |
| Does the portable workflow stand alone? | Native Road Lab saved and drove an edited seam/T/apron. The normal Linux release test independently mounted the enabled pack and ray-hit these surfaces without DEV TOOLS. The source cache is intentionally not trusted when export strips recipe sources; exact computation is still available. | Keep data packs separate from per-engine generated arrays. No live profile changed and no release published. |

## Next measurable performance experiments

1. Compare origin spawn with a bounded physics-and-controls-ready first frame and independent paced visual attachment. Measure first playable, per-frame gaps, and empty-scene/late-collider defects together; keep the 3×3 safety zone unless a benchmark proves a smaller ready zone is safe.
2. Warm the exact existing material variants during controlled frames, with feature and lighting settings kept equal. Count render pipelines and time physical attachment separately. Avoid moving a single monolithic freeze from one veil stage to another.
3. Package independently versioned survey and topology chunks only if traces still show worker ingest as a visible blocker. Preserve deterministic import, authoring overrides and export fallback.
4. Repeat on Xena and then an actual Deck. Exercise a fast route across Park/Oxford and I-490 with telemetry and stable actor identity rather than inferring motion performance from stills. Keep the current better-looking foliage as the default until the source-matched geometry meets the visual bar. The isolated Terrain3D import is not a production comparison.

These are pilot locations, not an acceptance result for all of Rochester. See [exact cached geometry](rochester-cooked-chunks.md) and [the terrain provider comparison](rochester-terrain-provider-comparison.md).
