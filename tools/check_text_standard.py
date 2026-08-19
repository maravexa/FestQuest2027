#!/usr/bin/env python3
"""check_text_standard.py — lint GDScript UI text against docs/TEXT_LEGIBILITY_AUDIT.md.

Flags, per file:
  SIZE   a literal font-size override below the floor (12px logical) on a gameplay surface
  COLOR  a literal font_color that reads as a too-dark GREY on a dark panel: low-saturation
         colours below luminance 0.60 (~#999999), any colour whose brightest channel is < 0.45
         (too dark regardless of hue), or text alpha < 0.85. Saturated accent colours (danger
         reds, golds) pass on hue — saturation carries visibility that luminance alone misses.

Rules of engagement:
  * Sizes/colors resolved through UITextStandard / UIText / UIRichText are the fix, not a finding.
  * Dev-only surfaces (sandbox/, editors, debug consoles) are reported as warnings, not errors.
  * A line ending in `# text-standard: allow` is skipped (use for dark-ink-on-light-plate text,
    where the dark-panel luminance floor does not apply).

Usage:
  python3 tools/check_text_standard.py            # report; exit 0
  python3 tools/check_text_standard.py --strict   # exit 1 if any non-warning finding exists
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

SCAN_DIRS = [
    "icons_tcg", "icons_td", "empire_icon", "icon_brawl", "icon_arena",
    "cyber_girl", "ff27", "festquest", "shared/ui",
]
# Dev-facing surfaces: findings downgraded to warnings.
WARN_ONLY_MARKERS = [
    "/sandbox/", "_editor.gd", "editor_", "debug_", "dev_console",
    "wave_editor", "map_tools", "cheat_console",
]

MIN_SIZE = 12
MIN_LUMINANCE = 0.60
MIN_PEAK_CHANNEL = 0.45
MAX_GREY_SATURATION = 0.25
ALLOW_TAG = "# text-standard: allow"

SIZE_RE = re.compile(
    r'add_theme_font_size_override\(\s*"(?:normal_font_size|font_size|bold_font_size)"\s*,\s*(\d+)\s*\)'
)
FONT_COLOR_RE = re.compile(
    r'add_theme_color_override\(\s*[&"\']+(?:font_color|default_color)[&"\']*\s*,\s*(Color\([^)]*\)|Color\("[^"]*"\))'
)
COLOR_RGB_RE = re.compile(r"Color\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)\s*(?:,\s*([\d.]+)\s*)?\)")
COLOR_HEX_RE = re.compile(r'Color\("#?([0-9a-fA-F]{6})"\)')


def luminance(r: float, g: float, b: float) -> float:
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def parse_color(literal: str):
    m = COLOR_RGB_RE.match(literal)
    if m:
        r, g, b = (float(m.group(i)) for i in (1, 2, 3))
        a = float(m.group(4)) if m.group(4) else 1.0
        return r, g, b, a
    m = COLOR_HEX_RE.match(literal)
    if m:
        h = m.group(1)
        return int(h[0:2], 16) / 255, int(h[2:4], 16) / 255, int(h[4:6], 16) / 255, 1.0
    return None


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--strict", action="store_true", help="exit 1 on any non-warning finding")
    args = ap.parse_args()

    errors: list[str] = []
    warnings: list[str] = []

    for d in SCAN_DIRS:
        base = ROOT / d
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*.gd")):
            rel = path.relative_to(ROOT).as_posix()
            warn_only = any(m in rel for m in WARN_ONLY_MARKERS)
            try:
                lines = path.read_text(encoding="utf-8").splitlines()
            except UnicodeDecodeError:
                continue
            for n, line in enumerate(lines, 1):
                if ALLOW_TAG in line:
                    continue
                for m in SIZE_RE.finditer(line):
                    px = int(m.group(1))
                    if px < MIN_SIZE:
                        msg = f"{rel}:{n}: SIZE {px}px < {MIN_SIZE}px floor: {line.strip()[:100]}"
                        (warnings if warn_only else errors).append(msg)
                for m in FONT_COLOR_RE.finditer(line):
                    parsed = parse_color(m.group(1))
                    if parsed is None:
                        continue
                    r, g, b, a = parsed
                    lum = luminance(r, g, b)
                    peak = max(r, g, b)
                    saturation = 0.0 if peak == 0 else (peak - min(r, g, b)) / peak
                    grey_too_dark = saturation < MAX_GREY_SATURATION and lum < MIN_LUMINANCE
                    if grey_too_dark or peak < MIN_PEAK_CHANNEL or a < 0.85:
                        msg = (
                            f"{rel}:{n}: COLOR lum {lum:.2f} sat {saturation:.2f} peak {peak:.2f} "
                            f"alpha {a:.2f} below floor: {line.strip()[:100]}"
                        )
                        (warnings if warn_only else errors).append(msg)

    for e in errors:
        print(f"ERROR   {e}")
    for w in warnings:
        print(f"WARNING {w}")
    print(f"\n{len(errors)} errors, {len(warnings)} warnings "
          f"(floors: {MIN_SIZE}px, luminance {MIN_LUMINANCE}, alpha 0.85; see docs/TEXT_LEGIBILITY_AUDIT.md)")
    return 1 if (args.strict and errors) else 0


if __name__ == "__main__":
    sys.exit(main())
