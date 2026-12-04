# Rochester greenery, planting and small props library

All 42 models below are covered by [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). `MANIFEST.json` pins each local GLB by SHA-256 and records its publisher page. This folder is a Rochester palette; it does not change the Vampirates or Younger Scrolls vegetation libraries.

| Author and original asset page | Local role |
| --- | --- |
| [Kenney Nature Kit](https://kenney.nl/assets/nature-kit) | 32 GLBs: deciduous, conifer and shrub silhouettes with alternate shapes; rocks, grass, flowers, mushrooms and woody debris; small fencing. The creator page gives the license; the payload mirror and checksum of each selected asset are recorded separately. |
| [Kenney City Kit Suburban](https://kenney.nl/assets/city-kit-suburban) | 4 GLBs: planted pot, low fence and two small planted trees. |
| Innerscene [Oak Street Tree](https://www.innerscene.com/tools/library/3d-parts/oak-street-tree-light-canopy-a469b6df) and [Light Conifer](https://www.innerscene.com/tools/library/3d-parts/conifer-light-sprays-1014156d) | Close variants with taper, root flare, branch hierarchy and asymmetric foliage. Their originally separate branch/canopy parts were joined and geometry-budgeted via `tools/adapt_rochester_greenery.py`; the mesh retains original materials. The inexpensive tree distance meshes are simplifications of the same oak and conifer, retaining bark and foliage color. |
| [Rico Cilliers / Poly Haven Shrub 03](https://polyhaven.com/a/shrub_03), [license](https://polyhaven.com/license) | Realistic near-view leafy and upright stem variants, isolated from two of the original asset's meshes. 512px compact albedo/roughness/normal atlases preserve cutouts, UVs and material in self-contained GLBs. |

## Placement

Only a subset of this library is in the current automatic scatter. Use the remaining choices for hand-placed gardens, fence lines, trails and future district presets. Roadside/city landscaping is art direction and **not** a claim about real vegetation or county planting locations. Road types, known widths, grade, delivered building collision volumes, and deterministic spacing keep plant geometry out of travel surfaces and building envelopes. A checked planting group dresses the West Main arrival on foot, with open driving and mounting paths. Props are visual dressing, not interactables. In particular, furniture and vegetation do not create collisions; the separately managed pole system has real, narrow collisions.

Per streamed 256m tile, keep at most 36 placements including the arrival accents, with shared mesh prototypes; subcell culling is 128m. Close foliage uses bounded source triangulation and original materials, distance foliage becomes coarse silhouettes, and small ground cover drops out earlier. Position and scale are deterministic between loads. This is local scene complexity; no frame-rate claim for Android.
