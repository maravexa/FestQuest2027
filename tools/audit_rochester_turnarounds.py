#!/usr/bin/env python3
"""Screen named one-leg streets for measured pavement bulbs; never install geometry.

Inputs are complete ArcGIS polygon query responses from City basemap layers
73/74, requested with outSR=26918. Keep source polygons in private scratch.
Candidates need visual confirmation and the production topology/mesh test.
"""

import argparse
from collections import defaultdict
import gzip
import hashlib
import json
import math
from pathlib import Path

from bake_rochester_municipal_network import DATA, E0, N0
from bake_rochester_regional_roads import OUT, load_parents

BUCKET_M = 24


def shift(p, unit, distance):
    return p[0] + unit[0] * distance, p[1] + unit[1] * distance


def delta(a, b):
    return a[0] - b[0], a[1] - b[1]


def cross(a, b):
    return a[0] * b[1] - a[1] * b[0]


def buckets(a, b):
    for x in range(math.floor(min(a[0], b[0]) / BUCKET_M), math.floor(max(a[0], b[0]) / BUCKET_M) + 1):
        for z in range(math.floor(min(a[1], b[1]) / BUCKET_M), math.floor(max(a[1], b[1]) / BUCKET_M) + 1):
            yield x, z


def source_edges(inputs):
    index = defaultdict(set)
    provenance = []
    for path in inputs:
        raw = path.read_bytes()
        payload = json.loads(raw)
        if (payload.get("exceededTransferLimit") or payload.get("geometryType") != "esriGeometryPolygon"
                or payload.get("spatialReference", {}).get("wkid") != 26918 or not payload.get("features")):
            raise ValueError(f"{path}: expected a complete, nonempty NAD83 / UTM 18N polygon response")
        provenance.append({
            "name": path.name, "features": len(payload["features"]),
            "sha256": hashlib.sha256(raw).hexdigest(),
        })
        for feature in payload["features"]:
            for ring in feature["geometry"]["rings"]:
                points = [(p[0] - E0, N0 - p[1]) for p in ring]
                if not points or points[0] != points[-1]:
                    raise ValueError(f"{path}: invalid or open polygon ring")
                if len(set(points)) < 3:
                    continue  # Coincident/zero-area ArcGIS projection sliver.
                for a, b in zip(points, points[1:]):
                    if a != b:
                        for key in buckets(a, b):
                            index[key].add((a, b))
    return index, provenance


def enclosing_edge_distances(p, v, index, search=26):
    overlaps = set().union(*(index.get(key, ()) for key in buckets(shift(p, v, -search), shift(p, v, search))))
    distances = []
    for a, b in overlaps:
        edge = delta(b, a)
        det = cross(v, edge)
        if abs(det) < 1e-8:
            continue
        relative = delta(a, p)
        t, u = cross(relative, edge) / det, cross(relative, v) / det
        if -0.0000001 <= u < 0.9999999 and abs(t) <= search:
            distances.append(t)
    # Use first crossings on either side, not the edges of parallel roads.
    left = min((-d for d in distances if d < 0), default=None)
    right = min((d for d in distances if d > 0), default=None)
    return (left, right) if left is not None and right is not None else None


def candidate(end, far, row, index):
    length = math.dist(end[:2], far[:2])
    if (length < 0.5 or max(abs(end[2]), abs(far[2])) > .01 or not 3.8 <= row[6] <= 5.2 or row[8]
            or row[7] in ("", "Ramp", "Unnamed road") or row[7].startswith(("I-", "S-", "U-"))):
        return None
    d = tuple((a - b) / length for a, b in zip(end[:2], far[:2]))
    side = -d[1], d[0]
    widths = {s: enclosing_edge_distances(shift(end, d, s), side, index) for s in range(-21, 17)}
    bases = sorted(sum(widths[s]) for s in range(-21, -13) if widths[s] and all(2 < e < 9 for e in widths[s]))
    if len(bases) < 5:
        return None
    stem = bases[len(bases) // 2]
    valid = [(sum(edges), s, edges) for s, edges in widths.items()
             if -11 <= s <= 8 and edges and all(2.8 < e < 17 for e in edges)]
    if not valid:
        return None
    widest, station, (lo, hi) = max(valid)
    if widest < max(stem * 1.42, stem + 3.9, 13) or min(lo, hi) < stem * .58:
        return None
    center = shift(shift(end, d, station), side, (hi - lo) / 2)
    length_edges = enclosing_edge_distances(center, d, index)
    if not length_edges or not max(3.0, widest * .30) < length_edges[1] < 19:
        return None
    front = station + length_edges[1]
    beyond = widths.get(math.floor(front + 2))
    if not 1 < front <= 19 or (beyond and min(beyond) < 19 and max(beyond) < 22):
        return None
    if sum(abs(s - station) <= 3 and width > max(stem * 1.3, stem + 3)
           for width, s, _ in valid) < 4:
        return None
    return {"id": row[9], "street": row[7], "terminal_xz_m": end[:2], "approach_xz_m": far[:2],
            "stem_width_m": round(stem, 2), "bulb_width_m": round(widest, 2),
            "center_xz_m": [round(x, 2) for x in center], "rim_left_m": round(hi, 2),
            "rim_right_m": round(lo, 2), "front_depth_m": round(length_edges[1], 2)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("polygons", type=Path, nargs="+")
    parser.add_argument("--output", type=Path, required=True, help="scratch JSON report")
    args = parser.parse_args()
    index, sources = source_edges(args.polygons)
    roads, _, hashes = load_parents()
    with gzip.open(DATA / OUT, "rt") as f:
        regional = json.load(f)
    rows = [row for group in (*roads.values(), *regional["roads"].values()) for row in group]
    termini = defaultdict(dict)
    for row in rows:
        for i, j in ((0, 2), (2, 0)):
            end = (*row[i:i+2], row[4+i//2])
            far = (*row[j:j+2], row[4+j//2])
            if math.dist(end[:2], far[:2]) > .06:
                termini[end][far] = row
    matches = []
    for end, legs in sorted(termini.items()):
        if len(legs) != 1:
            continue
        far, row = next(iter(legs.items()))
        found = candidate(end, far, row, index)
        if found:
            matches.append(found)
    hashes[OUT] = hashlib.sha256((DATA / OUT).read_bytes()).hexdigest()
    report = {"policy": "candidate screen only; inspect ortho and verify runtime topology", "crs": 26918,
              "source_polygons": sources, "road_pack_sha256": hashes, "road_rows": len(rows), "matches": matches}
    args.output.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    print(f"{len(rows):,} road rows screened; {len(matches)} named candidates")
    for match in matches:
        print(match["id"], match["street"], match["stem_width_m"], match["bulb_width_m"])


if __name__ == "__main__":
    main()
