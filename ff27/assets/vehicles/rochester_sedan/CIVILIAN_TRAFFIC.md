# Civilian Ambient Sedan

This variation uses Innerscene's original [Graphite four-door sedan (CC0)](https://www.innerscene.com/tools/library/3d-parts/graphite-four-door-sedan-eed96d12), an unbranded sedan with 304 distinct mesh parts and 132,082 source triangles. The checked [direct GLB](https://www.innerscene.com/api/library/graphite-four-door-sedan-eed96d12/download) downloads without an account and is 5,060,456 bytes, SHA-256 `736f2fb92e8606db76714344d0c732ce1d033b74d9822b95da89c41e1c006308`. The same publisher's [white variant](https://www.innerscene.com/tools/library/3d-parts/white-four-door-sedan-1f271353) shares the body, crown, front window and wheel geometry for those inspected parts, so it isn't counted as another fleet model. [Mint's silver sedan](https://mint.gg/free-3d-models/silver-sedan-car) has a single opaque textured material; a dark pane in that source does not expose the cabin.

This replaces the angular older civilian bake. The new source has a rounded 14-station coachwork loft, sculpted wheel wells, curved glass, actual roof pillars, mirrors, door seams, lens housings, and its own seats, dash and steering wheel. The near tier simplifies source parts independently to preserve wheel rims, fender curves and cabin furnishings; the far tier retains the chassis, roof and main cabin silhouette rather than using a box. The source's tiny uniform palette textures become vertex colors; the output adds no texture memory. It uses the common paint/trim/glass/lamps materials, per-ID paint and instrumented brake lamp shader. The bake verifies five sightlines to real glazing in each tier and checks overhead clearance at the MakeHuman seating position. There is no cockpit control mode for this ambient car.

The packed scene is 337,954 bytes, SHA-256 `2a22b8431ef55985390026dfdcf9e28979b1bf86de6099cb11efb938f126e02a`. Each civilian sedan uses 23,754 near or 3,750 far triangles. Vehicle IDs, traffic mix, ground contact, collision bodies, cap of 16 detailed vehicles and the shared driver mesh are unchanged. An optional pack failure still falls back to the original Spectral traffic without changing vehicle behavior. These are intermediate traffic, not hero or player-enterable models.

## Rebuild

```bash
blender -b --factory-startup --python tools/bake_rochester_civilian_lods.py -- \
  /tmp/graphite-four-door-sedan.glb /tmp/civilian-traffic.json
godot --headless --script tools/pack_rochester_traffic_lods.gd -- \
  /tmp/civilian-traffic.json ff27/assets/vehicles/rochester_sedan/civilian_traffic_lods.scn
```
