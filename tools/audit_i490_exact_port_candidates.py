#!/usr/bin/env python3
"""Measure I-490 exact-port fit candidates; never activate them for gameplay.

This intentionally retains literal source ports and does not turn low-speed
terminals, merges, or carriageway gaps into free-running ramp geometry.
An accepted mathematical fit still needs a comparison against paved edges
and the production branch/paint/clipping tests before deployment.
"""
from __future__ import annotations

import argparse
from collections import Counter, defaultdict
import gzip
import hashlib
import json
import math
from pathlib import Path
import re

from fit_road_horizontal_chain import SOURCE_SCHEMA, Settings, compile_source
from probe_rochester_i490_horizontal_chain import (
    BASE_PACK, SourceRow, chain_input, summarize,
)

ROUTE = re.compile(r"(?i)(^|[^0-9A-Za-z])(?:interstate[ -]+490|i[ -]*490|490[ ]+(?:eastbound|westbound))($|[^0-9A-Za-z])")


def bindings(pool):
    # Use exact positions, elevations and direction. A shared XZ with a
    # different tier is not a valid continuation or a branch anchor.
    arcs = {}
    incoming, outgoing = defaultdict(list), defaultdict(list)
    incidence = defaultdict(set)
    for row in pool:
        if row[0:2] == row[2:4]:
            continue
        src = SourceRow.from_native(row, row[8] == "TF")
        key = tuple(src.binding)
        if key in arcs:
            continue
        arcs[key] = (row, src)
        a, b = src.ends
        incidence[a].add(key)
        incidence[b].add(key)
        if row[8] in ("FT", "TF") and ROUTE.search(row[7]):
            outgoing[a].append(key)
            incoming[b].append(key)
    return arcs, incoming, outgoing, incidence


def candidates(pool):
    arcs, incoming, outgoing, incidence = bindings(pool)

    def next_edge(key, reverse=False):
        row, src = arcs[key]
        u = src.ends[0 if reverse else 1]
        options = incoming[u] if reverse else outgoing[u]
        if len(incidence[u]) != 2 or len(options) != 1:
            return None
        next_key = options[0]
        if next_key != key and arcs[next_key][0][7] == row[7]:
            return next_key
        return None

    seen = set()
    for a in sorted(k for vv in outgoing.values() for k in vv):
        if a in seen or next_edge(a, True) is not None:
            continue
        chain = []
        while a is not None and a not in seen:
            seen.add(a)
            chain.append(arcs[a][0])
            a = next_edge(a)
        yield chain


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--pack", type=Path, default=BASE_PACK)
    p.add_argument("--report", type=Path, required=True)
    args = p.parse_args()
    blob = args.pack.read_bytes()
    pool = [r for rr in json.loads(gzip.decompress(blob))["roads"].values() for r in rr]
    sha = {args.pack.name: hashlib.sha256(blob).hexdigest()}
    records = []
    counts = Counter()
    for i, rows in enumerate(candidates(pool)):
        typ = "mainline" if rows[0][7] == "I-490" else "ramp"
        count = len(rows)
        m = sum(math.dist(r[:2],r[2:4]) for r in rows)
        record = {"name": rows[0][7], "rows": count, "raw_length_m": round(m,3), "kind": typ}
        if count < 4 or m < 40:
            result = "short-or-controlled"
        else:
            source, native = chain_input(f"review-{i}", rows)
            record.update(start=native[0].ends[0], end=native[-1].ends[1])
            cfg = Settings(max_source_error_m=.82, min_radius_m={"ramp": 35., "mainline": 180.}[typ])
            try:
                chain = compile_source({"schema": SOURCE_SCHEMA, "source_pack_sha256": sha,
                                        "chains": [source]}, cfg)["chains"][0]
                record["fit"] = summarize(chain)
                result = "edge-review"
            except ValueError as e:
                record["reason"] = str(e)
                result = "manual-controls-or-regularization"
        counts[(typ,result)] += 1
        record["result"] = result
        records.append(record)
    summary = {f"{k[0]}:{k[1]}": n for k,n in sorted(counts.items())}
    data = dict(source_pack_sha256=sha, summary=summary, chains=records)
    with args.report.open("x") as f:
        json.dump(data, f, indent=2, sort_keys=True, allow_nan=False)
        f.write("\n")
    print(json.dumps(summary,sort_keys=True))


if __name__ == "__main__":
    main()
