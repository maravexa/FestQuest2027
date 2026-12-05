#!/usr/bin/env python3
"""Compile exact registered widths across source rows. Review-only: no lateral alignment or lane permissions."""
import argparse
from collections import defaultdict
import gzip
import json
import math
from pathlib import Path

from compile_rochester_i490_ledger import canonical, sha, xy

EPS_M = 0.002


def read_rows(path):
    rows = {}
    for line in path.read_bytes().splitlines():
        row = json.loads(line)
        if row["row"] in rows:
            raise ValueError("duplicate inventory export row " + row["row"])
        rows[row["row"]] = row
    return rows


def compile_arc(arc, record):
    start, end = arc["s0_m"], arc["s1_m"]
    width = end - start
    if width <= 0:
        raise ValueError("invalid arc length")
    if ((record["a"], record["b"]) if arc["sign"] == 1 else (record["b"], record["a"])) != (arc["a"], arc["b"]):
        raise ValueError("inventory ports differ from review ledger: " + arc["row"])
    if record["flow"] not in ("FT", "TF") or (record["flow"] == "FT") != (arc["sign"] == 1):
        return [(start, end, None, "directional_ownership_unverified", None)]
    if record["fork"]:
        return [(start, end, None, "authored_fork_needs_lane_witness", None)]
    evidence = []
    for band in record["bands"]:
        lo, hi, count, lane, inner, outer, _shift, oid, _quality = band
        if (not all(math.isfinite(n) for n in band) or not 0 <= lo < hi <= 1
                or not 1 <= count <= 8 or count != int(count) or lane <= 0
                or min(inner, outer) < 0 or oid < 0):
            raise ValueError("invalid registered lane band in " + arc["row"])
        if arc["sign"] < 0:
            lo, hi = 1 - hi, 1 - lo
        evidence.append((start + width * lo, start + width * hi,
                         (int(count), lane, inner, outer), "inventory_width_only", int(oid)))
    pieces = []
    cursor = start
    for lo, hi, dims, status, oid in sorted(evidence):
        if lo < cursor - EPS_M:
            raise ValueError("overlapping registered lane bands in " + arc["row"])
        if lo > cursor + EPS_M:
            pieces.append((cursor, lo, None, "no_registered_inventory", None))
        else:
            lo = cursor
        if hi > lo:
            pieces.append((lo, hi, dims, status, oid))
            cursor = hi
    if end > cursor:
        pieces.append((cursor, end, None, "no_registered_inventory", None))
    return pieces


def build(ledger, rows):
    if ledger["schema"] != "fq-i490-review-1" or ledger["default_authority"]:
        raise ValueError("expected existing review-only ledger")
    consumed = set()
    out = {}
    totals = defaultdict(float)
    for key, chain in sorted(ledger["chains"].items()):
        if chain["class"] != "mainline":
            continue
        spans = []
        origins = []
        for aid in chain["arcs"]:
            a = ledger["arcs"][aid]
            if a["row"] not in rows:
                raise ValueError("inventory snapshot missing source row " + a["row"])
            consumed.add(a["row"])
            for lo, hi, dims, status, oid in compile_arc(a, rows[a["row"]]):
                totals[status] += hi - lo
                spec = list(dims) if dims else None
                if (spans and spans[-1]["status"] == status and spans[-1]["section"] == spec
                        and abs(spans[-1]["to_m"] - lo) <= 0.00001):
                    span = spans[-1]
                    span["to_m"] = hi
                else:
                    span = {"from_m": lo, "to_m": hi, "section": spec, "status": status,
                            "inventory_oids": set(), "source_rows": set()}
                    spans.append(span)
                    # Exact source reference, not a claim about the actual
                    # beginning or end of the physical taper.
                    weight = (lo - a["s0_m"]) / (a["s1_m"] - a["s0_m"])
                    anchor, target = xy(a["a"]), xy(a["b"])
                    origins.append({"directed_source_arc": aid, "source_xz_m": [
                        round(x + (y - x) * weight, 4) for x, y in zip(anchor, target)]})
                span["source_rows"].add(a["row"])
                if oid is not None:
                    span["inventory_oids"].add(oid)
        transitions = []
        for prev, curr, origin in zip(spans, spans[1:], origins[1:]):
            if prev["section"] and curr["section"]:
                transitions.append({"station_m": round(curr["from_m"], 6),
                    **origin, "left_section": prev["section"], "right_section": curr["section"],
                    "status": "unverified_lane_transition" if prev["section"][0] != curr["section"][0]
                    else "unverified_cross_section_transition"})
        for span in spans:
            for field in ["from_m", "to_m"]:
                span[field] = round(span[field], 6)
            for field in ["source_rows", "inventory_oids"]:
                span[field] = sorted(span[field])
        out[key] = {"direction": chain["direction"], "width_spans": spans,
                    "unverified_transitions": transitions}
    if not out or rows.keys() != consumed:
        raise ValueError("inventory export and ledger cover different mainline source rows")
    return {"schema": "fq-i490-width-intent-review-1", "default_authority": False,
            "width_section_fields": ["through_count", "travel_lane_m", "inner_shoulder_m", "outer_shoulder_m"],
            "mainline_chains": out, "directional_metres_by_status": {k: round(v, 3) for k, v in totals.items()},
            "unverified_transition_count": sum(len(c["unverified_transitions"]) for c in out.values())}


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("ledger", type=Path)
    cli.add_argument("registered", type=Path)
    cli.add_argument("output", type=Path)
    args = cli.parse_args()
    ledger = json.loads(gzip.decompress(args.ledger.read_bytes()))
    data = build(ledger, read_rows(args.registered))
    data["inputs"] = {"review_ledger_sha256": sha(canonical(ledger)),
                      "native_inventory_export_sha256": sha(args.registered.read_bytes())}
    payload = canonical(data)
    args.output.write_bytes(gzip.compress(payload, mtime=0))
    print(json.dumps({k: v for k, v in data.items() if k != "mainline_chains"}, sort_keys=True))


if __name__ == "__main__":
    main()
