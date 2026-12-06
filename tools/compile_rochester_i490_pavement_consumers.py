#!/usr/bin/env python3
"""Derive QA-only routing samples, paint controls and terrain owners from one deck."""
import argparse
import bisect
import json
from pathlib import Path

from compile_rochester_i490_ledger import canonical, sha

SLOTS = {"left-added": 1, "through-0": 2, "through-1": 3, "right-aux": 7}
MARKS = ("left_dash", "right_dot")
WIDTH = 3.6576
MIN_CLOSED_WIDTH_M = 0.005


def _mix(a, b, f):
    return [(1-f)*x+f*y for x, y in zip(a, b, strict=True)]


def _section(report, station):
    stations = [r["s"] for r in report["rows"]]
    if not stations[0] <= station <= stations[-1]:
        raise ValueError("station outside physical deck")
    k = min(bisect.bisect_right(stations, station)-1, len(stations)-2)
    f = (station-stations[k])/(stations[k+1]-stations[k])
    return k, f, _mix(report["rows"][k]["bounds"], report["rows"][k+1]["bounds"], f)


def _at(report, k, u, band, lateral):
    """Exact triangles from the pavement baker, evaluated in parametric space."""
    a, b = (r["bounds"] for r in report["rows"][k:k+2])
    a0, a1 = a[band:band+2]
    b0, b1 = b[band:band+2]
    v00, v01 = report["xyz"][k][band:band+2]
    v10, v11 = report["xyz"][k+1][band:band+2]
    diag = u*b0+(1-u)*a1
    if lateral <= diag and a1-a0 > 1e-10:
        t = (lateral-((1-u)*a0+u*b0))/(a1-a0)
        return [x*(1-u-t)+y*u+z*t for x,y,z in zip(v00,v10,v01,strict=True)]
    if b1-b0 > 1e-10:
        t = (lateral-diag)/(b1-b0)
        return [x*(1-u)+y*(u-t)+z*t for x,y,z in zip(v01,v10,v11,strict=True)]
    if a1-a0 > 1e-10:
        return _mix(v01,v10,u)
    raise ValueError("cannot place a consumer on a closed band")


def point_on_pavement(report, k, u, bounds, lateral, preferred=None):
    slots = [preferred] if preferred is not None else range(len(bounds)-1)
    for i in slots:
        lo, hi = bounds[i:i+2]
        if report["bands"][i] == "open-gap" or hi-lo < MIN_CLOSED_WIDTH_M:
            continue
        if lo-1e-6 <= lateral <= hi+1e-6:
            return _at(report,k,u,i,min(max(lateral,lo),hi)),i
    raise ValueError("requested consumer is off pavement or inside the open gore")


def compile_consumers(report, structure, half_mark_width=0.06):
    if report.get("schema")!="fq-i490-tiled-pavement-review-1" or report.get("default_authority") is not False:
        raise ValueError("unexpected candidate input")
    if structure.get("default_authority") is not False or structure["structure_bin"]!="1048642":
        raise ValueError("missing certified structure provenance for this candidate")
    if not .025<=half_mark_width<=.100:
        raise ValueError("preview marking width outside QA limits")
    protected=structure["protected_structure_relative_m"]
    lanes={name:{"index":slot,"samples":[],"continuation_edges":[]}
           for name,slot in SLOTS.items()}
    paint={name:[] for name in MARKS}
    n=len(report["rows"])
    t_owner=[[] for _ in range(n-1)]
    for tile, faces in report["tiles"].items():
        for band,index,_ in faces:
            if band=="open-gap" or band not in report["bands"] or not 0<=index<len(t_owner):
                raise ValueError("corrupt pavement-ownership map")
            if tile not in t_owner[index]:
                t_owner[index].append(tile)
    for i,row in enumerate(report["rows"]):
        s=row["s"]
        k,u,xy=_section(report,s)
        for name,slot in SLOTS.items():
            left,right=xy[slot:slot+2]
            width=right-left
            if name.startswith("through") and abs(width-WIDTH)>1e-6:
                raise ValueError("continuing lane does not retain its accepted width")
            if width<MIN_CLOSED_WIDTH_M:
                continue
            p,_=point_on_pavement(report,k,u,xy,(left+right)/2,slot)
            lane=lanes[name]
            trail=lane["samples"]
            if trail and i==trail[-1]["section"]+1:
                lane["continuation_edges"].append([i-1,i])
            trail.append({"section":i,"station_m":s,"center_xyz":p,
                          "width_m":width,"tile_owners":sorted(t_owner[k]),
                          "structure":structure["structure_bin"] if protected[0]<=s<=protected[1] else None})
        # Lateral position may straddle two physical bands. Place each edge
        # on its actual triangle, never on the plane of an old GIS road row.
        for name in MARKS:
            x=row[name]
            if x is None:
                continue
            points=[point_on_pavement(report,k,u,xy,x+d)[0]
                    for d in (-half_mark_width,0.,half_mark_width)]
            paint[name].append({"section":i,"station_m":s,"points_xyz":points,
                                "kind":"review_alignment_witness_not_legal_connectivity"})
    for name in ["through-0","through-1"]:
        if len(lanes[name]["continuation_edges"])!=n-1:
            raise ValueError("missing through lane continuation")
    ownership=[{"interval":i,"station_m":[a["s"],b["s"]],
                "terrain_owner":"structure-protected" if a["s"]<=protected[1] and b["s"]>=protected[0] else "ground-candidate",
                "tile_owners":sorted(t_owner[i])}
               for i,(a,b) in enumerate(zip(report["rows"],report["rows"][1:]))]
    if any(not o["tile_owners"] for o in ownership):
        raise ValueError("station interval lost all physical tile ownership")
    return {"schema":"fq-i490-pavement-consumers-review-1","default_authority":False,
            "inputs":{"pavement_sha256":sha(canonical(report)),
                      "structure_sha256":sha(canonical(structure))},
            "lane_geometry":lanes,"paint_geometry":paint,"interval_ownership":ownership,
            "verified_cross_lane_connections":[],
            "unresolved":[
                "A through link is longitudinal geometry, not legal connectivity beyond this candidate.",
                "Left and right stripe witness alignment is not proof of permitted lane changes.",
                "Marking samples do not prescribe stripe cadence or a final rendered material.",
                "Ground ownership does not authorize an embankment or a bridge support.",
                "End collars to the incumbent road and ramp are not proved."]}


def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("pavement",type=Path)
    p.add_argument("structure",type=Path)
    p.add_argument("output",type=Path)
    args=p.parse_args()
    out=compile_consumers(json.loads(args.pavement.read_text()),json.loads(args.structure.read_text()))
    args.output.write_bytes(canonical(out))
    print(json.dumps({"lane_samples":{k:len(v["samples"]) for k,v in out["lane_geometry"].items()},
                      "paint_samples":{k:len(v) for k,v in out["paint_geometry"].items()},
                      "protected_intervals":sum(t["terrain_owner"]=="structure-protected" for t in out["interval_ownership"]),
                      "verified_cross_lane_connections":len(out["verified_cross_lane_connections"])},sort_keys=True))


if __name__=="__main__":
    main()
