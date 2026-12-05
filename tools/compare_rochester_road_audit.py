#!/usr/bin/env python3
"""Contact sheets for actual matching captures, never artistic reconstructions.
python3 tools/compare_rochester_road_audit.py BEFORE_DIR AFTER_DIR output.jpg
Requires Pillow. No assets, rendering or network access.
"""
import argparse
import json
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROWS = {
    "01-sidewalk": "West Main | sidewalk and curb",
    "02-four-way": "West Main / Fitzhugh | driver-height approach",
    "03-junction-oblique": "West Main / Fitzhugh | junction footprint",
    "04-residential": "Park Avenue / Oxford | residential five-arm junction",
    "05-ramp-merge": "South Plymouth | on-ramp approach",
    "06-overpass-upper": "I-490 / S-590 | upper carriageway",
    "07-overpass-lower": "I-490 / S-590 | beneath bridge",
    "08-highway-curve": "I-490 | highway curve",
    "09-streetlight": "West Main at midnight | roadside approach",
    "10-lamp-pool": "West Main at midnight | pavement near lamp",
}

AERIAL_ROWS = {
    "aerial-custom-plan": "Plan, north up",
    "aerial-custom-oblique": "Oblique",
}
CAMERA_FIELDS = ("x", "z", "eye_y", "look_x", "look_y", "look_z", "ortho_size_m")
SETTINGS_FIELDS = ("renderer", "method", "rochester_rendering", "terrain_density", "shadow_quality", "msaa_3d")


def assert_matched_aerial(before, after):
    a, b = [json.loads((path / "result.json").read_text()) for path in (before, after)]
    for key in SETTINGS_FIELDS:
        if a[key] != b[key]:
            raise ValueError(f"Aerial settings not matched: {key} ({a[key]} != {b[key]})")
    ca, cb = [{row["anchor"]: row for row in result["fixed_cameras"]} for result in (a, b)]
    for name in AERIAL_ROWS:
        for key in ("projection", "resolution"):
            if ca[name][key] != cb[name][key]:
                raise ValueError(f"Aerial presentation not matched: {name}/{key}")
        for key in CAMERA_FIELDS:
            if not math.isclose(ca[name][key], cb[name][key], rel_tol=0.0, abs_tol=0.01):
                raise ValueError(f"Aerial pose not matched: {name}/{key} ({ca[name][key]} != {cb[name][key]})")


def font(size):
    try:
        return ImageFont.truetype("DejaVuSans.ttf", size)
    except OSError:
        return ImageFont.load_default()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("before", type=Path)
    parser.add_argument("after", type=Path)
    parser.add_argument("out", type=Path)
    which = parser.add_mutually_exclusive_group()
    which.add_argument("--views", nargs="+", choices=ROWS)
    which.add_argument("--aerial-title", help="compare plan and oblique from the same custom aerial point")
    args = parser.parse_args()
    if args.aerial_title:
        assert_matched_aerial(args.before, args.after)
        rows = {key: f"{args.aerial_title} | {view}" for key, view in AERIAL_ROWS.items()}
    else:
        rows = {key: ROWS[key] for key in (args.views or ROWS)}
    cols, width, photo_h = 2, 720, 405
    top, title_h = 57, 34
    result = Image.new("RGB", (cols * width, top + len(rows) * (photo_h + title_h)), "#101319")
    d = ImageDraw.Draw(result)
    for i, text in enumerate(("BEFORE  /  ORIGINAL", "AFTER  /  CURRENT")):
        d.text((i * width + 12, 15), text, font=font(25), fill="#ecf4ff")
    for r, key in enumerate(rows):
        y = top + r * (title_h + photo_h)
        d.text((12, y + 3), rows[key], font=font(22), fill="#70d9df")
        for col, base in enumerate((args.before, args.after)):
            with Image.open(base / f"{key}.png") as frame:
                if frame.width * 9 != frame.height * 16:
                    raise ValueError(f"Unexpected image aspect ratio at {base}/{key}")
                result.paste(frame.convert("RGB").resize((width, photo_h), Image.Resampling.LANCZOS), (col * width, y + title_h))
    result.save(args.out, quality=92, optimize=True)


if __name__ == "__main__":
    main()
