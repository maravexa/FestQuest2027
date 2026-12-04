# Rochester surface textures

All three diffuse scans are by Charlotte Baglioni, from Poly Haven under
[CC0 1.0](https://polyhaven.com/license). The 1024×1024 source JPEGs were
transcoded to WebP (RGB, quality 88, method 6; no resolution change).

| Shipped texture | Source asset | SHA-256 of source 1K diffuse JPEG |
| --- | --- | --- |
| `concrete_pavement_02.webp` | [Concrete Pavement 02](https://polyhaven.com/a/concrete_pavement_02) | `e129ee6b59b6ed7f65b4c4c5ba9eb583d13d040ec26bef5d5d4e0080fe342e7a` |
| `leafy_grass.webp` | [Leafy Grass](https://polyhaven.com/a/leafy_grass) | `cfa40bc9d9417d1852db8753a8d5917f110c40101179f63543c382e39bc05e4a` |
| `dirt.webp` | [Dirt](https://polyhaven.com/a/dirt) | `6ce6ca7e28ed046f7f93fa60dcb29f8cf42cd5a539adc5676675acccfa34efd3` |

Rochester only. Shared, mipmapped, world-aligned materials; no new terrain
geometry or collision is generated. The grass/dirt detail fades to the
existing broad terrain tint rather than adding texture lookups to the far mesh.

## Road-network finishes
These two additional diffuse scans (1024×1024 JPEG, RGB → WebP quality 88
method 6) are CC0 under the same [Poly Haven license](https://polyhaven.com/license).
The road surface uses neutralized asphalt grain at its native 2.3 m span,
a low-frequency variation and derivative-filtered paint. The sidewalk uses
an **unjointed** 2 m concrete scan, road-local UVs and generated transverse
contraction cuts instead of square patio pavers projected on world axes.

| Shipped texture | Source and photographer | SHA-256 of source JPEG |
| --- | --- | --- |
| asphalt_floor.webp | [Asphalt Floor](https://polyhaven.com/a/asphalt_floor), eye-candy.xyz | 3c4b3ff069a45e3af920f179ab8446a24c9c5cba32c563c235301e638e0ffb55 |
| smooth_concrete_floor.webp | [Smooth Concrete Floor](https://polyhaven.com/a/smooth_concrete_floor), Dimitrios Savva | 079587ae48fb3e2bfb0d0f9209eb75dc26ee30e213403d96377a30f6f6955092 |
