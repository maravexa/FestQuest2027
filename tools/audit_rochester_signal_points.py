#!/usr/bin/env python3
"""Join the County's signal roster to its geographic point inventory.

This is a read-only triage pass, not an asset baker or permission generator.
Extract the municipal roster locally with pdftotext -layout, and request EPSG
26918 coordinates from the County layer. Only IDs, names and coordinates are
needed. Draft reports are not bundled with the game.
"""
import argparse
from collections import Counter, defaultdict
import gzip
import json
import math
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
POINT_SOURCE = "https://maps.monroecounty.gov/server/rest/services/Hosted/DOT_Traffic_Signal_Assets_2026_view/FeatureServer/4"
ROSTER_ROW = re.compile(r"\s*(\d+)\s+(.+?)\s+City of Rochester\s+3-Color Signal\s*")
MAX_RADIUS = 24.0
AMBIGUOUS_DELTA = 5.0
CELL = 48.0


def load_nodes(pack):
    nodes = defaultdict(set)
    for rows in pack["roads"].values():
        for row in rows:
            if row[4] or row[5] or not row[9] or not row[7] or row[7].startswith(("Unnamed", "Driveway", "Parking", "Walkway")):
                continue
            a, b = tuple(row[:2]), tuple(row[2:4])
            if math.dist(a, b) < 0.20:
                continue
            nodes[a].add((str(row[9]), row[7], b))
            nodes[b].add((str(row[9]), row[7], a))
    index = defaultdict(list)
    for at, approaches in nodes.items():
        names = sorted({name for _, name, _ in approaches})
        if len(approaches) >= 3 and len(names) >= 2:
            index[cell(at)].append((at, len(approaches), names))
    return index


def cell(at):
    return tuple(math.floor(p / CELL) for p in at)


def classify(point, index):
    cx, cz = cell(point)
    close = []
    for x in range(cx - 1, cx + 2):
        for z in range(cz - 1, cz + 2):
            for at, arms, names in index.get((x, z), ()):
                distance = math.dist(point, at)
                if distance <= MAX_RADIUS:
                    close.append((distance, at, arms, names))
    close.sort()
    if not close:
        return "no_ground_node_nearby", []
    if len(close) > 1 and close[1][0] - close[0][0] < AMBIGUOUS_DELTA:
        state = "ambiguous_nearby_nodes"
    elif close[0][2] > 4 or len(close[0][3]) > 2:
        state = "complex_junction_review"
    else:
        state = "simple_geometry_candidate"
    return state, [{"distance_m": round(d, 2), "point": at, "arms": n, "roads": names}
                   for d, at, n, names in close]


def build_report(roster, payload, world):
    if payload.get("exceededTransferLimit") or payload.get("error"):
        raise ValueError("Incomplete County point response; requery with pagination.")
    sr = payload.get("spatialReference", {})
    if sr.get("latestWkid", sr.get("wkid")) != 26918 or world.get("epsg") != 26918:
        raise ValueError("Both point data and road pack must be NAD83 / UTM 18N.")
    official = {}
    for line in roster.splitlines():
        match = ROSTER_ROW.fullmatch(line)
        if match:
            key = int(match[1])
            if key in official:
                raise ValueError(f"Duplicate municipal roster ID {key}.")
            official[key] = match[2].strip()
    if not official:
        raise ValueError("No City of Rochester three-color records parsed.")
    points = defaultdict(list)
    for point in payload["features"]:
        id_ = point["attributes"].get("signal_int")
        geom = point.get("geometry")
        if id_ is not None and geom and geom.get("x") is not None and geom.get("y") is not None:
            points[int(id_)].append((round(geom["x"] - 287550, 3), round(4781100 - geom["y"], 3)))
    index = load_nodes(world)
    compiled = world.get("junction_geometry_joined")
    # The base source pack has no compiled surface evidence. Preserve unknown
    # rather than labeling it as a missing patch when only source is available.
    fitted = None if compiled is None else {
        tuple(round(i * 100) for i in xy) for xy in compiled
    }
    coverage = Counter()
    simple_with_patch = 0
    records = {}
    for id_, name in sorted(official.items()):
        locations = points[id_]
        if len(locations) == 1:
            category, nodes = classify(locations[0], index)
        else:
            category = "duplicate_source_points" if locations else "no_source_point"
            nodes = []
        coverage[category] += 1
        for node in nodes:
            key = tuple(round(i * 100) for i in node["point"])
            node["compiled_patch"] = None if fitted is None else key in fitted
        if category == "simple_geometry_candidate" and nodes[0]["compiled_patch"] is True:
            simple_with_patch += 1
        records[str(id_)] = {"name": name, "county_points": sorted(locations), "triage": category, "graph_nodes": nodes}
    return {"note": "Locations and road graph triage only; no verified runtime geometry or real-world phase plan implied.",
            "point_source": POINT_SOURCE,
            "city_three_color": len(official),
            "simple_candidates_with_compiled_patch": None if fitted is None else simple_with_patch,
            "coverage": dict(coverage), "records": records}


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("roster", type=Path)
    ap.add_argument("points", type=Path)
    ap.add_argument("--pack", type=Path, default=ROOT / "ff27/data/rochester/rochester.gis.gz")
    ap.add_argument("--output", type=Path, required=True)
    args = ap.parse_args()
    packed = args.pack.read_bytes()
    if packed.startswith(b"\x1f\x8b"):
        packed = gzip.decompress(packed)
    report = build_report(args.roster.read_text(), json.loads(args.points.read_text()), json.loads(packed))
    args.output.write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps({key: report[key] for key in
                      ("city_three_color", "coverage", "simple_candidates_with_compiled_patch")}, sort_keys=True))


if __name__ == "__main__":
    main()
