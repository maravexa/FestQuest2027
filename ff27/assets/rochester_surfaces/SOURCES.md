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
