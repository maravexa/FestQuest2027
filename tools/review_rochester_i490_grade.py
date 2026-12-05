#!/usr/bin/env python3
"""Review vertical continuity and terrain support without filling the rail opening.

Input rows come from the existing native pavement and triangulated terrain audit.
This does not create runtime data, infer structure from a source tier, or declare
DOT compliance. Preserve the backed bridge envelope until surveyed heights exist.
"""
import argparse
from bisect import bisect_right
import json
import statistics
from pathlib import Path

from compile_rochester_i490_merge_cross_sections import sample_c1


def linear(points, station):
    i = max(0, min(len(points) - 2, bisect_right(points, (station, float("inf"))) - 1))
    a, b = points[i:i+2]
    if not a[0] <= station <= b[0]:
        raise ValueError("station outside grounded source coverage")
    return a[1] + (b[1] - a[1]) * (station - a[0]) / (b[0] - a[0])


def hermite(a, b, s):
    x0, y0, g0 = a
    x1, y1, g1 = b
    h = x1 - x0
    t = (s - x0) / h
    return ((2*t**3-3*t**2+1)*y0 + (t**3-2*t**2+t)*h*g0
            + (-2*t**3+3*t**2)*y1 + (t**3-t**2)*h*g1)


def fit_grade(points, settings):
    # One position/tangent-defined profile, independent of tile or GIS fragments.
    a, b = settings["grade_fit_relative_m"]
    protected_a, protected_b = settings["protected_structure_relative_m"]
    if a < protected_b or b - a < 40:
        raise ValueError("grade change would enter protected structure or has no support length")
    if a - 2 < points[0][0] or b + 2 > points[-1][0]:
        raise ValueError("missing native approach tangent")
    g0 = (linear(points, a + 1) - linear(points, a - 1)) / 2
    g1 = (linear(points, b + 1) - linear(points, b - 1)) / 2
    first = (a, linear(points, a), g0)
    last = (b, linear(points, b), g1)

    def candidate(s):
        return hermite(first, last, s) if a < s < b else linear(points, s)

    return candidate, (first, last)


def seating_gap(road_y, terrain_y, protected):
    gap = road_y - terrain_y
    if gap < .02:
        return "terrain_obstruction"
    if protected:
        return "protected_opening_no_fill"
    if gap > .8:
        return "structure_or_fill_review"
    return "seat_candidate"


def observed_agreement(center, evidence, observed):
    if observed.get("schema") != "fq-i490-lidar-deck-review-1" or observed.get("default_authority") is not False:
        raise ValueError("expected registered off-default evidence")
    out = {"class_17_bridge": [], "class_2_road_course": []}
    protected_a, protected_b = evidence["protected_structure_relative_m"]
    for row in observed["records"]:
        s = float(row["station_m"])
        if not center[0][0] <= s <= center[-1][0]:
            continue
        label = "class_17_bridge" if protected_a <= s <= protected_b else "class_2_road_course"
        witness = row["bridge" if label == "class_17_bridge" else "ground"]
        if witness["count"] < 7 or witness["p90"] - witness["p10"] > .55:
            continue
        y = witness["median"]
        out[label].append({"station_m":s,"observed_y":y,"native_minus_observed_m":linear(center,s)-y})
    def stats(rows):
        if not rows:raise ValueError("insufficient reliable classified evidence")
        peak = max(rows, key=lambda r:abs(r["native_minus_observed_m"]))
        grades=[]
        for r in rows:
            a=[p for p in rows if abs(p["station_m"]-r["station_m"]+6)<=2]
            b=[p for p in rows if abs(p["station_m"]-r["station_m"]-6)<=2]
            if not a or not b:continue
            grid=[p for p in rows if a[-1]["station_m"]<=p["station_m"]<=b[0]["station_m"]]
            if any(y["station_m"]-x["station_m"]>3 for x,y in zip(grid,grid[1:])):continue
            grade=(statistics.median(p["observed_y"] for p in b)-statistics.median(p["observed_y"] for p in a))/12
            grades.append(abs(grade))
        return {"stations":len(rows),"max_mismatch":peak,
                "median_abs_diff_m":statistics.median(abs(r["native_minus_observed_m"]) for r in rows),
                "max_abs_grade_12m_pct":100*max(grades) if grades else None}
    return {k:{"summary":stats(v),"points":v} for k,v in out.items()}


def survey_grade_reference(observed, evidence):
    """Fit from alternating bins, using 17 over the deck and 2 outside.

    Ground-class shoulder approaches just inside the conservative *protection*
    envelope can witness pavement only if close in height to a nearby upper
    deck sample. A ground return under the deck is not a grade constraint.
    """
    qualified = {}
    protected_a, protected_b = evidence["protected_structure_relative_m"]
    def valid(v):
        return v["count"] >= 7 and v["p90"] - v["p10"] <= .55
    decks = {r["station_m"]:r["bridge"]["median"] for r in observed["records"] if
             protected_a <= r["station_m"] <= protected_b and valid(r["bridge"])}
    if len(decks)<8:raise ValueError("unsubstantiated bridge grade")
    lo, hi = min(decks), max(decks)
    for row in observed["records"]:
        s = row["station_m"]
        if s in decks:
            qualified[s] = (decks[s], 17)
        elif (s < lo or s > hi) and valid(row["ground"]):
            h = row["ground"]["median"]
            if (s < protected_a or s > protected_b or
                    (abs(s-min(decks,key=lambda k:abs(s-k))) <= 20
                     and abs(h-decks[min(decks,key=lambda k:abs(s-k))]) <= .30)):
                qualified[s] = (h, 2)
    pts = sorted(qualified)
    buckets = []
    # Actual observation centroids: the knot ordinate cannot choose a
    # desirable grade independently of the classified return bounds.
    train = pts[::2]
    test = pts[1::2]
    for i in range(0,len(train),3):
        batch = train[i:i+3]
        buckets.append((statistics.median(batch), statistics.median(qualified[s][0] for s in batch)))
    if len(buckets)<5 or any(b[0]-a[0]>20 for a,b in zip(buckets,buckets[1:])):
        raise ValueError("measurement gap cannot be smoothed over")
    holdouts = [{"station_m":s,"class":qualified[s][1],"error_m":sample_c1(buckets,s)-qualified[s][0]}
                for s in test if buckets[0][0] <= s <= buckets[-1][0]]
    if not holdouts:raise ValueError("no holdouts at eligible surveyed stations")
    step=.5
    s0,s1=buckets[0][0],buckets[-1][0]
    samples=[(s0+i*step,sample_c1(buckets,s0+i*step)) for i in range(round((s1-s0)/step)+1)]
    return {"qualified_stations":len(pts),"holdout_stations":len(holdouts),
            "holdout_max_abs_error_m":max(abs(x["error_m"]) for x in holdouts),
            "reference_max_abs_grade_pct":max(100*abs(b[1]-a[1])/step for a,b in zip(samples,samples[1:])),
            "grade_knots":buckets,"observed_range_m":[s0,s1],"holdouts":holdouts}



def build(evidence, native, bindings, grid, observed=None):
    lookups = {a["row"]: a for a in bindings["main"]}
    rows = [r for r in native["all_records"] if r["source_row"] in lookups]
    if {r["source_row"] for r in rows} != set(lookups):
        raise ValueError("missing native mainline rows")
    source = {}
    for r in rows:
        a = lookups[r["source_row"]]
        for key in ("start", "end"):
            s = round(a["s0_m"] + (a["s1_m"] - a["s0_m"]) * r["from_fraction" if key == "start" else "to_fraction"], 4)
            y = r[f"frame_{key}_xyz"]["mid"][1]
            # Center agreement guards against joining a stacked native layer.
            if s in source and abs(source[s] - y) > .04:
                raise ValueError("input row grade discontinuity")
            source[s] = y
    center = sorted(source.items())
    profile, endpoints = fit_grade(center, evidence)
    active_a, active_b = evidence["grade_fit_relative_m"]
    protected_a, protected_b = evidence["protected_structure_relative_m"]
    counts = {}
    max_gaps = {}
    # Terrain is sampled at actual audit grid XZ, not extrapolated from
    # road width. Deltas below are beneath the signed paint/shoulder envelope.
    for (s, offset), raw in zip(grid, native["surface_points"], strict=True):
        if not -8.75 <= offset <= 10.625:
            continue
        if not protected_a <= s <= active_b:
            continue
        foot = profile(s) - .02 * abs(offset)
        gap = foot - raw["terrain_y"]
        kind = seating_gap(foot, raw["terrain_y"], protected_a <= s <= protected_b)
        counts[kind] = counts.get(kind, 0) + 1
        max_gaps[kind] = max(max_gaps.get(kind, float("-inf")), gap)
    if counts.get("protected_opening_no_fill", 0) == 0:
        raise ValueError("no proof of protected opening")
    samples = []
    for half in range(round(active_a * 2), round(active_b * 2) + 1):
        s = half / 2
        y = profile(s)
        samples.append((s, linear(center, s), y))
    def max_grade(column):
        return 100 * max(abs((b[column] - a[column]) / (b[0] - a[0])) for a, b in zip(samples, samples[1:]))
    return {"schema":"fq-i490-grade-seating-review-1", "default_authority": False,
            "protected_bridge_bin": evidence["structure_bin"], "review_piece_endpoints": endpoints,
            "native_max_abs_grade_pct": max_grade(1), "candidate_max_abs_grade_pct": max_grade(2),
            "candidate_max_vertical_change_m": max(abs(y - z) for _, y, z in samples),
            "terrain_observation_counts": counts, "maximum_deck_above_terrain_m": max_gaps,
            "candidate_points": samples, "terrain_seating_release_pass": False,
            "independent_lidar": observed_agreement(center,evidence,observed) if observed else None,
            "survey_grade_reference": survey_grade_reference(observed,evidence) if observed else None,
            "limits": ["Crown comparison uses a provisional 2% section and a bounded observation band.",
                       "Road overhang outside the bridge is not automatically a fill target.",
                       "Rail and opposite carriageway envelope remains unmodified. No surveyed grade or live drive proof."]}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    for k in ("evidence", "native", "bindings", "grid", "output"):
        p.add_argument(k, type=Path)
    p.add_argument("--observed-lidar", type=Path)
    args = p.parse_args()
    out = build(*(json.loads(f.read_text()) for f in (args.evidence, args.native, args.bindings, args.grid)),
                observed=json.loads(args.observed_lidar.read_text()) if args.observed_lidar else None)
    args.output.write_text(json.dumps(out, sort_keys=True, indent=2) + "\n")
    summary = {k: v for k, v in out.items() if k not in ("candidate_points", "independent_lidar", "survey_grade_reference")}
    if out["independent_lidar"]:
        summary["independent_lidar"] = {k:v["summary"] for k,v in out["independent_lidar"].items()}
        summary["survey_grade_reference"] = {k:v for k,v in out["survey_grade_reference"].items()
                                             if k not in ("grade_knots","holdouts")}
    print(json.dumps(summary))


if __name__ == "__main__":
    main()
