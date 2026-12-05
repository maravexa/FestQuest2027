# Rochester surface textures

The three initial diffuse scans are by Charlotte Baglioni, from Poly Haven under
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


### Weathered Finish

The variants are derived from these same five textures, with no additional
assets. Asphalt combines millimeter grain with world-space oxidation and
road-aligned utility cuts. Muted weathering modifies line pigment without
moving the line edges or changing marking widths; the repair masks fall
away from intersections, road edges and the distant pixel footprint.
Conceptually, the goal is to make surfaces read at normal walking/driving
distance on low-budget hardware, not to reproduce a specific game's renderer.

Sidewalk contraction joints still follow the slabs. Noise and scanned
grain share world coordinates across corners, while the vertical curb face
uses its own longitudinal frame. Lawn variation blends two differently
oriented ground scans with dry pockets; ground, filled road shoulders and
sidewalk backs use identical fields at their shared positions. No animated
noise or added objects, geometry, collision or texture samples.

Renderer references: [Godot spatial shader color-space and derivative builtins](https://docs.godotengine.org/en/stable/tutorials/shaders/shader_reference/spatial_shader.html),
[shader derivative semantics](https://docs.godotengine.org/en/stable/tutorials/shaders/shader_reference/shader_functions.html).

Validation used two same-scene A/B runs of 120 measured frames per material
version at each 1920×1080 camera. On Xena's RX 6700 XT, the GPU median rose
0.12–0.15 ms on West Main and 0.02–0.08 ms at Park/Oxford. Draw calls and
primitive counts stayed identical within each camera (360 / 440,507;
171 / 170,274). The baked raster fixture verified that near paint remains
readable, a known repair is visible at walking distance, and the painted-road
to junction-apron transition gives zero measured luma difference in its test
patch. This is a desktop renderer check, not a Steam Deck or Android benchmark.

### Highway concrete medians

Medians share the existing Smooth Concrete Floor scan for newer concrete and
blend into [Concrete Wall 007](https://polyhaven.com/a/concrete_wall_007) (CC0,
photography by Charlotte Baglioni, processed by Dario Barresi and tiled by
Rico Cilliers). The 1K source diffuse JPEG (SHA-256
`1a5ff668a66e147d9fb795d8407ca67a144a1ca010779a5b8386137a4917a086`)
was reduced to a mipmapped 768 px WebP. World position selects clean, worn and
heavy-wear appearances; longitudinal grain, vertical runoff and lower road
spray remain coherent across streamed sections. Steel and reflectors do not
sample the scans. A shared tile material preserves geometry and collision.

Concrete median dimensions use [NYSDOT sheet 606-14](https://www.dot.ny.gov/main/business-center/engineering/cadd-info/drawings/standard-sheets-us-repository/606-14_01012022.pdf)
as a game-scale reference: the modeled rigid profile exposes 42 in above the
adjacent pavement, with a 24 in toe and an 8 in nominal crown (before chamfer).
RIS generic barriers do not identify physical hardware; they keep the same
visible height and use a narrower fitted footprint to preserve the shoulder.
Steel stays on its existing profile. The larger concrete shape drives both
rendering and collision and is withheld where its protected fit fails; this
is not a field claim about the barrier installed on any given road.

## Railing finishes

Galvanized steel and weathered timber use CC0 Poly Haven albedo, roughness
and OpenGL normal maps. The 1K source maps were resampled to 512² WebP with
mipmaps, preserving the source grain direction. There is no cross-section
or route behavior change from switching finish.

- [Galvanized Sheet Metal](https://polyhaven.com/a/galvanized_sheet_metal):
  `rail_galvanized_{color,rough,normal}.webp`.
- [Rough Wood](https://polyhaven.com/a/rough_wood), Rob Tuytel:
  `rail_weathered_timber_{color,rough,normal}.webp`.
