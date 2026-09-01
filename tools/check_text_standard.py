#!/usr/bin/env python3
"""check_text_standard.py — lint UI text against docs/TEXT_LEGIBILITY_AUDIT.md.

Scans BOTH `.gd` scripts and `.tscn` scenes. Flags, per file:
  SIZE   a literal font-size override below the floor (12px logical) on a gameplay surface.
         In `.gd` that is add_theme_font_size_override("font_size", 11); in `.tscn` it is an
         authored `theme_override_font_sizes/font_size = 11`. Both ship the same illegible text.
  SIZE?  a COMPUTED size whose worst case falls below the floor — `maxi(11, int(h * 0.03))`
         feeding a font-size override. The literal in the clamp is only the floor, so the check
         cannot know the runtime value; it is reported as a warning for a human to confirm.
  COLOR  a literal font_color that reads as a too-dark GREY on a dark panel: low-saturation
         colours below luminance 0.60 (~#999999), any colour whose brightest channel is < 0.45
         (too dark regardless of hue), or text alpha < 0.85. Saturated accent colours (danger
         reds, golds) pass on hue — saturation carries visibility that luminance alone misses.

Rules of engagement:
  * Sizes/colors resolved through UITextStandard / UIText / UIRichText are the fix, not a finding.
  * Dev-only surfaces (sandbox/, editors, debug consoles) are reported as warnings, not errors.
  * A line ending in `# text-standard: allow` is skipped (use for dark-ink-on-light-plate text,
    where the dark-panel luminance floor does not apply). A `.tscn` has no comment channel for
    that tag, so a scene value is either at the floor or routed through a role in its script.

Errors vs warnings under --strict: errors are findings the scan is CERTAIN of (a literal below
the floor, in either file type). Warnings are findings a human must judge — a dev-only surface,
or a computed size whose real value is unknown. Only errors gate.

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
# Scene-authored sizes: `theme_override_font_sizes/font_size = 11`. Same floor, same meaning as
# the .gd literal — the value ships as-is unless the node's script re-attaches a role over it.
SCENE_SIZE_RE = re.compile(r"theme_override_font_sizes/\w+\s*=\s*(\d+)")
# A computed size: max/maxi clamps the result up to a floor, so the literal is the WORST case.
# Caught in two shapes — the clamp inline in the override call, and the clamp returned from a
# `..._font_size()` helper that a call site then feeds to one.
COMPUTED_SIZE_RE = re.compile(r"\bmaxi?\(\s*(\d+)\s*,")
FUNC_RE = re.compile(r"^\s*(?:static\s+)?func\s+(\w+)")
FONT_SIZE_FUNC_RE = re.compile(r"font.*size", re.IGNORECASE)
SIZE_SINK = "add_theme_font_size_override"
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
        for path in sorted(base.rglob("*.tscn")):
            rel = path.relative_to(ROOT).as_posix()
            warn_only = any(m in rel for m in WARN_ONLY_MARKERS)
            try:
                lines = path.read_text(encoding="utf-8").splitlines()
            except UnicodeDecodeError:
                continue
            for n, line in enumerate(lines, 1):
                if ALLOW_TAG in line:
                    continue
                for m in SCENE_SIZE_RE.finditer(line):
                    px = int(m.group(1))
                    if px < MIN_SIZE:
                        msg = f"{rel}:{n}: SIZE {px}px < {MIN_SIZE}px floor: {line.strip()[:100]}"
                        (warnings if warn_only else errors).append(msg)

        for path in sorted(base.rglob("*.gd")):
            rel = path.relative_to(ROOT).as_posix()
            warn_only = any(m in rel for m in WARN_ONLY_MARKERS)
            try:
                lines = path.read_text(encoding="utf-8").splitlines()
            except UnicodeDecodeError:
                continue
            current_func = ""
            for n, line in enumerate(lines, 1):
                fm = FUNC_RE.match(line)
                if fm:
                    current_func = fm.group(1)
                if ALLOW_TAG in line:
                    continue
                for m in SIZE_RE.finditer(line):
                    px = int(m.group(1))
                    if px < MIN_SIZE:
                        msg = f"{rel}:{n}: SIZE {px}px < {MIN_SIZE}px floor: {line.strip()[:100]}"
                        (warnings if warn_only else errors).append(msg)
                # A clamped size counts when it feeds an override on this line, or when it is
                # returned from a helper whose name says it produces a font size.
                feeds_size = SIZE_SINK in line or (
                    line.lstrip().startswith("return")
                    and FONT_SIZE_FUNC_RE.search(current_func) is not None
                )
                if feeds_size:
                    for m in COMPUTED_SIZE_RE.finditer(line):
                        px = int(m.group(1))
                        if px < MIN_SIZE:
                            warnings.append(
                                f"{rel}:{n}: SIZE? computed floor {px}px < {MIN_SIZE}px "
                                f"(worst case; confirm the runtime value): {line.strip()[:100]}"
                            )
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
