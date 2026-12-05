# Rochester: first traffic signal pilot

The **West Main × Fitzhugh** fixture uses the same four approach IDs and trimmed ports as the production road, curb and stop bars. It is a playable simulation, **not** a claim about the city's installed signal arrangement or timing. Road geometry without this authoring data receives no invented signal.

## Current behavior

| Interval | Seconds | What can enter |
|---|---:|---|
| West Main green | 26 | West Main's opposing through and right movements |
| West Main yellow | 3 | No new entries; West Main clears |
| All red | 1.5 | Neither street |
| Fitzhugh green | 20 | Fitzhugh's opposing through and right movements |
| Fitzhugh yellow | 3 | No new entries; Fitzhugh clears |
| All red | 1.5 | Neither street |

On green, a left turn is **yield**, never a protected entry permission. This pilot neither grants a turn on red nor implements a real traffic gap scheduler, pedestrian phase, detections, NPC drivers, ticketing or penalties. Reference for the appearance, aimed signal faces and phase terminology: [FHWA’s MUTCD, 11th Edition Revision 1, Part 4](https://mutcd.fhwa.dot.gov/kno_11th_Editionr1.htm).

## Reuse and testing

- A reusable four-way plan defines the junction ID, world center, stop-bar station, source approach-to-axis associations and its **two opposing-axis** triplets. It rejects unknown IDs, inconsistent/opposing geometry, unbalanced groups, inappropriate timing ranges and missing or non-neutral all-red intervals. Untrusted plans never grant entry or keep a previous green lit.
- The map owns a persistent timer. Tile unload/reload rebuilds signal scenery from the current phase; it does not reset the cycle. The timer honors scene pause. An entire map re-entry starts its authored cycle.
- `movement_at(source_approach_id, turn)` returns the current lamp, a movement permission (`unknown`, `stop`, `clear`, `yield`, `proceed`), separate admission / clearance flags, incoming heading and the lane-width 3D stop line. The line center is 4.72 m behind the trimmed port; it matches the painted bar upstream of the crosswalk. Unknown or unsupported movements grant no permission.
- Two visored faces per approach are aimed toward oncoming traffic. Lens color is emissive display geometry, not a new source of road illumination. Six instanced lens batches and seven shared static meshes cover all eight faces. One collision body holds four narrow mast cylinders; no collisions extend below the heads or across the road.
- `res://tools/verify_rochester_traffic_signals.tscn` tests actual shipped road geometry and presentation assembly. Set `FQ_SIGNAL_CAPTURE=1` with an isolated profile and native renderer for four matched approach screenshots: noon green/yellow/red and midnight red.

## Park Avenue × Oxford Street: divided carriageway

[Monroe County’s published roster, September 18, 2026](https://www.monroecounty.gov/files/dot/pdfs/2026-09-19%20Signals%20List%20for%20MCDOT%20Website-Sorted%20by%20Municipality.pdf) identifies site **#380** as a three-color signal. The actual imported junction has five pavement mouths: two Park Avenue directions, the two-way north Oxford leg, the incoming southern Oxford carriageway, and its separate exit. The signal has exactly four inbound control records. It does not put a head, stop line, or traffic permission on the exit. The southbound mast uses that existing exit as its receiving side, rather than aiming into the separate northbound pavement. The two short Oxford mouth segments can continue to their stop lines only along the same exact directed source and already joined physical road sections.

The county roster establishes which intersection is signalized, not the real mast locations, turn restrictions or timing. The fixture locations and two-axis cycle are simulation choices. No crossing across both southern carriageways and the median is inferred. The routine is not a model for junctions with five distinct street movements, such as Rochester’s Five Corners.

To see the join status for every named city three-color source record, convert the pinned county PDF with `pdftotext -layout` and run `python3 tools/bake_rochester_signal_catalog.py COUNTY.txt --check --report COVERAGE.json`. The current roster has 413 city three-color records. The conservative name/source graph pass produced 51 candidates (one divided), left 123 multi-name or midblock entries for separate handling, and left 239 unmatched or ambiguous. This is not the number of all types of control in the city.

`res://tools/verify_rochester_signal_boot_layout.tscn` (with an isolated profile under `FQ_CONTRACT_USER_ROOT`) prints a machine-readable `FQ_SIGNALS_COVERAGE` line using the same pavement and controller code as the game. There are 33 active sites in the county catalog cohort, including Oxford; four candidates had no compatible exact pavement patch and fourteen were rejected during fitting. This cohort excludes the separately authored West Main pilot. The fixture also verifies movement, all-red separation, streamed lamps, receiving-side placement, and rejection of wrong-way or mismatched divided geometry. Use those reason buckets for a batch QA pass instead of manufacturing controls for unmatched records.
