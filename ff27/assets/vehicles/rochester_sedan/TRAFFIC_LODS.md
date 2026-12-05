# Spectral GT RS Ambient Traffic Asset

The traffic mesh pack is a compressed Godot 4.7 scene of eight immutable meshes.
It is derived from this directory's existing [CC0 Spectral GT RS](SOURCE.md),
not a separate acquisition. The original wheels, glazing, closed hinged doors,
dash/seats, and exterior lamp meshes remain identifiable. Interior instruments
and hidden details are omitted. No runtime Blender dependency, imported model
scene per NPC, or texture atlas is needed. Paint can be varied per instance.

Build artifact: 197,584 bytes, SHA-256
`9e427eac466fcc21db73991401490c204a2f8f904c20e72ba205d10868517484`.
Source GLB SHA-256: `8cbadfa633778381ac4d7c689636865ce110e1db1c41e2a2e4811624b4463d42`.

Each car has 10,094 triangles at near detail and 1,929 at far detail. The four
surfaces per tier are separate shared batches: paint, exterior trim (including
the actual wheels), transparent glass, and lit lenses. Near distance is 72 m
with 91 m exit hysteresis and a 16-car cap; the shared detailed character pool
is also capped by the same near tier. Vehicle footprint, contact sizes, actor
IDs and signal logic do not depend on detail. The scene is requested lazily
after the world is already playable. Until it is available, traffic does not
substitute primitive cars.

Rebuild on the project-pinned Godot and Blender 5.3:

```bash
blender -b --factory-startup --python tools/bake_rochester_traffic_lods.py -- \
  ff27/assets/vehicles/rochester_sedan/spectral_gt_rs.glb /tmp/spectral-traffic.json
godot --headless --script tools/pack_rochester_traffic_lods.gd -- \
  /tmp/spectral-traffic.json ff27/assets/vehicles/rochester_sedan/spectral_traffic_lods.scn
```

The bake normalizes the original wheel contact (source Y = −0.18 m) to road
height, preserves −Z forward, applies the closed door-node transforms, and
scales to the traffic collider's approximately 1.72 × 4.13 m footprint.
