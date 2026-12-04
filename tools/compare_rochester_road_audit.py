#!/usr/bin/env python3
"""Contact sheets for actual matching captures, never artistic reconstructions.
python3 tools/compare_rochester_road_audit.py BEFORE_DIR AFTER_DIR output.jpg
Requires Pillow. No assets, rendering or network access.
"""
import argparse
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
    parser.add_argument("--views", nargs="+", choices=ROWS, default=list(ROWS))
    args = parser.parse_args()
    cols, width, photo_h = 2, 720, 405
    top, title_h = 57, 34
    result = Image.new("RGB", (cols * width, top + len(args.views) * (photo_h + title_h)), "#101319")
    d = ImageDraw.Draw(result)
    for i, text in enumerate(("BEFORE  /  ORIGINAL", "AFTER  /  CURRENT")):
        d.text((i * width + 12, 15), text, font=font(25), fill="#ecf4ff")
    for r, key in enumerate(args.views):
        y = top + r * (title_h + photo_h)
        d.text((12, y + 3), ROWS[key], font=font(22), fill="#70d9df")
        for col, base in enumerate((args.before, args.after)):
            with Image.open(base / f"{key}.png") as frame:
                if frame.width * 9 != frame.height * 16:
                    raise ValueError(f"Unexpected image aspect ratio at {base}/{key}")
                result.paste(frame.convert("RGB").resize((width, photo_h), Image.Resampling.LANCZOS), (col * width, y + title_h))
    result.save(args.out, quality=92, optimize=True)


if __name__ == "__main__":
    main()
