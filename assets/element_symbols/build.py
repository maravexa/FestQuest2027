#!/usr/bin/env python3
"""Rebuild monochrome PNGs and normalized SVGs from the pinned CC0 vector sources.

Requires Python, PyGObject/librsvg, rsvg-convert and Pillow. No network access is used.
"""
from __future__ import annotations

import hashlib
import io
import json
from pathlib import Path
import subprocess
import xml.etree.ElementTree as ET

import gi
from PIL import Image, ImageDraw

gi.require_version("Rsvg", "2.0")
from gi.repository import Rsvg

ROOT = Path(__file__).resolve().parent
SVG = "http://www.w3.org/2000/svg"
ET.register_namespace("", SVG)


def local(path: str) -> Path:
    return ROOT / path.removeprefix("res://assets/element_symbols/")


def normalize(entry: dict, side: int, padding: int) -> bytes:
    raw = local(entry["source"]).read_bytes()
    assert hashlib.sha256(raw).hexdigest() == entry["source_sha256"]
    source = ET.fromstring(raw)
    if entry.get("remove_background_rect"):
        for child in list(source):
            if child.tag == f"{{{SVG}}}rect":
                source.remove(child)
    for element in source.iter():
        for prop in ("fill", "stroke"):
            if element.get(prop) not in (None, "none"):
                element.set(prop, "#000000")
        styles = []
        for style in element.get("style", "").split(";"):
            if not style.strip():
                continue
            key, value = style.split(":", 1)
            if key.strip() in ("fill", "stroke") and value.strip() != "none":
                value = "#000000"
            styles.append(key + ":" + value)
        if styles:
            element.set("style", ";".join(styles))
    # Measure at 1:1 source units. Kenney paths are centered around the origin and do not
    # declare a viewBox; measuring the layer (not the element) preserves their negative origin.
    view_box = [float(value) for value in source.get("viewBox", "0 0 64 64").split()]
    source.set("width", str(view_box[2]))
    source.set("height", str(view_box[3]))
    viewport = Rsvg.Rectangle()
    viewport.x, viewport.y = 0, 0
    viewport.width, viewport.height = view_box[2:]
    handle = Rsvg.Handle.new_from_data(ET.tostring(source))
    valid, ink, logical = handle.get_geometry_for_layer(None, viewport)
    assert valid and ink.width > 0 and ink.height > 0
    left, top = min(ink.x, logical.x), min(ink.y, logical.y)
    right, bottom = max(ink.x + ink.width, logical.x + logical.width), max(ink.y + ink.height, logical.y + logical.height)
    factor = (side - 2 * padding) / max(right - left, bottom - top)
    center_x, center_y = (left + right) / 2, (top + bottom) / 2
    result = ET.Element(f"{{{SVG}}}svg", {
        "width": str(side), "height": str(side), "viewBox": f"0 0 {side} {side}",
        "fill": "#000000",
    })
    transform = f"translate({side / 2:g} {side / 2:g}) rotate({entry.get('rotate_degrees', 0)}) scale({factor:.9f}) translate({-center_x:.9f} {-center_y:.9f})"
    group = ET.SubElement(result, f"{{{SVG}}}g", {"transform": transform})
    for attribute in ("fill", "stroke", "stroke-width", "fill-rule", "clip-rule", "style"):
        if attribute in source.attrib:
            group.set(attribute, source.attrib[attribute])
    for child in source:
        if child.tag not in (f"{{{SVG}}}title", f"{{{SVG}}}desc"):
            group.append(child)
    return ET.tostring(result, encoding="utf-8") + b"\n"


def main() -> None:
    path = ROOT / "manifest.json"
    manifest = json.loads(path.read_text())
    side, padding = manifest["size_px"], manifest["padding_px"]
    names = sorted(manifest["symbols"])
    sheet = Image.new("RGB", (720, ((len(names) + 5) // 6) * 126), "#dddddd")
    draw = ImageDraw.Draw(sheet)
    for index, name in enumerate(names):
        entry = manifest["symbols"][name]
        vector = normalize(entry, side, padding)
        target = local(entry["svg"])
        target.parent.mkdir(exist_ok=True)
        target.write_bytes(vector)
        entry["svg_sha256"] = hashlib.sha256(vector).hexdigest()
        raster = Image.open(io.BytesIO(subprocess.check_output(["rsvg-convert", str(target)]))).convert("RGBA")
        alpha = raster.getchannel("A")
        assert alpha.getextrema() == (0, 255), name
        bounds = alpha.getbbox()
        assert bounds and all(value >= padding - 1 for value in bounds[:2]), (name, bounds)
        assert all(value <= side - padding + 1 for value in bounds[2:]), (name, bounds)
        for variant, rgb in (("black", (0, 0, 0)), ("white", (255, 255, 255))):
            output = Image.new("RGBA", raster.size, (*rgb, 0))
            output.putalpha(alpha)
            target = local(entry[variant])
            target.parent.mkdir(exist_ok=True)
            output.save(target)
            entry[variant + "_sha256"] = hashlib.sha256(target.read_bytes()).hexdigest()
            if variant == "black":
                thumbnail = output.resize((96, 96), Image.Resampling.LANCZOS)
                x, y = (index % 6) * 120 + 12, (index // 6) * 126
                sheet.paste(thumbnail, (x, y), thumbnail)
                draw.text((x, y + 100), name, fill="black")
        assert Image.open(local(entry["black"])).getchannel("A").tobytes() == Image.open(local(entry["white"])).getchannel("A").tobytes()
    assert len(manifest["mappings"]["openetg"]) == 13
    assert len(manifest["mappings"]["icons_tcg"]) == 11
    assert all(name in manifest["symbols"] for values in manifest["mappings"].values() for name in values)
    path.write_text(json.dumps(manifest, indent=2) + "\n")
    sheet.save("/tmp/element-symbols-contact.png")
    print(f"ELEMENT SYMBOLS PASS: {len(names)} CC0 vectors; {len(names) * 2} monochrome RGBA PNGs; complete mappings, hashes, alpha and padding")


if __name__ == "__main__":
    main()
