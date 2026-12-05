# Rochester sky: full Moon

Credit: **NASA's Scientific Visualization Studio**. Ernie Wright (visualizer), Noah Petro (scientist), James Tralie (producer). [Moon Phase and Libration, 2025, SVS 5415](https://svs.gsfc.nasa.gov/5415/), published November 22, 2024. The credited visualization uses Lunar Reconnaissance Orbiter laser altimetry and a natural-color Wide Angle Camera mosaic. This is a NASA visualization based on spacecraft measurements, not a standalone photograph.

- [Source still, phase_full.1571_print.jpg](https://svs.gsfc.nasa.gov/vis/a000000/a005000/a005048/phase_full.1571_print.jpg). Source SHA-256: `f6766945087efb8f0f91ac0ec8e74a194ff9b7b65414f2d0859669367992a172`.
- Adaptation: source cropped to `(73, 73, 951, 951)`, Lanczos reduction to 512×512, losslessly converted to WebP. No lettering, logos, audio or third-party photo credits on the source still.
- [NASA Image and Media Guidelines](https://www.nasa.gov/nasa-brand-center/images-and-media/): media and textures are generally not subject to U.S. copyright unless otherwise noted. NASA does not endorse this game. Do not relabel this image CC0; it is the credited NASA public material described above.
- The source still is mapped to a phase-shaded sphere at [the Rochester observer's measured direction and display-scaled angular size](../../../docs/games/festquest-overworld/rochester-celestials.md). The terrain texture does not change with the calendar (libration is unmodeled). The [Moon’s apparent diameter is about half a degree](https://science.nasa.gov/mission/hubble/multimedia/hubble-glossary/).

## Deep Star Maps 2020

Visual by Ernie Wright, **NASA/Goddard Space Flight Center Scientific Visualization Studio**, Sept 9, 2020, [SVS 4851](https://svs.gsfc.nasa.gov/4851/). Catalog inputs include ESA Gaia DR2, Hipparcos-2 and Tycho-2. No third-party photograph, logos, constellation-line or text overlays. The [NASA media-use guidelines](https://www.nasa.gov/nasa-brand-center/images-and-media/) above apply; this is not an endorsement or a CC0 claim.

Source: [8K celestial OpenEXR](https://svs.gsfc.nasa.gov/vis/a000000/a004800/a004851/starmap_2020_8k.exr), SHA-256 `dc6c4f413e85707a29a25a9451148154554ecca2c996f84fa8f47b65ef9ff7c4`. Plate carrée, center RA 0h, RA increases left; north pole on top. 1.7 billion plotted sources at native master resolution. The two game maps compress the display range to 8 bits; bright stars clip, so the result is not photometric data.

To regenerate from the verified source (ImageMagick with OpenEXR):

```sh
magick starmap_2020_8k.exr -alpha off -depth 8 -sampling-factor 4:4:4 -quality 96 deep_stars_svs4851_8k.jpg
magick deep_stars_svs4851_8k.jpg -resize 2048x1024 -sampling-factor 4:4:4 -quality 94 deep_stars_svs4851_2k.jpg
```
Godot imports both as mipmapped VRAM-compressed textures (S3TC / ETC2); only the tier in use is held after switching. No source EXR or runtime external requests.
