#!/usr/bin/env python3
"""Bake playable parking from NYS access aisles and City meter hints (no dependencies)."""
import argparse
import collections
import gzip
import hashlib
import json
import math
import pathlib
import re

OUT = pathlib.Path("ff27/data/rochester")
METER_SOURCE = ("https://maps.cityofrochester.gov/server/rest/services/Hosted/"
                "_View_Parking_Meter_Locations_Layer/FeatureServer/0")
ROAD_INPUTS = ("rochester.gis.gz", "rochester-waterfront.gis.gz",
               "rochester-municipal-roads.json.gz", "rochester-airport-public-roads.json.gz")
PITCH = (6.4, 3.2)
TAPER = (5.0, 2.0)
PAD = (2.68, 5.5)
EXPAND_WALK = 1.85


def compressed(path):
    with gzip.open(path, "rt") as src:
        return json.load(src)


def axis(row):
    dx, dz = row[2] - row[0], row[3] - row[1]
    length = math.hypot(dx, dz)
    return dx / max(.001, length), dz / max(.001, length), length


def coord(row, station, side=0.0):
    x, z, _ = axis(row)
    return row[0] + x * station - z * side, row[1] + z * station + x * side


def projection(p, row):
    ux, uz, length = axis(row)
    dx, dz = p[0] - row[0], p[1] - row[1]
    d = dx * ux + dz * uz
    across = dz * ux - dx * uz
    return d, across, math.hypot(across, max(-d, d - length, 0.0))


def ident(row):
    return f"{row[9]}@" + ",".join(str(round(v * 100)) for v in row[:4])


def cell(x, z):
    return math.floor(x / 48.0), math.floor(z / 48.0)


def closed_bounds(points):
    return min(p[0] for p in points), min(p[1] for p in points), max(p[0] for p in points), max(p[1] for p in points)


def spans(bounds, padding=0.0):
    a, b = cell(bounds[0] - padding, bounds[1] - padding), cell(bounds[2] + padding, bounds[3] + padding)
    for x in range(a[0], b[0] + 1):
        for z in range(a[1], b[1] + 1):
            yield x, z


def region(row, lo, hi, side, kind):
    start = float(row[6]) + .02
    end = start + PAD[kind] + (EXPAND_WALK if kind == 0 else .6)
    return [coord(row, s, side * d) for s, d in
            [(lo, start), (hi, start), (hi, end), (lo, end)]]


def overlaps(a, b, margin=0.0):
    return not (a[2] + margin < b[0] or a[0] - margin > b[2] or
                a[3] + margin < b[1] or a[1] - margin > b[3])


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("meter_json", type=pathlib.Path,
                      help="ArcGIS GeoJSON-compatible JSON query in EPSG:26918, or canonical meter input")
    args.add_argument("--out", type=pathlib.Path, default=OUT / "rochester-parking.json.gz")
    ns = args.parse_args()
    meter_source = json.loads(ns.meter_json.read_text())
    if isinstance(meter_source, dict):
        points = [[rec["attributes"]["objectid"], round(rec["geometry"]["x"] - 287550, 2),
                   round(4781100 - rec["geometry"]["y"], 2)]
                  for rec in meter_source["features"]
                  if str(rec["attributes"]["handicapspace"]).lower() not in {"yes", "y"}
                  and str(rec["attributes"]["serviceout"]).lower() == "no" and rec.get("geometry")]
    else:
        points = meter_source
    points.sort()
    roads = {}
    index = collections.defaultdict(list)
    buildings = collections.defaultdict(list)
    reserved = collections.defaultdict(list)
    fixtures = collections.defaultdict(list)
    curb_fixtures = json.loads((OUT / "rochester-curb-fixtures.json").read_text())
    furniture = [r[:2] for group in ("fixtures", "street_names") for r in curb_fixtures[group]]
    civic = (OUT.parent.parent / "scripts/roads/rochester_civic_roadside_data.gd").read_text()
    # Physically authored curb lights and posts must not be buried in a
    # pullout simply because the mapped travel lane itself is clear.
    furniture += [(float(x), float(z)) for x, z in re.findall(r"^\s*\[(-?[0-9.]+),(-?[0-9.]+),", civic, re.M)]
    for x, z in furniture:
        xy = (x-.38, z-.38, x+.38, z+.38)
        for bucket in spans(xy, .3):
            fixtures[bucket].append(xy)
    for name in ROAD_INPUTS:
        for block in compressed(OUT / name)["roads"].values():
            for row in block:
                roads.setdefault(ident(row), row)
    for k, row in roads.items():
        bounds = closed_bounds([row[:2], row[2:4]])
        for bucket in spans(bounds, max(16.0, row[6] + 12.0)):
            index[bucket].append(k)
    for block in compressed(OUT / "rochester-building-coverage.json.gz")["tiles"].values():
        for x, z, w, h, angle, *_ in block:
            ex = (w * abs(math.cos(angle)) + h * abs(math.sin(angle))) * .5
            ez = (w * abs(math.sin(angle)) + h * abs(math.cos(angle))) * .5
            bounds = (x - ex, z - ez, x + ex, z + ez)
            for bucket in spans(bounds, .45):
                buildings[bucket].append(bounds)
    bike_ids = set(re.findall(r'"(\d+)@[-\d,]+"', (OUT / "rochester_active_transportation_records.gd").read_text()))
    meters = collections.defaultdict(list)
    for object_id, x, z in points:
        near = []
        for key in index[cell(x, z)]:
            row = roads[key]
            if max(abs(row[4]), abs(row[5])) >= .10:
                continue
            d, signed, distance = projection((x, z), row)
            if distance < 17.0:
                near.append((distance, key, signed, d))
        if not near:
            continue
        distance, key, signed, d = min(near)
        row = roads[key]
        name = row[7]
        # This is a meter association, not a claim of legal curb availability.
        # Numbered roads, on-ramps, bicycle corridors and unnamed access lanes are excluded.
        if abs(signed) < 2.3 or not name or name in {"Driveway", "Parking Lot", "Walkway", "Connecting Road"} \
                or re.match(r"^(?:I-|S-|SH-|SC-|US-|NY-|U-|Ramp|Exit)", name) or str(row[9]) in bike_ids:
            continue
        meters[(key, 1 if signed > 0 else -1)].append((d, object_id))

    def clear(row, key, lo, hi, side, kind):
        poly = region(row, lo, hi, side, kind)
        bounds = closed_bounds(poly)
        peer_ids = set()
        for bucket in spans(bounds, 3.0):
            peer_ids.update(index[bucket])
            if any(overlaps(bounds, b, .5) for b in buildings[bucket]):
                return False
            if any(overlaps(bounds, b, .38) for b in reserved[bucket]):
                return False
            if any(overlaps(bounds, f, .18) for f in fixtures[bucket]):
                return False
        for peer_id in peer_ids - {key}:
            peer = roads[peer_id]
            # Flat neighborhood road envelope includes its sidewalk/curb. For
            # highway structures use their larger physical corridor conservatively.
            if max(abs(peer[4]), abs(peer[5])) > .12:
                setback = max(5.0, peer[6] + 2.0)
            elif peer[7] == "Parking Lot":
                setback = peer[6] + .48
            else:
                setback = peer[6] + 2.26
            peer_bounds = closed_bounds([peer[:2], peer[2:4]])
            if not overlaps(bounds, peer_bounds, setback + 1.0):
                continue
            # Sample the full pad rectangle at <=1 m spacing; the extra
            # 0.75 m exceeds one sample's half diagonal.
            width = PAD[kind] + (EXPAND_WALK if kind == 0 else .6)
            for i in range(math.ceil(hi-lo) + 1):
                along = lo + (hi - lo) * i / max(1, math.ceil(hi-lo))
                for j in range(math.ceil(width) + 1):
                    across = side * (row[6] + width * j / math.ceil(width))
                    if projection(coord(row, along, across), peer)[2] < setback + .75:
                        return False
        for bucket in spans(bounds, .6):
            reserved[bucket].append(bounds)
        return True

    plans = {}
    counts = collections.Counter()
    examples = []
    for key, side in sorted(meters):
        row = roads[key]
        length = axis(row)[2]
        # All accepted egress (unmodified through deck included) is at least
        # 12 m from either source endpoint, including source seams and junctions.
        for station, obj in sorted(meters[(key, side)]):
            for shift in (0, 2.0, -2.0, 4.0, -4.0):
                center = station + shift
                lo, hi = center - PITCH[0] / 2, center + PITCH[0] / 2
                if lo-TAPER[0] < 12.0 or hi+TAPER[0] > length-12.0:
                    continue
                if clear(row,key,lo-TAPER[0],hi+TAPER[0],side,0):
                    plans.setdefault(key, []).append([side, round(lo, 2), 1, 0, obj])
                    counts["street_bays"] += 1
                    examples.append((math.dist(coord(row,center),(-109.7,-273.3)),"street",row[7],coord(row,center,row[6]*side)))
                    break

    for key, row in sorted(roads.items()):
        if row[7] != "Parking Lot" or max(abs(row[4]), abs(row[5])) >= .10:
            continue
        length = axis(row)[2]
        if length < 21.0:
            continue
        for side in (1, -1):
            # Prefer a continuous shared pad. If part is obstructed, fall
            # back to shorter contiguous rows on the confirmed access aisle.
            at = 9.0
            while at + PITCH[1] * 2 <= length - 9.0:
                room = math.floor((length - 9.0 - at) / PITCH[1])
                placed = False
                for n in (min(12, room), min(6, room), min(3, room), 2):
                    if n < 2 or not clear(row,key,at-TAPER[1],at+n*PITCH[1]+TAPER[1],side,1):
                        continue
                    plans.setdefault(key, []).append([side, round(at, 2), n, 1, 0])
                    counts["lot_bays"] += n
                    examples.append((math.dist(coord(row,at),(-109.7,-273.3)),"lot",str(row[9]),coord(row,at,row[6]*side)))
                    at += n*PITCH[1] + 2*TAPER[1] + 1.0
                    placed = True
                    break
                if not placed:
                    at += PITCH[1]
    if counts["street_bays"] < 15 or counts["lot_bays"] < 30:
        raise SystemExit(f"insufficient playable coverage: {counts}")
    src_hash = hashlib.sha256(json.dumps(points, separators=(",", ":")).encode()).hexdigest()
    report = {"meter_hints": len(points), "street_bays": counts["street_bays"], "lot_bays": counts["lot_bays"],
              "compiled_aisles": len(plans)}
    document = {"format": 1, "source": METER_SOURCE, "meter_points_sha256": src_hash, "report": report,
                "roads": plans}
    ns.out.write_bytes(gzip.compress(json.dumps(document, sort_keys=True, separators=(",", ":")).encode(), mtime=0))
    print(report)
    for kind in ("street", "lot"):
        print(kind, sorted(e for e in examples if e[1] == kind)[:10])


if __name__ == "__main__":
    main()
