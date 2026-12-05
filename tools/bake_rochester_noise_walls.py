#!/usr/bin/env python3
"""Build tile-ready sound-wall station lines from an official projected NYSDOT snapshot.

Use --source for a previously saved ArcGIS JSON response, or --fetch to refresh
the two confirmed source records. The source does not include wall height or material.
"""
import argparse
from collections import defaultdict
import hashlib
import json
import math
from pathlib import Path
import urllib.request

URL = ("https://gis.dot.ny.gov/hostingny/rest/services/Asset/NoiseBarriers/MapServer/0/query"
       "?objectIds=476,484&outFields=*&outSR=26918&returnGeometry=true&f=pjson")
OUT = Path(__file__).resolve().parents[1] / "ff27/data/rochester/rochester-i490-noise-walls.json"
ORIGIN = (287550, 4781100)
# Exact split on the matched WB I-490 corridors; line directions are inward.
BOUNDS = (((3410.22, 1119.33), (-82.22, 7.31)), ((986.25, 788.80), (37.75, 71.32)))
REGISTRY = {476: "490I43E14", 484: "490I43W14A"}
TILE, STATION_STEP = 256, 4.0


def sub(a, b):
    return a[0] - b[0], a[1] - b[1]


def dot(a, b):
    return a[0] * b[0] + a[1] * b[1]


def lerp(a, b, t):
    return a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t


def clip(a, b):
    tmin, tmax = 0.0, 1.0
    for origin, axis in BOUNDS:
        start, end = dot(sub(a, origin), axis), dot(sub(b, origin), axis)
        if max(start, end) < 0:
            return None
        if start < 0:
            tmin = max(tmin, -start / (end - start))
        if end < 0:
            tmax = min(tmax, -start / (end - start))
    if tmax - tmin <= 1e-7:
        return None
    return lerp(a, b, tmin), lerp(a, b, tmax)


def chains(points):
    result = []
    for a, b in zip(points, points[1:]):
        piece = clip(a, b)
        if piece:
            if result and math.dist(result[-1][-1], piece[0]) < 0.001:
                result[-1].append(piece[1])
            else:
                result.append(list(piece))
    return result


def sample_run(points):
    frames = []
    station = 0.0
    for a, b in zip(points, points[1:]):
        d = sub(b, a)
        length = math.hypot(*d)
        if length < 0.001:
            continue
        sections = math.ceil(length / STATION_STEP)
        cuts = {j / sections for j in range(sections + 1)}
        for ax in range(2):
            if abs(d[ax]) > 1e-8:
                low, high = sorted((a[ax], b[ax]))
                for edge in range(math.floor(low / TILE) + 1, math.ceil(high / TILE)):
                    cuts.add((edge * TILE - a[ax]) / d[ax])
        for t in sorted(cuts):
            p = lerp(a, b, t)
            if frames and math.dist(frames[-1][:2], p) < 0.001:
                continue
            frames.append([*p, station + length * t])
        station += length
    for i, (x, z, s) in enumerate(frames):
        p = (x, z)
        q0 = frames[max(0, i - 1)][:2]
        q1 = frames[min(len(frames) - 1, i + 1)][:2]
        edges = [v for v in (sub(p, q0), sub(q1, p)) if math.hypot(*v) > 0.001]
        normals = [(-dz / math.hypot(dx, dz), dx / math.hypot(dx, dz)) for dx, dz in edges]
        n = (sum(v[0] for v in normals), sum(v[1] for v in normals))
        nm = math.hypot(*n)
        normal = (n[0] / nm, n[1] / nm)
        miter = min(1.6, 1.0 / max(0.001, dot(normal, normals[0])))
        frames[i] = [round(v, 4) for v in (x, z, s, normal[0] * miter, normal[1] * miter)]
    return frames, station


def build(obj):
    if obj.get("exceededTransferLimit") or obj.get("spatialReference", {}).get("wkid") != 26918:
        raise ValueError("Incomplete or nonprojected source")
    if obj.get("geometryType") != "esriGeometryPolyline":
        raise ValueError("Unexpected source class")
    items = sorted(obj["features"], key=lambda x: x["attributes"]["OBJECTID_1"])
    if {x["attributes"]["OBJECTID_1"]: x["attributes"]["BARRIERID"] for x in items} != REGISTRY:
        raise ValueError("Source identities changed")
    tile_runs = defaultdict(list)
    totals = []
    for feature in items:
        src = feature["attributes"]["BARRIERID"]
        for part, path in enumerate(feature["geometry"]["paths"]):
            points = [(x - ORIGIN[0], ORIGIN[1] - y) for x, y in path]
            for j, chain in enumerate(chains(points)):
                frames, metres = sample_run(chain)
                run_id = f"{src}/{part}/{j}"
                totals.append({"id": run_id, "m": round(metres, 3),
                               "first": frames[0][:2], "last": frames[-1][:2]})
                active = None
                bucket = None
                for i in range(1, len(frames)):
                    a, b = frames[i - 1:i + 1]
                    tile = ",".join(str(math.floor((a[axis] + b[axis]) / (2 * TILE))) for axis in range(2))
                    if active != tile:
                        bucket = dict(id=run_id, terminal_a=i == 1, terminal_b=False, frames=[a])
                        tile_runs[tile].append(bucket)
                        active = tile
                    bucket["frames"].append(b)
                    bucket["terminal_b"] = i == len(frames) - 1
    if len(totals) != 5 or not 2606.0 <= sum(r["m"] for r in totals) <= 2608.0:
        raise ValueError(f"Unexpected corridor extent: {totals}; review official changes")
    return {"version": 1, "epsg": 26918, "source": URL, "origin": list(ORIGIN),
            "model": {"height_m": 4.0, "width_m": 0.34, "model_inferred": True},
            "source_records": REGISTRY, "corridor_runs": totals, "tiles": dict(tile_runs)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--source", type=Path)
    source.add_argument("--fetch", action="store_true")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    if args.fetch:
        request = urllib.request.Request(URL, headers={"User-Agent": "FestQuest data build/1.0"})
        with urllib.request.urlopen(request, timeout=20) as response:
            raw = response.read()
    else:
        raw = args.source.read_bytes()
    obj = json.loads(raw)
    data = build(obj)
    data["source_geometry_sha256"] = hashlib.sha256(json.dumps(
        sorted(obj["features"], key=lambda x: x["attributes"]["OBJECTID_1"]),
        sort_keys=True, separators=(",", ":")).encode()).hexdigest()
    # One tile per text line, so source diffs remain reviewable.
    encode = lambda x: json.dumps(x, sort_keys=True, separators=(",", ":"))
    content = encode({k: v for k, v in data.items() if k != "tiles"})[:-1] + ',\n"tiles":{\n'
    content += ",\n".join(f"{encode(k)}:{encode(v)}" for k, v in sorted(data["tiles"].items()))
    content += "\n}}\n"
    if args.check:
        if OUT.read_text() != content:
            raise SystemExit("Noise-wall bake differs from the saved official source")
    else:
        OUT.write_text(content)
    print(f"{sum(r['m'] for r in data['corridor_runs']):.3f}m across {len(data['tiles'])} tiles")


if __name__ == "__main__":
    main()
