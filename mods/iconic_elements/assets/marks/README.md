# CC0 Mark and quanta symbols

These twelve 128×128 PNGs are the runtime element symbols for Iconic Elements.
They are derived from the user-supplied CC0 WebPs in `../import/marks/` by making
the connected white canvas transparent with a 10% color tolerance. The symbols'
interior pixels, dimensions and names are otherwise retained. Both Mark cards and
quanta UI use this set.

The source files were supplied to this repository as CC0 on 2026-10-06. The
[CC0 1.0 legal text](../../../../assets/element_symbols/licenses/CC0-1.0.txt) is
already retained with the shared symbol library. [`manifest.json`](manifest.json)
records source and derived hashes so later changes cannot silently alter the set.

Original Elements has twelve Marks, so no Chroma image was supplied. Chroma-only
costs continue using the pinned rainbow `e0.png` from openEtG; elements 1–12 do
not use the openEtG orbs.

The alpha conversion used ImageMagick:

```sh
magick SOURCE.webp -alpha on -fuzz 10% -fill none \
  -draw 'alpha 0,0 floodfill' OUTPUT.png
```

Run `python3 mods/iconic_elements/assets/build_quanta.py --check` from the
repository root to verify all sources, outputs and the Chroma exception.
