# Rochester road motorcycle

The source is [Road Motorcycle](https://www.innerscene.com/tools/library/3d-parts/road-motorcycle-f2519759),
an original, unbranded model by Innerscene Corp. The publisher marks the asset
[CC0 1.0 Universal](https://creativecommons.org/publicdomain/zero/1.0/);
the downloaded glTF also embeds the maker's CC0 dedication. Source verified
2026-12-04.

- Source download: <https://www.innerscene.com/api/library/road-motorcycle-f2519759/download>
- Source SHA-256: `99a43f29580c3ec2c797131b372f67b9be877010d383e2baf5358106e1913ed9`
- Adapted SHA-256: `17ce98588601a20e6827b0fd82e3c93302346578be5ee4520157b5608072df3f`
- Model: 17,724 original triangles, five meshes, material colors, no texture dependencies.
- Adaptation: combine the original transforms by material and part. Keep separate
  front and rear axles and each lamp lens. Face Godot's local `-Z` and place
  the tires at the existing Rochester bike's `-0.18 m` contact plane.
  Lamp sockets sit just outside their lenses; runtime duplicates only their
  materials for independent headlight and brake glow. The glTF adds no
  physics, seats or camera rigs.
- The local adaptation is also dedicated CC0 1.0. No claims of
  manufacturer-specific appearance, suspension, or physical model fidelity.

Reproduce after retrieving the pinned original (no Blender or network runtime):

```sh
python3 tools/adapt_rochester_motorcycle.py motorcycle-original.glb /tmp/road_motorcycle.glb
```
