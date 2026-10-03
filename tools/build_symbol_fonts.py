#!/usr/bin/env python3
"""Build the tiny symbol fonts the UI falls back to for arrows, shapes and check marks.

WHY THIS EXISTS. The engine's default theme font is Open Sans SemiBold, and it does not contain any
of the geometric or arrow glyphs this project's UI is built out of — 46 of them, from the campaign
board's paging arrows to the card slot's ● pips. On desktop that is invisible, because TextServer
quietly borrows a missing glyph from a SYSTEM font. A browser tab has no system fonts, so the same
glyph renders as a hex box, which is exactly the bug the web build shipped with.

So the glyphs have to travel in the pack. This subsets them out of Noto (SIL OFL 1.1) into files of
a few KB each, which are then installed as a fallback CHAIN on ThemeDB.fallback_font by
shared/ui/text/ui_symbol_font.gd — a chain rather than one merged font because merging faces with
different unitsPerEm misaligns glyphs, while Godot's fallback list costs nothing to extend.

Re-run after adding a new glyph to the UI; tools/probe_font_coverage.tscn reports what is missing.

NOT COVERED, on purpose: ✨ 🌀 🌐 🌱 🎲 💾. No monochrome Noto face carries them, and the only source
is a colour emoji font measured in megabytes. All six appear solely in overworld and editor dev
tools (ff27/scripts/build_mode_controller.gd, zone_tab_panel.gd), which ship only in the full
desktop build — where the system font fallback that hides this whole problem is available anyway.

    Usage:  tools/build_symbol_fonts.py            (writes assets/fonts/)

Needs fonttools and the Noto fonts installed (`noto-fonts` on Arch). Both are BUILD-time only.
"""
import os
import subprocess
import sys

OUT = "assets/fonts"
SRC = "/usr/share/fonts/noto"

# Glyph -> source face. Assignment produced by a greedy cover over the installed Noto faces (see the
# module docstring); kept explicit so the output is reproducible rather than dependent on whatever
# happens to be installed. Order here is the fallback order Godot will try.
PLAN = [
    ("fq_symbols_math.ttf", "NotoSansMath-Regular.ttf", "FestQuest Symbols Math",
     "←↑→↓↔↻⇧─░▒▓▲▶▸►▼◀◄◉●◐◯★☆♥♪✓⟳⟷⬜⬡"),
    # Symbols2 also carries MONOCHROME forms of six of the pictographs the UI uses as icons. Taking
    # them from here rather than an emoji font is the difference between 3.5 KiB and several MiB,
    # and a flat glyph suits the UI better than a colour emoji anyway.
    ("fq_symbols_misc.ttf", "NotoSansSymbols2-Regular.ttf", "FestQuest Symbols Misc",
     "⏭⏱☐☑⚠✎✔✕✗➡🔒🖌🖼🗑🗺🛠"),
    ("fq_symbols_extra.ttf", "NotoSansSymbols-Regular.ttf", "FestQuest Symbols Extra",
     "⚔⛰⛶"),
]


# Vertical metrics of the font these are FALLBACKS FOR — Open Sans SemiBold, the engine's default
# theme font — as exact fractions of the em: its hhea ascender/descender (2189 / -600) over its
# unitsPerEm (2048). Godot CEILS the scaled value, so matching the fraction exactly is what makes
# the two agree at every font size; a rounded approximation drifts by a pixel at some sizes and not
# others, which is worse than being wrong consistently. Verified across 12 sizes by
# tools/probe_font_metrics.tscn, which fails the build if the chain moves the line box at all.
#
# THIS IS THE WHOLE REASON THIS STEP EXISTS. `Font.fallbacks` is not a free addition: TextServer
# resolves ascent and descent across the WHOLE chain, taking the maximum. Ship a fallback face with
# taller metrics — and Noto Sans Symbols' are 47% taller — and every Label in the game silently gets
# 47% taller with it. That inflates every container's minimum size, and a menu whose root column no
# longer fits the viewport overflows: content crushed toward the centre, the top bar pushed off
# screen. It looks like a broken window-scale setting and is nothing of the kind.
#
# So the subsets are re-stamped to the base font's metrics. The glyphs are untouched — vertical
# metrics describe the LINE BOX, not the outline — so this changes how a line is spaced and nothing
# about how a symbol is drawn.
BASE_ASCENT_EM = 2189.0 / 2048.0
BASE_DESCENT_EM = 600.0 / 2048.0


def _normalise_metrics(font) -> None:
    """Stamp the base font's vertical metrics onto a fallback face, in every table Godot may read."""
    upm = font["head"].unitsPerEm
    # Floor, not round: the chain takes the MAXIMUM of base and fallback, so erring low is
    # invisible while erring high is the 47%-taller-labels bug this whole step exists to prevent.
    asc = int(BASE_ASCENT_EM * upm)
    desc = int(BASE_DESCENT_EM * upm)
    font["hhea"].ascender = asc
    font["hhea"].descender = -desc
    font["hhea"].lineGap = 0
    os2 = font["OS/2"]
    os2.sTypoAscender = asc
    os2.sTypoDescender = -desc
    os2.sTypoLineGap = 0
    os2.usWinAscent = asc
    os2.usWinDescent = desc


def main() -> int:
    os.makedirs(OUT, exist_ok=True)
    total = 0
    for out_name, src_name, family, glyphs in PLAN:
        src = os.path.join(SRC, src_name)
        if not os.path.exists(src):
            print("missing source font: %s" % src, file=sys.stderr)
            return 1
        dst = os.path.join(OUT, out_name)
        cmd = [sys.executable, "-m", "fontTools.subset", src,
               "--text=%s" % glyphs,
               "--output-file=%s" % dst,
               "--name-IDs=1,2,3,4,6",
               "--drop-tables+=DSIG",
               "--no-hinting",
               "--desubroutinize",
               "--recalc-bounds"]
        subprocess.run(cmd, check=True)
        from fontTools.ttLib import TTFont
        f = TTFont(dst)
        # Rename so the shipped file is not passed off as stock Noto. OFL 1.1 permits this; Noto
        # declares no Reserved Font Name, so it is politeness rather than obligation.
        for rec in f["name"].names:
            if rec.nameID in (1, 4, 16):
                rec.string = family
            elif rec.nameID == 6:
                rec.string = family.replace(" ", "")
        _normalise_metrics(f)
        f.save(dst)
        size = os.path.getsize(dst)
        total += size
        print("%-24s %2d glyphs  %6.1f KiB  (from %s)" % (out_name, len(glyphs), size / 1024.0, src_name))
    print("total %.1f KiB" % (total / 1024.0))
    print("\nRemember: assets/fonts/OFL.txt must ship with these.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
