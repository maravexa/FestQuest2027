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
