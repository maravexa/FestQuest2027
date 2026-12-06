#!/usr/bin/env python3
"""Bind the NY-204 entrance trial to the existing exact-row DeckRepairs schema."""
import argparse
import json
import statistics
from pathlib import Path

import numpy as np

from compile_rochester_i490_ledger import sha, xy
from review_rochester_i490_grade import linear
from review_rochester_i490_grade_arms import axis, read_native


def smoothstep(t):
    t=max(0.,min(1.,t))
    return t*t*(3-2*t)


def qualified(records, arm):
    # Retain the rail opening protection. Just beyond the measured edge, a
    # close class-2 tie can witness asphalt. Never borrow the lower rail bed.
    deck = [r for r in records if r["class"]==17 and -22<=r["s"]<=79] if arm=="main" else []
    for r in records:
        s = r["s"]
        if r["class"]==2 or (r["class"]==17 and r in deck):
            yield s,r["observed_m"]
        elif deck and r["class"] is None and r["ground"]["count"]>=7:
            near = min(deck,key=lambda v: abs(v["s"]-s))
            ga = r["ground"]
            if (not deck[0]["s"]<=s<=deck[-1]["s"]
                    and abs(s-near["s"])<=20 and abs(ga["median"]-near["observed_m"])<=.30
                    and ga["p90"]-ga["p10"]<=.55):
                yield s,ga["median"]


def build_profile(arm, arcs, records, native, entry_height=None):
    # Experimental blends to unchanged external ties are not evidence that
    # the exterior game pavement itself has converged with the real grade.
    windows={"main":(-197,-114,475,592),"ramp":(-174,-120,-1,2)}
    a0,a1,z0,z1=windows[arm]
    selected=[r for r in arcs if a0<=r["s0_m"]<=z1 and r["s1_m"]<=z1]
    positions,absolute=axis(selected)
    start,end=absolute[[0,-1]]
    native_height=read_native(arcs,native)
    route=selected[0]["name"]
    if any(r["name"]!=route for r in selected):
        raise ValueError("unexpected route alias in exact trial")
    pool = [(s,y) for s,y in qualified(records,arm) if start <= s <= end]
    if len(pool)<20 or max(b[0]-a[0] for a,b in zip(pool,pool[1:]))>16:
        raise ValueError("missing classified approach evidence")
    train=pool[::2]
    points=[]
    for i in range(0,len(train),2):
        part=train[i:i+2]
        points.append((statistics.mean(x[0] for x in part), statistics.median(x[1] for x in part)))
    inner=[float(s) for s in np.arange(start+6,end-2,6)]
    if arm=="ramp":
        inner.extend([end-2,end-1])
    stations=sorted({float(start),float(end),*inner})
    vertices=[]
    for s in stations:
        x,z=[float(np.interp(s,absolute,positions[:,i])) for i in range(2)]
        tier=float(np.interp(s,absolute,[int(selected[0]["a"].split(",")[-1])*.01]+
                             [int(r["b"].split(",")[-1])*.01 for r in selected]))
        # The native center includes a crown. The exact end ties resolve
        # via DeckRepairs's callback before the native crown is applied.
        if s==start or (s==end and arm=="main"):
            h=None
        elif arm=="ramp" and s==end:
            h=entry_height
        else:
            observed=linear(points,min(max(s,points[0][0]),points[-1][0]))
            old=linear(native_height,s)-(.08 if arm=="ramp" else .11)
            w=smoothstep((s-start)/(a1-start))
            if arm=="main":
                w*=1-smoothstep((s-z0)/(end-z0))
            h=round(old*(1-w)+(observed-.055)*w,4)
        vertices.append([round(s-start,5),round(x,4),round(z,4),round(tier,5),h])
    edges=[]
    for r in selected:
        a,b=r['a'],r['b']
        edges.append([*xy(a),*xy(b),int(a.split(",")[-1])*.01,int(b.split(",")[-1])*.01,
                      r['row'].split(':')[0],round(r['s0_m']-start,5),round(r['s1_m']-start,5)])
    return [f"ny204_{arm}",route,.065,vertices,edges],float(start)


def main():
    p=argparse.ArgumentParser(description=__doc__)
    for k in ("arms","native","survey","source_pack","output"):
        p.add_argument(k,type=Path)
    a=p.parse_args()
    arms=json.loads(a.arms.read_bytes())
    n=json.loads(a.native.read_bytes())
    q=json.loads(a.survey.read_bytes())
    if q["default_authority"] is not False:
        raise ValueError("trial requires review-only source")
    main,s=build_profile("main",arms["main"],q["main"],n)
    port=arms["ramp"][-1]["b"]
    arc=next(x for x in arms["main"] if x["a"]==port)
    pos=arc["s0_m"]-s
    knots=[(k[0],k[-1]) for k in main[3] if k[-1] is not None]
    # Insert an exact shared Y knot, rather than matching nearest XY.
    tie=round(linear(knots,pos),4)
    main[3].append([round(pos,5),*xy(port),int(port.split(",")[-1])*.01,tie])
    main[3].sort()
    ramp,_=build_profile("ramp",arms["ramp"],q["ramp"],n,tie)
    a.output.write_text(json.dumps({
        "schema":"fq-i490-grade-preview-1","default_authority":False,
        "pack_sha256":sha(a.source_pack.read_bytes()),"profiles":[main,ramp],"legacy_outer_ties":True,
        "shared_port":port,"shared_port_elevation_m":tie},indent=2)+"\n")
    print("Compiled exact survey trial with shared port",port,"at",tie)


if __name__=="__main__":
    main()
