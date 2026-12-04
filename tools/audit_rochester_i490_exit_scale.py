#!/usr/bin/env python3
"""Directed ramp-gore-to-gore calibration of the Rochester I-490 simulator.

No network dependencies; lengths are projected metres, not interchange sign
spacing. Optional JSON output feeds the real-mesh scene probe. Exit 16 is WB only.
"""
import argparse
from collections import defaultdict
import gzip
from heapq import heappop, heappush
import json
import math
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
PACK = ROOT / "ff27/data/rochester/rochester.gis.gz"
# Projected lengths along NYSDOT RIS at the NYS Streets departure split
# nodes, not cross-street centres or landmark-to-landmark straight lines.
RUNS = {
    "Westbound": [(19,18,903.52),(18,17,721.75),(17,16,1034.34)],
    "Eastbound": [(17,18,647.43),(18,19,819.64)],
}


def shortest(graph, source, target):
    queue = [(0.0, source)]
    distances, prev = {source: 0.0}, {}
    while queue:
        distance, vertex = heappop(queue)
        if distance > distances[vertex]:
            continue
        if vertex == target:
            rows = []
            while vertex != source:
                vertex, row = prev[vertex]
                rows.append(row)
            return distance, rows[::-1]
        for dest, metres, row in graph[vertex]:
            candidate = distance + metres
            if candidate < distances.get(dest, math.inf):
                distances[dest] = candidate
                prev[dest] = vertex, row
                heappush(queue, (candidate,dest))
    raise ValueError(f"disconnected directional mainline: {source} -> {target}")


def audit(pack):
    if pack["epsg"] != 26918 or pack["origin"] != [287550,4781100]:
        raise ValueError("projection/origin changed; reproject the reference anchors")
    graph, nodes, ramp_nodes = defaultdict(list), set(), defaultdict(set)
    for group in pack["roads"].values():
        for row in group:
            a, b = tuple(row[:2]), tuple(row[2:4])
            if row[7] == "I-490":
                if row[8] == "TF":
                    a,b = b,a
                elif row[8] != "FT":
                    continue
                graph[a].append((b, math.dist(a,b), row))
                nodes.update((a,b))
            else:
                m = re.match(r"^Exit (1[6-9]) Interstate 490 (Eastbound|Westbound) to ",row[7])
                if m:
                    ramp_nodes[m[2],int(m[1])].update((a,b))
    anchors = {}
    for k,points in ramp_nodes.items():
        splits = points & nodes
        if len(splits) != 1:
            raise ValueError(f"{k} has {len(splits)} unambiguous mainline split nodes")
        anchors[k] = splits.pop()
    if ("Eastbound",16) in anchors:
        raise ValueError("unexpected eastbound exit 16; recheck state records")
    result, west_rows = [], []
    for direction,runs in RUNS.items():
        for first,last,source_m in runs:
            a,b = anchors[direction,first],anchors[direction,last]
            distance, rows = shortest(graph,a,b)
            if abs(distance-source_m)>1.0:
                raise ValueError(f"{direction} {first}->{last}: {distance:.2f} versus {source_m:.2f} m RIS")
            result.append(dict(direction=direction,exits=[first,last],metres=round(distance,2),
                               ris_metres=source_m,start_xz=a,end_xz=b))
            if direction=="Westbound":
                west_rows.extend(rows)
    return result,west_rows


if __name__ == "__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--west-rows",type=Path,help="write corridor selection for native section probe")
    args=parser.parse_args()
    with gzip.open(PACK,"rt") as file:
        result,rows=audit(json.load(file))
    if args.west_rows:
        args.west_rows.write_text(json.dumps(rows))
    print(json.dumps(result,indent=2))
