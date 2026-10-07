# Element symbols

Simple black and white silhouettes for Icons TCG and Iconic Elements. All source artwork is **CC0 1.0**; this directory does not reuse the existing skull artwork because its CC0 provenance is not recorded in the repository.

`black/` and `white/` contain 128×128 RGBA PNGs with matching transparency. `svg/` contains equivalent normalized black vector geometry in a `0 0 128 128` viewBox, with at least eight pixels of outer space. `sources/` preserves the downloaded vectors byte for byte and is excluded from Godot import. Iconic Elements retains the EtG mapping as a fallback contract, but its player-facing surfaces use the mod's [supplied CC0 Mark symbols](../../mods/iconic_elements/assets/marks/README.md).

[manifest.json](manifest.json) records the mappings, full resource paths, source pages and download URLs, original archive member paths where applicable, CC0 license evidence, verification date, and SHA-256 hashes of sources and outputs. The `mappings.openetg` array follows the mod's element IDs including Chroma at zero; `mappings.icons_tcg` follows `Constants.ElementType`, including `NONE` at ten. The open hexagon represents Chroma or no affinity, depending on context.

## Sources and licensing

- **Kenney, Board Game Icons 1.1:** [asset page](https://kenney.nl/assets/board-game-icons) explicitly lists Creative Commons CC0. Flame, skull, hourglass, iron ore, burst, sword, arrow and hexagon come from this pack. The original [pack license](licenses/Kenney-Board-Game-Icons.txt) is included. The downward gravity arrow is a rotated copy of `arrow_right.svg`.
- **SVG Repo:** each of the following individual asset pages explicitly listed “CC0 License” when checked on 2026-10-04: [wind](https://www.svgrepo.com/svg/113083/wind), [moon](https://www.svgrepo.com/svg/343791/moon), [drop](https://www.svgrepo.com/svg/172260/water-drop), [snowflake](https://www.svgrepo.com/svg/100877/snowflake), [sun](https://www.svgrepo.com/svg/77527/sun), [leaf](https://www.svgrepo.com/svg/70929/leaf), [lightning bolt](https://www.svgrepo.com/svg/499270/lightning-bolt), [claws](https://www.svgrepo.com/svg/322042/claws), [star](https://www.svgrepo.com/svg/507428/star), and [plus](https://www.svgrepo.com/svg/470418/plus). SVG Repo is the listed uploader; no separate creator is identified on these pages. This applies to these specific assets, not every icon on SVG Repo.

Colors are flattened to black or white, bounds are normalized, and the star's background rectangle is removed. No source contours are redrawn. The [CC0 legal text](licenses/CC0-1.0.txt) is included from [SPDX's license text repository](https://raw.githubusercontent.com/spdx/license-list-data/main/text/CC0-1.0.txt); the [Creative Commons dedication](https://creativecommons.org/publicdomain/zero/1.0/) is the license authority. Credit is retained for provenance even though CC0 does not require attribution.

## Rebuild and verify

Run `python3 assets/element_symbols/build.py` from the repository root. It uses the local pinned sources and requires Python, Pillow, PyGObject/librsvg and `rsvg-convert`. It verifies source hashes, exports both monochrome PNG variants, verifies identical alpha and transparent margins, checks both enum mappings, and updates output hashes. A contact sheet is written to `/tmp/element-symbols-contact.png` for inspection.

| Symbol | Iconic Elements | Icons TCG |
| --- | --- | --- |
| Open hexagon | Chroma | None |
| Burst | Entropy | Hex |
| Skull | Death | Poison |
| Down arrow | Gravity | — |
| Iron ore | Earth | — |
| Leaf | Life | — |
| Flame | Fire | Fire |
| Drop | Water | Sanguine |
| Sun | Light | — |
| Wind | Air | — |
| Hourglass | Time | — |
| Moon | Darkness | — |
| Star | Aether | Magic |
| Bolt | — | Storm |
| Snowflake | — | Frost |
| Sword | — | Physical |
| Plus | — | Heal |
| Claws | — | Shred |
