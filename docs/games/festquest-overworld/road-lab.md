# Road Lab: Author, Reload, Drive

Open the editor build on Xena, enable **DEV TOOLS**, then enter
**Build Mode → Maps → Road Lab (flat test world)**. Under **Roads**, select a
preset and adjust forward/reverse lanes, lane width, paint, and the optional
speed limit. The canvas guides show tile boundaries, not gameplay geometry.

- **Draw Road:** Click the start, optional bend points, then the end and
  **Apply**. The tool snaps to nearby named same-grade endpoints.
- **Snap T:** Click a road away from its corners, click the branch endpoint,
  then **Apply**. This adds a branch and splits the original road in one
  undoable step; it does not infer a connection to a bridge above it.
- **Add Parking:** Click a straight curb with room for the 6 m apron.
  The actual road cross-section determines the apron, physical surface
  and legal curbside connection. Wrong side, floating pads, and missing
  curb connections are rejected.
- **Undo / Redo** are the Build Mode history primitive. **Save My Draft**
  remains local. **Save Roads to Core** stages only a validated road source;
  it does not replace asphalt under a live car. Under **Maps**, choose
  **Reload Road Lab (apply saved roads)** and try the production sedan.
  The lab cannot overwrite a player save.

## Play a data-only pack in the player

Install the road-only manifest and explicitly opt in (see
[World Packs](../../modding/festquest-world-packs.md)) for map `fq_road_lab`.
On the existing Overworld pause menu choose **Play World Pack · Road Lab**.
The disabled/absent pack exposes no menu entry. Invalid geometry or a pack
that exceeds the test area is refused before unloading the outgoing world.
Already loaded maps remain fixed until re-entry. Choose **Return from Road Lab**
to go back. No editor or DEV TOOLS is needed for read-only play, and the
road editor and Core write stay editor-only.

A ready-to-install [sample pack](../../../plugin_api/templates/world_packs/road_lab_sample/world_pack.json)
follows the exact curved road, junction and parking apron tested natively.
Copy its folder to `user://world_packs/road_lab_sample/`. On a fresh setup,
the [example selection](../../../plugin_api/templates/world_packs/enabled.example.json)
can be copied to `user://world_packs/enabled.json`; otherwise add its ID under
`maps.fq_road_lab` without replacing your existing selection. It is not
installed or enabled automatically.

Road Lab uses local XYZ metres, ground Y=0, pavement Y=0.08, usable test
area X -360…160 and Z -190…110. The sedan spawns around x=-310,z=-76:

```sh
printf %s 'festquest-road-lab|local-meters|ground0|bounds:-360,-190,520,300|v1' | sha256sum
```

The result binds the manifest to this specific map base. To convert a
hand-authored road from Core into a pack in this slice, translate its
nodes, profile additions, segment records and parking data into
the named operations in the World Packs contract. A one-click Core-to-pack
exporter is not included.

## Scope and verification

The small authored graph uses one deterministic source compiler. It produces
material-tagged pavement, station-anchored paint, parcel access, and explicit
directional lane links. Coordinates are stored in integer millimetres
and edge intersections are computed before in-engine render/physics
publication. Tile output hashes include shared border signatures,
and the content manifest includes the effective source revision plus
the lane/parking recipe. The diff reuses only payloads that match an
independent full reference run; this initial small-graph implementation
**does not** bypass full graph evaluation for the diff. Parking has
enter/exit links, not an automatic NPC parking or routing feature.
The sandbox flat mesh and class defaults are not a roadway design standard.

Rochester's existing **West Main × Fitzhugh** edit remains narrowly bound
to the four real imported approaches. It uses the new cook to validate
previewed width, paint and authored speed, but retains the established
approach taper and production streamed collision assembly. The new
world-pack adapter does not replace live surveyed Rochester roads.

- `tools/verify_world_road_cook.tscn`: exact signed-coordinate seam and
  frozen-source West Main, 8 physical ray contacts, separate bridge tier,
  stable IDs, parking link, graph order invariance and damaged tile rejection.
- `tools/verify_world_road_lab.tscn`: actual editor click/reload, parking,
  undo/redo, guarded saves, enable/disable from the real map router and
  physical sedan travel across a tile boundary.
- Run with Godot 4.7.2 and disposable `FQ_CONTRACT_USER_ROOT` /
  `XDG_{DATA,CONFIG,CACHE}_HOME`, never the main profile.
