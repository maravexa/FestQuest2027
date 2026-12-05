# Civilian Ambient Sedan

This optional ambient variation uses Innerscene's original [CC0 sedan](https://www.innerscene.com/tools/library/3d-parts/sedan-car-42109739), not a name-brand replica. Its checked publisher download is [sedan-original.glb](https://www.innerscene.com/api/library/sedan-car-42109739/download), 641,908 bytes, SHA-256 `187c9935c40f952837fe2d98200b390415e695196d7b1280c9ec3ebb1bf4961b`. The anonymous clean download loaded with 72 labeled mesh parts and nine materials.

The publisher separates the real glazing, coachwork, wheels and lamps, but the source cab loft is opaque under its window panes. The bake uses ten exact pane-volume cuts in that original loft, applies shared transparent glass, preserves the original roof cap, rebuilds A/B/C pillars on measured glass seams, and uses visible seats/dash from the [CC0 Spectral interior](SOURCE.md). The real seated MakeHuman driver fits below the taller sedan roof. The baker fails unless five front, side and rear sightline probes actually reach glazing without hitting an inset body panel. There is no cockpit control mode for this ambient car.

The output is 112,451 bytes, SHA-256 `833bdabc38a411c9b4678dc34baa4a686e15fa8fb0cc23bc869596ab43d7ad98`. It has 6,397 near and 1,943 far triangles per vehicle. It shares the Spectral model's eight-part batching scheme, population cap, persistent IDs, collision bodies, fixture lighting and shared driver batch. Near detail is limited to 16 vehicles across both models combined. The model is selected for roughly 70% of simulation IDs and is never switched when a vehicle changes LOD or crosses a tile. If the optional pack is unavailable, the known-good Spectral visual remains in use.

## Rebuild

```bash
blender -b --factory-startup --python tools/bake_rochester_civilian_lods.py -- \
  /tmp/sedan-original.glb ff27/assets/vehicles/rochester_sedan/spectral_gt_rs.glb /tmp/civilian-traffic.json
godot --headless --script tools/pack_rochester_traffic_lods.gd -- \
  /tmp/civilian-traffic.json ff27/assets/vehicles/rochester_sedan/civilian_traffic_lods.scn
```
