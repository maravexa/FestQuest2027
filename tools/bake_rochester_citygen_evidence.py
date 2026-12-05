#!/usr/bin/env python3
"""Generate review-only Rochester city masks from bounded, local GIS + aerial inputs.

The compiler is offline and writes only the explicitly selected output folder. See docs/games/festquest-overworld/rochester-citygen-evidence.md.
"""
import argparse
import hashlib
import json
import math
from dataclasses import dataclass
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

from bake_rochester_building_coverage import E0, N0

EPSG = 26918
LAYERS = ("pavement", "buildings", "parks", "paths", "water", "zoning", "trees")
REVIEW_COLORS = {"pavement": (46, 183, 222), "buildings": (245, 191, 113),
                 "parks": (100, 148, 57), "paths": (255, 215, 62), "water": (57, 100, 242),
                 "foliage_candidate": (117, 255, 88), "parking_candidate": (247, 73, 180),
                 "trail_centerline": (255, 124, 35), "path_surface_conflict": (246, 69, 64)}


@dataclass(frozen=True)
class Grid:
    bbox: tuple[int, int, int, int]
    m: float = 0.5

    def __post_init__(self):
        x0, y0, x1, y1 = self.bbox
        spans = ((x1 - x0) / self.m, (y1 - y0) / self.m)
        if any(not s.is_integer() or not 0 < s <= 2048 for s in map(float, spans)):
            raise ValueError("Bounds must align to the pixel grid (max 2048 per axis)")
        if x0 / self.m % 1 or y1 / self.m % 1:
            raise ValueError("Grid origin must be aligned across samples")

    @property
    def size(self):
        x0, y0, x1, y1 = self.bbox
        return round((x1 - x0) / self.m), round((y1 - y0) / self.m)

    def pixel(self, x, y):
        return (x - self.bbox[0]) / self.m, (self.bbox[3] - y) / self.m

    def empty(self):
        return np.zeros(self.size[::-1], dtype=bool)


def read_layer(path, kind, id_field="OBJECTID"):
    data = path.read_bytes()
    doc = json.loads(data)
    if doc.get("error") or doc.get("exceededTransferLimit"):
        raise ValueError(f"Error or truncated query: {path.name}")
    wkid = doc.get("spatialReference", {})
    if wkid.get("latestWkid", wkid.get("wkid")) != EPSG or doc.get("geometryType") != kind:
        raise ValueError(f"Unexpected geometry or projection: {path.name}")
    features = doc["features"]
    ids = [f["attributes"][id_field] for f in features]
    if any(not isinstance(i,int) for i in ids) or len(set(ids)) != len(ids):
        raise ValueError(f"Duplicate or invalid feature IDs: {path.name}")
    return sorted(features, key=lambda f: f["attributes"][id_field]), hashlib.sha256(data).hexdigest()


def polygon_mask(grid, rings):
    """Even/odd fill per feature; preserves median/island holes and nested islands."""
    out = grid.empty()
    x0, y0, x1, y1 = grid.bbox
    for ring in rings:
        if len(ring) < 4 or ring[0] != ring[-1] or not all(math.isfinite(n) for p in ring for n in p):
            raise ValueError("Invalid polygon ring")
        xs, ys = zip(*ring)
        if max(xs) <= x0 or min(xs) >= x1 or max(ys) <= y0 or min(ys) >= y1:
            continue
        bitmap = Image.new("1", grid.size)
        # Shared half-cell registration, not per-tile rounded control points.
        ImageDraw.Draw(bitmap).polygon(
            [tuple(map(math.floor, grid.pixel(x, y))) for x, y in ring], fill=1)
        out ^= np.asarray(bitmap)
    return out


def dilate(mask, radius_pixels):
    return np.asarray(Image.fromarray(mask.astype(np.uint8) * 255).filter(
        ImageFilter.MaxFilter(2 * radius_pixels + 1))) > 0


def encode_runs(mask):
    """With west/north anchor, scanline spans are stable and human-inspectable."""
    rows = []
    for row_no, row in enumerate(mask):
        edges = np.flatnonzero(np.diff(np.concatenate(([False], row, [False]))))
        if len(edges):
            rows.append([row_no, edges.tolist()])
    return rows


def clip_segment(a, b, box):
    """Liang-Barsky clipping in projected metres before transforming into game XZ."""
    x, y = a
    dx, dy = b[0] - x, b[1] - y
    lo, hi = 0.0, 1.0
    for slope, limit in [(-dx, x-box[0]), (dx, box[2]-x), (-dy, y-box[1]), (dy, box[3]-y)]:
        if slope < 0:
            lo = max(lo, limit/slope)
        elif slope > 0:
            hi = min(hi, limit/slope)
        elif limit < 0:
            return None
        if lo >= hi:
            return None
    return tuple((round(x+dx*t, 6), round(y+dy*t, 6)) for t in (lo, hi))


def trail_candidates(grid, source):
    rows, digest = read_layer(source, "esriGeometryPolyline", "OBJECTID_12")
    bitmap = Image.new("1", grid.size)
    draw = ImageDraw.Draw(bitmap)
    traces = []
    for row in rows:
        attrs = row["attributes"]
        if attrs.get("Status", "").casefold() != "existing":
            continue
        segments = []
        for polyline in row["geometry"]["paths"]:
            for a, b in zip(polyline, polyline[1:]):
                piece = clip_segment(a, b, grid.bbox)
                if piece is None:
                    continue
                draw.line([grid.pixel(*point) for point in piece], fill=1, width=2)
                segments.append([[round(x - E0, 3), round(N0 - y, 3)] for x, y in piece])
        if segments:
            traces.append({"source_id": attrs["OBJECTID_12"], "name": attrs.get("Trail_Name") or attrs.get("NAME"),
                           "segments_xz_m": segments, "status": "geometry_only"})
    return traces, np.asarray(bitmap), digest


def effective_road_mask(grid, file):
    """Exclude ordinary ground-level travel corridors, not all municipal asphalt."""
    raw = file.read_bytes()
    network = json.loads(raw)
    if network["epsg"] != EPSG or not isinstance(network.get("roads"), dict):
        raise ValueError("Expected effective Rochester road export")
    xmin, ymin, xmax, ymax = grid.bbox
    bitmap = Image.new("1", grid.size)
    draw = ImageDraw.Draw(bitmap)
    for rows in network["roads"].values():
        for row in rows:
            ax, az, bx, bz, za, zb, half, name = row[:8]
            if name == "Parking Lot" or abs(za) > .10 or abs(zb) > .10:
                continue
            a = E0 + ax, N0 - az
            b = E0 + bx, N0 - bz
            radius = half + 1.0
            if not (min(a[0], b[0]) - radius < xmax and max(a[0], b[0]) + radius > xmin
                    and min(a[1], b[1]) - radius < ymax and max(a[1], b[1]) + radius > ymin):
                continue
            width = max(1, math.ceil(2 * radius / grid.m))
            draw.line([grid.pixel(*a), grid.pixel(*b)], fill=1, width=width)
            for x, y in [grid.pixel(*a), grid.pixel(*b)]:
                r = width * .5
                draw.ellipse((x-r, y-r, x+r, y+r), fill=1)
    return np.asarray(bitmap), hashlib.sha256(raw).hexdigest()


def score_outline(grid, candidate, rings):
    reference = polygon_mask(grid, rings)
    positive = int(np.count_nonzero(candidate))
    truth = int(np.count_nonzero(reference))
    common = int(np.count_nonzero(candidate & reference))
    if not truth:
        raise ValueError("Independent reference does not intersect the sample")
    precision = common / positive if positive else 0.0
    recall = common / truth
    overlap = common / (truth + positive - common)
    return {"candidate_m2": positive * grid.m**2, "reference_m2": truth * grid.m**2,
            "intersection_m2": common * grid.m**2, "precision": round(precision, 4),
            "recall": round(recall, 4), "iou": round(overlap, 4),
            "gate": "outline_match_only" if overlap >= .80 and precision >= .90 else "reject_geometry"}


def parking_mask(rgb, grid, blocked, seed, search_box):
    """Conservative aerial region grow from a known lot interior, never publishes access/stalls."""
    w, h = grid.size
    left, top = grid.pixel(search_box[0], search_box[3])
    right, bottom = grid.pixel(search_box[2], search_box[1])
    if not (0 <= left < right <= w and 0 <= top < bottom <= h):
        raise ValueError("Parking search envelope outside pilot")
    x, y = (math.floor(v) for v in grid.pixel(*seed))
    if not (left <= x < right and top <= y < bottom):
        raise ValueError("Parking seed outside search envelope")
    area = grid.empty()
    area[math.ceil(top):int(bottom), math.ceil(left):int(right)] = True
    light = rgb.astype(np.int16).mean(2)
    chroma = np.ptp(rgb.astype(np.int16), axis=2)
    pavement = (chroma <= 34) & (abs(light - light[y, x]) <= 38) & (light > 65)
    plausible = np.asarray(Image.fromarray((pavement * 255).astype(np.uint8)).filter(
        ImageFilter.MedianFilter(3))) > 0
    plausible &= area & ~blocked
    if not plausible[y, x]:
        return grid.empty()
    connected = Image.fromarray(plausible.astype(np.uint8)).copy()
    ImageDraw.floodfill(connected, (x, y), 2)
    result = np.asarray(connected) == 2
    if result.sum() * grid.m**2 < 50:
        return grid.empty()
    return result


def registered_preview(file, grid, hashes, key):
    hashes[key] = hashlib.sha256(file.read_bytes()).hexdigest()
    with Image.open(file) as source:
        if source.width * grid.size[1] != source.height * grid.size[0]:
            raise ValueError(f"{key} image aspect does not match the requested map bounds")
        return source.convert("RGB").resize(grid.size, Image.Resampling.BOX)


def compile_site(src, grid, seed=None, search_box=None, roads=None, parking_reference=None):
    masks, hashes = {}, {}
    zones = {}
    zone_overlap = grid.empty()
    for name in LAYERS[:-1]:
        rows, hashes[name] = read_layer(src / f"{name}.json", "esriGeometryPolygon")
        mask = grid.empty()
        for row in rows:
            if name == "paths" and str(row["attributes"].get("Type", "")).casefold() != "path":
                raise ValueError("Only explicitly classified paths belong in the paths input")
            area = polygon_mask(grid, row["geometry"]["rings"])
            if name == "zoning" and area.any():
                cat = row["attributes"].get("ZONE_LABEL")
                if not cat:
                    raise ValueError("Unlabelled zoning polygon")
                zones[cat] = zones.get(cat, grid.empty()) | area
            mask |= area
        masks[name] = mask
    covered = grid.empty()
    for zone in sorted(zones):
        zone_overlap |= covered & zones[zone]
        covered |= zones[zone]
    block_tree = dilate(masks["pavement"] | masks["buildings"] | masks["water"] | masks["paths"], 2)
    trees, hashes["trees"] = read_layer(src / "trees.json", "esriGeometryPoint")
    trunks = []
    for row in trees:
        x, y = (row["geometry"][k] for k in ("x", "y"))
        px, py = (math.floor(v) for v in grid.pixel(x, y))
        if 0 <= px < grid.size[0] and 0 <= py < grid.size[1]:
            trunks.append({"id": row["attributes"]["OBJECTID"], "xz_m": [round(x - E0, 3), round(N0 - y, 3)],
                           "review": "surface_conflict" if block_tree[py, px] else "inventory"})
    aerial = registered_preview(src / "aerial.jpg", grid, hashes, "aerial")
    rgb = np.asarray(aerial)
    r, g, b = (rgb[..., i].astype(np.int16) for i in range(3))
    # Color clues for vegetation/ground cover, not canopy, species, or calibrated NDVI.
    green = (g > 65) & (g - r >= 12) & (g - b >= 14)
    cir_file = src / "cir.jpg"
    if cir_file.is_file():
        cir = np.asarray(registered_preview(cir_file, grid, hashes, "aerial_cir")).astype(np.int16)
        nir, red = cir[..., 0], cir[..., 1]
        green |= (nir > 65) & (nir - red > 23) & (100 * (nir - red) > 12 * (nir + red))
    masks["foliage_candidate"] = green & masks["parks"] & ~block_tree
    trails = []
    trail_file = src / "trail_lines.json"
    trail_indicator = grid.empty()
    if trail_file.is_file():
        trails, trail_indicator, hashes["trail_lines"] = trail_candidates(grid, trail_file)
        masks["trail_centerline"] = trail_indicator
    if seed:
        through, hashes["effective_roads"] = effective_road_mask(grid, roads)
        masks["parking_candidate"] = parking_mask(rgb, grid,
            through | masks["buildings"] | masks["paths"] | masks["water"] | trail_indicator, seed, search_box)
        masks["foliage_candidate"] &= ~masks["parking_candidate"]
    masks["path_surface_conflict"] = (masks["paths"] | trail_indicator) & (
        masks["pavement"] | masks["water"] | masks["buildings"])
    masks["foliage_candidate"] &= ~dilate(trail_indicator, 2)
    masks["zone_overlap"] = zone_overlap
    for cat in sorted(zones):
        masks[f"zone:{cat}"] = zones[cat] & ~zone_overlap
    report = {"format": "fq.rochester.citygen.evidence/1", "readiness": "review_only",
              "srs": EPSG, "bbox_en": grid.bbox, "pixel_metres": grid.m, "grid_size": grid.size,
              "world_origin_en": [E0, N0], "z_axis": "south", "sha256": hashes,
              "areas_m2": {key: round(mask.sum().item() * grid.m**2, 3) for key, mask in masks.items()},
              "masks": {key: encode_runs(mask) for key, mask in masks.items()},
              "inventory_trees": trunks, "trail_candidates": trails}
    if parking_reference is not None:
        source = parking_reference.read_bytes()
        ref = json.loads(source)
        if ref["epsg"] != EPSG or not seed:
            raise ValueError("Parking reference requires an EPSG:26918 traced outline and active candidate")
        hashes["parking_reference"] = hashlib.sha256(source).hexdigest()
        report["parking_reference_check"] = score_outline(grid, masks["parking_candidate"], ref["rings"])
    canvas = rgb.copy()
    for key, color in REVIEW_COLORS.items():
        if key in masks:
            canvas[masks[key]] = (rgb[masks[key]] * .53 + np.array(color) * .47).astype(np.uint8)
    rendered = Image.fromarray(canvas)
    draw = ImageDraw.Draw(rendered)
    for t in trunks:
        wx, wz = t["xz_m"]
        x, y = grid.pixel(E0 + wx, N0 - wz)
        draw.ellipse((x - 2, y - 2, x + 2, y + 2),
                     fill="#ff4b4b" if t["review"] == "surface_conflict" else "#c0ff96")
    return report, rendered


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("input", type=Path)
    p.add_argument("output", type=Path)
    p.add_argument("--bbox", nargs=4, type=int, required=True)
    p.add_argument("--parking-seed", nargs=2, type=float)
    p.add_argument("--parking-box", nargs=4, type=float)
    p.add_argument("--effective-roads", type=Path)
    p.add_argument("--parking-reference", type=Path, help="Independent EPSG:26918 traced polygon JSON")
    args = p.parse_args()
    if len({bool(args.parking_seed), bool(args.parking_box), bool(args.effective_roads)}) != 1:
        p.error("Parking requires an independently known seed, bounded search area, and effective-road export")
    report, image = compile_site(args.input, Grid(tuple(args.bbox)), args.parking_seed, args.parking_box, args.effective_roads, args.parking_reference)
    args.output.mkdir(parents=True, exist_ok=True)
    (args.output / "evidence.json").write_text(json.dumps(report, sort_keys=True, separators=(",", ":")) + "\n")
    image.save(args.output / "overlay.png")


if __name__ == "__main__":
    main()
