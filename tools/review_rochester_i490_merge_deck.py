#!/usr/bin/env python3
"""Bind a review-only merge to exported native XYZ strips, never raw GIS tiers."""
import argparse
import gzip
import sys
import json
import math
from pathlib import Path


def section_sample(point, frames):
    """Return nearest longitudinal native frame with lateral interpolation."""
    def delta(a, b):
        return a[0] - b[0], a[-1] - b[-1]

    def dot(a, b):
        return a[0] * b[0] + a[1] * b[1]

    def mix(a, b, t):
        return tuple(u + (v - u) * t for u, v in zip(a, b))

    best = None
    for record in frames:
        a, b = (record[f"frame_{edge}_xyz"] for edge in ("start", "end"))
        segment = delta(b["mid"], a["mid"])
        t = max(0, min(1, dot(delta(point, a["mid"]), segment) / dot(segment, segment)))
        mid = mix(a["mid"], b["mid"], t)
        offset = delta(point, mid)
        dist = math.hypot(*offset)
        if best is not None and dist >= best[0]:
            continue
        sides = [mix(a[k], b[k], t) for k in ("left", "right")]
        edge = max(sides, key=lambda side: dot(delta(side, mid), offset))
        lateral = delta(edge, mid)
        f = max(0, dot(lateral, offset) / dot(lateral, lateral))
        y = mid[1] + (edge[1] - mid[1]) * min(f, 1)
        outside = max(0, f - 1) * math.hypot(*lateral)
        best = (dist, y, outside)
    if best is None:
        raise ValueError("missing native deck")
    return best[1:]


def frame_grade(records):
    return max(abs(r["frame_end_xyz"]["mid"][1] - r["frame_start_xyz"]["mid"][1])
               / r["interval_m"] for r in records)


def compile_preview(candidate, census, arms, candidate_weld=False):
    if candidate.get("default_authority") is not False or candidate.get("schema") != "fq-i490-merge-cross-sections-review-1":
        raise ValueError("expected a review-only registered merge")
    contact = next(float(r["relative_station_m"]) for r in candidate["station_sections"]
                   if r["gap_between_painted_lanes_m"] < 0.0001)
    start = float(candidate["station_sections"][0]["relative_station_m"])
    if candidate_weld and contact - start < 25:
        raise ValueError("too little approach length to evaluate gradual deck grading")
    by_arm = {}
    for name in ("main", "ramp"):
        bindings = {a["row"] for a in arms[name]}
        records = [r for r in census["all_records"] if r["source_row"] in bindings]
        if {r["source_row"] for r in records} != bindings:
            raise ValueError(f"incomplete native {name} records")
        by_arm[name] = records
    if {r["source_row"] for r in by_arm["main"]} & {r["source_row"] for r in by_arm["ramp"]}:
        raise ValueError("the two independent decks cannot share source row IDs")
    main_arc, ramp_arc = (candidate[f"{name}_source_arc"] for name in ("mainline", "ramp"))
    main = next(a for a in arms["main"] if a["arc"] == main_arc)
    ramp = next(a for a in arms["ramp"] if a["arc"] == ramp_arc)
    if main["a"] != ramp["b"] or main["a"] != candidate["source_port"]:
        raise ValueError("wrong source port or deck tier")
    upstream = {a["row"] for a in arms["main"] if a["s1_m"] <= main["s0_m"] + 0.0001}
    downstream = [r for r in by_arm["main"] if r["source_row"] not in upstream]
    worst_grade = max(downstream, key=lambda r: frame_grade([r]))
    result = []
    max_lip = max_outside = 0.0
    failed_welds = []
    max_candidate_grade = max_grade_change = max_correction = max_grade_after_contact = 0.0
    prior = prev_grade = None
    for s in candidate["station_sections"]:
        edges = {}
        for name, field in (("main", "through"), ("ramp", "entering")):
            points = []
            for x, z in s[f"{field}_lane_edges_xz_m"]:
                y, outside = section_sample((x, z), by_arm[name])
                max_outside = max(max_outside, outside)
                points.append([x, y, z])
            edges[name] = points
        station = float(s["relative_station_m"])
        main_y, ramp_y = edges["main"][-1][1], edges["ramp"][0][1]
        if candidate_weld:
            # Smoothly change the vertical datum of the whole ramp cross section,
            # not one edge. Both merge rails share a height after contact while
            # the ramp keeps its native crossfall.
            t = max(0.0, min(1.0, (station - start) / (contact - start)))
            lift = (main_y - ramp_y) * t * t * (3 - 2 * t)
            for p in edges["ramp"]:
                p[1] += lift
            max_correction = max(max_correction, abs(lift))
        if s["gap_between_painted_lanes_m"] < 0.0001:
            lip = abs(main_y - ramp_y)
            max_lip = max(max_lip, lip)
            # Keep the diagnostic honest: do not move either extracted deck.
            # An XY paint contact is not authorization to weld vertical surfaces.
            if lip > 0.028:
                failed_welds.append({"station": s["relative_station_m"], "main_minus_ramp_m": main_y - ramp_y})
        if prior:
            x, y, z = edges["ramp"][0]
            px, py, pz = prior
            length = math.hypot(x - px, z - pz)
            grade = (y - py) / length
            max_candidate_grade = max(max_candidate_grade, abs(grade))
            if station > contact:
                max_grade_after_contact = max(max_grade_after_contact, abs(grade))
            if prev_grade is not None:
                max_grade_change = max(max_grade_change, abs(grade - prev_grade))
            prev_grade = grade
        prior = edges["ramp"][0]
        result.append({"station": s["relative_station_m"], **edges})
    return {
        "schema": "fq-i490-merge-deck-preview-1", "default_authority": False,
        "contact_station_m": contact, "sections": result, "native_row_count": len({r["source_row"] for v in by_arm.values() for r in v}),
        "native_strip_count": sum(map(len, by_arm.values())),
        "upstream_mainline_abs_grade_pct": 100 * frame_grade([r for r in by_arm["main"] if r["source_row"] in upstream]),
        "downstream_mainline_abs_grade_pct": 100 * frame_grade(downstream),
        "downstream_worst_grade_frame_xz": [worst_grade["frame_start_xz"], worst_grade["frame_end_xz"]],
        "downstream_worst_grade_row": worst_grade["source_row"],
        "ramp_abs_grade_pct": 100 * frame_grade(by_arm["ramp"]),
        "maximum_native_lip_m": max_lip, "unwelded_contacts": failed_welds,
        "mode": "shared_grade_experiment" if candidate_weld else "independent_native_reference",
        "native_alignment_within_weld_tolerance": not failed_welds,
        "prototype_edges_welded": candidate_weld,
        "candidate_max_lift_m": max_correction,
        "candidate_ramp_edge_abs_grade_pct": 100 * max_candidate_grade,
        "candidate_ramp_edge_abs_grade_after_contact_pct": 100 * max_grade_after_contact,
        "candidate_ramp_edge_grade_jump_pp": 100 * max_grade_change,
        "maximum_outside_native_envelope_m": max_outside,
        "limits": ["Private physical prototype only; no shoulders, terrain joins, pavement paint or runtime routing.",
                   "Native heights are not survey evidence. Outside current pavement, height holds nearest edge.",
                   "Separate downstream lane origins and grade spikes are unresolved."],
    }


def select_bindings(ledger, witness, ramp_arc):
    arcs = ledger["arcs"]
    ramp = arcs[ramp_arc]
    out = {}
    for name, chain, anchor, lo, hi in (
        ("main", witness["chain"], float(witness["station_m"]), -135, 165),
        ("ramp", ramp["owner"], float(ramp["s1_m"]), -160, 0),
    ):
        out[name] = [dict(arcs[k], arc=k, s0_m=arcs[k]["s0_m"] - anchor,
                          s1_m=arcs[k]["s1_m"] - anchor)
                     for k in ledger["chains"][chain]["arcs"]
                     if arcs[k]["s0_m"] <= anchor + hi and arcs[k]["s1_m"] >= anchor + lo]
    return out


def prepare():
    p = argparse.ArgumentParser(description="Select exact native snap rows for deck QA.")
    p.add_argument("ledger", type=Path)
    p.add_argument("requests", type=Path)
    p.add_argument("case", type=Path)
    p.add_argument("output_dir", type=Path)
    a = p.parse_args(sys.argv[2:])
    opener = gzip.open if a.ledger.suffix == ".gz" else open
    with opener(a.ledger, "rt") as f:
        ledger = json.load(f)
    c = json.loads(a.case.read_text())
    witness = next(w for w in json.loads(a.requests.read_text())["witness_requests"]
                   if w["witness_id"] == c["witness_id"])
    out = select_bindings(ledger, witness, c["ramp_source_arc"])
    a.output_dir.mkdir(parents=True, exist_ok=True)
    (a.output_dir / "arcs.json").write_text(json.dumps(out, sort_keys=True) + "\n")
    ids = sorted({r["row"] for group in out.values() for r in group})
    (a.output_dir / "rows.json").write_text(json.dumps(ids) + "\n")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    for k in ("candidate", "census", "arms", "output"):
        p.add_argument(k, type=Path)
    p.add_argument("--candidate-weld", action="store_true")
    args = p.parse_args()
    case = compile_preview(*(json.loads(f.read_text()) for f in (args.candidate, args.census, args.arms)),
                           candidate_weld=args.candidate_weld)
    args.output.write_text(json.dumps(case, sort_keys=True, indent=2) + "\n")
    print(json.dumps({k: v for k, v in case.items() if k not in ("sections", "unwelded_contacts")}, sort_keys=True))


if __name__ == "__main__":
    prepare() if sys.argv[1:2] == ["prepare"] else main()
