# Rochester Car: Spectral GT RS

- Model: [Spectral GT RS by JaronKBragg7337](https://github.com/JaronKBragg7337/spectral-gt-rs)
- License: [creator’s CC0 1.0 dedication](https://github.com/JaronKBragg7337/spectral-gt-rs/blob/main/LICENSE);
  [legal code](https://creativecommons.org/publicdomain/zero/1.0/legalcode).
- [Original direct GLB](https://jaronkbragg7337.github.io/spectral-gt-rs/spectral_gt_rs_game_ready.glb),
  fetched December 4, 2026; 4,688,844 bytes, SHA-256
  `e7b7f0d9de0c3bc3897c8134b1ceae5631b1da2690d336df18c3ea82e7238c73`.
- Included artifact: `spectral_gt_rs.glb`, 2,149,624 bytes. Closed precursor: 2,076,560 bytes and
  52,052 triangles versus 151,722 source triangles. SHA-256 of the closed precursor:
  `bec1e27c8ce605a37f71075b56571c31da9e6af09d5d0d3c67ef68d596936166`.
  Contains no external resources or scripts.
- This is a fictional car. The source keeps editable Blender and public model files;
  the repository packages only the adapted visual.

The adapted model replaces the opaque source cabin shell with real windshield,
roof, and window frames. It retains the source dashboard, wheel, seats, and body,
with the controls repositioned for left-hand-drive and a clear road sightline.
The normalized GLB is visual-only, +Y up and −Z forward, with wheel contact near
local Y = −0.18 m. Unused source animation, engine and suspension detail, and
high-poly text were removed; static geometry is grouped into body, cabin, glass,
and four wheels. `rochester_sedan.tscn` provides the separate `CockpitEye` marker;
the existing Rochester controller still owns handling, lighting and collision.

The door refinement keeps that bodywork and splits its real painted side skins
from the sill and cabin trim; the separate left/right pivot meshes preserve the
closed silhouette. The controller uses a short opening/closing sequence and does
not rebuild this geometry at runtime. Reproduce the door split with
`tools/rig_rochester_sedan_doors.py` on the closed normalized asset from
`7b889747:ff27/assets/vehicles/rochester_sedan/spectral_gt_rs.glb`.
SHA-256 for the hinged model:
`8cbadfa633778381ac4d7c689636865ce110e1db1c41e2a2e4811624b4463d42`.
