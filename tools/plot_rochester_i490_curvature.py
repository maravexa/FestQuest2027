#!/usr/bin/env python3
"""Overlay native Gates pavement strip edges on the official registered ortho.

No network; pass the exact 300x180m export listed in the audit notes. The
source photo is referenced for QA only and is not a shipped game asset.
"""
import argparse
import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("ortho", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()

    roads = json.loads(args.report.read_text())["gates"]
    base = Image.open(args.ortho).convert("RGBA")
    if base.width * 3 != base.height * 5:
        raise ValueError("expected a 5:3 export of X -4920..-4620 / Z -780..-600")
    overlay = Image.new("RGBA", base.size)
    draw = ImageDraw.Draw(overlay)
    font = ImageFont.load_default(size=18)

    def xy(p):
        return ((p[0] + 4920) * base.width / 300, (p[1] + 780) * base.height / 180)

    eb = (40, 225, 255)
    wb = (255, 170, 32)
    for road in roads:
        color = eb if road["id"] in {"800071254", "437630462"} else wb
        for strip in road["strips"]:
            a, b = strip["a"], strip["b"]
            draw.polygon([xy(a["l"]), xy(b["l"]), xy(b["r"]), xy(a["r"])], fill=(*color, 45))
        draw.line([xy(road["from"]), xy(road["to"])], fill=(246, 246, 246, 160), width=1)
        for strip in road["strips"]:
            a, b = strip["a"], strip["b"]
            for side in ("l", "r"):
                draw.line([xy(a[side]), xy(b[side])], fill=(*color, 255), width=4)
            draw.line([xy(a["c"]), xy(b["c"])], fill=(*color, 200), width=2)
    for direction, source_id, at, dy, color in [
        ("WB", "437630237", [-4763.75, -696.70], -115, wb),
        ("WB", "437630237", [-4759.03, -696.47], -78, wb),
        ("EB", "800071254", [-4785.75, -654.33], 110, eb),
        ("EB", "800071254", [-4781.15, -654.91], 145, eb),
    ]:
        frames = (s[k] for r in roads if r["id"] == source_id for s in r["strips"] for k in ("a", "b"))
        frame = min(frames, key=lambda f: (f["c"][0] - at[0])**2 + (f["c"][1] - at[1])**2)
        label = f"{direction} pavement at station: {frame['w']:.2f} m"
        x, y = xy(frame["c"])
        draw.line([(x, y), (x, y + dy)], fill=(*color, 255), width=2)
        draw.ellipse((x - 4, y - 4, x + 4, y + 4), fill=(*color, 255))
        draw.text((x + 5, y + dy), label, fill=(*color, 255), font=font,
                  stroke_fill=(0, 0, 0, 255), stroke_width=2)
    title = "I-490 Gates | game strip edges over registered NYS spring 2023 orthophoto"
    subtitle = "Amber WB   /   Cyan EB   /   White source centerline   /   Junction patch not overlaid"
    draw.rectangle((0, 0, base.width, 66), fill=(8, 14, 23, 235))
    draw.text((20, 7), title, fill="white", font=ImageFont.load_default(size=23))
    draw.text((20, 36), subtitle, fill="#c8d7e3", font=font)
    Image.alpha_composite(base, overlay).convert("RGB").save(args.output)


if __name__ == "__main__":
    main()
