# UI symbol fallback fonts

Three subsets of Noto (SIL Open Font License 1.1, `LICENSE`), holding **only** the glyphs this
project's UI draws that the engine's default theme font — Open Sans SemiBold — does not contain.
43 glyphs, 19.8 KiB in total.

They exist because of a bug that is invisible on desktop and obvious in a browser. When a glyph is
missing from the font, Godot's TextServer borrows it from a **system** font; a browser tab has no
system fonts, so the same glyph renders as a hex box instead. Every arrow, ● pip, ★, ✓ and ✕ in the
UI was affected in the web build.

Installed as a fallback chain on `ThemeDB.fallback_font` by `shared/ui/text/ui_symbol_font.gd`,
which runs from `UIThemeMgr`. A chain rather than one merged file: merging faces with different
`unitsPerEm` misaligns their glyphs, and Godot's fallback list costs nothing to extend.

Rebuild with `tools/build_symbol_fonts.py` after adding a glyph to the UI. Check what is missing
with `godot --headless tools/probe_font_coverage.tscn`.

**Not covered: emoji** (U+1F300 and above — 🎲 🗺 ✨ and friends). They appear only in overworld and
editor dev tools, which no web build ships, and an emoji font is megabytes rather than kilobytes.
