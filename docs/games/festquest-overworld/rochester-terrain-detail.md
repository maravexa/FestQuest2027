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
| High | Same existing 16 / 8 / 4 m | Balanced plus 2 m in eight selected 256 m cells; more natural rock projection at close range |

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
  unchanged; use Balanced for the playtest default.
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
