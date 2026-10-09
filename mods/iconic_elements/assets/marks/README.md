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

Original Elements has twelve Marks. Chroma costs use text without a symbol.

The alpha conversion used ImageMagick:

```sh
magick SOURCE.webp -alpha on -fuzz 10% -fill none \
  -draw 'alpha 0,0 floodfill' OUTPUT.png
```

Run `python3 mods/iconic_elements/assets/build_quanta.py --runtime-only` from the
repository root to verify bundled PNG hashes. Full source verification with
`--check` additionally requires the original authoring WebPs under `../import/marks/`;
those source files are not present in every checkout.
