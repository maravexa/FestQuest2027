#!/usr/bin/env python3
"""Fit only the exposed upstream shoulders to the measured adjoining rails."""
import argparse
import copy
import gzip
import json
from pathlib import Path

from compile_rochester_i490_ledger import canonical, sha
from compile_rochester_i490_pavement import EPS, bake, sections_xyz
from review_rochester_i490_pavement_endpoints import audit_end

MOVABLE = (0, 5, 6, 9)


def _smooth(x):
    x=max(0.,min(1.,x))
    return x*x*(3.-2.*x)


def exposed_rails(report, native, arms, fade_end):
    if report.get("schema")!="fq-i490-tiled-pavement-review-1" or report.get("default_authority") is not False:
        raise ValueError("unexpected baseline candidate")
    datum=report["rows"][0]["s"]
    if not datum+12. <= fade_end <= next(r["s"] for r in report["rows"] if r["apron_closed"]):
        raise ValueError("collar must feather before the pavement weld")
    mouth=audit_end(report,0,native["all_records"],arms)
    spans={r["owner"]:r["intervals"] for r in mouth["retained_owner_intervals"]}
    if any(len(spans[k])!=1 for k in ("main","ramp")):
        raise ValueError("unresolved independent collar boundary")
    expected=spans["main"][0]+spans["ramp"][0]
    # Endplanes are parallel to the accepted lateral axis: the through
    # separator defines the same centre for both sources.
    source=report["rows"][0]["bounds"]
    dest=[x+source[3] for x in expected]
    if dest[1]>=dest[2]:
        raise ValueError("joining separate ramp and main here would pave the gore")
    rows=copy.deepcopy(report["rows"])
    for r in rows:
        t=1.-_smooth((r["s"]-datum)/(fade_end-datum))
        original=r["bounds"]
        edited=original[:]
        for i,value in zip(MOVABLE,dest,strict=True):
            edited[i]+=t*(value-source[i])
        if t>0 and (edited[1]-edited[0]<.35 or edited[5]-edited[4]<.30 or edited[7]-edited[6]<-.0001 or edited[9]-edited[8]<.30):
            raise ValueError(f"cannot join incumbent rail without sacrificing lane or minimum shoulder at {r['s']}")
        if any(y<x-EPS for x,y in zip(edited,edited[1:])):
            raise ValueError("shoulder-only fit folded the physical pavement")
        r["bounds"]=edited
    return rows


def run(report, fitted_native, arms, ledger, request, fade_end):
    rows=exposed_rails(report,fitted_native,arms,fade_end)
    xyz=sections_xyz(ledger,request,rows,fitted_native,arms)
    tiles,geometry=bake(rows,xyz)
    candidate=copy.deepcopy(report)
    candidate.update(rows=rows,xyz=xyz,tiles=tiles,
                     audit={**report["audit"],**geometry,"tiles":len(tiles)})
    prior=[audit_end(report,k,fitted_native["all_records"],arms) for k in (0,-1)]
    after=[audit_end(candidate,k,fitted_native["all_records"],arms) for k in (0,-1)]
    if max(after[0][q] for q in ("unmatched_new_width_m","unmatched_retained_width_m"))>0.005:
        raise ValueError("upstream horizontal rails do not seat on the retained exact decks")
    candidate["upstream_collar_review"]={
        "parent_pavement_sha256":sha(canonical(report)),
        "fitted_native_sha256":sha(canonical(fitted_native)),
        "from_station_m":rows[0]["s"],"unchanged_by_station_m":fade_end,
        "horizontal_missing_m_before":[prior[0][q] for q in ("unmatched_new_width_m","unmatched_retained_width_m")],
        "horizontal_missing_m_after":[after[0][q] for q in ("unmatched_new_width_m","unmatched_retained_width_m")],
        "downstream_unchanged":prior[1]==after[1],
        "route_permission_change":False,
        "status":"horizontal-upstream-only; do not connect to legacy grades or release"}
    if prior[1]!=after[1]:
        raise ValueError("upstream fit modified the downstream footprint")
    return candidate,after


def load(p):
    return json.loads(gzip.decompress(p.read_bytes()) if p.suffix==".gz" else p.read_bytes())


def main():
    p=argparse.ArgumentParser(description=__doc__)
    for key in ("report","native","arms","ledger","requests","output"):
        p.add_argument(key,type=Path)
    p.add_argument("--witness",default="e83b8235887dbf04")
    p.add_argument("--fade-end",type=float,default=-72.)
    a=p.parse_args()
    report,native,arms,ledger,requests=map(load,(a.report,a.native,a.arms,a.ledger,a.requests))
    request=next(q for q in requests["witness_requests"] if q["witness_id"]==a.witness)
    expected=report["source_hashes"]
    for k,obj in (("ledger",ledger),("requests",requests),("native",native),("bindings",arms)):
        if sha(canonical(obj))!=expected[k]:
            raise ValueError("source changed since reviewed pavement: "+k)
    candidate,mouths=run(report,native,arms,ledger,request,a.fade_end)
    a.output.write_bytes(canonical(candidate))
    print(json.dumps(candidate["upstream_collar_review"],sort_keys=True))


if __name__=="__main__":
    main()
