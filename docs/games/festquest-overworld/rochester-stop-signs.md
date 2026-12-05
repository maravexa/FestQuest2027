# Rochester: directed stop signs

**Playtest.** Open Overworld and approach the downtown end of Irving Place.
The red octagonal sign stands on the driver's right ([OSM approach node](https://www.openstreetmap.org/node/14208062649)). At Commercial Street
and Mill Street, the mapped all-way junction uses the secondary plaque.
These are deliberately not painted onto the terrain or added to highway
lanes merely because a road segment has an endpoint.

## Coverage and provenance

The offline fixture downloaded OpenStreetMap stop-tagged nodes and their
parent way geometry through Overpass. The snapshot's base timestamp is
2026-12-05T04:23:20Z (UTC). The baker tests direction, road name and geometric
agreement against the bundled at-grade road graph; a stop must approach a
joined public junction and cannot be copied to the opposite lane by proximity.
An all-way junction marker becomes signs only on its unambiguous inbound
approaches. It admits 743 game approaches from 710 of 1,667 mapped nodes,
including 110 signed all-way approaches. Unknown directions, detached points,
ambiguous joins, expressways, grade mismatches, and unverified intersection
ports are excluded. Existing compiled signals take runtime precedence.
OSM contributors can place the marker at a stop line rather than the physical
pole; depicted curb offsets and the shared street hardware are authored for
this game. No comprehensive, current official pole inventory is asserted:
[Monroe County DOT](https://www.monroecounty.gov/dot-trafficops) maintains
regulatory signs, while OSM evidence remains incomplete. Missing signs are
not proof that an approach is uncontrolled.

[© OpenStreetMap contributors](https://www.openstreetmap.org/copyright),
[ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/).
Both the frozen extract and generated adapted database are available alongside
the game, separately licensed. The full map shows the source attribution.
Reproduce without any network requests:

```bash
PYTHONDONTWRITEBYTECODE=1 python3 tools/bake_rochester_stop_signs.py
```

## Streaming and controls

Nearby tile-owned sign instances share one indexed mesh per prototype and no
light nodes, shadow draws or per-sign processes. The exact same directed
catalog is used by the waypoint autopilot and ambient traffic independently
of tiles and mesh range. An approach requires a full stop; an existing
traffic signal still wins, and modeled moving cross traffic can extend the
hold. This is a bounded game behavior, not a replacement for a fully authored
priority/arrival-order simulator. Do not assume right-of-way when no record
matches.

## Verification

- Production-menu logic: `res://tools/verify_rochester_stop_signs.tscn`.
- Native driver-lane capture:
  `bash tools/capture_rochester_road_audit.sh --stop-sign`.
  Use the same disposable Godot profile conventions as other release gates.
