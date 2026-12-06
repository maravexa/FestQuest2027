#!/usr/bin/env python3
"""Compare classified asphalt/deck observations with exact native directed arms.

The ramp is measured on its own centerline, not the through carriageway.
Pure evidence: the script neither writes runtime geometry nor welds a merge.
"""
import argparse
import json
from pathlib import Path

import numpy as np

from compile_rochester_i490_ledger import xy
from plan_rochester_i490_width_witnesses import E0, N0
from review_rochester_i490_grade import linear
from sample_rochester_i490_lidar_deck import robust_stats


def axis(arcs):
    if not arcs:
        raise ValueError("empty directed arm")
    points = [np.array(xy(arcs[0]["a"])), *(np.array(xy(a["b"])) for a in arcs)]
    s = np.array([arcs[0]["s0_m"], *(a["s1_m"] for a in arcs)])
    if (any(a["b"] != b["a"] or abs(a["s1_m"] - b["s0_m"]) > .001
            for a, b in zip(arcs, arcs[1:])) or np.any(np.diff(s) <= .001)):
        raise ValueError("broken directed arm")
    return np.array(points), s


def station_points(points, arcs):
    """Project XY onto exact directed segments; cap endpoints, never extend them.

    At the start and end discard off-course observations that would otherwise
    pile up in the first/last bucket. Same XY on a lower deck is handled by
    class, not by assuming every point near the road is a pavement return.
    """
    p, s = axis(arcs)
    a, b = p[:-1], p[1:]
    direction = b-a
    square = np.square(direction).sum(axis=1)
    game = (points[:, :2]-[E0, N0])*[1., -1.]
    result = []
    for i in range(0, len(points), 3000):
        rel = game[i:i+3000, None, :] - a
        t = (rel * direction).sum(axis=-1) / square
        clamped = np.clip(t, 0, 1)
        dist = np.square(rel-clamped[:, :, None]*direction).sum(axis=-1)
        j = dist.argmin(axis=1)
        rows = np.arange(len(j))
        f = t[rows, j]
        dist = np.sqrt(dist[rows, j])
        mask = ((j != 0) | (f >= 0)) & ((j != len(a)-1) | (f <= 1)) & (dist <= 2)
        position = s[j]+clamped[rows,j]*(s[j+1]-s[j])
        result.append(np.column_stack((position,points[i:i+3000,2:4]))[mask])
    return np.concatenate(result) if result else np.empty((0,3))


def read_native(arcs, native):
    by_row = {a["row"]: a for a in arcs}
    knots = {}
    for r in native["all_records"]:
        a = by_row.get(r["source_row"])
        if a is None:
            continue
        for side, k in (("start","from_fraction"),("end","to_fraction")):
            f = r[k]
            if a["arc"].endswith("/-1"):
                f = 1-f
            s = round(a["s0_m"]+(a["s1_m"]-a["s0_m"])*f,4)
            h = r[f"frame_{side}_xyz"]["mid"][1]
            if s in knots and abs(knots[s]-h) > .04:
                raise ValueError(f"native seam differs at {s}")
            knots[s] = h
    if len(knots)<2:
        raise ValueError("not enough native cross sections")
    return sorted(knots.items())


def audit(arcs, native, source_points, lower, upper, protected):
    course = station_points(source_points,arcs)
    height = read_native(arcs,native)
    out = []
    for s in range(lower,upper+1,2):
        if not height[0][0]+1 <= s <= height[-1][0]-1:
            continue
        q = course[(course[:,0]>=s-1)&(course[:,0]<s+1)]
        deck = robust_stats(q[q[:,2]==17,1])
        ground = robust_stats(q[q[:,2]==2,1])
        # Where class 17 is observed the active road follows that deck, not
        # class 2 returns. Otherwise do not accept ground inside known spans.
        def valid(v):
            return v["count"]>=7 and v["p90"]-v["p10"]<=.55
        guard = any(lo<=s<=hi for lo,hi in protected)
        kind = (17 if valid(deck) else 2 if not guard and valid(ground) else None)
        median = (deck if kind==17 else ground)["median"] if kind else None
        y = linear(height,s)
        slope = (linear(height,s+1)-linear(height,s-1))/2
        out.append({"s":s,"ground":ground,"deck":deck,"class":kind,"observed_m":median,
                    "native_m":round(y,4),"native_grade":round(slope,6),
                    "delta_m":round(y-median,4) if kind else None})
    return out


def find_tie(rows, lo, hi):
    """Report sustained close bands, not one lucky point crossing zero."""
    runs = [[]]
    for i,b in enumerate(rows):
        if not (lo<=b["s"]<=hi and b["class"]==2 and abs(b["delta_m"])<=.12
                and 2<=i<len(rows)-2):
            if runs[-1]:
                runs.append([])
            continue
        a,c=rows[i-2],rows[i+2]
        if (a["class"]!=2 or c["class"]!=2 or c["s"]-a["s"]!=8 or
                abs((c["observed_m"]-a["observed_m"])/8-b["native_grade"])>.004):
            if runs[-1]:
                runs.append([])
            continue
        if runs[-1] and runs[-1][-1]["s"]+2!=b["s"]:
            runs.append([])
        runs[-1].append(b)
    return [[r[0]["s"],r[-1]["s"]] for r in runs if len(r)>=4]


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("arms",type=Path)
    p.add_argument("native",type=Path)
    p.add_argument("output",type=Path)
    p.add_argument("tiles",type=Path,nargs="+")
    a=p.parse_args()
    arms=json.loads(a.arms.read_bytes())
    native=json.loads(a.native.read_bytes())
    with_data=[]
    for tile in a.tiles:
        with np.load(tile,allow_pickle=False) as data:
            with_data.append(data["points"])
    pts=np.concatenate(with_data)
    main=audit(arms["main"],native,pts,-370,550,[(-247,-200),(-22,79)])
    ramp=audit(arms["ramp"],native,pts,-300,0,[])
    result={"schema":"fq-i490-exact-arm-grade-review-1","default_authority":False,
            "main":main,"ramp":ramp,
            "main_ties": {"upstream":find_tie(main,-198,-110),"downstream":find_tie(main,164,550)},
            "ramp_ties": {"upstream":find_tie(ramp,-300,-95)}}
    a.output.write_text(json.dumps(result,indent=2)+"\n")
    print("Tie candidates:",result["main_ties"],result["ramp_ties"])


if __name__=="__main__":
    main()
