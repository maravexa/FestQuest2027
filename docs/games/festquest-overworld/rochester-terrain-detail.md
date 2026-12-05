# Rochester terrain: what gets finer, and what stays fixed

The original map is not a 16 m land grid because Godot cannot draw a finer
mesh. That is the original **elevation sample spacing**. Its visible tiles
already tessellated that survey at 16 m, 8 m along populated corridors,
and 4 m around two driving test pockets. More triangles alone merely
interpolate the original, smoothed landform.

This pass brings in a separate **17.30 km²** surface refinement for the
Genesee gorge and rim, Cobb's Hill and Washington Grove, and the Genesee
Valley Park / Erie Canal confluence. Each uses actual lidar-derived USGS
3DEP **1 m bare-earth source** rather than upscaling the 16 m image. The
game stores surveyed residuals on a 2 m lattice, at 5 cm vertical
quantization relative to the exact shipped 16 m file. That quantization
is storage precision, not a statement of survey accuracy. The package
is about 2 MB compressed and 8.6 MB decoded. A base-pack fingerprint and
bounded structural validation prevent a changed/missing base from pairing
with stale residuals.

| Video → Terrain Density | Existing/fallback land | Inside survey regions |
|---|---|---|
| Conservative | Existing 16 / 8 / 4 m geometry | No finer pack or added terrain shading |
| Balanced | Same existing 16 / 8 / 4 m | 8 m broad terrain; 4 m up to 28 geometry-qualified tiles; existing scanned stone only on visible steep surfaces |
| High | Same existing 16 / 8 / 4 m | Balanced plus 2 m in eight relief-selected 256 m cells and the four Park/Oxford test cells; more natural rock projection at close range |

Re-enter Rochester to apply a density change. No local-/remote-file
changes are needed at run time. Mini games and VR maps use their
existing settings paths.

## Compatibility and budgets

- Rendered triangles and driving shapes share the same stations and
  diagonal. Ground under roads/ramps/bridges does **not** import an updated
  engineered alignment. Fine residuals are suppressed within the road
  width plus a 12 m shoulder clearance envelope, then smoothly blended
  through +30 m. Rendered bank and shoulder samples come from those same
  triangles. Lane profiles, road offsets and elevation APIs retain their
  original calibrated reference.
- A 48 m feather removes changes at unsurveyed boundaries. After authored
  water submergence, extra edge vertices lie on their coarse neighbor's
  exact height **and normal** segments; no hidden skirts or incompatible
  collision surfaces are needed between adjacent near cells. The existing
  skirt still closes the coarse/near presentation at the streaming fringe.
- A high tile's 32,768 rendered and physical triangles are each budgeted.
  One visual mesh and one physics body per tile, up to 16 concave chunks
  of 2,048 triangles each. Regular samples and shape work yield under the
  existing streaming budget; a cell does not become driveable before all
  slices are available. This avoids camera-dependent ground/collision swaps.
- Xena isolated sample (Godot 4.7.2, representative near Cobb's Hill):
  512 / 8,192 / 32,768 triangles on the same selected tile. The former
  monolithic High mesh + collider call took about 61 ms; split High mesh
  array submission ~1.4 ms, individual shape setup ≤2.5 ms in the dry
  headless fixture and ~33 ms total across 16 shapes. High actually does
  more work: about 284 ms CPU sampling in that same fixture, paced in
  the actual streaming path. These are not device FPS, GPU/frame time, or
  a maximum across all urban GIS profiles. Off-patch triangle counts stay
  unchanged. The Park/Oxford higher-density comparison uses High.
- The surface is bare earth as observed, not building/canopy geometry,
  a survey of bridge decks, or sonar. Water, clipping corrections,
  retaining edge grades, waterfalls and route beds keep game-authored
  geometry. The slope shader is not identifying geological units.
  No new finer survey for Lake Ontario, the remaining metro, or beyond
  the current map. Year and exact acquisition dates are product metadata.

## Sources and rebuild

[USGS 3DEP 1-meter DEM dataset (public domain)](https://data.usgs.gov/datacatalog/data/USGS%3A77ae0551-c61e-4979-aedd-d797abdcde0e)
and the [USGS 3DEP product overview](https://www.usgs.gov/3d-elevation-program/about-3dep-products-services).
Exact UTM NAD83 zone 18N (EPSG:26918) source tiles, release asset
URLs, S3 ETags, header SHA-256s, frozen base hash, sample and pack
receipts are recorded in `rochester-terrain-detail-source.json`.
Vertical elevations are meters NAVD88 according to the 3DEP product
specification. GeoTIFF pixel centers are bilinearly sampled at the game
lattice; no horizontal world scaling or vertical rescaling/exaggeration.
The City’s official [Cobb's Hill Park and Washington Grove](https://www.cityofrochester.gov/locations/cobbs-hill-park-and-washington-grove)
and [Genesee Valley Park](https://www.cityofrochester.gov/locations/genesee-valley-park)
locations inform extent selection; no City data are republished in the pack.

```sh
python3 tools/bake_rochester_terrain_detail.py \
  --cache /tmp/rochester-1m \
  --report ff27/data/rochester/rochester-terrain-detail-source.json
godot --headless --path . res://tools/verify_rochester_terrain_detail.tscn
```

The bake reads HTTP byte ranges from four official GeoTIFFs with pinned
identity per run. Pillow/libtiff decodes only the intersecting LZW raster
tiles and rejects missing-data sentinels. No runtime service is contacted.
Visual validation uses `tools/capture_rochester_terrain_detail.gd` with
a private compositor/save and the production menu path. Compare identical
camera coordinates across `FQ_TERRAIN_TIER=0` and `FQ_TERRAIN_TIER=2`.

## Park Avenue / Oxford benchmark

High uses four contiguous 256 m cells of **2 m visual and physical
geometry** from the pre-existing measured residual coverage, not a global
density increase. The total benchmark is 0.262 km² (game X 1792–2304 m,
Z 256–768 m; see the source receipt for UTM bounds). It does not shrink or
exaggerate Rochester. Balanced and Conservative are unchanged. The four
tiles require 131,072 terrain triangles total instead of 26,624 in the
preceding High layout; the deliberately bounded cost is why this is not a
citywide change. No new DEM samples ship and the residual data is identical;
only four density records are added to the compressed pack.

The recorded 1 m source reference is from the pinned native **x28y479**
GeoTIFF and its two SHA-256-checked raster blocks. Relative to 172,800
off-lattice 1 m reference samples in tile interiors, the 2 m triangulated
bare-earth source model has 1.82 cm RMSE (3.67 cm absolute p95), versus
3.76 cm RMSE for 4 m and 7.51 cm for 8 m. This compares representations of
the same source: it excludes mismatched-density borders and does not
measure USGS absolute survey accuracy, final engineered road height,
roadside edits, or render quality. The additional 1 m reference is for
offline evaluation, not an alternate runtime grid. Changing the physics
lattice would require changes to the pavement cooker, seams, and collision,
plus a new performance budget.

After a terrain-density change, rebake the pavement envelope before
publishing or cooking near-ground chunks. On live geometry High retains
the same 2 m lattice for both renderer and collision, and all boundaries
still use the coarser neighboring edge segments when needed.

## Asphalt clearance, including the edge of the lower Inner Loop

The old centerline cuts shaped the surrounding land, but the actual 2–16 m
terrain triangles could cross the finished pavement where a bank changed height
between their vertices. The final stage now caps the **terrain**, not the road or
the vehicle, beneath the asphalt footprint. Both the road's crown/width/bank
and the compared terrain are triangulated; two roads sharing an XY position retain
their separate elevations. Ground already lower than the cap is not raised, so an
overpass does not acquire a solid earthen wall. The mesh and its collision use
identical capped vertices. The hillside outside affected terrain cells is unchanged.

After an import, width/grade or tessellation change, run
`FQ_AUDIT_GODOT=/path/to/godot tools/bake_rochester_pavement_envelope.sh`.
The developer bake exports the real crowned road strips, forks and junction
fans, then cuts a conservative **6 cm** vertical clearance at the three vertices
of each terrain triangle whose XY projection intersects an asphalt triangle.
Mixed-density edges constrain the coarser endpoints too. Finite faces with steep
or degenerate normals use a conservative level cap or are disregarded if they have
zero footprint. These numbers are game tolerances, not an engineering standard.
The source GIS is never rewritten. Non-default West Main authoring edits extend
the immutable envelope locally at load. This is not a general tunnel-boring tool.

The three compressed alternatives total 2.51 MiB; only the active terrain tier
is inflated (3.26–3.77 MiB). No road-face fitting runs in ordinary default play.
The first Dev map audit uses its own terrain query cache to compare five transverse
probes per sampled road station against final terrain triangle heights. A positive
intrusion over 5 mm emits a `terrain_intrusion` warning with location and depth.
This sampling is a regression screen, not an exhaustive certification of every pixel,
road type, sidewalk, or unmodeled source feature.

On Xena, all three bake tiers covered **1,615,221** emitted road/junction triangles.
At North Street/Inner Loop, 678 of 20,892 grade-versus-pavement probes were inside
terrain before; peak intrusion was 2.77 m. None intersected after; worst clearance
was 7.9 cm. Gates I-390 had no penetration in its 7,556 control probes in either
build. The High fixture also confirmed zero shared-edge gap at 634 boundary probe
positions. Conservative full-map Dev audit: **44,359** sampled road rows, **zero
terrain-intrusion findings**, 418 exclusions, 1,170 with no measurable asphalt
strip. The 3,201 other curvature/grade/junction screening findings are independent.
The offline pack includes generated junction triangles even where an imported
row is too short to emit its own strip. This does not prove every shoulder apron,
prop, texture, or distant raster is visually correct.

Replay: `tools/verify_rochester_pavement_clearance.tscn` with `FQ_CLEAR_TIER=0/1/2`
in an isolated user profile; `tools/verify_rochester_dot_audit.tscn` runs the full
default network check separately. Always compare nearby lane-level images as well.
