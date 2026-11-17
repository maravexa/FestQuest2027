# Proving Ground starter materials

Downloaded 2026-11-17 from Poly Haven, licensed CC0 1.0. Asset pages explicitly
identify their authors and CC0 dedication; [Poly Haven licensing](https://polyhaven.com/license)
permits redistribution, commercial use and modification without attribution.

| Asset | Author | Use / original scale |
| --- | --- | --- |
| [Hangar Concrete Floor](https://polyhaven.com/a/hangar_concrete_floor) | Dimitrios Savva | Floor, 2 m scan repeat |
| [Plastered Wall](https://polyhaven.com/a/plastered_wall) | Amal Kumar | Cover and perimeter, 2 m repeat |

The six downloaded 1024×1024 JPEGs are unchanged diffuse, OpenGL normal and roughness
maps. The accompanying source JSON records exact download URLs and SHA-256 hashes.
Godot imports mipmaps and VRAM compression (desktop/mobile formats). IAWorld shares
one floor and one wall material per world; world triplanar coordinates keep a 2 m
repeat across differently sized boxes. Normal strength is reduced to 0.45; no
height/displacement, layered shader or added light. The generic material path is
limited to Proving Ground. Custom maps preserve their existing colour contract.

Source download bytes are not GPU memory: record actual imported texture memory,
draw calls and frame times with the rendered acceptance fixture. Hardware Android /
integrated GPU endurance still requires physical acceptance.
