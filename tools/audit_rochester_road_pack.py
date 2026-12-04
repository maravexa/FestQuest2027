#!/usr/bin/env python3
"""Inspect the offline Rochester centerline graph; never pulls GIS or runs Godot.

This is a source-risk inventory, not a road geometry pass or a GIS authority.
NYS z-level is a topology key, not elevation. A proper crossing with equal
interpolated z-levels is a review candidate, not permission to connect lanes.
"""
from __future__ import annotations

import argparse
from collections import Counter, defaultdict
from dataclasses import dataclass
import gzip
import hashlib
import json
import math
from pathlib import Path

Point = tuple[float, float]
Tile = tuple[int, int]
BIN_M = 96.0
MAX_UNCOMPRESSED = 15 * 1024 * 1024


@dataclass(frozen=True)
class Segment:
    a: Point
    b: Point
    za: float
    zb: float
    width: float
    name: str
    direction: str
    source: str
    tile: Tile

    @property
    def length(self) -> float:
        return math.dist(self.a, self.b)


def cross(a: Point, b: Point) -> float:
    return a[0] * b[1] - a[1] * b[0]


def sub(a: Point, b: Point) -> Point:
    return a[0] - b[0], a[1] - b[1]


def proper_crossing(a: Segment, b: Segment) -> tuple[float, float] | None:
    """Open/open intersection only; endpoint/junctions are audited separately."""
    av, bv = sub(a.b, a.a), sub(b.b, b.a)
    denom = cross(av, bv)
    if abs(denom) < 1e-8:
        return None
    delta = sub(b.a, a.a)
    t, u = cross(delta, bv) / denom, cross(delta, av) / denom
    return (t, u) if 1e-5 < t < 1 - 1e-5 and 1e-5 < u < 1 - 1e-5 else None


def bins(s: Segment):
    x0, x1 = sorted((s.a[0], s.b[0]))
    y0, y1 = sorted((s.a[1], s.b[1]))
    for x in range(math.floor(x0 / BIN_M), math.floor(x1 / BIN_M) + 1):
        for y in range(math.floor(y0 / BIN_M), math.floor(y1 / BIN_M) + 1):
            yield x, y


def decode(raw: dict) -> list[Segment]:
    if raw["format"] != 1 or raw["epsg"] != 26918:
        raise ValueError("Not a Rochester format-1 UTM 18N road pack")
    segments = []
    for key, rows in sorted(raw["roads"].items()):
        tx, ty = map(int, key.split(","))
        for ax, ay, bx, by, za, zb, width, route, direction, source in rows:
            if not (all(map(math.isfinite, (ax, ay, bx, by, za, zb, width))) and width > 0):
                raise ValueError(f"Non-finite coordinate or invalid half width in {key}")
            segments.append(Segment((ax, ay), (bx, by), za, zb, width,
                                    route, direction, str(source), (tx, ty)))
    return segments


def audit(raw: dict) -> dict:
    ss = decode(raw)
    grid: dict[tuple[int, int], list[int]] = defaultdict(list)
    endpoint: dict[tuple[Point, float], list[Segment]] = defaultdict(list)
    grades: dict[Point, set[float]] = defaultdict(set)
    crossed: Counter[str] = Counter()
    examples: dict[str, list[dict]] = defaultdict(list)
    for i, seg in enumerate(ss):
        for point, height in ((seg.a, seg.za), (seg.b, seg.zb)):
            endpoint[point, height].append(seg)
            grades[point].add(height)
        cells = list(bins(seg))
        candidates = {j for cell in cells for j in grid[cell]}
        for j in sorted(candidates):
            peer = ss[j]
            if peer.source == seg.source:
                continue
            hit = proper_crossing(seg, peer)
            if hit is None:
                continue
            t, u = hit
            g1 = seg.za + (seg.zb - seg.za) * t
            g2 = peer.za + (peer.zb - peer.za) * u
            # Fractional values are grade transitions. Equality is only a
            # candidate for manual review, not measured equality of decks.
            label = "same_grade_review" if abs(g1 - g2) < 0.05 else "differing_grade_do_not_join"
            crossed[label] += 1
            if len(examples[label]) < 10:
                examples[label].append({
                    "xz": [round(seg.a[k] + (seg.b[k] - seg.a[k]) * t, 2) for k in range(2)],
                    "labels": [seg.name, peer.name],
                    "source_ids": [seg.source, peer.source],
                    "grade_tags": [round(g1, 3), round(g2, 3)],
                })
        for cell in cells:
            grid[cell].append(i)
    seam = sum(len({s.tile for s in legs}) > 1 for legs in endpoint.values())
    coincident = sum(len(x) > 1 for x in grades.values())
    deg = Counter(len(legs) for legs in endpoint.values())
    multi = [legs for legs in endpoint.values() if len(legs) >= 3]
    return {
        "source_ids": len({s.source for s in ss}),
        "rows": len(ss),
        "tiles_with_roads": len(raw["roads"]),
        "distance_km_counting_carriageways": round(sum(s.length for s in ss) / 1000, 3),
        "half_width_m_counts": dict(sorted(Counter(s.width for s in ss).items())),
        "direction_counts": dict(sorted(Counter(s.direction or "unspecified" for s in ss).items())),
        "source_legs_under_6m": sum(s.length < 6 for s in ss),
        "source_legs_under_12m": sum(s.length < 12 for s in ss),
        "same_grade_endpoint_degree": dict(sorted(deg.items())),
        "junctionlike_endpoints_with_leg_under_8m": sum(any(s.length < 8 for s in ls) for ls in multi),
        "grade_keyed_endpoint_seams_across_tiles": seam,
        "same_xy_multiple_grades": coincident,
        "interior_crossings_between_different_source_ids": dict(sorted(crossed.items())),
        "interior_crossing_examples": examples,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pack", nargs="?", type=Path, default=Path(__file__).resolve().parents[1]
                        / "ff27/data/rochester/rochester.gis.gz")
    args = parser.parse_args()
    with gzip.open(args.pack, "rb") as stream:
        raw = stream.read(MAX_UNCOMPRESSED + 1)
    if len(raw) > MAX_UNCOMPRESSED:
        raise ValueError("Rochester pack exceeds the runtime decode ceiling")
    report = audit(json.loads(raw))
    report["content_sha256"] = hashlib.sha256(raw).hexdigest()
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
